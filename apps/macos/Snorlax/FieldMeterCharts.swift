import SnorlaxKit
import SwiftUI

// MARK: - Popover Linked Chart (100pt = 82pt plot + 18pt axis)

struct PopoverTrendChart: View {
    let deck: TelemetryDeck
    let window: TelemetryWindowKey

    @State private var hoveredIndex: Int?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            VStack(spacing: 0) {
                plot
                    .frame(height: 82)
                axis
                    .frame(height: 18)
            }
            .frame(height: 100)
            .fieldMeterWell(padding: EdgeInsets(top: 7, leading: 8, bottom: 3, trailing: 8))
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(titleText)
                .font(FieldMeterFont.display(11, weight: .semibold))
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(readoutText)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(hoveredIndex != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private var titleText: String {
        switch window {
        case .today:
            return "Today by hour (00–23)"
        case .last7d:
            return "Last 7 days"
        case .last30d, .last180d:
            return "Last 30 days"
        }
    }

    private var readoutText: String {
        switch window {
        case .today:
            if let idx = hoveredIndex, deck.intradaySlots.indices.contains(idx) {
                let slot = deck.intradaySlots[idx]
                let hh = String(format: "%02d:00", slot.hour)
                return slot.isFuture ? "\(hh) · future" : "\(hh) · \(UsageFormat.shortTokens(slot.tokens))"
            }
            if let peak = deck.intradayPeakSlot {
                return "Peak \(String(format: "%02d:00", peak.hour)) · \(UsageFormat.shortTokens(peak.tokens))"
            }
            return "No hourly usage"
        case .last7d:
            if let idx = hoveredIndex, deck.recent7dBars.indices.contains(idx) {
                let bar = deck.recent7dBars[idx]
                return bar.isMissing ? "\(bar.shortLabel) · no data" : "\(bar.shortLabel) · \(bar.costLabel)"
            }
            let hasMissing = deck.recent7dBars.contains(where: \.isMissing)
            let prefix = hasMissing ? "Observed " : ""
            if deck.recent7dBars.contains(where: { !$0.isMissing && ($0.requests == nil || $0.unpricedRequests == nil) }) {
                return "\(prefix)cost n/a"
            }
            let observedBars = deck.recent7dBars.filter { !$0.isMissing }
            if observedBars.isEmpty {
                return "No data"
            }
            let totalCost = observedBars.reduce(0.0) { $0 + $1.costUsd }
            let totalReqs = observedBars.reduce(0) { $0 + ($1.requests ?? 0) }
            let totalUnp = observedBars.reduce(0) { $0 + ($1.unpricedRequests ?? 0) }
            let label = UsageFormat.costLabel(
                costText: UsageFormat.cost(totalCost),
                requests: totalReqs,
                unpricedRequests: totalUnp
            )
            return label == "unpriced" ? (hasMissing ? "Observed unpriced" : "unpriced") : "\(hasMissing ? "Observed " : "Total ")\(label)"
        case .last30d, .last180d:
            if let idx = hoveredIndex, deck.recent30dBars.indices.contains(idx) {
                let bar = deck.recent30dBars[idx]
                return bar.isMissing ? "\(bar.shortLabel) · no data" : "\(bar.shortLabel) · \(bar.costLabel) (avg \(bar.avg7dCostText))"
            }
            if let peak = deck.recent30dBars.first(where: \.isPeak) {
                return "Peak \(peak.shortLabel) · \(peak.costLabel)"
            }
            return "30d trend"
        }
    }

    @ViewBuilder
    private var plot: some View {
        switch window {
        case .today:
            intradayPlot
        case .last7d:
            dailyPlot(bars: deck.recent7dBars, showAvgLine: false)
        case .last30d, .last180d:
            dailyPlot(bars: deck.recent30dBars, showAvgLine: true)
        }
    }

    private var intradayPlot: some View {
        let slots = deck.intradaySlots
        let maxTokens = max(1, slots.map(\.tokens).max() ?? 1)
        let nowHour = deck.nowHour
        let peakColor = FieldMeterColor.accentSignalResolved(for: colorScheme)
        let litColor = FieldMeterColor.barLitResolved(for: colorScheme)
        let gridColor = FieldMeterColor.chartGridResolved(for: colorScheme)
        let hatchColor = FieldMeterColor.chartHatchResolved(for: colorScheme)

        return GeometryReader { geo in
            Canvas { context, size in
                drawGridLines(context: context, size: size, count: 3, color: gridColor)

                let count = max(1, slots.count)
                let gap: CGFloat = 2
                let barWidth = max(2, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
                let plotHeight = size.height - 6

                for (index, slot) in slots.enumerated() {
                    let x = CGFloat(index) * (barWidth + gap)
                    let rect = CGRect(x: x, y: 4, width: barWidth, height: plotHeight)

                    if slot.isFuture {
                        drawFutureHatch(context: context, rect: rect, hatchColor: hatchColor)
                        continue
                    }

                    if slot.tokens > 0 {
                        let rawH = CGFloat(slot.tokens) / CGFloat(maxTokens) * (plotHeight - 2)
                        let h = max(3, rawH)
                        let y = size.height - 2 - h
                        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
                        let color: Color = slot.isPeak ? peakColor : litColor
                        let opacity: Double = (hoveredIndex == nil || hoveredIndex == index) ? 1.0 : 0.45
                        context.fill(
                            Path(roundedRect: barRect, cornerRadius: 1.5),
                            with: .color(color.opacity(opacity))
                        )
                    } else {
                        let stub = CGRect(x: x, y: size.height - 3.5, width: barWidth, height: 1.5)
                        context.fill(Path(stub), with: .color(gridColor))
                    }
                }

                // Dashed orange NOW line right after nowHour slot.
                if let nowHour, (0..<24).contains(nowHour) {
                    let nowX = CGFloat(nowHour) * (barWidth + gap) + barWidth + gap / 2
                    let clampedX = min(size.width - 1, max(1, nowX))
                    var line = Path()
                    line.move(to: CGPoint(x: clampedX, y: 1))
                    line.addLine(to: CGPoint(x: clampedX, y: size.height))
                    context.stroke(
                        line,
                        with: .color(peakColor),
                        style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2])
                    )
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case let .active(location):
                    let count = max(1, slots.count)
                    let idx = min(count - 1, max(0, Int(location.x / max(1, geo.size.width) * CGFloat(count))))
                    hoveredIndex = idx
                case .ended:
                    hoveredIndex = nil
                }
            }
        }
    }

    private func dailyPlot(bars: [TrendBar], showAvgLine: Bool) -> some View {
        let maxValue = max(0.01, bars.map(\.costUsd).max() ?? 0.01)
        let useTokensFallback = (bars.map(\.costUsd).max() ?? 0) <= 0
        let maxTokens = max(1, bars.map(\.tokens).max() ?? 1)
        let peakColor = FieldMeterColor.accentSignalResolved(for: colorScheme)
        let litColor = FieldMeterColor.barLitResolved(for: colorScheme)
        let gridColor = FieldMeterColor.chartGridResolved(for: colorScheme)
        let inkColor = FieldMeterColor.inkPrimaryResolved(for: colorScheme)

        return GeometryReader { geo in
            Canvas { context, size in
                drawGridLines(context: context, size: size, count: 3, color: gridColor)
                guard !bars.isEmpty else { return }

                let count = bars.count
                let gap: CGFloat = bars.count <= 10 ? 5 : 2
                let barWidth = max(2, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
                let plotHeight = size.height - 6

                var avgPath = Path()
                var avgStarted = false
                for (index, bar) in bars.enumerated() {
                    let ratio: Double = useTokensFallback
                        ? Double(bar.tokens) / Double(maxTokens)
                        : bar.costUsd / maxValue
                    let x = CGFloat(index) * (barWidth + gap)
                    if ratio > 0 {
                        let h = max(3, CGFloat(ratio) * (plotHeight - 2))
                        let y = size.height - 2 - h
                        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
                        let color: Color = bar.isPeak ? peakColor : litColor
                        let opacity: Double = (hoveredIndex == nil || hoveredIndex == index) ? 1.0 : 0.45
                        context.fill(
                            Path(roundedRect: barRect, cornerRadius: 1.5),
                            with: .color(color.opacity(opacity))
                        )
                    } else if !bar.isMissing {
                        let stub = CGRect(x: x, y: size.height - 3.5, width: barWidth, height: 1.5)
                        context.fill(Path(stub), with: .color(gridColor))
                    }

                    if showAvgLine && !useTokensFallback {
                        if bar.isMissing || bar.rollingObservedDays == 0 {
                            avgStarted = false
                        } else {
                            let avgRatio = min(1.0, max(0.0, bar.avg7dCostUsd / maxValue))
                            let px = x + barWidth / 2
                            let py = size.height - 2 - CGFloat(avgRatio) * (plotHeight - 2)
                            if !avgStarted {
                                avgPath.move(to: CGPoint(x: px, y: py))
                                avgStarted = true
                            } else {
                                avgPath.addLine(to: CGPoint(x: px, y: py))
                            }
                        }
                    }
                }

                if showAvgLine && !useTokensFallback {
                    context.stroke(
                        avgPath,
                        with: .color(inkColor),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
                    )
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case let .active(location):
                    let count = max(1, bars.count)
                    let idx = min(count - 1, max(0, Int(location.x / max(1, geo.size.width) * CGFloat(count))))
                    hoveredIndex = idx
                case .ended:
                    hoveredIndex = nil
                }
            }
        }
    }

    @ViewBuilder
    private var axis: some View {
        switch window {
        case .today:
            intradayAxis
        case .last7d:
            dailyAxis(bars: deck.recent7dBars, ticks: [0, 3, 6])
        case .last30d, .last180d:
            dailyAxis(bars: deck.recent30dBars, ticks: [0, 10, 20, 29])
        }
    }

    private var intradayAxis: some View {
        let nowHour = deck.nowHour
        return GeometryReader { geo in
            let w = geo.size.width
            let count = 24
            let gap: CGFloat = 2
            let barWidth = max(2, (w - CGFloat(count - 1) * gap) / CGFloat(count))
            let barCenter = { (hour: Int) -> CGFloat in
                CGFloat(hour) * (barWidth + gap) + barWidth / 2
            }
            let baseTicks = [0, 6, 12, 18, 23]
            let showNowTick = nowHour.map { (0..<24).contains($0) && abs($0 - 0) >= 2 && abs($0 - 23) >= 2 } ?? false
            ZStack(alignment: .topLeading) {
                ForEach(baseTicks, id: \.self) { hour in
                    let isSuppressed = nowHour.map { showNowTick && abs($0 - hour) <= 1 } ?? false
                    if !isSuppressed {
                        let text = Text(String(format: "%02d", hour))
                            .font(FieldMeterFont.monoStamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .fixedSize()
                        if hour == 0 {
                            text.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        } else if hour == 23 {
                            text.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        } else {
                            text.position(x: min(w - 10, max(10, barCenter(hour))), y: 9)
                        }
                    }
                }
                if showNowTick, let nowHour {
                    Text(String(format: "%02d", nowHour))
                        .font(FieldMeterFont.monoStampBold)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .monospacedDigit()
                        .fixedSize()
                        .position(x: min(w - 10, max(10, barCenter(nowHour))), y: 9)
                }
            }
        }
    }

    private func dailyAxis(bars: [TrendBar], ticks: [Int]) -> some View {
        DailyBarAxisView(
            bars: bars,
            tickIndices: ticks,
            gap: bars.count <= 10 ? 5 : 2,
            minBarWidth: 2
        )
        .padding(.top, 2)
    }

    private func drawGridLines(context: GraphicsContext, size: CGSize, count: Int, color: Color) {
        for i in 0..<count {
            let y = 4 + (size.height - 6) * CGFloat(i) / CGFloat(max(1, count - 1))
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(path, with: .color(color), lineWidth: 1)
        }
    }

    private func drawFutureHatch(context: GraphicsContext, rect: CGRect, hatchColor: Color) {
        context.fill(Path(rect), with: .color(hatchColor.opacity(0.45)))
        var clipped = context
        clipped.clip(to: Path(rect))
        let step: CGFloat = 5
        var hatch = Path()
        var startY = -rect.width
        while startY < rect.height + rect.width {
            hatch.move(to: CGPoint(x: rect.minX, y: rect.minY + startY))
            hatch.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + startY - rect.width))
            startY += step
        }
        clipped.stroke(hatch, with: .color(hatchColor), lineWidth: 1)
    }
}

// MARK: - Shared Daily Bar Axis

private struct DailyBarAxisView: View {
    let bars: [TrendBar]
    let tickIndices: [Int]
    let gap: CGFloat
    let minBarWidth: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let count = bars.count
            let barWidth = count > 0 ? max(minBarWidth, (w - CGFloat(count - 1) * gap) / CGFloat(count)) : 0
            ZStack(alignment: .topLeading) {
                ForEach(Array(tickIndices.enumerated()), id: \.offset) { _, idx in
                    if bars.indices.contains(idx) {
                        let label = Text(bars[idx].shortLabel)
                            .font(FieldMeterFont.monoStamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .fixedSize()
                        if idx == 0 {
                            label.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        } else if idx == count - 1 {
                            label.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        } else {
                            let centerX = CGFloat(idx) * (barWidth + gap) + barWidth / 2
                            label.position(x: min(w - 18, max(18, centerX)), y: 7.5)
                        }
                    }
                }
            }
        }
        .frame(height: 15)
    }
}

// MARK: - Console 30-day Spend + 7d Avg Chart (90pt+ adaptive plot)

struct ConsoleDailyChart: View {
    let bars: [TrendBar]
    @Binding var hoveredBar: TrendBar?
    @Environment(\.colorScheme) private var colorScheme

    private var useTokensFallback: Bool {
        (bars.map(\.costUsd).max() ?? 0) <= 0
    }

    private var maxAxisValue: Double {
        if useTokensFallback {
            return Double(max(1, bars.map(\.tokens).max() ?? 1))
        }
        return max(1.0, bars.map(\.costUsd).max() ?? 1.0)
    }

    var body: some View {
        let peakColor = FieldMeterColor.accentSignalResolved(for: colorScheme)
        let litColor = FieldMeterColor.barLitResolved(for: colorScheme)
        let gridColor = FieldMeterColor.chartGridResolved(for: colorScheme)
        let inkColor = FieldMeterColor.inkPrimaryResolved(for: colorScheme)

        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                GeometryReader { geo in
                    Canvas { context, size in
                        drawGrid(context: context, size: size, color: gridColor)
                        guard !bars.isEmpty else { return }

                        let count = bars.count
                        let gap: CGFloat = 3
                        let barWidth = max(3, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
                        let plotBottom = size.height - 2
                        let plotTop: CGFloat = 6
                        let plotHeight = plotBottom - plotTop

                        var avgPath = Path()
                        var avgStarted = false
                        for (index, bar) in bars.enumerated() {
                            let val = useTokensFallback ? Double(bar.tokens) : bar.costUsd
                            let ratio = min(1.0, max(0.0, val / maxAxisValue))
                            let x = CGFloat(index) * (barWidth + gap)
                            if ratio > 0 {
                                let h = max(3, CGFloat(ratio) * plotHeight)
                                let y = plotBottom - h
                                let rect = CGRect(x: x, y: y, width: barWidth, height: h)
                                let isHovered = hoveredBar?.date == bar.date
                                let color = bar.isPeak ? peakColor : litColor
                                let opacity: Double = (hoveredBar == nil || isHovered) ? 1.0 : 0.45
                                context.fill(
                                    Path(roundedRect: rect, cornerRadius: 2),
                                    with: .color(color.opacity(opacity))
                                )
                                if isHovered {
                                    context.stroke(
                                        Path(roundedRect: rect.insetBy(dx: -0.5, dy: -0.5), cornerRadius: 2),
                                        with: .color(inkColor),
                                        lineWidth: 1
                                    )
                                }
                            } else if !bar.isMissing {
                                let stub = CGRect(x: x, y: plotBottom - 1.5, width: barWidth, height: 1.5)
                                context.fill(Path(stub), with: .color(gridColor))
                            }

                            if !useTokensFallback {
                                if bar.isMissing || bar.rollingObservedDays == 0 {
                                    avgStarted = false
                                } else {
                                    let avgRatio = min(1.0, max(0.0, bar.avg7dCostUsd / maxAxisValue))
                                    let px = x + barWidth / 2
                                    let py = plotBottom - CGFloat(avgRatio) * plotHeight
                                    if !avgStarted {
                                        avgPath.move(to: CGPoint(x: px, y: py))
                                        avgStarted = true
                                    } else {
                                        avgPath.addLine(to: CGPoint(x: px, y: py))
                                    }
                                }
                            }
                        }

                        if !useTokensFallback {
                            context.stroke(
                                avgPath,
                                with: .color(inkColor),
                                style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
                            )
                        }
                    }
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            guard !bars.isEmpty else { return }
                            let idx = min(bars.count - 1, max(0, Int(location.x / max(1, geo.size.width) * CGFloat(bars.count))))
                            hoveredBar = bars[idx]
                        case .ended:
                            hoveredBar = nil
                        }
                    }
                }
                .frame(minHeight: 90, idealHeight: 94, maxHeight: .infinity)

                // Right-hand axis labels
                VStack(alignment: .trailing, spacing: 0) {
                    Text(formatAxis(maxAxisValue))
                    Spacer()
                    Text(formatAxis(maxAxisValue / 2))
                    Spacer()
                    Text(useTokensFallback ? "0" : "$0")
                }
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
                .frame(minHeight: 90, idealHeight: 94, maxHeight: .infinity)
            }

            DailyBarAxisView(
                bars: bars,
                tickIndices: [0, 9, 19, max(0, bars.count - 1)],
                gap: 3,
                minBarWidth: 3
            )
            .padding(.trailing, 50)
        }
    }

    private func formatAxis(_ value: Double) -> String {
        if useTokensFallback {
            return UsageFormat.shortTokens(Int(value.rounded()))
        }
        if value >= 1000 {
            return UsageFormat.cost(value).replacingOccurrences(of: ".00", with: "")
        }
        if value >= 10 {
            return "$\(Int(value.rounded()))"
        }
        return UsageFormat.cost(value)
    }

    private func drawGrid(context: GraphicsContext, size: CGSize, color: Color) {
        let ys: [CGFloat] = [6, 6 + (size.height - 8) * 0.5, size.height - 2]
        for y in ys {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(path, with: .color(color), lineWidth: 1)
        }
    }
}

// MARK: - Console 24h Load Profile (36pt)

struct ConsoleHourlyProfileChart: View {
    let slots: [ProfileSlot]
    let hasData: Bool
    let timeZone: TimeZone

    @State private var hoveredSlot: ProfileSlot?
    @Environment(\.colorScheme) private var colorScheme

    private var maxTokens: Int {
        max(1, slots.map(\.tokens).max() ?? 1)
    }

    private var zoneLabel: String {
        timeZone.abbreviation() ?? timeZone.identifier
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(headerText)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(hoveredSlot != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(FieldMeterColor.accentSignal)
                        .frame(width: 7, height: 7)
                    Text("Peak 09–12 / 14–18")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.accentCost)
                }
            }

            if hasData {
                let peakWash = FieldMeterColor.peakBandWashResolved(for: colorScheme)
                let gridColor = FieldMeterColor.chartGridResolved(for: colorScheme)
                let peakColor = FieldMeterColor.accentSignalResolved(for: colorScheme)
                let mutedBar = FieldMeterColor.barMutedResolved(for: colorScheme)

                GeometryReader { geo in
                    Canvas { context, size in
                        let count = max(1, slots.count)
                        let gap: CGFloat = 2
                        let barWidth = max(2, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))

                        // Subtle shaded peak window backdrops (09–11 and 14–17)
                        for band in [9..<12, 14..<18] {
                            let startX = CGFloat(band.lowerBound) * (barWidth + gap) - 1
                            let endX = CGFloat(band.upperBound - 1) * (barWidth + gap) + barWidth + 1
                            let bandRect = CGRect(x: startX, y: 0, width: endX - startX, height: size.height)
                            context.fill(Path(bandRect), with: .color(peakWash))
                        }

                        for (index, slot) in slots.enumerated() {
                            let x = CGFloat(index) * (barWidth + gap)
                            let ratio = CGFloat(slot.tokens) / CGFloat(maxTokens)
                            let h = slot.tokens > 0 ? max(3, ratio * (size.height - 4)) : 2
                            let y = size.height - h
                            let rect = CGRect(x: x, y: y, width: barWidth, height: h)
                            let color: Color = slot.tokens == 0
                                ? gridColor
                                : (slot.isPeak ? peakColor : mutedBar)
                            let opacity: Double = (hoveredSlot == nil || hoveredSlot?.hour == slot.hour) ? 1.0 : 0.45
                            context.fill(
                                Path(roundedRect: rect, cornerRadius: 1),
                                with: .color(color.opacity(opacity))
                            )
                        }
                    }
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            let idx = min(23, max(0, Int(location.x / max(1, geo.size.width) * 24.0)))
                            if slots.indices.contains(idx) { hoveredSlot = slots[idx] }
                        case .ended:
                            hoveredSlot = nil
                        }
                    }
                }
                .frame(height: 36)

                HStack {
                    Text("00:00")
                    Spacer()
                    Text("06:00")
                    Spacer()
                    Text("12:00")
                    Spacer()
                    Text("18:00")
                    Spacer()
                    Text("23:00")
                }
                .font(FieldMeterFont.monoStamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
            } else {
                Text("24h profile unavailable in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .center)
            }
        }
    }

    private var headerText: String {
        if let slot = hoveredSlot {
            let hh = String(format: "%02d:00", slot.hour)
            return "\(hh) (\(zoneLabel)) · \(UsageFormat.shortTokens(slot.tokens)) · \(UsageFormat.cost(slot.costUsd))"
        }
        return "24h load profile (\(zoneLabel))"
    }
}

// MARK: - 40-Tick Graduated Cache Ruler

struct CacheRulerView: View {
    let hitPercent: Double
    let writePercent: Double
    let missPercent: Double

    private let totalTicks = 40
    @Environment(\.colorScheme) private var colorScheme

    private var tickAllocation: (read: Int, write: Int, live: Int) {
        let wantsLive = missPercent > 0
        let wantsWrite = writePercent > 0
        var writeCount = wantsWrite ? max(1, Int((min(100, max(0, writePercent)) / 100.0 * Double(totalTicks)).rounded())) : 0
        var liveCount = wantsLive ? max(1, Int((min(100, max(0, missPercent)) / 100.0 * Double(totalTicks)).rounded())) : 0
        var readCount = Int((min(100, max(0, hitPercent)) / 100.0 * Double(totalTicks)).rounded())

        while readCount + writeCount + liveCount > totalTicks {
            if readCount >= writeCount && readCount >= liveCount && readCount > 0 {
                readCount -= 1
            } else if writeCount >= liveCount && writeCount > 1 {
                writeCount -= 1
            } else if liveCount > 1 {
                liveCount -= 1
            } else {
                break
            }
        }
        return (read: readCount, write: writeCount, live: liveCount)
    }

    var body: some View {
        let alloc = tickAllocation
        let litColor = FieldMeterColor.barLitResolved(for: colorScheme)
        let writeColor = FieldMeterColor.barWriteResolved(for: colorScheme)
        let peakColor = FieldMeterColor.accentSignalResolved(for: colorScheme)
        let unlitColor = FieldMeterColor.tickInactiveResolved(for: colorScheme)
        let baselineColor = FieldMeterColor.strongDividerResolved(for: colorScheme)

        VStack(alignment: .leading, spacing: 6) {
            Canvas { context, size in
                let spacing: CGFloat = 2
                let tickWidth = max(1, (size.width - CGFloat(totalTicks - 1) * spacing) / CGFloat(totalTicks))
                let baselineY = size.height - 1
                let tickBottom = size.height - 2
                for index in 0..<totalTicks {
                    let isMajor = index % 4 == 0
                    let tickHeight: CGFloat = isMajor ? 21 : 11
                    let x = CGFloat(index) * (tickWidth + spacing)
                    let rect = CGRect(x: x, y: tickBottom - tickHeight, width: tickWidth, height: tickHeight)
                    let color = index < alloc.read
                        ? litColor
                        : (index < alloc.read + alloc.write
                            ? writeColor
                            : (index < alloc.read + alloc.write + alloc.live ? peakColor : unlitColor))
                    context.fill(Path(roundedRect: rect, cornerRadius: 0.75), with: .color(color))
                }
                context.fill(
                    Path(CGRect(x: 0, y: baselineY, width: size.width, height: 1)),
                    with: .color(baselineColor)
                )
            }
            .frame(height: 28)
            .accessibilityHidden(true)

            HStack(spacing: 8) {
                Text("Read \(String(format: "%.1f%%", hitPercent))")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.signalGood)
                    .monospacedDigit()
                    .rollingNumericText(value: hitPercent)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(FieldMeterColor.barWrite)
                        .frame(width: 7, height: 7)
                    Text("Write \(String(format: "%.1f%%", writePercent))")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkSecondary)
                        .monospacedDigit()
                        .rollingNumericText(value: writePercent)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                Text("Live \(String(format: "%.1f%%", missPercent))")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .monospacedDigit()
                    .rollingNumericText(value: missPercent)
            }
        }
    }
}
