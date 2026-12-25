import * as z from "zod/mini";
import { describe, expect, it } from "vite-plus/test";

import { bucketSchema, strictBucketSchema, type Bucket } from "./bucket.ts";

describe("bucketSchema", () => {
  const legacy = {
    deviceId: "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
    hour: 1_792_658_000,
    agent: "claude-code" as const,
    model: "",
    inputTokens: 10,
    cacheReadTokens: 4,
    cacheWriteTokens: 2,
    outputTokens: 5,
    reasoningTokens: 1,
    requests: 1,
    sessionsStarted: 0,
    costUsd: 0,
    unpricedRequests: 0
  };
  const valid: Bucket = {
    ...legacy,
    timedOutputTokens: 0,
    durationMs: 0,
    timedRequests: 0
  };

  it("accepts a bucket with an empty model and zero counts", () => {
    expect(z.safeParse(bucketSchema, valid).success).toBe(true);
  });

  it("defaults missing timing fields to 0 for 13-field payloads on both lenient and strict schemas", () => {
    expect(z.parse(bucketSchema, legacy)).toEqual(valid);
    expect(z.parse(strictBucketSchema, legacy)).toEqual(valid);
  });

  it("accepts fractional durationMs and rejects negative durationMs", () => {
    expect(z.safeParse(bucketSchema, { ...valid, durationMs: 1842.5 }).success).toBe(true);
    expect(z.safeParse(strictBucketSchema, { ...valid, durationMs: 1842.5 }).success).toBe(true);
    expect(z.safeParse(bucketSchema, { ...valid, durationMs: -0.1 }).success).toBe(false);
    expect(z.safeParse(strictBucketSchema, { ...valid, durationMs: -1 }).success).toBe(false);
  });

  it("rejects unknown keys on strictBucketSchema even when timing fields are omitted", () => {
    expect(z.safeParse(strictBucketSchema, { ...legacy, prompt: "hello" }).success).toBe(false);
    expect(z.safeParse(strictBucketSchema, { ...legacy, cwd: "/tmp/repo" }).success).toBe(false);
    expect(z.safeParse(strictBucketSchema, { ...legacy, sessionId: "s-1" }).success).toBe(false);
  });

  it("rejects a negative token count, a non-uuid device id and a missing field", () => {
    expect(z.safeParse(bucketSchema, { ...valid, outputTokens: -1 }).success).toBe(false);
    expect(z.safeParse(bucketSchema, { ...valid, deviceId: "macbook-pro" }).success).toBe(false);
    expect(z.safeParse(bucketSchema, { ...valid, requests: undefined }).success).toBe(false);
  });

  it("drops unknown keys instead of failing, so rows from a newer collector still parse", () => {
    const parsed = z.parse(bucketSchema, { ...valid, newMetric: 7 });
    expect(parsed).toEqual(valid);
  });
});
