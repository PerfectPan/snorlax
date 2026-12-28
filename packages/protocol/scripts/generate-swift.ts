import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import * as z from "zod/mini";

/**
 * Generates Swift `Codable` types from the committed JSON Schemas.
 *
 * quicktype names a repeated object after one of its properties, and it does not merge copies that
 * live in different places. Window totals are rewritten to one `$ref` before quicktype runs, and
 * objects whose Swift name would otherwise be unstable (`Error`, `PurpleSync`, `Last30D`) get a
 * JSON Schema `title`. Both transforms are derived from `schema/*.json`; the committed schemas stay
 * the zod export. Dates stay strings so a plain `JSONDecoder` accepts the fixtures.
 */

const packageRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const repoRoot = join(packageRoot, "..", "..");
const schemaDir = join(packageRoot, "schema");
const outputPath = join(repoRoot, "apps/macos/SnorlaxKit/Sources/SnorlaxKit/Generated/Protocol.swift");

const jsonValue = z.json();
type Json = z.output<typeof jsonValue>;
const jsonObjectSchema = z.record(z.string(), jsonValue);
type JsonObject = z.output<typeof jsonObjectSchema>;

interface SharedDef {
  readonly name: string;
  readonly keys: readonly string[];
}

const sharedDefs: readonly SharedDef[] = [
  {
    name: "WindowTotal",
    keys: [
      "cacheReadTokens",
      "cacheWriteTokens",
      "costUsd",
      "durationMs",
      "inputTokens",
      "outputTokens",
      "reasoningTokens",
      "requests",
      "sessions",
      "timedOutputTokens",
      "timedRequests",
      "tokens",
      "unpricedRequests"
    ]
  },
  {
    name: "Daily",
    keys: ["costUsd", "date", "requests", "tokens", "unpricedRequests"]
  },
  {
    name: "HourlyToday",
    keys: ["costUsd", "hour", "requests", "tokens"]
  },
  {
    name: "HourlyProfileEntry",
    keys: ["costUsd", "hourOfDay", "requests", "tokens"]
  },
  {
    name: "QuotaWindow",
    keys: [
      "group",
      "id",
      "label",
      "limit",
      "remaining",
      "remainingPercent",
      "resetsAt",
      "unit",
      "used",
      "usedPercent",
      "windowSeconds"
    ]
  },
  {
    name: "QuotaBalance",
    keys: ["available", "granted", "id", "limit", "remaining", "toppedUp", "unit", "unlimited"]
  },
  {
    name: "DeviceQuota",
    keys: [
      "accountKey",
      "balances",
      "deviceId",
      "errorCode",
      "label",
      "observedAt",
      "plan",
      "provider",
      "status",
      "windows"
    ]
  }
];

/** Titles keyed by schema file name, then by the `/`-joined path of the object. */
const titles: Readonly<Record<string, Readonly<Record<string, string>>>> = {
  failure: { "properties/error": "FailureError" },
  snapshot: {
    "properties/breakdown/items": "BreakdownEntry",
    "properties/status": "SnapshotStatus",
    "properties/status/properties/sync": "SnapshotSync"
  },
  status: { "properties/sync": "StatusSync" },
  "refresh-result": { "properties/sync": "RefreshSync" },
  "quota-result": {
    "properties/targets/items": "QuotaTarget"
  }
};

const asObject = (value: Json): JsonObject | undefined => {
  if (Array.isArray(value)) {
    return undefined;
  }
  const parsed = z.safeParse(jsonObjectSchema, value);
  if (!parsed.success) {
    return undefined;
  }
  return parsed.data;
};

const matchSharedDef = (value: JsonObject): SharedDef | undefined => {
  if (value.type !== "object") {
    return undefined;
  }
  const rawProperties = value.properties;
  if (rawProperties === undefined) {
    return undefined;
  }
  const properties = asObject(rawProperties);
  if (properties === undefined) {
    return undefined;
  }
  const keys = Object.keys(properties).sort();
  return sharedDefs.find(
    (def) => keys.length === def.keys.length && def.keys.every((key, index) => key === keys[index])
  );
};

const ENUM_TITLES: Readonly<Record<string, string>> = {
  state: "SyncState",
  provider: "QuotaProvider",
  region: "QuotaRegion",
  errorCode: "QuotaErrorCode"
};

const enumTitle = (last: string | undefined, values: readonly unknown[]): string | undefined => {
  if (last === undefined) {
    return undefined;
  }
  const direct = ENUM_TITLES[last];
  if (direct !== undefined) {
    return direct;
  }
  if (last === "kind" && values.includes("cli")) {
    return "QuotaTargetKind";
  }
  if (last === "unit") {
    return values.includes("CNY") ? "QuotaBalanceUnit" : "QuotaUnit";
  }
  if (last === "status" && values.includes("unsupported")) {
    return "QuotaStatus";
  }
  return undefined;
};

const withTitle = (node: JsonObject, fileName: string, path: readonly string[]): JsonObject => {
  const fromTable = titles[fileName]?.[path.join("/")];
  const title = Array.isArray(node.enum) ? (enumTitle(path.at(-1), node.enum) ?? fromTable) : fromTable;
  if (title === undefined || node.title !== undefined) {
    return node;
  }
  return { ...node, title };
};

/**
 * Shares repeated object definitions through `$ref` and stamps titles. The rest of the document is
 * unchanged, so quicktype still sees the committed field set.
 */
const prepareSchema = (document: Json, fileName: string): Json => {
  const captured = new Map<string, JsonObject>();
  const walk = (node: Json, path: readonly string[]): Json => {
    if (Array.isArray(node)) {
      return node.map((item, index) => walk(item, [...path, String(index)]));
    }
    const object = asObject(node);
    if (object === undefined) {
      return node;
    }
    const next: JsonObject = {};
    for (const [key, value] of Object.entries(object)) {
      next[key] = walk(value, [...path, key]);
    }
    const titled = withTitle(next, fileName, path);
    const matched = matchSharedDef(titled);
    if (matched !== undefined) {
      if (!captured.has(matched.name)) {
        captured.set(matched.name, titled);
      }
      return { $ref: `#/$defs/${matched.name}` };
    }
    return titled;
  };
  const transformed = walk(document, []);
  if (captured.size === 0) {
    return transformed;
  }
  const root = asObject(transformed);
  if (root === undefined) {
    return transformed;
  }
  const defs: JsonObject = {};
  for (const [name, schema] of captured.entries()) {
    defs[name] = { ...schema, title: name };
  }
  return { ...root, $defs: defs };
};

const readSchema = (fileName: string): Json => {
  const parsed: unknown = JSON.parse(readFileSync(join(schemaDir, fileName), "utf8"));
  return z.parse(jsonValue, parsed);
};

const header = `// Generated by packages/protocol/scripts/generate-swift.ts from packages/protocol/schema.
// Do not edit. Change the JSON Schemas and run \`pnpm --filter @rivus/snorlax-protocol run generate:swift\`.
`;

const hashableNote =
  "\n//\n// Hashable or Equatable:\n// The compiler will not be able to synthesize the implementation of Hashable or Equatable\n// for types that require the use of JSONAny, nor will the implementation of Hashable be\n// synthesized for types that have collections (such as arrays or dictionaries).\n";

const finishSwift = (generated: string): string => {
  const foundation = generated.indexOf("import Foundation");
  if (foundation < 0) {
    throw new Error("quicktype output has no Foundation import");
  }
  const body = generated
    .slice(foundation)
    .replaceAll(hashableNote, "\n")
    .replace(/\n{3,}/g, "\n\n");
  return `${header}\n${body.trimEnd()}\n`;
};

const schemaFiles = readdirSync(schemaDir)
  .filter((name) => name.endsWith(".json"))
  .sort();
if (schemaFiles.length === 0) {
  throw new Error(`no JSON Schemas in ${schemaDir}`);
}

const preparedByName = new Map<string, JsonObject>();
for (const fileName of schemaFiles) {
  const document = asObject(prepareSchema(readSchema(fileName), fileName.replace(/\.json$/, "")));
  if (document === undefined) {
    throw new Error(`${fileName} does not prepare into a schema object`);
  }
  preparedByName.set(fileName, document);
}

/**
 * `snapshot --json` wraps the snapshot (SnapshotOutput). quicktype cannot merge two copies of a named
 * type living in different documents, so the wrapper's `snapshot` property becomes a `$ref` to the
 * prepared snapshot schema injected under `$defs`, and snapshot.json is not fed as its own source:
 * one document carries Snapshot, SnapshotOutput and WindowTotal, and every Swift name stays stable.
 */
const snapshotDoc = preparedByName.get("snapshot.json");
const wrapperDoc = preparedByName.get("snapshot-output.json");
if (snapshotDoc !== undefined && wrapperDoc !== undefined) {
  const objectField = (value: Json | undefined): JsonObject => (value === undefined ? {} : (asObject(value) ?? {}));
  const { $defs, ...snapshotRoot } = snapshotDoc;
  preparedByName.set("snapshot-output.json", {
    ...wrapperDoc,
    properties: { ...objectField(wrapperDoc.properties), snapshot: { $ref: "#/$defs/Snapshot" } },
    $defs: { ...objectField($defs), Snapshot: snapshotRoot }
  });
  preparedByName.delete("snapshot.json");
}

/** Rewrite repeated quota `$defs` in other documents to `snapshot-output.json` so quicktype emits one Swift type per concept. */
const SHARED_QUOTA_DEFS = new Set(["DeviceQuota", "QuotaWindow", "QuotaBalance"]);
const rewriteQuotaRefs = (node: Json): Json => {
  if (Array.isArray(node)) {
    return node.map(rewriteQuotaRefs);
  }
  const object = asObject(node);
  if (object === undefined) {
    return node;
  }
  const ref = object.$ref;
  if (typeof ref === "string" && ref.startsWith("#/$defs/")) {
    const defName = ref.slice("#/$defs/".length);
    if (SHARED_QUOTA_DEFS.has(defName)) {
      return { $ref: `snapshot-output.json#/$defs/${defName}` };
    }
  }
  const next: JsonObject = {};
  for (const [key, value] of Object.entries(object)) {
    next[key] = rewriteQuotaRefs(value);
  }
  return next;
};
for (const docName of ["status.json", "quota-result.json"] as const) {
  const doc = preparedByName.get(docName);
  if (doc === undefined) {
    continue;
  }
  const { $defs, ...rest } = doc;
  const defsObj = $defs === undefined ? {} : (asObject($defs) ?? {});
  const remainingDefs: JsonObject = {};
  for (const [name, schema] of Object.entries(defsObj)) {
    if (!SHARED_QUOTA_DEFS.has(name)) {
      remainingDefs[name] = rewriteQuotaRefs(schema);
    }
  }
  const rewritten = asObject(rewriteQuotaRefs(rest)) ?? rest;
  preparedByName.set(
    docName,
    Object.keys(remainingDefs).length > 0 ? { ...rewritten, $defs: remainingDefs } : rewritten
  );
}

const tempDir = mkdtempSync(join(tmpdir(), "snorlax-swift-"));
try {
  const sources: string[] = [];
  for (const [fileName, prepared] of [...preparedByName.entries()].sort(([a], [b]) => a.localeCompare(b))) {
    const source = join(tempDir, fileName);
    writeFileSync(source, JSON.stringify(prepared));
    sources.push(source);
  }
  const quicktype = join(packageRoot, "node_modules/.bin/quicktype");
  const result = spawnSync(
    quicktype,
    [
      "--src-lang",
      "schema",
      "--lang",
      "swift",
      "--no-initializers",
      "--struct-or-class",
      "struct",
      "--access-level",
      "public",
      "--protocol",
      "equatable",
      "--sendable",
      "--no-date-times",
      "--alphabetize-properties",
      "--acronym-style",
      "original",
      "--telemetry",
      "disable",
      "--out",
      join(tempDir, "Protocol.swift"),
      ...sources
    ],
    { encoding: "utf8" }
  );
  if (result.error) {
    throw result.error;
  }
  if (result.status !== 0) {
    throw new Error(result.stderr || `quicktype exited ${result.status ?? "unknown"}`);
  }
  const generated = readFileSync(join(tempDir, "Protocol.swift"), "utf8");
  if (generated.includes(tempDir)) {
    throw new Error("quicktype embedded the temporary schema path; the Swift output would not be stable");
  }
  mkdirSync(dirname(outputPath), { recursive: true });
  writeFileSync(outputPath, finishSwift(generated));
} finally {
  rmSync(tempDir, { recursive: true, force: true });
}

console.log(`protocol: wrote ${outputPath}`);
