import * as z from "zod/mini";

import { deviceQuotaSchema } from "./quota.ts";
import {
  agentIdSchema,
  deviceIdSchema,
  localDateSchema,
  localHourTimestampSchema,
  nonNegativeIntSchema,
  nonNegativeNumberSchema,
  schemaVersionSchema,
  syncStateSchema,
  utcTimestampSchema
} from "./shared.ts";

/**
 * The snapshot file `<data>/snapshot.json`: the whole file is rewritten atomically after every
 * refresh. Windows (today, the last 7 and the last 30 days) follow the time zone of the device that shows
 * them; `tokens` is `inputTokens + outputTokens` in the kit convention.
 */

/** Totals of one window. */
export const windowTotalSchema = z.object({
  tokens: nonNegativeIntSchema,
  inputTokens: nonNegativeIntSchema,
  outputTokens: nonNegativeIntSchema,
  cacheReadTokens: nonNegativeIntSchema,
  costUsd: nonNegativeNumberSchema,
  requests: nonNegativeIntSchema,
  sessions: nonNegativeIntSchema,
  unpricedRequests: nonNegativeIntSchema,
  cacheWriteTokens: z.optional(nonNegativeIntSchema),
  reasoningTokens: z.optional(nonNegativeIntSchema),
  timedOutputTokens: z.optional(nonNegativeIntSchema),
  durationMs: z.optional(nonNegativeNumberSchema),
  timedRequests: z.optional(nonNegativeIntSchema)
});
export type WindowTotal = z.output<typeof windowTotalSchema>;

export const byAgentEntrySchema = z.object({
  agent: agentIdSchema,
  today: windowTotalSchema,
  last7d: windowTotalSchema,
  last30d: windowTotalSchema,
  last180d: z.optional(windowTotalSchema)
});
export type ByAgentEntry = z.output<typeof byAgentEntrySchema>;

export const byModelEntrySchema = z.object({
  model: z.string(),
  today: windowTotalSchema,
  last7d: windowTotalSchema,
  last30d: windowTotalSchema,
  last180d: z.optional(windowTotalSchema)
});
export type ByModelEntry = z.output<typeof byModelEntrySchema>;

/** One local day of the daily series; covers the last 180 local days including today. */
export const dailyEntrySchema = z.object({
  date: localDateSchema,
  tokens: nonNegativeIntSchema,
  costUsd: nonNegativeNumberSchema,
  // Optional for older snapshots; absence means pricing completeness is unknown.
  requests: z.optional(nonNegativeIntSchema),
  unpricedRequests: z.optional(nonNegativeIntSchema)
});
export type DailyEntry = z.output<typeof dailyEntrySchema>;

/** One local hour of today. */
export const hourlyEntrySchema = z.object({
  hour: localHourTimestampSchema,
  tokens: nonNegativeIntSchema,
  costUsd: z.optional(nonNegativeNumberSchema),
  requests: z.optional(nonNegativeIntSchema)
});
export type HourlyEntry = z.output<typeof hourlyEntrySchema>;

/** One local hour-of-day bucket aggregated over the last 30 local days. */
export const hourlyProfileEntrySchema = z.object({
  hourOfDay: nonNegativeIntSchema.check(z.maximum(23)),
  tokens: nonNegativeIntSchema,
  costUsd: nonNegativeNumberSchema,
  requests: nonNegativeIntSchema
});
export type HourlyProfileEntry = z.output<typeof hourlyProfileEntrySchema>;

export const byDeviceEntrySchema = z.object({
  deviceId: deviceIdSchema,
  name: z.nullable(z.string()),
  isThisDevice: z.boolean(),
  lastPushAt: z.nullable(utcTimestampSchema),
  today: windowTotalSchema,
  last7d: windowTotalSchema,
  last30d: windowTotalSchema,
  last180d: z.optional(windowTotalSchema),
  daily: z.optional(z.array(dailyEntrySchema)),
  hourlyToday: z.optional(z.array(hourlyEntrySchema)),
  hourlyProfile30d: z.optional(z.array(hourlyProfileEntrySchema))
});
export type ByDeviceEntry = z.output<typeof byDeviceEntrySchema>;

/** Cross-section of usage for one `(deviceId, agent, model)` tuple. */
export const breakdownEntrySchema = z.object({
  deviceId: deviceIdSchema,
  agent: agentIdSchema,
  model: z.string(),
  today: windowTotalSchema,
  last7d: windowTotalSchema,
  last30d: windowTotalSchema,
  last180d: z.optional(windowTotalSchema)
});
export type BreakdownEntry = z.output<typeof breakdownEntrySchema>;

export const snapshotStatusSchema = z.object({
  lastScanAt: z.nullable(utcTimestampSchema),
  sync: z.object({ state: syncStateSchema, at: z.nullable(utcTimestampSchema) }),
  failuresByAgent: z.record(agentIdSchema, nonNegativeIntSchema),
  paired: z.boolean()
});
export type SnapshotStatus = z.output<typeof snapshotStatusSchema>;

export const snapshotSchema = z.object({
  schemaVersion: schemaVersionSchema,
  generatedAt: utcTimestampSchema,
  timeZone: z.string().check(z.minLength(1)),
  totals: z.object({
    today: windowTotalSchema,
    last7d: windowTotalSchema,
    last30d: windowTotalSchema,
    last180d: z.optional(windowTotalSchema)
  }),
  byAgent: z.array(byAgentEntrySchema),
  byModel: z.array(byModelEntrySchema),
  byDevice: z.array(byDeviceEntrySchema),
  daily: z.array(dailyEntrySchema),
  hourlyToday: z.array(hourlyEntrySchema),
  hourlyProfile30d: z.optional(z.array(hourlyProfileEntrySchema)),
  breakdown: z.optional(z.array(breakdownEntrySchema)),
  quotas: z.optional(z.array(deviceQuotaSchema)),
  deviceQuotas: z.optional(z.array(deviceQuotaSchema)),
  status: snapshotStatusSchema
});
export type Snapshot = z.output<typeof snapshotSchema>;
