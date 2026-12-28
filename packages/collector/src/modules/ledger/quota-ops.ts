import type { DeviceQuota } from "@rivus/snorlax-protocol";
import { Effect } from "effect";

import { localQuotaRowSchema, parseRows, quotaOf, remoteQuotaRowSchema, type LedgerUnreadable } from "./rows.ts";
import type { SqliteDatabase } from "./sqlite.ts";

const QUOTA_BASE_COLUMNS =
  "provider, account_key, label, plan, status, error_code, observed_at, windows_json, balances_json";

const quotaBaseParams = (row: DeviceQuota) =>
  [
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
  readLocalQuotas: (): Effect.Effect<DeviceQuota[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "local_quotas",
        localQuotaRowSchema,
        db.prepare(`SELECT ${QUOTA_BASE_COLUMNS} FROM local_quotas ORDER BY provider, account_key`).all()
      )
    ).pipe(Effect.flatMap((rows) => Effect.forEach(rows, (row) => quotaOf(path, "local_quotas", deviceId, row)))),
  replaceLocalQuotas: (rows: readonly DeviceQuota[]): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM local_quotas").run();
      const stmt = db.prepare(`INSERT INTO local_quotas (${QUOTA_BASE_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`);
      for (const row of rows) {
        stmt.run(...quotaBaseParams(row));
      }
    }),
  readRemoteQuotas: (): Effect.Effect<DeviceQuota[], LedgerUnreadable> =>
    Effect.suspend(() =>
      parseRows(
        path,
        "remote_quotas",
        remoteQuotaRowSchema,
        db
          .prepare(
            `SELECT device_id, ${QUOTA_BASE_COLUMNS} FROM remote_quotas ORDER BY device_id, provider, account_key`
          )
          .all()
      )
    ).pipe(Effect.flatMap((rows) => Effect.forEach(rows, (row) => quotaOf(path, "remote_quotas", row.device_id, row)))),
  replaceRemoteQuotas: (rows: readonly DeviceQuota[]): Effect.Effect<void> =>
    writeTransaction(() => {
      db.prepare("DELETE FROM remote_quotas").run();
      const stmt = db.prepare(
        `INSERT INTO remote_quotas (device_id, ${QUOTA_BASE_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      );
      for (const row of rows) {
        stmt.run(row.deviceId, ...quotaBaseParams(row));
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
          db.prepare("DELETE FROM local_quotas WHERE account_key LIKE 'acct:%'").run();
        }
        // Dropping local OAuth placeholders on a salt transition triggers one probe per provider to attempt HMAC attribution.
        db.prepare(
          "DELETE FROM local_quotas WHERE provider IN ('codex', 'agy') AND account_key = 'slot:default'"
        ).run();
        db.prepare("UPDATE meta SET quota_salt = ? WHERE id = 0").run(salt);
      }).pipe(Effect.tap(() => Effect.sync(() => updateQuotaSalt(salt))));
    })
});
