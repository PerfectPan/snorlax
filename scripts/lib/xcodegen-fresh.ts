import { Buffer } from "node:buffer";
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, realpathSync } from "node:fs";
import path from "node:path";

import * as z from "zod/mini";

const SWIFT_SOURCE_ROOTS = ["Snorlax", "SnorlaxWidget", "Launcher", "SnorlaxKit/Tests/SnorlaxKitTests"] as const;

const rawObjectSchema = z.looseObject({
  isa: z.string()
});

const pbxprojDocumentSchema = z.object({
  rootObject: z.string(),
  objects: z.record(z.string(), rawObjectSchema)
});

const pbxProjectSchema = z.object({
  isa: z.literal("PBXProject"),
  mainGroup: z.string()
});

const pbxGroupSchema = z.object({
  isa: z.enum(["PBXGroup", "PBXVariantGroup"]),
  children: z.array(z.string()),
  path: z.optional(z.string()),
  sourceTree: z.optional(z.string())
});

const pbxFileReferenceSchema = z.object({
  isa: z.literal("PBXFileReference"),
  path: z.optional(z.string()),
  sourceTree: z.optional(z.string())
});

type PbxGroup = z.infer<typeof pbxGroupSchema>;
type PbxFileReference = z.infer<typeof pbxFileReferenceSchema>;

type SourceTreeResolution =
  | { readonly kind: "path"; readonly absPath: string }
  | { readonly kind: "skip" }
  | { readonly kind: "invalid" };

function compareUtf8(left: string, right: string): number {
  return Buffer.compare(Buffer.from(left, "utf8"), Buffer.from(right, "utf8"));
}

function resolveRealOrLexical(targetPath: string): string {
  const skipped: string[] = [];
  let current = path.resolve(targetPath);
  while (!existsSync(current)) {
    const parent = path.dirname(current);
    if (parent === current) {
      return path.resolve(targetPath);
    }
    skipped.push(path.basename(current));
    current = parent;
  }
  const base = realpathSync(current);
  return skipped.length === 0 ? base : path.join(base, ...skipped.reverse());
}

function resolveSourceTreePath(
  parentDir: string,
  projectRoot: string,
  sourceTree: string | undefined,
  entryPath: string | undefined
): SourceTreeResolution {
  const tree = sourceTree === undefined || sourceTree === "" ? "<group>" : sourceTree;
  if (tree === "<group>") {
    const resolved = entryPath !== undefined && entryPath !== "" ? path.resolve(parentDir, entryPath) : parentDir;
    return { kind: "path", absPath: resolveRealOrLexical(resolved) };
  }
  if (tree === "SOURCE_ROOT") {
    const resolved = entryPath !== undefined && entryPath !== "" ? path.resolve(projectRoot, entryPath) : projectRoot;
    return { kind: "path", absPath: resolveRealOrLexical(resolved) };
  }
  if (tree === "<absolute>") {
    if (entryPath === undefined || entryPath === "" || !path.isAbsolute(entryPath)) {
      return { kind: "invalid" };
    }
    return { kind: "path", absPath: resolveRealOrLexical(entryPath) };
  }
  if (tree === "SDKROOT" || tree === "BUILT_PRODUCTS_DIR" || tree === "DEVELOPER_DIR") {
    return { kind: "skip" };
  }
  return { kind: "invalid" };
}

/**
 * Parses `plutil -convert json` output for `project.pbxproj` and returns sorted
 * project-relative `.swift` paths reachable from `mainGroup`, or `undefined` if
 * the plist JSON is malformed or contains invalid/cyclic group references.
 */
export function parsePbxprojSwiftSources(jsonText: string, projectDir: string): string[] | undefined {
  let raw: unknown;
  try {
    raw = JSON.parse(jsonText);
  } catch {
    return undefined;
  }

  const parsedDoc = pbxprojDocumentSchema.safeParse(raw);
  if (!parsedDoc.success) {
    return undefined;
  }
  const doc = parsedDoc.data;

  const projects = new Map<string, z.infer<typeof pbxProjectSchema>>();
  const groups = new Map<string, PbxGroup>();
  const files = new Map<string, PbxFileReference>();

  for (const [id, entry] of Object.entries(doc.objects)) {
    if (entry.isa === "PBXProject") {
      const parsed = pbxProjectSchema.safeParse(entry);
      if (!parsed.success) {
        return undefined;
      }
      projects.set(id, parsed.data);
    } else if (entry.isa === "PBXGroup" || entry.isa === "PBXVariantGroup") {
      const parsed = pbxGroupSchema.safeParse(entry);
      if (!parsed.success) {
        return undefined;
      }
      groups.set(id, parsed.data);
    } else if (entry.isa === "PBXFileReference") {
      const parsed = pbxFileReferenceSchema.safeParse(entry);
      if (!parsed.success) {
        return undefined;
      }
      files.set(id, parsed.data);
    }
  }

  const rootProject = projects.get(doc.rootObject);
  if (rootProject === undefined || !groups.has(rootProject.mainGroup)) {
    return undefined;
  }

  const realProjectRoot = resolveRealOrLexical(projectDir);
  const out: string[] = [];
  const activeGroups = new Set<string>();

  const walk = (groupId: string, parentDir: string): boolean => {
    const group = groups.get(groupId);
    if (group === undefined) {
      return false;
    }
    const baseResolution = resolveSourceTreePath(parentDir, realProjectRoot, group.sourceTree, group.path);
    if (baseResolution.kind === "invalid") {
      return false;
    }
    if (baseResolution.kind === "skip") {
      return true;
    }

    activeGroups.add(groupId);
    try {
      for (const childId of group.children) {
        if (groups.has(childId)) {
          if (activeGroups.has(childId) || !walk(childId, baseResolution.absPath)) {
            return false;
          }
          continue;
        }
        const file = files.get(childId);
        if (file === undefined || file.path === undefined || file.path === "") {
          return false;
        }
        const fileResolution = resolveSourceTreePath(
          baseResolution.absPath,
          realProjectRoot,
          file.sourceTree,
          file.path
        );
        if (fileResolution.kind === "invalid") {
          return false;
        }
        if (fileResolution.kind === "skip") {
          continue;
        }
        const rel = path.relative(realProjectRoot, fileResolution.absPath).split(path.sep).join("/");
        if (rel.endsWith(".swift")) {
          out.push(rel);
        }
      }
    } finally {
      activeGroups.delete(groupId);
    }
    return true;
  };

  if (!walk(rootProject.mainGroup, realProjectRoot)) {
    return undefined;
  }

  return out.sort(compareUtf8);
}

/** Collects project-relative `.swift` files under the macOS target source roots in UTF-8 byte order. */
export function collectDiskSwiftSources(projectDir: string): string[] {
  const realProjectRoot = resolveRealOrLexical(projectDir);
  const out: string[] = [];

  const walkDir = (dir: string): void => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        walkDir(full);
      } else if (entry.isFile() && entry.name.endsWith(".swift")) {
        out.push(path.relative(realProjectRoot, full).split(path.sep).join("/"));
      }
    }
  };

  for (const root of SWIFT_SOURCE_ROOTS) {
    const dir = path.join(realProjectRoot, root);
    if (existsSync(dir)) {
      walkDir(dir);
    }
  }

  return out.sort(compareUtf8);
}

/** Returns true iff `Snorlax.xcodeproj/project.pbxproj` matches the Swift source files on disk. */
export function isXcodeprojFresh(projectDir: string): boolean {
  const pbxPath = path.join(projectDir, "Snorlax.xcodeproj", "project.pbxproj");
  let jsonText: string;
  try {
    jsonText = execFileSync("plutil", ["-convert", "json", "-o", "-", pbxPath], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"]
    });
  } catch {
    return false;
  }

  const pbxSources = parsePbxprojSwiftSources(jsonText, projectDir);
  if (pbxSources === undefined) {
    return false;
  }
  const diskSources = collectDiskSwiftSources(projectDir);
  if (pbxSources.length !== diskSources.length) {
    return false;
  }
  return pbxSources.every((value, index) => value === diskSources[index]);
}
