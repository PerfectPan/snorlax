import { chmod, mkdir, writeFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { join } from "node:path";

import { createMemoryPlatform } from "@rivus/agent-kit/testing";
import {
  httpDeviceRegisterResponseSchema,
  httpQuotasPullResponseSchema,
  quotaCommandResultSchema,
  type DeviceQuota
} from "@rivus/snorlax-protocol";
import { createApp } from "@rivus/snorlax-worker";
import { createSqliteD1 } from "@rivus/snorlax-worker/sqlite-d1";
import { Effect, Layer } from "effect";
import * as z from "zod/mini";
import { describe, expect, it } from "vite-plus/test";

import { Backend } from "../src/capabilities/backend/backend.ts";
import { synchronize } from "../src/capabilities/backend/sync.ts";
import { probeOneTarget } from "../src/capabilities/quotas/probe.ts";
import { refreshQuotas } from "../src/capabilities/quotas/quotas.ts";
import { Scheduler } from "../src/capabilities/scheduler/scheduler.ts";
import {
  KeychainUnavailable,
  quotaSecretId,
  Secrets,
  StoreBinaryMissing
} from "../src/capabilities/secrets/secrets.ts";
import { pairFlow } from "../src/commands/pair/flow.ts";
import { PairStdin } from "../src/commands/pair/stdin.ts";
import { runRefreshFlow } from "../src/commands/refresh/flow.ts";
import { uninstallFlow } from "../src/commands/uninstall/flow.ts";
import { unpairFlow } from "../src/commands/unpair/flow.ts";
import { sameQuotaRows, shouldProbeQuotaTarget, SUPERSEDED_OAUTH_TTL_MS } from "../src/core/quotas/quotas.ts";
import { MAX_API_QUOTA_SLOTS, readConfig } from "../src/modules/config/config.ts";
import { resolveDataDir } from "../src/modules/data-dir/data-dir.ts";
import { NodeFiles, SnorlaxPlatform } from "../src/modules/platform/platform.ts";
import { readSnapshotFile } from "../src/modules/snapshot-file/snapshot-file.ts";
import { TimeZone } from "../src/modules/time-zone/time-zone.ts";
import { readLedger } from "./fixtures/flows.ts";
import { createRefreshSetup, memoryKitPlatform } from "./fixtures/platform.ts";
import {
  failingConfigWritePlatform,
  makeQuotaRow,
  makeZhipuFetch,
  mapSecrets,
  noopSecrets,
  runQuotaCli,
  withSetupHome
} from "./fixtures/quotas.ts";
import { applyWorkerMigrations } from "./fixtures/worker-migrations.ts";

const NOW = Date.UTC(2026, 9, 26, 12, 0, 0);
const BASE = "https://snorlax.test/";
const SALT = "ab".repeat(32);
const ADMIN = "test-admin-token-for-quotas";

describe("collector quotas", () => {
  it("stores API keys in Secrets via stdin, never leaks them to config/stdout/snapshot, and supports list/disable/remove", async () => {
    const setup = await createRefreshSetup({ now: NOW });
    const secrets = new Map<string, string>();
    const secretsLayer = Secrets.memory(setup.platform.env, secrets);
    const secretKey = "zp-secret-canary-do-not-leak";
    try {
      const setRes = await runQuotaCli(
        setup,
        secretsLayer,
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--region", "cn", "--label", "Work", "--json"],
        `${secretKey}\n`
      );
      expect(setRes.exitCode).toBe(0);
      expect(setRes.stdout).not.toContain(secretKey);
      const deviceId = await readLedger(setup.platform, resolveDataDir(setup.platform), (l) =>
        Effect.succeed(l.meta.deviceId)
      );
      const secretId = quotaSecretId(deviceId, "zhipu", "default");
      expect(secrets.get(secretId)).toBe(secretKey);

      const parsedSet = z.parse(quotaCommandResultSchema, JSON.parse(setRes.stdout));
      expect(parsedSet.targets.find((t) => t.provider === "zhipu")).toEqual({
        provider: "zhipu",
        kind: "api",
        slot: "default",
        region: "cn",
        label: "Work",
        enabled: true,
        hasKey: true
      });

      const configValue = await Effect.runPromise(readConfig(setup.platform, resolveDataDir(setup.platform)));
      expect(configValue.quotas?.zhipu).toHaveLength(1);
      expect(JSON.stringify(configValue)).not.toContain(secretKey);

      const disableRes = await runQuotaCli(setup, secretsLayer, ["quota", "disable", "--provider", "codex", "--json"]);
      expect(disableRes.exitCode).toBe(0);
      expect(
        z.parse(quotaCommandResultSchema, JSON.parse(disableRes.stdout)).targets.find((t) => t.provider === "codex")
          ?.enabled
      ).toBe(false);

      const removeRes = await runQuotaCli(setup, secretsLayer, [
        "quota",
        "remove",
        "--provider",
        "zhipu",
        "--slot",
        "default",
        "--json"
      ]);
      expect(removeRes.exitCode).toBe(0);
      expect(secrets.has(secretId)).toBe(false);
      expect(
        z.parse(quotaCommandResultSchema, JSON.parse(removeRes.stdout)).targets.some((t) => t.provider === "zhipu")
      ).toBe(false);
    } finally {
      await setup.remove();
    }
  });

  it("syncs sanitized quotas across two devices, writes snapshot without leaking keys, and suppresses redundant probes within 4 minutes", async () => {
    const db = new DatabaseSync(":memory:");
    applyWorkerMigrations(db);
    const app = createApp({ db: createSqliteD1(db), adminToken: ADMIN, now: () => NOW });
    const fetchImpl = (request: Request) => Promise.resolve(app.fetch(request));

    const alpha = withSetupHome(await createRefreshSetup({ now: NOW }));
    const beta = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secretsA = new Map<string, string>();
    const secretsB = new Map<string, string>();
    let zhipuCalls = 0;
    const zhipuFetch = makeZhipuFetch(NOW + 3_600_000, () => {
      zhipuCalls += 1;
    });

    try {
      const pairDevice = async (setup: typeof alpha, name: string, secrets: Map<string, string>) => {
        const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
        const res = await fetchImpl(
          new Request(`${BASE}v1/devices`, {
            method: "POST",
            headers: { authorization: `Bearer ${ADMIN}`, "content-type": "application/json" },
            body: JSON.stringify({ deviceId, name })
          })
        );
        const token = z.parse(httpDeviceRegisterResponseSchema, await res.json()).deviceToken;
        secrets.set(deviceId, token);
        await writeFile(
          join(setup.dataDir, "config.json"),
          JSON.stringify({
            backendUrl: BASE,
            deviceName: name,
            quotas: {
              codex: { enabled: false },
              agy: { enabled: false },
              zhipu: [{ slot: "default", region: "cn", label: "Team" }]
            }
          })
        );
        return { deviceId, token };
      };

      const devA = await pairDevice(alpha, "Alpha", secretsA);
      const devB = await pairDevice(beta, "Beta", secretsB);
      secretsA.set(quotaSecretId(devA.deviceId, "zhipu", "default"), "key-a-secret");
      secretsB.set(quotaSecretId(devB.deviceId, "zhipu", "default"), "key-b-secret");

      // Alpha runs full refresh flow: pulls salt, probes once, pushes, and writes snapshot.json.
      await Effect.runPromise(
        runRefreshFlow().pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, { ...alpha.platform, fetch: zhipuFetch }),
              NodeFiles.live,
              Secrets.memory(alpha.platform.env, secretsA),
              Backend.layer(fetchImpl),
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      expect(zhipuCalls).toBe(1);

      // Verify snapshot is written and contains zero raw secrets, emails, or paths.
      const snapA = await readSnapshotFile(alpha.platform, alpha.dataDir);
      expect(snapA.kind).toBe("ok");
      if (snapA.kind === "ok") {
        const serialized = JSON.stringify(snapA.snapshot);
        expect(serialized).not.toContain("key-a-secret");
        expect(serialized).not.toContain("@");
        expect(snapA.snapshot.quotas).toHaveLength(1);
        expect(snapA.snapshot.deviceQuotas).toHaveLength(1);
      }

      // Beta pulls Alpha's fresh row (within 4 minutes) and suppresses its own background probe.
      const pulled = z.parse(
        httpQuotasPullResponseSchema,
        await (
          await fetchImpl(new Request(`${BASE}v1/quotas`, { headers: { authorization: `Bearer ${devB.token}` } }))
        ).json()
      );
      expect(pulled.quotas).toHaveLength(1);

      const configB = await Effect.runPromise(readConfig(beta.platform, beta.dataDir));
      await readLedger(beta.platform, beta.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.replaceRemoteQuotas(pulled.quotas);
          const result = yield* refreshQuotas({
            platform: { ...beta.platform, fetch: zhipuFetch },
            secrets: mapSecrets(secretsB),
            ledger,
            config: configB.quotas,
            scannedAgents: new Set(["claude-code"]),
            force: false,
            nowMs: NOW + 120_000
          });
          expect(result.quotas).toHaveLength(1);
          expect(result.quotas[0]?.deviceId).toBe(devA.deviceId);
        })
      );
      expect(zhipuCalls).toBe(1);

      // Force (--quota) overrides suppression; both devices keep their shared slot:default in deviceQuotas.
      const forced = await readLedger(beta.platform, beta.dataDir, (ledger) =>
        refreshQuotas({
          platform: { ...beta.platform, fetch: zhipuFetch },
          secrets: mapSecrets(secretsB),
          ledger,
          config: configB.quotas,
          scannedAgents: new Set(),
          force: true,
          nowMs: NOW + 120_000
        })
      );
      expect(zhipuCalls).toBe(2);
      expect(new Set(forced.deviceQuotas.map((row) => row.deviceId))).toEqual(new Set([devA.deviceId, devB.deviceId]));

      const dbDump = JSON.stringify(db.prepare("SELECT * FROM quotas").all());
      expect(dbDump).not.toContain("key-a-secret");
      expect(dbDump).not.toContain("key-b-secret");
    } finally {
      db.close();
      await alpha.remove();
      await beta.remove();
    }
  });

  it("rejects unsafe API keys, fails quota remove on KeychainUnavailable, and preserves quotas on unpair", async () => {
    const setup = await createRefreshSetup({ now: NOW });
    const secrets = new Map<string, string>();
    const secretsLayer = Secrets.memory(setup.platform.env, secrets);
    try {
      for (const badKey of ["Bearer sk-123", "-A", 'sk-"quoted"', "sk-\\slash"]) {
        const res = await runQuotaCli(
          setup,
          secretsLayer,
          ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
          badKey
        );
        expect(res.exitCode).toBe(2);
      }

      const validSet = await runQuotaCli(
        setup,
        secretsLayer,
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--region", "cn", "--json"],
        "zp-safe-key"
      );
      expect(validSet.exitCode).toBe(0);

      const failingSecrets = Layer.succeed(
        Secrets,
        Secrets.of({
          ...mapSecrets(secrets),
          delete: () => Effect.fail(new KeychainUnavailable({ message: "locked" }))
        })
      );
      const rmExit = await runQuotaCli(setup, failingSecrets, [
        "quota",
        "remove",
        "--provider",
        "zhipu",
        "--slot",
        "default",
        "--json"
      ]);
      expect(rmExit.exitCode).toBe(1);
      const dataDir = resolveDataDir(setup.platform);
      const configAfterFailedRm = await Effect.runPromise(readConfig(setup.platform, dataDir));
      expect(configAfterFailedRm.quotas?.zhipu).toHaveLength(1);

      await setup.platform.fs.writeAtomic(
        join(dataDir, "config.json"),
        JSON.stringify({ ...configAfterFailedRm, backendUrl: BASE, deviceName: "Desk" })
      );
      const deviceId = await readLedger(setup.platform, dataDir, (ledger) => Effect.succeed(ledger.meta.deviceId));
      await readLedger(setup.platform, dataDir, (ledger) =>
        ledger.replaceLocalQuotas([makeQuotaRow({ deviceId, label: "Work", observedAt: new Date(NOW).toISOString() })])
      );
      await Effect.runPromise(
        unpairFlow.pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, setup.platform),
              NodeFiles.live,
              secretsLayer,
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      const afterUnpair = await Effect.runPromise(readConfig(setup.platform, dataDir));
      expect(afterUnpair.backendUrl).toBeUndefined();
      expect(afterUnpair.quotas?.zhipu).toHaveLength(1);
      const snap = await readSnapshotFile(setup.platform, dataDir);
      expect(snap.kind).toBe("ok");
      if (snap.kind === "ok") {
        expect(snap.snapshot.quotas).toHaveLength(1);
        expect(snap.snapshot.deviceQuotas).toHaveLength(1);
      }
    } finally {
      await setup.remove();
    }
  });

  it("fails quota remove on StoreBinaryMissing and preserves config.json", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    try {
      const setRes = await runQuotaCli(
        setup,
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
        "zp-valid-key"
      );
      expect(setRes.exitCode).toBe(0);

      const missingStore = Layer.succeed(
        Secrets,
        Secrets.of({
          ...mapSecrets(secrets),
          delete: () => Effect.fail(new StoreBinaryMissing({ command: "/missing/security", message: "missing" }))
        })
      );
      const rmRes = await runQuotaCli(setup, missingStore, [
        "quota",
        "remove",
        "--provider",
        "zhipu",
        "--slot",
        "default",
        "--json"
      ]);
      expect(rmRes.exitCode).toBe(1);
      const cfg = await Effect.runPromise(readConfig(setup.platform, setup.dataDir));
      expect(cfg.quotas?.zhipu).toHaveLength(1);
    } finally {
      await setup.remove();
    }
  });

  it("invalidates cached row on quota set and rolls back secret when config write fails", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const secretId = quotaSecretId(deviceId, "zhipu", "default");
      secrets.set(secretId, "old-key");
      await readLedger(setup.platform, setup.dataDir, (l) =>
        l.replaceLocalQuotas([makeQuotaRow({ deviceId, observedAt: new Date(NOW - 60_000).toISOString() })])
      );
      const setOk = await runQuotaCli(
        setup,
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
        "new-key"
      );
      expect(setOk.exitCode).toBe(0);
      expect(secrets.get(secretId)).toBe("new-key");
      const cached = await readLedger(setup.platform, setup.dataDir, (l) => l.readLocalQuotas());
      expect(cached).toHaveLength(0);

      const failedSet = await runQuotaCli(
        { ...setup, platform: failingConfigWritePlatform(setup) },
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
        "broken-write-key"
      );
      expect(failedSet.exitCode).toBe(1);
      expect(secrets.get(secretId)).toBe("new-key");
    } finally {
      await setup.remove();
    }
  });

  it("rejects the 25th API quota slot across zhipu and deepseek", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    const zhipuSlots = Array.from({ length: MAX_API_QUOTA_SLOTS }, (_, i) => ({
      slot: `s${i}`,
      region: "cn" as const
    }));
    try {
      await writeFile(join(setup.dataDir, "config.json"), JSON.stringify({ quotas: { zhipu: zhipuSlots } }));
      const res = await runQuotaCli(
        setup,
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "deepseek", "--slot", "overflow", "--json"],
        "ds-overflow-key"
      );
      expect(res.exitCode).toBe(2);
      expect(secrets.size).toBe(0);
    } finally {
      await setup.remove();
    }
  });

  it("maps out-of-range Zhipu nextResetTime to invalid_response without throwing and writes snapshot", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      secrets.set(quotaSecretId(deviceId, "zhipu", "default"), "zp-key");
      await writeFile(
        join(setup.dataDir, "config.json"),
        JSON.stringify({
          quotas: { codex: { enabled: false }, agy: { enabled: false }, zhipu: [{ slot: "default", region: "cn" }] }
        })
      );
      await Effect.runPromise(
        runRefreshFlow().pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, { ...setup.platform, fetch: makeZhipuFetch(1e16) }),
              NodeFiles.live,
              Secrets.memory(setup.platform.env, secrets),
              Backend.layer(async () => new Response("", { status: 404 })),
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      const snap = await readSnapshotFile(setup.platform, setup.dataDir);
      expect(snap.kind).toBe("ok");
      if (snap.kind === "ok") {
        expect(snap.snapshot.quotas?.[0]?.status).toBe("error");
        expect(snap.snapshot.quotas?.[0]?.errorCode).toBe("invalid_response");
      }
    } finally {
      await setup.remove();
    }
  });

  it("does not let older Codex log fallback without accountId overwrite a newer acct:* row", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    try {
      const codexDir = join(setup.home, ".codex", "sessions", "2026", "10", "26");
      await mkdir(codexDir, { recursive: true });
      await writeFile(
        join(codexDir, "rollout-1.jsonl"),
        `${JSON.stringify({
          timestamp: new Date(NOW - 3_600_000).toISOString(),
          type: "event_msg",
          payload: {
            type: "token_count",
            rate_limits: {
              primary: { used_percent: 40, window_minutes: 300, resets_at: Math.floor((NOW + 3_600_000) / 1000) }
            }
          }
        })}\n`
      );
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const newerRow = makeQuotaRow({
        deviceId,
        provider: "codex",
        accountKey: "acct:0123456789abcdef",
        observedAt: new Date(NOW - 60_000).toISOString(),
        windows: [
          {
            id: "5h",
            label: "5h",
            windowSeconds: 18_000,
            remainingPercent: 80,
            usedPercent: 20,
            resetsAt: new Date(NOW + 10_000_000).toISOString()
          }
        ]
      });
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.setQuotaSalt(SALT);
          yield* ledger.replaceLocalQuotas([newerRow]);
          const result = yield* refreshQuotas({
            platform: { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
            secrets: noopSecrets,
            ledger,
            config: { codex: { enabled: true }, agy: { enabled: false } },
            scannedAgents: new Set(["codex"]),
            force: true,
            nowMs: NOW
          });
          expect(result.localQuotas).toHaveLength(1);
          expect(result.localQuotas[0]?.accountKey).toBe("acct:0123456789abcdef");
          expect(result.localQuotas[0]?.windows[0]?.remainingPercent).toBe(80);
        })
      );
    } finally {
      await setup.remove();
    }
  });

  it("performs one-shot quotaSalt upgrade without probe loops and prunes superseded OAuth rows on idle refresh", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const stale = makeQuotaRow({
        deviceId,
        provider: "codex",
        accountKey: "acct:1111111111111111",
        observedAt: new Date(NOW - SUPERSEDED_OAUTH_TTL_MS - 60_000).toISOString()
      });
      const active = makeQuotaRow({
        deviceId,
        provider: "codex",
        accountKey: "acct:2222222222222222",
        observedAt: new Date(NOW - 60_000).toISOString()
      });
      const agySlot = makeQuotaRow({
        deviceId,
        provider: "agy",
        accountKey: "slot:default",
        observedAt: new Date(NOW - 60_000).toISOString()
      });
      let fetchCalls = 0;
      const countingFetch = async () => {
        fetchCalls += 1;
        return { status: 404, headers: {}, body: "{}" };
      };
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.replaceLocalQuotas([stale, active, agySlot]);
          yield* ledger.setQuotaSalt(SALT);
          // Slot placeholder dropped on null -> SALT transition, while acct rows stay until idle pruning runs.
          const afterSalt = yield* ledger.readLocalQuotas();
          expect(afterSalt.some((r) => r.provider === "agy")).toBe(false);
          // Repeating setQuotaSalt with same salt is a no-op and preserves a newly saved slot:default row.
          yield* ledger.replaceLocalQuotas([stale, active, agySlot]);
          yield* ledger.setQuotaSalt(SALT);
          expect((yield* ledger.readLocalQuotas()).some((r) => r.provider === "agy")).toBe(true);

          const idle = yield* refreshQuotas({
            platform: { ...setup.platform, fetch: countingFetch },
            secrets: noopSecrets,
            ledger,
            config: { codex: { enabled: true }, agy: { enabled: true } },
            scannedAgents: new Set(),
            force: false,
            nowMs: NOW
          });
          expect(fetchCalls).toBe(0);
          expect(idle.localQuotas.some((r) => r.accountKey === "acct:1111111111111111")).toBe(false);
          expect(idle.localQuotas.some((r) => r.accountKey === "acct:2222222222222222")).toBe(true);
          expect(idle.localQuotas.some((r) => r.provider === "agy")).toBe(true);
        })
      );
    } finally {
      await setup.remove();
    }
  });

  it("drops revoked device quotas when pullQuotas returns 500 and surfaces pushQuotas 500 as sync failed", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const otherId = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3";
    const secrets = new Map<string, string>();
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      secrets.set(deviceId, "tok-123");
      await writeFile(join(setup.dataDir, "config.json"), JSON.stringify({ backendUrl: BASE, deviceName: "A" }));
      await chmod(join(setup.dataDir, "config.json"), 0o600);

      // Case 1: pullQuotas fails with 500, but listDevices marks otherId revoked -> stored remote row pruned.
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.replaceRemoteQuotas([makeQuotaRow({ deviceId: otherId })]);
          const backendLayer = Backend.layer(async (request) => {
            const { pathname } = new URL(request.url);
            if (pathname === "/v1/buckets") {
              return Response.json({ buckets: [], next: null });
            }
            if (pathname === "/v1/devices") {
              return Response.json({
                devices: [
                  { id: deviceId, name: "A", lastPushAt: null, revoked: false },
                  { id: otherId, name: "B", lastPushAt: null, revoked: true }
                ]
              });
            }
            return new Response("boom", { status: 500 });
          });
          const backend = yield* Backend.pipe(Effect.provide(backendLayer));
          const report = yield* synchronize({
            platform: setup.platform,
            dataDir: setup.dataDir,
            secrets: mapSecrets(secrets),
            backend,
            ledger
          });
          expect(report.state).toBe("failed");
          expect(yield* ledger.readRemoteQuotas()).toHaveLength(0);
        })
      );

      // Case 2: pushQuotas fails with 500 -> synchronize surfaces sync.state === "failed".
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.replaceLocalQuotas([makeQuotaRow({ deviceId })]);
          const backendLayer = Backend.layer(async (request) => {
            const { pathname } = new URL(request.url);
            if (pathname === "/v1/buckets") {
              return Response.json({ buckets: [], next: null });
            }
            if (pathname === "/v1/devices") {
              return Response.json({ devices: [{ id: deviceId, name: "A", lastPushAt: null, revoked: false }] });
            }
            if (pathname === "/v1/quotas") {
              return Response.json({ quotaSalt: SALT, quotas: [] });
            }
            if (request.method === "PUT" && pathname.endsWith("/quotas")) {
              return new Response("push boom", { status: 500 });
            }
            return new Response("", { status: 404 });
          });
          const backend = yield* Backend.pipe(Effect.provide(backendLayer));
          const report = yield* synchronize({
            platform: setup.platform,
            dataDir: setup.dataDir,
            secrets: mapSecrets(secrets),
            backend,
            ledger
          });
          expect(report.state).toBe("failed");
          expect(report.message).toContain("HTTP 500");
        })
      );
    } finally {
      await setup.remove();
    }
  });

  it("compares quota rows canonically so idle refreshes skip redundant PUTs", async () => {
    const dev = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f";
    const zhipuA: DeviceQuota = makeQuotaRow({
      deviceId: dev,
      provider: "zhipu",
      accountKey: "slot:default",
      observedAt: new Date(NOW).toISOString(),
      windows: [
        {
          id: "5h",
          label: "5h",
          windowSeconds: 18_000,
          remainingPercent: 80,
          usedPercent: 20,
          resetsAt: new Date(NOW + 3_600_000).toISOString()
        }
      ]
    });
    const deepseek: DeviceQuota = makeQuotaRow({
      deviceId: dev,
      provider: "deepseek",
      accountKey: "slot:default",
      observedAt: new Date(NOW).toISOString(),
      windows: [],
      balances: [{ id: "cny", unit: "CNY", available: true, unlimited: false, remaining: 50 }]
    });
    // Reordered window object keys (matching map.ts vs zod schema order) must still compare equal.
    const zhipuReordered: DeviceQuota = {
      ...zhipuA,
      windows: [
        {
          id: "5h",
          label: "5h",
          group: undefined,
          resetsAt: new Date(NOW + 3_600_000).toISOString(),
          windowSeconds: 18_000,
          remainingPercent: 80,
          usedPercent: 20
        }
      ]
    };
    expect(sameQuotaRows([zhipuA, deepseek], [deepseek, zhipuReordered])).toBe(true);

    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    let putCalls = 0;
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      secrets.set(deviceId, "tok-idle");
      await writeFile(
        join(setup.dataDir, "config.json"),
        JSON.stringify({
          backendUrl: BASE,
          deviceName: "Idle",
          quotas: {
            codex: { enabled: false },
            agy: { enabled: false },
            zhipu: [{ slot: "default", region: "cn" }],
            deepseek: [{ slot: "default" }]
          }
        })
      );
      await readLedger(setup.platform, setup.dataDir, (l) =>
        l.replaceLocalQuotas([
          { ...zhipuA, deviceId },
          { ...deepseek, deviceId }
        ])
      );
      await Effect.runPromise(
        runRefreshFlow().pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, setup.platform),
              NodeFiles.live,
              Secrets.memory(setup.platform.env, secrets),
              Backend.layer(async (request) => {
                const { pathname } = new URL(request.url);
                if (request.method === "PUT" && pathname.endsWith("/quotas")) {
                  putCalls += 1;
                }
                if (pathname === "/v1/buckets") {
                  return Response.json({ buckets: [], next: null });
                }
                if (pathname === "/v1/devices") {
                  return Response.json({ devices: [{ id: deviceId, name: "Idle", lastPushAt: null, revoked: false }] });
                }
                if (pathname === "/v1/quotas") {
                  return Response.json({
                    quotaSalt: SALT,
                    quotas: [
                      { ...deepseek, deviceId },
                      { ...zhipuReordered, deviceId }
                    ]
                  });
                }
                return new Response("", { status: 404 });
              }),
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      expect(putCalls).toBe(0);
    } finally {
      await setup.remove();
    }
  });

  it("isolates API keys per SNORLAX_HOME across set, read, and uninstall", async () => {
    const setupA = withSetupHome(await createRefreshSetup({ now: NOW }));
    const setupB = withSetupHome(await createRefreshSetup({ now: NOW }));
    const sharedSecrets = new Map<string, string>();
    try {
      const layerA = Secrets.memory(setupA.platform.env, sharedSecrets);
      const layerB = Secrets.memory(setupB.platform.env, sharedSecrets);
      expect(
        (
          await runQuotaCli(
            setupA,
            layerA,
            ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
            "key-for-a"
          )
        ).exitCode
      ).toBe(0);
      expect(
        (
          await runQuotaCli(
            setupB,
            layerB,
            ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
            "key-for-b"
          )
        ).exitCode
      ).toBe(0);
      const idA = await readLedger(setupA.platform, setupA.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const idB = await readLedger(setupB.platform, setupB.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      expect(sharedSecrets.get(quotaSecretId(idA, "zhipu", "default"))).toBe("key-for-a");
      expect(sharedSecrets.get(quotaSecretId(idB, "zhipu", "default"))).toBe("key-for-b");

      await Effect.runPromise(
        uninstallFlow({ deleteData: true }).pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, setupA.platform),
              NodeFiles.live,
              layerA,
              Layer.succeed(Scheduler, {
                kind: "launchd",
                install: () => Effect.succeed(""),
                uninstall: (_input, check) => check,
                inspect: Effect.succeed({
                  kind: "inspected" as const,
                  cliJob: undefined,
                  loaded: { from: "nothing" as const }
                })
              })
            )
          )
        )
      );
      expect(sharedSecrets.has(quotaSecretId(idA, "zhipu", "default"))).toBe(false);
      expect(sharedSecrets.get(quotaSecretId(idB, "zhipu", "default"))).toBe("key-for-b");
    } finally {
      await setupA.remove();
      await setupB.remove();
    }
  });

  it("ignores env overrides during quota set rollback and restores deleted secret on quota remove write failure", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    const envWithOverride = { ...setup.platform.env, SNORLAX_QUOTA_DEEPSEEK_KEY: "env-override-key" };
    try {
      const failingWrite = failingConfigWritePlatform(setup, envWithOverride);
      const failedSet = await runQuotaCli(
        { ...setup, platform: failingWrite },
        Secrets.memory(envWithOverride, secrets),
        ["quota", "set", "--provider", "deepseek", "--slot", "default", "--json"],
        "new-ds-key"
      );
      expect(failedSet.exitCode).toBe(1);
      // Keychain had no prior stored secret, so rollback must delete (not write env-override-key).
      expect(secrets.size).toBe(0);

      // Now set a real stored secret, then make config.json write fail during quota remove -> restored.
      const okSet = await runQuotaCli(
        setup,
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "deepseek", "--slot", "default", "--json"],
        "stored-ds-key"
      );
      expect(okSet.exitCode).toBe(0);
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const secretId = quotaSecretId(deviceId, "deepseek", "default");
      expect(secrets.get(secretId)).toBe("stored-ds-key");

      const failedRm = await runQuotaCli(
        { ...setup, platform: failingWrite },
        Secrets.memory(envWithOverride, secrets),
        ["quota", "remove", "--provider", "deepseek", "--slot", "default", "--json"]
      );
      expect(failedRm.exitCode).toBe(1);
      expect(secrets.get(secretId)).toBe("stored-ds-key");
    } finally {
      await setup.remove();
    }
  });

  it("preserves recent acct:* row alongside unattributed Codex log fallback and invalid-timestamp readings", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    try {
      const codexDir = join(setup.home, ".codex", "sessions", "2026", "10", "26");
      await mkdir(codexDir, { recursive: true });
      await writeFile(
        join(codexDir, "rollout-newer.jsonl"),
        `${JSON.stringify({
          timestamp: new Date(NOW - 30_000).toISOString(),
          type: "event_msg",
          payload: {
            type: "token_count",
            rate_limits: {
              primary: { used_percent: 55, window_minutes: 300, resets_at: Math.floor((NOW + 3_600_000) / 1000) }
            }
          }
        })}\n`
      );
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const recentAcct = makeQuotaRow({
        deviceId,
        provider: "codex",
        accountKey: "acct:0123456789abcdef",
        observedAt: new Date(NOW - 120_000).toISOString()
      });
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.setQuotaSalt(SALT);
          yield* ledger.replaceLocalQuotas([recentAcct]);
          const result = yield* refreshQuotas({
            platform: { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
            secrets: noopSecrets,
            ledger,
            config: { codex: { enabled: true }, agy: { enabled: false } },
            scannedAgents: new Set(["codex"]),
            force: true,
            nowMs: NOW
          });
          expect(result.localQuotas.some((r) => r.accountKey === "acct:0123456789abcdef")).toBe(true);
          expect(result.localQuotas.some((r) => r.accountKey === "slot:default")).toBe(true);
        })
      );

      // An out-of-range reset timestamp on an unattributed reading must preserve the existing acct:* key.
      await writeFile(
        join(codexDir, "rollout-newer.jsonl"),
        `${JSON.stringify({
          timestamp: new Date(NOW - 10_000).toISOString(),
          type: "event_msg",
          payload: {
            type: "token_count",
            rate_limits: { primary: { used_percent: 55, window_minutes: 300, resets_at: 1e14 } }
          }
        })}\n`
      );
      const probed = await Effect.runPromise(
        probeOneTarget(
          { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
          noopSecrets,
          deviceId,
          SALT,
          { provider: "codex", kind: "oauth", slot: "default", region: undefined, label: null },
          recentAcct,
          NOW
        )
      );
      expect(probed).toBeUndefined();
    } finally {
      await setup.remove();
    }
  });

  it("augments minimal PATH to find /opt/homebrew/bin/agy when SNORLAX_STRICT_PATH is unset", async () => {
    const memory = createMemoryPlatform({
      home: "/fake-home",
      os: "darwin",
      env: { PATH: "/usr/bin:/bin" },
      now: () => NOW
    });
    await memory.fs.writeAtomic("/opt/homebrew/bin/agy", "#!/bin/sh\n");
    const ran: string[] = [];
    const platform = memoryKitPlatform(memory, async (command) => {
      ran.push(command);
      return {
        code: 0,
        signal: null,
        stdout: JSON.stringify({ groups: [] }),
        stderr: "",
        timedOut: false,
        truncated: false
      };
    });
    const row = await Effect.runPromise(
      probeOneTarget(
        platform,
        noopSecrets,
        "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
        SALT,
        { provider: "agy", kind: "oauth", slot: "default", region: undefined, label: null },
        undefined,
        NOW
      )
    );
    expect(ran).toEqual(["/opt/homebrew/bin/agy"]);
    expect(row?.provider).toBe("agy");
    expect(row?.status).toBe("ok");
  });

  it("preserves concurrent config.quotas in pair, surfaces pullQuotas 401 as revoked, rejects future skew, and validates action before --provider", async () => {
    const db = new DatabaseSync(":memory:");
    applyWorkerMigrations(db);
    const app = createApp({ db: createSqliteD1(db), adminToken: ADMIN, now: () => NOW });
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    try {
      const bogus = await runQuotaCli(setup, Secrets.memory(setup.platform.env, secrets), ["quota", "bogus", "--json"]);
      expect(bogus.exitCode).toBe(2);
      const bogusBody = z.parse(z.object({ error: z.object({ message: z.string() }) }), JSON.parse(bogus.stdout));
      expect(bogusBody.error.message).toContain('unknown quota action "bogus"');

      expect(
        shouldProbeQuotaTarget({
          provider: "zhipu",
          force: false,
          nowMs: NOW,
          existingLocal: makeQuotaRow({
            deviceId: "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f",
            observedAt: new Date(NOW - 3_600_000).toISOString()
          }),
          remoteWinner: makeQuotaRow({
            deviceId: "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3",
            observedAt: new Date(NOW + 48 * 3_600_000).toISOString()
          }),
          scannedAgents: new Set(["claude-code"])
        })
      ).toBe(true);

      let injected = false;
      const concurrentBackend = Backend.layer(async (request) => {
        const res = await app.fetch(request);
        if (!injected && request.method === "POST" && new URL(request.url).pathname === "/v1/devices") {
          injected = true;
          await writeFile(
            join(setup.dataDir, "config.json"),
            JSON.stringify({ quotas: { deepseek: [{ slot: "default", label: "Race" }] } })
          );
          const body = z.parse(httpDeviceRegisterResponseSchema, await res.clone().json());
          expect(body.deviceToken.length).toBeGreaterThan(0);
        }
        return res;
      });
      await Effect.runPromise(
        pairFlow({ url: BASE, name: "Desk" }).pipe(
          Effect.provide(
            Layer.mergeAll(
              Layer.succeed(SnorlaxPlatform, setup.platform),
              NodeFiles.live,
              Secrets.memory(setup.platform.env, secrets),
              concurrentBackend,
              Layer.succeed(PairStdin, { text: Effect.succeed(`${ADMIN}\n`) }),
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      const pairedConfig = await Effect.runPromise(readConfig(setup.platform, resolveDataDir(setup.platform)));
      expect(pairedConfig.backendUrl).toBe(BASE);
      expect(pairedConfig.quotas?.deepseek).toEqual([{ slot: "default", label: "Race" }]);

      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          const backendLayer = Backend.layer(async (request) => {
            const { pathname } = new URL(request.url);
            if (pathname === "/v1/buckets") {
              return Response.json({ buckets: [], next: null });
            }
            if (pathname === "/v1/devices") {
              return Response.json({ devices: [{ id: deviceId, name: "Desk", lastPushAt: null, revoked: false }] });
            }
            return new Response(JSON.stringify({ error: { code: "unauthorized", message: "revoked" } }), {
              status: 401,
              headers: { "content-type": "application/json" }
            });
          });
          const backend = yield* Backend.pipe(Effect.provide(backendLayer));
          const report = yield* synchronize({
            platform: setup.platform,
            dataDir: setup.dataDir,
            secrets: mapSecrets(secrets),
            backend,
            ledger
          });
          expect(report.state).toBe("revoked");
        })
      );
    } finally {
      db.close();
      await setup.remove();
    }
  });
});
