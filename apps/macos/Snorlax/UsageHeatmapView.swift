import SnorlaxKit
import SwiftUI

/// Fluid edge-to-edge GitHub Light contribution heatmap plate for the Console window.
/// Uses a single-child macOS 14 `Layout` + `Canvas` so square cell dimensions derive
/// from proposed width without `GeometryReader` collapse or 200+ child layout nodes.
struct UsageHeatmapView: View {
    let telemetry: TelemetryHeatmap
    var showHeader: Bool = true
    var maxCellHeight: CGFloat? = nil

    @State private var hoveredDay: UsageHeatmapDay?
    @State private var widthBox = HeatmapWidthBox()
    @Environment(\.colorScheme) private var colorScheme

    private var heatmap: UsageHeatmap { telemetry.heatmap }
    private let labelWidth: CGFloat = 29
    private let labelGap: CGFloat = 6
    private let monthHeaderHeight: CGFloat = 16
    private let cellRadius: CGFloat = 2.5

    private var hoveredDetail: String? {
        hoveredDay.map(hoverText)
    }

    var body: some View {
        let weekCount = heatmap.weeks.count
        VStack(alignment: .leading, spacing: 7) {
            if showHeader {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hoveredDetail ?? "180d activity · \(telemetry.activeDays)/\(telemetry.dayCount) active")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(hoveredDetail != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text((heatmap.hasMissingDays ? "Observed " : "") + UsageFormat.shortTokens(telemetry.total180dTokens) + " · " + telemetry.total180dCostLabel)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            HeatmapSizingLayout(
                weekCount: weekCount,
                labelWidth: labelWidth,
                labelGap: labelGap,
                monthHeaderHeight: monthHeaderHeight,
                fallbackWidth: 600,
                maxCellHeight: maxCellHeight
            ) {
                Canvas { context, size in
                    widthBox.width = size.width
                    drawHeatmap(context: context, size: size)
                }
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(location):
                        hoveredDay = day(at: location, width: widthBox.width)
                    case .ended:
                        hoveredDay = nil
                    }
                }
                .help(hoveredDay?.detail ?? "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "180 day activity heatmap, \(telemetry.activeDays) of \(telemetry.dayCount) days active, \(UsageFormat.shortTokens(telemetry.total180dTokens)) tokens, \(telemetry.total180dCostLabel)"
                )
            }
            .onChange(of: telemetry) { _, _ in
                hoveredDay = nil
            }

            HStack(spacing: 4) {
                Text("\(heatmap.startDate) – \(heatmap.endDate)")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkGithubMuted)
                    .monospacedDigit()
                Spacer(minLength: 4)
                Text("Less")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkGithubMuted)
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(FieldMeterColor.heatmapLevel(level, colorScheme: colorScheme))
                            .overlay(
                                RoundedRectangle(cornerRadius: 2)
                                    .strokeBorder(FieldMeterColor.heatmapStroke, lineWidth: 1)
                            )
                            .frame(width: 10, height: 10)
                    }
                }
                Text("More")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkGithubMuted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(heatmap.startDate) through \(heatmap.endDate). Stronger green intensity means more tokens.")

            if heatmap.hasMissingDays {
                Text("Dashed cells have no data in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }

            if !telemetry.monthlyRollup.isEmpty {
                monthStrip
            }
        }
        .padding(EdgeInsets(top: 9, leading: FieldMeterGrid.cardInset, bottom: 8, trailing: FieldMeterGrid.cardInset))
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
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
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private var monthStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(telemetry.monthlyRollup.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkGithubMuted)
                    Text(item.costLabel)
                        .font(FieldMeterFont.popoverMicroValue)
                        .foregroundStyle(item.hasData ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                    Text(item.tokensLabel)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, index < telemetry.monthlyRollup.count - 1 ? 6 : 0)
                .overlay(alignment: .trailing) {
                    if index < telemetry.monthlyRollup.count - 1 {
                        Rectangle()
                            .fill(FieldMeterColor.plateHairline)
                            .frame(width: 1)
                    }
                }
            }
        }
        .padding(.top, 5)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(FieldMeterColor.moduleDivider)
                .frame(height: 1)
        }
    }

    private func gridMetrics(for width: CGFloat) -> HeatmapGridMetrics {
        HeatmapGridMetrics.compute(
            width: width,
            weekCount: heatmap.weeks.count,
            labelWidth: labelWidth,
            labelGap: labelGap,
            maxCellHeight: maxCellHeight
        )
    }

    private func drawHeatmap(context: GraphicsContext, size: CGSize) {
        let weekCount = heatmap.weeks.count
        guard weekCount > 0 else { return }
        let m = gridMetrics(for: size.width)
        let originX = labelWidth + labelGap
        let gridOriginY = monthHeaderHeight

        let labelColor = FieldMeterColor.inkMutedResolved(for: colorScheme)
        let missingStroke = labelColor.opacity(0.45)
        let cellStroke = FieldMeterColor.heatmapStrokeResolved(for: colorScheme)

        // Month headers
        for (col, week) in heatmap.weeks.enumerated() {
            guard let label = week.monthLabel, !label.isEmpty else { continue }
            let rawX = originX + CGFloat(col) * (m.cellWidth + m.colGap)
            let resolved = context.resolve(
                Text(label)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(labelColor)
            )
            let maxX = max(originX, size.width - resolved.measure(in: size).width)
            context.draw(resolved, at: CGPoint(x: min(rawX, maxX), y: 0), anchor: .topLeading)
        }

        // Mon/Wed/Fri row labels centered on rows 1, 3, 5
        for (label, row) in [("Mon", 1), ("Wed", 3), ("Fri", 5)] {
            let centerY = gridOriginY + CGFloat(row) * (m.cellHeight + m.rowGap) + m.cellHeight / 2
            let resolved = context.resolve(
                Text(label)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(labelColor)
            )
            context.draw(resolved, at: CGPoint(x: 0, y: centerY), anchor: .leading)
        }

        // Day cells
        for (weekIdx, week) in heatmap.weeks.enumerated() {
            let x = originX + CGFloat(weekIdx) * (m.cellWidth + m.colGap)
            for (weekday, day) in week.days.enumerated() {
                guard day.date != nil else { continue }
                let y = gridOriginY + CGFloat(weekday) * (m.cellHeight + m.rowGap)
                let rect = CGRect(x: x, y: y, width: m.cellWidth, height: m.cellHeight)
                if day.tokens == nil {
                    let path = Path(roundedRect: rect.insetBy(dx: 0.45, dy: 0.45), cornerRadius: cellRadius)
                    context.stroke(
                        path,
                        with: .color(missingStroke),
                        style: StrokeStyle(lineWidth: 0.9, dash: [2, 1])
                    )
                } else {
                    let fillPath = Path(roundedRect: rect, cornerRadius: cellRadius)
                    context.fill(fillPath, with: .color(FieldMeterColor.heatmapLevel(day.level, colorScheme: colorScheme)))
                    let strokePath = Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: cellRadius)
                    context.stroke(strokePath, with: .color(cellStroke), lineWidth: 1)
                }
            }
        }
    }

    private func day(at location: CGPoint, width: CGFloat) -> UsageHeatmapDay? {
        let weekCount = heatmap.weeks.count
        guard weekCount > 0, width > 0 else { return nil }
        let m = gridMetrics(for: width)
        let originX = labelWidth + labelGap
        let gridOriginY = monthHeaderHeight
        let relX = location.x - originX
        let relY = location.y - gridOriginY
        guard relX >= 0, relY >= 0 else { return nil }
        let strideX = m.cellWidth + m.colGap
        let strideY = m.cellHeight + m.rowGap
        let weekIdx = Int(relX / strideX)
        let weekday = Int(relY / strideY)
        guard weekIdx >= 0, weekIdx < weekCount, weekday >= 0, weekday < 7 else { return nil }
        let inCellX = relX - CGFloat(weekIdx) * strideX
        let inCellY = relY - CGFloat(weekday) * strideY
        guard inCellX <= m.cellWidth, inCellY <= m.cellHeight else { return nil }
        let days = heatmap.weeks[weekIdx].days
        guard days.indices.contains(weekday), days[weekday].date != nil else { return nil }
        return days[weekday]
    }

    private func hoverText(_ day: UsageHeatmapDay) -> String {
        guard let date = day.date else { return "" }
        guard let tokens = day.tokens, let cost = day.costUsd else {
            return "\(date) · no data"
        }
        let pricing: String
        if let requests = day.requests, let unpricedRequests = day.unpricedRequests {
            pricing = UsageFormat.costLabel(
                costText: UsageFormat.cost(cost),
                requests: requests,
                unpricedRequests: unpricedRequests
            )
        } else {
            pricing = "cost n/a"
        }
        return "\(date) · \(UsageFormat.shortTokens(tokens)) · \(pricing)"
    }
}

private final class HeatmapWidthBox {
    var width: CGFloat = 0
}

private struct HeatmapGridMetrics {
    let cellWidth: CGFloat
    let cellHeight: CGFloat
    let colGap: CGFloat
    let rowGap: CGFloat

    static let minimumCellSize: CGFloat = 4

    static func compute(
        width: CGFloat,
        weekCount: Int,
        labelWidth: CGFloat,
        labelGap: CGFloat,
        maxCellHeight: CGFloat?
    ) -> HeatmapGridMetrics {
        guard weekCount > 0 else {
            return HeatmapGridMetrics(cellWidth: 0, cellHeight: 0, colGap: 0, rowGap: 0)
        }
        let gridWidth = max(1, width - labelWidth - labelGap)
        let colGap: CGFloat = min(6.0, max(3.0, (gridWidth * 0.0055).rounded()))
        let cellWidth = max(minimumCellSize, (gridWidth - CGFloat(weekCount - 1) * colGap) / CGFloat(weekCount))
        let cellHeight: CGFloat
        if let maxCellHeight {
            cellHeight = max(minimumCellSize, min(cellWidth, maxCellHeight))
        } else {
            cellHeight = cellWidth
        }
        let rowGap: CGFloat = min(colGap, max(3.0, (cellHeight * 0.16).rounded()))
        return HeatmapGridMetrics(cellWidth: cellWidth, cellHeight: cellHeight, colGap: colGap, rowGap: rowGap)
    }
}

private struct HeatmapSizingLayout: Layout {
    let weekCount: Int
    let labelWidth: CGFloat
    let labelGap: CGFloat
    let monthHeaderHeight: CGFloat
    let fallbackWidth: CGFloat
    let maxCellHeight: CGFloat?

    private var minimumGridWidth: CGFloat {
        guard weekCount > 0 else { return 0 }
        let minColGap: CGFloat = 3.0
        return labelWidth + labelGap + CGFloat(weekCount) * HeatmapGridMetrics.minimumCellSize + CGFloat(max(0, weekCount - 1)) * minColGap
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard weekCount > 0 else { return .zero }
        let width: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            width = max(proposed, minimumGridWidth)
        } else {
            width = max(fallbackWidth, minimumGridWidth)
        }
        let m = HeatmapGridMetrics.compute(
            width: width,
            weekCount: weekCount,
            labelWidth: labelWidth,
            labelGap: labelGap,
            maxCellHeight: maxCellHeight
        )
        let height = monthHeaderHeight + 7 * m.cellHeight + 6 * m.rowGap
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let canvas = subviews.first else { return }
        canvas.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}
