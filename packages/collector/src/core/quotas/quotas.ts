import { createHmac } from "node:crypto";

import type { QuotaReading } from "@rivus/agent-kit/quota";
import {
  deviceQuotaSchema,
  quotaItemIdSchema,
  quotaSafeLabelSchema,
  quotaWindowLabelSchema,
  type DeviceQuota,
  type QuotaBalance,
  type QuotaErrorCode,
  type QuotaProviderId,
  type QuotaRegion,
  type QuotaWindow
} from "@rivus/snorlax-protocol";
import * as z from "zod/mini";

import type { RemoteDeviceRow } from "../buckets/buckets.ts";

/**
 * Pure domain helpers for sanitized account quotas: two-track account keys, deterministic sorting,
 * reading mapping, activity-driven probe gating, and 7-day pruning for superseded OAuth accounts.
 */

const QUOTA_PROVIDERS: readonly QuotaProviderId[] = ["zhipu", "codex", "deepseek", "agy"];
const REMOTE_FRESH_MS = 240_000;
const MAX_CLOCK_SKEW_MS = 60_000;
const MAX_DATE_MS = 8_640_000_000_000_000;

/**
 * Superseded OAuth `acct:*` rows are pruned after 7 days.
 *
 * @internal
 */
export const SUPERSEDED_OAUTH_TTL_MS = 7 * 86_400_000;

export const DEFAULT_QUOTA_SLOT = "default";

const PROVIDER_ORDER = new Map<QuotaProviderId, number>(QUOTA_PROVIDERS.map((provider, index) => [provider, index]));

/** Builds an opaque `acct:<16 hex>` fingerprint using the deployment's shared HMAC salt. */
export const hmacAccountKey = (saltHex: string, provider: QuotaProviderId, rawAccountId: string): string => {
  const normalized = `${provider}:${rawAccountId.trim().toLowerCase()}`;
  const digest = createHmac("sha256", Buffer.from(saltHex, "hex")).update(normalized).digest("hex");
  return `acct:${digest.slice(0, 16)}`;
};

/** Builds a slot key (`slot:<name>`) for API-key providers or unattributed OAuth readings. */
export const slotAccountKey = (slot: string = DEFAULT_QUOTA_SLOT): string => `slot:${slot}`;

/** Removes `undefined`-valued keys from an object literal, preserving `""`, `0`, `false`, and `null`. */
type DefinedFields<T> = {
  [K in keyof T as undefined extends T[K] ? K : never]?: Exclude<T[K], undefined>;
} & {
  [K in keyof T as undefined extends T[K] ? never : K]: T[K];
};

export const definedFields = <T extends Record<string, unknown>>(value: T): DefinedFields<T> => {
  const fields = { ...value } as Record<string | symbol, unknown>;
  for (const key of Reflect.ownKeys(fields)) {
    if (fields[key] === undefined) {
      delete fields[key];
    }
  }
  return fields as DefinedFields<T>;
};

const hasUnsafeIdentifierChars = (raw: string): boolean =>
  raw.includes("@") || raw.includes("/") || raw.includes("\\") || /^[A-Za-z]:/.test(raw);

const sanitizePlainText = <S extends z.core.$ZodType<string>>(
  raw: string | null | undefined,
  maxLen: number,
  schema: S
): string | null => {
  if (raw === null || raw === undefined || hasUnsafeIdentifierChars(raw) || raw.includes(":")) {
    return null;
  }
  const cleaned = raw
    .replaceAll(/[^A-Za-z0-9._ -]+/g, " ")
    .replaceAll(/\s+/g, " ")
    .trim()
    .slice(0, maxLen)
    .trim();
  if (cleaned === "") {
    return null;
  }
  const parsed = z.safeParse(schema, cleaned);
  return parsed.success ? parsed.data : null;
};

/** Sanitizes an optional label or plan name so emails, paths, and colons can never cross the boundary. */
export const sanitizeSafeLabel = (raw: string | null | undefined): string | null =>
  sanitizePlainText(raw, 32, quotaSafeLabelSchema);

const sanitizeQuotaItemId = (raw: string | null | undefined, fallback: string): string => {
  if (raw === null || raw === undefined || hasUnsafeIdentifierChars(raw)) {
    return fallback;
  }
  const cleaned = raw
    .replaceAll(/[^A-Za-z0-9._:-]+/g, "-")
    .replaceAll(/:+/g, ":")
    .replace(/^[-:]+|[-:]+$/g, "")
    .slice(0, 64)
    .replace(/[-:]+$/g, "");
  const parsed = z.safeParse(quotaItemIdSchema, cleaned);
  return parsed.success ? parsed.data : fallback;
};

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
  const label =
    sanitizePlainText(raw.label, 40, quotaWindowLabelSchema) ??
    sanitizePlainText(id.replaceAll(":", " "), 40, quotaWindowLabelSchema) ??
    `window-${index}`;
  return definedFields({
    id,
    label,
    group: sanitizePlainText(raw.group, 40, quotaWindowLabelSchema) ?? undefined,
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
  const parsed = z.safeParse(deviceQuotaSchema, {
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
  });
  return parsed.success ? parsed.data : failureQuota(deviceId, target, accountKey, "error", "invalid_response", nowMs);
};

const observedMsOf = (quota: DeviceQuota): number => {
  const ms = Date.parse(quota.observedAt);
  return Number.isFinite(ms) ? ms : 0;
};

const compareLex = (a: string, b: string): number => (a < b ? -1 : a > b ? 1 : 0);

const compareQuota = (a: DeviceQuota, b: DeviceQuota): number =>
  (PROVIDER_ORDER.get(a.provider) ?? 99) - (PROVIDER_ORDER.get(b.provider) ?? 99) ||
  compareLex(a.accountKey, b.accountKey);

/** Returns a deterministically sorted copy of per-device quota rows. */
export const sortDeviceQuotas = (rows: readonly DeviceQuota[]): DeviceQuota[] =>
  [...rows].sort((a, b) => compareQuota(a, b) || compareLex(a.deviceId, b.deviceId));

const canonicalizeQuotas = (rows: readonly DeviceQuota[]): string | undefined => {
  const parsed: DeviceQuota[] = [];
  for (const row of sortDeviceQuotas(rows)) {
    const result = z.safeParse(deviceQuotaSchema, row);
    if (!result.success) {
      return undefined;
    }
    parsed.push(result.data);
  }
  return JSON.stringify(parsed);
};

/** Compares two quota lists canonically using `deviceQuotaSchema` output order; fails closed on invalid rows. */
export const sameQuotaRows = (a: readonly DeviceQuota[], b: readonly DeviceQuota[]): boolean => {
  if (a.length !== b.length) {
    return false;
  }
  const left = canonicalizeQuotas(a);
  const right = canonicalizeQuotas(b);
  return left !== undefined && right !== undefined && left === right;
};

const hasAgentActivityForProvider = (provider: QuotaProviderId, scannedAgents: ReadonlySet<string>): boolean => {
  if (scannedAgents.size === 0) {
    return false;
  }
  if (provider === "codex" || provider === "agy") {
    return scannedAgents.has(provider);
  }
  for (const agent of scannedAgents) {
    if (agent !== "codex" && agent !== "agy") {
      return true;
    }
  }
  return false;
};

export interface ProbeGateInput {
  readonly provider: QuotaProviderId;
  readonly force: boolean;
  readonly nowMs: number;
  readonly existingLocal: DeviceQuota | undefined;
  readonly remoteWinner: DeviceQuota | undefined;
  readonly scannedAgents: ReadonlySet<string>;
}

const windowHasUsage = (window: DeviceQuota["windows"][number]): boolean =>
  (window.usedPercent ?? 0) > 0 ||
  (window.remainingPercent !== null && window.remainingPercent < 100) ||
  (window.used ?? 0) > 0 ||
  (window.remaining !== undefined &&
    (window.remaining <= 0 || (window.limit !== undefined && window.remaining < window.limit)));

const crossedResetWindow = (quota: DeviceQuota, nowMs: number): boolean => {
  if (quota.status !== "ok") {
    return false;
  }
  const observedMs = observedMsOf(quota);
  return quota.windows.some((window) => {
    if (window.resetsAt === null || !windowHasUsage(window)) {
      return false;
    }
    const resetsMs = Date.parse(window.resetsAt);
    return Number.isFinite(resetsMs) && observedMs < resetsMs && resetsMs <= nowMs;
  });
};

/**
 * Activity-driven gate for background quota probes:
 * - `force` always probes (manual Sync / `snorlax refresh --quota`).
 * - A fresh `status: "ok"` snapshot from another device within 4 minutes skips background probing.
 * - Otherwise probe on first bootstrap, matching incremental agent activity, or a crossed reset boundary.
 */
export const shouldProbeQuotaTarget = (input: ProbeGateInput): boolean => {
  if (input.force) {
    return true;
  }
  const remote = input.remoteWinner;
  if (remote !== undefined && remote.status === "ok") {
    const ageMs = input.nowMs - observedMsOf(remote);
    if (ageMs >= -MAX_CLOCK_SKEW_MS && ageMs <= REMOTE_FRESH_MS) {
      return false;
    }
  }
  return (
    input.existingLocal === undefined ||
    hasAgentActivityForProvider(input.provider, input.scannedAgents) ||
    crossedResetWindow(input.existingLocal, input.nowMs)
  );
};

/** True when a local OAuth `acct:*` row has been superseded by another account for over 7 days. */
export const isExpiredSupersededOAuth = (row: DeviceQuota, activeAccountKey: string, nowMs: number): boolean =>
  row.accountKey.startsWith("acct:") &&
  row.accountKey !== activeAccountKey &&
  nowMs - observedMsOf(row) > SUPERSEDED_OAUTH_TTL_MS;

/**
 * Validates that a secret value can be passed safely after `-w` to `security -i` without
 * tokenizer splitting or quote/escape injection. Allows leading `-` for base64url device tokens.
 */
export const isSafeKeychainSecret = (value: string, maxLength = 1024): boolean => {
  if (value.length === 0 || value.length > maxLength) {
    return false;
  }
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x20 || code > 0x7e || code === 0x22 || code === 0x27 || code === 0x5c) {
      return false;
    }
  }
  return true;
};

/** Validates that a token or identifier can be passed safely as a single unquoted argument to `security -i`. */
export const isSafeKeychainToken = (value: string, maxLength = 512): boolean =>
  !value.startsWith("-") && isSafeKeychainSecret(value, maxLength);

/** Excludes quota rows belonging to devices marked revoked in `remote_devices`, keeping `selfDeviceId`. */
export const filterActiveDeviceQuotas = (
  quotas: readonly DeviceQuota[],
  remoteDevices: readonly RemoteDeviceRow[],
  selfDeviceId?: string
): DeviceQuota[] => {
  const revokedIds = new Set(remoteDevices.filter((device) => device.revoked).map((device) => device.id));
  return revokedIds.size === 0
    ? [...quotas]
    : quotas.filter((row) => row.deviceId === selfDeviceId || !revokedIds.has(row.deviceId));
};

/**
 * Sorts quota rows newest-first and caps the upload payload at `maxRows` (Worker limit: 32).
 * Pre-pair un-salted OAuth placeholders are already dropped by `setQuotaSalt` on sync, so any
 * remaining `slot:default` OAuth row is an unattributed reading without PII and is safe to sync.
 */
export const selectPushableQuotas = (rows: readonly DeviceQuota[], maxRows = 32): DeviceQuota[] =>
  [...rows].sort((a, b) => observedMsOf(b) - observedMsOf(a) || compareQuota(a, b)).slice(0, maxRows);
