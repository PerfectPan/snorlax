import assert from "node:assert/strict";
import { resolve } from "node:path";

import { checkViteConfigPolicy } from "@perfectpan/lint-config/vite-config-policy";
import { describe, it } from "vite-plus/test";

const REPO_ROOT = resolve(import.meta.dirname, "..");

const WORKSPACE_CONFIGS = {
  "packages/collector/vite.config.ts": { fmt: true, lint: true },
  "packages/protocol/vite.config.ts": { fmt: true, lint: true },
  "packages/worker/vite.config.ts": { fmt: true, lint: true },
  "scripts/vite.config.ts": { fmt: true, lint: true }
};

describe("workspace vite.config policy", () => {
  it("preserves shared @perfectpan/lint-config/vite-plus rules across workspace configs", async () => {
    const { configs, problems } = await checkViteConfigPolicy({
      root: REPO_ROOT,
      configs: WORKSPACE_CONFIGS
    });
    assert.deepEqual(problems, []);
    assert.deepEqual(configs.sort(), Object.keys(WORKSPACE_CONFIGS).sort());
  });
});
