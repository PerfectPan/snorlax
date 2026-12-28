import type { Platform } from "@rivus/agent-kit/platform";
import { Context, Effect, Layer } from "effect";

import { SnorlaxPlatform } from "../../modules/platform/platform.ts";
import { KeychainUnavailable, StoreBinaryMissing, storeProgramMissingNotice } from "./command.ts";
import { keychainSecrets } from "./keychain.ts";
import { libsecretSecrets } from "./libsecret.ts";

export { KeychainUnavailable, StoreBinaryMissing, storeProgramMissingNotice };

type SecretsShape = {
  /** The device token, or undefined when none is stored. `SNORLAX_DEVICE_TOKEN` overrides the store. */
  readonly read: (deviceId: string) => Effect.Effect<string | undefined, KeychainUnavailable | StoreBinaryMissing>;
  readonly store: (deviceId: string, token: string) => Effect.Effect<void, KeychainUnavailable>;
  readonly delete: (deviceId: string) => Effect.Effect<void, KeychainUnavailable | StoreBinaryMissing>;
};

const withOverride = (env: Platform["env"], service: SecretsShape): SecretsShape => ({
  read: (deviceId) => {
    // `SNORLAX_DEVICE_TOKEN` overrides only device IDs, never `quota:*` API-key slots.
    if (!deviceId.startsWith("quota:") && env.SNORLAX_DEVICE_TOKEN) {
      return Effect.succeed(env.SNORLAX_DEVICE_TOKEN);
    }
    return service.read(deviceId);
  },
  store: (deviceId, token) => service.store(deviceId, token),
  delete: (deviceId) => service.delete(deviceId)
});

/** Device-scoped keychain identifier for an API-key quota slot. */
export const quotaSecretId = (deviceId: string, provider: "zhipu" | "deepseek", slot: string): string =>
  `quota:${deviceId}:${provider}:${slot}`;

/**
 * The device token store. One Layer per implementation, picked by `cli/bin.ts` from
 * `platform.os`: the macOS keychain, libsecret on Linux, and a failure on any other system. Tests use
 * `memory` or point `SNORLAX_SECURITY` / `SNORLAX_SECRET_TOOL` at a stub.
 */
export class Secrets extends Context.Service<Secrets, SecretsShape>()("snorlax/secrets/Secrets") {
  /** The macOS login keychain (`keychain.ts`). */
  static readonly keychain: Layer.Layer<Secrets, never, SnorlaxPlatform> = Layer.effect(
    Secrets,
    Effect.gen(function* () {
      const platform = yield* SnorlaxPlatform;
      return Secrets.of(withOverride(platform.env, keychainSecrets(platform)));
    })
  );

  /** libsecret (`libsecret.ts`). */
  static readonly libsecret: Layer.Layer<Secrets, never, SnorlaxPlatform> = Layer.effect(
    Secrets,
    Effect.gen(function* () {
      const platform = yield* SnorlaxPlatform;
      return Secrets.of(withOverride(platform.env, libsecretSecrets(platform)));
    })
  );

  /**
   * An in-memory store. `items` is kept as given, so a test can insert a token after the layer is built.
   * The env override applies here too.
   */
  static readonly memory = (env: Platform["env"], items: Map<string, string> = new Map()): Layer.Layer<Secrets> =>
    Layer.succeed(
      Secrets,
      Secrets.of(
        withOverride(env, {
          read: (deviceId) => Effect.succeed(items.get(deviceId)),
          store: (deviceId, token) =>
            Effect.sync(() => {
              items.set(deviceId, token);
            }),
          delete: (deviceId) =>
            Effect.sync(() => {
              items.delete(deviceId);
            })
        })
      )
    );

  /** A system with neither keychain nor libsecret: every operation fails, and the env override still reads. */
  static readonly unavailable = (os: string): Layer.Layer<Secrets, never, SnorlaxPlatform> =>
    Layer.effect(
      Secrets,
      Effect.gen(function* () {
        const platform = yield* SnorlaxPlatform;
        const fail = () =>
          Effect.fail(
            new KeychainUnavailable({
              message: `${os} has no keychain in this build; macOS uses the login keychain and Linux uses libsecret`
            })
          );
        return Secrets.of(
          withOverride(platform.env, {
            read: () => fail(),
            store: () => fail(),
            delete: () => fail()
          })
        );
      })
    );
}

/** The device token's delete outcome as a plain failure-or-undefined, so `unpair` and `uninstall` branch on it. */
export const deleteDeviceToken = (
  deviceId: string
): Effect.Effect<StoreBinaryMissing | KeychainUnavailable | undefined, never, Secrets> =>
  Effect.gen(function* () {
    return yield* (yield* Secrets).delete(deviceId).pipe(
      Effect.match({
        onFailure: (error) => error,
        onSuccess: () => undefined
      })
    );
  });
