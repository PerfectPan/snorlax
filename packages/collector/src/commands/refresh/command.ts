import type { RefreshResult } from "@rivus/snorlax-protocol";
import { Flag } from "effect/cli";
import { Effect } from "effect";

import { syncLine } from "../../core/sync-text/sync-text.ts";
import { runRefreshFlow } from "./flow.ts";

const humanSummary = (result: RefreshResult): string =>
  [`scanned ${result.records} records at ${result.scannedAt}, ${result.failures} failures`, syncLine(result.sync)].join(
    "\n"
  );

/** `snorlax refresh`: scan, commit the ledger, write the snapshot. */
export const refreshCommand = {
  name: "refresh",
  description: "scan agent usage since the last run, update the ledger, write the snapshot",
  flags: {
    quota: Flag.Boolean("quota").pipe(
      Flag.withDefault(false),
      Flag.withDescription("force refreshing account quotas instead of waiting for activity")
    )
  },
  run: ({ quota }: { readonly quota: boolean }) =>
    Effect.map(runRefreshFlow({ forceQuota: quota }), ({ result }) => ({
      payload: result,
      human: `${humanSummary(result)}\n`
    }))
};
