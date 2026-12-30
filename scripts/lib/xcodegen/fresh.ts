import type { Buffer } from "node:buffer";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import path from "node:path";

import * as z from "zod/mini";

import {
  type DiskWalkContext,
  type ParentState,
  canonicalizeExistingDir,
  collectSwiftFilesInDirectory,
  compareUtf8,
  isNotFoundError,
  resolveSourceTreePath,
  statIfPresent
} from "./disk.ts";

const SWIFT_SOURCE_ROOTS = ["Snorlax", "SnorlaxWidget", "Launcher", "SnorlaxKit/Tests/SnorlaxKitTests"] as const;

export const STALE_EXIT_CODE = 10;

export type XcodeprojFreshness = "fresh" | "stale";

const rawObjectSchema = z.looseObject({ isa: z.string() });
const pbxprojDocumentSchema = z.object({ rootObject: z.string(), objects: z.record(z.string(), rawObjectSchema) });
const pbxProjectSchema = z.object({ isa: z.literal("PBXProject"), mainGroup: z.string() });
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
const pbxReferenceProxySchema = z.object({
  isa: z.literal("PBXReferenceProxy"),
  path: z.optional(z.string()),
  sourceTree: z.optional(z.string())
});
const pbxSynchronizedRootGroupSchema = z.object({
  isa: z.literal("PBXFileSystemSynchronizedRootGroup"),
  path: z.optional(z.string()),
  sourceTree: z.optional(z.string()),
  exceptions: z.optional(z.array(z.string())),
  explicitFolders: z.optional(z.array(z.string()))
});
const pbxSynchronizedExceptionSetSchema = z.object({
  isa: z.enum([
    "PBXFileSystemSynchronizedBuildFileExceptionSet",
    "PBXFileSystemSynchronizedGroupBuildPhaseMembershipExceptionSet"
  ]),
  membershipExceptions: z.optional(z.array(z.string()))
});

type PbxGroup = z.infer<typeof pbxGroupSchema>;
type PbxFileReference = z.infer<typeof pbxFileReferenceSchema>;
type PbxSynchronizedRootGroup = z.infer<typeof pbxSynchronizedRootGroupSchema>;

interface PbxIndex {
  readonly mainGroup: string;
  readonly groups: Map<string, PbxGroup>;
  readonly files: Map<string, PbxFileReference>;
  readonly referenceProxies: Set<string>;
  readonly syncGroups: Map<string, PbxSynchronizedRootGroup>;
  readonly syncExceptionSets: Set<string>;
}

interface ParsedPbxprojSources {
  readonly sources: string[];
  readonly excludedDirs: Set<string>;
}

function indexPbxObjects(jsonText: string): PbxIndex | undefined {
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

  const projects = new Map<string, z.infer<typeof pbxProjectSchema>>();
  const groups = new Map<string, PbxGroup>();
  const files = new Map<string, PbxFileReference>();
  const referenceProxies = new Set<string>();
  const syncGroups = new Map<string, PbxSynchronizedRootGroup>();
  const syncExceptionSets = new Set<string>();

  const register = (id: string, entry: z.infer<typeof rawObjectSchema>): boolean => {
    switch (entry.isa) {
      case "PBXProject": {
        const parsed = pbxProjectSchema.safeParse(entry);
        return parsed.success && (projects.set(id, parsed.data), true);
      }
      case "PBXGroup":
      case "PBXVariantGroup":
      case "XCVersionGroup": {
        const parsed = pbxGroupSchema.safeParse(entry);
        return parsed.success && (groups.set(id, parsed.data), true);
      }
      case "PBXFileReference": {
        const parsed = pbxFileReferenceSchema.safeParse(entry);
        return parsed.success && (files.set(id, parsed.data), true);
      }
      case "PBXReferenceProxy": {
        const parsed = pbxReferenceProxySchema.safeParse(entry);
        return parsed.success && (referenceProxies.add(id), true);
      }
      case "PBXFileSystemSynchronizedRootGroup": {
        const parsed = pbxSynchronizedRootGroupSchema.safeParse(entry);
        return parsed.success && (syncGroups.set(id, parsed.data), true);
      }
      case "PBXFileSystemSynchronizedBuildFileExceptionSet":
      case "PBXFileSystemSynchronizedGroupBuildPhaseMembershipExceptionSet": {
        const parsed = pbxSynchronizedExceptionSetSchema.safeParse(entry);
        return parsed.success && (syncExceptionSets.add(id), true);
      }
      default:
        return true;
    }
  };

  for (const [id, entry] of Object.entries(parsedDoc.data.objects)) {
    if (!register(id, entry)) {
      return undefined;
    }
  }
  const rootProject = projects.get(parsedDoc.data.rootObject);
  if (rootProject === undefined || !groups.has(rootProject.mainGroup)) {
    return undefined;
  }
  return { mainGroup: rootProject.mainGroup, groups, files, referenceProxies, syncGroups, syncExceptionSets };
}

function visitSyncGroup(
  syncGroup: PbxSynchronizedRootGroup,
  index: PbxIndex,
  baseResolution: ParentState,
  realProjectRoot: string,
  out: string[],
  excludedDirs: Set<string>
): boolean {
  if ((syncGroup.exceptions ?? []).some((exceptionId) => !index.syncExceptionSets.has(exceptionId))) {
    return false;
  }
  const resolution = resolveSourceTreePath(baseResolution, realProjectRoot, syncGroup.sourceTree, syncGroup.path);
  if (resolution.kind === "invalid" || resolution.kind === "unknown-tree") {
    return false;
  }
  if (resolution.kind === "excluded-tree") {
    return true;
  }
  if (statIfPresent(resolution.absPath)?.isDirectory() !== true) {
    return false;
  }
  const groupExcluded = new Set(
    (syncGroup.explicitFolders ?? []).map((relFolder) => path.resolve(resolution.absPath, relFolder))
  );
  for (const absFolder of groupExcluded) {
    excludedDirs.add(absFolder);
  }
  // Start with an empty active set so a root-level sync group (`path: "."` or omitted) is still traversed.
  collectSwiftFilesInDirectory(resolution.absPath, {
    realProjectRoot,
    activeRealDirs: new Set(),
    out,
    excludedDirs: groupExcluded
  });
  return true;
}

function visitFileReference(
  file: PbxFileReference | undefined,
  baseResolution: ParentState,
  realProjectRoot: string,
  out: string[]
): boolean {
  if (file === undefined || file.path === undefined || file.path === "") {
    return false;
  }
  // Ignore non-Swift resources before resolving sourceTree so custom build-setting resource paths stay valid.
  if (!file.path.endsWith(".swift")) {
    return true;
  }
  const resolution = resolveSourceTreePath(baseResolution, realProjectRoot, file.sourceTree, file.path);
  if (resolution.kind === "invalid" || resolution.kind === "unknown-tree") {
    return false;
  }
  if (resolution.kind === "excluded-tree") {
    return true;
  }
  const rel = path.relative(realProjectRoot, resolution.absPath).split(path.sep).join("/");
  if (rel.endsWith(".swift")) {
    out.push(rel);
  }
  return true;
}

function inspectPbxprojSwiftSources(jsonText: string, projectDir: string): ParsedPbxprojSources | undefined {
  const index = indexPbxObjects(jsonText);
  if (index === undefined) {
    return undefined;
  }
  const realProjectRoot = canonicalizeExistingDir(projectDir);
  const out: string[] = [];
  const excludedDirs = new Set<string>();
  const activeGroups = new Set<string>();

  const walk = (groupId: string, parent: ParentState): boolean => {
    const group = index.groups.get(groupId);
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
        if (index.groups.has(childId)) {
          if (activeGroups.has(childId) || !walk(childId, baseResolution)) {
            return false;
          }
          continue;
        }
        if (index.referenceProxies.has(childId)) {
          continue;
        }
        const syncGroup = index.syncGroups.get(childId);
        const ok =
          syncGroup !== undefined
            ? visitSyncGroup(syncGroup, index, baseResolution, realProjectRoot, out, excludedDirs)
            : visitFileReference(index.files.get(childId), baseResolution, realProjectRoot, out);
        if (!ok) {
          return false;
        }
      }
    } finally {
      activeGroups.delete(groupId);
    }
    return true;
  };

  return walk(index.mainGroup, { kind: "path", absPath: realProjectRoot })
    ? { sources: out.sort(compareUtf8), excludedDirs }
    : undefined;
}

/**
 * Parses `plutil -convert json` output for `project.pbxproj` and returns sorted
 * project-relative `.swift` paths reachable from `mainGroup`, or `undefined` if
 * the plist JSON is malformed or contains invalid/cyclic group references.
 */
export function parsePbxprojSwiftSources(jsonText: string, projectDir: string): string[] | undefined {
  return inspectPbxprojSwiftSources(jsonText, projectDir)?.sources;
}

/** Collects project-relative `.swift` files (including symlinks, matching XcodeGen's opaque rules) in UTF-8 byte order. */
export function collectDiskSwiftSources(projectDir: string, excludedDirs?: ReadonlySet<string>): string[] {
  const realProjectRoot = canonicalizeExistingDir(projectDir);
  const out: string[] = [];
  const ctx: DiskWalkContext = {
    realProjectRoot,
    activeRealDirs: new Set([realProjectRoot]),
    out,
    excludedDirs
  };
  for (const root of SWIFT_SOURCE_ROOTS) {
    const dir = path.join(realProjectRoot, root);
    if (statIfPresent(dir)?.isDirectory() === true) {
      collectSwiftFilesInDirectory(dir, ctx);
    }
  }
  return out.sort(compareUtf8);
}

/**
 * Checks whether `Snorlax.xcodeproj/project.pbxproj` matches Swift sources on disk.
 * Returns `"stale"` when missing, corrupt, or out of sync; throws on environment/read/tool errors.
 */
export function checkXcodeprojFreshness(projectDir: string): XcodeprojFreshness {
  const projectStat = statIfPresent(projectDir);
  if (projectStat?.isDirectory() !== true) {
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
  const parsed = inspectPbxprojSwiftSources(converted.stdout.toString("utf8"), projectDir);
  if (parsed === undefined) {
    return "stale";
  }
  const diskSources = collectDiskSwiftSources(projectDir, parsed.excludedDirs);
  return parsed.sources.length === diskSources.length &&
    parsed.sources.every((value, index) => value === diskSources[index])
    ? "fresh"
    : "stale";
}
