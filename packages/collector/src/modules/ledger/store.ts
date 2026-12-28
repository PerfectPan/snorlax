import { Effect, Exit } from "effect";
import type { DeviceQuota } from "@rivus/snorlax-protocol";

import type {
  AgentHourKey,
  BucketDelta,
  BucketRow,
  RemoteBucketRow,
  RemoteDeviceRow,
  SessionSeenRow
} from "../../core/buckets/buckets.ts";
import { quotaOps } from "./quota-ops.ts";
import {
  bucketFields,
  bucketOf,
  bucketParams,
  bucketRowSchema,
  parseRows,
  remoteBucketRowSchema,
  remoteDeviceRowSchema,
  sessionSeenRowSchema,
  type LedgerMeta,
  type LedgerUnreadable,
  type PersistedScanState
} from "./rows.ts";
import type { PlatformSqlite, SqliteDatabase } from "./sqlite.ts";

const BUCKET_COLUMNS =
  "hour, agent, model, input_tokens, cache_read_tokens, cache_write_tokens, output_tokens, reasoning_tokens, requests, sessions_started, cost_usd, unpriced_requests, timed_output_tokens, duration_ms, timed_requests";

const ZERO_BUCKET_SET =
  "input_tokens = 0, cache_read_tokens = 0, cache_write_tokens = 0, output_tokens = 0, " +
  "reasoning_tokens = 0, requests = 0, sessions_started = 0, cost_usd = 0, unpriced_requests = 0, " +
  "timed_output_tokens = 0, duration_ms = 0, timed_requests = 0, dirty = 1";

/**
 * How long a ledger connection waits for another connection's lock before failing with SQLITE_BUSY. `status` reads
 * without the ledger lock, so its read and a refresh's COMMIT in another process can meet: in the rollback journal
 * the COMMIT waits for open reads to end and a read waits for the COMMIT to finish, neither longer than one
 * statement or one commit. WAL would remove the wait, but every read-only `status` would then create and write
 * `ledger.db-wal` and `-shm`, which a read-only command must not do. `uninstall --data` relies on the rollback journal too:
 * it does not take a WAL `ledger.db` as snorlax's.
 */
const BUSY_TIMEOUT_MS = 5_000;

export const openConnection = (
  sqlite: PlatformSqlite,
  path: string,
  options?: Parameters<PlatformSqlite["open"]>[1]
): SqliteDatabase => {
  const db = sqlite.open(path, options);
  try {
    db.exec(`PRAGMA busy_timeout = ${BUSY_TIMEOUT_MS}`);
  } catch (error) {
    db.close();
    throw error;
  }
  return db;
};

/**
 * The open ledger. Every operation runs on the one connection `openLedger` holds for its scope; the
 * multi-statement writes of a run go inside `transaction`, so a run that fails or is interrupted mid-way leaves
 * the database as it was. A SQLite statement that throws is a defect; a row this build cannot read
 * fails as `LedgerUnreadable`.
 */
export interface Ledger {
  readonly meta: LedgerMeta;
  /** The saved scan state, `undefined` before the first completed scan. */
  readonly scanState: PersistedScanState | undefined;
  /**
   * Runs `body` between `BEGIN IMMEDIATE` and `COMMIT`, rolling back when it fails or is interrupted. The body
   * may wait between statements (the run's scan iterates inside it); nothing else may write meanwhile, which
   * the ledger lock guarantees.
   */
  transaction<A, E, R>(body: Effect.Effect<A, E, R>): Effect.Effect<A, E, R>;
  /** Adds each bucket's numbers into its row and marks the row dirty (absolute totals). */
  addBuckets(buckets: readonly BucketDelta[]): Effect.Effect<void>;
  /** Records sessions first seen in this run; a row that exists already is ignored. */
  addSessionsSeen(sessions: readonly SessionSeenRow[]): Effect.Effect<void>;
  /** Every session the ledger has already counted a session start for, with its first hour. */
  sessionsSeen(): Effect.Effect<SessionSeenRow[], LedgerUnreadable>;
  setScanState(state: unknown): Effect.Effect<void>;
  setLastScanCompleted(atMs: number): Effect.Effect<void>;
  /** Records the version of the pricing table that priced the buckets. */
  setPricingVersion(version: string): Effect.Effect<void>;
  readBuckets(): Effect.Effect<BucketRow[], LedgerUnreadable>;
  readRemoteBuckets(): Effect.Effect<RemoteBucketRow[], LedgerUnreadable>;
  readRemoteDevices(): Effect.Effect<RemoteDeviceRow[], LedgerUnreadable>;
  /** Zeroes every bucket at or after `startHour` and marks it dirty, for `rebuild --prune`. */
  zeroBucketsFrom(startHour: number): Effect.Effect<void>;
  /** Zeroes every model row for each rescanned `(agent, hour)` and marks it dirty, for safe `rebuild`. */
  zeroBucketsForAgentHours(agentHours: readonly AgentHourKey[]): Effect.Effect<void>;
  /** Drops session-first-seen rows at or after `startHour`, for `rebuild --prune`. */
  deleteSessionsSeenFrom(startHour: number): Effect.Effect<void>;
  /** Drops session-first-seen rows whose `(agent, first_hour)` was rescanned, for safe `rebuild`. */
  deleteSessionsSeenForAgentHours(agentHours: readonly AgentHourKey[]): Effect.Effect<void>;
  /** The next dirty rows, oldest hour first, at most `limit`. The upload reads them outside any transaction. */
  readDirtyBuckets(limit: number): Effect.Effect<BucketRow[], LedgerUnreadable>;
  /**
   * Clears `dirty` on exactly these keys. Called only after that batch's push returned 200, in its own
   * transaction, so a failed push leaves the rows dirty.
   */
  clearDirty(keys: readonly { hour: number; agent: string; model: string }[]): Effect.Effect<void>;
  /** Marks every local bucket dirty, so the next sync uploads the whole ledger (`pair`). */
  markAllDirty(): Effect.Effect<void>;
  /** Inserts or replaces pulled rows. `seq` is the page high-water mark the caller stored on each row. */
  upsertRemoteBuckets(rows: readonly RemoteBucketRow[]): Effect.Effect<void>;
  /** Replaces `remote_devices` with the latest `GET /v1/devices` list, including this device. */
  replaceRemoteDevices(devices: readonly RemoteDeviceRow[]): Effect.Effect<void>;
  /** Stores `pull_cursor` after a pull page whose `next` is not null. */
  setPullCursor(cursor: number): Effect.Effect<void>;
  /** Drops remote rows and sets `pull_cursor` back to 0 (`pair`). */
  resetRemote(): Effect.Effect<void>;
  readLocalQuotas(): Effect.Effect<DeviceQuota[], LedgerUnreadable>;
  replaceLocalQuotas(rows: readonly DeviceQuota[]): Effect.Effect<void>;
  readRemoteQuotas(): Effect.Effect<DeviceQuota[], LedgerUnreadable>;
  replaceRemoteQuotas(rows: readonly DeviceQuota[]): Effect.Effect<void>;
  setQuotaSalt(salt: string): Effect.Effect<void>;
}

type WriteTransaction = (body: () => void) => Effect.Effect<void>;

const writeTransactionOf =
  (db: SqliteDatabase): WriteTransaction =>
  (body) =>
    Effect.sync(() => {
      db.exec("BEGIN IMMEDIATE");
      try {
        body();
        db.exec("COMMIT");
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    });

const localBucketOps = (path: string, db: SqliteDatabase) => ({
  addBuckets: (buckets: readonly BucketDelta[]): Effect.Effect<void> =>
    Effect.sync(() => {
      const statement = db.prepare(
        `INSERT INTO buckets (${BUCKET_COLUMNS}, dirty) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
         ON CONFLICT (hour, agent, model) DO UPDATE SET
           input_tokens = input_tokens + excluded.input_tokens,
           cache_read_tokens = cache_read_tokens + excluded.cache_read_tokens,
           cache_write_tokens = cache_write_tokens + excluded.cache_write_tokens,
           output_tokens = output_tokens + excluded.output_tokens,
           reasoning_tokens = reasoning_tokens + excluded.reasoning_tokens,
           requests = requests + excluded.requests,
           sessions_started = sessions_started + excluded.sessions_started,
           cost_usd = cost_usd + excluded.cost_usd,
           unpriced_requests = unpriced_requests + excluded.unpriced_requests,
           timed_output_tokens = timed_output_tokens + excluded.timed_output_tokens,
           duration_ms = duration_ms + excluded.duration_ms,
           timed_requests = timed_requests + excluded.timed_requests,
           dirty = 1`
      );
      for (const bucket of buckets) {
        statement.run(...bucketParams(bucket));
      }
    }),
  addSessionsSeen: (sessions: readonly SessionSeenRow[]): Effect.Effect<void> =>
    Effect.sync(() => {
      const statement = db.prepare(
        "INSERT INTO sessions_seen (agent, session_id, first_hour) VALUES (?, ?, ?) ON CONFLICT (agent, session_id) DO NOTHING"
      );
      for (const session of sessions) {
        statement.run(session.agent, session.sessionId, session.firstHour);
      }
    }),
  sessionsSeen: (): Effect.Effect<SessionSeenRow[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "sessions_seen",
        sessionSeenRowSchema,
        db.prepare("SELECT agent, session_id, first_hour FROM sessions_seen").all()
      )
    ).pipe(
      Effect.map((rows) =>
        rows.map((row): SessionSeenRow => ({
          agent: row.agent,
          sessionId: row.session_id,
          firstHour: row.first_hour
        }))
      )
    ),
  setScanState: (state: unknown): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare(
        "INSERT INTO scan_state (id, state) VALUES (0, ?) ON CONFLICT (id) DO UPDATE SET state = excluded.state"
      ).run(JSON.stringify(state));
    }),
  setLastScanCompleted: (atMs: number): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare("UPDATE meta SET last_scan_completed_at = ? WHERE id = 0").run(atMs);
    }),
  setPricingVersion: (version: string): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare("UPDATE meta SET pricing_version = ? WHERE id = 0").run(version);
    }),
  readBuckets: (): Effect.Effect<BucketRow[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "buckets",
        bucketRowSchema,
        db.prepare(`SELECT ${BUCKET_COLUMNS}, dirty FROM buckets ORDER BY hour, agent, model`).all()
      )
    ).pipe(Effect.map((rows) => rows.map(bucketOf))),
  zeroBucketsFrom: (startHour: number): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare(`UPDATE buckets SET ${ZERO_BUCKET_SET} WHERE hour >= ?`).run(startHour);
    }),
  zeroBucketsForAgentHours: (agentHours: readonly AgentHourKey[]): Effect.Effect<void> =>
    Effect.sync(() => {
      if (agentHours.length === 0) {
        return;
      }
      const statement = db.prepare(`UPDATE buckets SET ${ZERO_BUCKET_SET} WHERE hour = ? AND agent = ?`);
      for (const key of agentHours) {
        statement.run(key.hour, key.agent);
      }
    }),
  deleteSessionsSeenFrom: (startHour: number): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare("DELETE FROM sessions_seen WHERE first_hour >= ?").run(startHour);
    }),
  deleteSessionsSeenForAgentHours: (agentHours: readonly AgentHourKey[]): Effect.Effect<void> =>
    Effect.sync(() => {
      if (agentHours.length === 0) {
        return;
      }
      const statement = db.prepare("DELETE FROM sessions_seen WHERE agent = ? AND first_hour = ?");
      for (const key of agentHours) {
        statement.run(key.agent, key.hour);
      }
    })
});

const remoteSyncOps = (
  path: string,
  db: SqliteDatabase,
  writeTransaction: WriteTransaction,
  updatePullCursor: (cursor: number) => void,
  updateQuotaSalt: (salt: string | null) => void
) => ({
  readRemoteBuckets: (): Effect.Effect<RemoteBucketRow[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "remote_buckets",
        remoteBucketRowSchema,
        db
          .prepare(
            `SELECT device_id, seq, ${BUCKET_COLUMNS} FROM remote_buckets ORDER BY device_id, hour, agent, model`
          )
          .all()
      )
    ).pipe(
      Effect.map((rows) =>
        rows.map((bucket): RemoteBucketRow => ({
          deviceId: bucket.device_id,
          seq: bucket.seq,
          ...bucketFields(bucket)
        }))
      )
    ),
  readRemoteDevices: (): Effect.Effect<RemoteDeviceRow[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "remote_devices",
        remoteDeviceRowSchema,
        db.prepare("SELECT id, name, last_push_at, revoked FROM remote_devices").all()
      )
    ).pipe(
      Effect.map((rows) =>
        rows.map((device): RemoteDeviceRow => ({
          id: device.id,
          name: device.name,
          lastPushAt: device.last_push_at,
          revoked: device.revoked !== 0
        }))
      )
    ),
  readDirtyBuckets: (limit: number): Effect.Effect<BucketRow[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "buckets",
        bucketRowSchema,
        db
          .prepare(`SELECT ${BUCKET_COLUMNS}, dirty FROM buckets WHERE dirty != 0 ORDER BY hour, agent, model LIMIT ?`)
          .all(limit)
      )
    ).pipe(Effect.map((rows) => rows.map(bucketOf))),
  clearDirty: (keys: readonly { hour: number; agent: string; model: string }[]): Effect.Effect<void> => {
    if (keys.length === 0) {
      return Effect.void;
    }
    return writeTransaction(() => {
      const statement = db.prepare("UPDATE buckets SET dirty = 0 WHERE hour = ? AND agent = ? AND model = ?");
      for (const key of keys) {
        statement.run(key.hour, key.agent, key.model);
      }
    });
  },
  markAllDirty: (): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("UPDATE buckets SET dirty = 1").run();
    }),
  upsertRemoteBuckets: (rows: readonly RemoteBucketRow[]): Effect.Effect<void> => {
    if (rows.length === 0) {
      return Effect.void;
    }
    return writeTransaction(() => {
      const statement = db.prepare(
        `INSERT INTO remote_buckets (device_id, ${BUCKET_COLUMNS}, seq) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (device_id, hour, agent, model) DO UPDATE SET
           input_tokens = excluded.input_tokens,
           cache_read_tokens = excluded.cache_read_tokens,
           cache_write_tokens = excluded.cache_write_tokens,
           output_tokens = excluded.output_tokens,
           reasoning_tokens = excluded.reasoning_tokens,
           requests = excluded.requests,
           sessions_started = excluded.sessions_started,
           cost_usd = excluded.cost_usd,
           unpriced_requests = excluded.unpriced_requests,
           timed_output_tokens = excluded.timed_output_tokens,
           duration_ms = excluded.duration_ms,
           timed_requests = excluded.timed_requests,
           seq = excluded.seq`
      );
      for (const row of rows) {
        statement.run(row.deviceId, ...bucketParams(row), row.seq);
      }
    });
  },
  replaceRemoteDevices: (devices: readonly RemoteDeviceRow[]): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM remote_devices").run();
      const statement = db.prepare("INSERT INTO remote_devices (id, name, last_push_at, revoked) VALUES (?, ?, ?, ?)");
      for (const device of devices) {
        statement.run(device.id, device.name, device.lastPushAt, device.revoked ? 1 : 0);
      }
    }),
  setPullCursor: (cursor: number): Effect.Effect<void> =>
    Effect.sync(() => {
      db.prepare("UPDATE meta SET pull_cursor = ? WHERE id = 0").run(cursor);
      updatePullCursor(cursor);
    }),
  resetRemote: (): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM remote_buckets").run();
      db.prepare("DELETE FROM remote_devices").run();
      db.prepare("DELETE FROM remote_quotas").run();
      db.prepare("DELETE FROM local_quotas WHERE account_key LIKE 'acct:%'").run();
      db.prepare("UPDATE meta SET pull_cursor = 0, quota_salt = NULL WHERE id = 0").run();
    }).pipe(
      Effect.tap(() =>
        Effect.sync(() => {
          updatePullCursor(0);
          updateQuotaSalt(null);
        })
      )
    )
});

export const ledgerOn = (
  path: string,
  db: SqliteDatabase,
  meta: LedgerMeta,
  scanState: PersistedScanState | undefined
): Ledger => {
  // `setPullCursor` and `resetRemote` publish the new cursor on this object. The sync loop also keeps its
  // own `after`, so a reader of `ledger.meta` after those calls sees the stored cursor.
  let metaState = meta;
  const writeTransaction = writeTransactionOf(db);
  const updatePullCursor = (cursor: number): void => {
    metaState = { ...metaState, pullCursor: cursor };
  };
  const updateQuotaSalt = (salt: string | null): void => {
    metaState = { ...metaState, quotaSalt: salt };
  };
  return {
    get meta() {
      return metaState;
    },
    scanState,
    transaction: (body) =>
      Effect.acquireUseRelease(
        Effect.sync(() => db.exec("BEGIN IMMEDIATE")),
        () => Effect.tap(body, () => Effect.sync(() => db.exec("COMMIT"))),
        (_, exit) => (Exit.isSuccess(exit) ? Effect.void : Effect.sync(() => db.exec("ROLLBACK")))
      ),
    ...localBucketOps(path, db),
    ...remoteSyncOps(path, db, writeTransaction, updatePullCursor, updateQuotaSalt),
    ...quotaOps(path, db, meta.deviceId, writeTransaction, () => metaState.quotaSalt, updateQuotaSalt)
  };
};
