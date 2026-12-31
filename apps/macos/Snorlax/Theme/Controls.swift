import SwiftUI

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

    @State private var hoveredValue: Value? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumbNamespace

    var body: some View {
        let track = HStack(spacing: 2) {
            ForEach(items) { item in
                let isActive = selection == item.value
                let isHovered = isEnabled && !isActive && hoveredValue == item.value
                Button {
                    guard selection != item.value else { return }
                    withAnimation(FieldMeterMotion.glassSlide(reduceMotion: reduceMotion)) {
                        selection = item.value
                    }
                } label: {
                    Text(item.label)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(isActive || isHovered ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical, fixedHeight == nil ? verticalPadding : 0)
                        .frame(height: fixedHeight.map { max(1, $0 - 6) })
                        .background {
                            if isActive {
                                activeThumb
                            } else if isHovered {
                                Capsule()
                                    .fill(FieldMeterColor.controlHover)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    guard isEnabled else {
                        if hoveredValue != nil { hoveredValue = nil }
                        return
                    }
                    withAnimation(FieldMeterMotion.hover(reduceMotion: reduceMotion)) {
                        if hovering {
                            hoveredValue = item.value
                        } else if hoveredValue == item.value {
                            hoveredValue = nil
                        }
                    }
                }
                .onDisappear {
                    if hoveredValue == item.value {
                        hoveredValue = nil
                    }
                }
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
                            colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: 0x0F172A, opacity: 0.08),
                            lineWidth: colorScheme == .dark ? 0.5 : 0.75
                        )
                        .allowsHitTesting(false)
                )
        )
        .opacity(isEnabled ? 1.0 : 0.5)

        track.optionalGlassEffect(in: Capsule(), interactive: isEnabled)
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    hoveredValue = nil
                }
            }
            .onDisappear {
                hoveredValue = nil
            }
    }

    private var activeThumb: some View {
        Capsule()
            .fill(FieldMeterGradient.activePill(for: colorScheme))
            .overlay {
                if colorScheme == .light {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                        .padding(0.75)
                        .allowsHitTesting(false)
                }
            }
            .overlay(
                Capsule()
                    .strokeBorder(FieldMeterGradient.glassRim(for: colorScheme), lineWidth: colorScheme == .dark ? 0.5 : 0.75)
                    .allowsHitTesting(false)
            )
            .shadow(
                color: colorScheme == .dark ? .black.opacity(0.36) : Color(hex: 0x0F172A, opacity: 0.10),
                radius: 2.5,
                x: 0,
                y: 1
            )
            .matchedGeometryEffect(id: "activeThumb", in: thumbNamespace)
    }
}

/// Capsule button using native macOS 26+ Liquid Glass with calm satin fallback on macOS 14/15.
struct FieldMeterCapButtonStyle: ButtonStyle {
    var primary: Bool = false
    var destructive: Bool = false
    var horizontalPadding: CGFloat = 11
    var verticalPadding: CGFloat = 5.5
    var expands: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        CapButtonContent(
            label: configuration.label,
            isPressed: configuration.isPressed,
            primary: primary,
            destructive: destructive,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding,
            expands: expands
        )
    }
}

private struct CapButtonContent<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let primary: Bool
    let destructive: Bool
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let expands: Bool

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let showHover = isEnabled && isHovered
        let ink: Color = {
            if primary {
                return FieldMeterColor.inkOnAccent
            }
            if destructive {
                return showHover ? FieldMeterColor.accentDangerHover : FieldMeterColor.accentDanger
            }
            return FieldMeterColor.inkPrimary
        }()

        label
            .font(FieldMeterFont.stampBold)
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize(horizontal: !expands, vertical: false)
            .frame(maxWidth: expands ? .infinity : nil)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .liquidGlassCapsule(prominent: primary, interactive: isEnabled)
            .contentShape(Capsule())
            .scaleEffect(isPressed ? 0.98 : 1.0)
            .brightness(isPressed ? -0.025 : 0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .onHover { hovering in
                guard isEnabled else {
                    if isHovered { isHovered = false }
                    return
                }
                withAnimation(FieldMeterMotion.hover(reduceMotion: reduceMotion)) {
                    isHovered = hovering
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
                    lineWidth: isFocused ? 1.25 : (colorScheme == .dark ? 0.75 : 1)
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

// MARK: - Reusable Liquid Glass Settings Components

struct LiquidGlassSettingsGroup<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title)
                    .font(FieldMeterFont.settingsSection)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
            }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fieldMeterPlate()

            if let footer {
                Text(footer)
                    .font(FieldMeterFont.settingsFootnote)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FieldMeterMenuCheckItem: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

struct SettingsRow<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: FieldMeterKeycapBadge? = nil
    var alignment: VerticalAlignment = .center
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(alignment: alignment, spacing: icon == nil ? 12 : 10) {
            if let icon {
                icon
            }
            if let subtitle {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(FieldMeterFont.settingsRowTitle)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                    Text(subtitle)
                        .font(FieldMeterFont.settingsFootnote)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(title)
                    .font(FieldMeterFont.settingsRowTitle)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: subtitle == nil ? 8 : 10)
            accessory()
        }
        .padding(.horizontal, FieldMeterGrid.settingsRowHorizontalPadding)
        .padding(.vertical, FieldMeterGrid.settingsRowVerticalPadding)
    }
}

struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(FieldMeterColor.plateHairline)
            .frame(height: 1)
            .padding(.leading, FieldMeterGrid.settingsRowHorizontalPadding)
    }
}

struct SettingsLabeledInputRow<Content: View>: View {
    let label: String
    let isFocused: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(FieldMeterFont.settingsRowTitle)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .frame(width: 96, alignment: .leading)

            FieldMeterInputWell(isFocused: isFocused, height: 29, content: content)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, FieldMeterGrid.settingsRowHorizontalPadding)
        .padding(.vertical, 9.5)
    }
}

/// Liquid Glass capsule switch aligned with Snorlax's emerald active tokens and safe in offscreen renders.
struct LiquidGlassSwitch: View {
    @Binding var isOn: Bool
    let accessibilityLabel: String
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let showHover = isEnabled && isHovered
        let offTrack = colorScheme == .dark ? Color(hex: 0x262B38) : Color(hex: 0xD8DEE8)
        let onTrack = LinearGradient(
            colors: colorScheme == .dark
                ? [Color(hex: 0x32D74B), Color(hex: 0x24A83A)]
                : [Color(hex: 0x16A34A), Color(hex: 0x15803D)],
            startPoint: .top,
            endPoint: .bottom
        )
        let switchBody = ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? AnyShapeStyle(onTrack) : AnyShapeStyle(offTrack))
                .overlay {
                    if showHover {
                        Capsule()
                            .fill(isOn ? FieldMeterColor.prominentHover : FieldMeterColor.controlHover)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isOn
                                ? Color.black.opacity(0.16)
                                : (showHover ? FieldMeterColor.inkMuted.opacity(0.55) : FieldMeterColor.inputWellBorder),
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                )
                .frame(width: 36, height: 20)

            Circle()
                .fill(Color.white)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.16), radius: 1.5, x: 0, y: 0.75)
                .frame(width: 16, height: 16)
                .padding(2)
        }
        .contentShape(Capsule())

        let button = Button {
            isOn.toggle()
        } label: {
            switchBody.optionalGlassEffect(in: Capsule(), interactive: isEnabled)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            guard isEnabled else {
                if isHovered { isHovered = false }
                return
            }
            withAnimation(FieldMeterMotion.hover(reduceMotion: reduceMotion)) {
                isHovered = hovering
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
        .animation(.easeOut(duration: 0.14), value: isOn)
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityRepresentation {
            Toggle(accessibilityLabel, isOn: $isOn)
                .toggleStyle(.switch)
                .disabled(!isEnabled)
        }

        return button
    }
}
