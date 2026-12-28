import { randomUUID } from "node:crypto";
import { join } from "node:path";

import type { Platform } from "@rivus/agent-kit/platform";
import type { DeviceQuota, RefreshResult, SyncState } from "@rivus/snorlax-protocol";
import { Data, Effect, type Scope } from "effect";

import { errorMessage } from "../../core/error-message/error-message.ts";
import { filterActiveDeviceQuotas, mergeQuotas } from "../../core/quotas/quotas.ts";
import { buildSnapshot } from "../../core/snapshot/snapshot.ts";
import { readConfig, type ConfigInvalid, type QuotasConfig } from "../config/config.ts";
import type { LogFieldValue, Logger } from "../log/log.ts";
import { readPricing, type PricesInvalid } from "../prices/prices.ts";
import { writeSnapshot, type SnapshotWriteFailed } from "../snapshot-file/snapshot-file.ts";
import { commitScan, PRICING_VERSION, type ScanWindow } from "./commit-scan.ts";
import { holdLedgerLock, LedgerLockHeld } from "./lock.ts";
import { LedgerBackupFailed, LedgerSchemaTooNew, prepareMigrations } from "./migrations.ts";
import {
  cannotOpen,
  LedgerUnreadable,
  readMeta,
  readScanState,
  readUserVersion,
  type PersistedScanState
} from "./rows.ts";
import type { PlatformSqlite } from "./sqlite.ts";
import { ledgerOn, openConnection, type Ledger } from "./store.ts";

/** @internal */
export interface LedgerPlatform {
  readonly fs: Platform["fs"];
  /** The ledger needs SQLite; the Node platform has it, and refresh refuses to run without it. */
  readonly sqlite: PlatformSqlite;
}

/**
 * What one sync attempt reports. `at` is null when the device is not paired, so no sync was tried.
 * `message` is the plain-text reason for `failed` and `revoked`, and for `unpaired` when the store program
 * is missing. It is omitted when there is none.
 */
export interface SyncReport {
  readonly state: SyncState;
  readonly pushed: number;
  readonly pulled: number;
  readonly at: string | null;
  readonly message?: string;
  readonly remoteSelfQuotas?: readonly DeviceQuota[];
}

export const ledgerPath = (dataDir: string): string => join(dataDir, "ledger.db");

/** SQLite reads `ledger.db`, but the database has no `meta` table, so another program wrote it. */
export class LedgerNotSnorlax extends Data.TaggedError("LedgerNotSnorlax")<{ readonly message: string }> {}

/** The platform has no SQLite, which the ledger needs. */
export class LedgerPlatformUnsupported extends Data.TaggedError("LedgerPlatformUnsupported")<{
  readonly message: string;
}> {}

/**
 * Opens (creating on first run) `<data>/ledger.db` for the rest of the scope, migrates it to `SCHEMA_VERSION`
 * with a backup first, and makes sure the `meta` row with its device id exists. The device id is generated once
 * per data directory and never derived from the host name. The connection closes with the scope.
 *
 * @internal
 */
export const openLedger = (
  platform: LedgerPlatform,
  dataDir: string
): Effect.Effect<Ledger, LedgerUnreadable | LedgerSchemaTooNew | LedgerBackupFailed, Scope.Scope> =>
  Effect.gen(function* () {
    const path = ledgerPath(dataDir);
    const existing = yield* Effect.promise(() => platform.fs.stat(path));
    const db = yield* Effect.acquireRelease(
      Effect.try({ try: () => openConnection(platform.sqlite, path), catch: (error) => cannotOpen(path, error) }),
      (opened) => Effect.sync(() => opened.close())
    );
    return yield* Effect.gen(function* () {
      const from = yield* readUserVersion(path, db);
      yield* prepareMigrations(platform.fs, dataDir, path, db, from, existing?.kind === "file");
      db.exec("BEGIN IMMEDIATE");
      try {
        db.prepare("INSERT OR IGNORE INTO meta (id, device_id) VALUES (0, ?)").run(randomUUID());
        db.exec("COMMIT");
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
      const meta = yield* readMeta(path, db);
      const scanState = yield* readScanState(path, db);
      return ledgerOn(path, db, meta, scanState);
    }).pipe(
      // A SQLite statement that throws while the ledger is being opened means it cannot be opened.
      Effect.catchDefect((defect) => Effect.fail(cannotOpen(path, defect)))
    );
  });

/**
 * The part of `meta` that `status` reports, read without taking the ledger lock or migrating anything; null when
 * there is no ledger yet. `pricingChanged` says a scanned ledger's buckets were not priced with this build's table
 *: another version, or none, because the ledger was scanned before pricing existed; a ledger never
 * scanned has nothing priced. `uninstall --data` reads it as the snorlax marker. A `stat` that throws is a defect;
 * a ledger that cannot be opened, or whose meta row cannot be read, is `LedgerUnreadable`, as in `openLedger`; a
 * database SQLite reads without a `meta` table is `LedgerNotSnorlax`.
 */
export const readLedgerStatus = (
  platform: Pick<Platform, "fs"> & { readonly sqlite?: PlatformSqlite },
  dataDir: string,
  currentPricingVersion: string = PRICING_VERSION
): Effect.Effect<
  { readonly deviceId: string; readonly lastScanCompletedAt: number | null; readonly pricingChanged: boolean } | null,
  LedgerUnreadable | LedgerNotSnorlax
> =>
  Effect.gen(function* () {
    const path = ledgerPath(dataDir);
    const existing = yield* Effect.promise(() => platform.fs.stat(path));
    const { sqlite } = platform;
    if (existing === undefined || sqlite === undefined) {
      return null;
    }
    const meta = yield* Effect.acquireUseRelease(
      Effect.try({
        try: () => openConnection(sqlite, path, { readonly: true }),
        catch: (error) => cannotOpen(path, error)
      }),
      (db) =>
        Effect.gen(function* () {
          if (db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'meta'").get() === undefined) {
            return yield* Effect.fail(
              new LedgerNotSnorlax({ message: `${path} is not a snorlax ledger: it has no meta table` })
            );
          }
          return yield* readMeta(path, db);
        }).pipe(
          // A statement that throws while meta is read means the ledger cannot be read.
          Effect.catchDefect((defect) =>
            Effect.fail(new LedgerUnreadable({ message: `cannot read the ledger ${path}: ${errorMessage(defect)}` }))
          )
        ),
      (db) => Effect.sync(() => db.close())
    );
    return {
      deviceId: meta.deviceId,
      lastScanCompletedAt: meta.lastScanCompletedAt,
      pricingChanged: meta.lastScanCompletedAt !== null && meta.pricingVersion !== currentPricingVersion
    };
  });

/** What a refresh or rebuild runs on, besides the window it scans. */
export interface ScanAndCommitDeps<E = never> {
  readonly platform: Platform;
  readonly dataDir: string;
  readonly log: Logger;
  /** IANA time zone of this device; the snapshot's day windows follow it. */
  readonly timeZone: string;
  /**
   * Supplied by the caller: `modules/` cannot import `capabilities/`,
   * so the sync flow lives with the backend client and is passed in. Omitted, the run reports unpaired and
   * does not touch a keychain.
   */
  readonly sync?: (ledger: Ledger) => Effect.Effect<SyncReport, E>;
  readonly quotas?: (input: {
    readonly ledger: Ledger;
    readonly config: QuotasConfig | undefined;
    readonly backendUrl: string | undefined;
    readonly syncState: SyncState;
    readonly remoteSelfQuotas: readonly DeviceQuota[] | undefined;
    readonly scannedAgents: ReadonlySet<string>;
    readonly nowMs: number;
  }) => Effect.Effect<
    {
      readonly quotas: DeviceQuota[];
      readonly localQuotas?: DeviceQuota[];
      readonly deviceQuotas: DeviceQuota[];
      readonly syncFailure?: { readonly state: "failed" | "revoked"; readonly message: string };
    },
    LedgerUnreadable
  >;
}

/** What a command adds to the shared run: where its scan starts and the summary line it logs. */
export interface ScanRun {
  /** The summary line's event name; `fields` come before the shared ones (rebuild's `days`). */
  readonly event: string;
  readonly fields?: Readonly<Record<string, LogFieldValue>>;
  /** The scan's window, from the ledger as opened under the lock and the run's wall-clock time. */
  readonly window: (ledger: Ledger, now: number) => ScanWindow;
}

/** The scan margin: records and sources this much before the last completed scan are read again, so the
 * kit's 30-minute quiet window cannot leave a late record outside the scan. */
const RESCAN_MARGIN_MS = 2 * 3_600_000;

/**
 * Refresh's and `pair`'s scan window: incremental from the saved scan state. It lives here so `pair` can run
 * the same window as `refresh` without importing another command.
 */
export const refreshScan: ScanRun = {
  event: "refresh",
  window: (ledger) => {
    const lastScan = ledger.meta.lastScanCompletedAt;
    return { since: lastScan === null ? 0 : lastScan - RESCAN_MARGIN_MS, state: ledger.scanState };
  }
};

/**
 * Holds the ledger lock and opens the ledger for `body`. The lock and the connection stay in a scope, so a
 * failure or an interrupt closes the ledger and releases the lock. `pair` uses this to read the device id
 * before it registers, which creates the ledger when this data directory does not have one yet.
 */
export const withLedger = <A, E, R>(
  platform: Platform,
  dataDir: string,
  body: (ledger: Ledger) => Effect.Effect<A, E, R>
): Effect.Effect<
  A,
  LedgerPlatformUnsupported | LedgerLockHeld | LedgerUnreadable | LedgerSchemaTooNew | LedgerBackupFailed | E,
  R
> =>
  Effect.scoped(
    Effect.gen(function* () {
      const { sqlite } = platform;
      if (sqlite === undefined) {
        return yield* new LedgerPlatformUnsupported({
          message: "this platform has no SQLite; the ledger cannot run here"
        });
      }
      yield* holdLedgerLock(platform, dataDir);
      const ledger = yield* openLedger({ fs: platform.fs, sqlite }, dataDir);
      return yield* body(ledger);
    })
  );

export interface ScanAndCommitOutcome {
  readonly result: RefreshResult;
  readonly failuresByAgent: Record<string, number>;
}

/**
 * One refresh or rebuild over the ledger: take the ledger lock, open the ledger under
 * it, scan the command's window and commit buckets and scan state in one transaction, run the sync step while
 * still holding the lock, then build and atomically write the snapshot and log the summary line. Opening
 * under the lock puts the migration, the meta write and the read of meta and scan state after the previous
 * run's commit, so two overlapping runs queue instead of the second reading the first's pre-commit state. The
 * lock and the ledger are held in a scope, so a run that fails or is interrupted rolls back, closes the ledger
 * and releases the lock. The scan result stays committed even when sync or the snapshot write fails; the next
 * run rewrites the snapshot. A sync failure that is a report (`failed`, `revoked`, including a keychain that
 * cannot be read) still writes the snapshot.
 */
export const scanAndCommit = <E>(
  deps: ScanAndCommitDeps<E>,
  run: ScanRun
): Effect.Effect<
  ScanAndCommitOutcome,
  | LedgerPlatformUnsupported
  | LedgerLockHeld
  | LedgerUnreadable
  | LedgerSchemaTooNew
  | LedgerBackupFailed
  | ConfigInvalid
  | PricesInvalid
  | SnapshotWriteFailed
  | E
> =>
  Effect.scoped(
    Effect.gen(function* () {
      const { platform, dataDir } = deps;
      const { sqlite } = platform;
      if (sqlite === undefined) {
        return yield* new LedgerPlatformUnsupported({
          message: "this platform has no SQLite; the ledger cannot run here"
        });
      }
      const startedAt = platform.clock.monotonic();
      yield* holdLedgerLock(platform, dataDir);
      const pricing = yield* readPricing(platform, dataDir);
      const now = platform.clock.now();
      const ledger = yield* openLedger({ fs: platform.fs, sqlite }, dataDir);
      const scanned = yield* commitScan(platform, ledger, run.window(ledger, now), now, pricing);
      const initialReport: SyncReport =
        deps.sync === undefined ? { state: "unpaired", pushed: 0, pulled: 0, at: null } : yield* deps.sync(ledger);
      const config = yield* readConfig(platform, dataDir);
      const quotaResult =
        deps.quotas === undefined
          ? undefined
          : yield* deps.quotas({
              ledger,
              config: config.quotas,
              backendUrl: config.backendUrl,
              syncState: initialReport.state,
              remoteSelfQuotas: initialReport.remoteSelfQuotas,
              scannedAgents: scanned.scannedAgents,
              nowMs: now
            });
      const report: SyncReport =
        quotaResult?.syncFailure === undefined
          ? initialReport
          : {
              ...initialReport,
              state: quotaResult.syncFailure.state,
              message: quotaResult.syncFailure.message
            };
      const remoteDevices = yield* ledger.readRemoteDevices();
      const fallbackLocal = quotaResult === undefined ? yield* ledger.readLocalQuotas() : [];
      const fallbackRemote =
        quotaResult === undefined ? filterActiveDeviceQuotas(yield* ledger.readRemoteQuotas(), remoteDevices) : [];
      const mergedQuotas = quotaResult === undefined ? mergeQuotas(fallbackLocal, fallbackRemote) : quotaResult.quotas;
      const deviceQuotas = quotaResult === undefined ? [...fallbackLocal, ...fallbackRemote] : quotaResult.deviceQuotas;
      const snapshotInput = {
        now,
        timeZone: deps.timeZone,
        thisDevice: { id: ledger.meta.deviceId, name: config.deviceName ?? null },
        buckets: yield* ledger.readBuckets(),
        remoteBuckets: yield* ledger.readRemoteBuckets(),
        remoteDevices,
        lastScanAt: now,
        failuresByAgent: scanned.failuresByAgent,
        sync: { state: report.state, at: report.at }
      };
      const snapshot = buildSnapshot(
        mergedQuotas.length > 0 ? { ...snapshotInput, quotas: mergedQuotas, deviceQuotas } : snapshotInput
      );
      yield* writeSnapshot(platform, dataDir, snapshot);
      const fields: Record<string, LogFieldValue> = {
        ...run.fields,
        records: scanned.records,
        failures: scanned.failures,
        pushed: report.pushed,
        pulled: report.pulled,
        sync: report.state
      };
      if (report.message !== undefined) {
        fields.message = report.message;
      }
      fields.durationMs = Math.round(platform.clock.monotonic() - startedAt);
      yield* deps.log.event(run.event, fields);
      const sync = {
        ok: report.state === "ok",
        state: report.state,
        pushed: report.pushed,
        pulled: report.pulled
      };
      return {
        result: {
          schemaVersion: 1,
          ok: true,
          scannedAt: new Date(now).toISOString(),
          records: scanned.records,
          failures: scanned.failures,
          sync: report.message === undefined ? sync : { ...sync, message: report.message }
        },
        failuresByAgent: scanned.failuresByAgent
      };
    })
  );

export { LedgerBackupFailed, LedgerLockHeld, LedgerSchemaTooNew, LedgerUnreadable };
export type { Ledger, PersistedScanState };
