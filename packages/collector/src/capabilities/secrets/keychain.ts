import type { Platform } from "@rivus/agent-kit/platform";
import type { Context } from "effect";
import { Effect } from "effect";

import { isSafeKeychainSecret, isSafeKeychainToken } from "../../core/quotas/quotas.ts";
import {
  KeychainUnavailable,
  commandFailureFor,
  commandPath,
  readThroughCommand,
  runStdinCommand,
  storeThroughCommand
} from "./command.ts";
import type { Secrets } from "./secrets.ts";

/**
 * macOS login keychain through `security -i`. Every command is one line on stdin, so the device
 * token is never a process argument. `security find-generic-password` exits 44 when the item is absent
 * (`errSecItemNotFound`); any other failure means the keychain could not be used. A missing `security` program
 * (`ENOENT`) leaves `read` and `delete` as `StoreBinaryMissing`: an item stored earlier may still be there.
 * `store` still fails. `SNORLAX_SECURITY` replaces `/usr/bin/security`; tests point it at a stub and never start
 * the real binary.
 */

const SERVICE = "snorlax";
const NOT_FOUND = 44;

const commandFor = (deviceId: string, operation: "read" | "store" | "delete", token?: string): string => {
  if (operation === "store") {
    return `add-generic-password -U -s ${SERVICE} -a ${deviceId} -w ${token ?? ""}\n`;
  }
  if (operation === "read") {
    return `find-generic-password -s ${SERVICE} -a ${deviceId} -w\n`;
  }
  return `delete-generic-password -s ${SERVICE} -a ${deviceId}\n`;
};

const failed = commandFailureFor("security");

const invalidKeychainArg = () =>
  Effect.fail(
    new KeychainUnavailable({
      message: "secret contains characters unsupported by macOS security -i"
    })
  );

/** The macOS implementation over `platform`. The env override of `read` is applied by `Secrets`. */
export const keychainSecrets = (
  platform: Pick<Platform, "env" | "home" | "process">
): Omit<Context.Service.Shape<typeof Secrets>, "readStored"> => {
  const binary = commandPath(platform.env, "SNORLAX_SECURITY", "/usr/bin/security");
  const run = (stdin: string) => runStdinCommand(platform, binary, ["-i"], stdin);
  const readOne = readThroughCommand({
    binary: "security",
    absent: (result) => result.code === NOT_FOUND,
    failed,
    run: (deviceId) => run(commandFor(deviceId, "read"))
  });
  const storeOne = storeThroughCommand({
    failed,
    run: (id, secret) => run(commandFor(id, "store", secret))
  });
  return {
    read: (deviceId) => (!isSafeKeychainToken(deviceId, 256) ? invalidKeychainArg() : readOne(deviceId)),
    store: (deviceId, token) =>
      !isSafeKeychainToken(deviceId, 256) || !isSafeKeychainSecret(token, 1024)
        ? invalidKeychainArg()
        : storeOne(deviceId, token),
    delete: (deviceId) =>
      !isSafeKeychainToken(deviceId, 256)
        ? invalidKeychainArg()
        : Effect.gen(function* () {
            const result = yield* run(commandFor(deviceId, "delete"));
            // Deleting an item that is already gone is the state `delete` promises.
            if (result.code !== 0 && result.code !== NOT_FOUND) {
              return yield* failed(result.stderr, result.stdout, result.code);
            }
          })
  };
};
