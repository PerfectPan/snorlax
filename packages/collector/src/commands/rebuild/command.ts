import type { RefreshResult } from "@rivus/snorlax-protocol";
import { Flag } from "effect/cli";
import { Data, Effect } from "effect";

import { syncLine } from "../../core/sync-text/sync-text.ts";
import { rebuildFlow, REBUILD_MAX_DAYS, REBUILD_MIN_DAYS } from "./flow.ts";

/** `--days` parsed as a whole number outside `REBUILD_MIN_DAYS`–`REBUILD_MAX_DAYS`. */
class RebuildDaysOutOfRange extends Data.TaggedError("RebuildDaysOutOfRange")<{ readonly message: string }> {}

const humanSummary = (days: number, prune: boolean, result: RefreshResult): string =>
  `rebuilt the last ${days} days${prune ? " (pruned missing logs)" : ""}: ${result.records} records, ${result.failures} failures\n${syncLine(result.sync)}\n`;

/** `snorlax rebuild --days <n> [--prune]`: rescan the last n days; 1 ≤ n ≤ 180. */
export const rebuildCommand = {
  name: "rebuild",
  description: "rescan the last 1-180 days of local buckets; --prune also zeroes hours whose logs were deleted",
  flags: {
    days: Flag.Int("days").pipe(
      Flag.withDescription(`whole number of days to rebuild (${REBUILD_MIN_DAYS}-${REBUILD_MAX_DAYS})`)
    ),
    prune: Flag.Boolean("prune").pipe(
      Flag.withDefault(false),
      Flag.withDescription("also zero buckets in the window whose source logs are gone")
    )
  },
  run: ({ days, prune }: { readonly days: number; readonly prune: boolean }) =>
    Effect.gen(function* () {
      if (days < REBUILD_MIN_DAYS || days > REBUILD_MAX_DAYS) {
        return yield* new RebuildDaysOutOfRange({
          message: `--days must be between ${REBUILD_MIN_DAYS} and ${REBUILD_MAX_DAYS}`
        });
      }
      const { result } = yield* rebuildFlow(days, { prune });
      return { payload: result, human: humanSummary(days, prune, result) };
    })
};
