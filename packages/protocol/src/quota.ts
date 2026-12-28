import * as z from "zod/mini";

import { deviceIdSchema, nonNegativeNumberSchema, utcTimestampSchema } from "./shared.ts";

/**
 * Sanitized account quota and balance snapshots. Only numeric metrics, closed enums, opaque HMAC
 * account fingerprints (`acct:<16 hex>`) or slot names (`slot:<name>`), and short safe labels
 * without emails or paths may cross the Worker HTTP boundary.
 */

export const quotaProviderIdSchema = z.enum(["zhipu", "codex", "deepseek", "agy"]);
export type QuotaProviderId = z.output<typeof quotaProviderIdSchema>;

export const quotaSlotNameSchema = z.string().check(z.regex(/^[a-z0-9][a-z0-9_-]{0,31}$/));

export const quotaAccountKeySchema = z.string().check(z.regex(/^(?:slot:[a-z0-9][a-z0-9_-]{0,31}|acct:[0-9a-f]{16})$/));

/** Short human-readable label or plan name; rejects `@`, `/`, `\`, and `:` so emails and paths cannot pass. */
export const quotaSafeLabelSchema = z.string().check(z.regex(/^[A-Za-z0-9][A-Za-z0-9._ -]{0,31}$/));

export const quotaStatusSchema = z.enum(["ok", "error", "unsupported"]);
export type QuotaStatus = z.output<typeof quotaStatusSchema>;

export const quotaErrorCodeSchema = z.enum([
  "unauthenticated",
  "unauthorized",
  "rate_limited",
  "timeout",
  "unavailable",
  "invalid_response"
]);
export type QuotaErrorCode = z.output<typeof quotaErrorCodeSchema>;

export const quotaUnitSchema = z.enum(["tokens", "requests", "credits", "USD"]);
export type QuotaUnit = z.output<typeof quotaUnitSchema>;

export const quotaBalanceUnitSchema = z.enum(["CNY", "USD", "credits"]);
export type QuotaBalanceUnit = z.output<typeof quotaBalanceUnitSchema>;

/** Item identifier for windows and balances; allows colon-delimited namespaces while rejecting emails and paths. */
export const quotaItemIdSchema = z
  .string()
  .check(z.minLength(1), z.maxLength(64), z.regex(/^[A-Za-z0-9][A-Za-z0-9._-]*(?::[A-Za-z0-9][A-Za-z0-9._-]*)*$/));

/** Window label or group text; rejects `@`, `/`, `\`, and `:` so emails and paths cannot pass. */
export const quotaWindowLabelSchema = z
  .string()
  .check(z.minLength(1), z.maxLength(40), z.regex(/^[A-Za-z0-9][A-Za-z0-9._ -]*$/));

const percentSchema = z.number().check(z.minimum(0), z.maximum(100));

const quotaWindowFields = {
  id: quotaItemIdSchema,
  label: quotaWindowLabelSchema,
  group: z.optional(quotaWindowLabelSchema),
  windowSeconds: z.nullable(nonNegativeNumberSchema),
  remainingPercent: z.nullable(percentSchema),
  usedPercent: z.nullable(percentSchema),
  remaining: z.optional(z.number()),
  limit: z.optional(nonNegativeNumberSchema),
  used: z.optional(nonNegativeNumberSchema),
  unit: z.optional(quotaUnitSchema),
  resetsAt: z.nullable(utcTimestampSchema)
};

export const quotaWindowSchema = z.object(quotaWindowFields);
export const strictQuotaWindowSchema = z.strictObject(quotaWindowFields);
export type QuotaWindow = z.output<typeof quotaWindowSchema>;

const quotaBalanceFields = {
  id: quotaItemIdSchema,
  unit: quotaBalanceUnitSchema,
  available: z.boolean(),
  unlimited: z.boolean(),
  remaining: z.nullable(z.number()),
  granted: z.optional(z.number()),
  toppedUp: z.optional(z.number()),
  limit: z.optional(nonNegativeNumberSchema)
};

export const quotaBalanceSchema = z.object(quotaBalanceFields);
export const strictQuotaBalanceSchema = z.strictObject(quotaBalanceFields);
export type QuotaBalance = z.output<typeof quotaBalanceSchema>;

const deviceQuotaFields = {
  deviceId: deviceIdSchema,
  provider: quotaProviderIdSchema,
  accountKey: quotaAccountKeySchema,
  label: z.nullable(quotaSafeLabelSchema),
  plan: z.nullable(quotaSafeLabelSchema),
  status: quotaStatusSchema,
  errorCode: z.nullable(quotaErrorCodeSchema),
  observedAt: utcTimestampSchema,
  windows: z.array(quotaWindowSchema).check(z.maxLength(24)),
  balances: z.array(quotaBalanceSchema).check(z.maxLength(8))
};

export const deviceQuotaSchema = z.object(deviceQuotaFields);
export type DeviceQuota = z.output<typeof deviceQuotaSchema>;

export const strictDeviceQuotaSchema = z.strictObject({
  ...deviceQuotaFields,
  windows: z.array(strictQuotaWindowSchema).check(z.maxLength(24)),
  balances: z.array(strictQuotaBalanceSchema).check(z.maxLength(8))
});

export const quotaSaltSchema = z.string().check(z.regex(/^[0-9a-f]{64}$/));
export const quotaRegionSchema = z.enum(["cn", "global"]);
export type QuotaRegion = z.output<typeof quotaRegionSchema>;
