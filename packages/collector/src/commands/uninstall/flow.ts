import type { Platform } from "@rivus/agent-kit/platform";
import { Data, Effect } from "effect";

import { Scheduler } from "../../capabilities/scheduler/scheduler.ts";
import { deleteDeviceToken, quotaSecretId, storeProgramMissingNotice } from "../../capabilities/secrets/secrets.ts";
import { readConfig } from "../../modules/config/config.ts";
import { resolveDataDir } from "../../modules/data-dir/data-dir.ts";
import { readLedgerStatus } from "../../modules/ledger/ledger.ts";
import { appendingLogger } from "../../modules/log/log.ts";
import { NodeFiles, SnorlaxPlatform } from "../../modules/platform/platform.ts";
import { deleteDataDir, requireSnorlaxDataDir, resolvedDeletableDataDir } from "./delete-data.ts";

/**
 * The keychain item could not be deleted. The scheduled job is already gone and the data directory was kept,
 * so a retry of `uninstall --data` can delete the item and then the directory. Exit 1, `keychain`.
 */
class UninstallKeychainFailed extends Data.TaggedError("UninstallKeychainFailed")<{ readonly message: string }> {}

/**
 * `uninstall --data` deletes the keychain item after the scheduler has removed the job and before the data
 * directory is deleted. A keychain failure stops there: the job is already gone, the data directory stays,
 * and the command exits 1 with `keychain`. A missing item is success. A missing store program does not stop
 * the delete: the returned notice says a stored token was not deleted, and the caller logs it before the
 * directory goes. Without `--data` the item is left in place. No ledger means there is no device id, so the
 * delete is skipped.
 */
const removeKeychainItem = (platform: Platform, dataDir: string) =>
  Effect.gen(function* () {
    const status = yield* readLedgerStatus(platform, dataDir).pipe(
      Effect.mapError(
        (error) =>
          new UninstallKeychainFailed({
            message:
              "the scheduled job is already removed, and the data directory was kept because the device id " +
              `could not be read (${error.message})`
          })
      )
    );
    if (status === null) {
      return undefined;
    }
    const config = yield* readConfig(platform, dataDir).pipe(
      Effect.mapError(
        (error) =>
          new UninstallKeychainFailed({
            message:
              "the scheduled job is already removed, and the data directory was kept because config.json " +
              `could not be read to clean up quota secrets (${error.message})`
          })
      )
    );
    const ids = [
      status.deviceId,
      ...(config.quotas?.zhipu ?? []).map((account) => quotaSecretId(status.deviceId, "zhipu", account.slot)),
      ...(config.quotas?.deepseek ?? []).map((account) => quotaSecretId(status.deviceId, "deepseek", account.slot))
    ];
    let notice: string | undefined;
    for (const id of ids) {
      const deleted = yield* deleteDeviceToken(id);
      if (deleted === undefined) {
        continue;
      }
      if (deleted._tag === "StoreBinaryMissing") {
        notice ??= storeProgramMissingNotice(deleted.command);
        continue;
      }
      return yield* new UninstallKeychainFailed({
        message:
          "the scheduled job is already removed, and the data directory was kept because the keychain item " +
          `could not be deleted (${deleted.message})`
      });
    }
    return notice;
  });

/**
 * One `snorlax uninstall`: unschedules refresh, then with `deleteData` removes the keychain item and
 * deletes the data directory. The data directory is checked — its path, then the snorlax marker — before the
 * scheduler looks at the job, so a refused `--data` leaves the job loaded. `deleted` says the data directory was
 * emptied of snorlax's entries; `dataLeftovers` are the entries kept because snorlax did not write them.
 * The command names the job from the scheduler's kind, so this flow does not report an operating system.
 */
export const uninstallFlow = ({ deleteData }: { readonly deleteData: boolean }) =>
  Effect.gen(function* () {
    const platform = yield* SnorlaxPlatform;
    const dataDir = resolveDataDir(platform);
    const toDelete = yield* (yield* Scheduler).uninstall(
      { dataDir },
      deleteData
        ? resolvedDeletableDataDir(platform.fs, dataDir, platform.home).pipe(
            Effect.tap((dir) => requireSnorlaxDataDir(platform, dir))
          )
        : Effect.succeed(undefined)
    );
    if (toDelete === undefined) {
      return { dataDir, deleted: false, dataLeftovers: [], keychainNotice: undefined };
    }
    const keychainNotice = yield* removeKeychainItem(platform, toDelete);
    // The data directory, including this log, is deleted next. The line is still written first.
    if (keychainNotice !== undefined) {
      yield* appendingLogger(platform, yield* NodeFiles, toDelete).event("keychain", { message: keychainNotice });
    }
    return { dataDir, deleted: true, dataLeftovers: yield* deleteDataDir(platform.fs, toDelete), keychainNotice };
  });
