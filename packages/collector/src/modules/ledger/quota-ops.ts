import type { DeviceQuota } from "@rivus/snorlax-protocol";
import { Effect } from "effect";

import { parseRows, quotaOf, quotaRowSchema, type LedgerUnreadable } from "./rows.ts";
import type { SqliteDatabase } from "./sqlite.ts";

const QUOTA_COLUMNS =
  "device_id, provider, account_key, label, plan, status, error_code, observed_at, windows_json, balances_json";

const INSERT_QUOTA_SQL = `INSERT INTO quotas (${QUOTA_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`;

const quotaParams = (targetDeviceId: string, row: DeviceQuota) =>
  [
    targetDeviceId,
    row.provider,
    row.accountKey,
    row.label,
    row.plan,
    row.status,
    row.errorCode,
    row.observedAt,
    JSON.stringify(row.windows),
    JSON.stringify(row.balances)
  ] as const;

export const quotaOps = (
  path: string,
  db: SqliteDatabase,
  deviceId: string,
  writeTransaction: (body: () => void) => Effect.Effect<void>,
  getQuotaSalt: () => string | null,
  updateQuotaSalt: (salt: string | null) => void
) => ({
  readQuotas: (): Effect.Effect<DeviceQuota[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "quotas",
        quotaRowSchema,
        db.prepare(`SELECT ${QUOTA_COLUMNS} FROM quotas ORDER BY device_id, provider, account_key`).all()
      )
    ).pipe(Effect.flatMap((rows) => Effect.forEach(rows, (row) => quotaOf(path, row)))),
  replaceLocalQuotas: (rows: readonly DeviceQuota[]): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM quotas WHERE device_id = ?").run(deviceId);
      const stmt = db.prepare(INSERT_QUOTA_SQL);
      for (const row of rows) {
        stmt.run(...quotaParams(deviceId, row));
      }
    }),
  replaceRemoteQuotas: (rows: readonly DeviceQuota[]): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM quotas WHERE device_id != ?").run(deviceId);
      const stmt = db.prepare(INSERT_QUOTA_SQL);
      for (const row of rows) {
        if (row.deviceId !== deviceId) {
          stmt.run(...quotaParams(row.deviceId, row));
        }
      }
    }),
  setQuotaSalt: (salt: string): Effect.Effect<void> =>
    Effect.suspend(() => {
      const previousSalt = getQuotaSalt();
      if (previousSalt === salt) {
        return Effect.void;
      }
      return writeTransaction(() => {
        if (previousSalt !== null) {
          db.prepare("DELETE FROM quotas WHERE device_id = ? AND account_key LIKE 'acct:%'").run(deviceId);
        }
        // Dropping local OAuth placeholders on a salt transition triggers one probe per provider to attempt HMAC attribution.
        db.prepare(
          "DELETE FROM quotas WHERE device_id = ? AND provider IN ('codex', 'agy') AND account_key = 'slot:default'"
        ).run(deviceId);
        db.prepare("UPDATE meta SET quota_salt = ? WHERE id = 0").run(salt);
      }).pipe(Effect.tap(() => Effect.sync(() => updateQuotaSalt(salt))));
    })
});
