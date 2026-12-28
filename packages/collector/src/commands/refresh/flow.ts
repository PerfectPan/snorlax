import { Effect } from "effect";

import { Backend, preparedScanContextOf, pushSyncedQuotas } from "../../capabilities/backend/backend.ts";
import { refreshQuotas } from "../../capabilities/quotas/quotas.ts";
import { Secrets } from "../../capabilities/secrets/secrets.ts";
import { refreshScan, scanAndCommit } from "../../modules/ledger/ledger.ts";
import { TimeZone } from "../../modules/time-zone/time-zone.ts";

/**
 * One `snorlax refresh`: prepares the data directory (creating it and its `logs` directory on
 * first use — this is a command that owns that side effect), scans incrementally from the saved scan
 * state, syncs buckets and pulls remote quotas (receiving `quotaSalt`), probes due local quotas
 * (forced with `--quota`), pushes updated local quotas at most once in the same run, and writes the snapshot.
 */
export const runRefreshFlow = (options?: { readonly forceQuota?: boolean }) =>
  Effect.gen(function* () {
    const { platform, dataDir, log, sync } = yield* preparedScanContextOf({ skipQuotaPush: true });
    const secrets = yield* Secrets;
    const backend = yield* Backend;
    const timeZone = yield* TimeZone;
    return yield* scanAndCommit(
      {
        platform,
        dataDir,
        log,
        timeZone,
        sync,
        quotas: ({ ledger, config, backendUrl, syncState, remoteSelfQuotas, scannedAgents, nowMs }) =>
          refreshQuotas({
            platform,
            secrets,
            ledger,
            config,
            scannedAgents,
            force: options?.forceQuota === true,
            nowMs,
            pushUpdated:
              syncState === "ok" && backendUrl !== undefined && remoteSelfQuotas !== undefined
                ? (pushable, localChanged) =>
                    pushSyncedQuotas({
                      secrets,
                      backend,
                      ledger,
                      baseUrl: backendUrl,
                      remoteSelfQuotas,
                      pushable,
                      forcePush: localChanged
                    })
                : undefined
          })
      },
      refreshScan
    );
  });

/** @internal */
export const refreshFlow = runRefreshFlow();
