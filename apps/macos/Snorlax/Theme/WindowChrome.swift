import AppKit
import SwiftUI

/// Subtle translucent under-window backdrop for live windows (never used in offscreen `verify-ui` renders).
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
        if nsView.material != material {
            nsView.material = material
        }
    }
}

private extension ColorScheme {
    var nsAppearance: NSAppearance? {
        NSAppearance(named: self == .dark ? .darkAqua : .aqua)
    }
}


/// Applies a resolved non-nil appearance strictly to each content `NSWindow`.
/// Why: macOS 27 `SwiftUI.AppKitWindow` has two quirks:
/// 1) without `.preferredColorScheme`, `AppKitWindow` resets `window.appearance` back to `nil`
///    after `updateNSView`, leaving `@Environment(\.colorScheme)` stuck when switching `Light -> Dark`;
/// 2) passing `.preferredColorScheme(nil)` latches the prior non-nil scheme.
/// Resolving `.auto` via `NSApplication.shared.effectiveAppearance` KVO into a non-nil `ColorScheme`
/// avoids both bugs while keeping `NSApplication.shared.appearance == nil` so `NSStatusBarWindow` stays native.
private struct WindowAppearanceConfigurator: NSViewRepresentable {
    let colorScheme: ColorScheme

    func makeNSView(context: Context) -> AppearanceView {
        let view = AppearanceView()
        view.targetColorScheme = colorScheme
        return view
    }

    func updateNSView(_ nsView: AppearanceView, context: Context) {
        nsView.targetColorScheme = colorScheme
        nsView.apply()
    }

    final class AppearanceView: NSView {
        var targetColorScheme: ColorScheme = .dark

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            let desired = targetColorScheme.nsAppearance
            if window.appearance?.name != desired?.name {
                window.appearance = desired
                window.viewsNeedDisplay = true
            }
        }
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

struct LiveAppearanceModifier: ViewModifier {
    let enabled: Bool
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if enabled {
            content
                .preferredColorScheme(colorScheme)
                .background(WindowAppearanceConfigurator(colorScheme: colorScheme))
        } else {
            content
        }
    }
}

/// Configures a hidden-titlebar `NSWindow` with unified compact toolbar chrome and per-window appearance.
private struct HiddenTitlebarWindowConfigurator: NSViewRepresentable {
    let toolbarIdentifier: NSToolbar.Identifier
    let colorScheme: ColorScheme
    let applyAppearance: Bool
    var onWindowChange: ((NSWindow) -> Void)? = nil

    func makeNSView(context: Context) -> ConfiguratorView {
        let view = ConfiguratorView()
        view.config = self
        return view
    }

    func updateNSView(_ nsView: ConfiguratorView, context: Context) {
        nsView.config = self
        if let window = nsView.window {
            Self.configure(window, with: self)
            onWindowChange?(window)
        }
    }

    private static func configure(_ window: NSWindow, with config: HiddenTitlebarWindowConfigurator) {
        if window.titleVisibility != .hidden {
            window.titleVisibility = .hidden
        }
        if !window.titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = true
        }
        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }
        if window.isMovableByWindowBackground {
            window.isMovableByWindowBackground = false
        }
        if config.applyAppearance {
            let desired = config.colorScheme.nsAppearance
            if window.appearance?.name != desired?.name {
                window.appearance = desired
                window.viewsNeedDisplay = true
            }
        }
        let targetBg = config.applyAppearance
            ? FieldMeterNSColor.resolvedChassisBg(for: config.colorScheme)
            : FieldMeterNSColor.chassisBg
        if window.backgroundColor != targetBg {
            window.backgroundColor = targetBg
        }
        if window.toolbar?.identifier != config.toolbarIdentifier {
            let toolbar = NSToolbar(identifier: config.toolbarIdentifier)
            toolbar.showsBaselineSeparator = false
            toolbar.isVisible = true
            window.toolbar = toolbar
        } else if let toolbar = window.toolbar, !toolbar.isVisible {
            toolbar.isVisible = true
        }
        if window.toolbarStyle != .unifiedCompact {
            window.toolbarStyle = .unifiedCompact
        }
    }

    final class ConfiguratorView: NSView {
        var config: HiddenTitlebarWindowConfigurator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, let config {
                HiddenTitlebarWindowConfigurator.configure(window, with: config)
                config.onWindowChange?(window)
            }
        }
    }
}

extension View {
    func hiddenTitlebarWindowChrome(
        toolbarId: String,
        colorScheme: ColorScheme,
        isLive: Bool,
        onWindowChange: ((NSWindow) -> Void)? = nil
    ) -> some View {
        ignoresSafeArea(.container, edges: .top)
            .modifier(LivePreferredColorSchemeModifier(enabled: isLive, colorScheme: colorScheme))
            .background(
                HiddenTitlebarWindowConfigurator(
                    toolbarIdentifier: NSToolbar.Identifier(toolbarId),
                    colorScheme: colorScheme,
                    applyAppearance: isLive,
                    onWindowChange: onWindowChange
                )
            )
            .background {
                if isLive {
                    ZStack {
                        WindowBackdropView(material: .underWindowBackground)
                        FieldMeterColor.chassisBg.opacity(0.76)
                    }
                    .ignoresSafeArea()
                } else {
                    FieldMeterColor.chassisBg
                        .ignoresSafeArea()
                }
            }
    }
}

/// Drags the window only when pressing non-interactive topbar background space.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ nsView: DragView, context: Context) {}

    final class DragView: NSView {
        private var mouseDownEvent: NSEvent?

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            mouseDownEvent = event
        }

        override func mouseDragged(with event: NSEvent) {
            guard let startEvent = mouseDownEvent else { return }
            mouseDownEvent = nil
            window?.performDrag(with: startEvent)
        }

        override func mouseUp(with event: NSEvent) {
            mouseDownEvent = nil
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize":
                    window?.performMiniaturize(nil)
                case "None":
                    return
                default:
                    window?.performZoom(nil)
                }
            }
        }
    }
}
