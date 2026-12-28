import SnorlaxKit
import SwiftUI

private func verticalHairline() -> some View {
    Rectangle()
        .fill(FieldMeterColor.plateHairline)
        .frame(width: 1)
}

/// `270°` open-bottom concentric dual-arc instrument dial matching DESIGN.md.
struct QuotaDialView: View {
    let dial: QuotaDial
    var diameter: CGFloat = 66
    var compactHorizontal: Bool = false

    private var strokeColor: Color {
        dial.isWarning ? FieldMeterColor.accentSignal : FieldMeterColor.barLit
    }

    private var outerRadius: CGFloat {
        diameter / 2 - 5
    }

    private var outerLineWidth: CGFloat {
        diameter <= 62 ? 3.5 : 4.0
    }

    private var innerRadius: CGFloat {
        outerRadius - (diameter <= 62 ? 5.5 : 6.5)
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

                // Five outer bezel ticks at 0 / 25 / 50 / 75 / 100%.
                for step in 0...4 {
                    let angle = Angle.degrees(135 + sweep * Double(step) / 4.0)
                    let cosA = cos(angle.radians)
                    let sinA = sin(angle.radians)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cosA) * (outerRadius + 3.0), y: center.y + CGFloat(sinA) * (outerRadius + 3.0)))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cosA) * (outerRadius + 5.0), y: center.y + CGFloat(sinA) * (outerRadius + 5.0)))
                    context.stroke(tick, with: .color(FieldMeterColor.tickInactive), lineWidth: 1)
                }

                strokeArc(radius: outerRadius, progress: 1.0, lineWidth: outerLineWidth, color: FieldMeterColor.vuUnlit)
                if let progress = dial.outerProgress {
                    strokeArc(radius: outerRadius, progress: progress, lineWidth: outerLineWidth, color: strokeColor)
                }
                if let inner = dial.innerProgress {
                    strokeArc(radius: innerRadius, progress: 1.0, lineWidth: innerLineWidth, color: FieldMeterColor.vuUnlit.opacity(0.65))
                    strokeArc(radius: innerRadius, progress: inner, lineWidth: innerLineWidth, color: FieldMeterColor.barWrite)
                }
            }
            .frame(width: diameter, height: diameter)

            Text(dial.centerText)
                .font(FieldMeterFont.display(diameter <= 62 ? 13 : 15, weight: .bold))
                .foregroundStyle(dial.isWarning ? FieldMeterColor.accentCost : FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: centerClearWidth)
                .offset(y: diameter <= 62 ? -1 : 0)

            Text(dial.notchText)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
                .offset(y: diameter / 2 - (diameter < 62 ? 6.0 : (diameter <= 62 ? 5.5 : 7)))
        }
        .frame(width: diameter, height: diameter)
    }

    private func dialLabels(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(dial.title)
                .font(FieldMeterFont.mono(11.5, weight: .bold))
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(dial.subtitle)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(dial.isWarning ? FieldMeterColor.accentCost : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    var body: some View {
        if compactHorizontal {
            HStack(spacing: diameter < 62 ? 9 : 10) {
                dialCanvas
                dialLabels(alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, diameter < 62 ? 5 : 6)
            .padding(.horizontal, diameter < 62 ? 10 : 12)
        } else {
            VStack(spacing: 3) {
                dialCanvas
                dialLabels(alignment: .center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 6)
        }
    }
}

/// Compact horizontal grid plate for the `448pt` Popover (`1` -> 1 column, `2+` -> 2-column rows).
struct PopoverQuotasPlate: View {
    let dials: [QuotaDial]

    private var columnsCount: Int {
        dials.count <= 1 ? 1 : 2
    }

    private var rows: [[QuotaDial]] {
        let cols = columnsCount
        return stride(from: 0, to: dials.count, by: cols).map { start in
            Array(dials[start..<min(start + cols, dials.count)])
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
                    ForEach(Array(row.enumerated()), id: \.element.id) { colIndex, dial in
                        QuotaDialView(dial: dial, diameter: 58, compactHorizontal: true)
                        if colIndex < row.count - 1 {
                            verticalHairline()
                        }
                    }
                    if row.count < columnsCount {
                        ForEach(0..<(columnsCount - row.count), id: \.self) { _ in
                            verticalHairline()
                            Color.clear.frame(maxWidth: .infinity)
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
struct ConsoleQuotasBank: View {
    let dials: [QuotaDial]
    var availableWidth: CGFloat = 1180

    private let minDialCellWidth: CGFloat = 185

    private var needsScroll: Bool {
        guard !dials.isEmpty else { return false }
        let required = CGFloat(dials.count) * minDialCellWidth + CGFloat(dials.count - 1)
        return required > availableWidth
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
                QuotaDialView(dial: dial, diameter: 62, compactHorizontal: true)
                    .frame(
                        minWidth: scrollable ? 200 : minDialCellWidth,
                        maxWidth: scrollable ? 200 : .infinity
                    )
                if index < dials.count - 1 {
                    verticalHairline()
                }
            }
        }
    }
}
