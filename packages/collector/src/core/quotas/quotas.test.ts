import type { DeviceQuota } from "@rivus/snorlax-protocol";
import { describe, expect, it } from "vite-plus/test";

import {
  filterActiveDeviceQuotas,
  hmacAccountKey,
  isExpiredSupersededOAuth,
  sameQuotaRows,
  sanitizeSafeLabel,
  selectPushableQuotas,
  shouldProbeQuotaTarget,
  slotAccountKey,
  sortDeviceQuotas,
  SUPERSEDED_OAUTH_TTL_MS,
  toDeviceQuota
} from "./quotas.ts";

const DEV_A = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f";
const DEV_B = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3";
const NOW = Date.parse("2026-10-26T12:00:00Z");

const makeQuota = (overrides: Partial<DeviceQuota>): DeviceQuota => ({
  deviceId: DEV_A,
  provider: "codex",
  accountKey: "acct:0123456789abcdef",
  label: null,
  plan: "pro",
  status: "ok",
  errorCode: null,
  observedAt: "2026-10-26T12:00:00Z",
  windows: [],
  balances: [],
  ...overrides
});

describe("quotas core", () => {
  it("computes deterministic normalized HMAC account keys and slot keys", () => {
    const salt = "ab".repeat(32);
    expect(hmacAccountKey(salt, "codex", " Alice@Example.com ")).toBe(
      hmacAccountKey(salt, "codex", "alice@example.com")
    );
    expect(hmacAccountKey(salt, "codex", "alice@example.com")).toMatch(/^acct:[0-9a-f]{16}$/);
    expect(hmacAccountKey(salt, "codex", "alice@example.com")).not.toBe(
      hmacAccountKey(salt, "agy", "alice@example.com")
    );
    expect(slotAccountKey()).toBe("slot:default");
    expect(slotAccountKey("sub2")).toBe("slot:sub2");
  });

  it("drops labels containing emails, paths, or colons", () => {
    expect(sanitizeSafeLabel("Work Pro")).toBe("Work Pro");
    expect(sanitizeSafeLabel("alice@example.com")).toBeNull();
    expect(sanitizeSafeLabel(["", "Users", "alice"].join("/"))).toBeNull();
    expect(sanitizeSafeLabel("foo:bar")).toBeNull();
  });

  it("sorts per-device quota rows deterministically and preserves selfDeviceId when filtering revoked devices", () => {
    const codexA = makeQuota({ deviceId: DEV_A });
    const codexB = makeQuota({ deviceId: DEV_B });
    const zhipuB = makeQuota({ deviceId: DEV_B, provider: "zhipu", accountKey: "slot:default" });
    expect(
      sortDeviceQuotas([codexA, zhipuB, codexB]).map((q) => `${q.provider}:${q.accountKey}:${q.deviceId}`)
    ).toEqual([
      `zhipu:slot:default:${DEV_B}`,
      `codex:acct:0123456789abcdef:${DEV_B}`,
      `codex:acct:0123456789abcdef:${DEV_A}`
    ]);
    const active = filterActiveDeviceQuotas(
      [codexA, codexB],
      [
        { id: DEV_A, name: "A", lastPushAt: null, revoked: true },
        { id: DEV_B, name: "B", lastPushAt: null, revoked: true }
      ],
      DEV_A
    );
    expect(active.map((row) => row.deviceId)).toEqual([DEV_A]);
    const agySlot = makeQuota({ deviceId: DEV_A, provider: "agy", accountKey: "slot:default" });
    expect(selectPushableQuotas([agySlot])).toEqual([agySlot]);
  });

  it("compares quota rows canonically ignoring row and key ordering", () => {
    const zhipuA = makeQuota({
      provider: "zhipu",
      accountKey: "slot:default",
      windows: [
        {
          id: "5h",
          label: "5h",
          windowSeconds: 18_000,
          remainingPercent: 80,
          usedPercent: 20,
          resetsAt: "2026-10-26T13:00:00.000Z"
        }
      ]
    });
    const deepseek = makeQuota({
      provider: "deepseek",
      accountKey: "slot:default",
      balances: [{ id: "cny", unit: "CNY", available: true, unlimited: false, remaining: 50 }]
    });
    const zhipuReordered: DeviceQuota = {
      ...zhipuA,
      windows: [
        {
          id: "5h",
          label: "5h",
          group: undefined,
          resetsAt: "2026-10-26T13:00:00.000Z",
          windowSeconds: 18_000,
          remainingPercent: 80,
          usedPercent: 20
        }
      ]
    };
    expect(sameQuotaRows([zhipuA, deepseek], [deepseek, zhipuReordered])).toBe(true);
  });

  it("maps out-of-range resetsAtMs to invalid_response without throwing", () => {
    const mapped = toDeviceQuota(
      DEV_A,
      { provider: "zhipu", kind: "api", slot: "default", region: "cn", label: null },
      "slot:default",
      {
        provider: "zhipu",
        source: "live",
        observedAtMs: NOW,
        plan: "pro",
        windows: [
          {
            id: "5h",
            label: "5h",
            windowSeconds: 18_000,
            remainingPercent: 75,
            usedPercent: 25,
            resetsAtMs: 1e16
          }
        ],
        balances: []
      },
      NOW
    );
    expect(mapped.status).toBe("error");
    expect(mapped.errorCode).toBe("invalid_response");
  });

  it("gates background probes by freshness, future clock skew, activity, and reset boundary", () => {
    const localOk = makeQuota({
      observedAt: "2026-10-26T11:00:00Z",
      windows: [
        {
          id: "5h",
          label: "5h",
          windowSeconds: 18_000,
          remainingPercent: 50,
          usedPercent: 50,
          resetsAt: "2026-10-26T11:30:00Z"
        }
      ]
    });
    expect(
      shouldProbeQuotaTarget({
        provider: "codex",
        force: false,
        nowMs: NOW,
        existingLocal: undefined,
        remoteWinner: undefined,
        scannedAgents: new Set()
      })
    ).toBe(true);
    expect(
      shouldProbeQuotaTarget({
        provider: "codex",
        force: false,
        nowMs: NOW,
        existingLocal: localOk,
        remoteWinner: makeQuota({ deviceId: DEV_B, observedAt: "2026-10-26T11:58:00Z" }),
        scannedAgents: new Set(["codex"])
      })
    ).toBe(false);
    expect(
      shouldProbeQuotaTarget({
        provider: "zhipu",
        force: false,
        nowMs: NOW,
        existingLocal: makeQuota({ provider: "zhipu", accountKey: "slot:default", observedAt: "2026-10-26T11:00:00Z" }),
        remoteWinner: makeQuota({ deviceId: DEV_B, observedAt: new Date(NOW + 48 * 3_600_000).toISOString() }),
        scannedAgents: new Set(["claude-code"])
      })
    ).toBe(true);
    expect(
      shouldProbeQuotaTarget({
        provider: "codex",
        force: true,
        nowMs: NOW,
        existingLocal: localOk,
        remoteWinner: makeQuota({ deviceId: DEV_B, observedAt: "2026-10-26T11:58:00Z" }),
        scannedAgents: new Set()
      })
    ).toBe(true);
    expect(
      shouldProbeQuotaTarget({
        provider: "codex",
        force: false,
        nowMs: NOW,
        existingLocal: localOk,
        remoteWinner: undefined,
        scannedAgents: new Set()
      })
    ).toBe(true);
    expect(
      shouldProbeQuotaTarget({
        provider: "zhipu",
        force: false,
        nowMs: NOW,
        existingLocal: makeQuota({ provider: "zhipu", accountKey: "slot:default", observedAt: "2026-10-26T11:00:00Z" }),
        remoteWinner: undefined,
        scannedAgents: new Set(["claude-code"])
      })
    ).toBe(true);
    expect(
      shouldProbeQuotaTarget({
        provider: "zhipu",
        force: false,
        nowMs: NOW,
        existingLocal: makeQuota({ provider: "zhipu", accountKey: "slot:default", observedAt: "2026-10-26T11:00:00Z" }),
        remoteWinner: undefined,
        scannedAgents: new Set(["codex"])
      })
    ).toBe(false);
  });

  it("prunes only superseded OAuth rows older than 7 days", () => {
    const stale = makeQuota({
      accountKey: "acct:1111111111111111",
      observedAt: new Date(NOW - SUPERSEDED_OAUTH_TTL_MS - 1_000).toISOString()
    });
    const recent = makeQuota({
      accountKey: "acct:1111111111111111",
      observedAt: new Date(NOW - SUPERSEDED_OAUTH_TTL_MS + 60_000).toISOString()
    });
    expect(isExpiredSupersededOAuth(stale, "acct:2222222222222222", NOW)).toBe(true);
    expect(isExpiredSupersededOAuth(stale, "acct:1111111111111111", NOW)).toBe(false);
    expect(isExpiredSupersededOAuth(recent, "acct:2222222222222222", NOW)).toBe(false);
  });
});
