import type { QuotaReading } from "@rivus/agent-kit/quota";
import {
  deviceQuotaSchema,
  type DeviceQuota,
  type QuotaBalance,
  type QuotaErrorCode,
  type QuotaProviderId,
  type QuotaRegion,
  type QuotaWindow
} from "@rivus/snorlax-protocol";
import * as z from "zod/mini";

import { definedFields, sanitizeQuotaItemId, sanitizeSafeLabel, sanitizeWindowText } from "../../core/quotas/quotas.ts";

const MAX_DATE_MS = 8_640_000_000_000_000;

const safeIsoTimestamp = (ms: number | null): string | null =>
  ms !== null && Number.isFinite(ms) && Math.abs(ms) <= MAX_DATE_MS ? new Date(ms).toISOString() : null;

export interface QuotaTarget {
  readonly provider: QuotaProviderId;
  readonly kind: "oauth" | "api";
  readonly slot: string;
  readonly region: QuotaRegion | undefined;
  readonly label: string | null;
}

const mapWindow = (raw: QuotaReading["windows"][number], index: number): QuotaWindow | null => {
  const resetsAt = raw.resetsAtMs === null ? null : safeIsoTimestamp(raw.resetsAtMs);
  if (raw.resetsAtMs !== null && resetsAt === null) {
    return null;
  }
  const id = sanitizeQuotaItemId(raw.id, `window-${index}`);
  const fallbackLabel = sanitizeWindowText(id.replaceAll(":", " "), 40) ?? `window-${index}`;
  const label = sanitizeWindowText(raw.label, 40) ?? fallbackLabel;
  return definedFields({
    id,
    label,
    group: sanitizeWindowText(raw.group, 40) ?? undefined,
    windowSeconds: raw.windowSeconds,
    remainingPercent: raw.remainingPercent,
    usedPercent: raw.usedPercent,
    resetsAt,
    remaining: raw.remaining,
    limit: raw.limit,
    used: raw.used,
    unit: raw.unit
  });
};

const mapBalance = (raw: QuotaReading["balances"][number], index: number): QuotaBalance =>
  definedFields({
    id: sanitizeQuotaItemId(raw.id, `balance-${index}`),
    unit: raw.unit,
    available: raw.available,
    unlimited: raw.unlimited,
    remaining: raw.remaining,
    granted: raw.granted,
    toppedUp: raw.toppedUp,
    limit: raw.limit
  });

export const failureQuota = (
  deviceId: string,
  target: QuotaTarget,
  accountKey: string,
  status: "error" | "unsupported",
  errorCode: QuotaErrorCode | null,
  nowMs: number
): DeviceQuota => ({
  deviceId,
  provider: target.provider,
  accountKey,
  label: target.label,
  plan: null,
  status,
  errorCode,
  observedAt: new Date(nowMs).toISOString(),
  windows: [],
  balances: []
});

export const toDeviceQuota = (
  deviceId: string,
  target: QuotaTarget,
  accountKey: string,
  reading: QuotaReading,
  nowMs: number
): DeviceQuota => {
  const observedAt = safeIsoTimestamp(reading.observedAtMs);
  if (observedAt === null) {
    return failureQuota(deviceId, target, accountKey, "error", "invalid_response", nowMs);
  }
  const windows: QuotaWindow[] = [];
  for (const [index, raw] of reading.windows.slice(0, 24).entries()) {
    const mapped = mapWindow(raw, index);
    if (mapped === null) {
      return failureQuota(deviceId, target, accountKey, "error", "invalid_response", nowMs);
    }
    windows.push(mapped);
  }
  const candidate: DeviceQuota = {
    deviceId,
    provider: target.provider,
    accountKey,
    label: target.label,
    plan: sanitizeSafeLabel(reading.plan),
    status: "ok",
    errorCode: null,
    observedAt,
    windows,
    balances: reading.balances.slice(0, 8).map(mapBalance)
  };
  const parsed = z.safeParse(deviceQuotaSchema, candidate);
  return parsed.success ? parsed.data : failureQuota(deviceId, target, accountKey, "error", "invalid_response", nowMs);
};
