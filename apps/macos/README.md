# macOS app

Menu bar app, Field Meter console window, and desktop widget. The generated `Snorlax.xcodeproj` is not committed.
Visual design tokens and component rules live in [`DESIGN.md`](../../DESIGN.md).

## Layout

- `project.yml` — XcodeGen spec. Targets `Snorlax` (macOS 14+, `LSUIElement`, bundle id `io.github.perfectpan.snorlax`), `SnorlaxWidget`, and logic tests `SnorlaxKitTests`.
- `Base.xcconfig` — Shared Xcode configuration setting an empty default `DEVELOPMENT_TEAM` and optionally including gitignored `Local.xcconfig`.
- `Snorlax/` — SwiftUI `MenuBarExtra` popover (`PopoverView`), `Window("Snorlax", id: "console")` Telemetry Console (`ConsoleView`), standalone `Window("Settings", id: "settings")` Liquid Glass Settings window (`SettingsView`), 4-layer theme directory `Theme/` (`Tokens`, `Surfaces`, `Controls`, `WindowChrome`), charts (`FieldMeterCharts`), and fluid full-width `UsageHeatmapView`. Not sandboxed. Launch never enables `SMAppService` on its own; when Launch at login is already enabled, launch reloads the agent once if the bundle path, plist content, or build version changed.
- `SnorlaxWidget/` — WidgetKit extension, bundle id `io.github.perfectpan.snorlax.widget`, sandboxed. Kind `io.github.perfectpan.snorlax.usage`.
- `SnorlaxKit/` — generated Codable types, snapshot loading, `TelemetryDeck` cross-filtering/metrics, formatting, the collector client, pairing, the directory watcher, and the App Group copy. `swift test` runs here.
- `Launcher/main.swift` — a compiled command-line tool target (`SnorlaxLauncher`), embedded as `Contents/Helpers/snorlax` and signed with Code Sign On Copy.
- `LaunchAgents/io.github.perfectpan.snorlax.refresh.plist` — copied to `Contents/Library/LaunchAgents/`.

There is no Pokémon artwork. The menu bar title is today's token total as text.

## Behavior

The menu title displays a compact meter icon and today's tokens in short form (`812345678` is `812M`). The `448pt` Field Meter popover stays compact enough to fit on a single laptop screen without scrolling: topbar sync badge (hover for relative scan/sync times and decode-failure counts) and device filter strip (when multiple devices are present), clickable `Today`, `7 Days`, and `30 Days` summary cells (cost, tokens, requests or daily average) linked to a `100pt` bar chart (`Today by hour 00–23` with `NOW` marker and hatched future slots, `Last 7 days`, or `Last 30 days` with a 7-day rolling mean line), a 4-cell telemetry micro-grid (cache hit %, effective `$/M`, output tokens and weighted `tok/s`, and average cost per request / unpriced count), optional compact quota dials (see below), full-width `Agents · <Window>` top 4 linked to the selected window with 10-segment VU meters, short tokens, and USD, and an inline decode-failure warning line shown only when failures exist. The 180-day heatmap, device share breakdown, and model rankings live in `Console ⌘O`. Bottom keycap buttons: `Console ⌘O`, `Sync` (`⌘R`), `Rebuild` (when `pricingChanged: true` or rebuilding), `Settings` (`⌘,`), and `Quit`. Opening Console or Settings closes the popover, activates the app, and brings the window to the front.

The `Snorlax` Console window (`1200 × 820`, min `1080 × 740`, opened via `Console ⌘O`) is dedicated to telemetry and cross-filters purely from `snapshot.json`: window scope (`Today`, `7D`, `30D`, `180D`), device scope (`All` or one device), `Unpriced` toggle, and per-agent `Solo` channel buttons. Its topbar includes a `Settings` (`⌘,`) button that opens the standalone Settings window. It renders total consumption with a `1D / 7D / 30D / 180D` reference strip, 4-bucket token anatomy (`Cache read`, `Cache write`, `Uncached in`, `Output / rsn`), efficiency metrics (`Cache hit`, `Output speed`, `Peak / off-peak`; hover `Output speed` or `T/s` for timed-request note) over a 40-tick graduated cache ruler, a 30-day spend chart with 7-day rolling mean, a 24-hour local load profile (`09–12` and `14–18` highlighted), the expanded 180-day GitHub heatmap with 6-month spend/token rollup strip, `Channels` (10-segment VU meters), `Synced devices`, and a 9-column sortable `Model patchbay` (`Model`, `Agent`, `Share`, `In`, `Hit%`, `Out`, `T/s`, `Req`, `USD`) with a weighted total footer. Older `v0.2.0` snapshots lacking optional breakdown or timing fields degrade gracefully (`—` for untimed `tok/s`).

When `snorlax status --json` reports `pricingChanged: true`, the popover warns that costs may be out of date and suggests `snorlax rebuild --days 180`. Status is checked when the popover opens and after a successful `Sync`; a later `false` removes the notice. A failed status check retains the last known notice. The app never starts a rebuild automatically. The **Rebuild** button asks for confirmation before running `snorlax rebuild --days 180` (without `--prune`), rescanning surviving local agent logs and recalculating their costs while preserving recorded usage for hours whose source logs were deleted (and syncing replaced hours when paired). Rebuild uploads replace this device’s rescanned buckets rather than adding usage again. It runs asynchronously with a 10-minute timeout. `Rebuild` and `Sync` are disabled during a rebuild; closing and reopening the popover does not cancel it or start a second command. Completion reloads the snapshot and status, and reports parsing failures or incomplete sync separately. Failure or timeout shows an error and reconciles the snapshot/status without automatically retrying.

When quota snapshots are present, the popover renders a compact `270°` dual-arc instrument dial plate below the primary readout (`58pt` horizontal dials: `1` column for a single dial, `2`-column rows for `2+`, trailing odd row spanning full width with secondary window summary, scrolling past `6` dials) and the Console renders a single-row dial bank below the trend/heatmap row (hidden when empty). Hovering any dial lists all windows or balances and reset times. Manual **Sync** runs `snorlax refresh --quota`. **Settings** (`720 × 600`, min `680 × 480`, offscreen verifier `720 × 540`, opened via `⌘,`, the popover's `Settings` button, or Console's `Settings` button) is a standalone Liquid Glass settings window matching Console's materials and controls, with a floating sidebar (`General`, `Cloud Sync`, `Quotas`, `Diagnostics`) and inset-grouped `fieldMeterPlate()` cards. **General** includes a **Light / Dark / Auto** appearance picker persisted under `UserDefaults` key `io.github.perfectpan.snorlax.appearance` (resolved via `NSApplication.shared.effectiveAppearance` KVO into a non-nil `ColorScheme` and applied per content window so switching `Light`/`Dark`/`Auto` works reversibly across `AppKitWindow`s while keeping the menu bar status item native), Launch at login, device name, collector version, and day-boundary notes. **Quotas** separates **CLI Sources** (Codex/Antigravity toggles) and **API Accounts** from **Add or Update API Key** (Zhipu or DeepSeek; API keys are sent only over `stdin` and cleared from memory on save, error, leaving Quotas, and closing Settings).

Settings → General shows the device name from `snorlax status`. That field is read-only. Settings → Cloud Sync sets the name when you pair: the backend URL, the device name (filled from `snorlax status` when that name is non-empty), and the admin token. The token is sent only on that command's stdin. It is not saved. Leaving Cloud Sync, closing the Settings window, finishing pairing, or unpairing clears it. Minimizing or hiding the window, or switching to another app, does not, so leave Cloud Sync or close the window when you are not using the token. A snapshot that shows this Mac as paired clears it too. `pair` waits up to 300 seconds, because the collector refreshes in that same process. A paired Mac shows the snapshot's sync state and last sync time, and Unpair…. Launch at login is an `SMAppService` toggle for `io.github.perfectpan.snorlax.refresh.plist`. The toggle and `snorlax install` are mutually exclusive — both register the same launchd label — so turn the toggle off before using the CLI; `snorlax install` and `snorlax uninstall` refuse while this app owns the loaded service. Settings → Diagnostics runs `snorlax doctor --json` and shows the Widget App Group identifier and container path.

The app watches the data directory (200 ms debounce, 60 s fallback). A snapshot whose `schemaVersion` is newer than 1 is refused with "The collector is newer than the app; update the app." and is not copied. An accepted snapshot is copied to `snapshot.json` in the App Group container, then `WidgetCenter.reloadAllTimelines()` runs. When the data directory's snapshot is gone — `snorlax uninstall --data` or a hand deletion while the app runs — the app deletes that App Group copy and reloads the timelines, so the widget shows "No snapshot yet". If the App Group copy cannot be deleted, Settings shows the filesystem error instead of silently claiming cleanup succeeded. macOS protects the container, so the CLI cannot delete it; when the app is already deleted before `snorlax uninstall --data` runs, remove the leftover `snapshot.json` in `~/Library/Group Containers/<team id>io.github.perfectpan.snorlax/` by hand.

The widget reads that copy. Small: today's tokens and cost. Medium: today, 7 days, and the top three agents; both caption the snapshot with `as of 15:22`. A missing file, an unavailable container, and a newer snapshot each show their own message, and a snapshot whose day (in the snapshot's time zone) is over shows `—` for Today. One timeline entry, policy `.after(now + 15 minutes)`. The widget reads its snapshot from the App Group container and does not use a home-relative read entitlement.

On launch, when `<data>/node-path` is missing or its Node is older than 22.13, the app runs `/bin/zsh -lc 'command -v node'` (5 s timeout), checks the version, and writes `node-path`. When none is found, the menu shows "Install Node.js 22.13 or later". Discovery runs in the background; the snapshot loads first. `zsh -lc` loads `.zshenv` and `.zprofile` but not `.zshrc`, so a Node that only `.zshrc` initializes — nvm without an `.zprofile` line, for example — is not found; write `<data>/node-path` by hand in that case. `<data>` is `SNORLAX_HOME`, or `~/Library/Application Support/snorlax`.

The compiled launcher resolves `node-path`, otherwise the first `node` in `/opt/homebrew/bin:/usr/local/bin:/usr/bin`; it never searches `PATH` and prints `snorlax: node not found (checked node-path, then /opt/homebrew/bin:/usr/local/bin:/usr/bin)` when none works. It then execs `Contents/Resources/collector/snorlax.mjs` with `execv`. An Xcode build phase runs `pnpm --filter @rivus/snorlax run build` and copies `packages/collector/dist/snorlax.mjs` and its `THIRD_PARTY_LICENSES.md` into `Contents/Resources/collector/`, failing the phase when either file is missing. `pnpm` must be on `PATH` or in `/opt/homebrew/bin` or `/usr/local/bin`.

Swift types are generated from `packages/protocol/schema` by `pnpm --filter @rivus/snorlax-protocol run generate:swift`. Do not edit `SnorlaxKit/Sources/SnorlaxKit/Generated/Protocol.swift`.

The App Group entitlement on the app and the widget is `$(TeamIdentifierPrefix)io.github.perfectpan.snorlax`. Both Info.plists write the expanded value to `AppGroupIdentifier`. With no team, the prefix is empty and the id is `io.github.perfectpan.snorlax`.

Launch never registers a disabled login item on its own; only the Settings toggle enables or disables it. When Launch at login is already `.enabled`, launch compares `(bundlePath, plist SHA-256, CFBundleVersion)` against the last registered fingerprint in `UserDefaults` and runs `unregister()` + `register()` once if the app moved, the embedded plist changed, or the build version advanced, so `smd` and `launchd` drop stale plist registrations after an upgrade.

## Release build and install

Build a signed Release bundle with `MARKETING_VERSION` from `packages/collector/package.json` and a monotonic `CURRENT_PROJECT_VERSION` from `git rev-list --count HEAD`, and install it to `/Applications/Snorlax.app` so LaunchServices and BTM stay pinned to one stable path instead of `DerivedData`:

```bash
./apps/macos/build-release.sh --team <TEAM_ID> --install
```

When `DEVELOPMENT_TEAM = <TEAM_ID>` is set in `apps/macos/Local.xcconfig` (or `/Applications/Snorlax.app` or `DerivedData/Build/Products/Release/Snorlax.app` is already signed with your team), `--team` can be omitted and the script uses that team. On launch, if Launch at login was already enabled, Snorlax automatically re-registers its agent from the installed bundle.

## Local verification (no Apple ID)

`project.yml` and `Base.xcconfig` use Automatic signing with an empty default team. A compile without an Apple ID overrides signing:

```bash
cd apps/macos
xcodegen generate
xcodebuild -project Snorlax.xcodeproj -scheme Snorlax -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath DerivedData \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM= \
  test
```

`test` builds the app (and bundles the collector) and runs `SnorlaxKitTests` without launching Snorlax. `swift test` in `SnorlaxKit` runs the same tests. Do not run the app from this unsigned build if the goal is to avoid writing `~/Library/Application Support/snorlax`: launch discovers Node and creates that directory when `SNORLAX_HOME` is unset.

An ad-hoc signed build needs no Apple ID and fails when an embedded helper is left unsigned:

```bash
cd apps/macos
xcodebuild -project Snorlax.xcodeproj -scheme Snorlax -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath DerivedData \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  DEVELOPMENT_TEAM= \
  build
codesign --verify --deep --strict DerivedData/Build/Products/Debug/Snorlax.app
```

To run the bundled launcher without registering a login item, point `SNORLAX_HOME` at a temporary directory and remove it afterwards:

```bash
H=$(mktemp -d)
printf '%s\n' "$(command -v node)" > "$H/node-path"
SNORLAX_HOME="$H" "DerivedData/Build/Products/Debug/Snorlax.app/Contents/Helpers/snorlax" status --json
s=$?
rm -rf "$H"
exit $s
```

To verify SwiftUI layout alignment without an Apple ID, run the worst-case synthetic `@2x` render and pixel-rail assertion script (keeps PNGs in `$OUT` for inspection, using a temporary `SNORLAX_HOME` so it never touches your data directory):

```bash
OUT=$(mktemp -d)
./apps/macos/verify-ui.sh --out "$OUT"
# After inspecting the PNGs:
rm -rf "$OUT"
```

When macOS Screen Recording permission is enabled for the terminal, capture live running `Snorlax` windows silently by `CGWindowID` (open the menu bar popover or Console once after launch if no content window exists yet) and delete `$OUT` after inspection because live captures contain local usage data:

```bash
OUT=$(mktemp -d)
./apps/macos/verify-ui.sh --live --out "$OUT"
# After inspecting the PNGs:
rm -rf "$OUT"
```

## Owner run (free Personal Team)

Turn signing on before answering whether the App Group works, whether `SMAppService` registration stays enabled, and whether the widget appears in the gallery. A nil container from the unsigned build is not evidence.

1. Xcode and `xcodegen` are installed. Node.js is 22.13 or later. `pnpm` is on `PATH`.
2. From `apps/macos`: `xcodegen generate`, then `open Snorlax.xcodeproj`.
3. Xcode → Settings… → Accounts. Select the Personal Team and note the Team ID. Optionally write `DEVELOPMENT_TEAM = <TEAM_ID>` to `apps/macos/Local.xcconfig` (gitignored and loaded by `Base.xcconfig`) so future regenerations keep your team.
4. Snorlax target → Signing & Capabilities. Automatically manage signing, Team: Personal Team. The App Group is `$(TeamIdentifierPrefix)io.github.perfectpan.snorlax`. App Sandbox stays off.
5. SnorlaxWidget target: the same team, App Sandbox on, the same App Group.
6. Scheme: Snorlax. Product → Run. There is no Dock icon. The menu title stays `Snorlax` until a snapshot loads.
7. Open Settings → Diagnostics. The App Group id should be `<TeamID>.io.github.perfectpan.snorlax`. A path means the container exists. Record that. "App Group container is unavailable for this signature" means the Personal Team could not use the group.
8. To see numbers before a real refresh, copy `packages/protocol/fixtures/snapshot.json` to `<data>/snapshot.json` (the file the menu reads — the App Group copy is the app's output, not its input). The menu reads it on the next open (or within about a minute) and publishes the copy the widget shows. The title becomes `81.2M`.
9. Widget gallery: Edit Widgets, search for Snorlax, add the small or medium size. It shows the copied snapshot. If Snorlax is absent, record that.
10. Settings → General → Open at Login. That is the only `register()` call. Allow the item in System Settings if it asks. The agent runs `snorlax refresh` immediately and every 300 seconds; note that `refresh` scans this Mac's real agent logs under the account that runs it, so turn the toggle on only when that is intended. Record whether the status becomes `enabled`.
11. Turn Open at Login off when the check is finished. Confirm the service is gone:

```bash
launchctl print "gui/$(id -u)/io.github.perfectpan.snorlax.refresh"
```

The print should say the service could not be found. Do not copy the plist into `~/Library/LaunchAgents`.

12. Record the three answers in the validation issue or PR: App Group container, `SMAppService` registration, widget gallery. Second-Apple-ID verification is tracked in [#50](https://github.com/PerfectPan/snorlax/issues/50); the current acceptance scope is in [validation.md](../../docs/development/validation.md).

Heatmap cost details show `unpriced` when every request lacks pricing and `≥` for mixed priced/unpriced usage. Older snapshots without daily pricing counts show cost as unavailable; token intensities remain usable.
