import AppKit
import SnorlaxKit
import SwiftUI

@main
struct SnorlaxApp: App {
    @StateObject private var model = MenuModel()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
        } label: {
            MenuBarLabelView(title: model.menuTitle)
        }
        .menuBarExtraStyle(.window)

        Window("Snorlax", id: "console") {
            ConsoleView(model: model)
                .frame(minWidth: 1080, minHeight: 740)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 820)
        .commands {
            SnorlaxCommands()
        }

        Window("Settings", id: "settings") {
            SettingsView(model: model)
                .frame(minWidth: 680, minHeight: 480)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 540)
    }
}

private struct SnorlaxCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Console") {
                AppWindowRouter.shared.openConsole(using: openWindow)
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                AppWindowRouter.shared.openSettings(using: openWindow)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }
}

private struct MenuBarLabelView: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: MenuBarMeterIcon.templateImage)
                .accessibilityHidden(true)
            Text(title)
                .monospacedDigit()
                .rollingNumericText()
                .animation(FieldMeterMotion.readout(reduceMotion: reduceMotion), value: title)
        }
    }
}

private enum MenuBarMeterIcon {
    static let templateImage: NSImage = {
        let size = NSSize(width: 12, height: 12)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            let bars: [(x: CGFloat, height: CGFloat)] = [
                (1.2, 5.0),
                (4.9, 10.5),
                (8.6, 7.5)
            ]
            for bar in bars {
                let rect = NSRect(x: bar.x, y: 0.75, width: 2.2, height: bar.height)
                NSBezierPath(roundedRect: rect, xRadius: 0.75, yRadius: 0.75).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
