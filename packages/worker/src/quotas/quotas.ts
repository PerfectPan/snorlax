import type { DeviceQuota } from "@rivus/snorlax-protocol";

import type { D1Database } from "../db.ts";
import { ensureQuotaSalt, readActiveQuotas, replaceDeviceQuotas } from "./store.ts";

/**
 * Quota snapshot use cases: a device replaces its own quota snapshot atomically, and any active
 * device pulls snapshots from all non-revoked devices alongside the shared HMAC salt.
 */

class ForeignDeviceWrite extends Error {
  readonly _tag = "ForeignDeviceWrite";
}

export const quotasErrors = [ForeignDeviceWrite] as const;

interface QuotasDeps {
  readonly db: D1Database;
  readonly now: () => number;
}

interface PushQuotasInput {
  readonly deviceId: string;
  readonly pathDeviceId: string;
  readonly quotas: readonly DeviceQuota[];
}

export const pushQuotas = async (
  { db, now }: QuotasDeps,
  input: PushQuotasInput
): Promise<{ readonly updated: number; readonly quotaSalt: string }> => {
  if (input.pathDeviceId !== input.deviceId) {
    throw new ForeignDeviceWrite("a device token may only write its own device's path");
  }
  if (input.quotas.some((quota) => quota.deviceId !== input.deviceId)) {
    throw new ForeignDeviceWrite("every quota's deviceId must equal the path's device id");
  }
  const quotaSalt = await ensureQuotaSalt(db);
  await replaceDeviceQuotas(db, input.deviceId, input.quotas, now());
  return { updated: input.quotas.length, quotaSalt };
};

export const pullQuotas = async (
  db: D1Database
): Promise<{ readonly quotaSalt: string; readonly quotas: DeviceQuota[] }> => {
  const quotaSalt = await ensureQuotaSalt(db);
  const quotas = await readActiveQuotas(db);
  return { quotaSalt, quotas };
};
