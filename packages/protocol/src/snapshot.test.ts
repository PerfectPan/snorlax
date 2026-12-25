import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import * as z from "zod/mini";
import { describe, expect, it } from "vite-plus/test";

import { snapshotSchema } from "./snapshot.ts";

const packageRoot = join(dirname(fileURLToPath(import.meta.url)), "..");

const readJson = (dir: string, name: string): unknown =>
  JSON.parse(readFileSync(join(packageRoot, dir, `${name}.json`), "utf8"));

describe("snapshotSchema", () => {
  const valid = z.parse(snapshotSchema, readJson("fixtures", "snapshot"));

  it("accepts old daily entries without inventing pricing completeness and validates new counts", () => {
    const daily = { date: "2026-10-22", tokens: 100, costUsd: 0 };
    const legacy = z.parse(snapshotSchema, { ...valid, daily: [daily] });
    expect(legacy.daily[0]?.requests).toBeUndefined();
    expect(legacy.daily[0]?.unpricedRequests).toBeUndefined();
    expect(
      z.safeParse(snapshotSchema, { ...valid, daily: [{ ...daily, requests: 2, unpricedRequests: 2 }] }).success
    ).toBe(true);
    expect(z.safeParse(snapshotSchema, { ...valid, daily: [{ ...daily, unpricedRequests: -1 }] }).success).toBe(false);
  });

  it("rejects a newer schemaVersion and an empty time zone", () => {
    expect(z.safeParse(snapshotSchema, { ...valid, schemaVersion: 2 }).success).toBe(false);
    expect(z.safeParse(snapshotSchema, { ...valid, timeZone: "" }).success).toBe(false);
  });

  it("rejects a UTC instant that carries a numeric offset", () => {
    expect(z.safeParse(snapshotSchema, { ...valid, generatedAt: "2026-10-22T12:35:12+08:00" }).success).toBe(false);
  });

  it("accepts a pre-upgrade v0.2.0 snapshot without any new optional fields", () => {
    const legacyTotal = {
      tokens: 100,
      inputTokens: 90,
      outputTokens: 10,
      cacheReadTokens: 50,
      costUsd: 0.25,
      requests: 1,
      sessions: 1,
      unpricedRequests: 0
    };
    const legacySnapshot = {
      schemaVersion: 1,
      generatedAt: "2026-10-23T02:35:12.482Z",
      timeZone: "Asia/Shanghai",
      totals: { today: legacyTotal, last7d: legacyTotal, last30d: legacyTotal },
      byAgent: [{ agent: "claude-code", today: legacyTotal, last7d: legacyTotal, last30d: legacyTotal }],
      byModel: [{ model: "claude-opus-5-5", today: legacyTotal, last7d: legacyTotal, last30d: legacyTotal }],
      byDevice: [
        {
          deviceId: "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
          name: "MacBook Pro",
          isThisDevice: true,
          lastPushAt: null,
          today: legacyTotal,
          last7d: legacyTotal,
          last30d: legacyTotal
        }
      ],
      daily: [{ date: "2026-10-23", tokens: 100, costUsd: 0.25 }],
      hourlyToday: [{ hour: "2026-10-23T09:00:00+08:00", tokens: 100 }],
      status: {
        lastScanAt: null,
        sync: { state: "unpaired", at: null },
        failuresByAgent: {},
        paired: false
      }
    };
    const parsed = z.parse(snapshotSchema, legacySnapshot);
    expect(parsed.totals.last180d).toBeUndefined();
    expect(parsed.hourlyProfile30d).toBeUndefined();
    expect(parsed.breakdown).toBeUndefined();
    expect(parsed.byDevice[0]?.daily).toBeUndefined();
    expect(parsed.totals.today.durationMs).toBeUndefined();
  });

  it("rejects out-of-range hourOfDay in hourlyProfile30d", () => {
    expect(
      z.safeParse(snapshotSchema, {
        ...valid,
        hourlyProfile30d: [{ hourOfDay: 24, tokens: 0, costUsd: 0, requests: 0 }]
      }).success
    ).toBe(false);
  });

  it("keeps local-hour offsets and local calendar days in their series", () => {
    expect(
      z.safeParse(snapshotSchema, {
        ...valid,
        hourlyToday: [{ hour: "2026-10-23T09:00:00+08:00", tokens: 1 }]
      }).success
    ).toBe(true);
    expect(
      z.safeParse(snapshotSchema, {
        ...valid,
        daily: [{ date: "2026-10-23T00:00:00Z", tokens: 1, costUsd: 0 }]
      }).success
    ).toBe(false);
  });
});
