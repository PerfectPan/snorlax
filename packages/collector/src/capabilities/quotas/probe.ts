import { dirname, join } from "node:path";

import { readQuota, type QuotaError } from "@rivus/agent-kit/quota";
import type { Platform } from "@rivus/agent-kit/platform";
import type { DeviceQuota, QuotaErrorCode } from "@rivus/snorlax-protocol";
import type { Context } from "effect";
import { Effect } from "effect";

import { definedFields, hmacAccountKey, slotAccountKey } from "../../core/quotas/quotas.ts";
import { resolveDataDir } from "../../modules/data-dir/data-dir.ts";
import { readTextFile } from "../../modules/read-text-file/read-text-file.ts";
import { quotaSecretId, type Secrets } from "../secrets/secrets.ts";
import { failureQuota, toDeviceQuota, type QuotaTarget } from "./map.ts";

/** Per-provider timeout for quota probes. */
const QUOTA_TIMEOUT_MS = 8_000;

export type SecretStore = Context.Service.Shape<typeof Secrets>;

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
  if (text === undefined) {
    return undefined;
  }
  const firstLine = (text.split(/\r?\n|\r/, 1)[0] ?? "").trim();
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
  const existing = (platform.env.PATH ?? "").split(delimiter).filter((entry) => entry !== "");
  const extras = [
    ...(savedNodeDir === undefined ? [] : [savedNodeDir]),
    join(platform.home, ".local", "bin"),
    ...(platform.os === "win32" ? [] : ["/opt/homebrew/bin", "/usr/local/bin"])
  ];
  const merged = [...existing];
  for (const dir of extras) {
    if (!merged.includes(dir)) {
      merged.push(dir);
    }
  }
  return {
    ...platform,
    env: {
      ...platform.env,
      PATH: merged.join(delimiter)
    }
  };
};

const resolveOAuthCandidateKey = (
  target: QuotaTarget,
  defaultKey: string,
  quotaSalt: string | null,
  existingLocal: DeviceQuota | undefined,
  reading: Extract<Awaited<ReturnType<typeof readQuota>>, { ok: true }>["value"]
): { readonly key: string; readonly hasAccountId: boolean } | undefined => {
  const rawAccountId = reading.accountId?.trim();
  const hasAccountId = rawAccountId !== undefined && rawAccountId !== "";
  if (
    existingLocal !== undefined &&
    (reading.source === "log" || !hasAccountId) &&
    Date.parse(existingLocal.observedAt) >= reading.observedAtMs
  ) {
    return undefined;
  }
  if (rawAccountId !== undefined && rawAccountId !== "" && quotaSalt !== null) {
    return { key: hmacAccountKey(quotaSalt, target.provider, rawAccountId), hasAccountId: true };
  }
  return { key: Number.isFinite(reading.observedAtMs) ? slotAccountKey() : defaultKey, hasAccountId };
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
  let candidateKey = defaultKey;
  let hasAccountId = true;
  if (target.kind === "oauth") {
    const resolved = resolveOAuthCandidateKey(target, defaultKey, quotaSalt, existingLocal, reading);
    if (resolved === undefined) {
      return undefined;
    }
    candidateKey = resolved.key;
    hasAccountId = resolved.hasAccountId;
  }
  const mapped = toDeviceQuota(deviceId, target, candidateKey, reading, nowMs);
  if (target.kind !== "oauth" || mapped.status === "ok" || hasAccountId) {
    return mapped;
  }
  if (existingLocal?.accountKey.startsWith("acct:") === true && existingLocal.status === "ok") {
    return undefined;
  }
  return candidateKey !== defaultKey ? { ...mapped, accountKey: defaultKey } : mapped;
};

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
      try: async () => {
        const probePlatform = await buildProbePlatform(platform, target.provider);
        return await readQuota(probePlatform, target.provider, {
          timeoutMs: QUOTA_TIMEOUT_MS,
          allowLogFallback: true,
          credentials: definedFields({ apiKey, region: target.region })
        });
      },
      catch: () => ({
        ok: false as const,
        error: { _tag: "QuotaUnavailable" as const, provider: target.provider, message: "probe failed" }
      })
    }).pipe(Effect.catch((fallback) => Effect.succeed(fallback)));

    if (!result.ok) {
      if (target.kind === "oauth" && existingLocal === undefined) {
        if (
          result.error._tag === "QuotaUnavailable" ||
          result.error._tag === "QuotaUnauthenticated" ||
          result.error._tag === "QuotaAccountUnsupported"
        ) {
          return undefined;
        }
      }
      if (result.error._tag === "QuotaAccountUnsupported") {
        return failureQuota(deviceId, target, defaultKey, "unsupported", null, nowMs);
      }
      return failureQuota(deviceId, target, defaultKey, "error", mapErrorCode(result.error), nowMs);
    }

    return mapProbeReading(deviceId, target, defaultKey, quotaSalt, existingLocal, result.value, nowMs);
  });
