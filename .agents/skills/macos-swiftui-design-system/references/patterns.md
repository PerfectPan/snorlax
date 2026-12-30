# Reference Patterns

Copy-ready skeletons for scaffolding a new macOS 14+ SwiftUI app with macOS 26+ Liquid Glass support. Replace `Theme*` names and `io.example.app` identifiers with project-specific equivalents.

## 1. `DESIGN.md` Frontmatter

```yaml
---
name: Example Liquid Glass
description: Native macOS 26/27 Liquid Glass control layer over calm adaptive dark/light content planes.
colors:
  chassis-bg-light: "#EEF1F6"
  chassis-bg-dark: "#13151B"
  plate-bg-light: "#FFFFFF"
  plate-bg-dark: "#1E222C"
  plate-border-light: "#D8DEE8"
  plate-border-dark: "#2D3240"
  well-bg-light: "#EDF0F5"
  well-bg-dark: "#12151C"
  well-border-light: "#D5DBE5"
  well-border-dark: "#252A36"
  ink-primary-light: "#111827"
  ink-primary-dark: "#F4F6FA"
  ink-muted-light: "#526071"
  ink-muted-dark: "#8C95A6"
  accent-signal-light: "#EA580C"
  accent-signal-dark: "#FF692E"
rounded:
  well: "9px"
  plate: "13px"
  control: "999px (Capsule)"
spacing:
  tight: "6px"
  gutter: "10px"
  pad: "11px"
  topbar: "48px"
---
```

## 2. `Theme/Tokens.swift`

```swift
import AppKit
import SwiftUI

enum ThemeNSColor {
    static func adaptive(
        light: UInt32,
        lightAlpha: CGFloat = 1.0,
        dark: UInt32,
        darkAlpha: CGFloat = 1.0
    ) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        }
    }

    static let chassisBg = adaptive(light: 0xEEF1F6, dark: 0x13151B)

    // Concrete sRGB color applied after updating `window.appearance` so AppKit never reuses a cached dark RGB.
    static func resolvedChassisBg(for scheme: ColorScheme) -> NSColor {
        let hex: UInt32 = scheme == .dark ? 0x13151B : 0xEEF1F6
        return NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

enum ThemeColor {
    static let chassisBg = Color.adaptive(light: 0xEEF1F6, dark: 0x13151B)
    static let plateBorder = Color.adaptive(light: 0xD8DEE8, dark: 0x2D3240)
    static let wellBorder = Color.adaptive(light: 0xD5DBE5, dark: 0x252A36)
    static let inkPrimary = Color.adaptive(light: 0x111827, dark: 0xF4F6FA)
    static let inkMuted = Color.adaptive(light: 0x526071, dark: 0x8C95A6)
    static let accentSignal = Color.adaptive(light: 0xEA580C, dark: 0xFF692E)

    // Canvas and `.equatable()` callers use scheme-resolved functions rather than dynamic NSColor properties.
    static func accentSignalResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF692E) : Color(hex: 0xEA580C)
    }

    static func cardShadow(for scheme: ColorScheme) -> Color {
        scheme == .dark ? .black.opacity(0.32) : Color(hex: 0x0F172A, opacity: 0.045)
    }
}

enum ThemeGradient {
    // Deeper vermilion fill behind white CTA text so contrast clears >= 4.5:1 (accentSignal is for non-text graphics).
    static let primaryCap = LinearGradient(
        colors: [Color(hex: 0xC94009, opacity: 0.96), Color(hex: 0xA83105, opacity: 0.96)],
        startPoint: .top,
        endPoint: .bottom
    )

    static func plate(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x222631), Color(hex: 0x1B1F28)]
                : [Color(hex: 0xFFFFFF), Color(hex: 0xFAFBFD)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func specularRim(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [.white.opacity(0.16), .white.opacity(0.03), .clear]
                : [.white.opacity(0.95), .white.opacity(0.28), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }

    static func adaptive(light: UInt32, lightAlpha: CGFloat = 1.0, dark: UInt32, darkAlpha: CGFloat = 1.0) -> Color {
        Color(nsColor: ThemeNSColor.adaptive(light: light, lightAlpha: lightAlpha, dark: dark, darkAlpha: darkAlpha))
    }
}

enum ThemeGrid {
    static let cardInset: CGFloat = 11
    static let outerPadding: CGFloat = 10
    static let settingsRowHorizontalPadding: CGFloat = 14
    static let settingsRowVerticalPadding: CGFloat = 10
}

enum ThemeFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: max(11, size), weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(11, size), weight: weight, design: .monospaced)
    }
}
```

## 3. `Theme/Surfaces.swift`

```swift
import SwiftUI

struct GlassGroupContainer<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct LiquidGlassCapsuleModifier: ViewModifier {
    var prominent: Bool
    var interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let backing = content.background(
            Capsule()
                .fill(prominent ? ThemeGradient.primaryCap : ThemeGradient.plate(for: colorScheme))
        )
        backing.optionalGlassEffect(in: Capsule(), interactive: interactive)
    }
}

private struct SurfacePlateModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        content
            .clipShape(shape)
            .background(
                shape
                    .fill(ThemeGradient.plate(for: colorScheme))
                    .shadow(
                        color: ThemeColor.cardShadow(for: colorScheme),
                        radius: 5,
                        x: 0,
                        y: 2
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(ThemeGradient.specularRim(for: colorScheme), lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .overlay(shape.strokeBorder(ThemeColor.plateBorder, lineWidth: 1).allowsHitTesting(false))
    }
}

extension View {
    @ViewBuilder
    func optionalGlassEffect<S: Shape>(in shape: S, interactive: Bool? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if let interactive {
                glassEffect(.regular.interactive(interactive), in: shape)
            } else {
                glassEffect(.regular, in: shape)
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    func liquidGlassCapsule(prominent: Bool = false, interactive: Bool = true) -> some View {
        modifier(LiquidGlassCapsuleModifier(prominent: prominent, interactive: interactive))
    }

    func surfacePlate() -> some View {
        modifier(SurfacePlateModifier())
    }
}
```

## 4. `Theme/WindowChrome.swift` & Appearance Store

```swift
import AppKit
import SwiftUI

enum AppAppearance: String, CaseIterable, Codable, Sendable {
    case light, dark, auto
}

@MainActor
protocol AppearanceStore {
    func load() -> AppAppearance
    func save(_ appearance: AppAppearance)
}

@MainActor
final class InMemoryAppearanceStore: AppearanceStore {
    private var value: AppAppearance
    init(initial: AppAppearance = .auto) { self.value = initial }
    func load() -> AppAppearance { value }
    func save(_ appearance: AppAppearance) { value = appearance }
}

// Observe `NSApplication.shared.effectiveAppearance` in the app model (never mutate `NSApplication.shared.appearance`):
//   let next: ColorScheme = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
// Resolve `.auto` into a non-nil `ColorScheme` and apply both `.preferredColorScheme(resolved)` and `window.appearance`.

struct WindowBackdropView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
    }
}

private struct LivePreferredColorSchemeModifier: ViewModifier {
    let enabled: Bool
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if enabled {
            content.preferredColorScheme(colorScheme)
        } else {
            content
        }
    }
}

private struct HiddenTitlebarWindowConfigurator: NSViewRepresentable {
    let toolbarIdentifier: NSToolbar.Identifier
    let colorScheme: ColorScheme
    let applyAppearance: Bool

    func makeNSView(context: Context) -> NSView {
        let view = ConfiguratorView()
        view.config = self
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ConfiguratorView else { return }
        view.config = self
        if let window = view.window { Self.configure(window, with: self) }
    }

    private static func configure(_ window: NSWindow, with config: Self) {
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        if config.applyAppearance {
            let desired = NSAppearance(named: config.colorScheme == .dark ? .darkAqua : .aqua)
            if window.appearance?.name != desired?.name {
                window.appearance = desired
                window.viewsNeedDisplay = true
            }
        }
        let targetBg = ThemeNSColor.resolvedChassisBg(for: config.colorScheme)
        if window.backgroundColor != targetBg { window.backgroundColor = targetBg }
        if window.toolbar?.identifier != config.toolbarIdentifier {
            let toolbar = NSToolbar(identifier: config.toolbarIdentifier)
            toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar
        }
        window.toolbarStyle = .unifiedCompact
    }

    final class ConfiguratorView: NSView {
        var config: HiddenTitlebarWindowConfigurator?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, let config { HiddenTitlebarWindowConfigurator.configure(window, with: config) }
        }
    }
}

extension View {
    func hiddenTitlebarWindowChrome(
        toolbarId: String,
        colorScheme: ColorScheme,
        isLive: Bool
    ) -> some View {
        ignoresSafeArea(.container, edges: .top)
            .modifier(LivePreferredColorSchemeModifier(enabled: isLive, colorScheme: colorScheme))
            .background(
                HiddenTitlebarWindowConfigurator(
                    toolbarIdentifier: NSToolbar.Identifier(toolbarId),
                    colorScheme: colorScheme,
                    applyAppearance: isLive
                )
            )
            .background {
                if isLive {
                    ZStack {
                        WindowBackdropView(material: .underWindowBackground)
                        ThemeColor.chassisBg.opacity(0.76)
                    }
                    .ignoresSafeArea()
                } else {
                    ThemeColor.chassisBg
                        .ignoresSafeArea()
                }
            }
    }
}
```

## 5. `verify-ui` Live Capture Filter

```swift
guard CGPreflightScreenCaptureAccess() else { exit(4) }
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for entry in list where (entry[kCGWindowOwnerName as String] as? String) == "ExampleApp" {
    guard let wid = entry[kCGWindowNumber as String] as? Int,
          let bounds = entry[kCGWindowBounds as String] as? [String: Any],
          let w = bounds["Width"] as? Double, let h = bounds["Height"] as? Double,
          w >= 400, h >= 100 else { continue }
    let name = (entry[kCGWindowName as String] as? String) ?? ""
    let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
    let isOnscreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
    // Skip SwiftUI's untitled offscreen layer-0 helper window while keeping titled windows and layer-101 popovers.
    guard isOnscreen || !name.isEmpty || layer != 0 else { continue }
    // Run `/usr/sbin/screencapture -l <wid> -x -o <outDir>/live-window-<wid>.png` and delete <outDir> after inspection.
}
```
