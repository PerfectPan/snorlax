import { createHash } from "node:crypto";
import { join } from "node:path";

import { createPricing, type Pricing } from "@rivus/agent-kit/cost";
import { litellmPrices, litellmPricesVersion } from "@rivus/agent-kit/cost/prices";
import type { Platform } from "@rivus/agent-kit/platform";
import { Data, Effect } from "effect";
import * as z from "zod/mini";

import { errorMessage } from "../../core/error-message/error-message.ts";
import { readTextFile } from "../read-text-file/read-text-file.ts";

type Price = NonNullable<ReturnType<Pricing["priceOf"]>>;

/** @internal */
export const PRICES_FILE = "prices.json";

const nonNegativeRate = z.number().check(z.gte(0));

const aliasTargetSchema = z.string().check(
  z.refine((value) => value.length > 0 && value.trim() === value, {
    error: "alias target must be a non-empty model name without leading or trailing whitespace"
  })
);

/**
 * Explicit custom prices, in USD per million tokens (the same unit as `@rivus/agent-kit/cost`'s `Price`),
 * with an optional `rename` target for normalizing the model name stored in buckets.
 * `strictObject` rejects misspelled keys (such as `cache_read`) instead of silently dropping them.
 */
const rateEntrySchema = z.strictObject({
  input: nonNegativeRate,
  output: nonNegativeRate,
  cacheRead: z.optional(nonNegativeRate),
  cacheWrite: z.optional(nonNegativeRate),
  cacheWrite1h: z.optional(nonNegativeRate),
  rename: z.optional(aliasTargetSchema)
});

/**
 * Alias and/or rename entry without explicit rate numbers. At least one of `rename` or `alias` must be present;
 * the pricing target is `alias ?? rename` and must exist in the bundled pricing table.
 */
const aliasEntrySchema = z
  .strictObject({
    rename: z.optional(aliasTargetSchema),
    alias: z.optional(aliasTargetSchema)
  })
  .check(
    z.refine((entry) => entry.rename !== undefined || entry.alias !== undefined, {
      error: "entry must specify at least one of rename or alias"
    })
  );

const pricesFileSchema = z.record(z.string(), z.union([aliasTargetSchema, rateEntrySchema, aliasEntrySchema]));

/** `<data>/prices.json` is present but unreadable, invalid JSON, fails schema validation, or aliases an unknown model. */
export class PricesInvalid extends Data.TaggedError("PricesInvalid")<{ readonly message: string }> {}

/**
 * The effective pricing lookup, model normalizer, and version stamp for one run. When `<data>/prices.json` is absent
 * or empty, `version` stays equal to `litellmPricesVersion` so existing ledgers never see a spurious `pricingChanged`.
 */
export interface ResolvedPricing {
  readonly pricing: Pricing;
  readonly version: string;
  readonly customCount: number;
  readonly filePresent: boolean;
  readonly canonicalModel: (model: string | undefined) => string;
}

const EFFORT_SUFFIX_RE = /^(.+?)(-(?:tiered-)?(?:minimal|low|medium|high|xhigh))$/i;

const identityModel = (model: string | undefined): string => model ?? "";

const createCanonicalModel = (renameMap: ReadonlyMap<string, string>): ((model: string | undefined) => string) => {
  if (renameMap.size === 0) {
    return identityModel;
  }
  return (model) => {
    if (model === undefined || model.length === 0) {
      return "";
    }
    const exact = renameMap.get(model.toLowerCase());
    if (exact !== undefined) {
      return exact;
    }
    const match = EFFORT_SUFFIX_RE.exec(model);
    const base = match?.[1];
    const suffix = match?.[2];
    if (base !== undefined && suffix !== undefined) {
      const mapped = renameMap.get(base.toLowerCase());
      if (mapped !== undefined) {
        return `${mapped}${suffix.toLowerCase()}`;
      }
    }
    return model;
  };
};

const pricesFilePath = (dataDir: string): string => join(dataDir, PRICES_FILE);

/** The bundled LiteLLM pricing table without custom `<data>/prices.json` entries. */
export const defaultPricing = (): ResolvedPricing => ({
  pricing: createPricing(litellmPrices),
  version: litellmPricesVersion,
  customCount: 0,
  filePresent: false,
  canonicalModel: identityModel
});

const resolveRateEntry = (entry: z.output<typeof rateEntrySchema>, basePrice: Price | undefined): Price => {
  if (basePrice !== undefined) {
    // Keep the bundled model's cache and long-context fields when overriding only base rates.
    // If `cacheWrite` is explicitly overridden without `cacheWrite1h`, drop the bundled one-hour rate so an
    // un-discounted bundled tier does not bleed through; agent-kit falls back to `cacheWrite`.
    return {
      input: entry.input,
      output: entry.output,
      cacheRead: entry.cacheRead ?? basePrice.cacheRead,
      cacheWrite: entry.cacheWrite ?? basePrice.cacheWrite,
      cacheWrite1h: entry.cacheWrite1h ?? (entry.cacheWrite === undefined ? basePrice.cacheWrite1h : undefined),
      longContext: basePrice.longContext
    };
  }
  // Models outside the bundled table have no base cache prices; default omitted cache rates to 0 so
  // `createPricing` can complete the entry instead of leaving the model unpriced.
  return {
    input: entry.input,
    output: entry.output,
    cacheRead: entry.cacheRead ?? 0,
    cacheWrite: entry.cacheWrite ?? 0,
    cacheWrite1h: entry.cacheWrite1h
  };
};

const canonicalDigest = (entries: readonly (readonly [string, Price, string | null])[]): string => {
  const sorted = [...entries].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  return createHash("sha256").update(JSON.stringify(sorted)).digest("hex").slice(0, 12);
};

const resolveAliasPrice = (
  basePricing: Pricing,
  path: string,
  key: string,
  target: string
): Effect.Effect<Price, PricesInvalid> => {
  const targetPrice = basePricing.priceOf(target);
  if (targetPrice === undefined) {
    return Effect.fail(
      new PricesInvalid({
        message: `${path}: alias "${key}" -> "${target}" does not match any model in the bundled pricing table`
      })
    );
  }
  return Effect.succeed(targetPrice);
};

/**
 * Reads optional `<data>/prices.json` and layers it in front of the bundled LiteLLM snapshot as a dedicated
 * `createPricing` table (`customPricing.priceOf(model) ?? basePricing.priceOf(model)`). Using a separate table
 * instead of `createPricing(..., { overrides })` keeps exact/date/effort/provider-prefix matching while avoiding
 * substring hijacking (for example `"gpt-5"` must not reprice `"gpt-5-mini"`).
 *
 * Each entry maps a model name to one of:
 * - a string naming a model already in the bundled snapshot (inherits its complete `Price`, replacing any bundled
 *   entry for the alias key without leaking the aliased key's old `cacheWrite1h` or `longContext`),
 * - an object of explicit rates in USD per million tokens (`input`, `output`, optional `cacheRead`, `cacheWrite`,
 *   `cacheWrite1h`, and optional `rename`), or
 * - an alias/rename object (`{ rename?, alias? }` with at least one present), priced via `alias ?? rename`.
 *
 * Entries specifying `rename` normalize the model name stored in buckets after pricing runs on the raw record.
 * Renamed targets are not added to `customTable`, so direct usage of the target model keeps its own price.
 *
 * A missing file defaults cleanly to the bundled snapshot; a present but unreadable or invalid file fails with `PricesInvalid`.
 */
export const readPricing = (
  platform: Pick<Platform, "fs">,
  dataDir: string
): Effect.Effect<ResolvedPricing, PricesInvalid> =>
  Effect.gen(function* () {
    const path = pricesFilePath(dataDir);
    const text = yield* Effect.tryPromise({
      try: () => readTextFile(platform, path),
      catch: (error) => new PricesInvalid({ message: `cannot read ${path}: ${errorMessage(error)}` })
    });
    if (text === undefined) {
      return defaultPricing();
    }
    const json = yield* Effect.try({
      try: (): unknown => JSON.parse(text),
      catch: (error) => new PricesInvalid({ message: `${path} is not valid JSON: ${errorMessage(error)}` })
    });
    const parsed = z.safeParse(pricesFileSchema, json);
    if (!parsed.success) {
      return yield* new PricesInvalid({
        message: `${path} does not match the expected shape: ${z.prettifyError(parsed.error)}`
      });
    }

    const basePricing = createPricing(litellmPrices);
    const seenLower = new Map<string, string>();
    const customTable: Record<string, Price> = {};
    const renameMap = new Map<string, string>();
    const canonicalEntries: [string, Price, string | null][] = [];

    for (const [key, value] of Object.entries(parsed.data)) {
      if (key.length === 0 || key.trim() !== key) {
        return yield* new PricesInvalid({
          message: `${path}: model key "${key}" must be non-empty without leading or trailing whitespace`
        });
      }
      const lower = key.toLowerCase();
      const previous = seenLower.get(lower);
      if (previous !== undefined) {
        return yield* new PricesInvalid({
          message: `${path}: duplicate model key "${key}" conflicts with "${previous}" (keys match case-insensitively)`
        });
      }
      seenLower.set(lower, key);

      let resolved: Price;
      let rename: string | undefined;
      if (typeof value === "string") {
        resolved = yield* resolveAliasPrice(basePricing, path, key, value);
      } else if ("input" in value) {
        rename = value.rename;
        const basePrice = basePricing.priceOf(key) ?? (rename !== undefined ? basePricing.priceOf(rename) : undefined);
        resolved = resolveRateEntry(value, basePrice);
      } else {
        rename = value.rename;
        const target = value.alias ?? value.rename;
        if (target === undefined) {
          return yield* new PricesInvalid({
            message: `${path}: entry "${key}" must specify at least one of rename or alias`
          });
        }
        resolved = yield* resolveAliasPrice(basePricing, path, key, target);
      }

      customTable[key] = resolved;
      if (rename !== undefined) {
        renameMap.set(lower, rename);
      }
      canonicalEntries.push([lower, resolved, rename ?? null]);
    }

    if (canonicalEntries.length === 0) {
      return {
        pricing: basePricing,
        version: litellmPricesVersion,
        customCount: 0,
        filePresent: true,
        canonicalModel: identityModel
      };
    }

    const customPricing = createPricing(customTable);
    const hash = canonicalDigest(canonicalEntries);
    return {
      pricing: {
        priceOf: (model) => customPricing.priceOf(model) ?? basePricing.priceOf(model)
      },
      version: `${litellmPricesVersion}+custom:${hash}`,
      customCount: canonicalEntries.length,
      filePresent: true,
      canonicalModel: createCanonicalModel(renameMap)
    };
  });
