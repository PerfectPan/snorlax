import { join } from "node:path";

import type { Platform } from "@rivus/agent-kit/platform";
import type { SqliteDatabase } from "./sqlite.ts";
import { Data, Effect } from "effect";
import * as z from "zod/mini";

import { errorMessage } from "../../core/error-message/error-message.ts";
import { concatChunks } from "../read-text-file/read-text-file.ts";

/**
 * The ledger's schema history. `PRAGMA user_version` holds the version a database is on; every
 * entry older than the database's version has run already. Migrations are forward-only: a database on a newer
 * version than this build refuses to open instead of being downgraded.
 */
interface AddColumn {
  readonly table: string;
  readonly column: string;
  readonly definition: string;
}

interface Migration {
  readonly version: number;
  readonly sql: readonly string[];
  readonly addColumns?: readonly AddColumn[];
}

const tableInfoRowSchema = z.object({ name: z.string() });

/**
 * Version 1 is the whole initial schema. The `remote_*` tables stay empty until sync arrives but
 * exist from the start, so a later migration only adds columns. `IF NOT EXISTS` keeps the
 * statements idempotent for a database that predates `user_version` bookkeeping.
 */
const MIGRATIONS: readonly Migration[] = [
  {
    version: 1,
    sql: [
      `CREATE TABLE IF NOT EXISTS meta (
         id                    INTEGER PRIMARY KEY CHECK (id = 0),
         device_id             TEXT NOT NULL,
         device_name           TEXT,
         last_scan_completed_at INTEGER,
         pull_cursor           INTEGER NOT NULL DEFAULT 0,
         pricing_version       TEXT
       )`,
      `CREATE TABLE IF NOT EXISTS scan_state (
         id    INTEGER PRIMARY KEY CHECK (id = 0),
         state TEXT NOT NULL
       )`,
      `CREATE TABLE IF NOT EXISTS buckets (
         hour                INTEGER NOT NULL,
         agent               TEXT    NOT NULL,
         model               TEXT    NOT NULL,
         input_tokens        INTEGER NOT NULL,
         cache_read_tokens   INTEGER NOT NULL,
         cache_write_tokens  INTEGER NOT NULL,
         output_tokens       INTEGER NOT NULL,
         reasoning_tokens    INTEGER NOT NULL,
         requests            INTEGER NOT NULL,
         sessions_started    INTEGER NOT NULL,
         cost_usd            REAL    NOT NULL,
         unpriced_requests   INTEGER NOT NULL,
         dirty               INTEGER NOT NULL DEFAULT 0,
         PRIMARY KEY (hour, agent, model)
       )`,
      `CREATE TABLE IF NOT EXISTS remote_buckets (
         device_id           TEXT    NOT NULL,
         hour                INTEGER NOT NULL,
         agent               TEXT    NOT NULL,
         model               TEXT    NOT NULL,
         input_tokens        INTEGER NOT NULL,
         cache_read_tokens   INTEGER NOT NULL,
         cache_write_tokens  INTEGER NOT NULL,
         output_tokens       INTEGER NOT NULL,
         reasoning_tokens    INTEGER NOT NULL,
         requests            INTEGER NOT NULL,
         sessions_started    INTEGER NOT NULL,
         cost_usd            REAL    NOT NULL,
         unpriced_requests   INTEGER NOT NULL,
         seq                 INTEGER NOT NULL,
         PRIMARY KEY (device_id, hour, agent, model)
       )`,
      `CREATE TABLE IF NOT EXISTS remote_devices (
         id            TEXT PRIMARY KEY,
         name          TEXT NOT NULL,
         last_push_at  INTEGER,
         revoked       INTEGER NOT NULL DEFAULT 0
       )`,
      `CREATE TABLE IF NOT EXISTS sessions_seen (
         agent      TEXT    NOT NULL,
         session_id TEXT    NOT NULL,
         first_hour INTEGER NOT NULL,
         PRIMARY KEY (agent, session_id)
       )`
    ]
  },
  {
    version: 2,
    sql: [],
    // Why: SQLite has no ADD COLUMN IF NOT EXISTS; checking table_info keeps re-running from user_version 0 idempotent.
    addColumns: [
      { table: "buckets", column: "timed_output_tokens", definition: "INTEGER NOT NULL DEFAULT 0" },
      { table: "buckets", column: "duration_ms", definition: "REAL NOT NULL DEFAULT 0" },
      { table: "buckets", column: "timed_requests", definition: "INTEGER NOT NULL DEFAULT 0" },
      { table: "remote_buckets", column: "timed_output_tokens", definition: "INTEGER NOT NULL DEFAULT 0" },
      { table: "remote_buckets", column: "duration_ms", definition: "REAL NOT NULL DEFAULT 0" },
      { table: "remote_buckets", column: "timed_requests", definition: "INTEGER NOT NULL DEFAULT 0" }
    ]
  },
  {
    version: 3,
    sql: [
      `CREATE TABLE IF NOT EXISTS local_quotas (
         provider      TEXT NOT NULL,
         account_key   TEXT NOT NULL,
         label         TEXT,
         plan          TEXT,
         status        TEXT NOT NULL,
         error_code    TEXT,
         observed_at   TEXT NOT NULL,
         windows_json  TEXT NOT NULL,
         balances_json TEXT NOT NULL,
         PRIMARY KEY (provider, account_key)
       )`,
      `CREATE TABLE IF NOT EXISTS remote_quotas (
         device_id     TEXT NOT NULL,
         provider      TEXT NOT NULL,
         account_key   TEXT NOT NULL,
         label         TEXT,
         plan          TEXT,
         status        TEXT NOT NULL,
         error_code    TEXT,
         observed_at   TEXT NOT NULL,
         windows_json  TEXT NOT NULL,
         balances_json TEXT NOT NULL,
         PRIMARY KEY (device_id, provider, account_key)
       )`
    ],
    addColumns: [{ table: "meta", column: "quota_salt", definition: "TEXT" }]
  }
];

/**
 * The schema version this build writes; the last entry of `MIGRATIONS`.
 *
 * @internal
 */
export const SCHEMA_VERSION = MIGRATIONS.at(-1)?.version ?? 0;

/** How many `ledger.db.bak-v*` files the data directory keeps. */
const BACKUPS_KEPT = 2;

const backupName = (version: number): string => `ledger.db.bak-v${version}`;

const BACKUP_PATTERN = /^ledger\.db\.bak-v(\d+)$/;

export interface LedgerBackup {
  readonly version: number;
  readonly path: string;
}

/** @internal */
export async function listBackups(fs: Platform["fs"], dataDir: string): Promise<LedgerBackup[]> {
  const entries = await fs.list(dataDir);
  return entries
    .flatMap((entry) => {
      const match = BACKUP_PATTERN.exec(entry.name);
      return match === null || match[1] === undefined
        ? []
        : [{ version: Number(match[1]), path: join(dataDir, entry.name) }];
    })
    .sort((a, b) => a.version - b.version);
}

/**
 * Copies the database to `ledger.db.bak-v<version>` before it is migrated, then keeps only the newest
 * `BACKUPS_KEPT` backups by version. Copying goes through the platform (read plus atomic write), so a test
 * platform sees it like any other write.
 */
async function backupLedger(
  fs: Platform["fs"],
  dataDir: string,
  ledgerPath: string,
  version: number
): Promise<LedgerBackup> {
  const chunks: Uint8Array[] = [];
  for await (const chunk of fs.read(ledgerPath)) {
    chunks.push(chunk);
  }
  const bytes = concatChunks(chunks);
  const backup: LedgerBackup = { version, path: join(dataDir, backupName(version)) };
  await fs.writeAtomic(backup.path, bytes);
  for (const old of (await listBackups(fs, dataDir)).slice(0, -BACKUPS_KEPT)) {
    await fs.remove(old.path);
  }
  return backup;
}

const applyAddColumns = (db: SqliteDatabase, addColumns: readonly AddColumn[]): void => {
  const cache = new Map<string, Set<string>>();
  for (const add of addColumns) {
    let existing = cache.get(add.table);
    if (existing === undefined) {
      const rows = db.prepare(`PRAGMA table_info(${add.table})`).all();
      existing = new Set(rows.map((row) => z.parse(tableInfoRowSchema, row).name));
      cache.set(add.table, existing);
    }
    if (!existing.has(add.column)) {
      db.exec(`ALTER TABLE ${add.table} ADD COLUMN ${add.column} ${add.definition}`);
      existing.add(add.column);
    }
  }
};

/** Runs every migration newer than `from` inside one transaction, ending at `SCHEMA_VERSION`. */
function runMigrations(db: SqliteDatabase, from: number, sqlByVersion = MIGRATIONS): void {
  const pending = sqlByVersion.filter((migration) => migration.version > from);
  if (pending.length === 0) {
    return;
  }
  db.exec("BEGIN IMMEDIATE");
  try {
    for (const migration of pending) {
      for (const statement of migration.sql) {
        db.exec(statement);
      }
      if (migration.addColumns !== undefined) {
        applyAddColumns(db, migration.addColumns);
      }
      db.exec(`PRAGMA user_version = ${migration.version}`);
    }
    db.exec("COMMIT");
  } catch (error) {
    db.exec("ROLLBACK");
    throw error;
  }
}

/** The database is on a newer schema version than this build knows; it is left as it is. */
export class LedgerSchemaTooNew extends Data.TaggedError("LedgerSchemaTooNew")<{ readonly message: string }> {}

/** The copy taken before a migration could not be written, so the migration did not run. */
export class LedgerBackupFailed extends Data.TaggedError("LedgerBackupFailed")<{ readonly message: string }> {}

/**
 * Opens the door for `openLedger`: given the database's `PRAGMA user_version` as `from`, refuses a database from
 * a newer build, and backs up before any migration runs. `isExisting` says whether the database file existed
 * before it was opened; a database this call creates has nothing to back up. A SQLite statement that throws is a
 * defect here; `openLedger` reports it as an unreadable ledger.
 */
export const prepareMigrations = (
  fs: Platform["fs"],
  dataDir: string,
  ledgerPath: string,
  db: SqliteDatabase,
  from: number,
  isExisting: boolean
): Effect.Effect<
  { readonly from: number; readonly backup: LedgerBackup | undefined },
  LedgerSchemaTooNew | LedgerBackupFailed
> =>
  Effect.gen(function* () {
    if (from > SCHEMA_VERSION) {
      return yield* new LedgerSchemaTooNew({
        message: `${ledgerPath} was written by a newer snorlax (schema version ${from}; this build knows ${SCHEMA_VERSION})`
      });
    }
    if (from === SCHEMA_VERSION) {
      return { from, backup: undefined };
    }
    const backup = isExisting
      ? yield* Effect.tryPromise({
          try: () => backupLedger(fs, dataDir, ledgerPath, from),
          catch: (error) =>
            new LedgerBackupFailed({ message: `cannot back up ${ledgerPath} before migrating: ${errorMessage(error)}` })
        })
      : undefined;
    runMigrations(db, from);
    return { from, backup };
  });
