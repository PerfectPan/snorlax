import { describe, expect, it } from "vite-plus/test";
import * as z from "zod/mini";

import {
  quotaAccountKeySchema,
  quotaItemIdSchema,
  quotaSafeLabelSchema,
  quotaUnitSchema,
  quotaWindowLabelSchema,
  strictDeviceQuotaSchema,
  type DeviceQuota
} from "./quota.ts";

const baseQuota: DeviceQuota = {
  deviceId: "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
  provider: "codex",
  accountKey: "acct:0123456789abcdef",
  label: "Work",
  plan: "pro",
  status: "ok",
  errorCode: null,
  observedAt: "2026-10-26T12:00:00Z",
  windows: [
    {
      id: "5h",
      label: "5h",
      windowSeconds: 18_000,
      remainingPercent: 72,
      usedPercent: 28,
      resetsAt: "2026-10-26T15:00:00Z"
    }
  ],
  balances: []
};

describe("quota schemas", () => {
  it("accepts sanitized HMAC and slot account keys and rejects raw identifiers", () => {
    expect(z.safeParse(quotaAccountKeySchema, "acct:0123456789abcdef").success).toBe(true);
    expect(z.safeParse(quotaAccountKeySchema, "slot:default").success).toBe(true);
    expect(z.safeParse(quotaAccountKeySchema, "slot:sub_2-team").success).toBe(true);
    expect(z.safeParse(quotaAccountKeySchema, "user@example.com").success).toBe(false);
    expect(z.safeParse(quotaAccountKeySchema, "acct:ABCDEF").success).toBe(false);
    expect(z.safeParse(quotaAccountKeySchema, "slot:UPPER").success).toBe(false);
  });

  it("rejects emails, paths, and colons in safe labels and plans", () => {
    const macPath = ["", "Users", "alice"].join("/");
    expect(z.safeParse(quotaSafeLabelSchema, "Work Pro 2").success).toBe(true);
    expect(z.safeParse(quotaSafeLabelSchema, "owner@example.com").success).toBe(false);
    expect(z.safeParse(quotaSafeLabelSchema, macPath).success).toBe(false);
    expect(z.safeParse(quotaSafeLabelSchema, "C:\\Users\\alice").success).toBe(false);
    expect(z.safeParse(quotaSafeLabelSchema, "key:secret").success).toBe(false);
  });

  it("rejects unknown keys in strictDeviceQuotaSchema and its nested items", () => {
    expect(z.safeParse(strictDeviceQuotaSchema, baseQuota).success).toBe(true);
    expect(z.safeParse(strictDeviceQuotaSchema, { ...baseQuota, email: "a@b.com" }).success).toBe(false);
    expect(
      z.safeParse(strictDeviceQuotaSchema, {
        ...baseQuota,
        windows: [{ ...baseQuota.windows[0], path: "/tmp/x" }]
      }).success
    ).toBe(false);
    expect(
      z.safeParse(strictDeviceQuotaSchema, {
        ...baseQuota,
        balances: [
          {
            id: "cny",
            unit: "CNY",
            available: true,
            unlimited: false,
            remaining: 10,
            apiKey: "sk-leak"
          }
        ]
      }).success
    ).toBe(false);
  });

  it("accepts USD unit and rejects emails and paths in window and balance identifiers and labels", () => {
    expect(z.safeParse(quotaUnitSchema, "USD").success).toBe(true);
    expect(z.safeParse(quotaItemIdSchema, "pool:5h-main").success).toBe(true);
    expect(z.safeParse(quotaWindowLabelSchema, "Gemini Pro 2.5").success).toBe(true);

    expect(
      z.safeParse(strictDeviceQuotaSchema, {
        ...baseQuota,
        windows: [{ ...baseQuota.windows[0], unit: "USD", group: "Gemini Models" }]
      }).success
    ).toBe(true);

    const macPath = ["", "Users", "alice"].join("/");
    for (const bad of ["user@example.com", macPath, "C:\\Users\\alice"]) {
      expect(
        z.safeParse(strictDeviceQuotaSchema, {
          ...baseQuota,
          windows: [{ ...baseQuota.windows[0], id: bad }]
        }).success
      ).toBe(false);
      expect(
        z.safeParse(strictDeviceQuotaSchema, {
          ...baseQuota,
          windows: [{ ...baseQuota.windows[0], label: bad }]
        }).success
      ).toBe(false);
      expect(
        z.safeParse(strictDeviceQuotaSchema, {
          ...baseQuota,
          windows: [{ ...baseQuota.windows[0], group: bad }]
        }).success
      ).toBe(false);
      expect(
        z.safeParse(strictDeviceQuotaSchema, {
          ...baseQuota,
          balances: [{ id: bad, unit: "USD", available: true, unlimited: false, remaining: 5 }]
        }).success
      ).toBe(false);
    }
  });
});
