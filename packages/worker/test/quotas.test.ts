import { describe, expect, it } from "vite-plus/test";
import * as z from "zod/mini";

import {
  httpErrorSchema,
  httpQuotasPullResponseSchema,
  httpQuotasPushResponseSchema,
  type DeviceQuota
} from "@rivus/snorlax-protocol";

import {
  ADMIN_TOKEN,
  call,
  createTestBackend,
  deviceAId,
  deviceBId,
  jsonRequest,
  registerDevice
} from "./fixtures/backend.ts";

const quotaFixture = (deviceId: string, overrides?: Partial<DeviceQuota>): DeviceQuota => ({
  deviceId,
  provider: "zhipu",
  accountKey: "slot:default",
  label: null,
  plan: "pro",
  status: "ok",
  errorCode: null,
  observedAt: "2026-10-26T12:00:00Z",
  windows: [
    {
      id: "5h",
      label: "5h",
      windowSeconds: 18_000,
      remainingPercent: 80,
      usedPercent: 20,
      resetsAt: "2026-10-26T15:00:00Z"
    }
  ],
  balances: [],
  ...overrides
});

const pushQuotas = async (
  handler: ReturnType<typeof createTestBackend>["handler"],
  token: string,
  quotas: DeviceQuota[],
  pathDeviceId: string = deviceAId
) => call(handler, jsonRequest("PUT", `/v1/devices/${pathDeviceId}/quotas`, { body: { quotas }, token }));

const pullQuotas = async (handler: ReturnType<typeof createTestBackend>["handler"], token: string) =>
  call(handler, jsonRequest("GET", "/v1/quotas", { token }));

describe("PUT /v1/devices/:id/quotas and GET /v1/quotas", () => {
  it("generates one stable quotaSalt and replaces a device's snapshot atomically", async () => {
    const { handler } = createTestBackend();
    const a = await registerDevice(handler, deviceAId, "Device A");
    const b = await registerDevice(handler, deviceBId, "Device B");

    const initialPull = z.parse(httpQuotasPullResponseSchema, (await pullQuotas(handler, a.token)).body);
    expect(initialPull.quotas).toEqual([]);
    expect(initialPull.quotaSalt).toMatch(/^[0-9a-f]{64}$/);

    const firstPush = await pushQuotas(handler, a.token, [
      quotaFixture(deviceAId),
      quotaFixture(deviceAId, {
        provider: "deepseek",
        accountKey: "slot:default",
        plan: null,
        windows: [],
        balances: [{ id: "cny", unit: "CNY", available: true, unlimited: false, remaining: 120.5 }]
      })
    ]);
    expect(firstPush.status).toBe(200);
    const firstBody = z.parse(httpQuotasPushResponseSchema, firstPush.body);
    expect(firstBody).toEqual({ updated: 2, quotaSalt: initialPull.quotaSalt });

    // Replacing A's snapshot with only one entry removes the dropped deepseek entry while keeping B intact.
    await pushQuotas(
      handler,
      b.token,
      [quotaFixture(deviceBId, { provider: "codex", accountKey: "acct:0123456789abcdef" })],
      deviceBId
    );
    const replaced = await pushQuotas(handler, a.token, [quotaFixture(deviceAId, { label: "Primary" })]);
    expect(replaced.status).toBe(200);
    expect(z.parse(httpQuotasPushResponseSchema, replaced.body).updated).toBe(1);

    const pulled = z.parse(httpQuotasPullResponseSchema, (await pullQuotas(handler, b.token)).body);
    expect(pulled.quotaSalt).toBe(initialPull.quotaSalt);
    expect(pulled.quotas).toHaveLength(2);
    expect(pulled.quotas.map((q) => `${q.deviceId}:${q.provider}:${q.accountKey}`).sort()).toEqual([
      `${deviceBId}:codex:acct:0123456789abcdef`,
      `${deviceAId}:zhipu:slot:default`
    ]);
  });

  it("hides quotas from revoked devices", async () => {
    const { handler } = createTestBackend();
    const a = await registerDevice(handler, deviceAId, "Device A");
    const b = await registerDevice(handler, deviceBId, "Device B");

    await pushQuotas(handler, a.token, [quotaFixture(deviceAId)]);
    await pushQuotas(
      handler,
      b.token,
      [quotaFixture(deviceBId, { provider: "agy", accountKey: "acct:fedcba9876543210" })],
      deviceBId
    );

    const revoked = await call(handler, jsonRequest("DELETE", `/v1/devices/${deviceAId}`, { token: ADMIN_TOKEN }));
    expect(revoked.status).toBe(204);

    const pulled = z.parse(httpQuotasPullResponseSchema, (await pullQuotas(handler, b.token)).body);
    expect(pulled.quotas.map((q) => q.deviceId)).toEqual([deviceBId]);
  });

  it("rejects foreign device writes with 403 and invalid payloads with 400", async () => {
    const { handler } = createTestBackend();
    const a = await registerDevice(handler, deviceAId, "Device A");
    await registerDevice(handler, deviceBId, "Device B");

    const foreignPath = await pushQuotas(handler, a.token, [quotaFixture(deviceBId)], deviceBId);
    expect(foreignPath.status).toBe(403);
    expect(z.parse(httpErrorSchema, foreignPath.body).error.code).toBe("forbidden");

    const foreignRow = await pushQuotas(handler, a.token, [quotaFixture(deviceBId)]);
    expect(foreignRow.status).toBe(403);
    expect(z.parse(httpErrorSchema, foreignRow.body).error.code).toBe("forbidden");

    const emailLabel = await pushQuotas(handler, a.token, [quotaFixture(deviceAId, { label: "me@example.com" })]);
    expect(emailLabel.status).toBe(400);

    const unknownField = await call(
      handler,
      jsonRequest("PUT", `/v1/devices/${deviceAId}/quotas`, {
        body: { quotas: [{ ...quotaFixture(deviceAId), apiKey: "sk-leak" }] },
        token: a.token
      })
    );
    expect(unknownField.status).toBe(400);
    expect((await call(handler, jsonRequest("GET", "/v1/quotas"))).status).toBe(401);
  });

  it("reads an existing quota_salt without issuing another INSERT", async () => {
    const { database } = createTestBackend();
    const { createSqliteD1 } = await import("../src/sqlite-d1.ts");
    const { ensureQuotaSalt } = await import("../src/quotas/store.ts");
    const db = createSqliteD1(database);
    const first = await ensureQuotaSalt(db);
    let insertCount = 0;
    const spyDb = {
      ...db,
      prepare(sql: string) {
        if (sql.trim().toUpperCase().startsWith("INSERT")) {
          insertCount += 1;
        }
        return db.prepare(sql);
      }
    };
    const second = await ensureQuotaSalt(spyDb);
    expect(second).toBe(first);
    expect(insertCount).toBe(0);
  });
});
