import { buildSnapshot } from "./snapshot.ts";
import type { BucketRow, RemoteBucketRow, RemoteDeviceRow } from "../buckets/buckets.ts";
import type { SyncState } from "@rivus/snorlax-protocol";
import { describe, expect, it } from "vite-plus/test";

/**
 * Spec S10 and the snapshot's windows and series: days follow the viewer's time zone, a
 * bucket belongs to the local day and hour that contain its UTC start hour, `daily` covers the last 180
 * local days including today and `hourlyToday` today's local hours. Built directly from ledger rows with a
 * fixed clock, so every boundary is exact.
 */

const utc = (iso: string): number => Math.floor(Date.parse(iso) / 1000);

const bucket = (hourUtc: string, overrides: Partial<BucketRow> = {}): BucketRow => ({
  hour: utc(hourUtc),
  agent: "claude-code",
  model: "claude-opus-5-5",
  inputTokens: 1000,
  cacheReadTokens: 0,
  cacheWriteTokens: 0,
  outputTokens: 100,
  reasoningTokens: 0,
  requests: 1,
  sessionsStarted: 0,
  costUsd: 0.25,
  unpricedRequests: 0,
  dirty: false,
  ...overrides
});

const build = (options: {
  now: number;
  timeZone: string;
  buckets: readonly BucketRow[];
  sync?: { state: SyncState; at: string | null };
  remoteDevices?: readonly RemoteDeviceRow[];
  remoteBuckets?: readonly RemoteBucketRow[];
}) =>
  buildSnapshot({
    now: options.now,
    timeZone: options.timeZone,
    thisDevice: { id: "11111111-2222-4333-8444-555555555555", name: "Test Mac" },
    buckets: options.buckets,
    remoteBuckets: options.remoteBuckets ?? [],
    remoteDevices: options.remoteDevices ?? [],
    lastScanAt: options.now - 60_000,
    failuresByAgent: {},
    sync: options.sync ?? { state: "unpaired", at: null }
  });

describe("S10: days follow the viewer's time zone", () => {
  it("puts the 15:00Z bucket on 2026-10-22 and the 16:00Z and 17:00Z buckets on 2026-10-23 in Asia/Shanghai", () => {
    const snapshot = build({
      now: Date.UTC(2026, 9, 23, 4, 0, 0),
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-22T15:00:00Z"), bucket("2026-10-22T16:00:00Z"), bucket("2026-10-22T17:00:00Z")]
    });

    const byDate = new Map(snapshot.daily.map((day) => [day.date, day]));
    expect(byDate.get("2026-10-22")).toMatchObject({ tokens: 1100, costUsd: 0.25 });
    expect(byDate.get("2026-10-23")).toMatchObject({ tokens: 2200, costUsd: 0.5 });
  });

  it("assigns the same UTC hours to the days of a zone behind UTC", () => {
    const snapshot = build({
      now: Date.UTC(2026, 9, 23, 4, 0, 0),
      timeZone: "America/New_York",
      buckets: [bucket("2026-10-22T15:00:00Z"), bucket("2026-10-22T16:00:00Z")]
    });
    // 15:00Z and 16:00Z are 11:00 and 12:00 on 2026-10-22 in New York.
    const byDate = new Map(snapshot.daily.map((day) => [day.date, day]));
    expect(byDate.get("2026-10-22")).toMatchObject({ tokens: 2200 });
    expect(byDate.has("2026-10-23")).toBe(true);
    expect(byDate.get("2026-10-23")?.tokens).toBe(0);
  });
});

describe("windows", () => {
  // Local midnight in Asia/Shanghai is 16:00Z of the previous UTC day.
  const now = Date.UTC(2026, 9, 22, 12, 0, 0);

  it("today covers the local day, not the UTC one", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-21T15:00:00Z"), bucket("2026-10-21T16:00:00Z"), bucket("2026-10-22T02:00:00Z")]
    });
    // 2026-10-21T16:00Z is midnight of the local 22nd; 15:00Z is still the local 21st.
    expect(snapshot.totals.today.tokens).toBe(1100 + 1100);
    expect(snapshot.totals.last7d.tokens).toBe(1100 + 1100 + 1100);
  });

  it("last7d covers the last seven local days including today", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-15T15:00:00Z"), bucket("2026-10-15T16:00:00Z"), bucket("2026-10-21T15:00:00Z")]
    });
    // The window starts at local midnight of 2026-10-16 (2026-10-15T16:00Z); the 15:00Z bucket is the 15th.
    expect(snapshot.totals.last7d.tokens).toBe(1100 + 1100);
    expect(snapshot.totals.last30d.tokens).toBe(1100 + 1100 + 1100);
  });

  it("last30d covers the last thirty local days including today", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-09-22T15:00:00Z"), bucket("2026-09-22T16:00:00Z")]
    });
    // Local midnight of 2026-09-23 is 2026-09-22T16:00Z; the 15:00Z bucket is 31 local days back.
    expect(snapshot.totals.last30d.tokens).toBe(1100);
  });

  it("sums sessions, requests, unpriced and cost per window", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [
        bucket("2026-10-22T02:00:00Z", {
          requests: 4,
          sessionsStarted: 2,
          unpricedRequests: 3,
          costUsd: 1.5
        }),
        bucket("2026-10-18T02:00:00Z", { requests: 10, sessionsStarted: 1, unpricedRequests: 10, costUsd: 0 })
      ]
    });
    expect(snapshot.totals.today).toMatchObject({ requests: 4, sessions: 2, unpricedRequests: 3, costUsd: 1.5 });
    expect(snapshot.totals.last7d).toMatchObject({ requests: 14, sessions: 3, unpricedRequests: 13 });
    expect(snapshot.totals.last30d.requests).toBe(14);
  });

  it("keeps a bucket after today out of the totals and the per-agent and per-model groups alike", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      // 2026-10-23T02:00Z is tomorrow's local day: no window covers it, so the groups must not count what
      // the totals skip.
      buckets: [bucket("2026-10-22T02:00:00Z"), bucket("2026-10-23T02:00:00Z")]
    });
    expect(snapshot.totals.last30d.requests).toBe(1);
    expect(snapshot.byAgent.map((entry) => [entry.agent, entry.last30d.requests])).toEqual([["claude-code", 1]]);
    expect(snapshot.byModel.map((entry) => [entry.model, entry.last30d.requests])).toEqual([["claude-opus-5-5", 1]]);
    expect(snapshot.totals.today.requests).toBe(1);
  });

  it("opens no per-agent or per-model entry for an agent or model seen only after today", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [
        bucket("2026-10-22T02:00:00Z"),
        bucket("2026-10-23T02:00:00Z", { agent: "codex", model: "gpt-5-codex" })
      ]
    });
    expect(snapshot.byAgent.map((entry) => entry.agent)).toEqual(["claude-code"]);
    expect(snapshot.byModel.map((entry) => entry.model)).toEqual(["claude-opus-5-5"]);
  });

  it("folds reasoning-effort suffixes and casing in byModel across local and remote buckets", () => {
    const remoteBase = bucket("2026-10-22T03:00:00Z", {
      agent: "agy",
      model: "Gemini-4-Neon-High",
      inputTokens: 2000,
      outputTokens: 200,
      requests: 2,
      costUsd: 0.5
    });
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [
        bucket("2026-10-22T02:00:00Z", { agent: "agy", model: "gemini-4-neon-medium", requests: 3, costUsd: 1.0 }),
        bucket("2026-10-20T02:00:00Z", { agent: "agy", model: "gemini-4-neon-xhigh", requests: 4, costUsd: 2.0 }),
        bucket("2026-10-22T02:00:00Z", {
          agent: "agy",
          model: "gemini-4-hydrogen-tiered-high",
          requests: 1,
          costUsd: 0.1
        }),
        bucket("2026-10-22T02:00:00Z", { agent: "zcode", model: "GLM-5.3-Flash", requests: 5, costUsd: 0 }),
        bucket("2026-10-22T03:00:00Z", { agent: "dsh", model: "glm-5.3-flash", requests: 2, costUsd: 0.2 }),
        bucket("2026-10-22T02:00:00Z", { agent: "codex", model: "gpt-5.1-codex-max", requests: 1, costUsd: 0.3 }),
        bucket("2026-10-22T02:00:00Z", { agent: "claude-code", model: "-high", requests: 1, costUsd: 0 })
      ],
      remoteBuckets: [{ ...remoteBase, deviceId: "22222222-2222-4333-8444-555555555555", seq: 1 }]
    });
    const byModel = new Map(snapshot.byModel.map((entry) => [entry.model, entry]));
    expect([...byModel.keys()].sort()).toEqual([
      "-high",
      "gemini-4-hydrogen",
      "gemini-4-neon",
      "glm-5.3-flash",
      "gpt-5.1-codex-max"
    ]);
    expect(byModel.get("gemini-4-neon")?.today).toMatchObject({ requests: 5, costUsd: 1.5, tokens: 3300 });
    expect(byModel.get("gemini-4-neon")?.last7d).toMatchObject({ requests: 9, costUsd: 3.5, tokens: 4400 });
    expect(byModel.get("gemini-4-hydrogen")?.today).toMatchObject({ requests: 1, costUsd: 0.1 });
    expect(byModel.get("glm-5.3-flash")?.today).toMatchObject({ requests: 7, costUsd: 0.2 });
    expect(byModel.get("gpt-5.1-codex-max")?.today).toMatchObject({ requests: 1, costUsd: 0.3 });
    expect(byModel.get("-high")?.today).toMatchObject({ requests: 1, costUsd: 0 });
  });
});

describe("daily and hourlyToday", () => {
  const now = Date.UTC(2026, 9, 22, 12, 0, 0);

  it("retains all-unpriced and mixed local/remote daily request counts", () => {
    const unknown = bucket("2026-10-21T02:00:00Z", { model: "unknown", requests: 2, unpricedRequests: 2, costUsd: 0 });
    const snapshot = build({
      now,
      timeZone: "UTC",
      buckets: [unknown, { ...unknown, hour: utc("2026-10-22T02:00:00Z") }],
      remoteBuckets: [{ ...bucket("2026-10-22T02:00:00Z"), deviceId: "remote", seq: 1 }]
    });
    expect(snapshot.daily.at(-2)).toMatchObject({ requests: 2, unpricedRequests: 2, costUsd: 0 });
    expect(snapshot.daily.at(-1)).toMatchObject({ requests: 3, unpricedRequests: 2, costUsd: 0.25 });
    expect(snapshot.daily[0]).toMatchObject({ requests: 0, unpricedRequests: 0, costUsd: 0 });
  });

  it("lists the last 180 local days including today, oldest first, zeros included", () => {
    const snapshot = build({ now, timeZone: "Asia/Shanghai", buckets: [bucket("2026-10-22T02:00:00Z")] });
    expect(snapshot.daily).toHaveLength(180);
    expect(snapshot.daily[0]?.date).toBe("2026-04-26");
    expect(snapshot.daily.at(-1)).toMatchObject({ date: "2026-10-22", tokens: 1100, costUsd: 0.25 });
    const zeros = snapshot.daily.filter((day) => day.tokens === 0);
    expect(zeros).toHaveLength(179);
  });

  it("keeps historical local and remote usage in daily without widening totals or rankings", () => {
    const old = bucket("2026-04-26T00:00:00Z");
    const snapshot = build({
      now,
      timeZone: "UTC",
      buckets: [old, bucket("2026-04-25T23:00:00Z"), bucket("2026-10-23T00:00:00Z")],
      remoteBuckets: [{ ...old, deviceId: "22222222-2222-4333-8444-555555555555", seq: 1 }]
    });
    expect(snapshot.daily[0]).toMatchObject({ date: "2026-04-26", tokens: 2200, costUsd: 0.5 });
    expect(snapshot.daily.reduce((sum, day) => sum + day.tokens, 0)).toBe(2200);
    expect(snapshot.totals.last30d.tokens).toBe(0);
    expect(snapshot.byAgent).toEqual([]);
    expect(snapshot.byModel).toEqual([]);
  });

  it("keeps 180 distinct local dates across DST and year boundaries", () => {
    const snapshot = build({ now: Date.UTC(2026, 2, 10, 12), timeZone: "America/New_York", buckets: [] });
    expect(snapshot.daily).toHaveLength(180);
    expect(new Set(snapshot.daily.map((day) => day.date)).size).toBe(180);
    expect(snapshot.daily[0]?.date).toBe("2025-09-12");
    expect(snapshot.daily.at(-1)?.date).toBe("2026-03-10");
  });

  it("labels today's local hours with their numeric offset, earliest first", () => {
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-22T02:00:00Z"), bucket("2026-10-21T16:00:00Z")]
    });
    expect(snapshot.hourlyToday).toEqual([
      { hour: "2026-10-22T00:00:00+08:00", tokens: 1100 },
      { hour: "2026-10-22T10:00:00+08:00", tokens: 1100 }
    ]);
  });
});

describe("shape", () => {
  it("carries the device entry and derives paired from the sync state", () => {
    const now = Date.UTC(2026, 9, 22, 12, 0, 0);
    const snapshot = build({ now, timeZone: "Asia/Shanghai", buckets: [bucket("2026-10-22T02:00:00Z")] });
    expect(snapshot.byDevice).toEqual([
      {
        deviceId: "11111111-2222-4333-8444-555555555555",
        name: "Test Mac",
        isThisDevice: true,
        lastPushAt: null,
        today: snapshot.totals.today,
        last7d: snapshot.totals.last7d,
        last30d: snapshot.totals.last30d
      }
    ]);
    expect(snapshot.status).toEqual({
      lastScanAt: new Date(now - 60_000).toISOString(),
      sync: { state: "unpaired", at: null },
      failuresByAgent: {},
      paired: false
    });
    expect(snapshot.generatedAt).toBe(new Date(now).toISOString());

    const pushedAt = Date.UTC(2026, 9, 22, 11, 0, 0);
    const paired = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-22T02:00:00Z")],
      sync: { state: "ok", at: new Date(now).toISOString() },
      remoteDevices: [
        {
          id: "11111111-2222-4333-8444-555555555555",
          name: "server-name",
          lastPushAt: pushedAt,
          revoked: false
        },
        {
          id: "22222222-3333-4444-8555-666666666666",
          name: "Other",
          lastPushAt: pushedAt,
          revoked: false
        }
      ]
    });
    expect(paired.status.paired).toBe(true);
    expect(paired.status.sync).toEqual({ state: "ok", at: new Date(now).toISOString() });
    expect(paired.byDevice.map((device) => device.deviceId)).toEqual([
      "11111111-2222-4333-8444-555555555555",
      "22222222-3333-4444-8555-666666666666"
    ]);
    expect(paired.byDevice[0]?.lastPushAt).toBe(new Date(pushedAt).toISOString());
    expect(paired.byDevice[0]?.name).toBe("Test Mac");
    const failed = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [],
      sync: { state: "failed", at: new Date(now).toISOString() }
    });
    expect(failed.status.paired).toBe(true);
    const revoked = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [],
      sync: { state: "revoked", at: new Date(now).toISOString() }
    });
    expect(revoked.status.paired).toBe(false);
  });

  it("lists a revoked device so its usage is in both the totals and byDevice", () => {
    const now = Date.UTC(2026, 9, 22, 12, 0, 0);
    const revokedId = "33333333-4444-4555-8666-777777777777";
    const remote = bucket("2026-10-22T03:00:00Z");
    const snapshot = build({
      now,
      timeZone: "Asia/Shanghai",
      buckets: [bucket("2026-10-22T02:00:00Z")],
      remoteBuckets: [
        {
          deviceId: revokedId,
          hour: remote.hour,
          agent: remote.agent,
          model: remote.model,
          inputTokens: remote.inputTokens,
          cacheReadTokens: remote.cacheReadTokens,
          cacheWriteTokens: remote.cacheWriteTokens,
          outputTokens: remote.outputTokens,
          reasoningTokens: remote.reasoningTokens,
          requests: remote.requests,
          sessionsStarted: remote.sessionsStarted,
          costUsd: remote.costUsd,
          unpricedRequests: remote.unpricedRequests,
          seq: 1
        }
      ],
      remoteDevices: [{ id: revokedId, name: "Revoked Mac", lastPushAt: now, revoked: true }]
    });
    expect(snapshot.totals.today.tokens).toBe(2200);
    expect(snapshot.byDevice.find((device) => device.deviceId === revokedId)?.today.tokens).toBe(1100);
    expect(snapshot.byDevice.reduce((sum, device) => sum + device.today.tokens, 0)).toBe(snapshot.totals.today.tokens);
  });
});
