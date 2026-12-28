import {
  quotaRegionSchema,
  quotaSafeLabelSchema,
  quotaSlotNameSchema,
  type DeviceQuota,
  type QuotaCommandResult,
  type QuotaConfiguredTarget,
  type QuotaProviderId,
  type QuotaRegion
} from "@rivus/snorlax-protocol";
import { Data, Effect, type Context } from "effect";
import * as z from "zod/mini";

import { DEFAULT_QUOTA_SLOT, definedFields, isSafeKeychainToken, slotAccountKey } from "../../core/quotas/quotas.ts";
import {
  MAX_API_QUOTA_SLOTS,
  readConfig,
  writeConfig,
  type ApiQuotaAccountConfig,
  type ConfigInvalid,
  type ConfigValue,
  type ConfigWriteFailed,
  type QuotasConfig
} from "../../modules/config/config.ts";
import { ensureDataDir, resolveDataDir, type DataDirCreateFailed } from "../../modules/data-dir/data-dir.ts";
import {
  readLedgerStatus,
  withLedger,
  type Ledger,
  type LedgerBackupFailed,
  type LedgerLockHeld,
  type LedgerPlatformUnsupported,
  type LedgerSchemaTooNew,
  type LedgerUnreadable
} from "../../modules/ledger/ledger.ts";
import { NodeFiles, SnorlaxPlatform } from "../../modules/platform/platform.ts";
import {
  readSnapshotFile,
  writeSnapshot,
  type SnapshotWriteFailed
} from "../../modules/snapshot-file/snapshot-file.ts";
import { CliStdin } from "../../modules/stdin/stdin.ts";
import {
  KeychainUnavailable,
  quotaSecretId,
  Secrets,
  storeProgramMissingNotice,
  type StoreBinaryMissing
} from "../../capabilities/secrets/secrets.ts";

/** Invalid arguments passed to `snorlax quota ...`. */
export class QuotaUsage extends Data.TaggedError("QuotaUsage")<{ readonly message: string }> {}

const apiProviderSchema = z.enum(["zhipu", "deepseek"]);
const cliProviderSchema = z.enum(["codex", "agy"]);

const parseQuotaArg = <S extends z.core.$ZodType>(
  schema: S,
  value: unknown,
  message: string
): Effect.Effect<z.output<S>, QuotaUsage> => {
  const parsed = z.safeParse(schema, value);
  return parsed.success ? Effect.succeed(parsed.data) : Effect.fail(new QuotaUsage({ message }));
};

const parseSlot = (raw: string | undefined): Effect.Effect<string, QuotaUsage> => {
  const value = raw === undefined || raw === "" ? DEFAULT_QUOTA_SLOT : raw;
  return parseQuotaArg(quotaSlotNameSchema, value, `invalid slot "${value}"; use lowercase letters, digits, - or _`);
};

const parseRegion = (
  provider: "zhipu" | "deepseek",
  raw: string | undefined
): Effect.Effect<QuotaRegion | undefined, QuotaUsage> => {
  if (raw === undefined || raw === "") {
    return Effect.succeed(provider === "zhipu" ? "cn" : undefined);
  }
  return provider !== "zhipu"
    ? Effect.fail(new QuotaUsage({ message: "--region is only supported for zhipu" }))
    : parseQuotaArg(quotaRegionSchema, raw, `invalid region "${raw}"; expected cn or global`);
};

const parseLabel = (raw: string | undefined): Effect.Effect<string | undefined, QuotaUsage> =>
  raw === undefined || raw === ""
    ? Effect.succeed(undefined)
    : parseQuotaArg(
        quotaSafeLabelSchema,
        raw,
        `invalid label "${raw}"; use letters, digits, spaces, dots, hyphens, or underscores`
      );

const toKeychainUnavailable = (error: StoreBinaryMissing): KeychainUnavailable =>
  new KeychainUnavailable({ message: storeProgramMissingNotice(error.command) });

type QuotaLedgerError =
  | LedgerPlatformUnsupported
  | LedgerLockHeld
  | LedgerUnreadable
  | LedgerSchemaTooNew
  | LedgerBackupFailed
  | SnapshotWriteFailed;

const pruneStoredQuota = (
  platform: Parameters<typeof writeSnapshot>[0],
  dataDir: string,
  ledger: Ledger,
  matches: (row: DeviceQuota) => boolean
): Effect.Effect<void, LedgerUnreadable | SnapshotWriteFailed> =>
  Effect.gen(function* () {
    const deviceId = ledger.meta.deviceId;
    const localRows = (yield* ledger.readQuotas()).filter((row) => row.deviceId === deviceId);
    const keptLocal = localRows.filter((row) => !matches(row));
    if (keptLocal.length !== localRows.length) {
      yield* ledger.replaceLocalQuotas(keptLocal);
    }
    const snap = yield* Effect.promise(() => readSnapshotFile(platform, dataDir));
    if (snap.kind !== "ok" || snap.snapshot.quotas === undefined) {
      return;
    }
    const { quotas: oldQuotas, ...baseSnapshot } = snap.snapshot;
    const keptSnapshotQuotas = oldQuotas.filter((row) => !(row.deviceId === deviceId && matches(row)));
    if (keptSnapshotQuotas.length !== oldQuotas.length) {
      yield* writeSnapshot(
        platform,
        dataDir,
        definedFields({
          ...baseSnapshot,
          quotas: keptSnapshotQuotas.length > 0 ? keptSnapshotQuotas : undefined
        })
      );
    }
  });

const cliQuotaTarget = (
  provider: "codex" | "agy",
  entry: { readonly enabled?: boolean; readonly label?: string } | undefined
): QuotaConfiguredTarget => ({
  provider,
  kind: "cli",
  slot: null,
  region: null,
  label: entry?.label ?? null,
  enabled: entry?.enabled !== false,
  hasKey: true
});

const buildResult = Effect.gen(function* () {
  const platform = yield* SnorlaxPlatform;
  const secrets = yield* Secrets;
  const dataDir = resolveDataDir(platform);
  const config = yield* readConfig(platform, dataDir);
  const ledgerStatus = yield* readLedgerStatus(platform, dataDir).pipe(Effect.catch(() => Effect.succeed(null)));
  const scopeDeviceId = ledgerStatus?.deviceId ?? "uninitialized";
  const quotasConfig = config.quotas;

  const targets: QuotaConfiguredTarget[] = [
    cliQuotaTarget("codex", quotasConfig?.codex),
    cliQuotaTarget("agy", quotasConfig?.agy)
  ];

  for (const provider of ["zhipu", "deepseek"] as const) {
    for (const account of quotasConfig?.[provider] ?? []) {
      const hasKey = yield* secrets.read(quotaSecretId(scopeDeviceId, provider, account.slot)).pipe(
        Effect.map((value) => value !== undefined && value !== ""),
        Effect.orElseSucceed(() => false)
      );
      targets.push({
        provider,
        kind: "api",
        slot: account.slot,
        region: account.region ?? (provider === "zhipu" ? "cn" : null),
        label: account.label ?? null,
        enabled: true,
        hasKey
      });
    }
  }

  return { schemaVersion: 1, ok: true, targets } satisfies QuotaCommandResult;
});

export const quotaListFlow = buildResult;

const mutateQuotaConfig = <E>(
  mutate: (ctx: {
    readonly config: ConfigValue;
    readonly deviceId: string;
    readonly secrets: Context.Service.Shape<typeof Secrets>;
  }) => Effect.Effect<{ readonly nextConfig: ConfigValue; readonly prune?: (row: DeviceQuota) => boolean }, E>
) =>
  Effect.gen(function* () {
    const platform = yield* SnorlaxPlatform;
    const dataDir = resolveDataDir(platform);
    yield* ensureDataDir(platform, yield* NodeFiles, dataDir);
    const secrets = yield* Secrets;
    yield* withLedger(platform, dataDir, (ledger) =>
      Effect.gen(function* () {
        const config = yield* readConfig(platform, dataDir);
        const { nextConfig, prune } = yield* mutate({ config, deviceId: ledger.meta.deviceId, secrets });
        yield* writeConfig(platform, dataDir, nextConfig);
        if (prune !== undefined) {
          yield* pruneStoredQuota(platform, dataDir, ledger, prune);
        }
      })
    );
    return yield* buildResult;
  });

export const quotaSetFlow = (input: {
  readonly provider: string;
  readonly slot: string | undefined;
  readonly region: string | undefined;
  readonly label: string | undefined;
}): Effect.Effect<
  QuotaCommandResult,
  QuotaUsage | ConfigInvalid | ConfigWriteFailed | DataDirCreateFailed | KeychainUnavailable | QuotaLedgerError,
  SnorlaxPlatform | NodeFiles | Secrets | CliStdin
> =>
  Effect.gen(function* () {
    const provider = yield* parseQuotaArg(apiProviderSchema, input.provider, "provider must be zhipu or deepseek");
    const slot = yield* parseSlot(input.slot);
    const region = yield* parseRegion(provider, input.region);
    const label = yield* parseLabel(input.label);
    const rawKey = (yield* (yield* CliStdin).text).trim();
    if (!isSafeKeychainToken(rawKey, 512)) {
      return yield* new QuotaUsage({
        message: "API key must be a single non-empty token without whitespace, quotes, backslashes, or leading '-'"
      });
    }
    const targetAccountKey = slotAccountKey(slot);
    return yield* mutateQuotaConfig(({ config, deviceId, secrets }) =>
      Effect.gen(function* () {
        const existing = config.quotas?.[provider] ?? [];
        const entry: ApiQuotaAccountConfig = definedFields({ slot, region, label });
        const nextList = [...existing.filter((item) => item.slot !== slot), entry].sort((a, b) =>
          a.slot < b.slot ? -1 : a.slot > b.slot ? 1 : 0
        );
        const nextQuotas: QuotasConfig = { ...config.quotas, [provider]: nextList };
        if ((nextQuotas.zhipu?.length ?? 0) + (nextQuotas.deepseek?.length ?? 0) > MAX_API_QUOTA_SLOTS) {
          return yield* new QuotaUsage({
            message: `at most ${MAX_API_QUOTA_SLOTS} API quota slots may be configured across zhipu and deepseek`
          });
        }
        yield* secrets.store(quotaSecretId(deviceId, provider, slot), rawKey);
        return {
          nextConfig: { ...config, quotas: nextQuotas },
          prune: (row) => row.provider === provider && row.accountKey === targetAccountKey
        };
      })
    );
  });

export const quotaRemoveFlow = (input: {
  readonly provider: string;
  readonly slot: string | undefined;
}): Effect.Effect<
  QuotaCommandResult,
  QuotaUsage | ConfigInvalid | ConfigWriteFailed | DataDirCreateFailed | KeychainUnavailable | QuotaLedgerError,
  SnorlaxPlatform | NodeFiles | Secrets
> =>
  Effect.gen(function* () {
    const provider = yield* parseQuotaArg(apiProviderSchema, input.provider, "provider must be zhipu or deepseek");
    const slot = yield* parseSlot(input.slot);
    const targetAccountKey = slotAccountKey(slot);
    return yield* mutateQuotaConfig(({ config, deviceId, secrets }) =>
      Effect.gen(function* () {
        yield* secrets
          .delete(quotaSecretId(deviceId, provider, slot))
          .pipe(Effect.catchTag("StoreBinaryMissing", (error) => Effect.fail(toKeychainUnavailable(error))));
        const nextList = (config.quotas?.[provider] ?? []).filter((item) => item.slot !== slot);
        const { [provider]: _removed, ...otherQuotas } = { ...config.quotas };
        const nextQuotas: QuotasConfig = nextList.length > 0 ? { ...otherQuotas, [provider]: nextList } : otherQuotas;
        const { quotas: _oldQuotas, ...configRest } = config;
        return {
          nextConfig: Object.keys(nextQuotas).length === 0 ? configRest : { ...configRest, quotas: nextQuotas },
          prune: (row) => row.provider === provider && row.accountKey === targetAccountKey
        };
      })
    );
  });

export const quotaToggleFlow = (input: {
  readonly provider: string;
  readonly enabled: boolean;
  readonly label: string | undefined;
}): Effect.Effect<
  QuotaCommandResult,
  QuotaUsage | ConfigInvalid | ConfigWriteFailed | DataDirCreateFailed | QuotaLedgerError,
  SnorlaxPlatform | NodeFiles | Secrets
> =>
  Effect.gen(function* () {
    const providerKey = yield* parseQuotaArg(
      cliProviderSchema,
      input.provider,
      "provider must be codex or agy for enable/disable"
    );
    const provider: QuotaProviderId = providerKey;
    const label = yield* parseLabel(input.label);
    return yield* mutateQuotaConfig(({ config }) =>
      Effect.succeed({
        nextConfig: {
          ...config,
          quotas: {
            ...config.quotas,
            [providerKey]: definedFields({
              enabled: input.enabled,
              label: label ?? config.quotas?.[providerKey]?.label
            })
          }
        },
        prune: input.enabled ? undefined : (row) => row.provider === provider
      })
    );
  });
