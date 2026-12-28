# snorlax architecture

This guide describes the shipped source architecture, behavioral invariants, and operational limits for maintainers.
Protocol schemas and tests are the source of truth for exact fields.

## Boundaries

| Component | Responsibility |
| --- | --- |
| `packages/protocol` | Strict `zod/mini` schemas for CLI, snapshots and HTTP; generated JSON Schema and Swift types |
| `packages/collector` | Node CLI: scan, price, persist, sync, schedule and produce snapshots |
| `packages/worker` | Hono HTTP API, device authentication and D1 bucket storage |
| `apps/macos` | Swift menu bar app, WidgetKit extension and shared `SnorlaxKit` models |
| agent-kit | Read-only agent decoding, incremental scan state, pricing and platform adapters |

Each machine owns its local usage partition. A generated device id, not a host name, identifies it. The local
SQLite ledger is authoritative; the backend is a replaceable synchronized copy. Uploads contain absolute bucket
totals, not increments. Repeating a push must not double count usage.

The app reads `snapshot.json` and invokes one-shot CLI commands. It never reads or changes the ledger or config
directly; its only data-directory write besides publishing the widget snapshot is the discovered `node-path`.
There is no app-to-collector server, socket or resident RPC process.

## Collector layers

Imports flow from `cli` to `commands`, `capabilities`, `modules`, and `core`. A command does not import another
command. Shared pure rules live in `core`; IO with one implementation lives in `modules`; replaceable systems
(scheduler, secrets and backend) live in `capabilities`. Each module exposes its named entry file, not barrels.

Command flows use Effect scopes for database, lock and process lifetimes. Pure rules do not depend on Effect.
Capabilities provide `Context.Service` interfaces and Layers; constructing a Layer has no side effects. The CLI
selects implementations and owns the exhaustive error-tag-to-exit-code mapping. Lower layers define their own
errors without knowing CLI failure codes. These boundaries are enforced by
[`structure.test.ts`](../../packages/collector/test/structure.test.ts).

`status`, `doctor` and `snapshot` are read-only: no repairs, directory creation or credential probes. Diagnostics
report failed checks rather than repairing them. `doctor` exits 1 when unhealthy and 0 when healthy.

With `--json`, commands emit one versioned JSON object on stdout. Diagnostics and human messages stay off that
stream. Invalid arguments exit 2; failures exit 1. A refresh that committed its scan but failed to sync still
returns a successful scan with the sync failure reported. Closing stdout early (EPIPE) preserves the command's
own exit status. Signal interruption releases resources and retains the signal's exit semantics.

## Ledger and refresh

The data directory is `SNORLAX_HOME`, or the platform default (Application Support on macOS; the XDG data home
on Linux). It has mode 0700. `ledger.db` uses SQLite's rollback journal, not WAL, so read-only commands do not
create WAL sidecars and migration backups can copy one database file. Connections have a 5-second busy timeout.
Migrations are forward-only; backups are made before migration and the latest two are retained.

The ledger stores local and remote buckets, remote devices, scan state, session-first-seen records and metadata
(device identity, last completed scan, pull cursor and pricing version). Ledger schema `v2` adds
`timed_output_tokens`, `duration_ms` (`REAL`, allowing fractional milliseconds), and `timed_requests` to both
`buckets` and `remote_buckets`; migration `v1 -> v2` writes `ledger.db.bak-v1` before altering tables. A local
bucket is keyed by UTC hour, agent and model; remote buckets add device id. Agent-kit token conventions apply:
input includes cache reads and writes; output includes reasoning. Request timing mirrors `@rivus/agent-kit/cost`
`pairOf`: only single-part `request` records with finite `outputTokens >= 0` and finite `durationMs > 0`
contribute to `timedOutputTokens`, `durationMs`, and `timedRequests` (after `canonicalModel` renaming). When an
agent logs its own cost for a request, that logged cost wins over the bundled pricing table; unknown models remain
unpriced rather than being invented as zero-cost usage, and totals that include unpriced requests are marked.
Ordinary refreshes retain already-counted usage even after an agent deletes its old logs.

A refresh performs the following:

1. Acquire the per-data-directory process lock, with an interruptible 60-second wait. Refresh and rebuild share it.
2. Scan from the saved state with a two-hour overlap before the last completed scan. The first scan starts at zero
   with no state. The overlap exceeds the decoder's 30-minute quiet window. Keep decode/source failure counts.
3. Price records using the bundled LiteLLM table through agent-kit, aggregate hourly usage, and mark buckets dirty.
4. Commit buckets, session tracking, scan state and the completed-scan timestamp in one transaction. Interruption
   before commit must not partially count the scan.
5. When paired, push dirty buckets (at most 200 per request), then pull changes and device metadata. Clear dirty
   markers only after a successful push response. Never hold a database transaction across HTTP.
6. Build and atomically replace the snapshot, then release the lock. A failed sync does not discard the local scan.

The scan state holds source cursors and request hashes, not cached full transcripts.

`rebuild --days n` accepts 1–180 days. Under the same lock it rescans the window from scratch in one transaction,
ignoring saved scan state. By default it zeroes and replaces only the `(agent, hour)` pairs that yielded records
during the scan (clearing stale model rows inside rescanned hours so attribution changes do not double-count, and
uploading any zeroed model rows so the backend replaces them), while preserving previously recorded buckets and
session tracking for hours whose source logs were deleted. Passing `--prune` zeroes every local bucket and drops all
session tracking from the window start instead, propagating zeros for deleted logs to synced devices. The app asks
for confirmation before running a 180-day rebuild without `--prune`; rebuilding is never automatic.

New table prices apply to new usage. Ordinary refreshes preserve the ledger's historical pricing version. Only a
full `rebuild --days 180` records the new version for an already scanned ledger; a shorter rebuild does not.
`status.pricingChanged` compares the ledger version to the effective pricing version (the bundled snapshot version,
plus a digest suffix when optional `<data>/prices.json` defines custom overrides or aliases), including a missing
historic version.

Optional `<data>/prices.json` lets each machine supply prices for models absent from the bundled table (or override
bundled rates) by layering a custom `createPricing` table ahead of the bundled snapshot without changing the sync
protocol. Entries map a model name to an alias string naming a bundled model, an object of USD-per-million-token rates
(`input`, `output`, optional `cacheRead`, `cacheWrite`, `cacheWrite1h`, and optional `rename`), or an alias/rename
object (`{ rename?, alias? }` with at least one present, priced via `alias ?? rename`). Matching uses agent-kit's
exact/date/effort/provider-prefix lookup rather than substring matching, so overriding a model does not reprice sibling
variants. Entries with `rename` normalize the model name stored in buckets (preserving case-insensitive matches and
trailing effort suffixes) after pricing runs on the raw record, so renamed targets keep their own prices; `rename` is
also included in the version digest. When the file is absent or empty, snorlax uses the bundled table unchanged.
Invalid or unreadable files fail `refresh`, `rebuild`, `status`, and the `prices` check in `doctor`.

## Snapshot and compatibility

The snapshot combines local and remote buckets into today, 7-day, 30-day and optional 180-day totals,
per-agent/model/device rows, a 180-local-day daily series and today's hourly series. Keeping `schemaVersion: 1`,
additive optional fields carry `cacheWriteTokens`, `reasoningTokens`, `timedOutputTokens`, `durationMs`, and
`timedRequests` on each `WindowTotal`, `costUsd` and `requests` on `hourlyToday`, a 24-bucket local-zone
`hourlyProfile30d`, per-device `last180d`/`daily`/`hourlyToday`/`hourlyProfile30d` series, and a
`(deviceId, agent, model)` `breakdown` array (aggregated via nested maps so model names containing delimiters
cannot collide). Because every new snapshot field is optional, upgraded macOS builds decode older `v0.2.0`
`snapshot.json` files without errors. Bucket fields use `z._default(..., 0)` for the three timing fields so older
13-field collectors can still push to an upgraded Worker (`0002_bucket_timing.sql`) while `strictBucketSchema`
continues rejecting unknown keys. Dates follow the viewing device's time zone. A UTC-hour bucket belongs to the
local day/hour containing its start; non-whole-hour-offset zones therefore use an approximation.

Write a temporary snapshot and rename it, preserving the last good snapshot on failure. The app watches the data
directory because replacement changes the file, with a 60-second fallback timer. It publishes the widget's copy
in the App Group container and requests timeline reloads.

Schemas are versioned. The app rejects an unsupported newer schema with an update instruction. Generated Swift
models and protocol JSON schemas are committed and regeneration is checked in CI. Bucket schema additions need
compatible defaults in the protocol, local ledger and D1; migrations remain additive.

## Account quotas and balances

Ledger schema `v3` adds `meta.quota_salt` and `quotas`; the Worker migration `0003_quotas.sql`
adds `quota_meta` (one random 32-byte hex `quota_salt`) and `quotas`. Devices replace their own quota snapshot
atomically via `PUT /v1/devices/:id/quotas` and pull active (non-revoked) devices via `GET /v1/quotas`. Older
Workers returning HTTP `404` for those endpoints are tolerated cleanly.

Deduplication uses two tracks via `accountKey`:

- **OAuth CLI (`codex`, `agy`)**: `acct:<first 16 hex of HMAC-SHA256(quotaSalt, provider:normalizedAccountId)>`. Raw
  emails and account IDs never leave the machine. Superseded local `acct:*` rows are pruned after 7 days.
- **API key (`zhipu`, `deepseek`)**: `slot:<name>` (default `slot:default`, named slots such as `slot:sub2` for
  multiple accounts). Multiple keys pointing to the same account share a slot without hashing secrets. API keys live
  only in the OS keychain (`quota:<deviceId>:<provider>:<slot>`), never in `config.json`, `ledger.db`, or `snapshot.json`.

Background `snorlax refresh` probes upstream providers only when forced (`--quota` / manual `Sync`), when no local row
exists yet, when incremental log scanning returned records from associated agents (`codex` -> `codex`, `agy` ->
`agy`, API providers -> other agents), or when a previously observed window crossed `resetsAt`. A fresh `status: "ok"`
snapshot from another device within 4 minutes suppresses redundant background probes. During a refresh, remote quotas
and `quotaSalt` are pulled first, due local targets are probed concurrently (8 s timeout each), and updated local rows
are pushed back in the same run.

Snapshots include optional `quotas` (all active, non-revoked devices' sanitized per-device quota rows) when non-empty;
views deduplicate across devices in All Devices scope (preferring `status: "ok"` then newest `observedAt`) and filter
by `deviceId` in single-device scope.

## Sync and backend

The API is defined in [`http.ts`](../../packages/protocol/src/http.ts) and
[`app.ts`](../../packages/worker/src/http/app.ts). Device registration and revocation require the admin token.
A device may upload only its own buckets; authenticated devices may pull the shared bucket stream and device list.
Revocation keeps historic buckets. D1 read replication stays disabled.

Each push validates all rows before writing, and applies the bucket replacements and device timestamp in one
batch transaction. Each replaced row gets a new monotonically increasing sequence. Pulls request rows after a
cursor, ordered by sequence. A nonempty page returns its last sequence; only an empty page returns `next: null`.
The collector rejects a non-advancing cursor and commits each page with its cursor before requesting the next.

Requests have a 15-second timeout and bodies are capped at 1 MB. HTTP bodies reject unknown fields and require
JSON Content-Type; duplicate query parameters are rejected. Bearer token syntax follows RFC 6750. Device tokens
are random base64url values stored as SHA-256 hashes by the Worker. HTTP concerns stay in `http/`; domain use
cases own their errors, stores own SQL, and HTTP mapping is centralized. Atomic invariants stay in SQL/batches,
not read-then-write application sequences. Worker structure tests enforce these boundaries.

There is no retry loop inside one refresh. Network, timeout and backend quota failures leave dirty data for the
next scheduled run. The snapshot remains usable offline. Re-pairing replaces a device registration/token, resets
remote state and marks every local bucket dirty, including buckets older than the displayed 180-day heatmap.
Unpairing deletes the device token before clearing the backend URL and regenerates a local-only snapshot.
See [pairing](../guides/pairing.md) for partial failures, revocation and moving the backend origin.

Backend deployments, secrets, account setup and npm publishing are owner operations. See the
[Worker runbook](../guides/worker.md) and [release runbook](../development/release.md).
The single-user Workers/D1 deployment is current scope; presence tracking, teams/multi-user backends, Windows,
the Mac App Store, subscription quota/rate-limit hooks, cloud-only agents (such as Cursor), and a self-hosted Node
server are out of scope and require separate design work.

## macOS and scheduling

The app requires macOS 14 or later. It bundles the collector and a compiled Swift launcher; Node remains a runtime
prerequisite. Discovery validates Node 22.13 or later, records `node-path`, and the launcher uses that path or fixed
fallback locations, never an uncontrolled PATH. The CLI-installed schedule uses its generated `refresh.sh` so a
Node upgrade need not leave a stale executable path in the schedule. `doctor` validates the launcher and Node.

The app's `SMAppService` registration and the CLI LaunchAgent fallback share one label and are mutually exclusive.
Turn off the app-owned job before installing/uninstalling the CLI fallback. Linux uses a systemd user timer.
Refresh stays every 300 seconds. Interrupted installation stops child processes and cleans up its own partial job.
The collector's rotating log is capped at 5 MB with three files kept; launchd must not create unbounded redirects.

The Field Meter popover (`448pt`) places a window-linked bar chart and 4-cell telemetry micro-grid inside a
light daylight-paper readout plate above optional compact quota dials and the top 4 agents, keeping the menu
bar panel within a single laptop screen. The `Snorlax` Console window (`1200 × 820`, `⌘O`) houses the 180-day
GitHub-style heatmap, device share breakdown, and 9-column model patchbay, cross-filtering solely from
`snapshot.json` without reading the ledger directly; visual tokens live in [`DESIGN.md`](../../DESIGN.md). The
pricing-change notice offers an explicit asynchronous 180-day rebuild, with duplicate-click protection and no
automatic retry.

The main app is not sandboxed because it invokes Node. The widget is sandboxed and reads the App Group snapshot.
An ad-hoc build is not proof that Personal Team signing, App Group access or widget registration works. A second
Apple ID's bundle-id/signing validation is deferred to [#50](https://github.com/PerfectPan/snorlax/issues/50).
See the [macOS guide](../../apps/macos/README.md) for the signed owner-run procedure.

## Privacy and operational limits

- Agent directories are strictly read-only; no hooks or agent configuration changes.
- Only defined bucket metrics and device/agent/model identifiers leave the machine: no prompts, local paths,
  project names or session ids. Keep protocol schemas strict and preserve the privacy tests.
- Config stores no tokens. Device credentials belong in Keychain/libsecret; the pairing admin token is stdin-only
  and is not persisted. Logs and diagnostics are redacted.
- Uninstall removes only snorlax-owned data. It preserves unrelated files and refuses unsafe directory ownership;
  a credential-removal failure retains the data needed to recover.
- Restore an older app/collector only with a compatible ledger or its migration backup. Do not assume an expired
  transcript can reconstruct historic usage. Re-pairing uploads only that device's own retained local buckets,
  not its cached copies of other devices' buckets. It clears `remote_buckets`, `remote_devices` and the pull
  cursor before syncing. Before backend recovery or re-pairing, preserve a consistent, verified backup of each
  device's ledger. Full recovery needs every device's own data or a verified backup of that data. If a device is
  unavailable, preserve any surviving cached remote history before re-pairing; do not clear it and assume another
  device can automatically upload it. See [the recovery warning](../guides/pairing.md#backend-recovery-warning).
- Monitor the actual Cloudflare quotas rather than treating a capacity estimate as a guarantee. At three devices,
  300-second refreshes and ten changed buckets per refresh, the original estimate was about 17,000 D1 row writes,
  35,000 reads and 3,500 Worker requests per day; workload and provider limits can change.

For acceptance scope, synthetic performance results and deferred follow-ups, see
[validation](../development/validation.md).
