import { join } from "node:path";

import type { PlatformFetch, PlatformHttpResponse } from "@rivus/agent-kit/platform";
import type { DeviceQuota } from "@rivus/snorlax-protocol";
import { Effect, Layer } from "effect";

import { Backend } from "../../src/capabilities/backend/backend.ts";
import { Secrets } from "../../src/capabilities/secrets/secrets.ts";
import { CliEnv } from "../../src/cli/env.ts";
import { runCli } from "../../src/cli/run.ts";
import { NodeFiles, SnorlaxPlatform } from "../../src/modules/platform/platform.ts";
import type { RefreshSetup } from "./platform.ts";
import { fakeScheduler } from "./scheduler.ts";

/** Binds `SNORLAX_HOME` to `setup.dataDir` so CLI flows and direct ledger helpers share one directory. */
export const withSetupHome = (setup: RefreshSetup): RefreshSetup => ({
  ...setup,
  platform: {
    ...setup.platform,
    env: { ...setup.platform.env, SNORLAX_HOME: setup.dataDir }
  }
});

export const runQuotaCli = async (
  setup: RefreshSetup,
  secretsLayer: Layer.Layer<Secrets>,
  argv: readonly string[],
  stdin?: string
) => {
  const stdout: string[] = [];
  const stderr: string[] = [];
  const exit = await Effect.runPromise(
    Effect.flip(
      runCli(
        argv,
        Layer.mergeAll(
          Layer.succeed(SnorlaxPlatform, setup.platform),
          NodeFiles.live,
          secretsLayer,
          Backend.layer(async () => new Response("", { status: 404 })),
          fakeScheduler([], { jobFile: join(setup.home, "job") }),
          Layer.succeed(
            CliEnv,
            CliEnv.of(
              stdin === undefined
                ? {
                    stdout: { write: (text) => void stdout.push(text) },
                    stderr: { write: (text) => void stderr.push(text) },
                    colors: false
                  }
                : {
                    stdout: { write: (text) => void stdout.push(text) },
                    stderr: { write: (text) => void stderr.push(text) },
                    colors: false,
                    stdin
                  }
            )
          )
        )
      )
    )
  );
  return { exitCode: exit.exitCode, stdout: stdout.join(""), stderr: stderr.join("") };
};

export const makeQuotaRow = (overrides: Partial<DeviceQuota> & { deviceId: string }): DeviceQuota => ({
  provider: "zhipu",
  accountKey: "slot:default",
  label: null,
  plan: "pro",
  status: "ok",
  errorCode: null,
  observedAt: "2026-10-26T12:00:00Z",
  windows: [],
  balances: [],
  ...overrides
});

export const noopSecrets = {
  read: () => Effect.succeed(undefined),
  readStored: () => Effect.succeed(undefined),
  store: () => Effect.void,
  delete: () => Effect.void
};

export const mapSecrets = (secrets: ReadonlyMap<string, string>) => ({
  read: (id: string) => Effect.succeed(secrets.get(id)),
  readStored: (id: string) => Effect.succeed(secrets.get(id)),
  store: () => Effect.void,
  delete: () => Effect.void
});

export const failingConfigWritePlatform = (
  setup: RefreshSetup,
  env: RefreshSetup["platform"]["env"] = setup.platform.env
): RefreshSetup["platform"] => ({
  ...setup.platform,
  env,
  fs: {
    ...setup.platform.fs,
    writeAtomic: async (path: string, data: string | Uint8Array) => {
      if (path.endsWith("config.json")) {
        throw new Error("disk full");
      }
      return setup.platform.fs.writeAtomic(path, data);
    }
  }
});

export const makeZhipuFetch = (nextResetTime: number, onCall?: () => void): PlatformFetch => {
  return async (url: string): Promise<PlatformHttpResponse> => {
    if (url.includes("/api/monitor/usage/quota/limit")) {
      onCall?.();
      return {
        status: 200,
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          code: 200,
          success: true,
          data: {
            level: "pro",
            limits: [{ type: "TOKENS_LIMIT", unit: 3, number: 5, percentage: 25, nextResetTime }]
          }
        })
      };
    }
    return { status: 404, headers: {}, body: "{}" };
  };
};
