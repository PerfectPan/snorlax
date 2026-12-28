import type { Platform } from "@rivus/agent-kit/platform";
import type { Bucket, DeviceQuota } from "@rivus/snorlax-protocol";
import type { Context } from "effect";
import { Effect } from "effect";

import type { BucketRow, RemoteBucketRow, RemoteDeviceRow } from "../../core/buckets/buckets.ts";
import { sameQuotaRows, selectPushableQuotas } from "../../core/quotas/quotas.ts";
import { readConfig, type ConfigInvalid } from "../../modules/config/config.ts";
import { type Ledger, type LedgerUnreadable, type SyncReport } from "../../modules/ledger/ledger.ts";
import { storeProgramMissingNotice, type Secrets } from "../secrets/secrets.ts";
import { BackendInvalidResponse, type Backend, type BackendCallFailure } from "./backend.ts";

/**
 * How many dirty rows one push sends. The bucket endpoint allows 1–200; the client never sends more, and it does not
 * send a push when nothing is dirty.
 *
 * @internal
 */
export const PUSH_BATCH = 200;

/** `GET /v1/buckets` page size in production. The API maximum is 1000; tests pass a smaller `pullLimit`. */
const DEFAULT_PULL_LIMIT = 1000;

export interface SyncInput {
  readonly platform: Platform;
  readonly dataDir: string;
  /** Page size for the pull. Defaults to `DEFAULT_PULL_LIMIT`. */
  readonly pullLimit?: number;
  /** Defers the quota push to the caller (used by `refresh` so pull -> probe -> push sends at most one PUT). */
  readonly skipQuotaPush?: boolean;
}

type SecretStore = Context.Service.Shape<typeof Secrets>;
type BackendClient = Context.Service.Shape<typeof Backend>;

const toBucket = (deviceId: string, row: BucketRow): Bucket => ({
  deviceId,
  hour: row.hour,
  agent: row.agent,
  model: row.model,
  inputTokens: row.inputTokens,
  cacheReadTokens: row.cacheReadTokens,
  cacheWriteTokens: row.cacheWriteTokens,
  outputTokens: row.outputTokens,
  reasoningTokens: row.reasoningTokens,
  requests: row.requests,
  sessionsStarted: row.sessionsStarted,
  costUsd: row.costUsd,
  unpricedRequests: row.unpricedRequests,
  timedOutputTokens: row.timedOutputTokens,
  durationMs: row.durationMs,
  timedRequests: row.timedRequests
});

/**
 * Push, pull, then refresh the device list. Runs after the scan commits and before the
 * snapshot, on the caller's ledger lock. No SQLite transaction stays open across a request, and a batch's
 * dirty flag is cleared only after that batch's push returns 200, so a failure keeps the rows for the next
 * run. The scan result is already committed by then.
 *
 * The pull body has no per-row sequence. A page that returns rows sets `next` to the last
 * row's seq; only an empty page sets `next` to null. Each stored row takes that high-water mark (`next`,
 * or the request's `after` when `next` is null). `meta.pull_cursor` moves to every non-null `next` after
 * the upsert, and the client keeps pulling until `next` is null, so the next refresh starts after the rows
 * already stored. A `next` that is not greater than this request's `after` is an illegal response: the
 * sync is reported failed and the loop stops, so a repeated cursor cannot hold the lock. A crash before
 * the cursor write retries the page; the upsert is idempotent. Rows for this device are skipped.
 */
/** A checked call as a plain outcome, so sync loops inspect `{ kind }` pairs instead of Effect channels. */
const outcomeOf = <A, E>(
  effect: Effect.Effect<A, E>
): Effect.Effect<{ kind: "error"; error: E } | { kind: "value"; value: A }> =>
  effect.pipe(
    Effect.match({
      onFailure: (error) => ({ kind: "error" as const, error }),
      onSuccess: (value) => ({ kind: "value" as const, value })
    })
  );

const pushQuotasWithToken = (
  backend: BackendClient,
  ledger: Ledger,
  baseUrl: string,
  token: string,
  pushable: readonly DeviceQuota[],
  remoteSelfQuotas: readonly DeviceQuota[]
): Effect.Effect<BackendCallFailure | undefined> => {
  if (pushable.length === 0 && remoteSelfQuotas.length === 0) {
    return Effect.succeed(undefined);
  }
  return Effect.gen(function* () {
    const pushed = yield* outcomeOf(backend.pushQuotas(baseUrl, token, ledger.meta.deviceId, pushable));
    if (pushed.kind === "error") {
      return pushed.error;
    }
    if (pushed.value !== undefined) {
      yield* ledger.setQuotaSalt(pushed.value.quotaSalt);
    }
    return undefined;
  });
};

const toQuotaSyncFailure = (
  error: BackendCallFailure
): { readonly state: "failed" | "revoked"; readonly message: string } => ({
  state: error._tag === "BackendUnauthorized" ? "revoked" : "failed",
  message: error.message
});

/** Pushes updated local quota snapshots back to the Worker using the device token from `secrets`. */
export const pushSyncedQuotas = (input: {
  readonly secrets: SecretStore;
  readonly backend: BackendClient;
  readonly ledger: Ledger;
  readonly baseUrl: string;
  readonly remoteSelfQuotas: readonly DeviceQuota[];
  readonly pushable: readonly DeviceQuota[];
  readonly forcePush: boolean;
}): Effect.Effect<{ readonly state: "failed" | "revoked"; readonly message: string } | undefined> => {
  if (!input.forcePush && sameQuotaRows(input.pushable, input.remoteSelfQuotas)) {
    return Effect.succeed(undefined);
  }
  if (input.pushable.length === 0 && input.remoteSelfQuotas.length === 0) {
    return Effect.succeed(undefined);
  }
  return Effect.gen(function* () {
    const tokenOutcome = yield* outcomeOf(input.secrets.read(input.ledger.meta.deviceId));
    if (tokenOutcome.kind === "error") {
      return tokenOutcome.error._tag === "StoreBinaryMissing"
        ? undefined
        : { state: "failed" as const, message: tokenOutcome.error.message };
    }
    const token = tokenOutcome.value;
    if (token === undefined || token === "") {
      return undefined;
    }
    const error = yield* pushQuotasWithToken(
      input.backend,
      input.ledger,
      input.baseUrl,
      token,
      input.pushable,
      input.remoteSelfQuotas
    );
    return error === undefined ? undefined : toQuotaSyncFailure(error);
  });
};

/** Syncs quota snapshots best-effort; older Workers without `/v1/quotas` answer 404 and are skipped cleanly. */
const syncQuotasBestEffort = (
  backend: BackendClient,
  ledger: Ledger,
  baseUrl: string,
  token: string,
  revokedIds: ReadonlySet<string>,
  skipPush: boolean
): Effect.Effect<
  { remoteSelfQuotas?: DeviceQuota[]; quotaError?: BackendCallFailure; pushError?: BackendCallFailure },
  LedgerUnreadable
> =>
  Effect.gen(function* () {
    const deviceId = ledger.meta.deviceId;
    if (revokedIds.size > 0) {
      const storedRemote = (yield* ledger.readQuotas()).filter((row) => row.deviceId !== deviceId);
      const activeStored = storedRemote.filter((row) => !revokedIds.has(row.deviceId));
      if (activeStored.length !== storedRemote.length) {
        yield* ledger.replaceRemoteQuotas(activeStored);
      }
    }
    const pulled = yield* outcomeOf(backend.pullQuotas(baseUrl, token));
    if (pulled.kind === "error") {
      return { quotaError: pulled.error };
    }
    if (pulled.value === undefined) {
      return {};
    }
    yield* ledger.setQuotaSalt(pulled.value.quotaSalt);
    const activePulled = pulled.value.quotas.filter((row) => !revokedIds.has(row.deviceId));
    const remoteSelfQuotas = activePulled.filter((row) => row.deviceId === deviceId);
    yield* ledger.replaceRemoteQuotas(activePulled.filter((row) => row.deviceId !== deviceId));
    if (skipPush) {
      return { remoteSelfQuotas };
    }
    const refreshedLocal = (yield* ledger.readQuotas()).filter((row) => row.deviceId === deviceId);
    const pushError = yield* pushQuotasWithToken(
      backend,
      ledger,
      baseUrl,
      token,
      selectPushableQuotas(refreshedLocal),
      remoteSelfQuotas
    );
    return pushError === undefined ? { remoteSelfQuotas } : { remoteSelfQuotas, pushError };
  });

const toSyncReport = (
  base: { readonly pushed: number; readonly pulled: number; readonly at: string },
  quotaSync: {
    readonly remoteSelfQuotas?: DeviceQuota[];
    readonly quotaError?: BackendCallFailure;
    readonly pushError?: BackendCallFailure;
  },
  reportFor: (error: BackendCallFailure) => SyncReport
): SyncReport => {
  if (quotaSync.quotaError !== undefined) {
    return reportFor(quotaSync.quotaError);
  }
  if (quotaSync.pushError !== undefined) {
    return reportFor(quotaSync.pushError);
  }
  return quotaSync.remoteSelfQuotas === undefined
    ? { state: "ok", ...base }
    : { state: "ok", ...base, remoteSelfQuotas: quotaSync.remoteSelfQuotas };
};

export const synchronize = (
  input: SyncInput & {
    readonly secrets: SecretStore;
    readonly backend: BackendClient;
    readonly ledger: Ledger;
  }
): Effect.Effect<SyncReport, ConfigInvalid | LedgerUnreadable> =>
  Effect.gen(function* () {
    const config = yield* readConfig(input.platform, input.dataDir);
    // Unpaired runs, including the bundle tests, must not start `security`. The URL is checked first.
    if (config.backendUrl === undefined) {
      return { state: "unpaired", pushed: 0, pulled: 0, at: null };
    }
    const read = yield* outcomeOf(input.secrets.read(input.ledger.meta.deviceId));
    // A missing item is "not paired". A missing store program is also unpaired, but the item may still be
    // stored, so the reason says it was not deleted. A keychain that cannot be read is a failed sync: the
    // snapshot is still written, and the `keychain` failure code stays for pair, unpair and doctor.
    if (read.kind === "error") {
      if (read.error._tag === "StoreBinaryMissing") {
        return {
          state: "unpaired",
          pushed: 0,
          pulled: 0,
          at: null,
          message: storeProgramMissingNotice(read.error.command)
        };
      }
      return {
        state: "failed",
        pushed: 0,
        pulled: 0,
        at: new Date(input.platform.clock.now()).toISOString(),
        message: read.error.message
      };
    }
    const token = read.value;
    if (token === undefined) {
      return { state: "unpaired", pushed: 0, pulled: 0, at: null };
    }
    const at = new Date(input.platform.clock.now()).toISOString();
    const baseUrl = config.backendUrl;
    const deviceId = input.ledger.meta.deviceId;
    let pushed = 0;
    let pulled = 0;
    const reportFor = (error: BackendCallFailure): SyncReport => ({
      state: error._tag === "BackendUnauthorized" ? "revoked" : "failed",
      pushed,
      pulled,
      at,
      message: error.message
    });

    let batch = yield* input.ledger.readDirtyBuckets(PUSH_BATCH);
    while (batch.length > 0) {
      const outcome = yield* outcomeOf(
        input.backend.pushBuckets(
          baseUrl,
          token,
          deviceId,
          batch.map((row) => toBucket(deviceId, row))
        )
      );
      if (outcome.kind === "error") {
        return reportFor(outcome.error);
      }
      yield* input.ledger.clearDirty(batch.map((row) => ({ hour: row.hour, agent: row.agent, model: row.model })));
      pushed += batch.length;
      if (batch.length < PUSH_BATCH) {
        break;
      }
      batch = yield* input.ledger.readDirtyBuckets(PUSH_BATCH);
    }

    const limit = input.pullLimit ?? DEFAULT_PULL_LIMIT;
    let after = input.ledger.meta.pullCursor;
    for (;;) {
      const outcome = yield* outcomeOf(input.backend.pullBuckets(baseUrl, token, after, limit));
      if (outcome.kind === "error") {
        return reportFor(outcome.error);
      }
      const page = outcome.value;
      // Applied before the upsert: a page that does not advance the cursor is not stored and not retried.
      if (page.next !== null && page.next <= after) {
        return reportFor(
          new BackendInvalidResponse({
            message: `the backend returned a pull page whose next ${page.next} is not past after ${after}`
          })
        );
      }
      const seq = page.next ?? after;
      const rows: RemoteBucketRow[] = [];
      for (const bucket of page.buckets) {
        if (bucket.deviceId === deviceId) {
          continue;
        }
        rows.push({ ...bucket, seq });
      }
      if (rows.length > 0) {
        yield* input.ledger.upsertRemoteBuckets(rows);
      }
      pulled += rows.length;
      if (page.next === null) {
        break;
      }
      yield* input.ledger.setPullCursor(page.next);
      after = page.next;
    }

    const listed = yield* outcomeOf(input.backend.listDevices(baseUrl, token));
    if (listed.kind === "error") {
      return reportFor(listed.error);
    }
    const devices: RemoteDeviceRow[] = listed.value.map((device) => ({
      id: device.id,
      name: device.name,
      lastPushAt: device.lastPushAt === null ? null : Date.parse(device.lastPushAt),
      revoked: device.revoked
    }));
    yield* input.ledger.replaceRemoteDevices(devices);
    const revokedIds = new Set(devices.filter((device) => device.revoked).map((device) => device.id));
    const quotaSync = yield* syncQuotasBestEffort(
      input.backend,
      input.ledger,
      baseUrl,
      token,
      revokedIds,
      input.skipQuotaPush === true
    );
    return toSyncReport({ pushed, pulled, at }, quotaSync, reportFor);
  });
