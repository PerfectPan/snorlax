---
"@rivus/snorlax": minor
---

Support an optional `<data>/prices.json` file for pricing models outside the bundled LiteLLM snapshot (or overriding bundled rates) via aliases to bundled models or explicit USD-per-million-token rates. When present and non-empty, its digest is folded into `pricing_version` so `status` flags `pricingChanged` until `snorlax rebuild --days 180` runs, and `doctor` validates the file under a new `prices` check. When absent, pricing behavior is unchanged.
