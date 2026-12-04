import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

import { expect, it } from "vite-plus/test";

import { toolchainMismatches, type CatalogVersions, type PackageManifest } from "./toolchain.ts";

/**
 * The absolute repository root: `pnpm config get catalog` reads pnpm-workspace.yaml from there, so the
 * assertion covers the file the catalog is declared in regardless of the test's working directory.
 */
function findRepositoryRoot(): string {
  return execFileSync("git", ["rev-parse", "--show-toplevel"], { cwd: import.meta.dirname, encoding: "utf8" }).trim();
}

it("keeps the catalog aligned with the installed vite-plus toolchain", () => {
  const root = findRepositoryRoot();
  const catalog = JSON.parse(
    execFileSync("pnpm", ["config", "get", "catalog", "--json"], { cwd: root, encoding: "utf8" })
  ) as CatalogVersions;
  const vitePlusManifest = createRequire(import.meta.url).resolve("vite-plus/package.json");
  const vitePlus = JSON.parse(readFileSync(vitePlusManifest, "utf8")) as PackageManifest;
  if (vitePlus.version !== catalog["vite-plus"]) {
    throw new Error(
      `Installed vite-plus ${vitePlus.version} does not match pnpm-workspace.yaml catalog vite-plus ` +
        `"${catalog["vite-plus"]}"; run pnpm install`
    );
  }
  expect(toolchainMismatches(catalog, vitePlus)).toEqual([]);
});
