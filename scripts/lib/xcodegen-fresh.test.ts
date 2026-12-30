import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

import { afterEach, describe, expect, it } from "vite-plus/test";

import { collectDiskSwiftSources, isXcodeprojFresh, parsePbxprojSwiftSources } from "./xcodegen-fresh.ts";

const tempDirs: string[] = [];

function makeTempProject(): string {
  const dir = mkdtempSync(path.join(tmpdir(), "snorlax-xcodegen-fresh-"));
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

function writePbxproj(root: string, doc: Record<string, unknown>): void {
  const pbxDir = path.join(root, "Snorlax.xcodeproj");
  mkdirSync(pbxDir, { recursive: true });
  writeFileSync(path.join(pbxDir, "project.pbxproj"), JSON.stringify(doc, null, 2));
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

describe("xcodegen-fresh", () => {
  it("matches valid <group>, SOURCE_ROOT, SDKROOT, and BUILT_PRODUCTS_DIR entries", () => {
    const root = makeTempProject();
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
          children: ["F_APP", "GRP_THEME"]
        },
        GRP_THEME: {
          isa: "PBXGroup",
          path: "Theme",
          sourceTree: "<group>",
          children: ["F_CHROME"]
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
    writePbxproj(root, doc);

    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual(collectDiskSwiftSources(root));
    if (process.platform === "darwin") {
      expect(isXcodeprojFresh(root)).toBe(true);
    }
  });

  it("normalizes <absolute> Swift references inside projectDir and rejects external or relative ones", () => {
    const root = makeTempProject();
    writeFiles(root, ["Snorlax/Main.swift"]);

    const insideAbsDoc = makeBaseDoc(
      {
        F_MAIN: {
          isa: "PBXFileReference",
          path: path.join(root, "Snorlax/Main.swift"),
          sourceTree: "<absolute>"
        }
      },
      ["F_MAIN"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(insideAbsDoc), root)).toEqual(["Snorlax/Main.swift"]);
    if (process.platform === "darwin") {
      writePbxproj(root, insideAbsDoc);
      expect(isXcodeprojFresh(root)).toBe(true);
    }

    const outsideAbsDoc = makeBaseDoc(
      {
        F_MAIN: {
          isa: "PBXFileReference",
          path: path.join(path.dirname(root), "other-project/Snorlax/Main.swift"),
          sourceTree: "<absolute>"
        }
      },
      ["F_MAIN"]
    );
    if (process.platform === "darwin") {
      writePbxproj(root, outsideAbsDoc);
      expect(isXcodeprojFresh(root)).toBe(false);
    }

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
    expect(parsePbxprojSwiftSources(JSON.stringify(relativeAbsDoc), root)).toBeUndefined();
  });

  it("rejects malformed plutil JSON, scalar children, dangling IDs, unexpected child isa, cycles, and missing mainGroup", () => {
    const root = makeTempProject();
    writeFiles(root, ["Snorlax/Main.swift"]);

    expect(parsePbxprojSwiftSources("{not-json", root)).toBeUndefined();

    const scalarChildrenDoc = makeBaseDoc(
      {
        F_MAIN: { isa: "PBXFileReference", path: "Snorlax/Main.swift", sourceTree: "<group>" },
        GRP_LAUNCH_AGENTS: {
          isa: "PBXGroup",
          path: "LaunchAgents",
          sourceTree: "<group>",
          children: "SINGLE_ID"
        }
      },
      ["F_MAIN", "GRP_LAUNCH_AGENTS"]
    );
    expect(parsePbxprojSwiftSources(JSON.stringify(scalarChildrenDoc), root)).toBeUndefined();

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
    const root = makeTempProject();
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
    writePbxproj(root, doc);

    expect(parsePbxprojSwiftSources(JSON.stringify(doc), root)).toEqual(["Snorlax/Theme/WindowChrome.swift"]);
    expect(collectDiskSwiftSources(root)).toEqual(["Snorlax/Other/WindowChrome.swift"]);
    if (process.platform === "darwin") {
      expect(isXcodeprojFresh(root)).toBe(false);
    }
  });

  it("sorts non-BMP and fullwidth Swift filenames identically using UTF-8 byte order", () => {
    const root = makeTempProject();
    const files = ["Snorlax/通Ａ.swift", "Snorlax/通𠮷.swift"];
    writeFiles(root, files);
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
    if (process.platform === "darwin") {
      writePbxproj(root, doc);
      expect(isXcodeprojFresh(root)).toBe(true);
    }
  });
});
