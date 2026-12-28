import type { Platform } from "@rivus/agent-kit/platform";
import type { Bucket } from "@rivus/snorlax-protocol";
import type { Context } from "effect";
import { Effect } from "effect";

import type { BucketRow, RemoteBucketRow, RemoteDeviceRow } from "../../core/buckets/buckets.ts";
import { sameQuotaRows, selectPushableQuotas } from "../../core/quotas/quotas.ts";
import { readConfig, type ConfigInvalid, type QuotasConfig } from "../../modules/config/config.ts";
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
  /** Incremental scan agents from this run, passed into `probeQuotas`. */
  readonly scannedAgents?: ReadonlySet<string>;
  /** Probes local quotas after remote `quotaSalt` and snapshots are pulled (or on offline/unpaired runs). */
  readonly probeQuotas?: (
    ledger: Ledger,
    quotasConfig: QuotasConfig | undefined,
    scannedAgents: ReadonlySet<string>
  ) => Effect.Effect<boolean, LedgerUnreadable>;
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

/**
 * Syncs quota snapshots (pull -> optional probe -> push if changed). Older Workers without
 * `/v1/quotas` return 404, which is tolerated cleanly while still running the local probe.
 */
const syncQuotas = (
  backend: BackendClient,
  ledger: Ledger,
  baseUrl: string,
  token: string,
  revokedIds: ReadonlySet<string>,
  runProbe: () => Effect.Effect<boolean, LedgerUnreadable>
): Effect.Effect<BackendCallFailure | undefined, LedgerUnreadable> =>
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
      yield* runProbe();
      return pulled.error;
    }
    if (pulled.value === undefined) {
      yield* runProbe();
      return undefined;
    }

    yield* ledger.setQuotaSalt(pulled.value.quotaSalt);
    const activePulled = pulled.value.quotas.filter((row) => !revokedIds.has(row.deviceId));
    const remoteSelf = activePulled.filter((row) => row.deviceId === deviceId);
    yield* ledger.replaceRemoteQuotas(activePulled.filter((row) => row.deviceId !== deviceId));

    const localChanged = yield* runProbe();
    const pushable = selectPushableQuotas((yield* ledger.readQuotas()).filter((row) => row.deviceId === deviceId));
    if ((!localChanged && sameQuotaRows(pushable, remoteSelf)) || (pushable.length === 0 && remoteSelf.length === 0)) {
      return undefined;
    }
    const pushed = yield* outcomeOf(backend.pushQuotas(baseUrl, token, deviceId, pushable));
    if (pushed.kind === "error") {
      return pushed.error;
    }
    if (pushed.value !== undefined) {
      yield* ledger.setQuotaSalt(pushed.value.quotaSalt);
    }
    return undefined;
  });

/**
 * Push, pull, refresh devices, then sync quotas (pull -> optional probe -> push if changed).
 * Runs after the scan commits and before the snapshot, on the caller's ledger lock. No SQLite
 * transaction stays open across HTTP, and a batch's dirty flag clears only after HTTP 200.
 */
export const synchronize = (
  input: SyncInput & {
    readonly secrets: SecretStore;
    readonly backend: BackendClient;
    readonly ledger: Ledger;
  }
): Effect.Effect<SyncReport, ConfigInvalid | LedgerUnreadable> =>
  Effect.gen(function* () {
    const config = yield* readConfig(input.platform, input.dataDir);
    const runProbe = (): Effect.Effect<boolean, LedgerUnreadable> =>
      input.probeQuotas === undefined
        ? Effect.succeed(false)
        : input.probeQuotas(input.ledger, config.quotas, input.scannedAgents ?? new Set());

    // Unpaired runs, including the bundle tests, must not start `security`. The URL is checked first.
    if (config.backendUrl === undefined) {
      yield* runProbe();
      return { state: "unpaired", pushed: 0, pulled: 0, at: null };
    }
    const read = yield* outcomeOf(input.secrets.read(input.ledger.meta.deviceId));
    if (read.kind === "error") {
      yield* runProbe();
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
      yield* runProbe();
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
    const failAfterProbe = (error: BackendCallFailure) => Effect.as(runProbe(), reportFor(error));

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
        return yield* failAfterProbe(outcome.error);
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
        return yield* failAfterProbe(outcome.error);
      }
      const page = outcome.value;
      // Applied before the upsert: a page that does not advance the cursor is not stored and not retried.
      if (page.next !== null && page.next <= after) {
        return yield* failAfterProbe(
          new BackendInvalidResponse({
            message: `the backend returned a pull page whose next ${page.next} is not past after ${after}`
          })
        );
      }
      const seq = page.next ?? after;
      const rows: RemoteBucketRow[] = [];
      for (const bucket of page.buckets) {
        if (bucket.deviceId !== deviceId) {
          rows.push({ ...bucket, seq });
        }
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
      return yield* failAfterProbe(listed.error);
    }
    const devices: RemoteDeviceRow[] = listed.value.map((device) => ({
      id: device.id,
      name: device.name,
      lastPushAt: device.lastPushAt === null ? null : Date.parse(device.lastPushAt),
      revoked: device.revoked
    }));
    yield* input.ledger.replaceRemoteDevices(devices);

    const revokedIds = new Set(devices.filter((device) => device.revoked).map((device) => device.id));
    const quotaError = yield* syncQuotas(input.backend, input.ledger, baseUrl, token, revokedIds, runProbe);
    return quotaError === undefined ? { state: "ok", pushed, pulled, at } : reportFor(quotaError);
  });
