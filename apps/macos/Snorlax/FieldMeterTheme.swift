import AppKit
import SnorlaxKit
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
    static let topbarBg = Color.adaptive(light: 0xEEF1F6, dark: 0x13151B)
    static let chassisBorder = Color.adaptive(light: 0xD2D8E2, dark: 0x262B38)

    static let plateBg = Color.adaptive(light: 0xFFFFFF, dark: 0x1E222C)
    static let plateActive = Color.adaptive(light: 0xF3F6FA, dark: 0x262B38)
    static let plateBorder = Color.adaptive(light: 0xD8DEE8, dark: 0x2D3240)
    static let plateHairline = Color.adaptive(light: 0xE5E9F1, dark: 0x282D3A)

    static let moduleBg = Color.adaptive(light: 0xFAFBFD, dark: 0x1B1F28)
    static let moduleBorder = Color.adaptive(light: 0xDCE1EA, dark: 0x292E3B)
    static let moduleDivider = Color.adaptive(light: 0xE5E9F1, dark: 0x262B37)
    static let subtleDivider = Color.adaptive(light: 0x0F172A, lightAlpha: 0.055, dark: 0xFFFFFF, darkAlpha: 0.06)
    static let strongDivider = Color.adaptive(light: 0x0F172A, lightAlpha: 0.13, dark: 0xFFFFFF, darkAlpha: 0.14)

    static let wellBg = Color.adaptive(light: 0xEDF0F5, dark: 0x12151C)
    static let wellBorder = Color.adaptive(light: 0xD5DBE5, dark: 0x252A36)
    static let inputWellBorder = Color.adaptive(light: 0xCDD4E0, dark: 0x2E3443)
    static let chartGrid = Color.adaptive(light: 0x0F172A, lightAlpha: 0.07, dark: 0xFFFFFF, darkAlpha: 0.07)
    static let chartHatch = Color.adaptive(light: 0x0F172A, lightAlpha: 0.055, dark: 0xFFFFFF, darkAlpha: 0.055)

    static let inkPrimary = Color.adaptive(light: 0x111827, dark: 0xF4F6FA)
    static let inkSecondary = Color.adaptive(light: 0x334155, dark: 0xB8BFCB)
    static let inkMuted = Color.adaptive(light: 0x526071, dark: 0x8C95A6)
    static let inkGithubMuted = Color.adaptive(light: 0x526071, dark: 0x8C95A6)

    static let accentCost = Color.adaptive(light: 0xC2410C, dark: 0xFF9852)
    static let accentSignal = Color.adaptive(light: 0xEA580C, dark: 0xFF692E)
    static let accentBadgeFill = Color(hex: 0xC23D0A)
    static let accentDanger = Color.adaptive(light: 0xDC2626, dark: 0xFB7185)
    static let inkOnAccent = Color.white

    static let signalGood = Color.adaptive(light: 0x15803D, dark: 0x32D74B)
    static let barLit = Color.adaptive(light: 0x16A34A, dark: 0x30D158)
    static let barWrite = Color.adaptive(light: 0x64748B, dark: 0x7E8CA4)
    static let barMuted = Color.adaptive(light: 0x94A3B8, dark: 0x566177)

    static let vuUnlit = Color.adaptive(light: 0xE2E6EE, dark: 0x262B38)
    static let vuLow = Color.adaptive(light: 0x475569, dark: 0x64748B)
    static let tickInactive = Color.adaptive(light: 0xCBD2DE, dark: 0x383F50)

    static let heatmapStroke = Color.adaptive(light: 0x1B1F23, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.04)

    static let rowHover = Color.adaptive(light: 0x0F172A, lightAlpha: 0.035, dark: 0xFFFFFF, darkAlpha: 0.045)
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
                ? [.white.opacity(0.16), .white.opacity(0.03), .clear]
                : [.white.opacity(0.95), .white.opacity(0.28), .clear],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func glassRim(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: scheme == .dark
                ? [.white.opacity(0.26), .white.opacity(0.07)]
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
    static let codeRow = mono(11.5, weight: .medium)
    static let brand = display(12.5, weight: .semibold)
    static let sectionHeader = display(11.5, weight: .semibold)
    static let stamp = display(11, weight: .medium)
    static let stampBold = display(11, weight: .semibold)
    static let monoStamp = mono(11, weight: .medium)
    static let monoStampBold = mono(11, weight: .semibold)
}

/// Wraps floating Liquid Glass capsules on macOS 26+ while keeping macOS 14/15 deployment compatibility.
struct GlassGroupContainer<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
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

private struct LiquidGlassCapsuleModifier: ViewModifier {
    var prominent: Bool
    var interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let backing = content.background(
            Capsule()
                .fill(prominent ? FieldMeterGradient.primaryCap : FieldMeterGradient.neutralCap(for: colorScheme))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            prominent ? FieldMeterGradient.primaryRim : FieldMeterGradient.glassRim(for: colorScheme),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: prominent
                        ? Color.black.opacity(colorScheme == .dark ? 0.30 : 0.14)
                        : (colorScheme == .dark ? .black.opacity(0.28) : Color(hex: 0x0F172A, opacity: 0.06)),
                    radius: 3,
                    x: 0,
                    y: 1
                )
        )
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // Why: apply .glassEffect to the labeled view itself (never on a child shape inside .background,
            // which GlassEffectContainer hoists over foreground text) and avoid Glass.tint (which blanks
            // sibling layers in AppKit offscreen cacheDisplay).
            backing.glassEffect(.regular.interactive(interactive), in: Capsule())
        } else {
            backing
        }
        #else
        backing
        #endif
    }
}

struct FieldMeterLED: View {
    var color: Color = FieldMeterColor.accentSignal
    var size: CGFloat = 7
    var glowing: Bool = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(color)
                .overlay(
                    Circle()
                        .strokeBorder(Color.black.opacity(0.20), lineWidth: 0.6)
                )
            Circle()
                .fill(Color.white.opacity(0.65))
                .frame(width: max(1.5, size * 0.34), height: max(1.5, size * 0.34))
                .offset(x: size * 0.22, y: size * 0.18)
        }
        .frame(width: size, height: size)
        .shadow(color: glowing ? color.opacity(0.45) : .clear, radius: glowing ? 2.5 : 0)
    }
}

/// Restrained tonal satin badge used solely inside the topbar brand capsule, Settings sidebar/header capsules, and quota source rows.
struct FieldMeterKeycapBadge: View {
    enum Glyph {
        case meterBars
        case symbol(String)
    }

    let glyph: Glyph
    let lightTint: Color
    let darkTint: Color
    var size: CGFloat = 20

    @Environment(\.colorScheme) private var colorScheme

    private var cornerRadius: CGFloat {
        max(4.5, size * 0.32)
    }

    var body: some View {
        let tint = colorScheme == .dark ? darkTint : lightTint
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape
                .fill(FieldMeterGradient.badgeSurface(for: colorScheme))
                .shadow(
                    color: colorScheme == .dark ? .black.opacity(0.32) : Color(hex: 0x0F172A, opacity: 0.08),
                    radius: 1.5,
                    x: 0,
                    y: 0.75
                )
            RoundedRectangle(cornerRadius: max(3.5, cornerRadius - 0.75), style: .continuous)
                .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 0.75)
                .padding(0.75)
            shape
                .strokeBorder(
                    colorScheme == .dark ? Color.black.opacity(0.55) : Color(hex: 0xCBD2DE),
                    lineWidth: 0.75
                )

            switch glyph {
            case .meterBars:
                Canvas { context, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let barW = w * 0.16
                    let specs: [(x: CGFloat, frac: CGFloat)] = [
                        (0.20, 0.42),
                        (0.42, 0.74),
                        (0.64, 0.56),
                    ]
                    for spec in specs {
                        let bh = h * spec.frac
                        let rect = CGRect(x: w * spec.x, y: h * 0.84 - bh, width: barW, height: bh)
                        context.fill(Path(roundedRect: rect, cornerRadius: barW * 0.35), with: .color(tint))
                    }
                }
                .padding(size * 0.14)
            case let .symbol(name):
                Image(systemName: name)
                    .font(.system(size: max(9.5, size * 0.48), weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    static func brand(size: CGFloat = 20) -> FieldMeterKeycapBadge {
        FieldMeterKeycapBadge(
            glyph: .meterBars,
            lightTint: Color(hex: 0xEA580C),
            darkTint: Color(hex: 0xFF7A45),
            size: size
        )
    }

    static func forProvider(_ provider: QuotaProvider, size: CGFloat = 20) -> FieldMeterKeycapBadge {
        switch provider {
        case .zhipu:
            return FieldMeterKeycapBadge(
                glyph: .symbol("dial.medium"),
                lightTint: Color(hex: 0x0284C7),
                darkTint: Color(hex: 0x7DD3FC),
                size: size
            )
        case .codex:
            return FieldMeterKeycapBadge(
                glyph: .symbol("curlybraces"),
                lightTint: Color(hex: 0x1E293B),
                darkTint: Color(hex: 0xE2E8F0),
                size: size
            )
        case .deepseek:
            return FieldMeterKeycapBadge(
                glyph: .symbol("waveform"),
                lightTint: Color(hex: 0x0284C7),
                darkTint: Color(hex: 0x67E8F9),
                size: size
            )
        case .agy:
            return FieldMeterKeycapBadge(
                glyph: .symbol("chevron.up.chevron.down"),
                lightTint: Color(hex: 0x15803D),
                darkTint: Color(hex: 0x4ADE80),
                size: size
            )
        }
    }

    static func forSettingsPane(_ pane: SettingsPane, size: CGFloat = 22) -> FieldMeterKeycapBadge {
        let (lightTint, darkTint): (Color, Color) = {
            switch pane {
            case .general:
                return (Color(hex: 0xEA580C), Color(hex: 0xFF7A45))
            case .sync:
                return (Color(hex: 0x0284C7), Color(hex: 0x7DD3FC))
            case .quotas:
                return (Color(hex: 0xC2410C), Color(hex: 0xFF9852))
            case .diagnostics:
                return (Color(hex: 0x15803D), Color(hex: 0x4ADE80))
            }
        }()
        return FieldMeterKeycapBadge(
            glyph: .symbol(pane.symbolName),
            lightTint: lightTint,
            darkTint: darkTint,
            size: size
        )
    }
}

struct FieldMeterKeyGroupItem<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

/// Floating Liquid Glass segmented capsule control matching macOS 26/27 toolbar pickers.
struct FieldMeterKeyGroup<Value: Hashable>: View {
    let items: [FieldMeterKeyGroupItem<Value>]
    @Binding var selection: Value
    var horizontalPadding: CGFloat = 10
    var verticalPadding: CGFloat = 3
    var fixedHeight: CGFloat? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let track = HStack(spacing: 2) {
            ForEach(items) { item in
                let isActive = selection == item.value
                Button {
                    selection = item.value
                } label: {
                    Text(item.label)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(isActive ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical, fixedHeight == nil ? verticalPadding : 0)
                        .frame(height: fixedHeight.map { max(1, $0 - 6) })
                        .background {
                            if isActive {
                                activeThumb
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: fixedHeight)
        .background(
            Capsule()
                .fill(FieldMeterGradient.track(for: colorScheme))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x0F172A, opacity: 0.08),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                )
        )
        .opacity(isEnabled ? 1.0 : 0.5)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            track.glassEffect(.regular.interactive(isEnabled), in: Capsule())
        } else {
            track
        }
        #else
        track
        #endif
    }

    private var activeThumb: some View {
        Capsule()
            .fill(FieldMeterGradient.activePill(for: colorScheme))
            .overlay(
                Capsule()
                    .strokeBorder(FieldMeterGradient.glassRim(for: colorScheme), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .shadow(
                color: colorScheme == .dark ? .black.opacity(0.36) : Color(hex: 0x0F172A, opacity: 0.10),
                radius: 2.5,
                x: 0,
                y: 1
            )
    }
}

/// Capsule button using native macOS 26+ Liquid Glass with calm satin fallback on macOS 14/15.
struct FieldMeterCapButtonStyle: ButtonStyle {
    var primary: Bool = false
    var destructive: Bool = false
    var horizontalPadding: CGFloat = 11
    var verticalPadding: CGFloat = 5.5
    var expands: Bool = true

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let ink = primary
            ? FieldMeterColor.inkOnAccent
            : (destructive ? FieldMeterColor.accentDanger : FieldMeterColor.inkPrimary)

        configuration.label
            .font(FieldMeterFont.stampBold)
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize(horizontal: !expands, vertical: false)
            .frame(maxWidth: expands ? .infinity : nil)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .liquidGlassCapsule(prominent: primary, interactive: isEnabled)
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .brightness(configuration.isPressed ? -0.025 : 0)
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

struct FieldMeterToggleCap: View {
    let label: String
    let isActive: Bool
    var fixedWidth: CGFloat? = nil
    var fixedHeight: CGFloat? = nil
    var horizontalPadding: CGFloat = 10
    var verticalPadding: CGFloat = 4
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(isActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: fixedWidth == nil, vertical: false)
                .frame(width: fixedWidth, height: fixedHeight)
                .padding(.horizontal, fixedWidth == nil ? horizontalPadding : 0)
                .padding(.vertical, fixedHeight == nil ? verticalPadding : 0)
                .liquidGlassCapsule(prominent: isActive, interactive: true)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Recessed input field (`9pt` continuous squircle for forms, or `Capsule()` for toolbar search).
struct FieldMeterInputWell<Content: View>: View {
    let isFocused: Bool
    var height: CGFloat = 29
    var isCapsule: Bool = false
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .frame(height: height)
            .background {
                if isCapsule {
                    wellSurface(Capsule())
                } else {
                    wellSurface(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
    }

    private func wellSurface<S: InsettableShape>(_ shape: S) -> some View {
        shape
            .fill(FieldMeterGradient.inputWell(for: colorScheme))
            .overlay(
                shape.strokeBorder(
                    isFocused ? FieldMeterColor.accentSignal : FieldMeterColor.inputWellBorder,
                    lineWidth: isFocused ? 1.25 : 1
                )
            )
            .overlay(
                shape
                    .stroke(
                        isFocused ? FieldMeterColor.accentSignal.opacity(0.18) : Color.clear,
                        lineWidth: 3
                    )
                    .allowsHitTesting(false)
            )
    }
}

struct VUMeterBar: View {
    let ratio: Double
    var segments: Int = 10
    var height: CGFloat = 8
    var spacing: CGFloat = 2

    @Environment(\.colorScheme) private var colorScheme

    private var litCount: Int {
        guard ratio > 0 else { return 0 }
        let clamped = min(1.0, max(0.0, ratio))
        return max(1, Int((clamped * Double(segments)).rounded()))
    }

    var body: some View {
        let unlit = FieldMeterColor.vuUnlitResolved(for: colorScheme)
        let low = FieldMeterColor.vuLowResolved(for: colorScheme)
        let mid = FieldMeterColor.barLitResolved(for: colorScheme)
        let peak = FieldMeterColor.accentSignalResolved(for: colorScheme)
        let isDark = colorScheme == .dark

        Canvas { context, size in
            let count = max(1, segments)
            let segWidth = max(1, (size.width - CGFloat(max(0, segments - 1)) * spacing) / CGFloat(count))
            for index in 0..<segments {
                let x = CGFloat(index) * (segWidth + spacing)
                let rect = CGRect(x: x, y: 0, width: segWidth, height: size.height)
                let shape = Path(roundedRect: rect, cornerRadius: 1.5)
                if index < litCount {
                    let position = Double(index + 1) / Double(segments)
                    let color = position > 0.78 ? peak : (position > 0.40 ? mid : low)
                    context.fill(shape, with: .color(color))
                    let sheen = CGRect(x: x + 0.5, y: 0, width: max(0.5, segWidth - 1), height: min(1.2, size.height * 0.20))
                    context.fill(Path(roundedRect: sheen, cornerRadius: 0.6), with: .color(.white.opacity(isDark ? 0.22 : 0.28)))
                } else {
                    context.fill(shape, with: .color(unlit))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct FieldMeterPlateModifier: ViewModifier {
    var background: Color? = nil

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        content
            .clipShape(shape)
            .background {
                Group {
                    if let background {
                        shape.fill(background)
                    } else {
                        shape.fill(FieldMeterGradient.plate(for: colorScheme))
                    }
                }
                .shadow(
                    color: colorScheme == .dark ? .black.opacity(0.32) : Color(hex: 0x0F172A, opacity: 0.045),
                    radius: 5,
                    x: 0,
                    y: 2
                )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .overlay(
                shape
                    .strokeBorder(FieldMeterColor.plateBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

struct FieldMeterModuleModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset)

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        content
            .padding(padding)
            .clipShape(shape)
            .background(
                shape
                    .fill(FieldMeterGradient.module(for: colorScheme))
                    .shadow(
                        color: colorScheme == .dark ? .black.opacity(0.26) : Color(hex: 0x0F172A, opacity: 0.04),
                        radius: 4,
                        x: 0,
                        y: 1.5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .overlay(
                shape
                    .strokeBorder(FieldMeterColor.moduleBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

struct FieldMeterWellModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 7, leading: 8, bottom: 4, trailing: 8)

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        content
            .padding(padding)
            .background(
                shape
                    .fill(FieldMeterGradient.well(for: colorScheme))
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.black.opacity(colorScheme == .dark ? 0.22 : 0.04), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 3)
                        .clipShape(shape)
                    }
            )
            .overlay(
                shape
                    .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

extension ColorScheme {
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
struct WindowAppearanceConfigurator: NSViewRepresentable {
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

struct LivePreferredColorSchemeModifier: ViewModifier {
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
struct HiddenTitlebarWindowConfigurator: NSViewRepresentable {
    let toolbarIdentifier: NSToolbar.Identifier
    let backgroundColor: NSColor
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
            : config.backgroundColor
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

extension View {
    func liquidGlassCapsule(prominent: Bool = false, interactive: Bool = true) -> some View {
        modifier(LiquidGlassCapsuleModifier(prominent: prominent, interactive: interactive))
    }

    func fieldMeterPlate(background: Color? = nil) -> some View {
        modifier(FieldMeterPlateModifier(background: background))
    }

    func fieldMeterModule(padding: EdgeInsets = EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset)) -> some View {
        modifier(FieldMeterModuleModifier(padding: padding))
    }

    func fieldMeterWell(padding: EdgeInsets = EdgeInsets(top: 7, leading: 8, bottom: 4, trailing: 8)) -> some View {
        modifier(FieldMeterWellModifier(padding: padding))
    }

    func fieldMeterCapSurface(isActive: Bool = false) -> some View {
        liquidGlassCapsule(prominent: isActive, interactive: true)
    }
}

/// Quiet 1pt translucent row rule replacing noisy dashed dividers.
struct DashedRule: View {
    var color: Color = FieldMeterColor.subtleDivider

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: 1)
    }
}

/// Horizontal proportional layout returning exact max intrinsic height
/// without `GeometryReader` collapse inside `ScrollView` or `MenuBarExtra`.
struct ProportionalHStack: Layout {
    let ratios: [CGFloat]
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let totalWidth = proposal.width ?? 1160
        let widths = childWidths(totalWidth: totalWidth, count: subviews.count)
        var maxHeight: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(ProposedViewSize(width: widths[index], height: nil))
            maxHeight = max(maxHeight, size.height)
        }
        return CGSize(width: totalWidth, height: maxHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let widths = childWidths(totalWidth: bounds.width, count: subviews.count)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: widths[index], height: bounds.height)
            )
            x += widths[index] + spacing
        }
    }

    private func childWidths(totalWidth: CGFloat, count: Int) -> [CGFloat] {
        let usable = max(1, totalWidth - spacing * CGFloat(max(0, count - 1)))
        let weights = (0..<count).map { $0 < ratios.count ? ratios[$0] : 1.0 }
        let totalWeight = max(0.001, weights.reduce(0, +))
        return weights.map { usable * $0 / totalWeight }
    }
}
