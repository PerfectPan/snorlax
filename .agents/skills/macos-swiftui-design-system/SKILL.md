---
name: macos-swiftui-design-system
description: Architect, build, or audit an in-repo macOS SwiftUI design system (DESIGN.md + Theme/{Tokens,Surfaces,Controls,WindowChrome} + dual-mode verify-ui). Use when scaffolding a macOS SwiftUI app's theme layer, adapting controls to macOS 26+ Liquid Glass with macOS 14/15 fallbacks, wiring per-window Light/Dark/Auto appearance without mutating NSApp.appearance, or verifying macOS UI via offscreen @2x and live CGWindowID captures.
---

Build zero-dependency, repo-owned macOS SwiftUI design systems structured as `1 + 4 + 1`: one normative `DESIGN.md`, four layered Swift files under `Theme/`, and dual-mode UI verification (headless `@2x` pixel-rail assertions + live `CGWindowID` captures).

When scaffolding a brand-new macOS app or copying boilerplate, load [`references/patterns.md`](references/patterns.md) for ready-to-adapt templates. Inside the Snorlax repository, treat [`DESIGN.md`](../../../DESIGN.md) and `apps/macos/Snorlax/Theme/` as the live reference implementation.

## 1. Architecture (`1 + 4 + 1`)

Four macOS constraints dictate this split:

1. **Desktop pointer density:** Target `24–28pt` toolbar controls, `20–26pt` table rows, explicit hover/press/focus/disabled states, keyboard shortcuts, and an `11pt` font floor enforced inside font constructors (`max(11, size)`).
2. **Four optical Z-planes:**
   - **Z0 Chassis:** `NSVisualEffectView(.underWindowBackground)` plus a translucent adaptive chassis tint (`~0.76` opacity live, `1.0` opaque offscreen and in widgets). Place `.ignoresSafeArea()` on the backdrop so it covers the top `0..48pt` hidden-titlebar band.
   - **Z1 Well (`9pt` continuous squircle):** Recessed inputs, charts, and logs with subtle top inner shadow.
   - **Z2 Plate / Module (`13pt` continuous squircle, concentric with window corners):** Calm, opaque-to-semi-opaque surfaces with a `1pt` tonal outer border and `1pt` top inset specular rim for dense numeric tables, charts, and grouped settings cards. Reserve dynamic refractive glass strictly for Z3.
   - **Z3 Controls (`Capsule()` or floating `14pt` sidebar):** `GlassEffectContainer` + `.glassEffect(.regular.interactive(), in: Capsule())` backed by satin gradient fills for macOS 14/15 compatibility and clean headless `cacheDisplay` output.
3. **Dual-track color resolution:** Standard modifiers (`Text`, `.strokeBorder`, solid `.fill`) consume dynamic `NSColor(name: nil) { appearance in ... }` properties. Types evaluated eagerly inside `body` (`Canvas`, `LinearGradient`, and `.equatable()` views) expose only `resolved(for scheme: ColorScheme)` functions so callers depend explicitly on `@Environment(\.colorScheme)` (and pass `colorScheme` into `.equatable()` structs and their `==`).
4. **Per-window appearance isolation:** Keep `NSApplication.shared.appearance == nil` so `NSStatusItem` keeps native menu bar contrast and `NSApplication.shared.effectiveAppearance` stays an unpolluted KVO source of system appearance. Resolve `Light / Dark / Auto` into a non-nil `ColorScheme` and apply it per content window via `.preferredColorScheme(resolved)`, `window.appearance`, and a freshly resolved sRGB `window.backgroundColor`.

| Layer | Path | Owns |
| --- | --- | --- |
| Spec | `DESIGN.md` | YAML tokens (color, type, radius, spacing), Z-plane rules, `>= 4.5:1` contrast bar, and Do/Don't guardrails read before any UI edit. |
| Tokens | `Theme/Tokens.swift` | Dynamic `NSColor` / `Color`, `resolved(for:)` colors and gradients, shadow colors, spacing rails, and `SF Pro` / `SF Mono` font constructors with `11pt` floor. Primary home for raw hex literals. |
| Surfaces | `Theme/Surfaces.swift` | `GlassGroupContainer`, `.optionalGlassEffect` (single home for `#if compiler(>=6.2)` / `#available(macOS 26.0, *)` `.glassEffect` guards), `.liquidGlassCapsule`, `.surfacePlate`, `.surfaceModule`, `.surfaceWell`, `HairlineRule`, and layout helpers. Keep modifier structs `private`. |
| Controls | `Theme/Controls.swift` | `CapsuleButtonStyle` (neutral / primary / destructive), segmented capsule picker, recessed input well with focus ring, custom capsule switch, and inset-grouped Settings row primitives. |
| Window chrome | `Theme/WindowChrome.swift` | `.hiddenTitlebarWindowChrome`, `WindowBackdropView`, `LiveAppearanceModifier`, and blank-space `WindowDragHandle`. |
| Verification | `verify-ui.sh` + `verify-ui.swift` | Headless `@2x` synthetic worst-case renders with pixel-rail assertions, plus `--live` silent `CGWindowID` captures via `screencapture -l`. |

## 2. Known macOS 26/27 SwiftUI & AppKit Pitfalls

- **`.glassEffect` placement and tint:** Apply `.glassEffect` directly to the labeled control view (after `.background(...)`), rather than to a child shape inside `.background` (which `GlassEffectContainer` can hoist over foreground text). Supply primary/active color via the underlying gradient fill rather than `Glass.tint` (which blanks sibling layers in `NSHostingView.cacheDisplay`).
- **Outer shadow clipping:** Place `.clipShape(shape)` before `.background(shape.fill(...).shadow(...))` so outer drop shadows survive on macOS 14/15 and headless renders.
- **`AppKitWindow` appearance reset and latching:** Setting `window.appearance` alone fails in `SwiftUI.AppKitWindow` because SwiftUI resets `window.appearance` back to `nil` after `updateNSView`; passing `.preferredColorScheme(nil)` latches the last non-nil scheme. Resolve `.auto` through `NSApplication.shared.effectiveAppearance` KVO into a non-nil `ColorScheme`, and resolve `window.backgroundColor` into a concrete sRGB `NSColor` *after* updating `window.appearance` so the window background never stays cached at its initial RGB.
- **Hybrid tables in `AppKitWindow`:** Use `VStack` for bounded lists (`<= 80` rows) because macOS 27 `SwiftUI.AppKitWindow` can unmount or blank `LazyVStack` cells across `orderOut` and live theme switches. Above `80` rows, use `LazyVStack` keyed by `colorScheme` plus a window occlusion-to-visible revision (`NSWindow.didChangeOcclusionStateNotification`) so 500+ row tables stay virtualized without blanking on theme switch or reopen.
- **Custom capsule switch in custom cards:** Prefer a styled `Button` capsule switch with `.accessibilityRepresentation { Toggle(label, isOn: $isOn) }` over `NSSwitch` inside custom-themed cards so active colors, hit targets, and headless `NSHostingView.cacheDisplay` renders match live windows while preserving native Boolean toggle accessibility semantics.
- **Wide-window Settings header alignment:** When detail cards cap at `maxWidth` (e.g., `640pt`), apply the same `.frame(maxWidth:)` centered inside the full-width header `GlassGroupContainer` so floating title and status capsules stay aligned with card rails when the window grows wider.

## 3. Workflow & Completion Criteria

1. **Author or update `DESIGN.md` and `Theme/` modules.**
   - Done when semantic UI colors and Liquid Glass `#available(macOS 26.0, *)` guards live in `Theme/` (leaving only rare view-local decorative exceptions such as static miniature previews documented), all Swift files in `Theme/` are included in the app target and `verify-ui.sh` source list, and every text/CTA pairing clears `>= 4.5:1` contrast in both Light and Dark appearances.
2. **Run headless `@2x` synthetic verification.**
   - Render worst-case data (long identifiers, max row counts, error states) in both Light and Dark using an isolated temporary data directory and an in-memory appearance store (`InMemoryAppearanceStore` or equivalent) so host `UserDefaults` and user data stay untouched.
   - Done when all pixel-rail and height assertions pass, every rendered PNG is visually inspected for clipping, truncation, and alignment, and the temporary output directory is deleted.
3. **Run live `CGWindowID` verification when Screen Recording access is granted.**
   - Check `CGPreflightScreenCaptureAccess()`. Filter `CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID)` to skip SwiftUI's offscreen untitled layer-0 helper window (`guard isOnscreen || !name.isEmpty || layer != 0 else { continue }`) while keeping titled windows (`Console`, `Settings`) and the layer-101 `MenuBarExtra` popover.
   - Capture live windows with `/usr/sbin/screencapture -l <wid> -x -o` across Light mode, a live `Light -> Dark` switch, and an `orderOut -> reopen` transition on tables.
   - Done when every real window capture is visually inspected (confirming `0..48pt` header backdrop coverage, populated tables, single-line identifiers, and wide-window capsule alignment) and the temporary directory containing live captures is immediately deleted (`rm -rf <tmp-dir>`).
   - If Screen Recording or Accessibility access blocks interacting with the installed app, record that gap explicitly and verify using a self-owned temporary `SwiftUI.App` harness with synthetic data in `mktemp -d`.
