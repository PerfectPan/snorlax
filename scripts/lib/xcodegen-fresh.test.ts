import { mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

import { afterEach, describe, expect, it } from "vite-plus/test";

import { collectDiskSwiftSources, parsePbxprojSwiftSources } from "./xcodegen-fresh.ts";

const tempDirs: string[] = [];

function makeTempDir(prefix = "snorlax-xcodegen-fresh-"): string {
  const dir = mkdtempSync(path.join(tmpdir(), prefix));
  tempDirs.push(dir);
  return dir;
}

function writeFiles(root: string, files: readonly string[]): void {
  for (const rel of files) {
    const full = path.join(root, rel);
    mkdirSync(path.dirname(full), { recursive: true });
    writeFileSync(full, "// fixture\n");
  }
}

function makeBaseDoc(
  extraObjects: Record<string, unknown> = {},
  mainChildren: readonly string[] = []
): Record<string, unknown> {
  return {
    archiveVersion: "1",
    objectVersion: "56",
    rootObject: "PROJ",
    objects: {
      PROJ: {
        isa: "PBXProject",
        mainGroup: "ROOT"
      },
      ROOT: {
        isa: "PBXGroup",
        children: [...mainChildren],
        sourceTree: "<group>"
      },
      ...extraObjects
    }
  };
}

afterEach(() => {
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop();
    if (dir !== undefined) {
      rmSync(dir, { recursive: true, force: true });
    }
  }
});

describe("xcodegen-fresh unit", () => {
  it("matches valid <group>, SOURCE_ROOT, SDKROOT, BUILT_PRODUCTS_DIR, and XCVersionGroup entries", () => {
    const root = makeTempDir();
    writeFiles(root, [
      "Snorlax/App.swift",
      "Snorlax/Theme/WindowChrome.swift",
      "SnorlaxWidget/Widget.swift",
      "Launcher/main.swift",
      "SnorlaxKit/Tests/SnorlaxKitTests/SampleTests.swift"
    ]);
    const doc = makeBaseDoc(
      {
        GRP_SNORLAX: {
          isa: "PBXGroup",
          path: "Snorlax",
          sourceTree: "<group>",
          children: ["F_APP", "GRP_THEME", "MODEL_GRP"]
        },
        GRP_THEME: {
          isa: "PBXGroup",
          path: "Theme",
          sourceTree: "<group>",
          children: ["F_CHROME"]
        },
        MODEL_GRP: {
          isa: "XCVersionGroup",
          path: "Store.xcdatamodeld",
          sourceTree: "<group>",
          children: ["MODEL_V1"]
        },
        MODEL_V1: {
          isa: "PBXFileReference",
          path: "Store.xcdatamodel",
          sourceTree: "<group>"
        },
        GRP_FRAMEWORKS: {
          isa: "PBXGroup",
          sourceTree: "<group>",
          children: ["F_SDK", "F_PRODUCT"]
        },
        F_APP: { isa: "PBXFileReference", path: "App.swift", sourceTree: "<group>" },
        F_CHROME: { isa: "PBXFileReference", path: "WindowChrome.swift", sourceTree: "<group>" },
        F_WIDGET: { isa: "PBXFileReference", path: "SnorlaxWidget/Widget.swift", sourceTree: "SOURCE_ROOT" },
        F_LAUNCHER: { isa: "PBXFileReference", path: "Launcher/main.swift", sourceTree: "SOURCE_ROOT" },
        F_TEST: {
          isa: "PBXFileReference",
          path: "SnorlaxKit/Tests/SnorlaxKitTests/SampleTests.swift",
          sourceTree: "SOURCE_ROOT"
        },
        F_SDK: {
          isa: "PBXFileReference",
          path: "System/Library/Frameworks/SwiftUI.framework",
          sourceTree: "SDKROOT"
        },
        F_PRODUCT: {
          isa: "PBXFileReference",
          path: "Snorlax.app",
          sourceTree: "BUILT_PRODUCTS_DIR"
        }
      },
      ["GRP_SNORLAX", "F_WIDGET", "F_LAUNCHER", "F_TEST", "GRP_FRAMEWORKS"]
    );

    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual(collectDiskSwiftSources(root));
  });

  it("normalizes <absolute> Swift references (including symlinked project roots) and rejects relative ones", () => {
    const parent = realpathSync(makeTempDir());
    const realRoot = path.join(parent, "real-project");
    const linkRoot = path.join(parent, "link-project");
    writeFiles(realRoot, ["Snorlax/Main.swift"]);
    symlinkSync(realRoot, linkRoot);

    const insideAbsDoc = makeBaseDoc(
      {
        F_MAIN: {
          isa: "PBXFileReference",
          path: path.join(linkRoot, "Snorlax/Main.swift"),
          sourceTree: "<absolute>"
        }
      },
      ["F_MAIN"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(insideAbsDoc), realRoot)).toEqual(["Snorlax/Main.swift"]);

    const outsideAbsDoc = makeBaseDoc(
      {
        F_MAIN: {
          isa: "PBXFileReference",
          path: path.join(parent, "other-project/Snorlax/Main.swift"),
          sourceTree: "<absolute>"
        }
      },
      ["F_MAIN"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(outsideAbsDoc), realRoot)).toEqual([
      "../other-project/Snorlax/Main.swift"
    ]);
    expect(parsePbxprojSwiftSources(JSON.stringify(outsideAbsDoc), realRoot)).not.toEqual(
      collectDiskSwiftSources(realRoot)
    );

    const relativeAbsDoc = makeBaseDoc(
      {
        F_MAIN: {
          isa: "PBXFileReference",
          path: "Snorlax/Main.swift",
          sourceTree: "<absolute>"
        }
      },
      ["F_MAIN"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(relativeAbsDoc), realRoot)).toBeUndefined();
  });

  it("preserves lexical target paths across intra-project Swift symlinks", () => {
    const root = makeTempDir();
    writeFiles(root, ["SnorlaxWidget/A.swift"]);
    mkdirSync(path.join(root, "Snorlax"), { recursive: true });
    symlinkSync(path.join("..", "SnorlaxWidget", "A.swift"), path.join(root, "Snorlax", "A.swift"));

    const staleOldDoc = makeBaseDoc(
      {
        F_OLD: { isa: "PBXFileReference", path: "Snorlax/A.swift", sourceTree: "<group>" }
      },
      ["F_OLD"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(staleOldDoc), root)).toEqual(["Snorlax/A.swift"]);
    expect(collectDiskSwiftSources(root)).toEqual(["Snorlax/A.swift", "SnorlaxWidget/A.swift"]);
    expect(parsePbxprojSwiftSources(JSON.stringify(staleOldDoc), root)).not.toEqual(collectDiskSwiftSources(root));
  });

  it("traverses children that override an excluded-tree group sourceTree and rejects dangling IDs inside it", () => {
    const root = makeTempDir();
    const overrideDoc = makeBaseDoc(
      {
        GRP_PRODUCTS: {
          isa: "PBXGroup",
          sourceTree: "BUILT_PRODUCTS_DIR",
          children: ["F_INHERITED", "F_SOURCE_ROOT", "F_ABS"]
        },
        F_INHERITED: { isa: "PBXFileReference", path: "Snorlax.app", sourceTree: "<group>" },
        F_SOURCE_ROOT: { isa: "PBXFileReference", path: "Snorlax/Injected.swift", sourceTree: "SOURCE_ROOT" },
        F_ABS: {
          isa: "PBXFileReference",
          path: path.join(root, "Snorlax/AbsInjected.swift"),
          sourceTree: "<absolute>"
        }
      },
      ["GRP_PRODUCTS"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(overrideDoc), root)).toEqual([
      "Snorlax/AbsInjected.swift",
      "Snorlax/Injected.swift"
    ]);

    const danglingInSkippedDoc = makeBaseDoc(
      {
        GRP_SDK: {
          isa: "PBXGroup",
          sourceTree: "SDKROOT",
          children: ["MISSING_ID"]
        }
      },
      ["GRP_SDK"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(danglingInSkippedDoc), root)).toBeUndefined();
  });

  it("rejects malformed JSON, scalar children, dangling IDs, unexpected child isa, cycles, and missing mainGroup", () => {
    const root = makeTempDir();
    expect(parsePbxprojSwiftSources("{not-json", root)).toBeUndefined();

    const scalarChildrenGroup = makeBaseDoc(
      {
        GRP_LAUNCH_AGENTS: {
          isa: "PBXGroup",
          path: "LaunchAgents",
          sourceTree: "<group>",
          children: "SINGLE_ID"
        }
      },
      ["GRP_LAUNCH_AGENTS"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(scalarChildrenGroup), root)).toBeUndefined();

    const scalarChildrenVersionGroup = makeBaseDoc(
      {
        MODEL_GRP: {
          isa: "XCVersionGroup",
          path: "Store.xcdatamodeld",
          sourceTree: "<group>",
          children: "SINGLE_ID"
        }
      },
      ["MODEL_GRP"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(scalarChildrenVersionGroup), root)).toBeUndefined();

    const danglingChildDoc = makeBaseDoc({}, ["MISSING_CHILD"]);
    expect(parsePbxprojSwiftSources(JSON.stringify(danglingChildDoc), root)).toBeUndefined();

    const unexpectedChildIsaDoc = makeBaseDoc(
      {
        BUILD_FILE: { isa: "PBXBuildFile", fileRef: "F_MAIN" }
      },
      ["BUILD_FILE"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(unexpectedChildIsaDoc), root)).toBeUndefined();

    const cyclicDoc = makeBaseDoc(
      {
        GRP_A: { isa: "PBXGroup", children: ["GRP_B"], sourceTree: "<group>" },
        GRP_B: { isa: "PBXGroup", children: ["GRP_A"], sourceTree: "<group>" }
      },
      ["GRP_A"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(cyclicDoc), root)).toBeUndefined();

    const missingMainGroupDoc = {
      rootObject: "PROJ",
      objects: {
        PROJ: { isa: "PBXProject", mainGroup: "MISSING" }
      }
    };
    expect(parsePbxprojSwiftSources(JSON.stringify(missingMainGroupDoc), root)).toBeUndefined();
  });

  it("detects moving a Swift file to another subdirectory without changing its basename", () => {
    const root = makeTempDir();
    writeFiles(root, ["Snorlax/Other/WindowChrome.swift"]);
    const doc = makeBaseDoc(
      {
        F_OLD: {
          isa: "PBXFileReference",
          path: "Snorlax/Theme/WindowChrome.swift",
          sourceTree: "<group>"
        }
      },
      ["F_OLD"]
    );

    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual(["Snorlax/Theme/WindowChrome.swift"]);
    expect(collectDiskSwiftSources(root)).toEqual(["Snorlax/Other/WindowChrome.swift"]);
  });

  it("sorts non-BMP and fullwidth Swift filenames identically using UTF-8 byte order", () => {
    const root = makeTempDir();
    writeFiles(root, ["Snorlax/通Ａ.swift", "Snorlax/通𠮷.swift"]);
    const doc = makeBaseDoc(
      {
        F_FULLWIDTH: { isa: "PBXFileReference", path: "Snorlax/通Ａ.swift", sourceTree: "<group>" },
        F_NON_BMP: { isa: "PBXFileReference", path: "Snorlax/通𠮷.swift", sourceTree: "<group>" }
      },
      ["F_NON_BMP", "F_FULLWIDTH"]
    );
    const expected = ["Snorlax/通Ａ.swift", "Snorlax/通𠮷.swift"];
    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual(expected);
    expect(collectDiskSwiftSources(root)).toEqual(expected);
  });
});
