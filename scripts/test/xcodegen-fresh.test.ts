import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import process from "node:process";

import { afterEach, describe, expect, it } from "vite-plus/test";

import { STALE_EXIT_CODE, checkXcodeprojFreshness } from "../lib/xcodegen-fresh.ts";

const REPO_ROOT = path.resolve(import.meta.dirname, "../..");
const CLI_SCRIPT = path.join(REPO_ROOT, "scripts/xcodegen-fresh.ts");
const BUILD_RELEASE_SCRIPT = path.join(REPO_ROOT, "apps/macos/build-release.sh");

const tempDirs: string[] = [];

function makeTempProject(): string {
  const dir = mkdtempSync(path.join(tmpdir(), "snorlax-xcodegen-int-"));
  tempDirs.push(dir);
  return dir;
}

function writeFreshProject(root: string, extraPad = ""): void {
  const swiftPath = path.join(root, "Snorlax/Main.swift");
  mkdirSync(path.dirname(swiftPath), { recursive: true });
  writeFileSync(swiftPath, "// fixture\n");
  mkdirSync(path.join(root, "Snorlax.xcodeproj"), { recursive: true });
  writeFileSync(path.join(root, "project.yml"), "name: Snorlax\n");
  const doc = {
    archiveVersion: "1",
    objectVersion: "56",
    rootObject: "PROJ",
    objects: {
      PROJ: {
        isa: "PBXProject",
        mainGroup: "ROOT",
        ...(extraPad.length > 0 ? { attributes: { pad: extraPad } } : {})
      },
      ROOT: { isa: "PBXGroup", children: ["F_MAIN"], sourceTree: "<group>" },
      F_MAIN: { isa: "PBXFileReference", path: "Snorlax/Main.swift", sourceTree: "<group>" }
    }
  };
  writeFileSync(path.join(root, "Snorlax.xcodeproj/project.pbxproj"), JSON.stringify(doc));
}

afterEach(() => {
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop();
    if (dir !== undefined) {
      rmSync(dir, { recursive: true, force: true });
    }
  }
});

describe("xcodegen-fresh CLI integration", () => {
  it("exits 2 (not stale exit 10) for missing arguments or non-existent project directory", () => {
    const missingArg = spawnSync(process.execPath, [CLI_SCRIPT], { encoding: "utf8" });
    expect(missingArg.status).toBe(2);
    expect(missingArg.status).not.toBe(STALE_EXIT_CODE);

    const missingDir = spawnSync(process.execPath, [CLI_SCRIPT, path.join(tmpdir(), "does-not-exist-snorlax-test")], {
      encoding: "utf8"
    });
    expect(missingDir.status).toBe(2);
    expect(missingDir.stderr).toContain("project directory does not exist");
  });

  describe.runIf(process.platform === "darwin")("plutil and build-release.sh integration (macOS)", () => {
    it("returns fresh even when converted PBX JSON exceeds 1 MiB", () => {
      const root = makeTempProject();
      writeFreshProject(root, "x".repeat(1_500_000));

      expect(checkXcodeprojFreshness(root)).toBe("fresh");
      const res = spawnSync(process.execPath, [CLI_SCRIPT, root], { encoding: "utf8" });
      expect(res.status).toBe(0);
    });

    it("returns stale exit 10 for stale or corrupt project.pbxproj", () => {
      const root = makeTempProject();
      writeFreshProject(root);
      writeFileSync(path.join(root, "Snorlax/Extra.swift"), "// added\n");

      expect(checkXcodeprojFreshness(root)).toBe("stale");
      expect(spawnSync(process.execPath, [CLI_SCRIPT, root], { encoding: "utf8" }).status).toBe(STALE_EXIT_CODE);

      writeFileSync(path.join(root, "Snorlax.xcodeproj/project.pbxproj"), "not a valid plist");
      expect(checkXcodeprojFreshness(root)).toBe("stale");
      expect(spawnSync(process.execPath, [CLI_SCRIPT, root], { encoding: "utf8" }).status).toBe(STALE_EXIT_CODE);
    });

    it("distinguishes fresh (reuse), stale (regenerate), and checker startup failure (abort) in build-release.sh", () => {
      const root = makeTempProject();
      writeFreshProject(root);

      const script = readFileSync(BUILD_RELEASE_SCRIPT, "utf8");
      const fnMatch = script.match(/needs_xcodegen\(\) \{[\s\S]*?\n\}/);
      expect(fnMatch).not.toBeNull();
      const needsXcodegenFn = fnMatch?.[0] ?? "";

      const runNeedsXcodegen = (repoRoot: string) =>
        spawnSync(
          "/bin/sh",
          ["-eu", "-c", `REGENERATE=0\nREPO_ROOT=${JSON.stringify(repoRoot)}\n${needsXcodegenFn}\nneeds_xcodegen`],
          {
            cwd: root,
            encoding: "utf8"
          }
        );

      // Exit 0 from checker -> needs_xcodegen returns 1 (reuse project)
      expect(runNeedsXcodegen(REPO_ROOT).status).toBe(1);

      // Missing checker script -> startup failure must abort (> 0) with diagnostic, not return 0 (regenerate)
      const emptyRepo = makeTempProject();
      const startupFailure = runNeedsXcodegen(emptyRepo);
      expect(startupFailure.status).not.toBe(0);
      expect(startupFailure.stderr).toContain("xcodegen freshness check failed");

      // Stale project -> checker exits 10 -> needs_xcodegen returns 0 (regenerate)
      writeFileSync(path.join(root, "Snorlax/Added.swift"), "// added\n");
      expect(runNeedsXcodegen(REPO_ROOT).status).toBe(0);
    });
  });
});
