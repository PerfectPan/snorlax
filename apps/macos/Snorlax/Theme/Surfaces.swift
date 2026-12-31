import SnorlaxKit
import SwiftUI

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


private struct LiquidGlassCapsuleModifier: ViewModifier {
    var prominent: Bool
    var interactive: Bool
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let showHover = interactive && isEnabled && isHovered
        let backing = content.background(
            Capsule()
                .fill(prominent ? FieldMeterGradient.primaryCap : FieldMeterGradient.neutralCap(for: colorScheme))
                .overlay {
                    if showHover {
                        Capsule()
                            .fill(prominent ? FieldMeterColor.prominentHover : FieldMeterColor.controlHover)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            prominent ? FieldMeterGradient.primaryRim : FieldMeterGradient.glassRim(for: colorScheme),
                            lineWidth: (!prominent && colorScheme == .dark) ? 0.5 : 0.75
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
        // Why: apply .glassEffect to the labeled view itself (never on a child shape inside .background,
        // which GlassEffectContainer hoists over foreground text) and avoid Glass.tint (which blanks
        // sibling layers in AppKit offscreen cacheDisplay).
        backing.optionalGlassEffect(in: Capsule(), interactive: interactive)
            .onHover { hovering in
                guard interactive && isEnabled else {
                    if isHovered { isHovered = false }
                    return
                }
                withAnimation(FieldMeterMotion.hover(reduceMotion: reduceMotion)) {
                    isHovered = hovering
                }
            }
            .onChange(of: interactive) { _, value in
                if !value {
                    isHovered = false
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    isHovered = false
                }
            }
            .onDisappear {
                isHovered = false
            }
    }
}

/// Floating Liquid Glass brand capsule shared by Popover and Console topbars.
struct FieldMeterBrandPill: View {
    var body: some View {
        HStack(spacing: 6) {
            FieldMeterKeycapBadge.brand(size: 20)
            Text("Snorlax")
                .font(FieldMeterFont.brand)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .frame(height: 28)
        .liquidGlassCapsule(prominent: false, interactive: false)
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

/// Restrained tonal satin badge used solely inside the topbar brand capsule, Settings sidebar, and quota source rows.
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
        let borderWidth: CGFloat = colorScheme == .dark ? 0.5 : 0.75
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
            RoundedRectangle(cornerRadius: max(3.5, cornerRadius - borderWidth), style: .continuous)
                .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: borderWidth)
                .padding(borderWidth)
            shape
                .strokeBorder(
                    colorScheme == .dark ? Color.black.opacity(0.55) : Color(hex: 0xCBD2DE),
                    lineWidth: borderWidth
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

private struct FieldMeterPlateModifier: ViewModifier {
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
            .overlay {
                if colorScheme == .light {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 1)
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                shape
                    .strokeBorder(FieldMeterColor.plateBorder, lineWidth: colorScheme == .dark ? 0.75 : 1)
                    .allowsHitTesting(false)
            )
    }
}

private struct FieldMeterModuleModifier: ViewModifier {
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
            .overlay {
                if colorScheme == .light {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 1)
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                shape
                    .strokeBorder(FieldMeterColor.moduleBorder, lineWidth: colorScheme == .dark ? 0.75 : 1)
                    .allowsHitTesting(false)
            )
    }
}

private struct FieldMeterWellModifier: ViewModifier {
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
                    .strokeBorder(FieldMeterColor.wellBorder, lineWidth: colorScheme == .dark ? 0.75 : 1)
                    .allowsHitTesting(false)
            )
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

    @ViewBuilder
    func rollingNumericText(value: Double? = nil) -> some View {
        if let value {
            contentTransition(.numericText(value: value))
        } else {
            contentTransition(.numericText())
        }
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
