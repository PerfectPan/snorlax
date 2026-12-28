import type { Platform } from "@rivus/agent-kit/platform";
import type { DeviceQuota, QuotaProviderId } from "@rivus/snorlax-protocol";
import { Effect } from "effect";

import {
  DEFAULT_QUOTA_SLOT,
  definedFields,
  filterActiveDeviceQuotas,
  isExpiredSupersededOAuth,
  mergeQuotas,
  sanitizeSafeLabel,
  selectPushableQuotas,
  shouldProbeQuotaTarget,
  slotAccountKey
} from "../../core/quotas/quotas.ts";
import type { QuotasConfig } from "../../modules/config/config.ts";
import type { Ledger, LedgerUnreadable } from "../../modules/ledger/ledger.ts";
import type { QuotaTarget } from "./map.ts";
import { probeOneTarget, type SecretStore } from "./probe.ts";

/** Expands `config.quotas` into the concrete probe targets for this device. */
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

const bestRemoteOkForKey = (
  rows: readonly DeviceQuota[],
  provider: QuotaProviderId,
  accountKey: string
): DeviceQuota | undefined =>
  rows
    .filter((row) => row.provider === provider && row.accountKey === accountKey && row.status === "ok")
    .sort((a, b) => Date.parse(b.observedAt) - Date.parse(a.observedAt))[0];

const newestRowForProvider = (rows: readonly DeviceQuota[], provider: QuotaProviderId): DeviceQuota | undefined =>
  rows
    .filter((row) => row.provider === provider)
    .sort((a, b) => Date.parse(b.observedAt) - Date.parse(a.observedAt))[0];

const isConfiguredLocalRow = (
  row: DeviceQuota,
  targets: readonly QuotaTarget[],
  config: QuotasConfig | undefined
): boolean => {
  if (row.provider === "codex") {
    return config?.codex?.enabled !== false;
  }
  if (row.provider === "agy") {
    return config?.agy?.enabled !== false;
  }
  return targets.some((target) => target.provider === row.provider && slotAccountKey(target.slot) === row.accountKey);
};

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

const applyProbedRow = (
  nextLocal: Map<string, DeviceQuota>,
  target: QuotaTarget,
  row: DeviceQuota,
  nowMs: number
): void => {
  if (target.kind === "oauth" && row.accountKey.startsWith("acct:")) {
    nextLocal.delete(`${target.provider}:${slotAccountKey()}`);
  }
  nextLocal.set(`${row.provider}:${row.accountKey}`, row);
  if (target.kind === "oauth" && row.accountKey.startsWith("acct:")) {
    pruneSupersededOAuth(nextLocal, target.provider, row.accountKey, nowMs);
  }
};

interface QuotaSyncFailure {
  readonly state: "failed" | "revoked";
  readonly message: string;
}

export interface RefreshQuotasInput {
  readonly platform: Platform;
  readonly secrets: SecretStore;
  readonly ledger: Ledger;
  readonly config: QuotasConfig | undefined;
  readonly scannedAgents: ReadonlySet<string>;
  readonly force: boolean;
  readonly nowMs: number;
  readonly pushUpdated?: (
    quotas: readonly DeviceQuota[],
    localChanged: boolean
  ) => Effect.Effect<QuotaSyncFailure | undefined>;
}

export interface RefreshQuotasOutput {
  readonly quotas: DeviceQuota[];
  readonly localQuotas: DeviceQuota[];
  readonly deviceQuotas: DeviceQuota[];
  readonly syncFailure?: QuotaSyncFailure;
}

/**
 * Probes due quota targets concurrently, strips raw account IDs via HMAC, prunes unconfigured
 * targets and superseded OAuth rows older than 7 days, persists `local_quotas`, optionally pushes
 * updated local rows back to the Worker in the same run, and returns merged + per-device lists.
 */
export const refreshQuotas = (input: RefreshQuotasInput): Effect.Effect<RefreshQuotasOutput, LedgerUnreadable> =>
  Effect.gen(function* () {
    const existingLocal = yield* input.ledger.readLocalQuotas();
    const remoteRows = yield* input.ledger.readRemoteQuotas();
    const remoteDevices = yield* input.ledger.readRemoteDevices();
    const activeRemoteRows = filterActiveDeviceQuotas(remoteRows, remoteDevices);
    const targets = configuredQuotaTargets(input.config);
    const quotaSalt = input.ledger.meta.quotaSalt;
    const deviceId = input.ledger.meta.deviceId;

    const nextLocal = new Map<string, DeviceQuota>();
    for (const row of existingLocal) {
      if (isConfiguredLocalRow(row, targets, input.config)) {
        nextLocal.set(`${row.provider}:${row.accountKey}`, row);
      }
    }
    let localChanged = nextLocal.size !== existingLocal.length;

    // Prune superseded OAuth rows even on idle refreshes where no target is due.
    for (const provider of ["codex", "agy"] as const) {
      const newest = newestRowForProvider([...nextLocal.values()], provider);
      if (
        newest !== undefined &&
        newest.accountKey.startsWith("acct:") &&
        pruneSupersededOAuth(nextLocal, provider, newest.accountKey, input.nowMs)
      ) {
        localChanged = true;
      }
    }

    const due = targets.filter((target) => {
      const localMatch =
        target.kind === "api"
          ? nextLocal.get(`${target.provider}:${slotAccountKey(target.slot)}`)
          : newestRowForProvider([...nextLocal.values()], target.provider);
      const remoteWinner =
        target.kind === "api"
          ? bestRemoteOkForKey(activeRemoteRows, target.provider, slotAccountKey(target.slot))
          : localMatch !== undefined && localMatch.accountKey.startsWith("acct:")
            ? bestRemoteOkForKey(activeRemoteRows, target.provider, localMatch.accountKey)
            : undefined;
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
        (target) => {
          const localMatch =
            target.kind === "api"
              ? nextLocal.get(`${target.provider}:${slotAccountKey(target.slot)}`)
              : newestRowForProvider([...nextLocal.values()], target.provider);
          return probeOneTarget(
            input.platform,
            input.secrets,
            deviceId,
            quotaSalt,
            target,
            localMatch,
            input.nowMs
          ).pipe(Effect.map((row) => ({ target, row })));
        },
        { concurrency: 4 }
      );

      for (const { target, row } of probed) {
        if (row === undefined) {
          continue;
        }
        applyProbedRow(nextLocal, target, row, input.nowMs);
        localChanged = true;
      }
    }

    const localQuotas = [...nextLocal.values()];
    if (localChanged) {
      yield* input.ledger.replaceLocalQuotas(localQuotas);
    }
    const syncFailure =
      input.pushUpdated === undefined
        ? undefined
        : yield* input.pushUpdated(selectPushableQuotas(localQuotas), localChanged);

    return definedFields({
      quotas: mergeQuotas(localQuotas, activeRemoteRows),
      localQuotas,
      deviceQuotas: [...localQuotas, ...activeRemoteRows],
      syncFailure
    });
  });
