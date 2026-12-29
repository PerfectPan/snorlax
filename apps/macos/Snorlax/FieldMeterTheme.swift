import SnorlaxKit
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
    static let inputWellBorder = Color(hex: 0xBDBCB3)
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
    static let switchOnBorder = Color(hex: 0x0B4B1E)
    static let dialDiscTop = Color(hex: 0xECEBE3)
    static let dialDiscBottom = Color(hex: 0xF8F7F2)

    static let keyGroupBg = Color(hex: 0xCFCEC5)
    static let keyGroupBorder = Color(hex: 0xA5A49B)
    static let keyActiveBg = Color(hex: 0x1B1D1B)
    static let keyActiveInk = Color(hex: 0xF4F3EE)
    static let keyInactiveInk = Color(hex: 0x41423B)

    static let capBg = Color(hex: 0xF4F3EE)
    static let capLip = Color(hex: 0x9A998F)
    static let primaryLip = Color(hex: 0xA83200)

    static let vuUnlit = Color(hex: 0xCECDC5)
    static let vuLow = Color(hex: 0x1E201C)

    static let soloBg = Color(hex: 0xE2E1D9)
    static let soloActiveLip = Color(hex: 0xB83800)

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

    static let badgeDarkOuter = Color(hex: 0x0F100F)
    static let pillDarkOuter = Color(hex: 0x111311)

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

/// Top-lit physical surface gradients delivering Rex-inspired 3D machined depth
/// while keeping Snorlax's warm daylight palette and >= 4.5:1 text contrast.
enum FieldMeterGradient {
    static let topbar = LinearGradient(
        colors: [Color(hex: 0xE5E4DD), Color(hex: 0xD4D3CA)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let plate = LinearGradient(
        colors: [Color(hex: 0xFFFFFF), Color(hex: 0xF6F5EF)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let plateActive = LinearGradient(
        colors: [Color(hex: 0xECEAE1), Color(hex: 0xF5F3EC)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let module = LinearGradient(
        colors: [Color(hex: 0xF9F8F4), Color(hex: 0xECEBE3)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let heatmapPlate = LinearGradient(
        colors: [Color(hex: 0xFDFCF9), Color(hex: 0xF4F3EC)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let well = LinearGradient(
        colors: [Color(hex: 0xE5E4DC), Color(hex: 0xF0EFE9)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let inputWell = LinearGradient(
        colors: [Color(hex: 0xF3F2EC), Color(hex: 0xFAF9F5)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let recessedTrack = LinearGradient(
        colors: [Color(hex: 0xC4C3BA), Color(hex: 0xD3D2C9)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let activeKeyPill = LinearGradient(
        colors: [Color(hex: 0x353835), Color(hex: 0x171917)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let badgeDarkKeycap = LinearGradient(
        colors: [Color(hex: 0x383B38), Color(hex: 0x171917)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let neutralCap = LinearGradient(
        colors: [Color(hex: 0xFDFCF9), Color(hex: 0xE9E7DE)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let primaryCap = LinearGradient(
        colors: [Color(hex: 0xFF641E), Color(hex: 0xE94500)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let switchOnTrack = LinearGradient(
        colors: [Color(hex: 0x1A7F37), Color(hex: 0x116329)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let lightBevel = LinearGradient(
        colors: [.white.opacity(0.92), .white.opacity(0.18), .black.opacity(0.03)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let moduleBevel = LinearGradient(
        colors: [.white.opacity(0.88), .white.opacity(0.12), .clear],
        startPoint: .top,
        endPoint: .bottom
    )
    static let darkBevel = LinearGradient(
        colors: [.white.opacity(0.36), .white.opacity(0.04)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let primaryBevel = LinearGradient(
        colors: [.white.opacity(0.40), .white.opacity(0.04)],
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
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(color)
                .overlay(
                    Circle()
                        .strokeBorder(Color.black.opacity(0.24), lineWidth: 0.75)
                )
            Circle()
                .fill(Color.white.opacity(0.65))
                .frame(width: max(1.5, size * 0.34), height: max(1.5, size * 0.34))
                .offset(x: size * 0.22, y: size * 0.18)
        }
        .frame(width: size, height: size)
        .shadow(color: glowing ? color.opacity(0.55) : .clear, radius: glowing ? 2.5 : 0)
    }
}

/// Rex-inspired 3D dark anodized mini keycap badge with vector/SF Symbol phosphor glyphs.
struct FieldMeterKeycapBadge: View {
    enum Glyph {
        case meterBars
        case symbol(String)
    }

    let glyph: Glyph
    let tint: Color
    var size: CGFloat = 18

    private var cornerRadius: CGFloat {
        max(3.5, size * 0.24)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(FieldMeterGradient.badgeDarkKeycap)
                .shadow(color: Color.black.opacity(0.22), radius: 1.0, x: 0, y: 1.0)
            RoundedRectangle(cornerRadius: max(2.5, cornerRadius - 1))
                .strokeBorder(FieldMeterGradient.darkBevel, lineWidth: 1)
                .padding(1)
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(FieldMeterColor.badgeDarkOuter, lineWidth: 1)

            switch glyph {
            case .meterBars:
                Canvas { context, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let barW = w * 0.16
                    let specs: [(x: CGFloat, frac: CGFloat)] = [
                        (0.20, 0.40),
                        (0.42, 0.72),
                        (0.64, 0.54),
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
                    .font(.system(size: max(9, size * 0.52), weight: .bold))
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    static func brand(size: CGFloat = 20) -> FieldMeterKeycapBadge {
        FieldMeterKeycapBadge(glyph: .meterBars, tint: Color(hex: 0xFF6B2B), size: size)
    }

    static func forAgent(_ agentId: String, size: CGFloat = 17) -> FieldMeterKeycapBadge {
        switch agentId {
        case "claude-code":
            return FieldMeterKeycapBadge(glyph: .symbol("asterisk"), tint: Color(hex: 0xFF7B3D), size: size)
        case "codex":
            return FieldMeterKeycapBadge(glyph: .symbol("curlybraces"), tint: Color(hex: 0xF4F3EE), size: size)
        case "gemini":
            return FieldMeterKeycapBadge(glyph: .symbol("sparkle"), tint: Color(hex: 0x7DD3FC), size: size)
        case "agy":
            return FieldMeterKeycapBadge(glyph: .symbol("chevron.up.chevron.down"), tint: Color(hex: 0x4ADE80), size: size)
        case "grok":
            return FieldMeterKeycapBadge(glyph: .symbol("bolt.fill"), tint: Color(hex: 0xFBBF24), size: size)
        case "dsh":
            return FieldMeterKeycapBadge(glyph: .symbol("waveform"), tint: Color(hex: 0x67E8F9), size: size)
        case "zcode":
            return FieldMeterKeycapBadge(glyph: .symbol("terminal"), tint: Color(hex: 0x93C5FD), size: size)
        case "opencode":
            return FieldMeterKeycapBadge(glyph: .symbol("chevron.right"), tint: Color(hex: 0x4ADE80), size: size)
        default:
            return FieldMeterKeycapBadge(glyph: .symbol("chevron.right"), tint: Color(hex: 0xD4D4CC), size: size)
        }
    }

    static func forProvider(_ provider: QuotaProvider, size: CGFloat = 20) -> FieldMeterKeycapBadge {
        switch provider {
        case .zhipu:
            return FieldMeterKeycapBadge(glyph: .symbol("dial.medium"), tint: Color(hex: 0x93C5FD), size: size)
        case .codex:
            return FieldMeterKeycapBadge(glyph: .symbol("curlybraces"), tint: Color(hex: 0xF4F3EE), size: size)
        case .deepseek:
            return FieldMeterKeycapBadge(glyph: .symbol("waveform"), tint: Color(hex: 0x67E8F9), size: size)
        case .agy:
            return FieldMeterKeycapBadge(glyph: .symbol("chevron.up.chevron.down"), tint: Color(hex: 0x4ADE80), size: size)
        }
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
                        .background {
                            if isActive {
                                RoundedRectangle(cornerRadius: 4.5)
                                    .fill(FieldMeterGradient.activeKeyPill)
                                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3.5)
                                            .strokeBorder(FieldMeterGradient.darkBevel, lineWidth: 1)
                                            .padding(1)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4.5)
                                            .strokeBorder(FieldMeterColor.pillDarkOuter, lineWidth: 1)
                                    )
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: fixedHeight)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(FieldMeterGradient.recessedTrack)
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [Color.black.opacity(0.11), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 4)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(FieldMeterColor.keyGroupBorder, lineWidth: 1)
                )
        )
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.70))
                .frame(height: 1)
                .offset(y: 1)
                .padding(.horizontal, 2)
                .allowsHitTesting(false)
        }
    }
}

struct FieldMeterCapButtonStyle: ButtonStyle {
    var primary: Bool = false
    var destructive: Bool = false
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 6
    var expands: Bool = true

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill = primary ? FieldMeterGradient.primaryCap : FieldMeterGradient.neutralCap
        let border = primary ? FieldMeterColor.accentSignalLip : FieldMeterColor.capLip
        let lipFill = primary ? FieldMeterColor.primaryLip : FieldMeterColor.capLip
        let bevel = primary ? FieldMeterGradient.primaryBevel : FieldMeterGradient.lightBevel
        let ink = primary
            ? FieldMeterColor.inkOnAccent
            : (destructive ? FieldMeterColor.accentCost : FieldMeterColor.inkPrimary)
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
                    RoundedRectangle(cornerRadius: 4.5)
                        .fill(lipFill)
                    RoundedRectangle(cornerRadius: 4.5)
                        .fill(fill)
                        .padding(.bottom, lipHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3.5)
                                .strokeBorder(bevel, lineWidth: 1)
                                .padding(1)
                                .padding(.bottom, lipHeight)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5)
                                .strokeBorder(border, lineWidth: 1)
                                .padding(.bottom, lipHeight > 0 ? lipHeight - 1 : 0)
                        )
                }
                .shadow(
                    color: Color.black.opacity(primary ? 0.16 : 0.09),
                    radius: configuration.isPressed ? 0.5 : 1.5,
                    x: 0,
                    y: configuration.isPressed ? 0.5 : 1.5
                )
            )
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

struct FieldMeterToggleCap: View {
    let label: String
    let isActive: Bool
    var fixedWidth: CGFloat? = nil
    var fixedHeight: CGFloat? = nil
    var horizontalPadding: CGFloat = 9
    var verticalPadding: CGFloat = 4
    var action: () -> Void

    var body: some View {
        let lipHeight: CGFloat = isActive ? 0.5 : 1.5
        Button(action: action) {
            Text(label)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(isActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: fixedWidth == nil, vertical: false)
                .frame(width: fixedWidth, height: fixedHeight)
                .padding(.horizontal, fixedWidth == nil ? horizontalPadding : 0)
                .padding(.vertical, fixedHeight == nil ? verticalPadding : 0)
                .background(
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(isActive ? FieldMeterColor.soloActiveLip : FieldMeterColor.capLip)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(isActive ? FieldMeterGradient.primaryCap : FieldMeterGradient.neutralCap)
                            .padding(.bottom, lipHeight)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(isActive ? FieldMeterGradient.primaryBevel : FieldMeterGradient.lightBevel, lineWidth: 1)
                                    .padding(1)
                                    .padding(.bottom, lipHeight)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(
                                        isActive ? FieldMeterColor.soloActiveLip : FieldMeterColor.keyGroupBorder,
                                        lineWidth: 1
                                    )
                            )
                    }
                    .shadow(color: Color.black.opacity(isActive ? 0.14 : 0.07), radius: 1, x: 0, y: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 3D hardware toggle switch for Setup forms matching the recessed track + raised keycap vocabulary.
struct FieldMeterSwitch: View {
    @Binding var isOn: Bool
    let accessibilityLabel: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? FieldMeterGradient.switchOnTrack : FieldMeterGradient.recessedTrack)
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.16), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 5)
                        .clipShape(Capsule())
                    }
                    .overlay(
                        Capsule()
                            .strokeBorder(isOn ? FieldMeterColor.switchOnBorder : FieldMeterColor.keyGroupBorder, lineWidth: 1)
                    )
                    .frame(width: 36, height: 20)

                Circle()
                    .fill(FieldMeterGradient.neutralCap)
                    .overlay(
                        Circle()
                            .strokeBorder(FieldMeterGradient.lightBevel, lineWidth: 1)
                            .padding(0.75)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(FieldMeterColor.capLip, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 1.2, x: 0, y: 1)
                    .frame(width: 16, height: 16)
                    .padding(2)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// Concave 3D recessed container for text and secure inputs.
struct FieldMeterInputWell<Content: View>: View {
    let isFocused: Bool
    var height: CGFloat = 28
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 8)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 4.5)
                    .fill(FieldMeterGradient.inputWell)
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.065), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 4)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5))
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5)
                            .strokeBorder(
                                isFocused ? FieldMeterColor.accentSignal : FieldMeterColor.inputWellBorder,
                                lineWidth: isFocused ? 1.25 : 1
                            )
                    )
            )
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4.5)
                    .fill(Color.white.opacity(0.68))
                    .frame(height: 1)
                    .offset(y: 1)
                    .padding(.horizontal, 2)
                    .allowsHitTesting(false)
            }
    }
}

struct FieldMeterCapSurfaceModifier: ViewModifier {
    var isActive: Bool = false
    var cornerRadius: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(isActive ? FieldMeterGradient.plateActive : FieldMeterGradient.neutralCap)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(2, cornerRadius - 1))
                            .strokeBorder(FieldMeterGradient.lightBevel, lineWidth: 1)
                            .padding(1)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(
                                isActive ? FieldMeterColor.accentSignal : FieldMeterColor.keyGroupBorder,
                                lineWidth: 1
                            )
                            .allowsHitTesting(false)
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 1.0, x: 0, y: 1.0)
            )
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
                let shape = Path(roundedRect: rect, cornerRadius: 1.2)
                if index < litCount {
                    context.fill(shape, with: .color(segmentColor(index: index)))
                    let highlightRect = CGRect(x: x + 0.5, y: 0, width: max(0.5, segWidth - 1), height: min(1.4, size.height * 0.22))
                    context.fill(Path(roundedRect: highlightRect, cornerRadius: 0.6), with: .color(.white.opacity(0.32)))
                    let shadeRect = CGRect(x: x + 0.5, y: max(0, size.height - 1), width: max(0.5, segWidth - 1), height: 1)
                    context.fill(Path(roundedRect: shadeRect, cornerRadius: 0.5), with: .color(.black.opacity(0.16)))
                } else {
                    context.fill(shape, with: .color(FieldMeterColor.vuUnlit))
                    let innerShadow = CGRect(x: x + 0.5, y: 0, width: max(0.5, segWidth - 1), height: 1)
                    context.fill(Path(roundedRect: innerShadow, cornerRadius: 0.5), with: .color(.black.opacity(0.09)))
                }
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
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .background {
                let shape = RoundedRectangle(cornerRadius: 5)
                Group {
                    if background == FieldMeterColor.plateBg {
                        shape.fill(FieldMeterGradient.plate)
                    } else {
                        shape.fill(background)
                    }
                }
                .shadow(color: Color.black.opacity(0.07), radius: 2.5, x: 0, y: 1.5)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(FieldMeterGradient.lightBevel, lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(FieldMeterColor.plateBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

struct FieldMeterModuleModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(FieldMeterGradient.module)
                    .shadow(color: Color.black.opacity(0.055), radius: 2, x: 0, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(FieldMeterGradient.moduleBevel, lineWidth: 1)
                    .padding(1)
                    .allowsHitTesting(false)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(FieldMeterColor.moduleBorder, lineWidth: 1)
                    .allowsHitTesting(false)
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
                    .fill(FieldMeterGradient.well)
                    .overlay(alignment: .top) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.07), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 3.5)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.72))
                    .frame(height: 1)
                    .offset(y: 1)
                    .padding(.horizontal, 2)
                    .allowsHitTesting(false)
            }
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

    func fieldMeterCapSurface(isActive: Bool = false, cornerRadius: CGFloat = 4) -> some View {
        modifier(FieldMeterCapSurfaceModifier(isActive: isActive, cornerRadius: cornerRadius))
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
