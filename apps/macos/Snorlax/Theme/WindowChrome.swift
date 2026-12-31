import AppKit
import SwiftUI

/// Routes Console and Settings window activation across MenuBarExtra popovers,
/// CommandGroup shortcuts, and local key monitors.
/// Why: `LSUIElement` + `MenuBarExtra(.window)` can drop SwiftUI menu shortcuts when no
/// regular window is key, so a local `keyDown` monitor pairs with `CommandGroup(replacing: .newItem)`
/// to keep `Cmd+O` and `Cmd+,` responsive from any Snorlax window or panel.
@MainActor
final class AppWindowRouter {
    static let shared = AppWindowRouter()

    enum WindowSource: Hashable {
        case popover
        case console
        case settings
    }

    weak var consoleWindow: NSWindow?
    weak var settingsWindow: NSWindow?
    var dismissPopoverHandler: (() -> Void)?
    private var openWindowHandlers: [WindowSource: (String) -> Void] = [:]
    private var keyMonitor: Any?

    func registerOpenWindowHandler(_ handler: @escaping (String) -> Void, for source: WindowSource) {
        openWindowHandlers[source] = handler
    }

    func unregisterOpenWindowHandler(for source: WindowSource) {
        openWindowHandlers.removeValue(forKey: source)
    }

    func openConsole(using openWindow: OpenWindowAction? = nil, dismissPopover: (() -> Void)? = nil) {
        open(
            id: "console",
            title: "Snorlax",
            cachedWindow: { self.consoleWindow },
            using: openWindow,
            dismissPopover: dismissPopover
        )
    }

    func openSettings(using openWindow: OpenWindowAction? = nil, dismissPopover: (() -> Void)? = nil) {
        open(
            id: "settings",
            title: "Settings",
            cachedWindow: { self.settingsWindow },
            using: openWindow,
            dismissPopover: dismissPopover
        )
    }

    func installShortcutMonitorIfNeeded() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard NSApplication.shared.modalWindow == nil,
                      event.window?.attachedSheet == nil,
                      event.window?.sheetParent == nil,
                      event.window?.isSheet != true,
                      NSApplication.shared.keyWindow?.attachedSheet == nil,
                      NSApplication.shared.keyWindow?.sheetParent == nil,
                      NSApplication.shared.keyWindow?.isSheet != true,
                      event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
                    return false
                }
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "o":
                    AppWindowRouter.shared.openConsole()
                    return true
                case ",":
                    AppWindowRouter.shared.openSettings()
                    return true
                default:
                    return false
                }
            }
            return consumed ? nil : event
        }
    }

    private func open(
        id: String,
        title: String,
        cachedWindow: @escaping () -> NSWindow?,
        using openWindow: OpenWindowAction?,
        dismissPopover: (() -> Void)?
    ) {
        // Why: invoke openWindow before dismissing MenuBarExtra so SwiftUI processes the scene request
        // while the popover action environment is still live.
        if let openWindow {
            openWindow(id: id)
        } else {
            preferredOpenWindowHandler()?(id)
        }

        let keyPanel = NSApplication.shared.keyWindow
        (dismissPopover ?? dismissPopoverHandler)?()
        if let panel = keyPanel,
           panel !== consoleWindow,
           panel !== settingsWindow,
           panel.level != .normal,
           !panel.isSheet,
           panel.sheetParent == nil {
            panel.orderOut(nil)
        }

        if let window = resolveWindow(title: title, cached: cachedWindow()) {
            bringToFront(window)
        }

        DispatchQueue.main.async {
            NSApplication.shared.activate()
            if let window = self.resolveWindow(title: title, cached: cachedWindow()) {
                self.bringToFront(window)
            }
        }
    }

    private func preferredOpenWindowHandler() -> ((String) -> Void)? {
        if let keyWindow = NSApplication.shared.keyWindow {
            if keyWindow === consoleWindow, let handler = openWindowHandlers[.console] {
                return handler
            }
            if keyWindow === settingsWindow, let handler = openWindowHandlers[.settings] {
                return handler
            }
            if keyWindow.level != .normal, let handler = openWindowHandlers[.popover] {
                return handler
            }
        }
        for source in [WindowSource.console, .settings, .popover] {
            if let handler = openWindowHandlers[source] {
                return handler
            }
        }
        return nil
    }

    private func resolveWindow(title: String, cached: NSWindow?) -> NSWindow? {
        if let cached { return cached }
        return NSApplication.shared.windows.first { $0.title == title && $0.level == .normal }
    }

    private func bringToFront(_ window: NSWindow) {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }
}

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

enum ScrollerMetrics {
    static func legacyWidth() -> CGFloat {
        NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            : 0
    }
}

/// Configures a hidden-titlebar `NSWindow` with configurable unified toolbar chrome and per-window appearance.
private struct HiddenTitlebarWindowConfigurator: NSViewRepresentable {
    let toolbarIdentifier: NSToolbar.Identifier
    let colorScheme: ColorScheme
    let applyAppearance: Bool
    var toolbarStyle: NSWindow.ToolbarStyle = .unifiedCompact
    var minWindowSize: NSSize? = nil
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
        if window.toolbarStyle != config.toolbarStyle {
            window.toolbarStyle = config.toolbarStyle
        }
        if let minWindowSize = config.minWindowSize, window.minSize != minWindowSize {
            window.minSize = minWindowSize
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
        toolbarStyle: NSWindow.ToolbarStyle = .unifiedCompact,
        minWindowSize: NSSize? = nil,
        onWindowChange: ((NSWindow) -> Void)? = nil
    ) -> some View {
        ignoresSafeArea(.container, edges: .top)
            .modifier(LivePreferredColorSchemeModifier(enabled: isLive, colorScheme: colorScheme))
            .background(
                HiddenTitlebarWindowConfigurator(
                    toolbarIdentifier: NSToolbar.Identifier(toolbarId),
                    colorScheme: colorScheme,
                    applyAppearance: isLive,
                    toolbarStyle: toolbarStyle,
                    minWindowSize: minWindowSize,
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
