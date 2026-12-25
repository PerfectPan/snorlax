# Request timing, telemetry breakdown, and macOS Field Meter console

- Status: active
- Owner: PerfectPan
- Last updated: 2026-12-25
- Issue / PR: none

## 1. Background and goals

### 1.1 Current behavior and constraints

- Buckets (`packages/protocol/src/bucket.ts`) carry token, request, session, and cost totals keyed by `(deviceId, hour, agent, model)`, with no request generation duration or timed output token counts.
- `@rivus/agent-kit@0.32.0` exposes `durationMs` on decoded `UsageRecord` items and pairs single-part `request` records with finite `outputTokens >= 0` and `durationMs > 0` in `cost.js` (`pairOf`). `durationMs` is a floating-point number (fractional milliseconds).
- Snapshots (`packages/protocol/src/snapshot.ts`, `schemaVersion: 1`) carry `today`, `last7d`, and `last30d` aggregates with `cacheReadTokens`, but omit `cacheWriteTokens`, `reasoningTokens`, timing totals, `last180d`, per-device time series, 24-hour load profiles, and `(deviceId, agent, model)` cross-filterable breakdowns.
- The macOS menu bar app (`apps/macos/Snorlax`) offers only a compact popover without a desktop console window, device filter, intraday/daily trend chart, cache anatomy, or generation speed (`tok/s`).
- Uploads must carry only aggregate numeric metrics plus `(deviceId, hour, agent, model)` — never prompts, paths, project names, or session IDs.
- Cloudflare D1 migrations/deploys and team-signed `/Applications/Snorlax.app` installs are owner steps.

### 1.2 Problem

Users cannot inspect prompt-cache write vs uncached input anatomy, request generation speed (`tok/s`), or cross-filter usage by window, device, agent, and unpriced status across devices inside a native macOS console window.

### 1.3 Goals and acceptance criteria

1. Record `timedOutputTokens`, `durationMs` (float ms), and `timedRequests` per bucket following `@rivus/agent-kit/cost`'s single-part `request` pairing rule.
2. Keep wire compatibility with older 13-field collectors pushing to an upgraded Worker (`z._default(..., 0)` in `bucketFields`) and with older `v0.2.0` `snapshot.json` files decoded by an upgraded macOS app (`z.optional(...)` on all new `snapshot.ts` fields, keeping `schemaVersion: 1`).
3. Migrate local SQLite ledgers safely from `v1` to `v2` (retaining `ledger.db.bak-v1`) and provide additive D1 migration `0002_bucket_timing.sql`.
4. Extend `snapshot.json` with optional `cacheWriteTokens`, `reasoningTokens`, `timedOutputTokens`, `durationMs`, `timedRequests`, `last180d`, `hourlyToday.{costUsd,requests}`, `hourlyProfile30d`, per-device series, and `(deviceId, agent, model)` `breakdown`.
5. Ship the Field Meter v7 (`Daylight Paper`) redesign for the `448pt` popover, fluid full-width 180-day GitHub-style heatmap, `1200 × 820` Console window (`⌘O`), and harmonized Widget.
6. Verify protocol regeneration, `pnpm run check`, `gh repo-checks release-plan`, `gh repo-checks repository`, `swift test`, unsigned `xcodebuild test`, ad-hoc signed `xcodebuild build` + `codesign --verify --deep --strict`, and offscreen SwiftUI renders.

### 1.4 Non-goals

- Uploading prompts, local paths, project names, or session IDs.
- Adding a peak/off-peak custom tariff pricing engine in this pass (24-hour load profile uses local hour buckets only for visual Peak/Off-peak share).
- Running Cloudflare production migrations/deploys or Apple team-signed app installs from CI or agents.
- Changing `schemaVersion` above `1`.

## 2. Outline

### 2.1 Design principles

- **Backwards-compatible additive schema evolution:** old collectors keep pushing to upgraded Workers; upgraded macOS apps keep decoding old snapshots.
- **Exact upstream pairing:** reuse `@rivus/agent-kit/cost`'s `pairOf` condition rather than inventing a divergent TPS heuristic.
- **No direct ledger access from Swift:** the macOS Console cross-filters purely from `snapshot.json`.

### 2.2 Boundaries and responsibilities

| Layer | Responsibility |
| --- | --- |
| `packages/protocol` | Defines `bucketFields`, `snapshotSchema`, JSON Schemas, fixtures, and `generate-swift.ts` `$defs` deduplication. |
| `packages/worker` | D1 migration `0002_bucket_timing.sql` and SQL store persistence/retrieval for the 3 timing columns. |
| `packages/collector` | Timing accumulation (`core/buckets`), SQLite ledger `v2` migration (`modules/ledger`), sync mapping (`capabilities/backend`), and enriched snapshot builder (`core/snapshot`). |
| `apps/macos/SnorlaxKit` | `TelemetryDeck` cross-filtering, TPS/cache math, device-scoped series, and backwards-compatible fallback for pre-upgrade snapshots. |
| `apps/macos/Snorlax` & `SnorlaxWidget` | Field Meter v7 (`Daylight Paper`) UI, fluid `HeatmapGridLayout`, Popover, Console window (`id: "console"`), and widget typography alignment. |

### 2.3 Design decisions

- **`z._default` on buckets vs `z.optional` on snapshots:** `strictBucketSchema` accepts 13-field payloads from `v0.2.0` collectors while still rejecting unknown keys (`prompt`, `cwd`, `sessionId`). On `snapshot.ts`, `z.optional` avoids `required` keys in JSON Schema so `quicktype` emits Swift optionals that decode older `snapshot.json` files without `keyNotFound`.
- **Float `durationMs`:** `agent-kit` reports `durationMs` as a JS `number` that can be fractional; both SQLite and D1 store it as `REAL NOT NULL DEFAULT 0`, and Swift decodes it as `Double?`.
- **Nested `Map` for `breakdown`:** keyed by `deviceId -> agent -> model` so model names containing delimiters never collide.
- **Stacked 2-PR delivery:** PR 1 (`feat/telemetry-protocol`) carries protocol/Worker/collector changes and this plan; PR 2 (`feat/macos-field-meter`) carries the macOS app, docs, and plan retirement.

## 3. Rollout and compatibility

1. Merge PR 1 and PR 2.
2. Owner applies D1 migration `0002_bucket_timing.sql` and deploys `packages/worker` before upgraded collectors push 16-field batches (until then, an older `v0.2.0` Worker rejects 16-field pushes while local snapshots still update and dirty rows stay queued).
3. Owner installs signed `/Applications/Snorlax.app` via `./apps/macos/build-release.sh --install` and runs `snorlax rebuild --days 180` to backfill historical timing into local and D1 buckets.
4. Upgrade remote collectors after the next npm release PR merges.

Rollback: revert PR 1/2 before migration, or restore `ledger.db.bak-v1` when rolling back the collector binary.

## 4. Execution plan

### Batch 1 — PR 1 (`feat/telemetry-protocol` -> `main`)

- `docs/plans/0001-telemetry-and-console.md` and `docs/README.md` index entry.
- `packages/protocol`: `bucket.ts`, `snapshot.ts`, `generate.ts`, `generate-swift.ts`, regenerated schemas/fixtures/`Protocol.swift`, tests.
- `packages/worker`: `migrations/0002_bucket_timing.sql`, `src/buckets/store.ts`, `test/buckets.test.ts`.
- `packages/collector`: `core/buckets/buckets.ts`, `modules/ledger/{migrations,rows,store}.ts`, `capabilities/backend/sync.ts`, `core/snapshot/snapshot.ts`, unit/integration tests.
- `.changeset/telemetry-timing-breakdown.md` (`"@rivus/snorlax": minor`).

### Batch 2 — PR 2 (`feat/macos-field-meter` -> `feat/telemetry-protocol`)

- `apps/macos/SnorlaxKit`: `TelemetryDeck.swift`, `TelemetryDeckTests.swift`, `Formatting.swift` helper.
- `apps/macos/Snorlax`: `FieldMeterTheme.swift`, `FieldMeterCharts.swift`, `UsageHeatmapView.swift`, `PopoverView.swift`, `ConsoleView.swift`, `MenuModel.swift`, `SnorlaxApp.swift`.
- `apps/macos/SnorlaxWidget`: harmonized typography and cache hit display.
- Docs updates (`README.md`, `apps/macos/README.md`, `docs/architecture/overview.md`, `docs/guides/worker.md`, `docs/development/validation.md`).
- Plan retirement per `docs/AGENTS.md` §4 (delete this plan, remove `docs/README.md` entry, include `Plan retirement` table in PR 2 description).

## 5. Verification

- PR 1: `pnpm --filter @rivus/snorlax-protocol run build`, `pnpm run check`, `gh repo-checks release-plan`, `gh repo-checks repository`, `cd apps/macos/SnorlaxKit && swift test`, safety scan, `reviewer` audit.
- PR 2: all PR 1 checks plus `xcodegen generate`, unsigned `xcodebuild test`, ad-hoc signed `xcodebuild build` + `codesign --verify --deep --strict`, isolated launcher smoke test, offscreen SwiftUI PNG visual check, `reviewer` audit.

## 6. Retirement

Retire this plan in PR 2 following [`docs/AGENTS.md` §4](../AGENTS.md#4-retiring-a-plan).
