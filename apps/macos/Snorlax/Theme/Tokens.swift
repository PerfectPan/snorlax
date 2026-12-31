import AppKit
import SwiftUI

enum FieldMeterNSColor {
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

/// Adaptive dual-theme tokens harmonized with macOS 26/27 Liquid Glass:
/// floating glass capsules over calm obsidian dark or porcelain-silver light data planes.
enum FieldMeterColor {
    static let chassisBg = Color.adaptive(light: 0xEEF1F6, dark: 0x13151B)
    static let chassisBorder = Color.adaptive(light: 0xD2D8E2, dark: 0x262B38)

    static let plateBg = Color.adaptive(light: 0xFFFFFF, dark: 0x1E222C)
    static let plateActive = Color.adaptive(light: 0xF3F6FA, dark: 0x262B38)
    static let plateBorder = Color.adaptive(light: 0xD8DEE8, dark: 0x262B37)
    static let plateHairline = Color.adaptive(light: 0xE5E9F1, dark: 0x282D3A)

    static let moduleBorder = Color.adaptive(light: 0xDCE1EA, dark: 0x242935)
    static let moduleDivider = Color.adaptive(light: 0xE5E9F1, dark: 0x262B37)
    static let subtleDivider = Color.adaptive(light: 0x0F172A, lightAlpha: 0.055, dark: 0xFFFFFF, darkAlpha: 0.06)
    static let strongDivider = Color.adaptive(light: 0x0F172A, lightAlpha: 0.13, dark: 0xFFFFFF, darkAlpha: 0.14)

    static let wellBorder = Color.adaptive(light: 0xD5DBE5, dark: 0x212631)
    static let inputWellBorder = Color.adaptive(light: 0xCDD4E0, dark: 0x252A36)

    static let inkPrimary = Color.adaptive(light: 0x111827, dark: 0xF4F6FA)
    static let inkSecondary = Color.adaptive(light: 0x334155, dark: 0xB8BFCB)
    static let inkMuted = Color.adaptive(light: 0x526071, dark: 0x8C95A6)

    static let accentCost = Color.adaptive(light: 0xC2410C, dark: 0xFF9852)
    static let accentCostHover = Color.adaptive(light: 0x9A3412, dark: 0xFDBA74)
    static let accentSignal = Color.adaptive(light: 0xEA580C, dark: 0xFF692E)
    static let accentBadgeFill = Color(hex: 0xC23D0A)
    static let accentDanger = Color.adaptive(light: 0xDC2626, dark: 0xFB7185)
    static let accentDangerHover = Color.adaptive(light: 0xB91C1C, dark: 0xFDA4AF)
    static let inkOnAccent = Color.white

    static let signalGood = Color.adaptive(light: 0x15803D, dark: 0x32D74B)
    static let barWrite = Color.adaptive(light: 0x64748B, dark: 0x7E8CA4)

    static let heatmapStroke = Color.adaptive(light: 0x1B1F23, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.04)

    static let rowHover = Color.adaptive(light: 0x0F172A, lightAlpha: 0.035, dark: 0xFFFFFF, darkAlpha: 0.045)
    static let controlHover = Color.adaptive(light: 0x0F172A, lightAlpha: 0.055, dark: 0xFFFFFF, darkAlpha: 0.075)
    static let prominentHover = Color.black.opacity(0.09)
    static let footerWash = Color.adaptive(light: 0x0F172A, lightAlpha: 0.025, dark: 0xFFFFFF, darkAlpha: 0.03)
    static let peakBandWash = Color.adaptive(light: 0xEA580C, lightAlpha: 0.10, dark: 0xFF692E, darkAlpha: 0.14)

    static func dialDiscTop(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x161922) : Color(hex: 0xF1F4F9)
    }

    static func dialDiscBottom(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x202430) : Color(hex: 0xFFFFFF)
    }

    static func heatmapLevel(_ level: Int, colorScheme: ColorScheme = .light) -> Color {
        if colorScheme == .dark {
            switch level {
            case ...0: return Color(hex: 0x161A22)
            case 1: return Color(hex: 0x0E4429)
            case 2: return Color(hex: 0x006D32)
            case 3: return Color(hex: 0x26A641)
            default: return Color(hex: 0x39D353)
            }
        }
        switch level {
        case ...0: return Color(hex: 0xEBEDF0)
        case 1: return Color(hex: 0x9BE9A8)
        case 2: return Color(hex: 0x40C463)
        case 3: return Color(hex: 0x30A14E)
        default: return Color(hex: 0x216E39)
        }
    }

    static func barLitResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x30D158) : Color(hex: 0x16A34A)
    }

    static func vuUnlitResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x262B38) : Color(hex: 0xE2E6EE)
    }

    static func vuLowResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x64748B) : Color(hex: 0x475569)
    }

    static func accentSignalResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF692E) : Color(hex: 0xEA580C)
    }

    static func barWriteResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x7E8CA4) : Color(hex: 0x64748B)
    }

    static func barMutedResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x566177) : Color(hex: 0x94A3B8)
    }

    static func tickInactiveResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x383F50) : Color(hex: 0xCBD2DE)
    }

    static func chartGridResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF, opacity: 0.07) : Color(hex: 0x0F172A, opacity: 0.07)
    }

    static func chartHatchResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF, opacity: 0.055) : Color(hex: 0x0F172A, opacity: 0.055)
    }

    static func strongDividerResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF, opacity: 0.14) : Color(hex: 0x0F172A, opacity: 0.13)
    }

    static func inkPrimaryResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF4F6FA) : Color(hex: 0x111827)
    }

    static func inkMutedResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8C95A6) : Color(hex: 0x526071)
    }

    static func peakBandWashResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFF692E, opacity: 0.14) : Color(hex: 0xEA580C, opacity: 0.10)
    }

    static func heatmapStrokeResolved(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xFFFFFF, opacity: 0.04) : Color(hex: 0x1B1F23, opacity: 0.05)
    }
}

/// Directionally lit satin gradients for continuous squircle surfaces and Liquid Glass fallbacks.
enum FieldMeterGradient {
    static func plate(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x222631), Color(hex: 0x1B1F28)]
                : [Color(hex: 0xFFFFFF), Color(hex: 0xFAFBFD)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func plateActive(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x292E3C), Color(hex: 0x222734)]
                : [Color(hex: 0xEFF3F8), Color(hex: 0xF6F8FB)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func module(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x1D212B), Color(hex: 0x181B24)]
                : [Color(hex: 0xFFFFFF), Color(hex: 0xF7F9FC)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func well(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x101319), Color(hex: 0x151820)]
                : [Color(hex: 0xECEFF5), Color(hex: 0xF4F6FA)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func inputWell(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x101319), Color(hex: 0x14171F)]
                : [Color(hex: 0xF2F5F9), Color(hex: 0xFFFFFF)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func track(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color.white.opacity(0.05), Color.white.opacity(0.03)]
                : [Color(hex: 0x0F172A, opacity: 0.065), Color(hex: 0x0F172A, opacity: 0.04)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func activePill(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x4C5366, opacity: 0.96), Color(hex: 0x373D4D, opacity: 0.96)]
                : [Color.white, Color(hex: 0xF8FAFD)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func neutralCap(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x2F3544, opacity: 0.78), Color(hex: 0x232835, opacity: 0.78)]
                : [Color.white.opacity(0.94), Color(hex: 0xF2F5F9, opacity: 0.90)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let primaryCap = LinearGradient(
        colors: [Color(hex: 0xC94009, opacity: 0.96), Color(hex: 0xA83105, opacity: 0.96)],
        startPoint: .top,
        endPoint: .bottom
    )

    static func badgeSurface(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: 0x2A2F3D), Color(hex: 0x161922)]
                : [Color(hex: 0xFFFFFF), Color(hex: 0xEAF0F6)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func specularRim(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [.white.opacity(0.06), .clear, .clear]
                : [.white.opacity(0.95), .white.opacity(0.28), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func glassRim(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [.white.opacity(0.14), .white.opacity(0.04)]
                : [Color.white.opacity(0.95), Color(hex: 0x0F172A, opacity: 0.12)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let primaryRim = LinearGradient(
        colors: [.white.opacity(0.38), .black.opacity(0.14)],
        startPoint: .top,
        endPoint: .bottom
    )
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    static func adaptive(
        light: UInt32,
        lightAlpha: CGFloat = 1.0,
        dark: UInt32,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(nsColor: FieldMeterNSColor.adaptive(light: light, lightAlpha: lightAlpha, dark: dark, darkAlpha: darkAlpha))
    }
}

/// Shared outer and inner horizontal rhythm rails so cards, strips, and tables stay plumb-aligned.
enum FieldMeterGrid {
    static let cardInset: CGFloat = 11
    static let popoverOuterPadding: CGFloat = 11
    static let consoleOuterPadding: CGFloat = 10
    static let settingsRowHorizontalPadding: CGFloat = 14
    static let settingsRowVerticalPadding: CGFloat = 11.5
}

/// `SF Pro` UI & tabular numerals with `>= 11pt` floor; `SF Mono` strictly for identifiers and timestamps.
enum FieldMeterFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: max(11, size), weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(11, size), weight: weight, design: .monospaced)
    }

    static let consoleHeadline = display(31, weight: .bold)
    static let efficiencyValue = display(24, weight: .bold)
    static let windowTotal = display(21, weight: .bold)
    static let consoleCost = display(21, weight: .semibold)
    static let microValue = display(14.5, weight: .semibold)
    static let popoverMicroValue = display(12.5, weight: .semibold)
    static let tableRow = display(12, weight: .regular)
    static let tableRowBold = display(12, weight: .semibold)
    static let settingsTitle = display(16, weight: .semibold)
    static let settingsSection = display(12, weight: .semibold)
    static let settingsRowTitle = display(13, weight: .medium)
    static let settingsFootnote = display(11.5, weight: .regular)
    static let codeRow = mono(11.5, weight: .medium)
    static let brand = display(12.5, weight: .semibold)
    static let sectionHeader = display(11.5, weight: .semibold)
    static let stamp = display(11, weight: .medium)
    static let stampBold = display(11, weight: .semibold)
    static let monoStamp = mono(11, weight: .medium)
    static let monoStampBold = mono(11, weight: .semibold)
}

/// Motion curves shared by Liquid Glass selection pills and numeric/gauge readouts.
enum FieldMeterMotion {
    static func glassSlide(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.25, dampingFraction: 0.88)
    }

    static func readout(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0)
    }

    static func hover(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.12)
    }
}
