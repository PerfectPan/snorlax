import { rm } from "node:fs/promises";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";

import { litellmPricesVersion } from "@rivus/agent-kit/cost/prices";
import { Effect } from "effect";
import { afterAll, beforeAll, describe, expect, it } from "vite-plus/test";

import type { BucketRow } from "../src/core/buckets/buckets.ts";
import { rebuildStartHour, REBUILD_MAX_DAYS } from "../src/commands/rebuild/flow.ts";
import { ledgerPath, readLedgerStatus } from "../src/modules/ledger/ledger.ts";
import { readSnapshotFile } from "../src/modules/snapshot-file/snapshot-file.ts";
import type { Logger } from "../src/modules/log/log.ts";
import { quietMtime, writeClaudeSession, writeCodexRollout } from "./fixtures/agents.ts";
import { readLedger, runRebuild, runRefresh } from "./fixtures/flows.ts";
import { createRefreshSetup, type RefreshSetup } from "./fixtures/platform.ts";

/**
 * `snorlax rebuild --days n [--prune]`: rescans the last n days inside one transaction so a killed rebuild
 * changes nothing. By default only rescanned `(agent, hour)` pairs are replaced — preserving previously
 * recorded buckets whose source logs were deleted while clearing stale model rows inside rescanned hours.
 * `--prune` zeroes every bucket in the window, leaving zero rows marked dirty to replace synced totals.
 */

const NOW = Date.UTC(2026, 9, 22, 12, 0, 0);
const MTIME = quietMtime(NOW);
const TIME_ZONE = "UTC";
const SILENT_LOG: Logger = { event: () => Effect.void };

const HOUR = 3_600;
const DAY = 86_400;
const hourOf = (daysAgo: number, minute: number): number => (NOW - daysAgo * DAY * 1000) / 1000 + minute * 60;

let setup: RefreshSetup;

beforeAll(async () => {
  setup = await createRefreshSetup({ now: NOW });
});

afterAll(async () => {
  await setup.remove();
});

const refresh = (hooks?: Parameters<typeof runRefresh>[1]) =>
  runRefresh({ platform: setup.platform, dataDir: setup.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE }, hooks);

const rebuild = (days: number, hooks?: Parameters<typeof runRebuild>[2]) =>
  runRebuild({ platform: setup.platform, dataDir: setup.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE }, days, hooks);

const rows = (): Promise<BucketRow[]> => readLedger(setup.platform, setup.dataDir, (ledger) => ledger.readBuckets());

const totalsOf = async (): Promise<{ tokens: number; requests: number; sessions: number }> => {
  const read = await readSnapshotFile(setup.platform, setup.dataDir);
  if (read.kind !== "ok") {
    throw new Error(`no valid snapshot: ${read.kind}`);
  }
  const { tokens, requests, sessions } = read.snapshot.totals.last30d;
  return { tokens, requests, sessions };
};

describe("rebuildStartHour", () => {
  it("hour-aligns the window start n whole days back and accepts the documented range", () => {
    expect(rebuildStartHour(NOW, 3)).toBe(Math.floor((NOW - 3 * DAY * 1000) / (HOUR * 1000)) * HOUR);
    expect(rebuildStartHour(NOW + 17 * 60_000, 1) % HOUR).toBe(0);
    expect(REBUILD_MAX_DAYS).toBe(180);
  });
});

describe("rebuild", () => {
  it("recomputes the window to the same totals when every log still exists", async () => {
    await writeClaudeSession(setup.home, {
      sessionId: "old-1",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "old-1-r1",
          model: "claude-opus-5-5",
          timestampMs: hourOf(5, 10) * 1000,
          usage: { inputTokens: 5000, outputTokens: 100 }
        }
      ]
    });
    await writeClaudeSession(setup.home, {
      sessionId: "recent-1",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "recent-1-r1",
          model: "claude-opus-5-5",
          timestampMs: hourOf(0, -180) * 1000,
          usage: { inputTokens: 3000, outputTokens: 60 }
        },
        {
          requestId: "recent-1-r2",
          model: "claude-haiku-4-5",
          timestampMs: hourOf(0, -179) * 1000,
          usage: { inputTokens: 400, outputTokens: 8 }
        }
      ]
    });
    await refresh();
    const before = await totalsOf();
    expect(before).toEqual({ tokens: 5000 + 100 + 3000 + 60 + 400 + 8, requests: 3, sessions: 2 });

    const outcome = await rebuild(3);
    expect(outcome.result.ok).toBe(true);
    expect(outcome.result.records).toBe(2);
    expect(await totalsOf()).toEqual(before);
  });

  it("preserves a deleted log's usage by default and zeroes it when --prune is passed", async () => {
    const before = await rows();
    const beforeTotals = await totalsOf();
    const oldRow = before.find((row) => row.requests > 0 && row.hour < rebuildStartHour(NOW, 3));
    expect(oldRow).toBeDefined();

    await rm(join(setup.home, ".claude", "projects", "-Users-tester-fixture", "recent-1.jsonl"));

    // Default rebuild preserves hours whose source logs were deleted.
    await rebuild(3);
    expect(await rows()).toEqual(before);
    expect(await totalsOf()).toEqual(beforeTotals);

    // Explicit --prune zeroes the deleted log's recent rows and marks them dirty while keeping older rows.
    await rebuild(3, { prune: true });
    const after = await rows();
    // The old session's row is untouched, dirty included (it never uploaded in this milestone).
    expect(after.find((row) => row.hour === oldRow?.hour)).toEqual(oldRow);
    // The recent session's rows exist, zeroed and marked dirty for the next upload.
    const zeroed = after.filter((row) => row.hour >= rebuildStartHour(NOW, 3));
    expect(zeroed).not.toHaveLength(0);
    for (const row of zeroed) {
      expect([
        row.inputTokens,
        row.outputTokens,
        row.requests,
        row.sessionsStarted,
        row.costUsd,
        row.unpricedRequests,
        row.timedOutputTokens,
        row.durationMs,
        row.timedRequests
      ]).toEqual([0, 0, 0, 0, 0, 0, 0, 0, 0]);
      expect(row.dirty).toBe(true);
    }
    // The deleted session's start no longer counts; the old one stays.
    expect(await totalsOf()).toEqual({ tokens: 5000 + 100, requests: 1, sessions: 1 });
  });

  it("counts usage appended after a rebuild once the rebuild runs again", async () => {
    await writeClaudeSession(setup.home, {
      sessionId: "recent-2",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "recent-2-r1",
          model: "claude-opus-5-5",
          timestampMs: hourOf(0, -120) * 1000,
          usage: { inputTokens: 2000, outputTokens: 40 }
        }
      ]
    });
    await refresh();
    const before = await totalsOf();

    await writeClaudeSession(setup.home, {
      sessionId: "recent-3",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "recent-3-r1",
          model: "claude-haiku-4-5",
          timestampMs: hourOf(0, -60) * 1000,
          usage: { inputTokens: 900, outputTokens: 15 }
        }
      ]
    });
    // A rebuild whose window holds every fixture recomputes each record once, old and new alike.
    await rebuild(3);
    expect(await totalsOf()).toEqual({
      tokens: before.tokens + 900 + 15,
      requests: before.requests + 1,
      sessions: before.sessions + 1
    });
  });

  it("changes nothing when it dies before the commit, and the rerun lands on the same totals", async () => {
    const before = await rows();
    const beforeTotals = await totalsOf();

    await writeClaudeSession(setup.home, {
      sessionId: "recent-4",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "recent-4-r1",
          model: "claude-opus-5-5",
          timestampMs: hourOf(0, -30) * 1000,
          usage: { inputTokens: 111, outputTokens: 2 }
        }
      ]
    });
    await expect(rebuild(3, { failBeforeCommit: true })).rejects.toThrow(/simulated crash/);
    expect(await rows()).toEqual(before);
    await expect(totalsOf()).resolves.toEqual(beforeTotals);

    const outcome = await rebuild(3);
    // recent-2, recent-3 and the appended recent-4 are all inside the window and its fresh request window.
    expect(outcome.result.records).toBe(3);
    expect((await totalsOf()).tokens).toBe(beforeTotals.tokens + 111 + 2);
  });

  it("can run twice in a row safely", async () => {
    const before = await totalsOf();
    await rebuild(30);
    await rebuild(30);
    expect(await totalsOf()).toEqual(before);
  });

  it("clears stale model rows in rescanned hours while preserving other agents and split-file sessions", async () => {
    const isolated = await createRefreshSetup({ now: NOW });
    const deps = { platform: isolated.platform, dataDir: isolated.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE };
    const readRows = () => readLedger(isolated.platform, isolated.dataDir, (ledger) => ledger.readBuckets());
    try {
      const hourA = hourOf(1, 0);
      const hourB = hourOf(0, -120);
      const claudeMain = await writeClaudeSession(isolated.home, {
        sessionId: "split-session",
        mtimeMs: MTIME,
        requests: [
          {
            requestId: "split-r1",
            model: "claude-opus-5-5",
            timestampMs: hourA * 1000,
            usage: { inputTokens: 1000, outputTokens: 50 }
          }
        ]
      });
      await writeCodexRollout(isolated.home, {
        sessionId: "codex-same-hour",
        model: "gpt-6.1-sol",
        mtimeMs: MTIME,
        requests: [
          {
            responseId: "codex-r1",
            timestampMs: hourA * 1000,
            usage: { inputTokens: 800, outputTokens: 40 }
          }
        ]
      });
      // First refresh counts `split-session` as starting at hourA (recording first_hour = hourA).
      await runRefresh(deps);

      // A later subagent transcript in the same session arrives at hourB; its refresh must not add a second start.
      await writeClaudeSession(isolated.home, {
        sessionId: "split-session",
        subagent: "sub-1",
        mtimeMs: MTIME,
        requests: [
          {
            requestId: "split-r2",
            model: "claude-haiku-4-5",
            timestampMs: hourB * 1000,
            usage: { inputTokens: 500, outputTokens: 25 }
          }
        ]
      });
      await runRefresh(deps);
      const before = await readRows();
      expect(before.find((row) => row.hour === hourA && row.agent === "claude-code")?.sessionsStarted).toBe(1);
      expect(before.find((row) => row.hour === hourB && row.agent === "claude-code")?.sessionsStarted).toBe(0);

      // Plant a stale empty-model row in the same (agent, hour) as the surviving subagent log, mimicking a
      // model-attribution fix where requests moved from "" to "claude-haiku-4-5".
      const db = new DatabaseSync(ledgerPath(isolated.dataDir));
      try {
        db.prepare(
          `INSERT INTO buckets (
             hour, agent, model, input_tokens, cache_read_tokens, cache_write_tokens,
             output_tokens, reasoning_tokens, requests, sessions_started, cost_usd, unpriced_requests, dirty
           ) VALUES (?, 'claude-code', '', 500, 0, 0, 25, 0, 1, 0, 0, 1, 0)`
        ).run(hourB);
      } finally {
        db.close();
      }

      // Delete the parent Claude log at hourA while keeping codex at hourA and the Claude subagent at hourB.
      await rm(claudeMain);

      await runRebuild(deps, 3);
      await runRebuild(deps, 3);

      const after = await readRows();
      // Claude's deleted hourA bucket stays preserved intact (sessionsStarted = 1).
      expect(after.find((row) => row.hour === hourA && row.agent === "claude-code")).toMatchObject({
        model: "claude-opus-5-5",
        inputTokens: 1000,
        outputTokens: 50,
        requests: 1,
        sessionsStarted: 1
      });
      // Codex at hourA was rescanned independently without disturbing Claude at hourA.
      expect(after.find((row) => row.hour === hourA && row.agent === "codex")).toMatchObject({
        model: "gpt-6.1-sol",
        inputTokens: 800,
        outputTokens: 40,
        requests: 1,
        sessionsStarted: 1
      });
      // Stale empty-model row at Claude's rescanned hourB was zeroed and marked dirty (no double counting).
      expect(after.find((row) => row.hour === hourB && row.agent === "claude-code" && row.model === "")).toMatchObject({
        inputTokens: 0,
        outputTokens: 0,
        requests: 0,
        sessionsStarted: 0,
        dirty: true
      });
      // Surviving subagent at hourB did NOT double-count split-session's session start (preserved at hourA).
      expect(
        after.find((row) => row.hour === hourB && row.agent === "claude-code" && row.model === "claude-haiku-4-5")
      ).toMatchObject({
        inputTokens: 500,
        outputTokens: 25,
        requests: 1,
        sessionsStarted: 0
      });
    } finally {
      await isolated.remove();
    }
  });
});

describe("pricing_version", () => {
  const OLD_VERSION = "2026-01-01+0000000000000000000000000000000000000000";
  let pricing: RefreshSetup;

  beforeAll(async () => {
    pricing = await createRefreshSetup({ now: NOW });
  });

  afterAll(async () => {
    await pricing.remove();
  });

  const deps = () => ({ platform: pricing.platform, dataDir: pricing.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE });
  const recordedVersion = () =>
    readLedger(pricing.platform, pricing.dataDir, (ledger) => Effect.succeed(ledger.meta.pricingVersion));
  const pricingChanged = async () =>
    (await Effect.runPromise(readLedgerStatus(pricing.platform, pricing.dataDir)))?.pricingChanged;
  const bucketRows = (): Promise<BucketRow[]> =>
    readLedger(pricing.platform, pricing.dataDir, (ledger) => ledger.readBuckets());
  const opusRow = async (): Promise<BucketRow | undefined> =>
    (await bucketRows()).find((row) => row.model === "claude-opus-5-5" && row.hour < rebuildStartHour(NOW, 3));

  /**
   * Stands in for a ledger another table priced (`version`), or one scanned before pricing existed
   * (`version` is null): the version is not the current one, and the rows carry no cost.
   */
  const pricedBy = (version: string | null): void => {
    const db = new DatabaseSync(ledgerPath(pricing.dataDir));
    try {
      db.prepare("UPDATE meta SET pricing_version = ? WHERE id = 0").run(version);
      db.prepare("UPDATE buckets SET cost_usd = 0, unpriced_requests = requests").run();
    } finally {
      db.close();
    }
  };

  it("records the current table's version on a new ledger's first run", async () => {
    await writeClaudeSession(pricing.home, {
      sessionId: "priced-old",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "priced-old-r1",
          model: "claude-opus-5-5",
          timestampMs: hourOf(10, 0) * 1000,
          usage: { inputTokens: 4000, outputTokens: 80 }
        }
      ]
    });
    await runRefresh(deps());
    expect(await recordedVersion()).toBe(litellmPricesVersion);
    expect(await pricingChanged()).toBe(false);
    expect((await opusRow())?.costUsd).toBeGreaterThan(0);
  });

  it("keeps a recorded version on refresh and on a shorter rebuild, and prices only new usage", async () => {
    pricedBy(OLD_VERSION);
    expect(await pricingChanged()).toBe(true);

    await writeClaudeSession(pricing.home, {
      sessionId: "priced-new",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "priced-new-r1",
          model: "claude-haiku-4-5",
          timestampMs: hourOf(0, -60) * 1000,
          usage: { inputTokens: 900, outputTokens: 15 }
        }
      ]
    });
    await runRefresh(deps());
    expect(await recordedVersion()).toBe(OLD_VERSION);
    const rows = await readLedger(pricing.platform, pricing.dataDir, (ledger) => ledger.readBuckets());
    expect(rows.find((row) => row.model === "claude-haiku-4-5")).toMatchObject({ unpricedRequests: 0 });
    expect(await opusRow()).toMatchObject({ costUsd: 0, unpricedRequests: 1 });

    // Ten days back is outside a 3-day window, so the older table's prices are still in the snapshot.
    await runRebuild(deps(), 3);
    expect(await recordedVersion()).toBe(OLD_VERSION);
    expect(await pricingChanged()).toBe(true);
  });

  it("records the current version once a rebuild of the whole window commits, which prices the old usage again", async () => {
    // The version is written in the scan's transaction, so a rebuild that dies before the commit keeps the old one.
    const before = await bucketRows();
    await expect(runRebuild(deps(), REBUILD_MAX_DAYS, { failBeforeCommit: true })).rejects.toThrow(/simulated crash/);
    expect(await recordedVersion()).toBe(OLD_VERSION);
    expect(await pricingChanged()).toBe(true);
    expect(await bucketRows()).toEqual(before);

    await runRebuild(deps(), REBUILD_MAX_DAYS);
    expect(await recordedVersion()).toBe(litellmPricesVersion);
    expect(await pricingChanged()).toBe(false);
    const repriced = await opusRow();
    expect(repriced).toMatchObject({ requests: 1, unpricedRequests: 0 });
    expect(repriced?.costUsd).toBeGreaterThan(0);
  });

  it("keeps a ledger scanned before pricing at no version and reports it changed until a whole-window rebuild", async () => {
    pricedBy(null);
    expect(await pricingChanged()).toBe(true);

    await writeClaudeSession(pricing.home, {
      sessionId: "priced-after-upgrade",
      mtimeMs: MTIME,
      requests: [
        {
          requestId: "priced-after-upgrade-r1",
          model: "claude-haiku-4-5",
          timestampMs: hourOf(0, -30) * 1000,
          usage: { inputTokens: 700, outputTokens: 12 }
        }
      ]
    });
    // Not the ledger's first scan: the older rows stay unpriced, so the null version must stay too.
    await runRefresh(deps());
    expect(await recordedVersion()).toBeNull();
    expect(await pricingChanged()).toBe(true);

    await runRebuild(deps(), 1);
    expect(await recordedVersion()).toBeNull();
    expect(await pricingChanged()).toBe(true);
    expect(await opusRow()).toMatchObject({ costUsd: 0, unpricedRequests: 1 });

    await runRebuild(deps(), REBUILD_MAX_DAYS);
    expect(await recordedVersion()).toBe(litellmPricesVersion);
    expect(await pricingChanged()).toBe(false);
    expect((await opusRow())?.costUsd).toBeGreaterThan(0);
  });
});

describe("180-day rebuild boundary", () => {
  it("replays retained history once, preserves older and deleted rows by default, and zeroes deleted rows with --prune", async () => {
    const history = await createRefreshSetup({ now: NOW });
    const deps = { platform: history.platform, dataDir: history.dataDir, log: SILENT_LOG, timeZone: TIME_ZONE };
    try {
      for (const days of [179, 181]) {
        await writeClaudeSession(history.home, {
          sessionId: `history-${days}`,
          mtimeMs: MTIME,
          requests: [
            {
              requestId: `request-${days}`,
              model: "claude-haiku-4-5",
              timestampMs: hourOf(days, 0) * 1000,
              usage: { inputTokens: 100, outputTokens: 10 }
            }
          ]
        });
      }
      await runRefresh(deps);
      const read = () => readLedger(history.platform, history.dataDir, (ledger) => ledger.readBuckets());
      const before = await read();
      expect(before.reduce((sum, row) => sum + row.requests, 0)).toBe(2);
      await runRebuild(deps, 180);
      await runRebuild(deps, 180);
      const rebuilt = await read();
      expect(rebuilt.reduce((sum, row) => sum + row.requests, 0)).toBe(2);
      const outside = before.find((row) => row.hour < rebuildStartHour(NOW, 180));
      expect(outside).toBeDefined();
      expect(rebuilt.find((row) => row.hour === outside?.hour)).toEqual(outside);

      await rm(join(history.home, ".claude", "projects", "-Users-tester-fixture", "history-179.jsonl"));
      await runRebuild(deps, 180);
      const afterSafeRebuild = await read();
      expect(afterSafeRebuild.find((row) => row.hour === hourOf(179, 0))).toMatchObject({
        requests: 1,
        inputTokens: 100,
        outputTokens: 10
      });
      expect(afterSafeRebuild.find((row) => row.hour === outside?.hour)).toEqual(outside);

      await runRebuild(deps, 180, { prune: true });
      const afterPrune = await read();
      expect(afterPrune.find((row) => row.hour === hourOf(179, 0))).toMatchObject({
        requests: 0,
        inputTokens: 0,
        outputTokens: 0,
        dirty: true
      });
      expect(afterPrune.find((row) => row.hour === outside?.hour)).toEqual(outside);
    } finally {
      await history.remove();
    }
  });
});
