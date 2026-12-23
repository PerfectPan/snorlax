import { Effect } from "effect";

import { scanAndCommit, type ScanRun } from "../../modules/ledger/ledger.ts";
import { TimeZone } from "../../modules/time-zone/time-zone.ts";
import { preparedScanContext } from "../../capabilities/backend/backend.ts";

/** `rebuild --days` accepts 1–180 days. Hours whose source logs are gone stay preserved unless `--prune` is set. */
export const REBUILD_MIN_DAYS = 1;
export const REBUILD_MAX_DAYS = 180;

export interface RebuildOptions {
  /** Also zero buckets in the window whose source logs were deleted and propagate those zeros on sync. */
  readonly prune?: boolean;
}

/**
 * The first UTC hour a rebuild of `days` days rescans: the window is hour-aligned so no bucket
 * is half inside it. The window rolls back from now by whole days; source logs may already have been deleted.
 *
 * @internal
 */
export function rebuildStartHour(now: number, days: number): number {
  return Math.floor((now - days * 86_400_000) / 3_600_000) * 3600;
}

/**
 * Rebuild's part of the scan-and-commit run: inside the run's one transaction, rescans the window from scratch
 * with no saved state. By default it zeroes and replaces only the `(agent, hour)` pairs that produced records
 * during the scan, preserving recorded usage for hours whose source logs were deleted while clearing stale
 * model rows in rescanned hours. With `prune: true` (`--prune`), it zeroes every bucket and drops all
 * `sessions_seen` rows from the window start so deleted logs become zero locally and on synced devices.
 * Only a rebuild of the longest window records the current pricing version; a shorter one leaves older days at
 * the prices they had.
 *
 * @internal
 */
export const rebuildScan = (days: number, options?: RebuildOptions): ScanRun => {
  const prune = options?.prune === true;
  return {
    event: "rebuild",
    fields: prune ? { days, prune: true } : { days },
    window: (_ledger, now) => {
      const startHour = rebuildStartHour(now, days);
      return {
        since: startHour * 1000,
        state: undefined,
        rebuild: { startHour, prune },
        reprices: days === REBUILD_MAX_DAYS
      };
    }
  };
};

/** One `snorlax rebuild --days n [--prune]`: prepares the data directory first, then runs `rebuildScan`. */
export const rebuildFlow = (days: number, options?: RebuildOptions) =>
  Effect.gen(function* () {
    const { platform, dataDir, log, sync } = yield* preparedScanContext;
    return yield* scanAndCommit(
      { platform, dataDir, log, timeZone: yield* TimeZone, sync },
      rebuildScan(days, options)
    );
  });
