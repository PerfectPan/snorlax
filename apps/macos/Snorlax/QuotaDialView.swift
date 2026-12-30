import SnorlaxKit
import SwiftUI

private struct QuotaDialArcCanvas: View, Animatable {
    var outerProgress: Double
    var innerProgress: Double
    let hasOuterProgress: Bool
    let hasInnerProgress: Bool
    let isWarning: Bool
    let diameter: CGFloat
    let outerRadius: CGFloat
    let outerLineWidth: CGFloat
    let innerRadius: CGFloat
    let innerLineWidth: CGFloat
    let colorScheme: ColorScheme

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(outerProgress, innerProgress) }
        set {
            outerProgress = newValue.first
            innerProgress = newValue.second
        }
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let discTop = FieldMeterColor.dialDiscTop(for: colorScheme)
        let discBottom = FieldMeterColor.dialDiscBottom(for: colorScheme)
        let tickColor = FieldMeterColor.tickInactiveResolved(for: colorScheme)
        let trackColor = FieldMeterColor.vuUnlitResolved(for: colorScheme)
        let innerColor = FieldMeterColor.barWriteResolved(for: colorScheme)
        let activeStroke = isWarning
            ? FieldMeterColor.accentSignalResolved(for: colorScheme)
            : FieldMeterColor.barLitResolved(for: colorScheme)
        let warningDashColor = FieldMeterColor.accentSignalResolved(for: colorScheme).opacity(0.80)

        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let startAngle = Angle.degrees(135)
            let sweep = 270.0

            func strokeArc(radius: CGFloat, progress: Double, lineWidth: CGFloat, color: Color) {
                let clamped = min(1.0, max(0.0, progress))
                guard clamped > 0 else { return }
                var path = Path()
                path.addArc(
                    center: center,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: Angle.degrees(135 + sweep * clamped),
                    clockwise: false
                )
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }

            // Subtle recessed circular gauge face inside the bezel.
            let discRadius = outerRadius + 1.5
            let discRect = CGRect(
                x: center.x - discRadius,
                y: center.y - discRadius,
                width: discRadius * 2,
                height: discRadius * 2
            )
            context.fill(
                Path(ellipseIn: discRect),
                with: .linearGradient(
                    Gradient(colors: [discTop, discBottom]),
                    startPoint: CGPoint(x: center.x, y: discRect.minY),
                    endPoint: CGPoint(x: center.x, y: discRect.maxY)
                )
            )
            var topArc = Path()
            topArc.addArc(center: center, radius: discRadius - 0.5, startAngle: Angle.degrees(200), endAngle: Angle.degrees(340), clockwise: false)
            context.stroke(topArc, with: .color(.black.opacity(isDark ? 0.30 : 0.06)), lineWidth: 0.75)
            var bottomArc = Path()
            bottomArc.addArc(center: center, radius: discRadius - 0.5, startAngle: Angle.degrees(20), endAngle: Angle.degrees(160), clockwise: false)
            context.stroke(bottomArc, with: .color(.white.opacity(isDark ? 0.08 : 0.80)), lineWidth: 0.75)

            // Five outer bezel ticks at 0 / 25 / 50 / 75 / 100%.
            for step in 0...4 {
                let angle = Angle.degrees(135 + sweep * Double(step) / 4.0)
                let cosA = cos(angle.radians)
                let sinA = sin(angle.radians)
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + CGFloat(cosA) * (outerRadius + 3.0), y: center.y + CGFloat(sinA) * (outerRadius + 3.0)))
                tick.addLine(to: CGPoint(x: center.x + CGFloat(cosA) * (outerRadius + 5.0), y: center.y + CGFloat(sinA) * (outerRadius + 5.0)))
                context.stroke(tick, with: .color(tickColor), lineWidth: 1)
            }

            if isWarning && !hasOuterProgress {
                var errorRing = Path()
                errorRing.addArc(
                    center: center,
                    radius: outerRadius,
                    startAngle: startAngle,
                    endAngle: Angle.degrees(135 + sweep),
                    clockwise: false
                )
                context.stroke(
                    errorRing,
                    with: .color(warningDashColor),
                    style: StrokeStyle(lineWidth: outerLineWidth, lineCap: .butt, dash: [4, 3.5])
                )
            } else {
                strokeArc(radius: outerRadius, progress: 1.0, lineWidth: outerLineWidth, color: trackColor)
                if hasOuterProgress {
                    strokeArc(radius: outerRadius, progress: outerProgress, lineWidth: outerLineWidth, color: activeStroke)
                }
            }
            if hasInnerProgress {
                strokeArc(radius: innerRadius, progress: 1.0, lineWidth: innerLineWidth, color: trackColor.opacity(0.65))
                strokeArc(radius: innerRadius, progress: innerProgress, lineWidth: innerLineWidth, color: innerColor)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// `270°` open-bottom concentric dual-arc horizontal instrument dial matching DESIGN.md.
struct QuotaDialView: View {
    let dial: QuotaDial
    var diameter: CGFloat = 58
    var showsSecondarySummary: Bool = false
    var showsTrailingDivider: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var outerRadius: CGFloat {
        diameter / 2 - 5
    }

    private var outerLineWidth: CGFloat {
        3.5
    }

    private var innerRadius: CGFloat {
        outerRadius - 5.5
    }

    private var innerLineWidth: CGFloat {
        2.5
    }

    /// Clear horizontal chord inside the innermost rendered arc so `"100%"` never touches the ring.
    private var centerClearWidth: CGFloat {
        if dial.innerProgress != nil {
            return (innerRadius - innerLineWidth / 2 - 1.5) * 2
        }
        return (outerRadius - outerLineWidth / 2 - 2.0) * 2
    }

    private var dialCanvas: some View {
        ZStack {
            QuotaDialArcCanvas(
                outerProgress: dial.outerProgress ?? 0,
                innerProgress: dial.innerProgress ?? 0,
                hasOuterProgress: dial.outerProgress != nil,
                hasInnerProgress: dial.innerProgress != nil,
                isWarning: dial.isWarning,
                diameter: diameter,
                outerRadius: outerRadius,
                outerLineWidth: outerLineWidth,
                innerRadius: innerRadius,
                innerLineWidth: innerLineWidth,
                colorScheme: colorScheme
            )
            .animation(FieldMeterMotion.readout(reduceMotion: reduceMotion), value: dial.outerProgress)
            .animation(FieldMeterMotion.readout(reduceMotion: reduceMotion), value: dial.innerProgress)

            Text(dial.centerText)
                .font(FieldMeterFont.display(13, weight: .bold))
                .foregroundStyle(dial.isWarning ? FieldMeterColor.accentCost : FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .rollingNumericText()
                .animation(FieldMeterMotion.readout(reduceMotion: reduceMotion), value: dial.centerText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: centerClearWidth)
                .offset(y: -1)

            Text(dial.notchText)
                .font(FieldMeterFont.monoStampBold)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
                .offset(y: diameter / 2 - (diameter < 62 ? 6.0 : 5.5))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    var body: some View {
        let secondaryText = showsSecondarySummary ? dial.secondarySummary : nil
        let hasSecondarySummary = secondaryText.map { !$0.isEmpty } ?? false
        HStack(spacing: diameter < 62 ? 9 : 10) {
            dialCanvas
            VStack(alignment: .leading, spacing: 2) {
                Text(dial.title)
                    .font(FieldMeterFont.tableRowBold)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(dial.subtitle)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(dial.isWarning ? FieldMeterColor.accentCost : FieldMeterColor.inkMuted)
                    .monospacedDigit()
                    .rollingNumericText()
                    .animation(FieldMeterMotion.readout(reduceMotion: reduceMotion), value: dial.subtitle)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: hasSecondarySummary ? nil : .infinity, alignment: .leading)
            .layoutPriority(1)

            if hasSecondarySummary, let extra = secondaryText {
                Spacer(minLength: 8)
                let lines = extra.components(separatedBy: " · ")
                VStack(alignment: .trailing, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: diameter < 62 ? 5 : 6, leading: 9, bottom: diameter < 62 ? 5 : 6, trailing: FieldMeterGrid.cardInset))
        .overlay(alignment: .trailing) {
            if showsTrailingDivider {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(width: 1)
            }
        }
        .contentShape(Rectangle())
        .help(dial.detailText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dial.accessibilitySummary)
    }
}

/// Compact horizontal grid plate for the `448pt` Popover (`1` -> 1 column, `2+` -> 2-column rows; trailing odd row spans full width).
struct PopoverQuotasPlate: View {
    let dials: [QuotaDial]

    private var rows: [[QuotaDial]] {
        stride(from: 0, to: dials.count, by: 2).map { start in
            Array(dials[start..<min(start + 2, dials.count)])
        }
    }

    var body: some View {
        Group {
            if dials.count > 6 {
                ScrollView(.vertical, showsIndicators: true) {
                    gridContent
                }
                .frame(maxHeight: 208)
            } else {
                gridContent
            }
        }
        .fieldMeterPlate()
    }

    private var gridContent: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(spacing: 0) {
                    if row.count == 1 {
                        QuotaDialView(dial: row[0], diameter: 58, showsSecondarySummary: true)
                    } else {
                        ForEach(Array(row.enumerated()), id: \.element.id) { colIndex, dial in
                            QuotaDialView(
                                dial: dial,
                                diameter: 58,
                                showsTrailingDivider: colIndex < row.count - 1
                            )
                        }
                    }
                }
                if rowIndex < rows.count - 1 {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(height: 1)
                }
            }
        }
    }
}

/// Single-row horizontal dial bank for the Console window (`upperContentHeight`-measured stack).
struct ConsoleQuotasBank: View, Equatable {
    let dials: [QuotaDial]
    let needsScroll: Bool
    let showsSecondarySummary: Bool

    private let minDialCellWidth: CGFloat = 185

    init(dials: [QuotaDial], availableWidth: CGFloat = 1180) {
        self.dials = dials
        let scroll = !dials.isEmpty && CGFloat(dials.count) * 185 > availableWidth
        self.needsScroll = scroll
        let cellWidth: CGFloat = scroll
            ? 200
            : availableWidth / CGFloat(max(1, dials.count))
        self.showsSecondarySummary = !scroll && cellWidth >= 310
    }

    var body: some View {
        Group {
            if needsScroll {
                ScrollView(.horizontal, showsIndicators: true) {
                    dialStrip(scrollable: true)
                }
            } else {
                dialStrip(scrollable: false)
            }
        }
        .fieldMeterPlate()
    }

    private func dialStrip(scrollable: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(dials.enumerated()), id: \.element.id) { index, dial in
                QuotaDialView(
                    dial: dial,
                    diameter: 62,
                    showsSecondarySummary: showsSecondarySummary,
                    showsTrailingDivider: index < dials.count - 1
                )
                    .frame(
                        minWidth: scrollable ? 200 : minDialCellWidth,
                        maxWidth: scrollable ? 200 : .infinity
                    )
            }
        }
    }
}
