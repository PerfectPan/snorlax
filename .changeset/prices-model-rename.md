---
"@rivus/snorlax": minor
---

Support an optional `rename` field (and `{ rename, alias }` / `{ rename }` objects) in `<data>/prices.json` so non-standard or gateway model names normalize to canonical bucket names during scans and `snorlax rebuild --days 180`. Pricing still runs on the raw logged model before renaming, renamed targets keep their own prices, trailing effort suffixes are preserved, and `rename` changes are included in `pricing_version` so `status` flags `pricingChanged`.
