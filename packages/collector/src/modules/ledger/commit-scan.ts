import { litellmPricesVersion } from "@rivus/agent-kit/cost/prices";
import type { Platform } from "@rivus/agent-kit/platform";
import { Effect } from "effect";

import {
  accumulateRecord,
  createAccumulator,
  reconcilePreservedSessions,
  scannedAgentHours,
  type SeenSessions,
  type SessionSeenRow
} from "../../core/buckets/buckets.ts";
import { defaultPricing, type ResolvedPricing } from "../prices/prices.ts";
import { collectUsage, type ScanOutcome } from "../scan/scan.ts";
import type { LedgerUnreadable, PersistedScanState } from "./rows.ts";
import type { Ledger } from "./store.ts";

/**
 * The default version of the bundled LiteLLM snapshot without custom `<data>/prices.json` overrides.
 * `meta.pricing_version` records the effective version (`ResolvedPricing.version`) that priced the ledger's buckets.
 */
export const PRICING_VERSION = litellmPricesVersion;

/** How a rebuild replaces existing buckets inside its window. */
interface RebuildWindow {
  /** First UTC hour (seconds) included in the rebuild window. */
  readonly startHour: number;
  /**
   * When true (`--prune`), zero every bucket at or after `startHour` and drop all `sessions_seen` rows from
   * `startHour`, so hours whose source logs were deleted become zero locally and on synced devices.
   * When false (the default), zero only the `(agent, hour)` pairs that yielded records during the scan,
   * preserving previously recorded usage for hours whose source logs are gone while still clearing stale
   * model rows within rescanned hours.
   */
  readonly prune: boolean;
}

/** Where a run's scan starts, and how a rebuild replaces existing buckets. */
export interface ScanWindow {
  /** Epoch milliseconds; records before this are left out. */
  readonly since: number;
  /** The saved state to continue from; `undefined` scans the window from scratch. */
  readonly state: PersistedScanState | undefined;
  /** Present on `rebuild`; omitted on incremental `refresh`. */
  readonly rebuild?: RebuildWindow;
  /**
   * The run prices again the whole snapshot window (a full 180-day rebuild), so it records the effective
   * `ResolvedPricing.version` as the version that priced the buckets. Any other run prices only newly scanned usage
   * with the current table and keeps the recorded version, except the ledger's first scan, whose buckets the current
   * table prices all. A ledger scanned before pricing existed keeps its null version until such a rebuild.
   */
  readonly reprices?: boolean;
}

const seenMap = (rows: readonly SessionSeenRow[]): SeenSessions => {
  const seen: SeenSessions = new Map();
  for (const row of rows) {
    const sessions = seen.get(row.agent) ?? new Set<string>();
    sessions.add(row.sessionId);
    seen.set(row.agent, sessions);
  }
  return seen;
};

/**
 * The scan-and-commit phase of a run: scan only what was written since `since`, price every record with the
 * current table and fold it into hourly buckets, then — in one transaction — replace any rebuilt buckets,
 * write the scanned buckets, the sessions first seen, the pricing version, the new scan state and
 * `last_scan_completed_at`. The scan iterates inside the transaction, so a run that fails or is interrupted
 * anywhere before the commit leaves the ledger exactly as it was.
 */
export const commitScan = (
  platform: Platform,
  ledger: Ledger,
  window: ScanWindow,
  now: number,
  resolvedPricing: ResolvedPricing = defaultPricing()
): Effect.Effect<ScanOutcome, LedgerUnreadable> =>
  ledger.transaction(
    Effect.gen(function* () {
      const existingSessions = yield* ledger.sessionsSeen();
      const rebuild = window.rebuild;
      const seen =
        rebuild === undefined
          ? seenMap(existingSessions)
          : seenMap(existingSessions.filter((session) => session.firstHour < rebuild.startHour));
      const { pricing, version } = resolvedPricing;
      const accumulator = createAccumulator();
      const outcome = yield* Effect.promise((signal) =>
        collectUsage(platform, { since: window.since, state: window.state, signal }, (record) =>
          accumulateRecord(record, pricing, accumulator, seen, resolvedPricing.canonicalModel)
        )
      );
      let sessionsToAdd: readonly SessionSeenRow[] = accumulator.newSessions;
      if (rebuild !== undefined) {
        if (rebuild.prune) {
          yield* ledger.zeroBucketsFrom(rebuild.startHour);
          yield* ledger.deleteSessionsSeenFrom(rebuild.startHour);
        } else {
          const replaced = scannedAgentHours(accumulator.buckets.values(), rebuild.startHour);
          const existingInWindow = existingSessions.filter((session) => session.firstHour >= rebuild.startHour);
          sessionsToAdd = reconcilePreservedSessions(accumulator, existingInWindow, replaced);
          yield* ledger.zeroBucketsForAgentHours(replaced);
          yield* ledger.deleteSessionsSeenForAgentHours(replaced);
        }
      }
      yield* ledger.addBuckets([...accumulator.buckets.values()]);
      yield* ledger.addSessionsSeen(sessionsToAdd);
      if (window.reprices === true || ledger.meta.lastScanCompletedAt === null) {
        yield* ledger.setPricingVersion(version);
      }
      yield* ledger.setScanState(outcome.state);
      yield* ledger.setLastScanCompleted(now);
      return outcome;
    })
  );
