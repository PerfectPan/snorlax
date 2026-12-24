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
 * Explicit custom prices, in USD per million tokens (the same unit as `@rivus/agent-kit/cost`'s `Price`).
 * `strictObject` rejects misspelled keys (such as `cache_read`) instead of silently dropping them.
 */
const rateEntrySchema = z.strictObject({
  input: nonNegativeRate,
  output: nonNegativeRate,
  cacheRead: z.optional(nonNegativeRate),
  cacheWrite: z.optional(nonNegativeRate),
  cacheWrite1h: z.optional(nonNegativeRate)
});

const pricesFileSchema = z.record(z.string(), z.union([aliasTargetSchema, rateEntrySchema]));

/** `<data>/prices.json` is present but unreadable, invalid JSON, fails schema validation, or aliases an unknown model. */
export class PricesInvalid extends Data.TaggedError("PricesInvalid")<{ readonly message: string }> {}

/**
 * The effective pricing lookup and its version stamp for one run. When `<data>/prices.json` is absent or empty,
 * `version` stays equal to `litellmPricesVersion` so existing ledgers never see a spurious `pricingChanged`.
 */
export interface ResolvedPricing {
  readonly pricing: Pricing;
  readonly version: string;
  readonly customCount: number;
  readonly filePresent: boolean;
}

const pricesFilePath = (dataDir: string): string => join(dataDir, PRICES_FILE);

/** The bundled LiteLLM pricing table without custom `<data>/prices.json` entries. */
export const defaultPricing = (): ResolvedPricing => ({
  pricing: createPricing(litellmPrices),
  version: litellmPricesVersion,
  customCount: 0,
  filePresent: false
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

const canonicalDigest = (entries: readonly (readonly [string, Price])[]): string => {
  const sorted = [...entries].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  return createHash("sha256").update(JSON.stringify(sorted)).digest("hex").slice(0, 12);
};

/**
 * Reads optional `<data>/prices.json` and layers it in front of the bundled LiteLLM snapshot as a dedicated
 * `createPricing` table (`customPricing.priceOf(model) ?? basePricing.priceOf(model)`). Using a separate table
 * instead of `createPricing(..., { overrides })` keeps exact/date/effort/provider-prefix matching while avoiding
 * substring hijacking (for example `"gpt-5"` must not reprice `"gpt-5-mini"`).
 *
 * Each entry maps a model name to either:
 * - a string naming a model already in the bundled snapshot (inherits its complete `Price`, replacing any bundled
 *   entry for the alias key without leaking the aliased key's old `cacheWrite1h` or `longContext`), or
 * - an object of explicit rates in USD per million tokens (`input`, `output`, optional `cacheRead`, `cacheWrite`, `cacheWrite1h`).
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
    const canonicalEntries: [string, Price][] = [];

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
      if (typeof value === "string") {
        const targetPrice = basePricing.priceOf(value);
        if (targetPrice === undefined) {
          return yield* new PricesInvalid({
            message: `${path}: alias "${key}" -> "${value}" does not match any model in the bundled pricing table`
          });
        }
        resolved = targetPrice;
      } else {
        resolved = resolveRateEntry(value, basePricing.priceOf(key));
      }

      customTable[key] = resolved;
      canonicalEntries.push([lower, resolved]);
    }

    if (canonicalEntries.length === 0) {
      return {
        pricing: basePricing,
        version: litellmPricesVersion,
        customCount: 0,
        filePresent: true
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
      filePresent: true
    };
  });
