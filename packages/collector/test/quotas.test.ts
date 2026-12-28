import { mkdir, writeFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { join } from "node:path";

import { createMemoryPlatform } from "@rivus/agent-kit/testing";
import {
  httpDeviceRegisterResponseSchema,
  httpQuotasPullResponseSchema,
  quotaCommandResultSchema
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
import { runRefreshFlow } from "../src/commands/refresh/flow.ts";
import { uninstallFlow } from "../src/commands/uninstall/flow.ts";
import { unpairFlow } from "../src/commands/unpair/flow.ts";
import { SUPERSEDED_OAUTH_TTL_MS } from "../src/core/quotas/quotas.ts";
import { MAX_API_QUOTA_SLOTS, readConfig } from "../src/modules/config/config.ts";
import { resolveDataDir } from "../src/modules/data-dir/data-dir.ts";
import { NodeFiles, SnorlaxPlatform } from "../src/modules/platform/platform.ts";
import { readSnapshotFile } from "../src/modules/snapshot-file/snapshot-file.ts";
import { CliStdin } from "../src/modules/stdin/stdin.ts";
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
  it("stores API keys via stdin, enforces limits and action/delete errors, and preserves local quotas on unpair", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    const secretsLayer = Secrets.memory(setup.platform.env, secrets);
    const secretKey = "zp-secret-canary-do-not-leak";
    try {
      const bogus = await runQuotaCli(setup, secretsLayer, ["quota", "bogus", "--json"]);
      expect(bogus.exitCode).toBe(2);
      const bogusBody = z.parse(z.object({ error: z.object({ message: z.string() }) }), JSON.parse(bogus.stdout));
      expect(bogusBody.error.message).toContain('unknown quota action "bogus"');

      for (const badKey of ["Bearer sk-123", "-A", 'sk-"quoted"', "sk-\\slash"]) {
        const res = await runQuotaCli(
          setup,
          secretsLayer,
          ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
          badKey
        );
        expect(res.exitCode).toBe(2);
      }

      const zhipuSlots = Array.from({ length: MAX_API_QUOTA_SLOTS }, (_, i) => ({
        slot: `s${i}`,
        region: "cn" as const
      }));
      await writeFile(join(setup.dataDir, "config.json"), JSON.stringify({ quotas: { zhipu: zhipuSlots } }));
      const overflow = await runQuotaCli(
        setup,
        secretsLayer,
        ["quota", "set", "--provider", "deepseek", "--slot", "overflow", "--json"],
        "ds-overflow-key"
      );
      expect(overflow.exitCode).toBe(2);
      expect(secrets.size).toBe(0);
      await writeFile(join(setup.dataDir, "config.json"), JSON.stringify({}));

      const setRes = await runQuotaCli(
        setup,
        secretsLayer,
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--region", "cn", "--label", "Work", "--json"],
        `${secretKey}\n`
      );
      expect(setRes.exitCode).toBe(0);
      expect(setRes.stdout).not.toContain(secretKey);
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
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
      const configValue = await Effect.runPromise(readConfig(setup.platform, setup.dataDir));
      expect(JSON.stringify(configValue)).not.toContain(secretKey);

      const disableRes = await runQuotaCli(setup, secretsLayer, ["quota", "disable", "--provider", "codex", "--json"]);
      expect(disableRes.exitCode).toBe(0);
      expect(
        z.parse(quotaCommandResultSchema, JSON.parse(disableRes.stdout)).targets.find((t) => t.provider === "codex")
          ?.enabled
      ).toBe(false);

      const failingDelete = Layer.succeed(
        Secrets,
        Secrets.of({
          ...mapSecrets(secrets),
          delete: () => Effect.fail(new KeychainUnavailable({ message: "locked" }))
        })
      );
      expect(
        (
          await runQuotaCli(setup, failingDelete, [
            "quota",
            "remove",
            "--provider",
            "zhipu",
            "--slot",
            "default",
            "--json"
          ])
        ).exitCode
      ).toBe(1);
      expect((await Effect.runPromise(readConfig(setup.platform, setup.dataDir))).quotas?.zhipu).toHaveLength(1);

      const missingStore = Layer.succeed(
        Secrets,
        Secrets.of({
          ...mapSecrets(secrets),
          delete: () => Effect.fail(new StoreBinaryMissing({ command: "/missing/security", message: "missing" }))
        })
      );
      expect(
        (
          await runQuotaCli(setup, missingStore, [
            "quota",
            "remove",
            "--provider",
            "zhipu",
            "--slot",
            "default",
            "--json"
          ])
        ).exitCode
      ).toBe(1);
      expect((await Effect.runPromise(readConfig(setup.platform, setup.dataDir))).quotas?.zhipu).toHaveLength(1);

      await setup.platform.fs.writeAtomic(
        join(setup.dataDir, "config.json"),
        JSON.stringify({
          ...(await Effect.runPromise(readConfig(setup.platform, setup.dataDir))),
          backendUrl: BASE,
          deviceName: "Desk"
        })
      );
      const otherId = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3";
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.replaceLocalQuotas([
            makeQuotaRow({ deviceId, label: "Work", observedAt: new Date(NOW).toISOString() })
          ]);
          yield* ledger.replaceRemoteQuotas([
            makeQuotaRow({ deviceId: otherId, label: "Other", observedAt: new Date(NOW).toISOString() })
          ]);
        })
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
      const afterUnpair = await Effect.runPromise(readConfig(setup.platform, setup.dataDir));
      expect(afterUnpair.backendUrl).toBeUndefined();
      expect(afterUnpair.quotas?.zhipu).toHaveLength(1);
      const snap = await readSnapshotFile(setup.platform, setup.dataDir);
      expect(snap.kind).toBe("ok");
      if (snap.kind === "ok") {
        expect(snap.snapshot.quotas?.map((q) => q.deviceId)).toEqual([deviceId]);
      }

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

  it("syncs sanitized quotas across two devices, skips idle probes/PUTs, and writes snapshot without leaking keys", async () => {
    const db = new DatabaseSync(":memory:");
    applyWorkerMigrations(db);
    const app = createApp({ db: createSqliteD1(db), adminToken: ADMIN, now: () => NOW });
    let quotaPuts = 0;
    const fetchImpl = (request: Request) => {
      if (request.method === "PUT" && new URL(request.url).pathname.endsWith("/quotas")) {
        quotaPuts += 1;
      }
      return Promise.resolve(app.fetch(request));
    };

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

      const runAlphaRefresh = () =>
        Effect.runPromise(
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

      await runAlphaRefresh();
      expect(zhipuCalls).toBe(1);
      expect(quotaPuts).toBe(1);

      // A second idle refresh skips both upstream probing and redundant PUT /v1/devices/:id/quotas.
      await runAlphaRefresh();
      expect(zhipuCalls).toBe(1);
      expect(quotaPuts).toBe(1);

      const snapA = await readSnapshotFile(alpha.platform, alpha.dataDir);
      expect(snapA.kind).toBe("ok");
      if (snapA.kind === "ok") {
        const serialized = JSON.stringify(snapA.snapshot);
        expect(serialized).not.toContain("key-a-secret");
        expect(serialized).not.toContain("@");
        expect(snapA.snapshot.quotas).toHaveLength(1);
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

      // Force (--quota) overrides suppression; both devices keep their shared slot:default rows.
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
      expect(new Set(forced.quotas.map((row) => row.deviceId))).toEqual(new Set([devA.deviceId, devB.deviceId]));

      const dbDump = JSON.stringify(db.prepare("SELECT * FROM quotas").all());
      expect(dbDump).not.toContain("key-a-secret");
      expect(dbDump).not.toContain("key-b-secret");
    } finally {
      db.close();
      await alpha.remove();
      await beta.remove();
    }
  });

  it("invalidates cached row on quota set and rolls back secrets when config writes fail", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    const failingWrite = failingConfigWritePlatform(setup);
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const dsSecretId = quotaSecretId(deviceId, "deepseek", "default");
      const zhipuSecretId = quotaSecretId(deviceId, "zhipu", "default");

      // No prior stored secret: failed config write deletes the newly stored key.
      const failedInitialSet = await runQuotaCli(
        { ...setup, platform: failingWrite },
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "deepseek", "--slot", "default", "--json"],
        "ephemeral-ds-key"
      );
      expect(failedInitialSet.exitCode).toBe(1);
      expect(secrets.has(dsSecretId)).toBe(false);

      // Existing cached row is invalidated on quota set, and rollback restores prior secret on write failure.
      secrets.set(zhipuSecretId, "old-key");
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
      expect(secrets.get(zhipuSecretId)).toBe("new-key");
      expect(await readLedger(setup.platform, setup.dataDir, (l) => l.readQuotas())).toHaveLength(0);

      const failedOverwrite = await runQuotaCli(
        { ...setup, platform: failingWrite },
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "set", "--provider", "zhipu", "--slot", "default", "--json"],
        "broken-write-key"
      );
      expect(failedOverwrite.exitCode).toBe(1);
      expect(secrets.get(zhipuSecretId)).toBe("new-key");

      const failedRemove = await runQuotaCli(
        { ...setup, platform: failingWrite },
        Secrets.memory(setup.platform.env, secrets),
        ["quota", "remove", "--provider", "zhipu", "--slot", "default", "--json"]
      );
      expect(failedRemove.exitCode).toBe(1);
      expect(secrets.get(zhipuSecretId)).toBe("new-key");
    } finally {
      await setup.remove();
    }
  });

  it("handles older, newer unattributed, and invalid-timestamp Codex log fallback without overwriting acct:* rows", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const writeRollout = async (name: string, timestampMs: number, resetsAt: number, usedPercent: number) => {
      const codexDir = join(setup.home, ".codex", "sessions", "2026", "10", "26");
      await mkdir(codexDir, { recursive: true });
      await writeFile(
        join(codexDir, name),
        `${JSON.stringify({
          timestamp: new Date(timestampMs).toISOString(),
          type: "event_msg",
          payload: {
            type: "token_count",
            rate_limits: { primary: { used_percent: usedPercent, window_minutes: 300, resets_at: resetsAt } }
          }
        })}\n`
      );
    };
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      const acctRow = makeQuotaRow({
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

      // 1. Older unattributed log must not overwrite a newer acct:* row.
      await writeRollout("rollout-1.jsonl", NOW - 3_600_000, Math.floor((NOW + 3_600_000) / 1000), 40);
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          yield* ledger.setQuotaSalt(SALT);
          yield* ledger.replaceLocalQuotas([acctRow]);
          const result = yield* refreshQuotas({
            platform: { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
            secrets: noopSecrets,
            ledger,
            config: { codex: { enabled: true }, agy: { enabled: false } },
            scannedAgents: new Set(["codex"]),
            force: true,
            nowMs: NOW
          });
          expect(result.quotas).toHaveLength(1);
          expect(result.quotas[0]?.accountKey).toBe("acct:0123456789abcdef");
          expect(result.quotas[0]?.windows[0]?.remainingPercent).toBe(80);
        })
      );

      // 2. Newer unattributed log is stored as slot:default alongside the recent acct:* row.
      await writeRollout("rollout-1.jsonl", NOW - 30_000, Math.floor((NOW + 3_600_000) / 1000), 55);
      await readLedger(setup.platform, setup.dataDir, (ledger) =>
        Effect.gen(function* () {
          const result = yield* refreshQuotas({
            platform: { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
            secrets: noopSecrets,
            ledger,
            config: { codex: { enabled: true }, agy: { enabled: false } },
            scannedAgents: new Set(["codex"]),
            force: true,
            nowMs: NOW
          });
          expect(result.quotas.some((r) => r.accountKey === "acct:0123456789abcdef")).toBe(true);
          expect(result.quotas.some((r) => r.accountKey === "slot:default")).toBe(true);
        })
      );

      // 3. Out-of-range reset timestamp on an unattributed reading must preserve the existing acct:* key.
      await writeRollout("rollout-1.jsonl", NOW - 10_000, 1e14, 55);
      const probed = await Effect.runPromise(
        probeOneTarget(
          { ...setup.platform, fetch: async () => ({ status: 401, headers: {}, body: "{}" }) },
          noopSecrets,
          deviceId,
          SALT,
          { provider: "codex", kind: "oauth", slot: "default", region: undefined, label: null },
          acctRow,
          NOW
        )
      );
      expect(probed).toBeUndefined();
    } finally {
      await setup.remove();
    }
  });

  it("performs one-shot quotaSalt upgrade without touching remote rows or looping probes, and prunes superseded OAuth rows", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const otherId = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3";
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
      const remoteAgySlot = makeQuotaRow({
        deviceId: otherId,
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
          yield* ledger.replaceRemoteQuotas([remoteAgySlot]);
          yield* ledger.setQuotaSalt(SALT);
          // Local slot placeholder drops on null -> SALT transition, while remote rows stay untouched.
          const afterSalt = yield* ledger.readQuotas();
          expect(afterSalt.some((r) => r.deviceId === deviceId && r.provider === "agy")).toBe(false);
          expect(afterSalt.some((r) => r.deviceId === otherId && r.provider === "agy")).toBe(true);

          // Repeating setQuotaSalt with same salt is a no-op and preserves a newly saved local slot:default row.
          yield* ledger.replaceLocalQuotas([stale, active, agySlot]);
          yield* ledger.setQuotaSalt(SALT);
          expect((yield* ledger.readQuotas()).some((r) => r.deviceId === deviceId && r.provider === "agy")).toBe(true);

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
          expect(idle.quotas.some((r) => r.accountKey === "acct:1111111111111111")).toBe(false);
          expect(idle.quotas.some((r) => r.accountKey === "acct:2222222222222222")).toBe(true);
          expect(idle.quotas.some((r) => r.deviceId === deviceId && r.provider === "agy")).toBe(true);
        })
      );
    } finally {
      await setup.remove();
    }
  });

  it("drops revoked device quotas on pullQuotas 500, reports pushQuotas 500 as failed, and pullQuotas 401 as revoked", async () => {
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const otherId = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3";
    const secrets = new Map<string, string>();
    try {
      const deviceId = await readLedger(setup.platform, setup.dataDir, (l) => Effect.succeed(l.meta.deviceId));
      secrets.set(deviceId, "tok-123");
      await writeFile(join(setup.dataDir, "config.json"), JSON.stringify({ backendUrl: BASE, deviceName: "A" }));

      const runSyncWith = (handler: (request: Request) => Promise<Response>) =>
        readLedger(setup.platform, setup.dataDir, (ledger) =>
          Effect.gen(function* () {
            const backend = yield* Backend.pipe(Effect.provide(Backend.layer(handler)));
            const report = yield* synchronize({
              platform: setup.platform,
              dataDir: setup.dataDir,
              secrets: mapSecrets(secrets),
              backend,
              ledger
            });
            return { report, quotas: yield* ledger.readQuotas() };
          })
        );

      // Case 1: pullQuotas fails with 500, listDevices marks otherId revoked -> stored remote row pruned.
      await readLedger(setup.platform, setup.dataDir, (l) =>
        l.replaceRemoteQuotas([makeQuotaRow({ deviceId: otherId })])
      );
      const pull500 = await runSyncWith(async (request) => {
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
      expect(pull500.report.state).toBe("failed");
      expect(pull500.quotas).toHaveLength(0);

      // Case 2: pushQuotas fails with 500 -> synchronize surfaces sync.state === "failed".
      await readLedger(setup.platform, setup.dataDir, (l) => l.replaceLocalQuotas([makeQuotaRow({ deviceId })]));
      const push500 = await runSyncWith(async (request) => {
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
      expect(push500.report.state).toBe("failed");
      expect(push500.report.message).toContain("HTTP 500");

      // Case 3: pullQuotas returns 401 -> synchronize surfaces sync.state === "revoked".
      const pull401 = await runSyncWith(async (request) => {
        const { pathname } = new URL(request.url);
        if (pathname === "/v1/buckets") {
          return Response.json({ buckets: [], next: null });
        }
        if (pathname === "/v1/devices") {
          return Response.json({ devices: [{ id: deviceId, name: "A", lastPushAt: null, revoked: false }] });
        }
        return new Response(JSON.stringify({ error: { code: "unauthorized", message: "revoked" } }), {
          status: 401,
          headers: { "content-type": "application/json" }
        });
      });
      expect(pull401.report.state).toBe("revoked");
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

  it("preserves concurrent config.quotas updates during pairFlow", async () => {
    const db = new DatabaseSync(":memory:");
    applyWorkerMigrations(db);
    const app = createApp({ db: createSqliteD1(db), adminToken: ADMIN, now: () => NOW });
    const setup = withSetupHome(await createRefreshSetup({ now: NOW }));
    const secrets = new Map<string, string>();
    try {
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
              Layer.succeed(CliStdin, { text: Effect.succeed(`${ADMIN}\n`) }),
              Layer.succeed(TimeZone, "UTC")
            )
          )
        )
      );
      const pairedConfig = await Effect.runPromise(readConfig(setup.platform, resolveDataDir(setup.platform)));
      expect(pairedConfig.backendUrl).toBe(BASE);
      expect(pairedConfig.quotas?.deepseek).toEqual([{ slot: "default", label: "Race" }]);
    } finally {
      db.close();
      await setup.remove();
    }
  });
});
