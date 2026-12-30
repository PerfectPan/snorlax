import { Buffer } from "node:buffer";
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, realpathSync, statSync } from "node:fs";
import path from "node:path";

import * as z from "zod/mini";

const SWIFT_SOURCE_ROOTS = ["Snorlax", "SnorlaxWidget", "Launcher", "SnorlaxKit/Tests/SnorlaxKitTests"] as const;

const OPAQUE_DIRECTORY_EXTENSIONS: ReadonlySet<string> = new Set([
  ".app",
  ".appex",
  ".artifactbundle",
  ".atlas",
  ".bundle",
  ".dext",
  ".docc",
  ".dsym",
  ".extensionkit",
  ".framework",
  ".htmld",
  ".icon",
  ".iconset",
  ".imagecatalog",
  ".kext",
  ".mdimporter",
  ".mlmodelc",
  ".mlpackage",
  ".mpkg",
  ".nib",
  ".octest",
  ".pkg",
  ".playground",
  ".pluginkit",
  ".qlgenerator",
  ".realitycomposerpro",
  ".rkassets",
  ".rtfd",
  ".savedsearch",
  ".saver",
  ".scnassets",
  ".scncache",
  ".service",
  ".spotlight-v100",
  ".storyboardc",
  ".swiftcrossimport",
  ".swiftpm",
  ".systemextension",
  ".xcassets",
  ".xcclassmodel",
  ".xcdatamodel",
  ".xcdatamodeld",
  ".xcframework",
  ".xcmappingmodel",
  ".xcodeproj",
  ".xcplayground",
  ".xcplaygroundpage",
  ".xcstickers",
  ".xctest",
  ".xcworkspace",
  ".xpc"
]);

export const STALE_EXIT_CODE = 10;

export type XcodeprojFreshness = "fresh" | "stale";

const errnoSchema = z.object({
  code: z.string()
});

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
  isa: z.enum(["PBXGroup", "PBXVariantGroup", "XCVersionGroup"]),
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

type ParentState =
  | { readonly kind: "path"; readonly absPath: string }
  | { readonly kind: "excluded-tree" }
  | { readonly kind: "unknown-tree" };

type SourceTreeResolution = ParentState | { readonly kind: "invalid" };

function compareUtf8(left: string, right: string): number {
  return Buffer.compare(Buffer.from(left, "utf8"), Buffer.from(right, "utf8"));
}

function isOpaquePackageDirectory(name: string): boolean {
  const ext = path.extname(name).toLowerCase();
  return ext.length > 0 && OPAQUE_DIRECTORY_EXTENSIONS.has(ext);
}

function isNotFoundError(error: unknown): boolean {
  const parsed = errnoSchema.safeParse(error);
  return parsed.success && parsed.data.code === "ENOENT";
}

function canonicalizeExistingDir(dirPath: string): string {
  const resolved = path.resolve(dirPath);
  return existsSync(resolved) ? realpathSync(resolved) : resolved;
}

/**
 * Matches an absolute path against `realProjectRoot` from the outermost prefix
 * down so intra-project symlink tails (which govern target membership) stay lexical.
 */
function normalizeAbsoluteAgainstProjectRoot(absEntryPath: string, realProjectRoot: string): string {
  const resolved = path.resolve(absEntryPath);
  const parsedRoot = path.parse(resolved).root;
  const segments = resolved
    .slice(parsedRoot.length)
    .split(path.sep)
    .filter((segment) => segment.length > 0);
  let prefix = parsedRoot;

  if (prefix === realProjectRoot || (existsSync(prefix) && realpathSync(prefix) === realProjectRoot)) {
    return path.join(realProjectRoot, ...segments);
  }
  for (const [index, segment] of segments.entries()) {
    prefix = path.join(prefix, segment);
    if (prefix === realProjectRoot || (existsSync(prefix) && realpathSync(prefix) === realProjectRoot)) {
      return path.join(realProjectRoot, ...segments.slice(index + 1));
    }
  }
  return resolved;
}

function resolveSourceTreePath(
  parent: ParentState,
  projectRoot: string,
  sourceTree: string | undefined,
  entryPath: string | undefined
): SourceTreeResolution {
  const tree = sourceTree === undefined || sourceTree === "" ? "<group>" : sourceTree;
  if (tree === "<group>") {
    if (parent.kind !== "path") {
      return parent;
    }
    if (entryPath !== undefined && entryPath !== "") {
      return { kind: "path", absPath: path.resolve(parent.absPath, entryPath) };
    }
    return parent;
  }
  if (tree === "SOURCE_ROOT" || tree === "PROJECT_DIR" || tree === "SRCROOT") {
    if (entryPath !== undefined && entryPath !== "") {
      return { kind: "path", absPath: path.resolve(projectRoot, entryPath) };
    }
    return { kind: "path", absPath: projectRoot };
  }
  if (tree === "<absolute>") {
    if (entryPath === undefined || entryPath === "" || !path.isAbsolute(entryPath)) {
      return { kind: "invalid" };
    }
    return { kind: "path", absPath: normalizeAbsoluteAgainstProjectRoot(entryPath, projectRoot) };
  }
  if (tree === "SDKROOT" || tree === "BUILT_PRODUCTS_DIR" || tree === "DEVELOPER_DIR") {
    return { kind: "excluded-tree" };
  }
  return { kind: "unknown-tree" };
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
    } else if (entry.isa === "PBXGroup" || entry.isa === "PBXVariantGroup" || entry.isa === "XCVersionGroup") {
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

  const realProjectRoot = canonicalizeExistingDir(projectDir);
  const out: string[] = [];
  const activeGroups = new Set<string>();

  const walk = (groupId: string, parent: ParentState): boolean => {
    const group = groups.get(groupId);
    if (group === undefined) {
      return false;
    }
    const baseResolution = resolveSourceTreePath(parent, realProjectRoot, group.sourceTree, group.path);
    if (baseResolution.kind === "invalid") {
      return false;
    }

    activeGroups.add(groupId);
    try {
      for (const childId of group.children) {
        if (groups.has(childId)) {
          if (activeGroups.has(childId) || !walk(childId, baseResolution)) {
            return false;
          }
          continue;
        }
        const file = files.get(childId);
        if (file === undefined || file.path === undefined || file.path === "") {
          return false;
        }
        // Ignore non-Swift resources before resolving sourceTree so custom build-setting resource paths stay valid.
        if (!file.path.endsWith(".swift")) {
          continue;
        }
        const fileResolution = resolveSourceTreePath(baseResolution, realProjectRoot, file.sourceTree, file.path);
        if (fileResolution.kind === "invalid" || fileResolution.kind === "unknown-tree") {
          return false;
        }
        if (fileResolution.kind === "excluded-tree") {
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

  if (!walk(rootProject.mainGroup, { kind: "path", absPath: realProjectRoot })) {
    return undefined;
  }

  return out.sort(compareUtf8);
}

/** Collects project-relative `.swift` files (including symlinks, skipping opaque bundles) in UTF-8 byte order. */
export function collectDiskSwiftSources(projectDir: string): string[] {
  const realProjectRoot = canonicalizeExistingDir(projectDir);
  const out: string[] = [];
  const activeRealDirs = new Set<string>([realProjectRoot]);

  const enterDir = (dir: string): void => {
    const realDir = realpathSync(dir);
    if (activeRealDirs.has(realDir)) {
      return;
    }
    activeRealDirs.add(realDir);
    try {
      for (const entry of readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) {
          if (!isOpaquePackageDirectory(entry.name)) {
            enterDir(full);
          }
        } else if (entry.isFile() && entry.name.endsWith(".swift")) {
          out.push(path.relative(realProjectRoot, full).split(path.sep).join("/"));
        } else if (entry.isSymbolicLink()) {
          let targetStat;
          try {
            targetStat = statSync(full);
          } catch {
            continue;
          }
          if (targetStat.isFile() && entry.name.endsWith(".swift")) {
            out.push(path.relative(realProjectRoot, full).split(path.sep).join("/"));
          } else if (targetStat.isDirectory() && !isOpaquePackageDirectory(entry.name)) {
            enterDir(full);
          }
        }
      }
    } finally {
      activeRealDirs.delete(realDir);
    }
  };

  for (const root of SWIFT_SOURCE_ROOTS) {
    const dir = path.join(realProjectRoot, root);
    let rootStat;
    try {
      rootStat = statSync(dir);
    } catch (error: unknown) {
      if (isNotFoundError(error)) {
        continue;
      }
      throw error;
    }
    if (rootStat.isDirectory()) {
      enterDir(dir);
    }
  }

  return out.sort(compareUtf8);
}

/**
 * Checks whether `Snorlax.xcodeproj/project.pbxproj` matches Swift sources on disk.
 * Returns `"stale"` when missing, corrupt, or out of sync; throws on environment/read/tool errors.
 */
export function checkXcodeprojFreshness(projectDir: string): XcodeprojFreshness {
  let projectStat;
  try {
    projectStat = statSync(projectDir);
  } catch (error: unknown) {
    if (isNotFoundError(error)) {
      throw new Error(`project directory does not exist: ${projectDir}`);
    }
    throw error;
  }
  if (!projectStat.isDirectory()) {
    throw new Error(`project directory does not exist: ${projectDir}`);
  }

  const pbxPath = path.join(projectDir, "Snorlax.xcodeproj", "project.pbxproj");
  let pbxBytes: Buffer;
  try {
    pbxBytes = readFileSync(pbxPath);
  } catch (error: unknown) {
    if (isNotFoundError(error)) {
      return "stale";
    }
    const detail = error instanceof Error ? error.message : String(error);
    throw new Error(`failed to read ${pbxPath}: ${detail}`);
  }

  const converted = spawnSync("plutil", ["-convert", "json", "-o", "-", "-"], {
    input: pbxBytes,
    maxBuffer: Number.POSITIVE_INFINITY,
    stdio: ["pipe", "pipe", "pipe"]
  });
  if (converted.error !== undefined) {
    throw new Error(`failed to execute plutil: ${converted.error.message}`);
  }
  if (converted.signal !== null) {
    throw new Error(`plutil terminated by signal ${converted.signal}`);
  }
  if (converted.status !== 0) {
    return "stale";
  }

  const pbxSources = parsePbxprojSwiftSources(converted.stdout.toString("utf8"), projectDir);
  if (pbxSources === undefined) {
    return "stale";
  }
  const diskSources = collectDiskSwiftSources(projectDir);
  if (pbxSources.length !== diskSources.length) {
    return "stale";
  }
  return pbxSources.every((value, index) => value === diskSources[index]) ? "fresh" : "stale";
}
