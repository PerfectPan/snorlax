import { rm, writeFile } from "node:fs/promises";
import { join } from "node:path";

import { Effect, Layer } from "effect";
import * as z from "zod/mini";
import { afterAll, beforeAll, describe, expect, it } from "vite-plus/test";

import { CliEnv } from "../src/cli/env.ts";
import { runCli } from "../src/cli/run.ts";
import type { BucketRow } from "../src/core/buckets/buckets.ts";
import { REBUILD_MAX_DAYS } from "../src/commands/rebuild/flow.ts";
import { readLedgerStatus } from "../src/modules/ledger/ledger.ts";
import type { Logger } from "../src/modules/log/log.ts";
import { NodeFiles, nodeFileOps, SnorlaxPlatform } from "../src/modules/platform/platform.ts";
import { PRICES_FILE, PricesInvalid, readPricing } from "../src/modules/prices/prices.ts";
import { RuntimeInfo } from "../src/modules/version/version.ts";
import { quietMtime, writeClaudeSession } from "./fixtures/agents.ts";
import { offlineCapabilities } from "./fixtures/capabilities.ts";
import { readLedger, refreshRun, runRebuild, runRefresh } from "./fixtures/flows.ts";
import { createRefreshSetup, type RefreshSetup } from "./fixtures/platform.ts";
import { fakeScheduler } from "./fixtures/scheduler.ts";

const NOW = Date.UTC(2026, 9, 22, 12, 0, 0);
const MTIME = quietMtime(NOW);
const TIME_ZONE = "UTC";
const SILENT_LOG: Logger = { event: () => Effect.void };
const DAY = 86_400;
const hourOf = (daysAgo: number, minute: number): number => (NOW - daysAgo * DAY * 1000) / 1000 + minute * 60;

describe("custom prices.json end-to-end", () => {
  let setup: RefreshSetup;

  beforeAll(async () => {
    setup = await createRefreshSetup({ now: NOW });
  });

  afterAll(async () => {
    await setup.remove();
  });

  const deps = () => ({ platform: setup.platform, dataDir: setup.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE });
  const pricesPath = () => join(setup.dataDir, PRICES_FILE);
  const bucketRows = (): Promise<BucketRow[]> =>
    readLedger(setup.platform, setup.dataDir, (ledger) => ledger.readBuckets());
  const statusPricingChanged = async (): Promise<boolean | undefined> => {
    const pricing = await Effect.runPromise(readPricing(setup.platform, setup.dataDir));
    return (await Effect.runPromise(readLedgerStatus(setup.platform, setup.dataDir, pricing.version)))?.pricingChanged;
  };

  it("prices unknown models after adding prices.json and flags pricingChanged until rebuilt", async () => {
    await writeClaudeSession(setup.home, {
      sessionId: "custom-pricing-session",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "r-known",
          model: "claude-sonnet-4-5",
          timestampMs: hourOf(2, 0) * 1000,
          usage: { inputTokens: 1_000_000, outputTokens: 100_000 }
        },
        {
          requestId: "r-private-rate",
          model: "corp/private-model-1",
          timestampMs: hourOf(2, 5) * 1000,
          usage: { inputTokens: 500_000, outputTokens: 250_000 }
        },
        {
          requestId: "r-private-alias",
          model: "corp/gateway-sonnet",
          timestampMs: hourOf(2, 10) * 1000,
          usage: { inputTokens: 1_000_000, outputTokens: 100_000 }
        }
      ]
    });

    await runRefresh(deps());
    const before = await bucketRows();
    const knownBefore = before.find((row) => row.model === "claude-sonnet-4-5");
    const rateBefore = before.find((row) => row.model === "corp/private-model-1");
    const aliasBefore = before.find((row) => row.model === "corp/gateway-sonnet");
    expect(knownBefore?.unpricedRequests).toBe(0);
    expect(knownBefore?.costUsd).toBeGreaterThan(0);
    expect(rateBefore).toMatchObject({ costUsd: 0, unpricedRequests: 1 });
    expect(aliasBefore).toMatchObject({ costUsd: 0, unpricedRequests: 1 });
    expect(await statusPricingChanged()).toBe(false);

    // Enable optional <data>/prices.json with one explicit rate and one alias.
    await writeFile(
      pricesPath(),
      JSON.stringify({
        "corp/private-model-1": { input: 2, output: 8 },
        "corp/gateway-sonnet": "claude-sonnet-4-5"
      })
    );
    expect(await statusPricingChanged()).toBe(true);

    // Full rebuild reprices the ledger and records the custom pricing version.
    await runRebuild(deps(), REBUILD_MAX_DAYS);
    expect(await statusPricingChanged()).toBe(false);

    const after = await bucketRows();
    const knownAfter = after.find((row) => row.model === "claude-sonnet-4-5");
    const rateAfter = after.find((row) => row.model === "corp/private-model-1");
    const aliasAfter = after.find((row) => row.model === "corp/gateway-sonnet");
    expect(knownAfter?.costUsd).toBeCloseTo(knownBefore!.costUsd, 10);
    // 0.5M * $2 + 0.25M * $8 = $3.00
    expect(rateAfter).toMatchObject({ unpricedRequests: 0 });
    expect(rateAfter?.costUsd).toBeCloseTo(3, 10);
    // Alias matches claude-sonnet-4-5 identically for the same token counts.
    expect(aliasAfter).toMatchObject({ unpricedRequests: 0 });
    expect(aliasAfter?.costUsd).toBeCloseTo(knownBefore!.costUsd, 10);

    // Editing a custom price flags pricingChanged again.
    await writeFile(
      pricesPath(),
      JSON.stringify({
        "corp/private-model-1": { input: 4, output: 8 },
        "corp/gateway-sonnet": "claude-sonnet-4-5"
      })
    );
    expect(await statusPricingChanged()).toBe(true);

    // Corrupt prices.json fails refresh and rebuild with PricesInvalid (CLI code data-dir, exit 1) without modifying the ledger.
    await writeFile(pricesPath(), "{broken");
    const refreshErr = await Effect.runPromise(Effect.flip(refreshRun(deps())));
    expect(refreshErr).toBeInstanceOf(PricesInvalid);
    const failureCodeSchema = z.object({ ok: z.literal(false), error: z.object({ code: z.string() }) });
    for (const args of [
      ["refresh", "--json"],
      ["rebuild", "--days", "1", "--json"]
    ]) {
      const out: string[] = [];
      const cliPlatform = { ...setup.platform, env: { ...setup.platform.env, SNORLAX_HOME: setup.dataDir } };
      const layer = Layer.mergeAll(
        Layer.succeed(SnorlaxPlatform, cliPlatform),
        Layer.succeed(NodeFiles, nodeFileOps),
        fakeScheduler([], { jobFile: join(setup.home, "job") }),
        Layer.succeed(
          CliEnv,
          CliEnv.of({
            stdout: { write: (text) => void out.push(text) },
            stderr: { write: () => {} },
            colors: false
          })
        ),
        Layer.succeed(RuntimeInfo, { version: "0.1.0", nodeVersion: process.version }),
        offlineCapabilities
      );
      const exit = await Effect.runPromise(Effect.flip(runCli(args, layer)));
      expect(exit.exitCode).toBe(1);
      expect(z.parse(failureCodeSchema, JSON.parse(out.join(""))).error.code).toBe("data-dir");
    }
    expect(await bucketRows()).toEqual(after);

    // Removing prices.json returns to the bundled version and flags pricingChanged against the custom-priced ledger.
    await rm(pricesPath());
    expect(await statusPricingChanged()).toBe(true);
  });
});
