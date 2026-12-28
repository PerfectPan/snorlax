import type { UsageRecord } from "@rivus/agent-kit/transcript/usage";
import {
  bucketColumnValues,
  quotaAccountKeySchema,
  quotaBalanceSchema,
  quotaErrorCodeSchema,
  quotaProviderIdSchema,
  quotaSafeLabelSchema,
  quotaStatusSchema,
  quotaWindowSchema,
  type DeviceQuota
} from "@rivus/snorlax-protocol";
import { Data, Effect } from "effect";
import * as z from "zod/mini";

import type { BucketDelta, BucketRow } from "../../core/buckets/buckets.ts";
import { errorMessage } from "../../core/error-message/error-message.ts";
import type { SqliteDatabase, SqliteValue } from "./sqlite.ts";

/** The `meta` row; `device_id` is generated once, when the ledger is created. */
export interface LedgerMeta {
  readonly deviceId: string;
  readonly deviceName: string | null;
  readonly lastScanCompletedAt: number | null;
  readonly pullCursor: number;
  readonly pricingVersion: string | null;
  readonly quotaSalt: string | null;
}

/**
 * The persisted scan state (`scan_state`), read back with a schema at the boundary. The shape
 * mirrors the kit's `UsageScanState`; a cursor's `state` is the kit's own opaque JSON — written by this
 * collector from the kit's output and read back leniently by the kit's decoders — so it stays `unknown` here.
 */
export interface PersistedScanState {
  readonly sources: Readonly<Record<string, PersistedScanSource>>;
  readonly requests: Readonly<Record<string, Readonly<Record<string, string>>>>;
}

interface PersistedScanSource {
  readonly agent: string;
  readonly path: string;
  readonly mtimeMs: number;
  readonly cursor?: {
    readonly agent: string;
    readonly offset: number;
    readonly line: number;
    readonly state?: unknown;
    readonly queue?: readonly UsageRecord[];
  };
  readonly mark?: { readonly time: number; readonly count: number };
}

/** The ledger could not be opened, or holds a row or scan state this build cannot read. */
export class LedgerUnreadable extends Data.TaggedError("LedgerUnreadable")<{ readonly message: string }> {}

const usageCountsSchema = z.looseObject({
  inputTokens: z.optional(z.number()),
  outputTokens: z.optional(z.number()),
  totalTokens: z.optional(z.number()),
  cacheReadTokens: z.optional(z.number()),
  cacheWriteTokens: z.optional(z.number()),
  cacheWrite1hTokens: z.optional(z.number()),
  reasoningTokens: z.optional(z.number())
});

const sourcePointerSchema = z.looseObject({
  file: z.string(),
  offset: z.number(),
  length: z.number(),
  line: z.number(),
  codec: z.optional(z.literal("zstd")),
  sqlite: z.optional(
    z.looseObject({
      table: z.string(),
      column: z.string(),
      rowid: z.number()
    })
  )
});

const costSourceSchema = z.union([z.literal("agent"), z.literal("pricing-table")]);

const modelUsageSchema = z.looseObject({
  usage: usageCountsSchema,
  modelCalls: z.optional(z.number()),
  costUsd: z.optional(z.number()),
  costSource: z.optional(costSourceSchema)
});

const usageRecordSchema = z.looseObject({
  agent: z.string(),
  sessionId: z.string(),
  agentLaneId: z.optional(z.string()),
  granularity: z.union([z.literal("request"), z.literal("turn"), z.literal("session")]),
  modelCalls: z.optional(z.number()),
  requestId: z.optional(z.string()),
  responseId: z.optional(z.string()),
  timestamp: z.number(),
  model: z.optional(z.string()),
  provider: z.optional(z.string()),
  usage: usageCountsSchema,
  durationMs: z.optional(z.number()),
  usageByModel: z.optional(z.record(z.string(), modelUsageSchema)),
  costUsd: z.optional(z.number()),
  costSource: z.optional(costSourceSchema),
  pricingMultiplier: z.optional(z.number()),
  source: sourcePointerSchema
});

const scanCursorSchema = z.looseObject({
  agent: z.string(),
  offset: z.number(),
  line: z.number(),
  state: z.optional(z.unknown()),
  queue: z.optional(z.array(usageRecordSchema))
});

// Loose at every level: the state returns to the kit's decoders, so fields a newer kit adds must survive
// this build's read-back instead of being stripped.
const scanStateSchema = z.looseObject({
  sources: z.record(
    z.string(),
    z.looseObject({
      agent: z.string(),
      path: z.string(),
      mtimeMs: z.number(),
      cursor: z.optional(scanCursorSchema),
      mark: z.optional(z.looseObject({ time: z.number(), count: z.number() }))
    })
  ),
  requests: z.record(z.string(), z.record(z.string(), z.string()))
});

// The ledger rows are unknown data at the read boundary: every table is parsed through a schema, and a row
// this build cannot read fails as `LedgerUnreadable` naming the table (AGENTS.md).
const metaRowSchema = z.object({
  device_id: z.string(),
  device_name: z.nullable(z.string()),
  last_scan_completed_at: z.nullable(z.number()),
  pull_cursor: z.number(),
  pricing_version: z.nullable(z.string()),
  quota_salt: z.optional(z.nullable(z.string()))
});

/** The bucket columns `buckets` and `remote_buckets` share. */
const bucketColumnsSchema = {
  hour: z.number(),
  agent: z.string(),
  model: z.string(),
  input_tokens: z.number(),
  cache_read_tokens: z.number(),
  cache_write_tokens: z.number(),
  output_tokens: z.number(),
  reasoning_tokens: z.number(),
  requests: z.number(),
  sessions_started: z.number(),
  cost_usd: z.number(),
  unpriced_requests: z.number(),
  timed_output_tokens: z.number(),
  duration_ms: z.number(),
  timed_requests: z.number()
};

export const bucketRowSchema = z.object({ ...bucketColumnsSchema, dirty: z.number() });
export const remoteBucketRowSchema = z.object({ device_id: z.string(), seq: z.number(), ...bucketColumnsSchema });
export const sessionSeenRowSchema = z.object({ agent: z.string(), session_id: z.string(), first_hour: z.number() });
export const remoteDeviceRowSchema = z.object({
  id: z.string(),
  name: z.string(),
  last_push_at: z.nullable(z.number()),
  revoked: z.number()
});

export const quotaRowSchema = z.object({
  device_id: z.string(),
  provider: quotaProviderIdSchema,
  account_key: quotaAccountKeySchema,
  label: z.nullable(quotaSafeLabelSchema),
  plan: z.nullable(quotaSafeLabelSchema),
  status: quotaStatusSchema,
  error_code: z.nullable(quotaErrorCodeSchema),
  observed_at: z.string(),
  windows_json: z.string(),
  balances_json: z.string()
});
const quotaWindowsArraySchema = z.array(quotaWindowSchema);
const quotaBalancesArraySchema = z.array(quotaBalanceSchema);

const scanStateRowSchema = z.object({ state: z.string() });
const userVersionSchema = z.object({ user_version: z.number() });

export const cannotOpen = (path: string, error: unknown): LedgerUnreadable =>
  new LedgerUnreadable({ message: `cannot open the ledger ${path}: ${errorMessage(error)}` });

const unreadableRow = (path: string, table: string, error: z.core.$ZodError): LedgerUnreadable =>
  new LedgerUnreadable({
    message: `${path}: the ledger's ${table} table holds a row this build cannot read: ${z.prettifyError(error)}`
  });

/** Parses a table's rows, failing on the first row this build cannot read. */
export const parseRows = <S extends z.core.$ZodType>(
  path: string,
  table: string,
  schema: S,
  rows: readonly unknown[]
): Effect.Effect<z.output<S>[], LedgerUnreadable> => {
  const parsed: z.output<S>[] = [];
  for (const row of rows) {
    const result = z.safeParse(schema, row);
    if (!result.success) {
      return Effect.fail(unreadableRow(path, table, result.error));
    }
    parsed.push(result.data);
  }
  return Effect.succeed(parsed);
};

export const readMeta = (path: string, db: SqliteDatabase): Effect.Effect<LedgerMeta, LedgerUnreadable> =>
  Effect.suspend(() => {
    const row = db.prepare("SELECT * FROM meta WHERE id = 0").get();
    if (row === undefined) {
      return Effect.fail(new LedgerUnreadable({ message: "the ledger's meta row is missing; run snorlax doctor" }));
    }
    const parsed = z.safeParse(metaRowSchema, row);
    if (!parsed.success) {
      return Effect.fail(unreadableRow(path, "meta", parsed.error));
    }
    const meta = parsed.data;
    return Effect.succeed({
      deviceId: meta.device_id,
      deviceName: meta.device_name,
      lastScanCompletedAt: meta.last_scan_completed_at,
      pullCursor: meta.pull_cursor,
      pricingVersion: meta.pricing_version,
      quotaSalt: meta.quota_salt ?? null
    });
  });

/** The schema version the database is on. */
export const readUserVersion = (path: string, db: SqliteDatabase): Effect.Effect<number, LedgerUnreadable> =>
  Effect.suspend(() => {
    const parsed = z.safeParse(userVersionSchema, db.prepare("PRAGMA user_version").get());
    return parsed.success
      ? Effect.succeed(parsed.data.user_version)
      : Effect.fail(
          new LedgerUnreadable({
            message: `${path}: the ledger's user_version pragma holds a value this build cannot read: ${z.prettifyError(parsed.error)}`
          })
        );
  });

/** The snake_case row's bucket fields, as the domain names them; the row's own extras stay with it. */
export const bucketFields = (bucket: Omit<z.output<typeof bucketRowSchema>, "dirty">) => ({
  hour: bucket.hour,
  agent: bucket.agent,
  model: bucket.model,
  inputTokens: bucket.input_tokens,
  cacheReadTokens: bucket.cache_read_tokens,
  cacheWriteTokens: bucket.cache_write_tokens,
  outputTokens: bucket.output_tokens,
  reasoningTokens: bucket.reasoning_tokens,
  requests: bucket.requests,
  sessionsStarted: bucket.sessions_started,
  costUsd: bucket.cost_usd,
  unpricedRequests: bucket.unpriced_requests,
  timedOutputTokens: bucket.timed_output_tokens,
  durationMs: bucket.duration_ms,
  timedRequests: bucket.timed_requests
});

export const bucketOf = (bucket: z.output<typeof bucketRowSchema>): BucketRow => ({
  ...bucketFields(bucket),
  dirty: bucket.dirty !== 0
});

export const quotaOf = (
  path: string,
  row: z.output<typeof quotaRowSchema>
): Effect.Effect<DeviceQuota, LedgerUnreadable> =>
  Effect.try({
    try: () => ({
      deviceId: row.device_id,
      provider: row.provider,
      accountKey: row.account_key,
      label: row.label,
      plan: row.plan,
      status: row.status,
      errorCode: row.error_code,
      observedAt: row.observed_at,
      windows: z.parse(quotaWindowsArraySchema, JSON.parse(row.windows_json)),
      balances: z.parse(quotaBalancesArraySchema, JSON.parse(row.balances_json))
    }),
    catch: (error) =>
      new LedgerUnreadable({
        message: `${path}: the ledger's quotas table holds unreadable quota JSON: ${errorMessage(error)}`
      })
  });

export const bucketParams = (bucket: BucketDelta): SqliteValue[] => bucketColumnValues(bucket);

const parseScanState = (path: string, raw: string): Effect.Effect<PersistedScanState, LedgerUnreadable> =>
  Effect.gen(function* () {
    const json = yield* Effect.try({
      try: (): unknown => JSON.parse(raw),
      catch: (error) =>
        new LedgerUnreadable({ message: `${path} holds a scan state that is not JSON: ${errorMessage(error)}` })
    });
    const parsed = z.safeParse(scanStateSchema, json);
    if (!parsed.success) {
      return yield* new LedgerUnreadable({
        message: `${path} holds a scan state this build cannot read: ${z.prettifyError(parsed.error)}`
      });
    }
    return parsed.data;
  });

/** The saved scan state, `undefined` before the first completed scan. */
export const readScanState = (
  path: string,
  db: SqliteDatabase
): Effect.Effect<PersistedScanState | undefined, LedgerUnreadable> =>
  Effect.suspend(() => {
    const row = db.prepare("SELECT state FROM scan_state WHERE id = 0").get();
    if (row === undefined) {
      return Effect.succeed(undefined);
    }
    const parsed = z.safeParse(scanStateRowSchema, row);
    return parsed.success
      ? parseScanState(path, parsed.data.state)
      : Effect.fail(unreadableRow(path, "scan_state", parsed.error));
  });
