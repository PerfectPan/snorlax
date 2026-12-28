import SnorlaxKit
import SwiftUI

/// Fluid edge-to-edge GitHub Light contribution heatmap plate.
/// Uses a custom macOS 14 `Layout` so square cell dimensions derive from
/// proposed width without `GeometryReader` collapse inside `MenuBarExtra`.
struct UsageHeatmapView: View {
    let telemetry: TelemetryHeatmap
    var compact: Bool = true
    var showHeader: Bool = true
    var maxCellHeight: CGFloat? = nil

    @State private var hoveredDetail: String?

    private var heatmap: UsageHeatmap { telemetry.heatmap }
    private var labelWidth: CGFloat { compact ? 15 : 29 }
    private var labelGap: CGFloat { compact ? 4 : 6 }
    private var cellRadius: CGFloat { compact ? 2 : 2.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if showHeader {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(compact
                         ? "180d · \(telemetry.activeDays)d active"
                         : (hoveredDetail ?? "180d activity · \(telemetry.activeDays)/\(telemetry.dayCount) active"))
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(hoveredDetail != nil && !compact ? FieldMeterColor.inkPrimary : FieldMeterColor.inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if compact {
                        Text(hoveredDetail ?? telemetry.total180dCostLabel)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(hoveredDetail != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Text(UsageFormat.shortTokens(telemetry.total180dTokens) + " · " + telemetry.total180dCostLabel)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }

            HeatmapGridLayout(
                weekCount: heatmap.weeks.count,
                compact: compact,
                labelWidth: labelWidth,
                labelGap: labelGap,
                monthHeaderHeight: 16,
                fallbackWidth: compact ? 404 : 600,
                maxCellHeight: maxCellHeight
            ) {
                ForEach(heatmap.weeks) { week in
                    Text(week.monthLabel ?? "")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkGithubMuted)
                        .fixedSize()
                        .accessibilityHidden(true)
                }

                ForEach(compact ? ["M", "W", "F"] : ["Mon", "Wed", "Fri"], id: \.self) { label in
                    Text(label)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkGithubMuted)
                        .fixedSize()
                        .accessibilityHidden(true)
                }

                ForEach(heatmap.weeks) { week in
                    ForEach(week.days) { day in
                        cell(day)
                    }
                }
            }

            HStack(spacing: 4) {
                Text(compact ? "\(heatmap.startDate.suffix(5)) → \(heatmap.endDate.suffix(5))" : "\(heatmap.startDate) – \(heatmap.endDate)")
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
                            .fill(FieldMeterColor.heatmapLevel(level))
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
            .accessibilityLabel("\(heatmap.startDate) through \(heatmap.endDate). Darker green means more tokens.")

            if heatmap.hasMissingDays && !compact {
                Text("Dashed cells have no data in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }

            if !compact && !telemetry.monthlyRollup.isEmpty {
                monthStrip
            }
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 8, trailing: 11))
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(FieldMeterColor.heatmapPlate)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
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
                        .font(FieldMeterFont.mono(12.5, weight: .bold))
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .monospacedDigit()
                        .lineLimit(1)
                    Text(UsageFormat.shortTokens(item.tokens))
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
                            .fill(Color(hex: 0xE8E6DE))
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

    @ViewBuilder
    private func cell(_ day: UsageHeatmapDay) -> some View {
        if day.date == nil {
            Color.clear
                .accessibilityHidden(true)
        } else {
            let isMissing = day.tokens == nil
            let summaryText = compactHoverText(day)
            RoundedRectangle(cornerRadius: cellRadius)
                .fill(isMissing ? Color.clear : FieldMeterColor.heatmapLevel(day.level))
                .overlay {
                    if isMissing {
                        RoundedRectangle(cornerRadius: cellRadius)
                            .strokeBorder(
                                FieldMeterColor.inkMuted.opacity(0.45),
                                style: StrokeStyle(lineWidth: 0.9, dash: [2, 1])
                            )
                    } else {
                        RoundedRectangle(cornerRadius: cellRadius)
                            .strokeBorder(FieldMeterColor.heatmapStroke, lineWidth: 1)
                    }
                }
                .onHover { hovering in
                    if hovering {
                        hoveredDetail = summaryText
                    } else if hoveredDetail == summaryText {
                        hoveredDetail = nil
                    }
                }
                .help(day.detail)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.detail)
        }
    }

    private func compactHoverText(_ day: UsageHeatmapDay) -> String {
        guard let date = day.date else { return "" }
        let shortDate = compact ? String(date.suffix(5)) : date
        guard let tokens = day.tokens, let cost = day.costUsd else {
            return "\(shortDate) · no data"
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
        return "\(shortDate) · \(UsageFormat.shortTokens(tokens)) · \(pricing)"
    }
}

private struct HeatmapGridLayout: Layout {
    let weekCount: Int
    let compact: Bool
    let labelWidth: CGFloat
    let labelGap: CGFloat
    let monthHeaderHeight: CGFloat
    let fallbackWidth: CGFloat
    let maxCellHeight: CGFloat?
    private let minimumCellSize: CGFloat = 4

    private func metrics(for width: CGFloat) -> (cellWidth: CGFloat, cellHeight: CGFloat, colGap: CGFloat, rowGap: CGFloat) {
        guard weekCount > 0 else { return (0, 0, 0, 0) }
        let gridWidth = max(1, width - labelWidth - labelGap)
        let colGap: CGFloat = compact ? 2.5 : min(6.0, max(3.0, (gridWidth * 0.0055).rounded()))
        let cellWidth = max(minimumCellSize, (gridWidth - CGFloat(weekCount - 1) * colGap) / CGFloat(weekCount))
        let cellHeight: CGFloat
        if let maxCellHeight {
            cellHeight = max(minimumCellSize, min(cellWidth, maxCellHeight))
        } else {
            cellHeight = cellWidth
        }
        let rowGap: CGFloat = compact ? 2.5 : min(colGap, max(3.0, (cellHeight * 0.16).rounded()))
        return (cellWidth, cellHeight, colGap, rowGap)
    }

    private var minimumGridWidth: CGFloat {
        guard weekCount > 0 else { return 0 }
        let minColGap: CGFloat = compact ? 2.5 : 3.0
        return labelWidth + labelGap + CGFloat(weekCount) * minimumCellSize + CGFloat(max(0, weekCount - 1)) * minColGap
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard weekCount > 0 else { return .zero }
        let width: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            width = max(proposed, minimumGridWidth)
        } else {
            width = max(fallbackWidth, minimumGridWidth)
        }
        let m = metrics(for: width)
        let height = monthHeaderHeight + 7 * m.cellHeight + 6 * m.rowGap
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard weekCount > 0 else { return }
        let m = metrics(for: bounds.width)
        let originX = bounds.minX + labelWidth + labelGap
        let gridOriginY = bounds.minY + monthHeaderHeight

        // 0..<weekCount: month labels
        for col in 0..<min(weekCount, subviews.count) {
            let x = originX + CGFloat(col) * (m.cellWidth + m.colGap)
            subviews[col].place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }

        // weekCount..<(weekCount + 3): Mon/Wed/Fri labels centered on rows 1, 3, 5
        let dayRows = [1, 3, 5]
        for (idx, row) in dayRows.enumerated() {
            let subviewIdx = weekCount + idx
            guard subviewIdx < subviews.count else { break }
            let centerY = gridOriginY + CGFloat(row) * (m.cellHeight + m.rowGap) + m.cellHeight / 2
            subviews[subviewIdx].place(
                at: CGPoint(x: bounds.minX, y: centerY),
                anchor: .leading,
                proposal: .unspecified
            )
        }

        // Remaining subviews: week-major cells (week * 7 + weekday)
        let cellStart = weekCount + dayRows.count
        for week in 0..<weekCount {
            for weekday in 0..<7 {
                let subviewIdx = cellStart + week * 7 + weekday
                guard subviewIdx < subviews.count else { return }
                let x = originX + CGFloat(week) * (m.cellWidth + m.colGap)
                let y = gridOriginY + CGFloat(weekday) * (m.cellHeight + m.rowGap)
                subviews[subviewIdx].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: m.cellWidth, height: m.cellHeight)
                )
            }
        }
    }
}
