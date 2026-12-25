import AppKit
import SnorlaxKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject private var pricingRebuild: PricingRebuildModel
    var referenceNow: Date?
    @State private var confirmingRebuild = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    init(model: MenuModel, referenceNow: Date? = nil) {
        self.model = model
        self.pricingRebuild = model.pricingRebuild
        self.referenceNow = referenceNow
    }

    private var currentDeck: TelemetryDeck? {
        guard let snapshot = model.snapshot else { return nil }
        return TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: model.popoverWindow,
            deviceScope: model.deviceScope,
            soloAgent: nil,
            unpricedOnly: false,
            sortColumn: .cost,
            sortDirection: .descending,
            now: referenceNow ?? Date(),
            timeZone: .current
        )
    }

    var body: some View {
        let deck = currentDeck

        VStack(alignment: .leading, spacing: 0) {
            topbar(deck)
            VStack(alignment: .leading, spacing: 10) {
                operationalBanners

                if let deck {
                    deckContent(deck)
                } else if model.loadError == nil {
                    emptyPlate
                }

                if let statusLine = deck?.statusLine ?? model.summary?.statusLine {
                    Text(statusLine)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .padding(.horizontal, 2)
                }

                bottomBar
            }
            .padding(11)
        }
        .frame(width: 448)
        .background(FieldMeterColor.chassisBg)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.85))
                .frame(height: 1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(FieldMeterColor.chassisBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .environment(\.colorScheme, .light)
        .alert("Rebuild the last 180 days?", isPresented: $confirmingRebuild) {
            Button("Cancel", role: .cancel) {}
            Button("Rebuild") {
                guard !model.refreshing else { return }
                Task { await pricingRebuild.rebuild() }
            }
        } message: {
            Text("This rescans logs still on this Mac from the last 180 days and recalculates their costs. Hours whose logs were deleted keep their recorded usage, while rescanned hours replace local totals (and synced totals on other devices if paired). This can take several minutes. Closing the menu does not stop it.")
        }
        .onAppear {
            model.reloadSnapshot()
            model.loadDeviceName()
        }
    }

    // MARK: - Topbar

    private func topbar(_ deck: TelemetryDeck?) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                FieldMeterLED(color: FieldMeterColor.accentSignal, size: 7, glowing: true)
                Text("SNORLAX")
                    .font(FieldMeterFont.brand)
                    .tracking(0.8)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if let deck {
                HStack(spacing: 4) {
                    FieldMeterLED(
                        color: deck.isSyncHealthy ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                        size: 6,
                        glowing: false
                    )
                    Text(deck.syncBadgeText)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(deck.isSyncHealthy ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let deck, deck.allDeviceOptions.count > 1 {
                deviceFilterKeys(deck.allDeviceOptions)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(FieldMeterColor.topbarBg)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.65))
                .frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(FieldMeterColor.chassisBorder)
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private func deviceFilterKeys(_ devices: [DeviceRow]) -> some View {
        let twoChipLabels = devices.prefix(2).map { compactPopoverDeviceLabel($0.name) }
        let fitsInline = devices.count <= 2 && twoChipLabels.reduce(0) { $0 + $1.count } <= 20
        if fitsInline {
            let items = [FieldMeterKeyGroupItem(value: DeviceScope.all, label: "All")] +
                zip(devices.prefix(2), twoChipLabels).map { dev, label in
                    FieldMeterKeyGroupItem(value: DeviceScope.device(dev.deviceId), label: label)
                }
            FieldMeterKeyGroup(
                items: items,
                selection: $model.deviceScope,
                horizontalPadding: 7,
                verticalPadding: 2.5
            )
        } else {
            let activeLabel: String = {
                if case let .device(id) = model.deviceScope,
                   let dev = devices.first(where: { $0.deviceId == id }) {
                    return compactPopoverDeviceLabel(dev.name)
                }
                return "All (\(devices.count))"
            }()
            Menu {
                Button {
                    model.deviceScope = .all
                } label: {
                    if model.deviceScope == .all {
                        Label("All (\(devices.count))", systemImage: "checkmark")
                    } else {
                        Text("All (\(devices.count))")
                    }
                }
                Divider()
                ForEach(devices) { dev in
                    Button {
                        model.deviceScope = .device(dev.deviceId)
                    } label: {
                        if model.deviceScope == .device(dev.deviceId) {
                            Label(dev.name, systemImage: "checkmark")
                        } else {
                            Text(dev.name)
                        }
                    }
                }
            } label: {
                Text(activeLabel)
                    .font(FieldMeterFont.stampBold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .menuStyle(.borderlessButton)
            .tint(FieldMeterColor.inkPrimary)
            .foregroundStyle(FieldMeterColor.inkPrimary)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(FieldMeterColor.capBg)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(FieldMeterColor.keyGroupBorder, lineWidth: 1))
            )
        }
    }

    private func compactPopoverDeviceLabel(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 10 else { return trimmed }
        let prefix = String(trimmed.prefix(9)).trimmingCharacters(in: .whitespacesAndNewlines)
        return (prefix.isEmpty ? String(trimmed.prefix(1)) : prefix) + "…"
    }

    // MARK: - Banners

    @ViewBuilder
    private var operationalBanners: some View {
        if let nodeHint = model.nodeHint {
            noticeBanner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(nodeHint)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                    Button(model.discoveringNode ? "Checking…" : "Try again") {
                        model.retryNodeDiscovery()
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(expands: false))
                    .disabled(model.discoveringNode)
                }
            }
        }

        if let loadError = model.loadError {
            noticeBanner(icon: "xmark.octagon.fill", tint: FieldMeterColor.accentCost) {
                Text(loadError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let notice = model.pricingNotice {
            noticeBanner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                Text("Pricing changed. Rebuild to update existing costs.")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .help(notice)
                    .textSelection(.enabled)
            }
        }

        if let notice = pricingRebuild.notice {
            noticeBanner(icon: "info.circle.fill", tint: FieldMeterColor.signalGood) {
                Text(notice)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let refreshError = model.refreshError {
            noticeBanner(icon: "exclamationmark.circle.fill", tint: FieldMeterColor.accentCost) {
                Text(refreshError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }
    }

    private func noticeBanner<Content: View>(
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .fieldMeterPlate(background: FieldMeterColor.plateBg)
    }

    private var emptyPlate: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No snapshot yet.")
                .font(FieldMeterFont.tableRowBold)
                .foregroundStyle(FieldMeterColor.inkPrimary)
            Text("Run Sync to scan local agent logs.")
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .fieldMeterPlate()
    }

    // MARK: - Main Content

    @ViewBuilder
    private func deckContent(_ deck: TelemetryDeck) -> some View {
        primaryReadoutPlate(deck)

        if let telemetryHeatmap = deck.telemetryHeatmap {
            UsageHeatmapView(telemetry: telemetryHeatmap, compact: true)
        } else {
            Text("Daily activity is unavailable.")
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .fieldMeterModule()
        }

        agentsAndDevicesRow(deck)

        if !deck.popoverModels.isEmpty {
            topModelsModule(deck)
        }
    }

    private func primaryReadoutPlate(_ deck: TelemetryDeck) -> some View {
        let activeMetrics = deck.popoverWindows.first { $0.key == model.popoverWindow }?.metrics
            ?? deck.popoverWindows.first?.metrics
            ?? deck.metrics

        return VStack(spacing: 0) {
            // 3-column clickable window strip
            HStack(spacing: 0) {
                ForEach(Array(deck.popoverWindows.enumerated()), id: \.element.id) { index, row in
                    windowCell(row, isSelected: model.popoverWindow == row.key)
                    if index < deck.popoverWindows.count - 1 {
                        Rectangle()
                            .fill(FieldMeterColor.plateHairline)
                            .frame(width: 1)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            // Linked 100pt chart
            PopoverTrendChart(deck: deck, window: model.popoverWindow)
                .padding(EdgeInsets(top: 9, leading: 11, bottom: 8, trailing: 11))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(height: 1)
                }

            // 4-cell hairline micro-grid
            HStack(spacing: 0) {
                microCell(
                    label: "Cache",
                    value: activeMetrics.inputTokens > 0 ? String(format: "%.1f%%", activeMetrics.cacheHitPercent) : "—",
                    valueColor: activeMetrics.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkPrimary,
                    sub: "\(UsageFormat.shortTokensCompact(activeMetrics.cacheReadTokens)) rd"
                )
                microDivider
                microCell(
                    label: "Eff / 1M",
                    value: activeMetrics.costPerMillionText,
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.cacheWriteTokens > 0
                        ? "\(UsageFormat.shortTokensCompact(activeMetrics.cacheWriteTokens)) wr"
                        : "miss \(String(format: "%.1f%%", activeMetrics.cacheMissPercent))"
                )
                microDivider
                microCell(
                    label: "Output",
                    value: UsageFormat.shortTokensCompact(activeMetrics.outputTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.tokensPerSecond.map { "\(UsageFormat.tokensPerSecond($0)) t/s" } ?? "untimed"
                )
                microDivider
                microCell(
                    label: "Avg/req",
                    value: activeMetrics.avgCostPerRequestText,
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.unpricedRequests > 0
                        ? "\(activeMetrics.unpricedRequests) unp"
                        : "priced"
                )
            }
        }
        .fieldMeterPlate()
    }

    private func windowCell(_ row: ReferenceWindowRow, isSelected: Bool) -> some View {
        let subText: String = {
            switch row.key {
            case .today:
                return "\(row.metrics.requests.formatted(.number.locale(Locale(identifier: "en_US")))) req"
            case .last7d:
                let dailyLabel = UsageFormat.costLabel(
                    costText: UsageFormat.cost(row.metrics.costUsd / 7.0),
                    requests: row.metrics.requests,
                    unpricedRequests: row.metrics.unpricedRequests
                )
                return dailyLabel == "unpriced" ? "unpriced" : "\(dailyLabel)/day"
            case .last30d, .last180d:
                let days = row.key == .last180d ? 180.0 : 30.0
                let dailyLabel = UsageFormat.costLabel(
                    costText: UsageFormat.cost(row.metrics.costUsd / days),
                    requests: row.metrics.requests,
                    unpricedRequests: row.metrics.unpricedRequests
                )
                return dailyLabel == "unpriced" ? "unpriced" : "\(dailyLabel)/day"
            }
        }()

        return Button {
            model.popoverWindow = row.key
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(row.key.title)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(compactHeaderCost(row.metrics))
                        .font(FieldMeterFont.mono(12, weight: .bold))
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                Text(UsageFormat.shortTokens(row.metrics.tokens))
                    .font(FieldMeterFont.windowTotal)
                    .tracking(-0.6)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subText)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? FieldMeterColor.plateActive : Color.clear)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(isSelected ? FieldMeterColor.accentSignal : Color.clear)
                    .frame(height: 2.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func compactHeaderCost(_ metrics: WindowMetrics) -> String {
        if metrics.requests > 0 && metrics.unpricedRequests >= metrics.requests {
            return "unp"
        }
        if metrics.costUsd >= 100 {
            let whole = "$\(Int(metrics.costUsd.rounded()).formatted(.number.locale(Locale(identifier: "en_US"))))"
            return metrics.unpricedRequests > 0 ? "≥\(whole)" : whole
        }
        return metrics.costLabel
    }

    private var microDivider: some View {
        Rectangle()
            .fill(FieldMeterColor.plateHairline)
            .frame(width: 1)
    }

    private func microCell(label: String, value: String, valueColor: Color, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.microValue)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(sub)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 7)
    }

    private func agentsAndDevicesRow(_ deck: TelemetryDeck) -> some View {
        let showDevices = deck.devices.count > 1 || (deck.devices.count == 1 && !deck.devices[0].isThisDevice)
        return HStack(alignment: .top, spacing: 9) {
            // Agents (30d)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Agents (30d)")
                        .font(FieldMeterFont.stampBold)
                        .tracking(0.35)
                        .foregroundStyle(FieldMeterColor.inkSecondary)
                    Spacer()
                    Text("USD")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                }

                let rows = Array(deck.popoverAgents.prefix(4))
                if rows.isEmpty {
                    Text("No 30d agent usage")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        VStack(spacing: 4) {
                            HStack(spacing: 6) {
                                Text(row.displayName)
                                    .font(FieldMeterFont.mono(11.5, weight: .medium))
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .lineLimit(1)
                                    .frame(width: showDevices ? 86 : 108, alignment: .leading)
                                VUMeterBar(ratio: row.peakRatio, segments: 8, height: 8, spacing: 2)
                                Text(compactCost(row.metrics))
                                    .font(FieldMeterFont.mono(11.5, weight: .bold))
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .monospacedDigit()
                                    .frame(width: 54, alignment: .trailing)
                                    .lineLimit(1)
                            }
                            if index < rows.count - 1 {
                                DashedRule()
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fieldMeterModule(padding: EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))

            if showDevices {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Devices")
                            .font(FieldMeterFont.stampBold)
                            .tracking(0.35)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                        Spacer()
                        Text("Share")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                    }

                    let devRows = Array(deck.allDeviceOptions.prefix(3))
                    ForEach(Array(devRows.enumerated()), id: \.element.id) { index, dev in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(dev.isActive ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted.opacity(0.45))
                                    .frame(width: 6, height: 6)
                                Text(dev.shortLabel)
                                    .font(FieldMeterFont.mono(11.5, weight: .bold))
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(String(format: "%.0f%%", dev.share30dPercent))
                                    .font(FieldMeterFont.mono(11.5, weight: .semibold))
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .monospacedDigit()
                            }
                            HStack {
                                Text(UsageFormat.shortTokens(dev.metrics30d.tokens))
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkMuted)
                                    .monospacedDigit()
                                Spacer()
                                Text(compactCost(dev.metrics30d))
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkMuted)
                                    .monospacedDigit()
                            }
                            if index < devRows.count - 1 {
                                DashedRule()
                                    .padding(.top, 3)
                            }
                        }
                    }
                }
                .frame(width: 154, alignment: .topLeading)
                .fieldMeterModule(padding: EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
            }
        }
    }

    private func topModelsModule(_ deck: TelemetryDeck) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Top models (30d)")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer()
                Text("\(deck.popoverModelTotalCount) total")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .monospacedDigit()
            }

            HStack(spacing: 4) {
                Text("Model")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Hit")
                    .frame(width: 40, alignment: .trailing)
                Text("T/s")
                    .frame(width: 40, alignment: .trailing)
                Text("Tok")
                    .frame(width: 50, alignment: .trailing)
                Text("USD")
                    .frame(width: 56, alignment: .trailing)
            }
            .font(FieldMeterFont.stampBold)
            .foregroundStyle(FieldMeterColor.inkMuted)
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.inkPrimary)
                    .frame(height: 1)
            }

            ForEach(Array(deck.popoverModels.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 4) {
                    Text(row.model)
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.metrics.inputTokens > 0 ? String(format: "%.0f%%", row.metrics.cacheHitPercent) : "—")
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                    Text(UsageFormat.tokensPerSecond(row.metrics.tokensPerSecond, decimals: 0))
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(row.metrics.tokensPerSecond != nil ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                    Text(UsageFormat.shortTokens(row.metrics.tokens))
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .monospacedDigit()
                        .frame(width: 50, alignment: .trailing)
                    Text(compactCost(row.metrics))
                        .font(FieldMeterFont.tableRowBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
                .padding(.vertical, 3.5)
                .overlay(alignment: .bottom) {
                    if index < deck.popoverModels.count - 1 {
                        Rectangle()
                            .fill(FieldMeterColor.moduleDivider)
                            .frame(height: 1)
                    }
                }
            }
        }
        .fieldMeterModule(padding: EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
    }

    // MARK: - Bottom Keycap Bar

    private var bottomBar: some View {
        let showRebuild = model.pricingNotice != nil || pricingRebuild.running
        let ratios: [CGFloat] = showRebuild
            ? [1.45, 0.9, 1.05, 0.9, 0.65]
            : [1.55, 1.0, 1.0, 0.72]
        return ProportionalHStack(ratios: ratios, spacing: 6) {
            Button {
                // Close menu bar panel and activate app before opening Console.
                dismiss()
                NSApplication.shared.activate()
                openWindow(id: "console")
            } label: {
                Text("Console ⌘O")
                    .lineLimit(1)
            }
            .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 6, verticalPadding: 6, expands: true))
            .keyboardShortcut("o", modifiers: .command)

            Button {
                model.refreshNow()
            } label: {
                HStack(spacing: 4) {
                    if model.refreshing {
                        ProgressView().controlSize(.mini)
                    }
                    Text(model.refreshing ? "Sync…" : "Sync")
                        .lineLimit(1)
                }
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 6, verticalPadding: 6, expands: true))
            .disabled(model.refreshing || pricingRebuild.running)

            if showRebuild {
                Button {
                    confirmingRebuild = true
                } label: {
                    Text(pricingRebuild.running ? "Run…" : "Rebuild")
                        .lineLimit(1)
                }
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 6, verticalPadding: 6, expands: true))
                .disabled(pricingRebuild.running || model.refreshing)
            }

            Button {
                dismiss()
                NSApplication.shared.activate()
                openWindow(id: "settings")
            } label: {
                Text("Setup")
                    .lineLimit(1)
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 6, verticalPadding: 6, expands: true))

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("Quit")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 4, verticalPadding: 6, expands: true))
            .help("Quit Snorlax")
        }
    }

    private func compactCost(_ metrics: WindowMetrics) -> String {
        if metrics.requests > 0 && metrics.unpricedRequests >= metrics.requests {
            return "unp"
        }
        let prefix = metrics.unpricedRequests > 0 ? "≥" : ""
        if metrics.costUsd >= 1000 {
            return "\(prefix)$\(String(format: "%.1fK", locale: Locale(identifier: "en_US_POSIX"), metrics.costUsd / 1000.0))"
        }
        if metrics.costUsd >= 100 {
            return "\(prefix)$\(Int(metrics.costUsd.rounded()))"
        }
        return "\(prefix)\(UsageFormat.cost(metrics.costUsd))"
    }
}
