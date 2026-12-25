import * as z from "zod/mini";
import { describe, expect, it } from "vite-plus/test";

import { bucketSchema, type StrictBucket } from "./bucket.ts";
import {
  httpDeviceRegisterResponseSchema,
  httpErrorSchema,
  httpPullResponseSchema,
  httpPushRequestSchema,
  type HttpPushRequest
} from "./http.ts";

describe("httpPushRequestSchema", () => {
  const validBucket: StrictBucket = {
    deviceId: "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
    hour: 1_792_658_000,
    agent: "claude-code",
    model: "claude-opus-5-5",
    inputTokens: 10,
    cacheReadTokens: 4,
    cacheWriteTokens: 2,
    outputTokens: 5,
    reasoningTokens: 1,
    requests: 1,
    sessionsStarted: 0,
    costUsd: 0,
    unpricedRequests: 0,
    timedOutputTokens: 0,
    durationMs: 0,
    timedRequests: 0
  };
  const validBody: HttpPushRequest = { buckets: [validBucket] };

  it("accepts a 1-row and a 200-row push, and rejects 0 or 201 rows", () => {
    expect(z.safeParse(httpPushRequestSchema, validBody).success).toBe(true);
    expect(z.safeParse(httpPushRequestSchema, { buckets: Array(200).fill(validBucket) }).success).toBe(true);
    expect(z.safeParse(httpPushRequestSchema, { buckets: [] }).success).toBe(false);
    expect(z.safeParse(httpPushRequestSchema, { buckets: Array(201).fill(validBucket) }).success).toBe(false);
  });

  it("rejects a push body with an unknown key, so prompts and paths cannot ride along", () => {
    expect(z.safeParse(httpPushRequestSchema, { ...validBody, prompt: "summarize this diff" }).success).toBe(false);
    expect(z.safeParse(httpPushRequestSchema, { ...validBody, projectPath: "repo" }).success).toBe(false);
  });

  it("rejects a row carrying a session id or any other field beyond the bucket fields", () => {
    expect(z.safeParse(httpPushRequestSchema, { buckets: [{ ...validBucket, sessionId: "s-1" }] }).success).toBe(false);
    expect(z.safeParse(httpPushRequestSchema, { buckets: [{ ...validBucket, cwd: "/tmp/repo" }] }).success).toBe(false);
  });

  it("keeps the lenient bucket schema dropping unknown keys for pull results", () => {
    const parsed = z.parse(bucketSchema, { ...validBucket, newMetric: 7 });
    expect(parsed).toEqual(validBucket);
    expect(z.parse(httpPullResponseSchema, { buckets: [{ ...validBucket, newMetric: 7 }], next: null })).toEqual({
      buckets: [validBucket],
      next: null
    });
  });

  it("accepts a 13-field v0.2.0 bucket push with default timing fields while rejecting unknown keys", () => {
    const { timedOutputTokens: _t, durationMs: _d, timedRequests: _r, ...legacy } = validBucket;
    expect(z.parse(httpPushRequestSchema, { buckets: [legacy] })).toEqual({ buckets: [validBucket] });
    expect(z.safeParse(httpPushRequestSchema, { buckets: [{ ...legacy, prompt: "no" }] }).success).toBe(false);
  });
});

describe("httpDeviceRegisterResponseSchema", () => {
  const token = (deviceToken: string) => z.safeParse(httpDeviceRegisterResponseSchema, { deviceToken });

  it("accepts an RFC 6750 b64token and rejects a space, a newline, or an equals sign in the middle", () => {
    expect(token("issued-token").success).toBe(true);
    expect(token("abcABC012._~+/=").success).toBe(true);
    expect(token("YWJjZA").success).toBe(true);
    expect(token("").success).toBe(false);
    expect(token("has space").success).toBe(false);
    expect(token("has\nnewline").success).toBe(false);
    expect(token("mid=dle").success).toBe(false);
  });
});

describe("httpErrorSchema", () => {
  it("accepts every enumerated code and rejects an unknown one", () => {
    for (const code of [
      "invalid-body",
      "unauthorized",
      "forbidden",
      "not-found",
      "conflict",
      "payload-too-large",
      "internal"
    ]) {
      expect(z.safeParse(httpErrorSchema, { error: { code, message: "x" } }).success).toBe(true);
    }
    expect(z.safeParse(httpErrorSchema, { error: { code: "teapot", message: "x" } }).success).toBe(false);
  });
});
