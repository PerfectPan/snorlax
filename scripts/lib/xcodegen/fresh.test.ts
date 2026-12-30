import { mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

import { afterEach, describe, expect, it } from "vite-plus/test";

import { collectDiskSwiftSources, parsePbxprojSwiftSources } from "./fresh.ts";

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
  it("matches valid <group>, SOURCE_ROOT, PROJECT_DIR, SRCROOT, SDKROOT, BUILT_PRODUCTS_DIR, and XCVersionGroup entries", () => {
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
        F_LAUNCHER: { isa: "PBXFileReference", path: "Launcher/main.swift", sourceTree: "PROJECT_DIR" },
        F_TEST: {
          isa: "PBXFileReference",
          path: "SnorlaxKit/Tests/SnorlaxKitTests/SampleTests.swift",
          sourceTree: "SRCROOT"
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

  it("ignores non-Swift resources using custom sourceTree settings while rejecting unknown trees for Swift sources", () => {
    const root = makeTempDir();
    writeFiles(root, ["Snorlax/Main.swift", "Snorlax/Help.txt"]);
    const validResourceDoc = makeBaseDoc(
      {
        F_MAIN: { isa: "PBXFileReference", path: "Snorlax/Main.swift", sourceTree: "<group>" },
        F_HELP: { isa: "PBXFileReference", path: "Snorlax/Help.txt", sourceTree: "PROJECT_DIR" },
        GRP_CUSTOM: {
          isa: "PBXGroup",
          sourceTree: "CUSTOM_ASSET_TREE",
          children: ["F_ASSET"]
        },
        F_ASSET: { isa: "PBXFileReference", path: "Guide.txt", sourceTree: "<group>" }
      },
      ["F_MAIN", "F_HELP", "GRP_CUSTOM"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(validResourceDoc), root)).toEqual(collectDiskSwiftSources(root));

    const unknownSwiftDoc = makeBaseDoc(
      {
        F_UNKNOWN: { isa: "PBXFileReference", path: "Snorlax/Main.swift", sourceTree: "CUSTOM_ASSET_TREE" }
      },
      ["F_UNKNOWN"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(unknownSwiftDoc), root)).toBeUndefined();

    const inheritedUnknownSwiftDoc = makeBaseDoc(
      {
        GRP_CUSTOM: {
          isa: "PBXGroup",
          sourceTree: "CUSTOM_ASSET_TREE",
          children: ["F_INHERITED_SWIFT"]
        },
        F_INHERITED_SWIFT: { isa: "PBXFileReference", path: "Main.swift", sourceTree: "<group>" }
      },
      ["GRP_CUSTOM"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(inheritedUnknownSwiftDoc), root)).toBeUndefined();
  });

  it("matches XcodeGen 2.49.1 directory rules including opaque .playground/.bundle and traversed .orig/.DS_Store/.swiftpm/.rkassets", () => {
    const parent = makeTempDir();
    const root = path.join(parent, "project");
    const externalBundle = path.join(parent, "templates-dir");
    const externalShared = path.join(parent, "shared-dir");

    writeFiles(root, [
      "Snorlax/Main.swift",
      "Snorlax/Assets.xcassets/Ignored.swift",
      "Snorlax/Docs.docc/Ignored.swift",
      "Snorlax/Demo.playground/Contents.swift",
      "Snorlax/Sub.xcodeproj/Ignored.swift",
      "Snorlax/Backup.orig/Helper.swift",
      "Snorlax/.DS_Store/Hidden.swift",
      "Snorlax/Sample.swiftpm/Added.swift",
      "Snorlax/Scene.rkassets/Helper.swift"
    ]);
    writeFiles(externalBundle, ["Example.swift"]);
    writeFiles(externalShared, ["Helper.swift"]);

    symlinkSync(externalBundle, path.join(root, "Snorlax/Templates.bundle"));
    symlinkSync(externalShared, path.join(root, "Snorlax/Shared"));
    symlinkSync("..", path.join(root, "Snorlax/Loop"));

    expect(collectDiskSwiftSources(root)).toEqual([
      "Snorlax/.DS_Store/Hidden.swift",
      "Snorlax/Backup.orig/Helper.swift",
      "Snorlax/Main.swift",
      "Snorlax/Sample.swiftpm/Added.swift",
      "Snorlax/Scene.rkassets/Helper.swift",
      "Snorlax/Shared/Helper.swift"
    ]);
  });

  it("recognizes PBXFileSystemSynchronizedRootGroup (including root path and explicitFolders) and PBXReferenceProxy children", () => {
    const root = makeTempDir();
    writeFiles(root, [
      "Snorlax/Main.swift",
      "Assets/Readme.txt",
      "Snorlax/Synced/Helper.swift",
      "Snorlax/Synced/Sub/Ignored.swift"
    ]);

    const doc = makeBaseDoc(
      {
        F_MAIN: { isa: "PBXFileReference", path: "Snorlax/Main.swift", sourceTree: "<group>" },
        SYNC_ASSETS: {
          isa: "PBXFileSystemSynchronizedRootGroup",
          path: "Assets",
          sourceTree: "<group>"
        },
        SYNC_SWIFT: {
          isa: "PBXFileSystemSynchronizedRootGroup",
          path: "Snorlax/Synced",
          sourceTree: "<group>",
          explicitFolders: ["Sub"],
          exceptions: ["EX_1", "EX_2"]
        },
        EX_1: {
          isa: "PBXFileSystemSynchronizedBuildFileExceptionSet",
          membershipExceptions: []
        },
        EX_2: {
          isa: "PBXFileSystemSynchronizedGroupBuildPhaseMembershipExceptionSet",
          membershipExceptions: []
        },
        PROXY_1: {
          isa: "PBXReferenceProxy",
          path: "Sub.framework",
          sourceTree: "BUILT_PRODUCTS_DIR"
        }
      },
      ["F_MAIN", "SYNC_ASSETS", "SYNC_SWIFT", "PROXY_1"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual([
      "Snorlax/Main.swift",
      "Snorlax/Synced/Helper.swift"
    ]);

    const rootSyncDoc = makeBaseDoc(
      {
        SYNC_ROOT: {
          isa: "PBXFileSystemSynchronizedRootGroup",
          sourceTree: "<group>"
        }
      },
      ["SYNC_ROOT"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(rootSyncDoc), root)).toEqual([
      "Snorlax/Main.swift",
      "Snorlax/Synced/Helper.swift",
      "Snorlax/Synced/Sub/Ignored.swift"
    ]);

    const missingSyncDirDoc = makeBaseDoc(
      {
        SYNC_MISSING: {
          isa: "PBXFileSystemSynchronizedRootGroup",
          path: "MissingAssets",
          sourceTree: "<group>"
        }
      },
      ["SYNC_MISSING"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(missingSyncDirDoc), root)).toBeUndefined();

    const danglingExceptionDoc = makeBaseDoc(
      {
        SYNC_BAD: {
          isa: "PBXFileSystemSynchronizedRootGroup",
          path: "Assets",
          sourceTree: "<group>",
          exceptions: ["MISSING_EX"]
        }
      },
      ["SYNC_BAD"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(danglingExceptionDoc), root)).toBeUndefined();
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
