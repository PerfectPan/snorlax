import type { DeviceQuota } from "@rivus/snorlax-protocol";
import { describe, expect, it } from "vite-plus/test";

import {
  hmacAccountKey,
  isExpiredSupersededOAuth,
  mergeQuotas,
  sanitizeSafeLabel,
  shouldProbeQuotaTarget,
  slotAccountKey,
  SUPERSEDED_OAUTH_TTL_MS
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
    expect(sanitizeSafeLabel("/Users/alice")).toBeNull();
    expect(sanitizeSafeLabel("foo:bar")).toBeNull();
  });

  it("deduplicates by provider+accountKey preferring ok, then newest timestamp", () => {
    const oldOk = makeQuota({ deviceId: DEV_A, observedAt: "2026-10-26T11:00:00Z" });
    const newerErr = makeQuota({
      deviceId: DEV_B,
      status: "error",
      errorCode: "timeout",
      observedAt: "2026-10-26T11:55:00Z"
    });
    const newerOk = makeQuota({
      deviceId: DEV_B,
      provider: "zhipu",
      accountKey: "slot:default",
      observedAt: "2026-10-26T11:59:00Z"
    });
    const merged = mergeQuotas([oldOk], [newerErr, newerOk]);
    expect(merged.map((q) => `${q.provider}:${q.accountKey}:${q.deviceId}`)).toEqual([
      `zhipu:slot:default:${DEV_B}`,
      `codex:acct:0123456789abcdef:${DEV_A}`
    ]);
  });

  it("gates background probes by freshness, activity, and reset boundary", () => {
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
