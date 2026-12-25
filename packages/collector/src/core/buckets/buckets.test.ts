import { createPricing, priceRecord } from "@rivus/agent-kit/cost";
import { litellmPrices } from "@rivus/agent-kit/cost/prices";
import type { UsageRecord } from "@rivus/agent-kit/transcript/usage";
import { describe, expect, it } from "vite-plus/test";

import {
  accumulateRecord,
  createAccumulator,
  partRequestCounts,
  reconcilePreservedSessions,
  scannedAgentHours
} from "./buckets.ts";
import { snapshotCost, snapshotTierCost } from "../../../test/fixtures/pricing.ts";

/**
 * The bucket arithmetic and the pricing of one record through the kit: the kit's
 * `priceRecord` prices each record (the agent's own amount first, else the kit's LiteLLM snapshot), a
 * `turn` record splits by `usageByModel` with the kit's rule, a request whose model has no price counts
 * as unpriced, and snorlax divides a record's requests among its parts. What a refresh writes for real
 * fixture logs is pinned by the flow tests in `test/`.
 */

const HOUR_9 = Date.UTC(2026, 9, 22, 9) / 1000;

/** The pricing every run uses: the kit's LiteLLM snapshot, without fallbacks. */
const snapshotPricing = createPricing(litellmPrices);

/** A record with only the fields the splitting and accumulation rules read. */
const record = (overrides: Partial<UsageRecord> & Pick<UsageRecord, "timestamp" | "usage">): UsageRecord => ({
  agent: "claude-code",
  sessionId: "s1",
  granularity: "request",
  source: { file: "fixture.jsonl", offset: 0, length: 0, line: 1 },
  ...overrides
});

describe("partRequestCounts", () => {
  const usage = { inputTokens: 1, outputTokens: 1 };
  const splitTurn = (overrides: { modelCalls?: number; usageByModel: UsageRecord["usageByModel"] }): UsageRecord =>
    record({
      granularity: "turn",
      timestamp: 0,
      usage,
      modelCalls: overrides.modelCalls,
      usageByModel: overrides.usageByModel
    });

  it("counts 1 for every portion of a request record", () => {
    const request = record({
      granularity: "request",
      timestamp: 0,
      model: "grok-4",
      modelCalls: 7,
      usage,
      usageByModel: { "grok-4": { usage } }
    });
    expect(partRequestCounts(request, priceRecord(request, snapshotPricing).parts)).toEqual([1]);
  });

  it("counts an unsplit turn's modelCalls, else 1", () => {
    const counted = record({ granularity: "turn", timestamp: 0, modelCalls: 3, usage });
    expect(partRequestCounts(counted, priceRecord(counted, snapshotPricing).parts)).toEqual([3]);
    const uncounted = record({ granularity: "turn", timestamp: 0, usage });
    expect(partRequestCounts(uncounted, priceRecord(uncounted, snapshotPricing).parts)).toEqual([1]);
  });

  it("gives a counted record's calls to its token-largest portion when no share names its own (all missing)", () => {
    const turn = splitTurn({
      modelCalls: 3,
      usageByModel: {
        "grok-4": { usage: { inputTokens: 100, outputTokens: 20 } },
        "grok-4-fast": { usage: { inputTokens: 200, outputTokens: 40 } }
      }
    });
    expect(partRequestCounts(turn, priceRecord(turn, snapshotPricing).parts)).toEqual([0, 3]);
  });

  it("gives the leftover calls to the token-largest share without its own count (some missing)", () => {
    const turn = splitTurn({
      modelCalls: 3,
      usageByModel: {
        "grok-4": { usage: { inputTokens: 200, outputTokens: 40 } },
        "grok-4-fast": { usage: { inputTokens: 100, outputTokens: 20 }, modelCalls: 1 }
      }
    });
    expect(partRequestCounts(turn, priceRecord(turn, snapshotPricing).parts)).toEqual([2, 1]);
  });

  it("uses every share's own count when each names one (all present)", () => {
    const turn = splitTurn({
      modelCalls: 3,
      usageByModel: {
        "grok-4": { usage: { inputTokens: 200, outputTokens: 40 }, modelCalls: 2 },
        "grok-4-fast": { usage: { inputTokens: 100, outputTokens: 20 }, modelCalls: 1 }
      }
    });
    expect(partRequestCounts(turn, priceRecord(turn, snapshotPricing).parts)).toEqual([2, 1]);
  });

  it("keeps known counts that exceed the record's and leaves the missing shares at 0 (over)", () => {
    const turn = splitTurn({
      modelCalls: 2,
      usageByModel: {
        "grok-4": { usage: { inputTokens: 200, outputTokens: 40 }, modelCalls: 2 },
        "grok-4-fast": { usage: { inputTokens: 100, outputTokens: 20 } }
      }
    });
    expect(partRequestCounts(turn, priceRecord(turn, snapshotPricing).parts)).toEqual([2, 0]);
  });

  it("uses each share's own count, else 1, when the record reports no modelCalls", () => {
    const turn = splitTurn({
      usageByModel: {
        "grok-4": { usage: { inputTokens: 200, outputTokens: 40 }, modelCalls: 2 },
        "grok-4-fast": { usage: { inputTokens: 100, outputTokens: 20 } }
      }
    });
    expect(partRequestCounts(turn, priceRecord(turn, snapshotPricing).parts)).toEqual([2, 1]);
  });
});

describe("accumulateRecord", () => {
  it("adds a portion's logged cost or counts its requests as unpriced", () => {
    const accumulator = createAccumulator();
    const seen = new Map<string, Set<string>>();
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000 + 60_000,
        usage: { inputTokens: 100, outputTokens: 10 },
        costUsd: 0.25,
        costSource: "agent"
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        sessionId: "s2",
        timestamp: HOUR_9 * 1000 + 120_000,
        usage: { inputTokens: 50, outputTokens: 5 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );

    // Both records fall in the same hour, agent and model, so they merge into one bucket.
    expect(accumulator.buckets.size).toBe(1);
    expect([...accumulator.buckets.values()][0]).toMatchObject({
      requests: 2,
      costUsd: 0.25,
      unpricedRequests: 1,
      sessionsStarted: 2
    });
    expect(accumulator.newSessions.map((session) => session.sessionId).sort()).toEqual(["s1", "s2"]);
  });

  it("uses the empty-string model for a record that names none", () => {
    const accumulator = createAccumulator();
    accumulateRecord(
      record({ timestamp: HOUR_9 * 1000, usage: { inputTokens: 1, outputTokens: 1 } }),
      snapshotPricing,
      accumulator,
      new Map()
    );
    expect(accumulator.buckets.get(`${HOUR_9}|claude-code|`)).toMatchObject({ model: "", requests: 1 });
  });

  it("prices the raw model before canonicalizing buckets, sessionsStarted, and merged multi-model parts", () => {
    const pricing = createPricing({
      "raw-a": { input: 2, output: 10, cacheRead: 0, cacheWrite: 0 },
      "raw-b": { input: 4, output: 20, cacheRead: 0, cacheWrite: 0 },
      canonical: { input: 100, output: 100, cacheRead: 0, cacheWrite: 0 }
    });
    const canonicalModel = (model: string | undefined): string =>
      model === "raw-a" || model === "raw-b" ? "canonical" : (model ?? "");
    const accumulator = createAccumulator();
    accumulateRecord(
      record({
        granularity: "turn",
        timestamp: HOUR_9 * 1000 + 60_000,
        model: "raw-a",
        usage: { inputTokens: 1_500_000, outputTokens: 0 },
        usageByModel: {
          "raw-a": { usage: { inputTokens: 1_000_000, outputTokens: 0 }, modelCalls: 1 },
          "raw-b": { usage: { inputTokens: 500_000, outputTokens: 0 }, modelCalls: 2 }
        }
      }),
      pricing,
      accumulator,
      new Map(),
      canonicalModel
    );

    expect(accumulator.buckets.size).toBe(1);
    const bucket = accumulator.buckets.get(`${HOUR_9}|claude-code|canonical`);
    expect(bucket).toMatchObject({
      model: "canonical",
      inputTokens: 1_500_000,
      requests: 3,
      sessionsStarted: 1,
      unpricedRequests: 0
    });
    // raw-a: 1M * $2 = $2; raw-b: 0.5M * $4 = $2; total = $4 (not canonical's $100/M).
    expect(bucket?.costUsd).toBeCloseTo(4, 10);
    expect(accumulator.newSessions).toEqual([
      { agent: "claude-code", sessionId: "s1", firstHour: HOUR_9, model: "canonical" }
    ]);
  });
});

describe("accumulateRecord prices through the kit", () => {
  /** Round prices in USD per million tokens, so the expected amounts are plain numbers. */
  const roundPricing = createPricing({
    "round-model": { input: 2, output: 10, cacheRead: 0.5, cacheWrite: 3, cacheWrite1h: 5 }
  });

  const bucketOf = (priced: UsageRecord) => {
    const accumulator = createAccumulator();
    accumulateRecord(priced, roundPricing, accumulator, new Map());
    return [...accumulator.buckets.values()][0];
  };

  it("multiplies a table price by the record's pricingMultiplier, but not an amount the agent logged", () => {
    const usage = { inputTokens: 1_000_000, outputTokens: 100_000 };
    // (1M input × $2 + 0.1M output × $10) × 2 for Codex's priority tier.
    expect(bucketOf(record({ timestamp: 0, model: "round-model", usage, pricingMultiplier: 2 }))).toMatchObject({
      costUsd: 6,
      unpricedRequests: 0
    });
    // The agent's own amount is what it billed, so the multiplier does not apply to it.
    const logged = record({
      timestamp: 0,
      model: "round-model",
      usage,
      pricingMultiplier: 2,
      costUsd: 0.5,
      costSource: "agent"
    });
    expect(bucketOf(logged)).toMatchObject({ costUsd: 0.5, unpricedRequests: 0 });
  });

  it("charges one-hour cache writes at their own rate", () => {
    const usage = { inputTokens: 1_000_000, cacheWriteTokens: 1_000_000, cacheWrite1hTokens: 400_000, outputTokens: 0 };
    // 0.6M five-minute writes × $3 + 0.4M one-hour writes × $5; the bucket keeps one cache-write count.
    const bucket = bucketOf(record({ timestamp: 0, model: "round-model", usage }));
    expect(bucket?.costUsd).toBeCloseTo(3.8, 10);
    expect(bucket).toMatchObject({ cacheWriteTokens: 1_000_000, unpricedRequests: 0 });
  });
});

describe("accumulateRecord prices a long-context request through the kit's tier", () => {
  const tierModel = "gpt-6.1-sol";

  const bucketOf = (priced: UsageRecord) => {
    const accumulator = createAccumulator();
    accumulateRecord(priced, snapshotPricing, accumulator, new Map());
    return [...accumulator.buckets.values()][0];
  };

  it("bills a single request whose total input strictly exceeds the threshold whole at the tier, else at the base price", () => {
    const tier = litellmPrices[tierModel]?.longContext;
    if (tier === undefined) {
      throw new Error("the kit's pricing snapshot has no long-context tier for gpt-6.1-sol");
    }
    // A `request` record is one model call, so the tier applies to its total input, cache counts included.
    // The non-cache input alone stays 70k below the threshold; only the total — cache reads and writes
    // counted — crosses it. The expectation is `snapshotTierCost`'s: each count priced at the `gpt-6.1-sol`
    // tier's unit rate read from `litellmPrices`.
    const above = {
      inputTokens: tier.thresholdTokens + 50_000,
      cacheReadTokens: 100_000,
      cacheWriteTokens: 20_000,
      outputTokens: 20_000
    };
    // The two prices disagree by far enough that this pins the tier, not the base price.
    expect(snapshotTierCost(tierModel, above)).not.toBeCloseTo(snapshotCost(tierModel, above), 6);
    expect(bucketOf(record({ timestamp: 0, model: tierModel, usage: above }))?.costUsd).toBeCloseTo(
      snapshotTierCost(tierModel, above),
      10
    );
    // Equal to the threshold is not strictly above it, so the request bills at the base price.
    const atThreshold = { inputTokens: tier.thresholdTokens, outputTokens: 20_000 };
    expect(bucketOf(record({ timestamp: 0, model: tierModel, usage: atThreshold }))?.costUsd).toBeCloseTo(
      snapshotCost(tierModel, atThreshold),
      10
    );
  });
});

describe("safe rebuild bucket helpers", () => {
  const HOUR_10 = HOUR_9 + 3_600;
  const HOUR_8 = HOUR_9 - 3_600;

  it("scannedAgentHours deduplicates models per (agent, hour) and excludes hours before startHour", () => {
    const accumulator = createAccumulator();
    const seen = new Map<string, Set<string>>();
    accumulateRecord(
      record({
        timestamp: HOUR_8 * 1000,
        agent: "claude-code",
        sessionId: "s0",
        model: "m1",
        usage: { inputTokens: 1 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000,
        agent: "claude-code",
        sessionId: "s1",
        model: "m1",
        usage: { inputTokens: 1 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000,
        agent: "claude-code",
        sessionId: "s1",
        model: "m2",
        usage: { inputTokens: 1 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({ timestamp: HOUR_9 * 1000, agent: "codex", sessionId: "c1", model: "m1", usage: { inputTokens: 1 } }),
      snapshotPricing,
      accumulator,
      seen
    );

    expect(scannedAgentHours(accumulator.buckets.values(), HOUR_9)).toEqual([
      { agent: "claude-code", hour: HOUR_9 },
      { agent: "codex", hour: HOUR_9 }
    ]);
  });

  it("reconcilePreservedSessions undoes duplicate session starts when the original firstHour was preserved", () => {
    const accumulator = createAccumulator();
    const seen = new Map<string, Set<string>>();
    // s1 previously started at HOUR_9 (preserved, not rescanned), and only its HOUR_10 continuation survived.
    // s2 started at HOUR_10 (rescanned), and s3 is brand new at HOUR_10.
    accumulateRecord(
      record({ timestamp: HOUR_10 * 1000, sessionId: "s1", model: "claude-haiku-4-5", usage: { inputTokens: 10 } }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({ timestamp: HOUR_10 * 1000, sessionId: "s2", model: "claude-haiku-4-5", usage: { inputTokens: 20 } }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({ timestamp: HOUR_10 * 1000, sessionId: "s3", model: "claude-haiku-4-5", usage: { inputTokens: 30 } }),
      snapshotPricing,
      accumulator,
      seen
    );

    const replaced = scannedAgentHours(accumulator.buckets.values(), HOUR_9);
    const sessionsToAdd = reconcilePreservedSessions(
      accumulator,
      [
        { agent: "claude-code", sessionId: "s1", firstHour: HOUR_9 },
        { agent: "claude-code", sessionId: "s2", firstHour: HOUR_10 }
      ],
      replaced
    );

    expect(sessionsToAdd).toEqual([
      { agent: "claude-code", sessionId: "s2", firstHour: HOUR_10 },
      { agent: "claude-code", sessionId: "s3", firstHour: HOUR_10 }
    ]);
    expect(accumulator.buckets.get(`${HOUR_10}|claude-code|claude-haiku-4-5`)?.sessionsStarted).toBe(2);
  });
});

describe("request timing accumulation", () => {
  it("records fractional durationMs and outputTokens for single-part request records including 0 outputTokens", () => {
    const accumulator = createAccumulator();
    const seen = new Map<string, Set<string>>();
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000,
        model: "claude-opus-5-5",
        durationMs: 1234.5,
        usage: { inputTokens: 100, outputTokens: 250 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000 + 1000,
        model: "claude-opus-5-5",
        durationMs: 500.25,
        usage: { inputTokens: 50, outputTokens: 0 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    expect(accumulator.buckets.get(`${HOUR_9}|claude-code|claude-opus-5-5`)).toMatchObject({
      timedOutputTokens: 250,
      durationMs: 1734.75,
      timedRequests: 2
    });
  });

  it("ignores timing when durationMs is missing/zero/non-positive, granularity is not request, or parts > 1", () => {
    const accumulator = createAccumulator();
    const seen = new Map<string, Set<string>>();
    accumulateRecord(
      record({ timestamp: HOUR_9 * 1000, model: "m", durationMs: 0, usage: { inputTokens: 10, outputTokens: 20 } }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({ timestamp: HOUR_9 * 1000, model: "m", durationMs: -5, usage: { inputTokens: 10, outputTokens: 20 } }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({ timestamp: HOUR_9 * 1000, model: "m", usage: { inputTokens: 10, outputTokens: 20 } }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        granularity: "turn",
        timestamp: HOUR_9 * 1000,
        model: "m",
        durationMs: 1000,
        usage: { inputTokens: 10, outputTokens: 20 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        granularity: "session",
        timestamp: HOUR_9 * 1000,
        model: "m",
        durationMs: 1000,
        usage: { inputTokens: 10, outputTokens: 20 }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    accumulateRecord(
      record({
        granularity: "request",
        timestamp: HOUR_9 * 1000,
        durationMs: 1000,
        usage: { inputTokens: 20, outputTokens: 40 },
        usageByModel: {
          m1: { usage: { inputTokens: 10, outputTokens: 20 } },
          m2: { usage: { inputTokens: 10, outputTokens: 20 } }
        }
      }),
      snapshotPricing,
      accumulator,
      seen
    );
    for (const row of accumulator.buckets.values()) {
      expect(row).toMatchObject({ timedOutputTokens: 0, durationMs: 0, timedRequests: 0 });
    }
  });

  it("routes timing to the canonicalModel bucket when renamed", () => {
    const accumulator = createAccumulator();
    accumulateRecord(
      record({
        timestamp: HOUR_9 * 1000,
        model: "raw-model",
        durationMs: 750.5,
        usage: { inputTokens: 100, outputTokens: 300 }
      }),
      snapshotPricing,
      accumulator,
      new Map(),
      (model) => (model === "raw-model" ? "canonical-model" : (model ?? ""))
    );
    expect(accumulator.buckets.has(`${HOUR_9}|claude-code|raw-model`)).toBe(false);
    expect(accumulator.buckets.get(`${HOUR_9}|claude-code|canonical-model`)).toMatchObject({
      timedOutputTokens: 300,
      durationMs: 750.5,
      timedRequests: 1
    });
  });
});
