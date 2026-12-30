import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import process from "node:process";

import { afterEach, describe, expect, it } from "vite-plus/test";

import { STALE_EXIT_CODE, checkXcodeprojFreshness } from "../lib/xcodegen-fresh.ts";

const REPO_ROOT = path.resolve(import.meta.dirname, "../..");
const CLI_SCRIPT = path.join(REPO_ROOT, "scripts/xcodegen-fresh.ts");
const BUILD_RELEASE_SCRIPT = path.join(REPO_ROOT, "apps/macos/build-release.sh");

const tempDirs: string[] = [];
const restoreModes: Array<{ readonly filePath: string; readonly mode: number }> = [];

function makeTempProject(prefix = "snorlax-xcodegen-int-"): string {
  const dir = mkdtempSync(path.join(tmpdir(), prefix));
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
  while (restoreModes.length > 0) {
    const entry = restoreModes.pop();
    if (entry !== undefined) {
      chmodSync(entry.filePath, entry.mode);
    }
  }
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop();
    if (dir !== undefined) {
      rmSync(dir, { recursive: true, force: true });
    }
  }
});

describe("xcodegen-fresh CLI integration", () => {
  it("exits 2 (not stale exit 10) for missing, extra, or non-existent project directory arguments", () => {
    const missingArg = spawnSync(process.execPath, [CLI_SCRIPT], { encoding: "utf8" });
    expect(missingArg.status).toBe(2);
    expect(missingArg.status).not.toBe(STALE_EXIT_CODE);

    const extraArg = spawnSync(process.execPath, [CLI_SCRIPT, REPO_ROOT, "extra"], { encoding: "utf8" });
    expect(extraArg.status).toBe(2);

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

    it("exits 2 (not stale exit 10) when plutil cannot be executed", () => {
      const root = makeTempProject();
      writeFreshProject(root);

      const res = spawnSync(process.execPath, [CLI_SCRIPT, root], {
        encoding: "utf8",
        env: { ...process.env, PATH: "" }
      });
      expect(res.status).toBe(2);
      expect(res.stderr).toContain("failed to execute plutil");
    });

    it.runIf(process.geteuid?.() !== 0)("exits 2 (not stale exit 10) when project.pbxproj is unreadable", () => {
      const root = makeTempProject();
      writeFreshProject(root);
      const pbxPath = path.join(root, "Snorlax.xcodeproj/project.pbxproj");
      chmodSync(pbxPath, 0o000);
      restoreModes.push({ filePath: pbxPath, mode: 0o644 });

      const res = spawnSync(process.execPath, [CLI_SCRIPT, root], { encoding: "utf8" });
      expect(res.status).toBe(2);
      expect(res.stderr).toContain("failed to read");
    });

    it("distinguishes fresh (reuse), stale (regenerate), and checker failure (abort) in build-release.sh even with $ in REPO_ROOT", () => {
      const root = makeTempProject();
      writeFreshProject(root);

      const script = readFileSync(BUILD_RELEASE_SCRIPT, "utf8");
      const fnMatch = script.match(/needs_xcodegen\(\) \{[\s\S]*?\n\}/);
      expect(fnMatch).not.toBeNull();
      const needsXcodegenFn = fnMatch?.[0] ?? "";

      const runNeedsXcodegen = (repoRoot: string) =>
        spawnSync(
          "/bin/sh",
          [
            "-eu",
            "-c",
            `REGENERATE=0\n${needsXcodegenFn}\nif needs_xcodegen; then printf 'regenerate\\n'; else printf 'reuse\\n'; fi`
          ],
          {
            cwd: root,
            encoding: "utf8",
            env: { ...process.env, REPO_ROOT: repoRoot }
          }
        );

      // Exit 0 from checker -> reuse branch
      const freshRun = runNeedsXcodegen(REPO_ROOT);
      expect(freshRun.status).toBe(0);
      expect(freshRun.stdout).toBe("reuse\n");

      // Missing checker under a checkout path containing literal `$literal_var` must abort without shell expansion
      const dollarRepo = makeTempProject("snorlax-$literal_var-");
      const startupFailure = runNeedsXcodegen(dollarRepo);
      expect(startupFailure.status).not.toBe(0);
      expect(startupFailure.stdout).toBe("");
      expect(startupFailure.stderr).toContain("xcodegen freshness check failed");

      // Stale project -> checker exits 10 -> regenerate branch
      writeFileSync(path.join(root, "Snorlax/Added.swift"), "// added\n");
      const staleRun = runNeedsXcodegen(REPO_ROOT);
      expect(staleRun.status).toBe(0);
      expect(staleRun.stdout).toBe("regenerate\n");
    });
  });
});
