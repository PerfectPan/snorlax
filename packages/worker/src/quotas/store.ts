import * as z from "zod/mini";

import { deviceQuotaSchema, quotaSaltSchema, type DeviceQuota } from "@rivus/snorlax-protocol";

import type { D1Database } from "../db.ts";
import { generateRandomHex } from "../tokens.ts";

/**
 * SQL on `quota_meta` and `quotas`. Every row and JSON payload is parsed with `zod/mini` at this
 * boundary so use cases only see typed values.
 */

const saltRowSchema = z.object({ quota_salt: quotaSaltSchema });

const quotaRawRowSchema = z.object({
  deviceId: z.string(),
  provider: z.string(),
  accountKey: z.string(),
  label: z.nullable(z.string()),
  plan: z.nullable(z.string()),
  status: z.string(),
  errorCode: z.nullable(z.string()),
  observedAt: z.string(),
  windowsJson: z.string(),
  balancesJson: z.string()
});

/** Returns the deployment's shared HMAC salt, creating it once on first use. */
export const ensureQuotaSalt = async (db: D1Database): Promise<string> => {
  const existing = await db.prepare("SELECT quota_salt FROM quota_meta WHERE id = 0").first();
  if (existing !== null) {
    return z.parse(saltRowSchema, existing).quota_salt;
  }
  const candidate = generateRandomHex(32);
  await db
    .prepare("INSERT INTO quota_meta (id, quota_salt) VALUES (0, ?1) ON CONFLICT (id) DO NOTHING")
    .bind(candidate)
    .run();
  const row = await db.prepare("SELECT quota_salt FROM quota_meta WHERE id = 0").first();
  return z.parse(saltRowSchema, row).quota_salt;
};

const INSERT_QUOTA_SQL = `INSERT INTO quotas (
  device_id, provider, account_key, label, plan, status, error_code,
  observed_at, windows_json, balances_json, updated_at
) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
ON CONFLICT (device_id, provider, account_key) DO UPDATE SET
  label = excluded.label,
  plan = excluded.plan,
  status = excluded.status,
  error_code = excluded.error_code,
  observed_at = excluded.observed_at,
  windows_json = excluded.windows_json,
  balances_json = excluded.balances_json,
  updated_at = excluded.updated_at`;

/** Atomically replaces every quota row owned by `deviceId` in a single D1 batch. */
export const replaceDeviceQuotas = async (
  db: D1Database,
  deviceId: string,
  quotas: readonly DeviceQuota[],
  updatedAt: number
): Promise<void> => {
  const statements = [
    db.prepare("DELETE FROM quotas WHERE device_id = ?1").bind(deviceId),
    ...quotas.map((quota) =>
      db
        .prepare(INSERT_QUOTA_SQL)
        .bind(
          quota.deviceId,
          quota.provider,
          quota.accountKey,
          quota.label,
          quota.plan,
          quota.status,
          quota.errorCode,
          quota.observedAt,
          JSON.stringify(quota.windows),
          JSON.stringify(quota.balances),
          updatedAt
        )
    )
  ];
  await db.batch(statements);
};

/** Reads every quota snapshot belonging to an active (non-revoked) device. */
export const readActiveQuotas = async (db: D1Database): Promise<DeviceQuota[]> => {
  const result = await db
    .prepare(
      `SELECT q.device_id AS deviceId, q.provider, q.account_key AS accountKey, q.label, q.plan,
              q.status, q.error_code AS errorCode, q.observed_at AS observedAt,
              q.windows_json AS windowsJson, q.balances_json AS balancesJson
       FROM quotas q
       INNER JOIN devices d ON d.id = q.device_id
       WHERE d.revoked_at IS NULL
       ORDER BY q.provider, q.account_key, q.updated_at DESC, q.device_id`
    )
    .all();
  return result.results.map((row) => {
    const raw = z.parse(quotaRawRowSchema, row);
    return z.parse(deviceQuotaSchema, {
      deviceId: raw.deviceId,
      provider: raw.provider,
      accountKey: raw.accountKey,
      label: raw.label,
      plan: raw.plan,
      status: raw.status,
      errorCode: raw.errorCode,
      observedAt: raw.observedAt,
      windows: JSON.parse(raw.windowsJson),
      balances: JSON.parse(raw.balancesJson)
    });
  });
};
