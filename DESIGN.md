---
name: Snorlax Field Meter
description: Daylight bench instrument visual system for the snorlax macOS menu bar popover, console window, and widget.
colors:
  chassis-bg: "#E7E6E0"
  topbar-bg: "#DCDBD3"
  chassis-border: "#B6B5AD"
  plate-bg: "#FAF9F5"
  plate-active: "#F3F1E9"
  plate-border: "#B5B4AC"
  plate-hairline: "#DCDAD1"
  module-bg: "#F3F2ED"
  module-border: "#B8B7AF"
  well-bg: "#EEEDE6"
  well-border: "#C9C8BF"
  ink-primary: "#1A1B18"
  ink-muted: "#56574F"
  accent-cost: "#9E2F00"
  accent-signal: "#FF4F00"
  accent-signal-lip: "#B83800"
  signal-good: "#116329"
  bar-lit: "#2DA44E"
  bar-write: "#94A3B8"
  heatmap-plate: "#FAF9F6"
  github-l0: "#EBEDF0"
  github-l1: "#9BE9A8"
  github-l2: "#40C463"
  github-l3: "#30A14E"
  github-l4: "#216E39"
typography:
  console-headline:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "32px"
    fontWeight: 700
    lineHeight: 1.05
    letterSpacing: "-0.035em"
  efficiency-value:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "25px"
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: "-0.025em"
  window-total:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "22px"
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: "-0.03em"
  micro-value:
    fontFamily: "SF Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "15px"
    fontWeight: 700
    lineHeight: 1.15
  table-row:
    fontFamily: "SF Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.35
  stamp:
    fontFamily: "SF Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
rounded:
  cell: "2px"
  key: "3px"
  control: "4px"
  plate: "5px"
  chassis: "10px"
spacing:
  tight: "6px"
  gutter: "10px"
  pad: "11px"
  topbar: "13px"
components:
  button-cap:
    backgroundColor: "#F4F3EE"
    textColor: "{colors.ink-primary}"
    typography: "{typography.stamp}"
    rounded: "{rounded.control}"
    padding: "7px 6px"
  button-cap-primary:
    backgroundColor: "{colors.accent-signal}"
    textColor: "#111210"
    typography: "{typography.stamp}"
    rounded: "{rounded.control}"
    padding: "7px 6px"
  key-toggle:
    backgroundColor: "transparent"
    textColor: "#41423B"
    typography: "{typography.stamp}"
    rounded: "{rounded.key}"
    padding: "3px 9px"
  key-toggle-active:
    backgroundColor: "#1B1D1B"
    textColor: "#F4F3EE"
    typography: "{typography.stamp}"
    rounded: "{rounded.key}"
    padding: "3px 9px"
  readout-plate:
    backgroundColor: "{colors.plate-bg}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.plate}"
  module-plate:
    backgroundColor: "{colors.module-bg}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.plate}"
    padding: "10px 12px"
  chart-well:
    backgroundColor: "{colors.well-bg}"
    textColor: "{colors.ink-primary}"
    rounded: "{rounded.control}"
    padding: "7px 8px"
---

# Design System: Snorlax Field Meter

## Overview

**Creative North Star: "Daylight Bench Instrument"**

Snorlax Field Meter models a portable laboratory recorder sitting in daylight rather than a generic SaaS dashboard. The surface mode is **Operate**: users scan token volume, spend, prompt-cache efficiency, generation speed (`tok/s`), and cross-device sync state within seconds, using crisp tabular numerals, high-contrast ink, and compact tactile controls.

The outer shell uses warm putty (`#E7E6E0`) and a slightly darker machined topbar (`#DCDBD3`). Inside it sit light daylight-paper readout plates (`#FAF9F5`), neutral instrument modules (`#F3F2ED`), and recessed chart wells (`#EEEDE6`). Every surface shares the same light instrument color scheme regardless of system dark mode, keeping numeric contrast stable and avoiding dark cutout panels inside a light frame.

Confirmed visual anti-references: generic white-and-grey SaaS card grids, dark `#141714` OLED boxes embedded inside light frames, decorative corner screws, and multi-hue confetti heatmaps.

**Key Characteristics:**

- Warm-putty chassis with light daylight-paper readout plates and hairline internal dividers.
- High information density without crowding, bounded by a strict `11pt` minimum text size.
- Single-purpose accent colors: signal orange for cost, peaks, active states, and unpriced warnings; GitHub green for cache reads, activity intensity, and healthy sync.
- Edge-to-edge fluid square heatmap columns with zero dead right-side gutter.
- Honest telemetry labels: untimed models display `—`, unpriced windows display `unpriced` or `≥ $x.xx`, and missing history days are outlined instead of painted as zero.

## Colors

The palette stays neutral and paper-bright so only spend anomalies, active controls, and cache/activity signals carry chroma.

### Primary

- **Signal Orange** (`#FF4F00`): Active primary keycap fill, active window top border, peak chart bar, `NOW` marker, `Solo` button active fill, unpriced badge, and brand LED indicator.
- **Cost Orange** (`#9E2F00`): Inline USD figures, uncached-input readout text, and active `NOW` axis label (deepened from `#FF4F00` for `>= 4.5:1` small-text contrast on light paper).
- **Signal Lip** (`#B83800`): Border and bottom `3px` tactile lip on the primary orange keycap button.

### Secondary

- **Cache Good Green** (`#116329`): Cache-hit percentages, healthy sync status dot, timed `tok/s` readouts, and active device dot.
- **Bar Lit Green** (`#2DA44E`): Active trend chart bars, mid-range VU LED segments, cache-read ruler ticks, and device share bars.
- **Cache Write Slate** (`#94A3B8`): Cache-write segment in the 40-tick graduated cache ruler.

### Neutral

- **Chassis Putty** (`#E7E6E0`) and **Topbar Putty** (`#DCDBD3`): Outer window/popover frame and control bar, framed by **Chassis Border** (`#B6B5AD`).
- **Daylight Paper** (`#FAF9F5`) and **Active Paper** (`#F3F1E9`): Primary numeric readout plate and selected window cell, subdivided by **Plate Hairline** (`#DCDAD1`) and framed by **Plate Border** (`#B5B4AC`).
- **Module Paper** (`#F3F2ED`, border `#B8B7AF`): Secondary panels (Agents, Devices, Trends, Model Patchbay).
- **Chart Well** (`#EEEDE6`, border `#C9C8BF`): Recessed background behind intraday, 7-day, 30-day, and 24-hour charts.
- **Ink Primary** (`#1A1B18`) and **Ink Muted** (`#56574F`): Primary values/headers and secondary technical stamps/axes.

### Contribution Heatmap Ramp (GitHub Light)

- **Heatmap Plate** (`#FAF9F6`) with 1px inner cell stroke `rgba(27, 31, 35, 0.06)`.
- **Level 0** (`#EBEDF0`), **Level 1** (`#9BE9A8`), **Level 2** (`#40C463`), **Level 3** (`#30A14E`), **Level 4** (`#216E39`).

### Named Rules

**The Daylight Plate Rule.** Readout plates stay light paper (`#FAF9F5`) inside the `#E7E6E0` chassis. Never embed dark OLED cutout boxes inside a light chassis.

**The Signal Orange Rule.** Reserve `#FF4F00` and `#9E2F00` for cost, peak bars, active states, `NOW` markers, and unpriced warnings. Never use orange as a decorative wash or passive divider.

**The GitHub Heatmap Rule.** Contribution heatmaps use only the 5-step GitHub Light green ramp (`#EBEDF0` through `#216E39`) on `#FAF9F6`. Never mix orange, mint, and black cells inside the calendar grid.

## Typography

**Display / Numeric Fonts:** Apple `SF Pro` (`SF Pro Display` / `SF Pro Text`) with `tabular-nums` (`.monospacedDigit()` in SwiftUI) for headline token totals, window strip totals, and efficiency metrics.

**Technical / Data Font:** `SF Mono` for topbar stamps, axis ticks, table cells, channel labels, button caps, and status lines.

### Hierarchy

- **Console Headline** (`SF Pro`, `32px`, `700`, line-height `1.05`, tracking `-0.035em`): Selected-window total tokens in the Console primary readout plate.
- **Efficiency Value** (`SF Pro`, `25px`, `700`, line-height `1.1`, tracking `-0.025em`): Cache hit %, output speed (`tok/s`), and peak/off-peak figures.
- **Window Total / Console Cost** (`SF Pro` / `SF Mono`, `22px`, `700`, line-height `1.1`, tracking `-0.03em`): Popover `Today / 7 Days / 30 Days` token totals and Console headline cost.
- **Micro Value** (`SF Mono`, `15px` in Console 4-bucket anatomy / `12.5px` in Popover 4-cell micro-grid, `700`, line-height `1.15`): Keeps 10-character values like `≥ $0.388/M` unscaled and baseline-aligned inside the `448pt` Popover without shrinking individual cells.
- **Table & Channel Rows** (`SF Mono`, `12px`, `400–700`): Model tables, agent channels, and device rows.
- **Stamp & Axis Floor** (`SF Mono`, `11px`, `500–700`): Module headers, chart axis ticks, legend labels, filter keys, and button caps.

**The 11pt Floor Rule.** No visible text in the popover, console, heatmap, or chart axes drops below `11pt` (`11px`).

## Layout

- **Menu Bar Popover (`PopoverView`):** Fixed `448pt` width, vertical stack with `11pt` chassis padding and `10pt` module gap, sized to fit on a single laptop screen without scrolling in normal operation. Deep exploration (`180d` heatmap, device share, and model rankings) lives in `Console ⌘O`.
  1. Topbar (`SNORLAX` + LED + sync status badge with hover tooltip carrying relative scan/sync times and decode-failure counts + inline device filter keys when multiple devices exist).
  2. Operational notices (Node missing, snapshot load error, pricing-changed rebuild banner, refresh error) when active.
  3. Primary readout plate: 3-column clickable window strip (`Today | 7 Days | 30 Days`) -> `100pt` window-linked chart (`82pt` plot + `18pt` exact axis) -> 4-cell hairline micro-grid (`Cache | Eff / 1M | Output | Avg/req`).
  4. Optional compact `PopoverQuotasPlate`: `2`-column horizontal `58pt` dual-arc dials (single column for 1 dial; trailing odd row spans full width with secondary window summary; hover tooltips list all windows/balances; vertical scroll capped at `208pt` only above 6 dials).
  5. Full-width `Agents · <Window>` Top 4 module following the selected `Today | 7 Days | 30 Days` window (agent name, 10-segment VU meter, short token total, USD).
  6. Conditional decode-failure warning line (omitted when healthy) and tactile bottom keycap bar (`Console ⌘O`, `Sync` `⌘R`, optional `Rebuild`, `Setup` `⌘,`, `Quit`).
- **Console Window (`ConsoleView`):** Default `1200 × 820`, minimum `1080 × 740`, using `.windowStyle(.hiddenTitleBar)` with a unified top-lit light topbar extending behind the native traffic lights (`NSAppearance(named: .aqua)`, transparent titlebar, drag handle on non-interactive topbar background).
  1. Topbar: traffic light clearance (`78pt` leading), 3D brand keycap badge + `SNORLAX`, `Telemetry | Setup` mode switch (`⌘,`, replacing the standalone Settings window), and in Telemetry mode: window keys (`Today | 7D | 30D | 180D`), device keys (`All (n) | <devices>` up to 16 chars (`15 + …`) with overflow menu on narrow widths), `Unpriced` toggle, `Sync` (`⌘R`), optional `Rebuild`, and live sync/version stamp (hover for relative scan/sync times and decode-failure counts).
  2. Setup mode (`SettingsView`): integrated 2-column 3D hardware setup deck inside the same Console chassis — left column houses `Device & collector`, `Cloud sync`, `Launch at login`, and `Day boundaries`; right column houses `Quota sources` (CLI toggles, API account slots, key entry) and `Diagnostics` (collapsible Widget App Group well and `snorlax doctor` output). Leaving Setup or closing Console clears transient admin tokens and API keys immediately.
  3. Row 1 (fixed): Consumption & 4-bucket anatomy plate (`1.24fr`) beside Efficiency & 40-tick Cache Ruler module (`1fr`).
  4. Row 2 (fixed): Unified trends module placing `30-day spend + 7d avg` (`minHeight = 90pt`, expanding vertically to stay flush with the heatmap card) + `24h load profile` (`36pt`) beside fluid full-width `180d GitHub heatmap` + `6-month rollup strip` (`1:1` square cells filling 100% edge-to-edge as the window widens, with a height-adaptive `maxCellHeight` guard on wide/short windows so `Channels` and `Synced devices` remain visible).
  5. Row 3 (fills remaining window height, adaptive outer scroll fallback only if banners or short windows shrink below comfortable row height): Left rack (`416pt`, internally scrollable `Channels` with 3D agent keycap badges and `Solo` buttons above capped-height `Synced devices`) flush at the bottom edge with the right 9-column sortable `Model patchbay` (pinned header & `Total / weighted` footer, internally scrollable model rows, dynamic scrollbar-aware column alignment).
- **Fluid Full-Width Heatmap:** Week columns divide 100% of available width into equal `1:1` square cells (`HeatmapGridLayout` in SwiftUI, `repeat(weeks, minmax(0, 1fr))` + `aspect-ratio: 1` in web prototypes) so no blank gap opens on the right edge.

## Elevation & Depth

Structure uses consistent top-down physical lighting across the warm daylight chassis: subtle vertical surface gradients, `1pt` inset specular top bevels inside crisp `1pt` outer borders, tight contact shadows, and sunken concave wells rather than soft SaaS drop shadows.

- **Outer Chassis & Topbar:** `1pt` `#B6B5AD` border with a top-lit brushed putty topbar gradient (`#E5E4DD → #D4D3CA`) and `1pt` top specular highlight.
- **Readout Plate:** Top-lit daylight gradient (`#FFFFFF → #F6F5EF`), `1pt` inset specular bevel, outermost `1pt` `#B5B4AC` border, divided internally by `1pt` `#DCDAD1` hairlines, with a tight `2.5pt` contact shadow.
- **Instrument Modules:** Top-lit gradient (`#F9F8F4 → #ECEBE3`), `1pt` inset specular bevel, outermost `1pt` `#B8B7AF` border.
- **Chart & Input Wells:** Concave recessed gradient (`#E5E4DC → #F0EFE9` for charts, `#F3F2EC → #FAF9F5` for inputs), `3.5pt` top inner shadow, `1pt` border (`#C9C8BF` / `#BDBCB3`, switching to `#FF4F00` on focus), and a `1pt` bottom outer light lip.
- **Segmented Tracks & Active Pills:** Sunken `#C4C3BA → #D3D2C9` capsule track holding sculpted dark anodized graphite pills (`#353835 → #171917`) with `1pt` top specular rims.
- **Tactile Keycaps & Badges:** Convex gradient buttons (`#FDFCF9 → #E9E7DE` neutral, `#FF641E → #E94500` primary) with `1pt` specular bevels and `3pt` bottom extruded lips compressing to `1pt` on press; dark anodized mini keycap badges (`FieldMeterKeycapBadge`) carry crisp vector/SF Symbol phosphor glyphs for brand, agents, and quota providers.
- **Hardware Toggle Switches:** `36 × 20pt` sunken capsule track (ON: `#1A7F37 → #116329`) with a raised convex `16 × 16pt` keycap thumb.

## Shapes

Radii stay tight and architectural: `10px` on the outer window/popover chassis, `5px` on readout/module/heatmap plates, `4px` on chart wells and tactile keycaps, `3px` on segmented toggle keys, and `2px` on heatmap squares and LED segments.

## Components

- **Window Selector Strip + Linked Chart:** Three equal buttons separated by vertical hairlines. Selecting a window paints a `2.5pt` `#FF4F00` top accent line, shifts background to `#F3F1E9`, and switches the recessed `100pt` chart between `Today by hour (00–23)` (with dashed `NOW` line and hatched future slots), `Last 7 days`, and `Last 30 days` (with `#1A1B18` 7-day rolling mean line).
- **40-Tick Cache Ruler:** 40 vertical ticks (`21pt` major every 4th tick, `11pt` minor) over a `1pt` `#1A1B18` baseline. Ticks fill left-to-right: `#2DA44E` (cache read), `#94A3B8` (cache write), `#FF4F00` (uncached live input). Legend labels `Read`, `Write` (with `#94A3B8` swatch), and `Live`.
- **VU Meter Bars:** Segmented `10`-segment horizontal bars in both the Popover full-width `Agents` module and Console `Channels`. Lit segments transition from `#1E201C` (low) to `#2DA44E` (mid) to `#FF4F00` (peak); unlit segments use `#D5D4CC`.
- **Tactile Keycap Buttons:** Monospace uppercase/title labels, `#F4F3EE` neutral or `#FF4F00` primary, `1pt` border and `3pt` bottom lip, disabled state reduces opacity without shifting layout.
- **Solo Channel Toggle:** Compact bordered key inside each Console `Channels` row. When active (`#FF4F00` fill, `#111210` dark text), filters the top telemetry plates and Model Patchbay to that agent.
- **Model Patchbay Table:** 9 sortable columns (`T/s` column `52pt`+ adaptive, compact `compactTokensPerSecond` format scaling through `K`/`M`/`B` with rounding-boundary rollovers, hover tooltip explaining timed-request weighting) with `1.5pt` `#1A1B18` header/footer rules, dashed/subtle `#E0DFD7` row rules, orange unpriced count badge, and a `Total / weighted` summary footer. `Model` and `Agent` stay grouped on wide displays while surplus width expands numeric gaps.
  - Inline header filter bar: optional `Agent ▾` menu (when multiple agents exist and `Solo` is inactive), `All | Timed | Unp` facet keys, and a recessed `Filter… ⌘F` search input (`#FAF9F5` fill, `#FF4F00` border on focus, `Esc` clears query). Active filters switch the footer to `Filtered / weighted` with matching share % and recomputed weighted metrics.
- **Desktop Widget (`SnorlaxWidget`):** Uses matching `.monospacedDigit()` typography, `#9E2F00` cost ink, and `#116329` cache-hit ink while retaining standard WidgetKit `.containerBackground(.background, for: .widget)` compatibility.
- **Account Quota Dials (`QuotaDialView`):** `270°` open-bottom concentric dual-arc horizontal instrument dials (`135°` to `405°`) inside a `#FAF9F5` plate divided by `1pt` `#DCDAD1` hairlines. Five outer bezel ticks mark `0 / 25 / 50 / 75 / 100%` (`#C7C6BE`), the unlit track uses `#D5D4CC`, the outer `3.5pt` round-cap arc displays the primary/bottleneck remaining window in `#2DA44E` (healthy) or `#FF4F00` (warning at `<= 15%`, `< 10 CNY`, or `< 2 USD`), error/auth states use a dashed orange ring without a fabricated progress arc, empty ok readings use an unlit track with `—` / `N/A`, and the inner `2.5pt` arc displays the secondary window in `#94A3B8`. Center numerals use bold tabular `SF Pro` (`13pt`), constrained inside the innermost rendered arc clearance; the bottom notch uses `11pt` `SF Mono` bold (`5H`, exact whole-day `ND` such as `1D`/`7D`/`28D`/`30D`, `CNY`, `USD`, `AUTH`, `OFF`, `N/A`). Small text uses `#9E2F00` (cost/warning) and `#116329` (positive status), and primary `#FF4F00` keycaps use `#111210` dark ink (`>= 4.5:1` contrast). Popover arranges `58pt` horizontal dials in `1` column for a single dial or `2`-column rows for `2+` dials (trailing odd row spans full width and shows a secondary window summary; hover tooltips list all windows and coexisting balances; vertically scrolling past `6` dials with `208pt` max height); Console renders a compact single-row horizontal dial bank (`62pt` dials beside left-aligned labels, reusing secondary summaries when cell width is `>= 310pt`, scrolling horizontally when `185pt` minimum cell widths exceed available row width) below Row 2 inside the upper measured stack so `Channels` and `Synced devices` remain visible at `1200 × 820`. Both hide when empty.

## Do's and Don'ts

### Do:

- **Do** enforce the `11pt` minimum font size across every label, axis tick, badge, and table cell.
- **Do** force `.environment(\.colorScheme, .light)` on Field Meter chassis surfaces so light paper plates always maintain ≥4.5:1 ink contrast.
- **Do** keep heatmap cells `1:1` squares that fill 100% of their container width using the 5-step GitHub Light green ramp.
- **Do** use tabular/monospaced numerals on every live metric, axis tick, and right-aligned table column.
- **Do** show honest fallbacks (`—` for untimed `tok/s`, `unpriced` / `≥ $x.xx` for incomplete pricing, dashed outline for missing heatmap days).

### Don't:

- **Don't** embed dark `#141714` OLED boxes or glassmorphism blurs inside the daylight chassis.
- **Don't** add decorative corner screws, side-bar accent stripes on rounded cards, or non-data sparklines.
- **Don't** mix orange, black, or mint colors into the GitHub contribution heatmap grid.
- **Don't** drop chart axes or stamps below `11pt` or leave a fixed-width blank gap on the right side of the heatmap.
- **Don't** nest rounded bordered cards three layers deep; use `1pt` internal hairlines inside one plate instead.
