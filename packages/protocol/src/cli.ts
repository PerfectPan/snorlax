import * as z from "zod/mini";

import {
  deviceQuotaSchema,
  quotaProviderIdSchema,
  quotaRegionSchema,
  quotaSafeLabelSchema,
  quotaSlotNameSchema
} from "./quota.ts";
import {
  agentIdSchema,
  deviceIdSchema,
  nonNegativeIntSchema,
  schemaVersionSchema,
  syncStateSchema,
  utcTimestampSchema
} from "./shared.ts";
import { snapshotSchema } from "./snapshot.ts";

/**
 * The `--json` outputs of the `snorlax` CLI. With `--json`, stdout carries exactly one JSON
 * object: one of the success shapes here, or `failureSchema` for any non-zero exit. Unknown keys are dropped
 * on parse, so a newer collector's output still decodes.
 */

/** Failure body printed on stdout (with `--json`) for every non-zero exit. */
export const failureSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(false),
  error: z.object({
    code: z.string().check(z.minLength(1)),
    message: z.string()
  })
});
export type Failure = z.output<typeof failureSchema>;

/** Known failure codes plus `invalid-arguments` for exit 2; the schema stays a plain string so new codes parse. */
export type FailureCode =
  | "invalid-arguments"
  | "locked"
  | "node-version"
  | "data-dir"
  | "keychain"
  | "network"
  | "unauthorized"
  | "conflict"
  | "forbidden"
  | "invalid-response"
  | "pricing"
  | "internal";

/** Success body of commands that have nothing to report (`unpair`, `install`). */
export const okSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true)
});
export type Ok = z.output<typeof okSchema>;

/**
 * Success body of `uninstall`. `keptEntries` is present only when `--data` deleted the data directory's
 * snorlax entries: the entries it kept because snorlax did not write them, relative to the data directory and
 * sorted (`logs/<name>` for one inside `logs/`); empty when the directory itself was removed.
 */
export const uninstallResultSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  keptEntries: z.optional(z.array(z.string().check(z.minLength(1))))
});
export type UninstallResult = z.output<typeof uninstallResultSchema>;

/**
 * Success body of `snapshot --json`: the snapshot itself is the `snapshot` schema, and
 * the command wraps it in the usual output envelope.
 */
export const snapshotOutputSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  snapshot: snapshotSchema
});
export type SnapshotOutput = z.output<typeof snapshotOutputSchema>;

/** Success body of `refresh` and `rebuild`; `sync.ok: false` still exits 0. */
export const refreshResultSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  scannedAt: utcTimestampSchema,
  records: nonNegativeIntSchema,
  failures: nonNegativeIntSchema,
  sync: z.object({
    ok: z.boolean(),
    state: syncStateSchema,
    pushed: nonNegativeIntSchema,
    pulled: nonNegativeIntSchema,
    /**
     * Plain-text reason for `failed` or `revoked`, and for `unpaired` when the store program is missing.
     * Omitted when the sync has nothing to explain.
     */
    message: z.optional(z.string())
  })
});
export type RefreshResult = z.output<typeof refreshResultSchema>;

/** Success body of `pair`. */
export const pairResultSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  deviceId: deviceIdSchema,
  name: z.string().check(z.minLength(1))
});
export type PairResult = z.output<typeof pairResultSchema>;

/** One detected agent as `status` lists them; stat-only detection, so `runnable` never appears. */
export const detectedAgentSchema = z.object({
  agent: agentIdSchema,
  displayName: z.string().check(z.minLength(1)),
  status: z.enum(["runnable", "found", "missing", "unknown"])
});
export type DetectedAgent = z.output<typeof detectedAgentSchema>;

/**
 * Success body of `status`. `pricingChanged` is true when the ledger's stored costs were not priced with
 * this collector's pricing table — another table, or none for a ledger scanned before pricing existed;
 * `snorlax rebuild --days 180` prices them again.
 */
export const statusSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  version: z.string().check(z.minLength(1)),
  dataDir: z.string().check(z.minLength(1)),
  device: z.object({
    id: z.nullable(deviceIdSchema),
    name: z.nullable(z.string())
  }),
  lastScanAt: z.nullable(utcTimestampSchema),
  sync: z.object({ state: syncStateSchema, at: z.nullable(utcTimestampSchema) }),
  failuresByAgent: z.record(agentIdSchema, nonNegativeIntSchema),
  pricingChanged: z.boolean(),
  agents: z.array(detectedAgentSchema),
  quotas: z.optional(z.array(deviceQuotaSchema))
});
export type Status = z.output<typeof statusSchema>;

/** One configured quota account target reported by `snorlax quota ... --json`. */
export const quotaConfiguredTargetSchema = z.object({
  provider: quotaProviderIdSchema,
  kind: z.enum(["cli", "api"]),
  slot: z.nullable(quotaSlotNameSchema),
  region: z.nullable(quotaRegionSchema),
  label: z.nullable(quotaSafeLabelSchema),
  enabled: z.boolean(),
  hasKey: z.boolean()
});
export type QuotaConfiguredTarget = z.output<typeof quotaConfiguredTargetSchema>;

/** Success body of `snorlax quota list|set|remove|enable|disable --json`. */
export const quotaCommandResultSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  targets: z.array(quotaConfiguredTargetSchema),
  quotas: z.array(deviceQuotaSchema)
});
export type QuotaCommandResult = z.output<typeof quotaCommandResultSchema>;

/** One `doctor` check result. */
export const doctorCheckSchema = z.object({
  id: z.string().check(z.minLength(1)),
  status: z.enum(["ok", "warn", "error"]),
  detail: z.string()
});
export type DoctorCheck = z.output<typeof doctorCheckSchema>;

/**
 * Success body of `doctor`. The command exits 0 whenever it completes; `healthy` is false when any check
 * reported `error`, mirroring how a refresh whose sync failed still exits 0.
 */
export const doctorSchema = z.object({
  schemaVersion: schemaVersionSchema,
  ok: z.literal(true),
  healthy: z.boolean(),
  checks: z.array(doctorCheckSchema)
});
export type Doctor = z.output<typeof doctorSchema>;
