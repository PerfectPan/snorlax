import SwiftUI

enum FieldMeterColor {
    static let chassisBg = Color(hex: 0xE7E6E0)
    static let topbarBg = Color(hex: 0xDCDBD3)
    static let chassisBorder = Color(hex: 0xB6B5AD)

    static let plateBg = Color(hex: 0xFAF9F5)
    static let plateActive = Color(hex: 0xF3F1E9)
    static let plateBorder = Color(hex: 0xB5B4AC)
    static let plateHairline = Color(hex: 0xDCDAD1)

    static let moduleBg = Color(hex: 0xF3F2ED)
    static let moduleBorder = Color(hex: 0xB8B7AF)
    static let moduleDivider = Color(hex: 0xDFDDD5)
    static let dashedDivider = Color(hex: 0xD0CFC7)

    static let wellBg = Color(hex: 0xEEEDE6)
    static let wellBorder = Color(hex: 0xC9C8BF)
    static let chartGrid = Color(hex: 0x1A1B18, opacity: 0.10)

    static let inkPrimary = Color(hex: 0x1A1B18)
    static let inkSecondary = Color(hex: 0x45463F)
    static let inkMuted = Color(hex: 0x56574F)
    static let inkGithubMuted = Color(hex: 0x57606A)

    static let accentCost = Color(hex: 0x9E2F00)
    static let accentSignal = Color(hex: 0xFF4F00)
    static let accentSignalLip = Color(hex: 0xB83800)
    static let inkOnAccent = Color(hex: 0x111210)

    static let signalGood = Color(hex: 0x116329)
    static let barLit = Color(hex: 0x2DA44E)
    static let barWrite = Color(hex: 0x94A3B8)

    static let keyGroupBg = Color(hex: 0xCFCEC5)
    static let keyGroupBorder = Color(hex: 0xA9A89F)
    static let keyActiveBg = Color(hex: 0x1B1D1B)
    static let keyActiveInk = Color(hex: 0xF4F3EE)
    static let keyInactiveInk = Color(hex: 0x41423B)

    static let capBg = Color(hex: 0xF4F3EE)
    static let capLip = Color(hex: 0x9E9D94)

    static let vuUnlit = Color(hex: 0xD5D4CC)
    static let vuLow = Color(hex: 0x1E201C)

    static let soloBg = Color(hex: 0xE2E1D9)
    static let soloActiveLip = Color(hex: 0xC93E00)

    static let heatmapPlate = Color(hex: 0xFAF9F6)
    static let heatmapStroke = Color(hex: 0x1B1F23, opacity: 0.06)
    static let githubL0 = Color(hex: 0xEBEDF0)
    static let githubL1 = Color(hex: 0x9BE9A8)
    static let githubL2 = Color(hex: 0x40C463)
    static let githubL3 = Color(hex: 0x30A14E)
    static let githubL4 = Color(hex: 0x216E39)

    static let tickInactive = Color(hex: 0xC7C6BE)
    static let rowHover = Color(hex: 0xFF4F00, opacity: 0.05)
    static let footerWash = Color(hex: 0x1A1B18, opacity: 0.03)
    static let peakBandWash = Color(hex: 0xFF4F00, opacity: 0.12)

    static func heatmapLevel(_ level: Int) -> Color {
        switch level {
        case ...0: return githubL0
        case 1: return githubL1
        case 2: return githubL2
        case 3: return githubL3
        default: return githubL4
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Shared outer and inner horizontal rhythm rails so cards, strips, and tables stay plumb-aligned.
enum FieldMeterGrid {
    static let cardInset: CGFloat = 11
    static let popoverOuterPadding: CGFloat = 11
    static let consoleOuterPadding: CGFloat = 10
}

/// Strict >= 11pt floor font helpers matching DESIGN.md.
enum FieldMeterFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: max(11, size), weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(11, size), weight: weight, design: .monospaced)
    }

    static let consoleHeadline = display(32, weight: .bold)
    static let efficiencyValue = display(25, weight: .bold)
    static let windowTotal = display(22, weight: .bold)
    static let consoleCost = mono(22, weight: .bold)
    static let microValue = mono(15, weight: .bold)
    static let popoverMicroValue = mono(12.5, weight: .bold)
    static let tableRow = mono(12, weight: .regular)
    static let tableRowBold = mono(12, weight: .bold)
    static let channelRow = mono(12, weight: .medium)
    static let brand = mono(11.5, weight: .bold)
    static let stamp = mono(11, weight: .medium)
    static let stampBold = mono(11, weight: .bold)
}

struct FieldMeterLED: View {
    var color: Color = FieldMeterColor.accentSignal
    var size: CGFloat = 7
    var glowing: Bool = true

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: glowing ? color.opacity(0.55) : .clear, radius: glowing ? 2.5 : 0)
    }
}

struct FieldMeterKeyGroupItem<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

struct FieldMeterKeyGroup<Value: Hashable>: View {
    let items: [FieldMeterKeyGroupItem<Value>]
    @Binding var selection: Value
    var horizontalPadding: CGFloat = 9
    var verticalPadding: CGFloat = 3
    var fixedHeight: CGFloat? = nil

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isActive = selection == item.value
                Button {
                    selection = item.value
                } label: {
                    Text(item.label)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(isActive ? FieldMeterColor.keyActiveInk : FieldMeterColor.keyInactiveInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical, fixedHeight == nil ? verticalPadding : 0)
                        .frame(height: fixedHeight.map { max(1, $0 - 4) })
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(isActive ? FieldMeterColor.keyActiveBg : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: fixedHeight)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(FieldMeterColor.keyGroupBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(FieldMeterColor.keyGroupBorder, lineWidth: 1)
                )
        )
    }
}

struct FieldMeterCapButtonStyle: ButtonStyle {
    var primary: Bool = false
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 6
    var expands: Bool = true

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill = primary ? FieldMeterColor.accentSignal : FieldMeterColor.capBg
        let border = primary ? FieldMeterColor.accentSignalLip : FieldMeterColor.capLip
        let ink = primary ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary
        let lipHeight: CGFloat = configuration.isPressed ? 1 : 3

        return configuration.label
            .font(FieldMeterFont.stampBold)
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize(horizontal: !expands, vertical: false)
            .frame(maxWidth: expands ? .infinity : nil)
            .padding(.horizontal, horizontalPadding)
            .padding(.top, verticalPadding)
            .padding(.bottom, verticalPadding + (3 - lipHeight))
            .background(
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(border)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(fill)
                        .padding(.bottom, lipHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(border, lineWidth: 1)
                                .padding(.bottom, lipHeight > 0 ? lipHeight - 1 : 0)
                        )
                }
            )
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

struct FieldMeterToggleCap: View {
    let label: String
    let isActive: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(isActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isActive ? FieldMeterColor.accentSignal : FieldMeterColor.moduleBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(
                                    isActive ? FieldMeterColor.soloActiveLip : FieldMeterColor.keyGroupBorder,
                                    lineWidth: 1
                                )
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct VUMeterBar: View {
    let ratio: Double
    var segments: Int = 10
    var height: CGFloat = 10
    var spacing: CGFloat = 2

    private var litCount: Int {
        guard ratio > 0 else { return 0 }
        let clamped = min(1.0, max(0.0, ratio))
        return max(1, Int((clamped * Double(segments)).rounded()))
    }

    var body: some View {
        Canvas { context, size in
            let count = max(1, segments)
            let segWidth = max(1, (size.width - CGFloat(max(0, segments - 1)) * spacing) / CGFloat(count))
            for index in 0..<segments {
                let x = CGFloat(index) * (segWidth + spacing)
                let rect = CGRect(x: x, y: 0, width: segWidth, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(segmentColor(index: index)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func segmentColor(index: Int) -> Color {
        guard index < litCount else { return FieldMeterColor.vuUnlit }
        let position = Double(index + 1) / Double(segments)
        if position > 0.78 {
            return FieldMeterColor.accentSignal
        } else if position > 0.40 {
            return FieldMeterColor.barLit
        }
        return FieldMeterColor.vuLow
    }
}

struct FieldMeterPlateModifier: ViewModifier {
    var background: Color = FieldMeterColor.plateBg

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(background)
                    .shadow(color: Color.black.opacity(0.04), radius: 1.5, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(FieldMeterColor.plateBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct FieldMeterModuleModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(FieldMeterColor.moduleBg)
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.white.opacity(0.75))
                            .frame(height: 1)
                            .padding(.horizontal, 1)
                    }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(FieldMeterColor.moduleBorder, lineWidth: 1)
            )
    }
}

struct FieldMeterWellModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 7, leading: 8, bottom: 4, trailing: 8)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(FieldMeterColor.wellBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
            )
    }
}

extension View {
    func fieldMeterPlate(background: Color = FieldMeterColor.plateBg) -> some View {
        modifier(FieldMeterPlateModifier(background: background))
    }

    func fieldMeterModule(padding: EdgeInsets = EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset)) -> some View {
        modifier(FieldMeterModuleModifier(padding: padding))
    }

    func fieldMeterWell(padding: EdgeInsets = EdgeInsets(top: 7, leading: 8, bottom: 4, trailing: 8)) -> some View {
        modifier(FieldMeterWellModifier(padding: padding))
    }
}

struct DashedRule: View {
    var color: Color = FieldMeterColor.dashedDivider

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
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
