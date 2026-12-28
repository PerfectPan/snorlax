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
import { Context, Data, Effect } from "effect";
import * as z from "zod/mini";

import {
  DEFAULT_QUOTA_SLOT,
  definedFields,
  filterActiveDeviceQuotas,
  isSafeKeychainToken,
  mergeQuotas,
  slotAccountKey
} from "../../core/quotas/quotas.ts";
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
import {
  deleteDeviceToken,
  KeychainUnavailable,
  quotaSecretId,
  Secrets,
  storeProgramMissingNotice,
  type StoreBinaryMissing
} from "../../capabilities/secrets/secrets.ts";

/** Invalid arguments passed to `snorlax quota ...`. */
export class QuotaUsage extends Data.TaggedError("QuotaUsage")<{ readonly message: string }> {}

/** The API key text `quota set` reads over stdin so secrets never appear on argv or in logs. */
export class QuotaStdin extends Context.Service<QuotaStdin, { readonly text: Effect.Effect<string> }>()(
  "snorlax/commands/quota/QuotaStdin"
) {}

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
  if (provider !== "zhipu") {
    return Effect.fail(new QuotaUsage({ message: `--region is only supported for zhipu` }));
  }
  return parseQuotaArg(quotaRegionSchema, raw, `invalid region "${raw}"; expected cn or global`);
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
    const localRows = yield* ledger.readLocalQuotas();
    const remoteRows = yield* ledger.readRemoteQuotas();
    const remoteDevices = yield* ledger.readRemoteDevices();
    const keptLocal = localRows.filter((row) => !matches(row));
    if (keptLocal.length !== localRows.length) {
      yield* ledger.replaceLocalQuotas(keptLocal);
    }
    const activeRemoteRows = filterActiveDeviceQuotas(remoteRows, remoteDevices);
    const updatedQuotas = mergeQuotas(keptLocal, activeRemoteRows);
    const updatedDeviceQuotas = [...keptLocal, ...activeRemoteRows];

    const snap = yield* Effect.promise(() => readSnapshotFile(platform, dataDir));
    if (snap.kind !== "ok") {
      return;
    }
    const { quotas: _oldQuotas, deviceQuotas: _oldDeviceQuotas, ...baseSnapshot } = snap.snapshot;
    yield* writeSnapshot(
      platform,
      dataDir,
      definedFields({
        ...baseSnapshot,
        quotas: updatedQuotas.length > 0 ? updatedQuotas : undefined,
        deviceQuotas: updatedDeviceQuotas.length > 0 ? updatedDeviceQuotas : undefined
      })
    );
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
  const snapshot = yield* Effect.promise(() => readSnapshotFile(platform, dataDir));
  const ledgerStatus = yield* readLedgerStatus(platform, dataDir).pipe(Effect.catch(() => Effect.succeed(null)));
  const secretScopeDeviceId = ledgerStatus?.deviceId ?? "uninitialized";
  const quotasConfig = config.quotas;

  const targets: QuotaConfiguredTarget[] = [
    cliQuotaTarget("codex", quotasConfig?.codex),
    cliQuotaTarget("agy", quotasConfig?.agy)
  ];

  for (const provider of ["zhipu", "deepseek"] as const) {
    for (const account of quotasConfig?.[provider] ?? []) {
      const hasKey = yield* secrets.read(quotaSecretId(secretScopeDeviceId, provider, account.slot)).pipe(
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

  return {
    schemaVersion: 1,
    ok: true,
    targets,
    quotas: snapshot.kind === "ok" ? (snapshot.snapshot.quotas ?? []) : []
  } satisfies QuotaCommandResult;
});

export const quotaListFlow = buildResult;

const loadWritableDataDir = Effect.gen(function* () {
  const platform = yield* SnorlaxPlatform;
  const nodeFiles = yield* NodeFiles;
  const dataDir = resolveDataDir(platform);
  yield* ensureDataDir(platform, nodeFiles, dataDir);
  return { platform, dataDir };
});

const withApiSlotLedger = <E>(
  provider: "zhipu" | "deepseek",
  slot: string,
  body: (ctx: {
    readonly platform: Parameters<typeof writeSnapshot>[0];
    readonly dataDir: string;
    readonly config: ConfigValue;
    readonly existing: readonly ApiQuotaAccountConfig[];
    readonly secretId: string;
  }) => Effect.Effect<void, E, Secrets>
) =>
  Effect.gen(function* () {
    const { platform, dataDir } = yield* loadWritableDataDir;
    const targetAccountKey = slotAccountKey(slot);
    yield* withLedger(platform, dataDir, (ledger) =>
      Effect.gen(function* () {
        const secretId = quotaSecretId(ledger.meta.deviceId, provider, slot);
        const config = yield* readConfig(platform, dataDir);
        yield* body({ platform, dataDir, config, existing: config.quotas?.[provider] ?? [], secretId });
        yield* pruneStoredQuota(
          platform,
          dataDir,
          ledger,
          (row) => row.provider === provider && row.accountKey === targetAccountKey
        );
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
  SnorlaxPlatform | NodeFiles | Secrets | QuotaStdin
> =>
  Effect.gen(function* () {
    const provider = yield* parseQuotaArg(apiProviderSchema, input.provider, "provider must be zhipu or deepseek");
    const slot = yield* parseSlot(input.slot);
    const region = yield* parseRegion(provider, input.region);
    const label = yield* parseLabel(input.label);
    const rawKey = (yield* (yield* QuotaStdin).text).trim();
    if (!isSafeKeychainToken(rawKey, 512)) {
      return yield* new QuotaUsage({
        message: "API key must be a single non-empty token without whitespace, quotes, backslashes, or leading '-'"
      });
    }
    const secrets = yield* Secrets;
    return yield* withApiSlotLedger(provider, slot, ({ platform, dataDir, config, existing, secretId }) =>
      Effect.gen(function* () {
        const entry: ApiQuotaAccountConfig = definedFields({ slot, region, label });
        const nextList = [...existing.filter((item) => item.slot !== slot), entry].sort((a, b) =>
          a.slot < b.slot ? -1 : a.slot > b.slot ? 1 : 0
        );
        const nextQuotas: QuotasConfig = { ...config.quotas, [provider]: nextList };
        const totalSlots = (nextQuotas.zhipu?.length ?? 0) + (nextQuotas.deepseek?.length ?? 0);
        if (totalSlots > MAX_API_QUOTA_SLOTS) {
          return yield* new QuotaUsage({
            message: `at most ${MAX_API_QUOTA_SLOTS} API quota slots may be configured across zhipu and deepseek`
          });
        }
        const prevStored = yield* secrets
          .readStored(secretId)
          .pipe(Effect.catchTag("StoreBinaryMissing", () => Effect.succeed(undefined)));
        yield* secrets.store(secretId, rawKey);
        yield* writeConfig(platform, dataDir, { ...config, quotas: nextQuotas }).pipe(
          Effect.onError(() =>
            (prevStored !== undefined ? secrets.store(secretId, prevStored) : secrets.delete(secretId)).pipe(
              Effect.ignore
            )
          )
        );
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
    const secrets = yield* Secrets;
    return yield* withApiSlotLedger(provider, slot, ({ platform, dataDir, config, existing, secretId }) =>
      Effect.gen(function* () {
        const prevStored = yield* secrets
          .readStored(secretId)
          .pipe(Effect.catchTag("StoreBinaryMissing", (error) => Effect.fail(toKeychainUnavailable(error))));
        const deleted = yield* deleteDeviceToken(secretId);
        if (deleted !== undefined) {
          return yield* deleted._tag === "StoreBinaryMissing" ? toKeychainUnavailable(deleted) : deleted;
        }
        const nextList = existing.filter((item) => item.slot !== slot);
        const { [provider]: _removed, ...otherQuotas } = { ...config.quotas };
        const nextQuotas: QuotasConfig = nextList.length > 0 ? { ...otherQuotas, [provider]: nextList } : otherQuotas;
        const { quotas: _oldQuotas, ...configRest } = config;
        const nextConfig: ConfigValue =
          Object.keys(nextQuotas).length === 0 ? configRest : { ...configRest, quotas: nextQuotas };
        yield* writeConfig(platform, dataDir, nextConfig).pipe(
          Effect.onError(() =>
            prevStored !== undefined ? secrets.store(secretId, prevStored).pipe(Effect.ignore) : Effect.void
          )
        );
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

    const { platform, dataDir } = yield* loadWritableDataDir;
    yield* withLedger(platform, dataDir, (ledger) =>
      Effect.gen(function* () {
        const config = yield* readConfig(platform, dataDir);
        const previous = config.quotas?.[providerKey];
        yield* writeConfig(platform, dataDir, {
          ...config,
          quotas: {
            ...config.quotas,
            [providerKey]: definedFields({ enabled: input.enabled, label: label ?? previous?.label })
          }
        });
        if (!input.enabled) {
          yield* pruneStoredQuota(platform, dataDir, ledger, (row) => row.provider === provider);
        }
      })
    );
    return yield* buildResult;
  });
