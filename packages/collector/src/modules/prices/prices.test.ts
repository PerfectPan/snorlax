import { createPricing } from "@rivus/agent-kit/cost";
import { litellmPrices, litellmPricesVersion } from "@rivus/agent-kit/cost/prices";
import type { Platform } from "@rivus/agent-kit/platform";
import { createMemoryPlatform } from "@rivus/agent-kit/testing";
import { Effect } from "effect";
import { describe, expect, it } from "vite-plus/test";

import { defaultPricing, PRICES_FILE, PricesInvalid, readPricing } from "./prices.ts";

const DATA_DIR = "/testroot/tester/snorlax-data";
const PRICES_PATH = `${DATA_DIR}/${PRICES_FILE}`;

const platformWith = (files: Record<string, string>) =>
  createMemoryPlatform({ home: "/testroot/tester", os: "darwin", files });

const load = (files: Record<string, string>) => Effect.runPromise(readPricing(platformWith(files), DATA_DIR));

const loadError = (files: Record<string, string>) =>
  Effect.runPromise(Effect.flip(readPricing(platformWith(files), DATA_DIR)));

describe("readPricing", () => {
  it("falls back to the bundled table and version when prices.json is absent", async () => {
    const resolved = await load({});
    expect(resolved.filePresent).toBe(false);
    expect(resolved.customCount).toBe(0);
    expect(resolved.version).toBe(litellmPricesVersion);
    expect(resolved.pricing.priceOf("private-model-x")).toBeUndefined();
    expect(resolved.pricing.priceOf("claude-sonnet-4-5")).toBeDefined();
    expect(resolved.canonicalModel(undefined)).toBe("");
    expect(resolved.canonicalModel("")).toBe("");
    expect(resolved.canonicalModel("claude-sonnet-4-5")).toBe("claude-sonnet-4-5");
  });

  it("includes bundled prices for models in the 0.33.0 LiteLLM snapshot", () => {
    const { pricing } = defaultPricing();
    for (const model of ["claude-opus-5-6", "claude-sonnet-5-6", "gemini-helium-high", "gpt-6.3-astra", "glm-5.4"]) {
      expect(pricing.priceOf(model)).toBeDefined();
    }
  });

  it("keeps the bundled version when prices.json is an empty object", async () => {
    const resolved = await load({ [PRICES_PATH]: "{}\n" });
    expect(resolved.filePresent).toBe(true);
    expect(resolved.customCount).toBe(0);
    expect(resolved.version).toBe(litellmPricesVersion);
    expect(resolved.canonicalModel(undefined)).toBe("");
    expect(resolved.canonicalModel("gateway-flash-261214")).toBe("gateway-flash-261214");
  });

  it("aliases an unknown model to a bundled model's full price (including cache and long-context)", async () => {
    const base = createPricing(litellmPrices).priceOf("claude-sonnet-4-5");
    expect(base).toBeDefined();
    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({ "gateway/internal-sonnet": "claude-sonnet-4-5" })
    });
    expect(resolved.customCount).toBe(1);
    expect(resolved.version).not.toBe(litellmPricesVersion);
    expect(resolved.version.startsWith(`${litellmPricesVersion}+custom:`)).toBe(true);
    expect(resolved.pricing.priceOf("gateway/internal-sonnet")).toEqual(base);
    expect(resolved.pricing.priceOf("GATEWAY/INTERNAL-SONNET-high")).toEqual(base);
    expect(resolved.pricing.priceOf("claude-haiku-4-5")).toEqual(
      createPricing(litellmPrices).priceOf("claude-haiku-4-5")
    );
  });

  it("does not leak old cacheWrite1h or longContext when aliasing a bundled model or provider-prefixed model", async () => {
    const basePricing = createPricing(litellmPrices);
    const mini = basePricing.priceOf("gpt-4o-mini");
    const withCache1h = basePricing.priceOf("claude-sonnet-4-5");
    const withLongContext = basePricing.priceOf("gemini-2.5-pro");
    expect(mini).toBeDefined();
    expect(mini?.cacheWrite1h).toBeUndefined();
    expect(mini?.longContext).toBeUndefined();
    expect(withCache1h?.cacheWrite1h).toBeDefined();
    expect(withLongContext?.longContext).toBeDefined();

    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "claude-sonnet-4-5": "gpt-4o-mini",
        "gemini-2.5-pro": "gpt-4o-mini",
        "my-gateway/claude-haiku-4-5": "gpt-4o-mini"
      })
    });
    expect(resolved.pricing.priceOf("claude-sonnet-4-5")).toEqual(mini);
    expect(resolved.pricing.priceOf("claude-sonnet-4-5-20250929")).toEqual(mini);
    expect(resolved.pricing.priceOf("gemini-2.5-pro")).toEqual(mini);
    expect(resolved.pricing.priceOf("my-gateway/claude-haiku-4-5")).toEqual(mini);
  });

  it("prices an unknown model with explicit USD/1M rates, defaulting omitted cache rates to 0", async () => {
    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "private-fast": { input: 2, output: 8 },
        "private-cached": { input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75, cacheWrite1h: 6 }
      })
    });
    expect(resolved.customCount).toBe(2);
    expect(resolved.pricing.priceOf("private-fast")).toEqual({
      input: 2,
      output: 8,
      cacheRead: 0,
      cacheWrite: 0
    });
    expect(resolved.pricing.priceOf("PRIVATE-FAST-medium")).toEqual({
      input: 2,
      output: 8,
      cacheRead: 0,
      cacheWrite: 0
    });
    expect(resolved.pricing.priceOf("private-cached")).toEqual({
      input: 3,
      output: 15,
      cacheRead: 0.3,
      cacheWrite: 3.75,
      cacheWrite1h: 6
    });
  });

  it("does not hijack sibling model variants sharing a prefix", async () => {
    const basePricing = createPricing(litellmPrices);
    const gpt5Mini = basePricing.priceOf("gpt-5-mini");
    const sonnet45 = basePricing.priceOf("claude-sonnet-4-5");
    expect(gpt5Mini).toBeDefined();
    expect(sonnet45).toBeDefined();

    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "gpt-5": { input: 99, output: 199 },
        "claude-sonnet": { input: 1, output: 5 },
        "my-model": { input: 2, output: 8 }
      })
    });
    expect(resolved.pricing.priceOf("gpt-5")).toMatchObject({ input: 99, output: 199 });
    expect(resolved.pricing.priceOf("gpt-5-mini")).toEqual(gpt5Mini);
    expect(resolved.pricing.priceOf("claude-sonnet-4-5")).toEqual(sonnet45);
    expect(resolved.pricing.priceOf("my-model-pro")).toBeUndefined();
  });

  it("preserves bundled cache and long-context fields when overriding only base rates, and drops stale cacheWrite1h when cacheWrite is overridden", async () => {
    const basePricing = createPricing(litellmPrices);
    const sonnet = basePricing.priceOf("claude-sonnet-4-5");
    const longCtxModel = basePricing.priceOf("gemini-2.5-pro");
    expect(sonnet?.cacheWrite1h).toBeDefined();
    expect(longCtxModel?.longContext).toBeDefined();

    const baseOnly = await load({
      [PRICES_PATH]: JSON.stringify({
        "claude-sonnet-4-5": { input: 1.5, output: 7.5 },
        "gemini-2.5-pro": { input: 1, output: 5 }
      })
    });
    expect(baseOnly.pricing.priceOf("claude-sonnet-4-5")).toEqual({
      ...sonnet,
      input: 1.5,
      output: 7.5
    });
    expect(baseOnly.pricing.priceOf("gemini-2.5-pro")).toEqual({
      ...longCtxModel,
      input: 1,
      output: 5
    });

    const withCacheWrite = await load({
      [PRICES_PATH]: JSON.stringify({
        "claude-sonnet-4-5": { input: 1.5, output: 7.5, cacheRead: 0.15, cacheWrite: 1.8 }
      })
    });
    const discounted = withCacheWrite.pricing.priceOf("claude-sonnet-4-5");
    expect(discounted).toMatchObject({ input: 1.5, output: 7.5, cacheRead: 0.15, cacheWrite: 1.8 });
    expect(discounted?.cacheWrite1h).toBeUndefined();
  });

  it("produces the same version regardless of JSON formatting or key order, and changes it when values change", async () => {
    const a = await load({
      [PRICES_PATH]: JSON.stringify({ b: { input: 2, output: 4 }, a: "claude-sonnet-4-5" })
    });
    const b = await load({
      [PRICES_PATH]: JSON.stringify({ a: "claude-sonnet-4-5", b: { output: 4, input: 2 } }, null, 2)
    });
    const c = await load({
      [PRICES_PATH]: JSON.stringify({ a: "claude-sonnet-4-5", b: { input: 2.5, output: 4 } })
    });
    expect(a.version).toBe(b.version);
    expect(a.version).not.toBe(c.version);
  });

  it("supports rename-only entries pointing to a bundled model", async () => {
    const base = createPricing(litellmPrices).priceOf("claude-sonnet-4-5");
    expect(base).toBeDefined();
    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-sonnet-261214": { rename: "claude-sonnet-4-5" }
      })
    });
    expect(resolved.customCount).toBe(1);
    expect(resolved.pricing.priceOf("gateway-sonnet-261214")).toEqual(base);
    expect(resolved.canonicalModel("gateway-sonnet-261214")).toBe("claude-sonnet-4-5");
    expect(resolved.canonicalModel("GATEWAY-SONNET-261214")).toBe("claude-sonnet-4-5");
  });

  it("supports rename with alias pointing to a non-bundled canonical name priced by a bundled alias", async () => {
    const base = createPricing(litellmPrices).priceOf("claude-sonnet-4-5");
    expect(base).toBeDefined();
    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-flash-261214": { rename: "canonical-flash", alias: "claude-sonnet-4-5" }
      })
    });
    expect(resolved.customCount).toBe(1);
    expect(resolved.pricing.priceOf("gateway-flash-261214")).toEqual(base);
    expect(resolved.pricing.priceOf("canonical-flash")).toBeUndefined();
    expect(resolved.canonicalModel("gateway-flash-261214")).toBe("canonical-flash");
  });

  it("supports rename on explicit rate entries without hijacking direct usage of the target model's price", async () => {
    const basePricing = createPricing(litellmPrices);
    const sonnet = basePricing.priceOf("claude-sonnet-4-5");
    const longCtxModel = basePricing.priceOf("gemini-2.5-pro");
    expect(sonnet?.cacheWrite1h).toBeDefined();
    expect(longCtxModel?.longContext).toBeDefined();

    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "my-gateway/sonnet": { input: 1, output: 5, rename: "claude-sonnet-4-5" },
        "my-gateway/pro": { input: 2, output: 10, rename: "gemini-2.5-pro" }
      })
    });
    expect(resolved.pricing.priceOf("my-gateway/sonnet")).toEqual({
      ...sonnet,
      input: 1,
      output: 5
    });
    expect(resolved.pricing.priceOf("claude-sonnet-4-5")).toEqual(sonnet);
    expect(resolved.pricing.priceOf("my-gateway/pro")).toEqual({
      ...longCtxModel,
      input: 2,
      output: 10
    });
    expect(resolved.pricing.priceOf("gemini-2.5-pro")).toEqual(longCtxModel);
    expect(resolved.canonicalModel("my-gateway/sonnet")).toBe("claude-sonnet-4-5");
    expect(resolved.canonicalModel("my-gateway/pro")).toBe("gemini-2.5-pro");
  });

  it("preserves effort suffixes case-insensitively and prefers exact matches in canonicalModel", async () => {
    const resolved = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-flash-261214": { rename: "canonical-flash", alias: "claude-sonnet-4-5" },
        "gateway-flash-261214-high": { rename: "canonical-flash-exact", alias: "claude-sonnet-4-5" }
      })
    });
    expect(resolved.canonicalModel(undefined)).toBe("");
    expect(resolved.canonicalModel("")).toBe("");
    expect(resolved.canonicalModel("unmapped-model-high")).toBe("unmapped-model-high");
    expect(resolved.canonicalModel("GATEWAY-FLASH-261214")).toBe("canonical-flash");
    expect(resolved.canonicalModel("GATEWAY-FLASH-261214-high")).toBe("canonical-flash-exact");
    expect(resolved.canonicalModel("gateway-flash-261214-MEDIUM")).toBe("canonical-flash-medium");
    expect(resolved.canonicalModel("GATEWAY-FLASH-261214-TIERED-XHIGH")).toBe("canonical-flash-tiered-xhigh");
  });

  it("changes version when rename is added, changed, or removed even if the price is unchanged", async () => {
    const withoutRename = await load({
      [PRICES_PATH]: JSON.stringify({ "gateway-flash-261214": "claude-sonnet-4-5" })
    });
    const withRenameA = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-flash-261214": { alias: "claude-sonnet-4-5", rename: "canonical-flash-a" }
      })
    });
    const withRenameB = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-flash-261214": { alias: "claude-sonnet-4-5", rename: "canonical-flash-b" }
      })
    });
    const aliasOnlyObject = await load({
      [PRICES_PATH]: JSON.stringify({
        "gateway-flash-261214": { alias: "claude-sonnet-4-5" }
      })
    });
    expect(withRenameA.version).not.toBe(withoutRename.version);
    expect(withRenameA.version).not.toBe(withRenameB.version);
    expect(aliasOnlyObject.version).toBe(withoutRename.version);
  });

  it("rejects malformed JSON, unknown fields, negative/overflow rates, empty keys, case-duplicate keys, and unknown aliases", async () => {
    const invalidInputs = [
      "{not json",
      "[]",
      JSON.stringify({ "": { input: 1, output: 2 } }),
      JSON.stringify({ " padded ": { input: 1, output: 2 } }),
      JSON.stringify({ MyModel: { input: 1, output: 2 }, mymodel: { input: 1, output: 2 } }),
      JSON.stringify({ "private-a": { input: -1, output: 2 } }),
      '{"private-a":{"input":1e309,"output":2}}',
      JSON.stringify({ "private-a": { input: 1, output: 2, cache_read: 0.1 } }),
      JSON.stringify({ "private-a": "" }),
      JSON.stringify({ "private-a": "nonexistent-model-in-snapshot" }),
      JSON.stringify({ "private-a": {} }),
      JSON.stringify({ "private-a": { alias: "claude-sonnet-4-5", input: 1, output: 2 } }),
      JSON.stringify({ "private-a": { rename: "nonexistent-model-in-snapshot" } }),
      JSON.stringify({ "private-a": { rename: "canonical-flash", alias: "nonexistent-model-in-snapshot" } }),
      JSON.stringify({ "private-a": { rename: " claude-sonnet-4-5 " } }),
      JSON.stringify({ "private-a": { rename: "" } })
    ];
    for (const raw of invalidInputs) {
      const error = await loadError({ [PRICES_PATH]: raw });
      expect(error).toBeInstanceOf(PricesInvalid);
    }
  });

  it("surfaces non-ENOENT I/O errors as PricesInvalid instead of defects", async () => {
    const unreadableFs: Pick<Platform, "fs"> = {
      fs: {
        ...platformWith({}).fs,
        read() {
          return {
            [Symbol.asyncIterator]() {
              return {
                next: async () => {
                  const err = new Error("permission denied") as NodeJS.ErrnoException;
                  err.code = "EACCES";
                  throw err;
                }
              };
            }
          };
        }
      }
    };
    const error = await Effect.runPromise(Effect.flip(readPricing(unreadableFs, DATA_DIR)));
    expect(error).toBeInstanceOf(PricesInvalid);
    expect(error.message).toContain("permission denied");
  });
});
