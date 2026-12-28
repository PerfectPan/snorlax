import { Effect } from "effect";

import { pairedSync } from "../../capabilities/backend/backend.ts";
import { refreshQuotas } from "../../capabilities/quotas/quotas.ts";
import { Secrets } from "../../capabilities/secrets/secrets.ts";
import { ensureDataDir, resolveDataDir } from "../../modules/data-dir/data-dir.ts";
import { refreshScan, scanAndCommit } from "../../modules/ledger/ledger.ts";
import { appendingLogger } from "../../modules/log/log.ts";
import { NodeFiles, SnorlaxPlatform } from "../../modules/platform/platform.ts";
import { TimeZone } from "../../modules/time-zone/time-zone.ts";

/**
 * One `snorlax refresh`: prepares the data directory, scans incrementally from the saved scan state,
 * syncs buckets and quotas (pull -> probe due targets -> push if changed), and writes the snapshot.
 */
export const runRefreshFlow = (options?: { readonly forceQuota?: boolean }) =>
  Effect.gen(function* () {
    const platform = yield* SnorlaxPlatform;
    const nodeFiles = yield* NodeFiles;
    const secrets = yield* Secrets;
    const dataDir = resolveDataDir(platform);
    yield* ensureDataDir(platform, nodeFiles, dataDir);
    const log = appendingLogger(platform, nodeFiles, dataDir);
    const sync = yield* pairedSync({
      platform,
      dataDir,
      probeQuotas: (ledger, config, scannedAgents) =>
        refreshQuotas({
          platform,
          secrets,
          ledger,
          config,
          scannedAgents,
          force: options?.forceQuota === true,
          nowMs: platform.clock.now()
        })
    });
    return yield* scanAndCommit({ platform, dataDir, log, timeZone: yield* TimeZone, sync }, refreshScan);
  });

/** @internal */
export const refreshFlow = runRefreshFlow();
