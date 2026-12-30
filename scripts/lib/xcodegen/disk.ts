import { Buffer } from "node:buffer";
import { readdirSync, realpathSync, statSync } from "node:fs";
import path from "node:path";

import * as z from "zod/mini";

// Empirically verified opaque directory extensions in XcodeGen 2.49.1 (case-sensitive; `.orig` and `.DS_Store`
// are traversed as normal groups, and `.swiftpm`/`.rkassets` are traversed as source directories).
const XCODEGEN_SKIPPED_DIR_EXTENSIONS: ReadonlySet<string> = new Set([
  ".S",
  ".app",
  ".appex",
  ".atlas",
  ".bundle",
  ".c",
  ".cc",
  ".cp",
  ".cpp",
  ".cxx",
  ".dSYM",
  ".def",
  ".dext",
  ".docc",
  ".framework",
  ".gyb",
  ".h",
  ".hh",
  ".hpp",
  ".htmld",
  ".icon",
  ".iconset",
  ".iig",
  ".imagecatalog",
  ".intentdefinition",
  ".ipp",
  ".kext",
  ".m",
  ".mdimporter",
  ".metal",
  ".mlmodel",
  ".mlmodelc",
  ".mlpackage",
  ".mm",
  ".mpkg",
  ".nib",
  ".octest",
  ".pkg",
  ".playground",
  ".pluginkit",
  ".rcproject",
  ".rtfd",
  ".scnassets",
  ".scncache",
  ".storekit",
  ".storyboardc",
  ".swift",
  ".swiftcrossimport",
  ".systemextension",
  ".tpp",
  ".xcassets",
  ".xcclassmodel",
  ".xcdatamodel",
  ".xcdatamodeld",
  ".xcframework",
  ".xcmappingmodel",
  ".xcodeproj",
  ".xcplaygroundpage",
  ".xcstickers",
  ".xcstrings",
  ".xctest",
  ".xcworkspace",
  ".xpc"
]);

const errnoSchema = z.object({ code: z.string() });

export type ParentState =
  | { readonly kind: "path"; readonly absPath: string }
  | { readonly kind: "excluded-tree" }
  | { readonly kind: "unknown-tree" };

export type SourceTreeResolution = ParentState | { readonly kind: "invalid" };

export interface DiskWalkContext {
  readonly realProjectRoot: string;
  readonly activeRealDirs: Set<string>;
  readonly out: string[];
  readonly excludedDirs: ReadonlySet<string> | undefined;
}

export function compareUtf8(left: string, right: string): number {
  return Buffer.compare(Buffer.from(left, "utf8"), Buffer.from(right, "utf8"));
}

function isXcodegenSkippedDirectory(name: string): boolean {
  const ext = path.extname(name);
  return ext.length > 0 && XCODEGEN_SKIPPED_DIR_EXTENSIONS.has(ext);
}

export function isNotFoundError(error: unknown): boolean {
  const parsed = errnoSchema.safeParse(error);
  return parsed.success && parsed.data.code === "ENOENT";
}

function isMissingTargetError(error: unknown): boolean {
  const parsed = errnoSchema.safeParse(error);
  return (
    parsed.success && (parsed.data.code === "ENOENT" || parsed.data.code === "ENOTDIR" || parsed.data.code === "ELOOP")
  );
}

function realpathIfPresent(targetPath: string): string | undefined {
  try {
    return realpathSync(targetPath);
  } catch (error: unknown) {
    if (isMissingTargetError(error)) {
      return undefined;
    }
    throw error;
  }
}

export function statIfPresent(targetPath: string): ReturnType<typeof statSync> | undefined {
  try {
    return statSync(targetPath);
  } catch (error: unknown) {
    if (isMissingTargetError(error)) {
      return undefined;
    }
    throw error;
  }
}

export function canonicalizeExistingDir(dirPath: string): string {
  const resolved = path.resolve(dirPath);
  return realpathIfPresent(resolved) ?? resolved;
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

  if (prefix === realProjectRoot || realpathIfPresent(prefix) === realProjectRoot) {
    return path.join(realProjectRoot, ...segments);
  }
  for (const [index, segment] of segments.entries()) {
    prefix = path.join(prefix, segment);
    if (prefix === realProjectRoot || realpathIfPresent(prefix) === realProjectRoot) {
      return path.join(realProjectRoot, ...segments.slice(index + 1));
    }
  }
  return resolved;
}

export function resolveSourceTreePath(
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
    return entryPath !== undefined && entryPath !== ""
      ? { kind: "path", absPath: path.resolve(parent.absPath, entryPath) }
      : parent;
  }
  if (tree === "SOURCE_ROOT" || tree === "PROJECT_DIR" || tree === "SRCROOT") {
    const absPath = entryPath !== undefined && entryPath !== "" ? path.resolve(projectRoot, entryPath) : projectRoot;
    return { kind: "path", absPath };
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

function shouldDescend(name: string, fullPath: string, excludedDirs?: ReadonlySet<string>): boolean {
  return !isXcodegenSkippedDirectory(name) && !(excludedDirs?.has(fullPath) ?? false);
}

export function collectSwiftFilesInDirectory(dir: string, ctx: DiskWalkContext): void {
  const realDir = realpathSync(dir);
  if (ctx.activeRealDirs.has(realDir)) {
    return;
  }
  ctx.activeRealDirs.add(realDir);
  try {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      const symlinkStat = entry.isSymbolicLink() ? statIfPresent(full) : undefined;
      const isDir = entry.isSymbolicLink() ? symlinkStat?.isDirectory() === true : entry.isDirectory();
      const isFile = entry.isSymbolicLink() ? symlinkStat?.isFile() === true : entry.isFile();
      if (isDir) {
        if (shouldDescend(entry.name, full, ctx.excludedDirs)) {
          collectSwiftFilesInDirectory(full, ctx);
        }
      } else if (isFile && entry.name.endsWith(".swift")) {
        ctx.out.push(path.relative(ctx.realProjectRoot, full).split(path.sep).join("/"));
      }
    }
  } finally {
    ctx.activeRealDirs.delete(realDir);
  }
}
