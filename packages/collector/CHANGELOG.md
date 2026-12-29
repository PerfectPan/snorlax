# @rivus/snorlax

## 0.4.0

### Minor Changes

- [#106](https://github.com/PerfectPan/snorlax/pull/106) [`b0fb572`](https://github.com/PerfectPan/snorlax/commit/b0fb572ebe27dcb06579a06fd86e6b2c57a03549) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Add account quota and balance tracking for Zhipu, Codex, DeepSeek, and Antigravity across the CLI, Worker sync API, and macOS `270°` dual-arc instrument dials, and update `@rivus/agent-kit` to `0.33.0` (including the `2026-12-28` LiteLLM pricing snapshot).

### Patch Changes

- [#108](https://github.com/PerfectPan/snorlax/pull/108) [`51051af`](https://github.com/PerfectPan/snorlax/commit/51051af0342375240b8bbc06f146e21359b226cb) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Upgrade `@perfectpan/lint-config` to `v0.13.0`, adopt `defineLint`, and replace unsafe type assertions with schema checks and narrowed types without changing external behavior.

## 0.3.0

### Minor Changes

- [#102](https://github.com/PerfectPan/snorlax/pull/102) [`595475c`](https://github.com/PerfectPan/snorlax/commit/595475cdb1c192e5ad52c0a1383aed3a711337dc) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Record request generation timing (`timedOutputTokens`, `durationMs`, `timedRequests`) and include cache write, reasoning, 180-day, hourly load profile, and per-device model breakdown metrics in snapshots.

## 0.2.0

### Minor Changes

- [#67](https://github.com/PerfectPan/snorlax/pull/67) [`3ee9fdf`](https://github.com/PerfectPan/snorlax/commit/3ee9fdfba742a82cf1ebc4f382377a60dbb18cc9) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Track `@rivus/agent-kit` 0.25 with effect 4.1.1: usage from DeepSeek Harness and ZCode is decoded alongside Claude Code, Codex, Gemini CLI, Grok, opencode and Pi, and `status` also detects Cursor installations. effect/cli now rejects a repeated `--json` spelling instead of keeping the first value.

- [#7](https://github.com/PerfectPan/snorlax/pull/7) [`513391c`](https://github.com/PerfectPan/snorlax/commit/513391c3742a299b14156dd3ef99cd0f7ed3837a) Thanks [@nyx-cell](https://github.com/nyx-cell)! - Add the local ledger and the `refresh` and `rebuild` commands: incremental scanning of every agent the kit decodes, hourly usage buckets in a migrated SQLite ledger with backups, the device's snapshot written atomically with today / 7-day / 30-day windows in the device time zone, and agent-logged costs (Pi, opencode, Grok) kept as logged while other requests count as unpriced.

- [#21](https://github.com/PerfectPan/snorlax/pull/21) [`a803991`](https://github.com/PerfectPan/snorlax/commit/a803991e89f2ebb9af216444dae976d00c9f507e) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Price usage with agent-kit's LiteLLM snapshot when the agent logged no amount, and report in `status` (`pricingChanged`) when the bundled table differs from the one that priced the stored costs, suggesting `snorlax rebuild --days 30`; `uninstall --data --json` lists the entries it kept (`keptEntries`).

- [#4](https://github.com/PerfectPan/snorlax/pull/4) [`4c26e69`](https://github.com/PerfectPan/snorlax/commit/4c26e69634790a911b9f292d14897ec82351b6b2) Thanks [@nyx-cell](https://github.com/nyx-cell)! - Add the collector CLI skeleton: `status`, `doctor` and `snapshot` commands with one-object `--json` outputs and the 0/1/2 exit-code convention, a private (0700) data directory with `config.json`, and a rotated log that redacts home paths. The `@rivus/snorlax-protocol` workspace package adds the zod definitions of the bucket, snapshot and CLI output shapes with committed JSON Schema exports and sample fixtures.

- [#31](https://github.com/PerfectPan/snorlax/pull/31) [`3e7c4bc`](https://github.com/PerfectPan/snorlax/commit/3e7c4bce8172ca18119455c3102fd8ebb9823b0e) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Refresh and rebuild report `sync.state` (`ok`, `failed`, `unpaired`, `revoked`) and, when a sync fails or the device is revoked, an optional `sync.message` with the reason. A missing keychain item is `unpaired`. Only a keychain that cannot be read fails the sync (`failed`); the command still exits 0 with the snapshot written. A pull page whose `next` does not move past `after` fails the sync instead of looping. When `config.json` has an https backend URL (http only for localhost, 127.0.0.1, or [::1]) and this device's token can be read, they push dirty hourly buckets and pull other devices' buckets into the snapshot.
  
  `snorlax pair` registers this device with a backend, stores the device token in the keychain, marks local buckets dirty and resets remote rows, then writes the pairing into `config.json`. That write is what counts as paired. A refresh that fails afterwards, including a defect inside the refresh, still exits 0. An admin token that is not an RFC 6750 bearer token is a usage error and is not printed. When registration returns 409, `pair` revokes that id with the admin token and registers again. Usage already uploaded stays, and the previous device token stops working. `conflict` means the second registration was still 409. If that second registration cannot reach the backend, the error says the device shows revoked until `pair` is run again. `snorlax unpair` drops the local pairing, rewrites the snapshot so it is unpaired and lists only this device, and keeps the data. `doctor` checks the keychain and the backend when a URL is configured. `uninstall --data` deletes the keychain item. When `security` or `secret-tool` cannot be started, `unpair` and `uninstall --data` still finish and say that a stored token was not deleted. A refresh whose config has a backend URL stays `unpaired` and includes that reason; `doctor` says the same. Storing a token still fails. A device token that cannot be sent as a header fails the sync (`failed`) as a local token problem, tells the user to pair again, and is not printed.

- [#94](https://github.com/PerfectPan/snorlax/pull/94) [`591233a`](https://github.com/PerfectPan/snorlax/commit/591233aeec813b79d727012dee01960264531744) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Support an optional `<data>/prices.json` file for pricing models outside the bundled LiteLLM snapshot (or overriding bundled rates) via aliases to bundled models or explicit USD-per-million-token rates. When present and non-empty, its digest is folded into `pricing_version` so `status` flags `pricingChanged` until `snorlax rebuild --days 180` runs, and `doctor` validates the file under a new `prices` check. When absent, pricing behavior is unchanged.

- [#51](https://github.com/PerfectPan/snorlax/pull/51) [`0c97a49`](https://github.com/PerfectPan/snorlax/commit/0c97a49f6feacd8fd14e2ca5b2622675a81c4955) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Expose 180 local days in the snapshot daily series for a token-usage heatmap, while retaining today/7-day/30-day totals. Expand explicit rebuilds to 180 days with the same atomic replace semantics; deleted source logs cannot be recovered and rebuilt missing usage is zeroed, including on synced devices. The heatmap history comes only from stored local and synced aggregate buckets; no extra source-log scan is introduced.

- [#9](https://github.com/PerfectPan/snorlax/pull/9) [`31e5270`](https://github.com/PerfectPan/snorlax/commit/31e52702f9191a88d9133a3895da88fafb38f6c0) Thanks [@nyx-cell](https://github.com/nyx-cell)! - Add `snorlax install` and `snorlax uninstall` for macOS. `install` registers a LaunchAgent that runs `refresh` every 300 seconds. `uninstall` removes it, and `uninstall --data` also deletes the data directory. On Linux both commands exit with an error until systemd support arrives.

- [#85](https://github.com/PerfectPan/snorlax/pull/85) [`eb18d17`](https://github.com/PerfectPan/snorlax/commit/eb18d17757d7fdea1fd03a31173a507e757c1ce3) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Preserve recorded usage for hours whose source logs were deleted during rebuild by default, and add --prune to explicitly zero missing-log buckets across the window.

- [#30](https://github.com/PerfectPan/snorlax/pull/30) [`e968da4`](https://github.com/PerfectPan/snorlax/commit/e968da4216b498df33bedcce792d2a4c0227a5ba) Thanks [@PerfectPan](https://github.com/PerfectPan)! - On Linux, `snorlax install` and `snorlax uninstall` register a systemd user timer that runs `refresh` every 5 minutes. Windows still has no scheduler.

- [#99](https://github.com/PerfectPan/snorlax/pull/99) [`6233f52`](https://github.com/PerfectPan/snorlax/commit/6233f526ac6bd19dd77ac371df1b19ec5f641fb1) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Support an optional `rename` field (and `{ rename, alias }` / `{ rename }` objects) in `<data>/prices.json` so non-standard or gateway model names normalize to canonical bucket names during scans and `snorlax rebuild --days 180`. Pricing still runs on the raw logged model before renaming, renamed targets keep their own prices, trailing effort suffixes are preserved, and `rename` changes are included in `pricing_version` so `status` flags `pricingChanged`.

### Patch Changes

- [#98](https://github.com/PerfectPan/snorlax/pull/98) [`54879d6`](https://github.com/PerfectPan/snorlax/commit/54879d63ab12ff305bb4e005ece83227c2edc1d6) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Update `@rivus/agent-kit` to 0.32.0 for the 2026-12-21 LiteLLM pricing snapshot (`gemini-helium`, `gemini-4-helium-eap`, `gpt-6.3-astra`, `glm-5.4`, and updated Gemini 4 rates).

- [#47](https://github.com/PerfectPan/snorlax/pull/47) [`8d5e0cd`](https://github.com/PerfectPan/snorlax/commit/8d5e0cd6fc9ce1bb080823a17ecbb4ee0f36dda9) Thanks [@PerfectPan](https://github.com/PerfectPan)! - `snorlax doctor` ends its human output with a verdict line (`doctor: healthy`, or `doctor: 1 problem found (1 error, 1 warning)`), and exits 1 when unhealthy instead of 0 — the `--json` payload is unchanged, so scripts read `healthy` or the exit code.

- [#82](https://github.com/PerfectPan/snorlax/pull/82) [`9eae477`](https://github.com/PerfectPan/snorlax/commit/9eae4771113a1cb68c469a868a5644ebb7d873b0) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Adopt @rivus/agent-kit 0.29.1 to price reasoning-effort model suffixes and inherit conversation models on Antigravity CLI checkpoint usage.

- [#53](https://github.com/PerfectPan/snorlax/pull/53) [`fd6d356`](https://github.com/PerfectPan/snorlax/commit/fd6d356f8e473167453ffa565d10c0aa9c3fa1bc) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Preserve request and unpriced-request counts in daily snapshots so heatmap details distinguish unpriced usage from partial cost estimates. Older snapshots remain readable and show pricing completeness as unknown rather than implying zero or complete cost.

- [#22](https://github.com/PerfectPan/snorlax/pull/22) [`1658c6f`](https://github.com/PerfectPan/snorlax/commit/1658c6fdb5f2ca34867f2e3b4ab19b82bb8f40ab) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Price long-context requests at the model's tier rates when a single request's total input exceeds its threshold, and stop counting Claude Code's synthetic API-error entries as requests; after upgrading, run `snorlax rebuild --days 30` to reprice the stored buckets with the new table.

- [#45](https://github.com/PerfectPan/snorlax/pull/45) [`5ab8f28`](https://github.com/PerfectPan/snorlax/commit/5ab8f281e3f4cc72269b01cc2da8f9c92d914201) Thanks [@PerfectPan](https://github.com/PerfectPan)! - The scheduled refresh no longer stops when the Node it was installed with is removed. `snorlax install` writes a `refresh.sh` launcher into the data directory — seeded with the running Node's path — and the LaunchAgent and systemd unit start `/bin/sh refresh.sh`, which resolves Node at run time: `node-path` first (Snorlax.app keeps it current), then the fixed fallbacks. `doctor` reports a missing launcher script or no Node anywhere the launcher looks as the errors that stop the schedule, and `uninstall --data` deletes the launcher with the rest.

- [#96](https://github.com/PerfectPan/snorlax/pull/96) [`2967aff`](https://github.com/PerfectPan/snorlax/commit/2967aff9c8d0c2f247934cef1471bc0aa19cca41) Thanks [@nyx-cell](https://github.com/nyx-cell)! - Adopt `@perfectpan/lint-config` `v0.11.0` and deduplicate scheduler binary resolution and doctor checks without changing external behavior.

- [#97](https://github.com/PerfectPan/snorlax/pull/97) [`05b56bd`](https://github.com/PerfectPan/snorlax/commit/05b56bd4d766b57d51bd6516ea2d5c273b5bb789) Thanks [@nyx-cell](https://github.com/nyx-cell)! - Upgrade `@perfectpan/lint-config` to `v0.12.0` and validate workspace `vite.config.ts` files with the shared `@perfectpan/lint-config/vite-config-policy` helper.

- [#91](https://github.com/PerfectPan/snorlax/pull/91) [`e6ee8ff`](https://github.com/PerfectPan/snorlax/commit/e6ee8ff1de0d4994d0faa3428a188bb9536778d8) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Adopt @rivus/agent-kit 0.31.0 to collect OpenCode v2 SQLite usage (`session_message`), new agent usage decoders (Kilo, Cline, Goose, Auggie, Qwen Code), and the updated LiteLLM price snapshot.

- [#18](https://github.com/PerfectPan/snorlax/pull/18) [`9871518`](https://github.com/PerfectPan/snorlax/commit/98715180bbaa845bc8f29f78845d768920d02ca1) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Reorganize the collector by command; an interrupted install now stops launchctl and removes the plist it wrote.

- [#16](https://github.com/PerfectPan/snorlax/pull/16) [`09dbb18`](https://github.com/PerfectPan/snorlax/commit/09dbb18021c90dc3ea50d623a8224a355d3863a3) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Move the collector CLI onto `effect/cli`: commands parse with typed flags, the global `--json`
  stays one JSON object on stdout in every outcome, and failures keep their failure codes and exit codes.
  Alongside the move: the published package no longer lists bundled runtime dependencies (a global install
  failed with E404 on the private protocol workspace link), `doctor` reports a missing or mis-permissioned
  data directory as a failed check instead of creating it, `status` and `snapshot` create no files,
  `snapshot --json` wraps the snapshot as `{ schemaVersion, ok, snapshot }`, and every output — human text
  included — passes through the same redaction.

- [#48](https://github.com/PerfectPan/snorlax/pull/48) [`06305c5`](https://github.com/PerfectPan/snorlax/commit/06305c538cfc895c2f9acf46a332917b46535179) Thanks [@dependabot](https://github.com/apps/dependabot)! - Align the Vite build and test tooling with Vite+ 1.4.0.

- [#20](https://github.com/PerfectPan/snorlax/pull/20) [`58a973a`](https://github.com/PerfectPan/snorlax/commit/58a973a96813ccb18b6217724a9ecae6d1325a6a) Thanks [@PerfectPan](https://github.com/PerfectPan)! - Fix collector review leftovers: `uninstall --data` deletes only a snorlax data directory and no longer rewrites its log afterwards, `doctor` checks the scheduled refresh and the Node it runs, `status` waits for a committing refresh instead of failing, an interrupted `install` boots out a service its bootstrap already loaded, a closed stdout no longer ends in an EPIPE stack, and the package ships the license notices of the dependencies it bundles.
