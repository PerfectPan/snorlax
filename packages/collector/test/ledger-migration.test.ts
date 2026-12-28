import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";

import { Effect } from "effect";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from "vite-plus/test";

import { createNodePlatform } from "@rivus/agent-kit/node";

import { listBackups, SCHEMA_VERSION } from "../src/modules/ledger/migrations.ts";
import { ledgerPath, LedgerSchemaTooNew, readLedgerStatus } from "../src/modules/ledger/ledger.ts";
import { readLedger } from "./fixtures/flows.ts";

/**
 * The ledger's forward-only migrations and backups: a fresh data directory creates the
 * schema without a backup, a database on an older `user_version` is backed up to
 * `ledger.db.bak-v<old>` and migrated with its data intact, only the latest two backups are kept, and a
 * newer schema refuses to open. A real temporary directory with the Node platform; no agent home is read.
 */

let dataDir: string;

const nodePlatform = createNodePlatform({
  home: "/tmp",
  env: { PATH: "/usr/bin:/bin" }
});
const { fs, sqlite } = nodePlatform;
if (sqlite === undefined) {
  throw new Error("the agent-kit Node platform must provide SQLite");
}
const platform = { fs, sqlite };

const open = () => readLedger(platform, dataDir, Effect.succeed);

const userVersion = (): number => {
  const db = new DatabaseSync(ledgerPath(dataDir));
  try {
    return Number(db.prepare("PRAGMA user_version").get()?.user_version ?? 0);
  } finally {
    db.close();
  }
};

const setUserVersion = (version: number): void => {
  const db = new DatabaseSync(ledgerPath(dataDir));
  try {
    db.exec(`PRAGMA user_version = ${version}`);
  } finally {
    db.close();
  }
};

beforeAll(async () => {
  dataDir = await mkdtemp(join(tmpdir(), "snorlax-migrate-"));
});

afterAll(async () => {
  await rm(dataDir, { recursive: true, force: true });
});

describe("a fresh data directory", () => {
  it("creates the schema, a device id and no backup", async () => {
    const ledger = await open();
    expect(userVersion()).toBe(SCHEMA_VERSION);
    expect(ledger.meta.deviceId).toMatch(/^[0-9a-f-]{36}$/);
    expect(ledger.meta.lastScanCompletedAt).toBe(null);
    expect(ledger.meta.pullCursor).toBe(0);
    expect(ledger.meta.pricingVersion).toBe(null);
    expect(await listBackups(platform.fs, dataDir)).toEqual([]);
  });

  it("keeps the device id and the schema version on reopening", async () => {
    const first = await open();
    const deviceId = first.meta.deviceId;

    const second = await open();
    expect(second.meta.deviceId).toBe(deviceId);
    expect(userVersion()).toBe(SCHEMA_VERSION);
    expect(await listBackups(platform.fs, dataDir)).toEqual([]);
  });
});

describe("a database on an older schema version", () => {
  it("is backed up as bak-v<old> and migrated with its data intact", async () => {
    const ledger = await readLedger(platform, dataDir, (opened) =>
      Effect.as(
        opened.transaction(
          opened.addBuckets([
            {
              hour: Date.UTC(2026, 9, 22, 9) / 1000,
              agent: "claude-code",
              model: "claude-opus-5-5",
              inputTokens: 100,
              cacheReadTokens: 0,
              cacheWriteTokens: 0,
              outputTokens: 5,
              reasoningTokens: 0,
              requests: 1,
              sessionsStarted: 1,
              costUsd: 0,
              unpricedRequests: 1,
              timedOutputTokens: 0,
              durationMs: 0,
              timedRequests: 0
            }
          ])
        ),
        opened
      )
    );
    const deviceId = ledger.meta.deviceId;

    // A database that predates version bookkeeping sits on `user_version` 0 with its tables in place.
    setUserVersion(0);
    const migrated = await readLedger(platform, dataDir, (opened) =>
      Effect.map(opened.readBuckets(), (buckets) => ({ meta: opened.meta, buckets }))
    );
    expect(userVersion()).toBe(SCHEMA_VERSION);
    expect(migrated.meta.deviceId).toBe(deviceId);
    expect(migrated.buckets).toHaveLength(1);
    expect((await listBackups(platform.fs, dataDir)).map((backup) => backup.version)).toEqual([0]);
  });

  it("migrates a v1 database to v2 with bak-v1, defaults timing columns to 0, accumulates, zeroes, and syncs remote rows", async () => {
    const v1Dir = await mkdtemp(join(tmpdir(), "snorlax-migrate-v1-"));
    try {
      const hour1 = Date.UTC(2026, 9, 22, 9) / 1000;
      const hour2 = Date.UTC(2026, 9, 22, 10) / 1000;
      const db = new DatabaseSync(ledgerPath(v1Dir));
      try {
        db.exec(`
          CREATE TABLE meta (
            id INTEGER PRIMARY KEY CHECK (id = 0),
            device_id TEXT NOT NULL,
            device_name TEXT,
            last_scan_completed_at INTEGER,
            pull_cursor INTEGER NOT NULL DEFAULT 0,
            pricing_version TEXT
          );
          CREATE TABLE scan_state (id INTEGER PRIMARY KEY CHECK (id = 0), state TEXT NOT NULL);
          CREATE TABLE buckets (
            hour INTEGER NOT NULL,
            agent TEXT NOT NULL,
            model TEXT NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            cache_write_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            reasoning_tokens INTEGER NOT NULL,
            requests INTEGER NOT NULL,
            sessions_started INTEGER NOT NULL,
            cost_usd REAL NOT NULL,
            unpriced_requests INTEGER NOT NULL,
            dirty INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (hour, agent, model)
          );
          CREATE TABLE remote_buckets (
            device_id TEXT NOT NULL,
            hour INTEGER NOT NULL,
            agent TEXT NOT NULL,
            model TEXT NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            cache_write_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            reasoning_tokens INTEGER NOT NULL,
            requests INTEGER NOT NULL,
            sessions_started INTEGER NOT NULL,
            cost_usd REAL NOT NULL,
            unpriced_requests INTEGER NOT NULL,
            seq INTEGER NOT NULL,
            PRIMARY KEY (device_id, hour, agent, model)
          );
          CREATE TABLE remote_devices (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            last_push_at INTEGER,
            revoked INTEGER NOT NULL DEFAULT 0
          );
          CREATE TABLE sessions_seen (
            agent TEXT NOT NULL,
            session_id TEXT NOT NULL,
            first_hour INTEGER NOT NULL,
            PRIMARY KEY (agent, session_id)
          );
          INSERT INTO meta (id, device_id, device_name, last_scan_completed_at, pull_cursor, pricing_version)
            VALUES (0, '11111111-2222-4333-8444-555555555555', 'Mac', NULL, 0, NULL);
          INSERT INTO buckets VALUES (${hour1}, 'claude-code', 'claude-opus-5-5', 100, 10, 5, 20, 2, 1, 1, 0.5, 0, 0);
          INSERT INTO remote_buckets VALUES ('22222222-2222-4333-8444-555555555555', ${hour1}, 'codex', 'gpt-6.2', 50, 0, 0, 10, 0, 1, 0, 0.1, 0, 1);
          PRAGMA user_version = 1;
        `);
      } finally {
        db.close();
      }

      const migrated = await readLedger(platform, v1Dir, (opened) =>
        Effect.gen(function* () {
          const initialLocal = yield* opened.readBuckets();
          const initialRemote = yield* opened.readRemoteBuckets();

          yield* opened.addBuckets([
            {
              hour: hour1,
              agent: "claude-code",
              model: "claude-opus-5-5",
              inputTokens: 10,
              cacheReadTokens: 0,
              cacheWriteTokens: 0,
              outputTokens: 5,
              reasoningTokens: 0,
              requests: 1,
              sessionsStarted: 0,
              costUsd: 0.1,
              unpricedRequests: 0,
              timedOutputTokens: 5,
              durationMs: 250.5,
              timedRequests: 1
            },
            {
              hour: hour2,
              agent: "codex",
              model: "gpt-6.2",
              inputTokens: 20,
              cacheReadTokens: 0,
              cacheWriteTokens: 0,
              outputTokens: 10,
              reasoningTokens: 0,
              requests: 1,
              sessionsStarted: 0,
              costUsd: 0.2,
              unpricedRequests: 0,
              timedOutputTokens: 10,
              durationMs: 400.25,
              timedRequests: 1
            }
          ]);
          const accumulated = yield* opened.readBuckets();

          yield* opened.zeroBucketsForAgentHours([{ agent: "claude-code", hour: hour1 }]);
          const afterAgentHourZero = yield* opened.readBuckets();

          yield* opened.zeroBucketsFrom(hour2);
          const afterFromZero = yield* opened.readBuckets();

          yield* opened.upsertRemoteBuckets([
            {
              deviceId: "22222222-2222-4333-8444-555555555555",
              hour: hour1,
              agent: "codex",
              model: "gpt-6.2",
              inputTokens: 50,
              cacheReadTokens: 0,
              cacheWriteTokens: 0,
              outputTokens: 10,
              reasoningTokens: 0,
              requests: 1,
              sessionsStarted: 0,
              costUsd: 0.1,
              unpricedRequests: 0,
              timedOutputTokens: 10,
              durationMs: 333.75,
              timedRequests: 1,
              seq: 2
            }
          ]);
          const updatedRemote = yield* opened.readRemoteBuckets();

          return { initialLocal, initialRemote, accumulated, afterAgentHourZero, afterFromZero, updatedRemote };
        })
      );

      expect((await listBackups(platform.fs, v1Dir)).map((backup) => backup.version)).toEqual([1]);
      const checkDb = new DatabaseSync(join(v1Dir, "ledger.db"));
      try {
        expect(checkDb.prepare("PRAGMA user_version").get()).toEqual({ user_version: 3 });
      } finally {
        checkDb.close();
      }
      expect(migrated.initialLocal[0]).toMatchObject({ timedOutputTokens: 0, durationMs: 0, timedRequests: 0 });
      expect(migrated.initialRemote[0]).toMatchObject({ timedOutputTokens: 0, durationMs: 0, timedRequests: 0 });
      expect(migrated.accumulated[0]).toMatchObject({
        timedOutputTokens: 5,
        durationMs: 250.5,
        timedRequests: 1
      });
      expect(migrated.afterAgentHourZero[0]).toMatchObject({
        timedOutputTokens: 0,
        durationMs: 0,
        timedRequests: 0,
        dirty: true
      });
      expect(migrated.afterFromZero[1]).toMatchObject({
        timedOutputTokens: 0,
        durationMs: 0,
        timedRequests: 0,
        dirty: true
      });
      expect(migrated.updatedRemote[0]).toMatchObject({
        timedOutputTokens: 10,
        durationMs: 333.75,
        timedRequests: 1,
        seq: 2
      });
    } finally {
      await rm(v1Dir, { recursive: true, force: true });
    }
  });

  it("keeps only the two newest backups by version", async () => {
    for (const version of [1, 2]) {
      await writeFile(join(dataDir, `ledger.db.bak-v${version}`), "old backup");
    }
    setUserVersion(0);

    await open();
    // Versions 1 and 2 outrank the new bak-v0, so rotation drops it; backups sort by version.
    expect((await listBackups(platform.fs, dataDir)).map((backup) => backup.version)).toEqual([1, 2]);
  });
});

describe("the persisted scan state", () => {
  it("keeps fields this build does not know, at the top and inside a source", async () => {
    await readLedger(platform, dataDir, (ledger) =>
      ledger.setScanState({
        sources: {
          "a.jsonl": { agent: "claude-code", path: "a.jsonl", mtimeMs: 1, futureSourceField: true }
        },
        requests: {},
        futureStateField: "kept"
      })
    );

    // A newer kit reads its own added fields back out of the state this build persisted.
    const reopened = await open();
    expect(reopened.scanState).toMatchObject({
      futureStateField: "kept",
      sources: { "a.jsonl": { futureSourceField: true } }
    });
  });
});

describe("a meta row this build cannot read", () => {
  it('fails as data-dir instead of coercing a NULL device id into the string "null"', async () => {
    // The schema forbids a NULL device id, so a row that has one stands for corruption or a foreign
    // writer: rebuild the table without the constraint to plant the row.
    const db = new DatabaseSync(ledgerPath(dataDir));
    try {
      db.exec(`CREATE TABLE meta_loose (
         id                     INTEGER PRIMARY KEY CHECK (id = 0),
         device_id              TEXT,
         device_name            TEXT,
         last_scan_completed_at INTEGER,
         pull_cursor            INTEGER NOT NULL DEFAULT 0,
         pricing_version        TEXT,
         quota_salt             TEXT
       )`);
      db.exec("INSERT INTO meta_loose SELECT * FROM meta");
      db.exec("DROP TABLE meta");
      db.exec("ALTER TABLE meta_loose RENAME TO meta");
      db.exec("UPDATE meta SET device_id = NULL");
    } finally {
      db.close();
    }
    await expect(open()).rejects.toMatchObject({ _tag: "LedgerUnreadable", message: expect.stringMatching(/meta/) });
  });
});

describe("a database from a newer build", () => {
  it("refuses to open instead of downgrading", async () => {
    setUserVersion(SCHEMA_VERSION + 1);
    await expect(open()).rejects.toThrow(/newer snorlax/);
    await expect(open()).rejects.toBeInstanceOf(LedgerSchemaTooNew);
    expect(userVersion()).toBe(SCHEMA_VERSION + 1);
  });

  it("reports a ledger whose sqlite cannot be opened as data-dir, naming the path", async () => {
    const brokenPlatform = {
      fs,
      sqlite: {
        open: () => {
          throw new Error("sqlite cannot open the file");
        }
      }
    };
    await expect(readLedger(brokenPlatform, dataDir, Effect.succeed)).rejects.toMatchObject({
      _tag: "LedgerUnreadable",
      message: expect.stringMatching(/ledger\.db/)
    });
  });
});

describe("a value or an open this build cannot handle, on a ledger of its own", () => {
  let own: string;

  beforeEach(async () => {
    own = await mkdtemp(join(tmpdir(), "snorlax-unreadable-"));
    await readLedger(platform, own, Effect.succeed);
  });

  afterEach(async () => {
    await rm(own, { recursive: true, force: true });
  });

  it("fails a scan_state row that is not text as data-dir, naming the table", async () => {
    const db = new DatabaseSync(ledgerPath(own));
    try {
      // The bytes of "{}" stored as a blob: the column's text affinity keeps a blob a blob.
      db.exec("INSERT INTO scan_state (id, state) VALUES (0, x'7b7d')");
    } finally {
      db.close();
    }
    await expect(readLedger(platform, own, Effect.succeed)).rejects.toMatchObject({
      _tag: "LedgerUnreadable",
      message: expect.stringMatching(/scan_state table holds a row this build cannot read/)
    });
  });

  it("fails a user_version that is not a number as data-dir, naming the pragma", async () => {
    // SQLite itself always answers with an integer; a connection that answers with text stands in for a
    // driver or file that does not.
    const textVersion: typeof sqlite = {
      open: (path, options) => {
        const db = sqlite.open(path, options);
        return {
          exec: (sql) => db.exec(sql),
          close: () => db.close(),
          prepare: (sql) => {
            const statement = db.prepare(sql);
            return sql === "PRAGMA user_version"
              ? {
                  run: (...params) => statement.run(...params),
                  get: () => ({ user_version: String(SCHEMA_VERSION) }),
                  all: (...params) => statement.all(...params)
                }
              : statement;
          }
        };
      }
    };
    await expect(readLedger({ fs, sqlite: textVersion }, own, Effect.succeed)).rejects.toMatchObject({
      _tag: "LedgerUnreadable",
      message: expect.stringMatching(/user_version pragma holds a value this build cannot read/)
    });
  });

  it("reports a ledger that status cannot open as data-dir, naming the path", async () => {
    const unopenable: typeof sqlite = {
      open: () => {
        throw new Error("unable to open database file");
      }
    };
    await expect(Effect.runPromise(readLedgerStatus({ fs, sqlite: unopenable }, own))).rejects.toMatchObject({
      _tag: "LedgerUnreadable",
      message: expect.stringMatching(/^cannot open the ledger .*ledger\.db: unable to open database file$/)
    });
  });

  it("reads a pre-migration v2 ledger status without quota_salt column", async () => {
    const v2Dir = await mkdtemp(join(tmpdir(), "snorlax-status-v2-"));
    try {
      const db = new DatabaseSync(ledgerPath(v2Dir));
      try {
        db.exec(`
          CREATE TABLE meta (
            id INTEGER PRIMARY KEY CHECK (id = 0),
            device_id TEXT NOT NULL,
            device_name TEXT,
            last_scan_completed_at INTEGER,
            pull_cursor INTEGER NOT NULL DEFAULT 0,
            pricing_version TEXT
          );
          INSERT INTO meta (id, device_id, device_name, last_scan_completed_at, pull_cursor, pricing_version)
            VALUES (0, '11111111-2222-4333-8444-555555555555', 'Mac', NULL, 0, NULL);
          PRAGMA user_version = 2;
        `);
      } finally {
        db.close();
      }
      const status = await Effect.runPromise(readLedgerStatus({ fs, sqlite }, v2Dir));
      expect(status).toEqual({
        deviceId: "11111111-2222-4333-8444-555555555555",
        lastScanCompletedAt: null,
        pricingChanged: false
      });
    } finally {
      await rm(v2Dir, { recursive: true, force: true });
    }
  });
});
