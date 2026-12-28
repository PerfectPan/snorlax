import { dirname, join } from "node:path";

import { readQuota, type QuotaError } from "@rivus/agent-kit/quota";
import type { Platform } from "@rivus/agent-kit/platform";
import type { DeviceQuota, QuotaErrorCode, QuotaProviderId } from "@rivus/snorlax-protocol";
import type { Context } from "effect";
import { Effect } from "effect";

import {
  DEFAULT_QUOTA_SLOT,
  definedFields,
  failureQuota,
  filterActiveDeviceQuotas,
  hmacAccountKey,
  isExpiredSupersededOAuth,
  sanitizeSafeLabel,
  shouldProbeQuotaTarget,
  slotAccountKey,
  toDeviceQuota,
  type QuotaTarget
} from "../../core/quotas/quotas.ts";
import type { QuotasConfig } from "../../modules/config/config.ts";
import { resolveDataDir } from "../../modules/data-dir/data-dir.ts";
import type { Ledger, LedgerUnreadable } from "../../modules/ledger/ledger.ts";
import { readTextFile } from "../../modules/read-text-file/read-text-file.ts";
import { quotaSecretId, type Secrets } from "../secrets/secrets.ts";

const QUOTA_TIMEOUT_MS = 8_000;

type SecretStore = Context.Service.Shape<typeof Secrets>;

const mapErrorCode = (error: QuotaError): QuotaErrorCode => {
  switch (error._tag) {
    case "QuotaUnauthenticated":
      return "unauthenticated";
    case "QuotaRateLimited":
      return "rate_limited";
    case "QuotaTimeout":
      return "timeout";
    case "QuotaInvalidResponse":
      return "invalid_response";
    default:
      return "unavailable";
  }
};

const savedNodeDirectory = async (platform: Platform): Promise<string | undefined> => {
  const text = await readTextFile(platform, join(resolveDataDir(platform), "node-path"));
  const firstLine = (text?.split(/\r?\n|\r/, 1)[0] ?? "").trim();
  return firstLine === "" ? undefined : dirname(firstLine);
};

/**
 * Augments `PATH` for CLI-backed OAuth probes (`codex`, `agy`) so menu-bar and scheduled runs
 * find Homebrew, `~/.local/bin`, or the saved `node-path` directory when launched with a minimal PATH.
 */
const buildProbePlatform = async (platform: Platform, provider: QuotaTarget["provider"]): Promise<Platform> => {
  if ((provider !== "codex" && provider !== "agy") || platform.env.SNORLAX_STRICT_PATH === "1") {
    return platform;
  }
  const delimiter = platform.os === "win32" ? ";" : ":";
  const savedNodeDir = await savedNodeDirectory(platform);
  const merged = (platform.env.PATH ?? "").split(delimiter).filter((entry) => entry !== "");
  const extras = [
    ...(savedNodeDir === undefined ? [] : [savedNodeDir]),
    join(platform.home, ".local", "bin"),
    ...(platform.os === "win32" ? [] : ["/opt/homebrew/bin", "/usr/local/bin"])
  ];
  for (const dir of extras) {
    if (!merged.includes(dir)) {
      merged.push(dir);
    }
  }
  return { ...platform, env: { ...platform.env, PATH: merged.join(delimiter) } };
};

const mapProbeReading = (
  deviceId: string,
  target: QuotaTarget,
  defaultKey: string,
  quotaSalt: string | null,
  existingLocal: DeviceQuota | undefined,
  reading: Extract<Awaited<ReturnType<typeof readQuota>>, { ok: true }>["value"],
  nowMs: number
): DeviceQuota | undefined => {
  if (target.kind !== "oauth") {
    return toDeviceQuota(deviceId, target, defaultKey, reading, nowMs);
  }
  const rawAccountId = reading.accountId?.trim();
  const hasAccountId = rawAccountId !== undefined && rawAccountId !== "";
  if (
    existingLocal !== undefined &&
    (reading.source === "log" || !hasAccountId) &&
    Date.parse(existingLocal.observedAt) >= reading.observedAtMs
  ) {
    return undefined;
  }
  const key =
    hasAccountId && quotaSalt !== null
      ? hmacAccountKey(quotaSalt, target.provider, rawAccountId)
      : Number.isFinite(reading.observedAtMs)
        ? slotAccountKey()
        : defaultKey;
  const mapped = toDeviceQuota(deviceId, target, key, reading, nowMs);
  if (!hasAccountId && mapped.status !== "ok") {
    if (existingLocal?.accountKey.startsWith("acct:") === true && existingLocal.status === "ok") {
      return undefined;
    }
    return key !== defaultKey ? { ...mapped, accountKey: defaultKey } : mapped;
  }
  return mapped;
};

/** @internal */
export const probeOneTarget = (
  platform: Platform,
  secrets: SecretStore,
  deviceId: string,
  quotaSalt: string | null,
  target: QuotaTarget,
  existingLocal: DeviceQuota | undefined,
  nowMs: number
): Effect.Effect<DeviceQuota | undefined> =>
  Effect.gen(function* () {
    const defaultKey =
      target.kind === "api" ? slotAccountKey(target.slot) : (existingLocal?.accountKey ?? slotAccountKey());
    let apiKey: string | undefined;
    if (target.kind === "api") {
      const secretResult = yield* secrets
        .read(quotaSecretId(deviceId, target.provider as "zhipu" | "deepseek", target.slot))
        .pipe(Effect.orElseSucceed(() => undefined));
      if (secretResult === undefined || secretResult === "") {
        return failureQuota(deviceId, target, defaultKey, "error", "unauthenticated", nowMs);
      }
      apiKey = secretResult;
    }

    const result = yield* Effect.tryPromise({
      try: async () =>
        readQuota(await buildProbePlatform(platform, target.provider), target.provider, {
          timeoutMs: QUOTA_TIMEOUT_MS,
          allowLogFallback: true,
          credentials: definedFields({ apiKey, region: target.region })
        }),
      catch: () => ({
        ok: false as const,
        error: { _tag: "QuotaUnavailable" as const, provider: target.provider, message: "probe failed" }
      })
    }).pipe(Effect.catch((fallback) => Effect.succeed(fallback)));

    if (!result.ok) {
      if (
        target.kind === "oauth" &&
        existingLocal === undefined &&
        (result.error._tag === "QuotaUnavailable" ||
          result.error._tag === "QuotaUnauthenticated" ||
          result.error._tag === "QuotaAccountUnsupported")
      ) {
        return undefined;
      }
      return result.error._tag === "QuotaAccountUnsupported"
        ? failureQuota(deviceId, target, defaultKey, "unsupported", null, nowMs)
        : failureQuota(deviceId, target, defaultKey, "error", mapErrorCode(result.error), nowMs);
    }

    return mapProbeReading(deviceId, target, defaultKey, quotaSalt, existingLocal, result.value, nowMs);
  });

const configuredQuotaTargets = (config: QuotasConfig | undefined): QuotaTarget[] => {
  const targets: QuotaTarget[] = [];
  for (const provider of ["codex", "agy"] as const) {
    if (config?.[provider]?.enabled !== false) {
      targets.push({
        provider,
        kind: "oauth",
        slot: DEFAULT_QUOTA_SLOT,
        region: undefined,
        label: sanitizeSafeLabel(config?.[provider]?.label)
      });
    }
  }
  for (const provider of ["zhipu", "deepseek"] as const) {
    for (const account of config?.[provider] ?? []) {
      targets.push({
        provider,
        kind: "api",
        slot: account.slot,
        region: account.region ?? (provider === "zhipu" ? "cn" : undefined),
        label: sanitizeSafeLabel(account.label)
      });
    }
  }
  return targets;
};

const newestMatching = (
  rows: readonly DeviceQuota[],
  provider: QuotaProviderId,
  predicate?: (row: DeviceQuota) => boolean
): DeviceQuota | undefined =>
  rows
    .filter((row) => row.provider === provider && (predicate === undefined || predicate(row)))
    .sort((a, b) => Date.parse(b.observedAt) - Date.parse(a.observedAt))[0];

const isConfiguredLocalRow = (
  row: DeviceQuota,
  targets: readonly QuotaTarget[],
  config: QuotasConfig | undefined
): boolean =>
  row.provider === "codex" || row.provider === "agy"
    ? config?.[row.provider]?.enabled !== false
    : targets.some((target) => target.provider === row.provider && slotAccountKey(target.slot) === row.accountKey);

const pruneSupersededOAuth = (
  nextLocal: Map<string, DeviceQuota>,
  provider: QuotaProviderId,
  activeAccountKey: string,
  nowMs: number
): boolean => {
  let deleted = false;
  for (const [key, existing] of nextLocal) {
    if (existing.provider === provider && isExpiredSupersededOAuth(existing, activeAccountKey, nowMs)) {
      nextLocal.delete(key);
      deleted = true;
    }
  }
  return deleted;
};

export interface RefreshQuotasInput {
  readonly platform: Platform;
  readonly secrets: SecretStore;
  readonly ledger: Ledger;
  readonly config: QuotasConfig | undefined;
  readonly scannedAgents: ReadonlySet<string>;
  readonly force: boolean;
  readonly nowMs: number;
}

/**
 * Probes due quota targets concurrently, hashes account IDs via HMAC, prunes unconfigured targets
 * and superseded OAuth rows older than 7 days, writes updated local rows to `quotas`, and returns
 * whether local rows changed.
 */
export const refreshQuotas = (input: RefreshQuotasInput): Effect.Effect<boolean, LedgerUnreadable> =>
  Effect.gen(function* () {
    const deviceId = input.ledger.meta.deviceId;
    const stored = yield* input.ledger.readQuotas();
    const existingLocal = stored.filter((row) => row.deviceId === deviceId);
    const remoteRows = stored.filter((row) => row.deviceId !== deviceId);
    const activeRemoteRows = filterActiveDeviceQuotas(remoteRows, yield* input.ledger.readRemoteDevices(), deviceId);
    const targets = configuredQuotaTargets(input.config);

    const nextLocal = new Map<string, DeviceQuota>();
    for (const row of existingLocal) {
      if (isConfiguredLocalRow(row, targets, input.config)) {
        nextLocal.set(`${row.provider}:${row.accountKey}`, row);
      }
    }
    let localChanged = nextLocal.size !== existingLocal.length;

    // Prune superseded OAuth rows even on idle refreshes where no target is due.
    for (const provider of ["codex", "agy"] as const) {
      const newest = newestMatching([...nextLocal.values()], provider);
      if (
        newest !== undefined &&
        newest.accountKey.startsWith("acct:") &&
        pruneSupersededOAuth(nextLocal, provider, newest.accountKey, input.nowMs)
      ) {
        localChanged = true;
      }
    }

    const due = targets
      .map((target) => {
        const localMatch =
          target.kind === "api"
            ? nextLocal.get(`${target.provider}:${slotAccountKey(target.slot)}`)
            : newestMatching([...nextLocal.values()], target.provider);
        return { target, localMatch };
      })
      .filter(({ target, localMatch }) => {
        const remoteKey =
          target.kind === "api"
            ? slotAccountKey(target.slot)
            : localMatch?.accountKey.startsWith("acct:") === true
              ? localMatch.accountKey
              : undefined;
        const remoteWinner =
          remoteKey === undefined
            ? undefined
            : newestMatching(
                activeRemoteRows,
                target.provider,
                (row) => row.accountKey === remoteKey && row.status === "ok"
              );
        return shouldProbeQuotaTarget({
          provider: target.provider,
          force: input.force,
          nowMs: input.nowMs,
          existingLocal: localMatch,
          remoteWinner,
          scannedAgents: input.scannedAgents
        });
      });

    if (due.length > 0) {
      const probed = yield* Effect.forEach(
        due,
        ({ target, localMatch }) =>
          probeOneTarget(
            input.platform,
            input.secrets,
            deviceId,
            input.ledger.meta.quotaSalt,
            target,
            localMatch,
            input.nowMs
          ).pipe(Effect.map((row) => ({ target, row }))),
        { concurrency: 4 }
      );
      for (const { target, row } of probed) {
        if (row === undefined) {
          continue;
        }
        if (target.kind === "oauth" && row.accountKey.startsWith("acct:")) {
          nextLocal.delete(`${target.provider}:${slotAccountKey()}`);
        }
        nextLocal.set(`${row.provider}:${row.accountKey}`, row);
        if (target.kind === "oauth" && row.accountKey.startsWith("acct:")) {
          pruneSupersededOAuth(nextLocal, target.provider, row.accountKey, input.nowMs);
        }
        localChanged = true;
      }
    }

    if (localChanged) {
      yield* input.ledger.replaceLocalQuotas([...nextLocal.values()]);
    }
    return localChanged;
  });
