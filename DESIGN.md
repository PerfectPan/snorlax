---
name: Snorlax Liquid Glass
description: Native macOS 26/27 Liquid Glass control layer over calm adaptive dark/light telemetry planes for the snorlax popover, console, Settings window, and widget.
colors:
  chassis-bg-light: "#EEF1F6"
  chassis-bg-dark: "#13151B"
  chassis-border-light: "#D2D8E2"
  chassis-border-dark: "#262B38"
  plate-bg-light: "#FFFFFF"
  plate-bg-dark: "#1E222C"
  plate-border-light: "#D8DEE8"
  plate-border-dark: "#262B37"
  plate-hairline-light: "#E5E9F1"
  plate-hairline-dark: "#282D3A"
  module-bg-light: "#FAFBFD"
  module-bg-dark: "#1B1F28"
  module-border-light: "#DCE1EA"
  module-border-dark: "#242935"
  well-bg-light: "#EDF0F5"
  well-bg-dark: "#12151C"
  well-border-light: "#D5DBE5"
  well-border-dark: "#212631"
  ink-primary-light: "#111827"
  ink-primary-dark: "#F4F6FA"
  ink-muted-light: "#526071"
  ink-muted-dark: "#8C95A6"
  accent-cost-light: "#C2410C"
  accent-cost-dark: "#FF9852"
  accent-signal-light: "#EA580C"
  accent-signal-dark: "#FF692E"
  signal-good-light: "#15803D"
  signal-good-dark: "#32D74B"
  bar-lit-light: "#16A34A"
  bar-lit-dark: "#30D158"
  bar-write-light: "#64748B"
  bar-write-dark: "#7E8CA4"
typography:
  console-headline:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "31px"
    fontWeight: 700
    lineHeight: 1.05
    letterSpacing: "-0.03em"
  efficiency-value:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "24px"
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: "-0.025em"
  window-total:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "21px"
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: "-0.025em"
  micro-value:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "14.5px"
    fontWeight: 600
    lineHeight: 1.15
  table-row:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.35
  settings-title:
    fontFamily: "SF Pro Display, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "16px"
    fontWeight: 600
    lineHeight: 1.2
  settings-section:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "12px"
    fontWeight: 600
    lineHeight: 1.25
  settings-row-title:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "13px"
    fontWeight: 500
    lineHeight: 1.3
  settings-footnote:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "11.5px"
    fontWeight: 400
    lineHeight: 1.35
  code-row:
    fontFamily: "SF Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "11.5px"
    fontWeight: 500
    lineHeight: 1.3
  stamp:
    fontFamily: "SF Pro Text, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
  mono-stamp:
    fontFamily: "SF Mono, ui-monospace, SFMono-Regular, Menlo, monospace"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
rounded:
  cell: "2.5px"
  well: "9px"
  plate: "13px"
  control: "999px (Capsule)"
spacing:
  tight: "6px"
  gutter: "10px"
  pad: "11px"
  topbar: "40px"
---

# Design System: Snorlax Liquid Glass

## Overview

**Creative North Star: "Floating Liquid Glass Controls over Calm Telemetry Planes"**

Snorlax aligns with macOS 26/27 Liquid Glass and Apple HIG: dynamic frosted glass lives exclusively on floating controls and navigation capsules, while dense telemetry data sits on calm, high-contrast adaptive surfaces.

- **Control Layer (`#available(macOS 26.0, *)`):** Floating `Capsule()` islands inside `GlassEffectContainer`, using `.glassEffect(.regular.interactive(), in: Capsule())` beneath neutral or warm-vermilion capsule surfaces for primary CTAs and active toggles, seamless unboxed headers with no full-width divider line, and `Capsule()` toolbar search inputs.
- **Content Layer:** Calm adaptive Dark (`#13151B` obsidian chassis, `#1E222C` / `#1B1F28` plates/modules, `#12151C` wells) and Light (`#EEF1F6` cool silver-mist chassis, `#FFFFFF` / `#FAFBFD` plates/modules, `#EDF0F5` wells) surfaces with **`13pt` continuous squircles** concentric with macOS 26/27 window corners and **`9pt` continuous inner wells**.
- **Compatibility:** `MACOSX_DEPLOYMENT_TARGET` remains `14.0`; every macOS 26+ Liquid Glass call degrades cleanly to subtle satin capsules and custom toggle tracks on macOS 14/15.

## Colors & Contrast

All text maintains `>= 4.5:1` contrast in both Dark and Light appearances:

- **Primary / Secondary / Muted Ink:** Light `#111827` / `#334155` / `#526071`; Dark `#F4F6FA` / `#B8BFCB` / `#8C95A6`.
- **Cost & Peak Signal:** Warm amber-coral (`#C2410C` light / `#FF9852` dark) for inline spend and warnings; vibrant signal orange (`#EA580C` light / `#FF692E` dark) for non-text graphics (peak bars, `NOW` markers, focus rings); deeper vermilion (`#C94009` → `#A83105` @ 96% capsules, `#C23D0A` badges) behind `#FFFFFF` text so primary CTAs and badges clear `>= 4.5:1` contrast (solid `4.98:1`–`6.76:1`, `>= 4.70:1` composited over light chassis, `5.30:1` on badges).
- **Health & Cache Signal:** Apple system green (`#15803D` / `#16A34A` light, `#32D74B` / `#30D158` dark).
- **Heatmap Ramp:** GitHub Light (`#EBEDF0` → `#216E39`) in Light Mode; GitHub Dark (`#161A22` → `#39D353`) in Dark Mode.

## Typography

- **UI & Readout Font:** Apple `SF Pro` (`SF Pro Display` / `SF Pro Text`) with `.monospacedDigit()` on every numeric metric, total, percentage, and aligned table column.
- **Code & Identifier Font:** `SF Mono` strictly for technical identifiers (Patchbay model IDs, App Group IDs/paths, doctor check IDs, URL/slot/token inputs) and fixed-width chart timestamps / gauge notches (`00:00`, `10-23`, `5H`, `7D`).
- **The 11pt Floor Rule:** No visible text drops below `11pt`.

## Shapes, Elevation & Controls

- **Seamless Floating Headers:** Neither `ConsoleView` nor `PopoverView` draws a solid boxed topbar strip or horizontal divider line under its header. `ConsoleView` floats its `[badge Snorlax]` brand pill, range keys, device selector, and controls (`Unpriced`, `Sync`, optional `Rebuild`, `Settings`, status pill) directly over the backdrop (`40pt` height centered on `.unifiedCompact` traffic lights at `midY = 20pt`, `leftX = 12pt`).
- **Live Window Materials:** `ConsoleView` uses `NSVisualEffectView` (`.underWindowBackground`) behind a tinted translucent chassis; `PopoverView` uses `.ultraThinMaterial` and delegates outer window framing directly to `MenuBarExtra(.window)`'s native rounded Liquid Glass shell.
- **Concentric Content Planes:** `13pt` continuous squircles for plates, modules, and the heatmap card; `9pt` continuous squircles for chart and form input wells. Light Mode uses a `1pt` outer tonal border + `1pt` inset directional specular rim; Dark Mode uses a single `0.75pt` tonal hairline border (omitting the inner `specularRim` overlay on plates, modules, and sidebar to avoid double-ring buildup).
- **Capsules & Switches:** Buttons, toggle pills (`Unpriced`, `Solo`), overflow menus, segmented pickers, and Patchbay `Filter… ⌘F` all use `Capsule()`.
- **Badges:** `FieldMeterKeycapBadge` appears strictly inside the topbar brand capsule pill, Settings sidebar rows, and Settings quota source rows. Agent lists in `PopoverView` and `Channels` stay clean and typographic.
- **Row Rules:** Quiet `1pt` translucent hairlines (`subtleDivider`, `strongDivider`).
- **Motion (`FieldMeterMotion`):** Sliding Liquid Glass active pills and matched-geometry selection transitions use `glassSlide` (`spring(response: 0.25, dampingFraction: 0.88)`, or `easeOut(0.14)` under Reduce Motion); numeric rollovers via `.contentTransition(.numericText())` and animated `QuotaDialArcCanvas` arcs use `readout` (`snappy(0.22, extraBounce: 0)`, or `nil` under Reduce Motion). Patchbay row stacks disable inherited animations (`.transaction { $0.animation = nil }`) to stay jitter-free.
- **Pointer & Hover:** Native macOS arrow pointer is preserved across all UI controls per Apple HIG (no `pointingHand` on buttons or tabs); interactive controls provide `120ms` (`FieldMeterMotion.hover`) tactile hover highlights (`controlHover`, `rowHover`, darkening `prominentHover`, and contrast-safe `accentCostHover`/`accentDangerHover` text tokens) isolated in leaf views so non-hovered visuals and geometry stay unchanged.

## Layout

- **Menu Bar Popover (`PopoverView`):** Fixed `448pt` width, `11pt` padding, `10pt` vertical gap (`<= 760pt`). Floating brand/sync/device capsules → primary readout plate (`Today | 7 Days | 30 Days`, `100pt` linked chart, 4-cell micro-grid) → optional compact `270°` quota dials → full-width `Agents · <Window>` top 4 with 10-segment VU bars → conditional decode-failure line → floating Liquid Glass action capsules (`Console ⌘O`, `Sync`, optional `Rebuild`, `Settings`, `Quit`).
- **Console Window (`ConsoleView`):** Default `1200 × 820`, min `1080 × 740`, hidden-titlebar window dedicated to telemetry, with a topbar `Settings` (`⌘,`) capsule button.
- **Settings Window (`SettingsView`):** Standalone `720 × 600` (min `680 × 480`; offscreen verifier `720 × 540`) macOS Liquid Glass settings window using `.unified` toolbar style with a full-height (`10pt` top/left/bottom) floating `196pt` Liquid Glass sidebar enclosing the traffic lights (`9pt` concentric top/left clearance, `19pt` plumb line shared with sidebar pills). Features a clean 4-item navigation list (`General`, `Cloud Sync`, `Quotas`, `Diagnostics` — no redundant title row or trailing LED dot), rail-aligned typographic header (`16pt .semibold`, `48pt` height centered at `midY = 26pt` with inline status readout and `.legacy` scrollbar width reservation when overflowing), `y = 48pt` (`96px` @2x) horizon aligning the first sidebar row with the detail content top, shared left/right rails (`x = 220pt` for pane title, section titles, footers, and cards), conditional top scroll-edge feathering (`10pt`) active only after scrolling, unified Settings typography tokens (`settingsTitle`, `settingsSection`, `settingsRowTitle`, `settingsFootnote`), `fieldMeterPlate()` grouped cards, capsule buttons/segmented pickers/switches, and Snorlax-styled **Light / Dark / Auto** thumbnail previews (`io.github.perfectpan.snorlax.appearance`, resolved to a non-nil `ColorScheme` via `NSApp.effectiveAppearance` KVO and applied per content window rather than `NSApp.appearance`). Leaving `Cloud Sync` / `Quotas` or closing Settings clears transient admin tokens and API keys immediately.

## Do's and Don'ts

- **Do** keep dynamic Liquid Glass on floating controls/capsules and calm translucent planes under dense numeric tables and charts.
- **Do** guard macOS 26+ APIs with `#available(macOS 26.0, *)` so macOS 14/15 builds remain valid.
- **Do** resolve `Canvas` colors explicitly from `@Environment(\.colorScheme)` so both Dark and Light renders stay crisp.
- **Don't** box the topbar with a solid strip or horizontal separator rule.
- **Don't** draw a mismatched hardcoded outer border inside `MenuBarExtra(.window)`'s native live popover frame.
- **Don't** drop visible text below `11pt`.
