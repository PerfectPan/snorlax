import assert from "node:assert/strict";
import { existsSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { fmt, lint } from "@perfectpan/lint-config/vite-plus";
import { describe, it } from "vite-plus/test";
import * as z from "zod/mini";

// Snapshot the shared baseline before any workspace vite.config.* is dynamically imported so a
// config that mutates the shared object in place cannot poison its own or later comparisons.
const baselineFmt = structuredClone(fmt);
const baselineLint = structuredClone(lint);

const REPO_ROOT = resolve(import.meta.dirname, "..");

const VITE_CONFIG_NAMES = [
  "vite.config.ts",
  "vite.config.mts",
  "vite.config.cts",
  "vite.config.js",
  "vite.config.mjs",
  "vite.config.cjs"
];

const FMT_IGNORE_ALLOWLIST: Record<string, string[]> = {
  "packages/protocol": ["node_modules/**", "schema/**", "fixtures/**"]
};

const LINT_IGNORE_ALLOWLIST: Record<string, string[]> = {
  "packages/collector": ["node_modules/**", "dist/**"]
};

const LINT_KEYS = ["categories", "plugins", "jsPlugins", "options", "rules", "overrides"] as const;

const workspaceConfigSchema = z.object({
  default: z.object({
    fmt: z.record(z.string(), z.unknown()),
    lint: z.record(z.string(), z.unknown())
  })
});

function discoverWorkspaces(): string[] {
  const packagesDir = join(REPO_ROOT, "packages");
  const packageDirs = readdirSync(packagesDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && existsSync(join(packagesDir, entry.name, "package.json")))
    .map((entry) => `packages/${entry.name}`)
    .sort();
  return [...packageDirs, "scripts"];
}

function findViteConfigs(workspaceDir: string): string[] {
  const absDir = join(REPO_ROOT, workspaceDir);
  return VITE_CONFIG_NAMES.filter((name) => existsSync(join(absDir, name)));
}

const workspaces = discoverWorkspaces();

describe("workspace vite.config policy", () => {
  it("discovers workspace packages under packages/* plus scripts and keeps allowlists current", () => {
    assert.ok(workspaces.includes("packages/collector"));
    assert.ok(workspaces.includes("scripts"));
    for (const key of [...Object.keys(FMT_IGNORE_ALLOWLIST), ...Object.keys(LINT_IGNORE_ALLOWLIST)]) {
      assert.ok(workspaces.includes(key), `stale allowlist entry: ${key}`);
    }
  });

  for (const workspace of workspaces) {
    it(`${workspace} preserves shared @perfectpan/lint-config/vite-plus rules`, async () => {
      const configFiles = findViteConfigs(workspace);
      assert.equal(
        configFiles.length,
        1,
        `${workspace} must define exactly one vite.config.* file (found: ${configFiles.join(", ") || "none"})`
      );
      const [configFile] = configFiles;
      assert.ok(configFile !== undefined);

      const loaded: unknown = await import(pathToFileURL(join(REPO_ROOT, workspace, configFile)).href);
      const { default: config } = z.parse(workspaceConfigSchema, loaded);

      const expectedFmtIgnore = FMT_IGNORE_ALLOWLIST[workspace] ?? baselineFmt.ignorePatterns;
      assert.deepEqual(config.fmt, { ...baselineFmt, ignorePatterns: expectedFmtIgnore });

      for (const key of LINT_KEYS) {
        assert.deepEqual(config.lint[key], baselineLint[key], `${workspace} ${configFile} drifted on lint.${key}`);
      }
      const expectedLintIgnore = LINT_IGNORE_ALLOWLIST[workspace] ?? ["node_modules/**"];
      assert.deepEqual(
        config.lint.ignorePatterns,
        expectedLintIgnore,
        `${workspace} ${configFile} has non-allowlisted lint.ignorePatterns`
      );
      assert.deepEqual(
        Object.keys(config.lint).sort(),
        [...LINT_KEYS, "ignorePatterns"].sort(),
        `${workspace} ${configFile} must not add or omit top-level lint keys`
      );
    });
  }
});
