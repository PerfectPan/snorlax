import AppKit
import SnorlaxKit
import SwiftUI

struct ConsoleView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject private var pricingRebuild: PricingRebuildModel
    var referenceNow: Date?
    @State private var confirmingRebuild = false
    @Environment(\.openWindow) private var openWindow

    init(model: MenuModel, referenceNow: Date? = nil) {
        self.model = model
        self.pricingRebuild = model.pricingRebuild
        self.referenceNow = referenceNow
    }

    private var currentDeck: TelemetryDeck? {
        guard let snapshot = model.snapshot else { return nil }
        return TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: model.consoleWindow,
            deviceScope: model.deviceScope,
            soloAgent: model.soloAgent,
            unpricedOnly: model.unpricedOnly,
            sortColumn: model.sortColumn,
            sortDirection: model.sortDirection,
            now: referenceNow ?? Date(),
            timeZone: .current
        )
    }

    var body: some View {
        let deck = currentDeck

        VStack(spacing: 0) {
            topbar(deck)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    operationalBanners

                    if let deck {
                        row1(deck)
                        row2(deck)
                        row3(deck)
                    } else if model.loadError == nil {
                        emptyState
                    }
                }
                .padding(10)
            }
            .background(FieldMeterColor.chassisBg)
        }
        .background(FieldMeterColor.chassisBg)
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
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                FieldMeterLED(color: FieldMeterColor.accentSignal, size: 7, glowing: true)
                Text("SNORLAX METER")
                    .font(FieldMeterFont.brand)
                    .tracking(0.8)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
            }

            // Range keys: Today | 7D | 30D | 180D
            FieldMeterKeyGroup(
                items: TelemetryWindowKey.allCases.map {
                    FieldMeterKeyGroupItem(
                        value: $0,
                        label: $0 == .today ? "Today" : $0.shortLabel
                    )
                },
                selection: $model.consoleWindow,
                horizontalPadding: 9,
                verticalPadding: 3
            )

            // Device keys: All (n) | <devices>
            if let deck, deck.allDeviceOptions.count > 1 {
                let items = [FieldMeterKeyGroupItem(value: DeviceScope.all, label: "All (\(deck.allDeviceOptions.count))")] +
                    deck.allDeviceOptions.prefix(4).map {
                        FieldMeterKeyGroupItem(value: DeviceScope.device($0.deviceId), label: $0.shortLabel)
                    }
                FieldMeterKeyGroup(
                    items: items,
                    selection: $model.deviceScope,
                    horizontalPadding: 8,
                    verticalPadding: 3
                )
            }

            Spacer(minLength: 8)

            // Unpriced filter toggle
            if let deck {
                let unpCount = deck.metrics.unpricedRequests
                let label = unpCount > 0
                    ? "Unpriced (\(UsageFormat.shortTokens(unpCount)))"
                    : "Unpriced"
                FieldMeterToggleCap(
                    label: label,
                    isActive: model.unpricedOnly
                ) {
                    model.unpricedOnly.toggle()
                }
            }

            Button {
                model.refreshNow()
            } label: {
                HStack(spacing: 4) {
                    if model.refreshing {
                        ProgressView().controlSize(.mini)
                    }
                    Text(model.refreshing ? "Syncing…" : "Sync")
                }
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 4, expands: false))
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.refreshing || pricingRebuild.running)

            if model.pricingNotice != nil || pricingRebuild.running {
                Button {
                    confirmingRebuild = true
                } label: {
                    Text(pricingRebuild.running ? "Rebuilding…" : "Rebuild")
                }
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 4, expands: false))
                .disabled(pricingRebuild.running || model.refreshing)
            }

            Button("Setup") {
                NSApplication.shared.activate()
                openWindow(id: "settings")
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 4, expands: false))

            if let deck {
                HStack(spacing: 5) {
                    FieldMeterLED(
                        color: deck.isSyncHealthy ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                        size: 6,
                        glowing: false
                    )
                    Text(versionStamp(deck))
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(deck.isSyncHealthy ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                        .lineLimit(1)
                }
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

    private func versionStamp(_ deck: TelemetryDeck) -> String {
        if let version = model.collectorVersion, !version.isEmpty {
            return "\(deck.syncBadgeText) · v\(version)"
        }
        return deck.syncBadgeText
    }

    // MARK: - Operational Banners

    @ViewBuilder
    private var operationalBanners: some View {
        if let nodeHint = model.nodeHint {
            banner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                HStack(spacing: 10) {
                    Text(nodeHint)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                    Spacer()
                    Button(model.discoveringNode ? "Checking…" : "Try again") {
                        model.retryNodeDiscovery()
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 4, expands: false))
                    .disabled(model.discoveringNode)
                }
            }
        }

        if let loadError = model.loadError {
            banner(icon: "xmark.octagon.fill", tint: FieldMeterColor.accentCost) {
                Text(loadError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let notice = model.pricingNotice {
            banner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                Text("Pricing changed. Rebuild to update existing costs. \(notice)")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let notice = pricingRebuild.notice {
            banner(icon: "info.circle.fill", tint: FieldMeterColor.signalGood) {
                Text(notice)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let refreshError = model.refreshError {
            banner(icon: "exclamationmark.circle.fill", tint: FieldMeterColor.accentCost) {
                Text(refreshError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }
    }

    private func banner<Content: View>(
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .fieldMeterPlate()
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No snapshot yet.")
                .font(FieldMeterFont.windowTotal)
                .foregroundStyle(FieldMeterColor.inkPrimary)
            Text("Run Sync to scan local coding-agent logs and build the telemetry deck.")
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .fieldMeterPlate()
    }

    // MARK: - Row 1: Consumption Plate (1.24fr) | Efficiency Module (1fr)

    private func row1(_ deck: TelemetryDeck) -> some View {
        ProportionalHStack(ratios: [1.24, 1.0], spacing: 10) {
            consumptionPlate(deck)
            efficiencyModule(deck)
        }
    }

    private func consumptionPlate(_ deck: TelemetryDeck) -> some View {
        let scopeLabel: String = {
            if let agent = deck.soloAgent {
                return TelemetryDeckBuilder.agentDisplayName(agent)
            }
            if case let .device(id) = deck.deviceScope,
               let dev = deck.allDeviceOptions.first(where: { $0.deviceId == id }) {
                return dev.name
            }
            return "all"
        }()
        let m = deck.metrics

        return VStack(spacing: 0) {
            // Top hero band + 1D/7D/30D/180D reference strip
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Consumption · \(deck.window.shortLabel) · \(scopeLabel)")
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .lineLimit(1)
                        if deck.unpricedOnly {
                            Text("unpriced only")
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 3).fill(FieldMeterColor.accentSignal))
                        }
                        if deck.soloAgent != nil {
                            Button("Clear solo") {
                                model.soloAgent = nil
                            }
                            .buttonStyle(.plain)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.accentCost)
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(UsageFormat.shortTokens(m.tokens))
                            .font(FieldMeterFont.consoleHeadline)
                            .tracking(-1.0)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(m.costLabel)
                            .font(FieldMeterFont.consoleCost)
                            .foregroundStyle(FieldMeterColor.accentCost)
                            .monospacedDigit()
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        Text("\(m.requests.formatted(.number.locale(Locale(identifier: "en_US")))) req · \(m.avgCostPerRequestText)/req")
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                        if m.unpricedRequests > 0 {
                            Text("· \(m.unpricedRequests.formatted(.number.locale(Locale(identifier: "en_US")))) unp")
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(FieldMeterColor.accentCost)
                                .monospacedDigit()
                        }
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // 4-window reference strip
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(deck.referenceWindows) { row in
                        HStack(spacing: 8) {
                            Text(row.key.shortLabel)
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(row.key == deck.window ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                                .frame(width: 30, alignment: .leading)
                            Text(UsageFormat.shortTokens(row.metrics.tokens))
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .frame(width: 48, alignment: .trailing)
                            Text(compactDollar(row.metrics))
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(FieldMeterColor.accentCost)
                                .monospacedDigit()
                                .frame(width: 58, alignment: .trailing)
                        }
                    }
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(width: 1)
                }
            }
            .padding(EdgeInsets(top: 8, leading: 13, bottom: 8, trailing: 13))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            // 4-bucket token anatomy
            HStack(spacing: 0) {
                anatomyCell(
                    label: "Cache read",
                    value: UsageFormat.shortTokens(m.cacheReadTokens),
                    valueColor: FieldMeterColor.signalGood,
                    sub: "\(String(format: "%.1f%%", m.cacheHitPercent)) of in"
                )
                anatomyDivider
                anatomyCell(
                    label: "Cache write",
                    value: UsageFormat.shortTokens(m.cacheWriteTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: "\(String(format: "%.1f%%", m.cacheWritePercent)) of in"
                )
                anatomyDivider
                anatomyCell(
                    label: "Uncached in",
                    value: UsageFormat.shortTokens(m.uncachedInputTokens),
                    valueColor: FieldMeterColor.accentCost,
                    sub: "\(String(format: "%.1f%%", m.cacheMissPercent)) of in"
                )
                anatomyDivider
                anatomyCell(
                    label: "Output / rsn",
                    value: UsageFormat.shortTokens(m.outputTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: m.reasoningTokens > 0
                        ? "\(UsageFormat.shortTokens(m.reasoningTokens)) rsn"
                        : "\(m.tokens > 0 ? String(format: "%.2f%%", Double(m.outputTokens) / Double(m.tokens) * 100.0) : "0%")"
                )
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .fieldMeterPlate()
    }

    private var anatomyDivider: some View {
        Rectangle()
            .fill(FieldMeterColor.plateHairline)
            .frame(width: 1)
    }

    private func anatomyCell(label: String, value: String, valueColor: Color, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.microValue)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
            Text(sub)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
    }

    private func efficiencyModule(_ deck: TelemetryDeck) -> some View {
        let m = deck.metrics
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                effCell(
                    label: "Cache hit",
                    value: m.inputTokens > 0 ? String(format: "%.1f%%", m.cacheHitPercent) : "—",
                    valueColor: m.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkPrimary,
                    sub: "Eff \(m.costPerMillionText)"
                )
                effDivider
                VStack(alignment: .leading, spacing: 2) {
                    Text("Output speed*")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(UsageFormat.tokensPerSecond(m.tokensPerSecond))
                            .font(FieldMeterFont.efficiencyValue)
                            .tracking(-0.6)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .monospacedDigit()
                        if m.tokensPerSecond != nil {
                            Text("t/s")
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                        }
                    }
                    Text(m.timedRequests > 0
                         ? "\(m.timedRequests.formatted(.number.locale(Locale(identifier: "en_US")))) timed"
                         : "untimed")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                effDivider
                VStack(alignment: .leading, spacing: 2) {
                    Text("Peak / off-peak")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .lineLimit(1)
                    if deck.hasProfile24h {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(String(format: "%.0f", deck.peakSharePercent))
                                .font(FieldMeterFont.efficiencyValue)
                                .tracking(-0.6)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                            Text(String(format: "/%.0f%%", deck.offPeakSharePercent))
                                .font(FieldMeterFont.mono(14, weight: .medium))
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .monospacedDigit()
                        }
                    } else {
                        Text("—")
                            .font(FieldMeterFont.efficiencyValue)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                    }
                    Text("09–12 / 14–18")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.moduleDivider)
                    .frame(height: 1)
            }

            CacheRulerView(
                hitPercent: m.cacheHitPercent,
                writePercent: m.cacheWritePercent,
                missPercent: m.cacheMissPercent,
                effCostPerMillionText: m.costPerMillionText
            )
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 9, trailing: 12))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .fieldMeterModule(padding: EdgeInsets())
    }

    private var effDivider: some View {
        Rectangle()
            .fill(FieldMeterColor.moduleDivider)
            .frame(width: 1)
    }

    private func effCell(label: String, value: String, valueColor: Color, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.efficiencyValue)
                .tracking(-0.6)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
            Text(sub)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
    }

    // MARK: - Row 2: 30d Chart + 24h Profile (1.04fr) | 180d Heatmap + 6m Rollup (1.12fr)

    private func row2(_ deck: TelemetryDeck) -> some View {
        ProportionalHStack(ratios: [1.04, 1.12], spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                ConsoleDailyTrendSection(bars: deck.recent30dBars)

                Rectangle()
                    .fill(FieldMeterColor.wellBorder)
                    .frame(height: 1)

                ConsoleHourlyProfileChart(
                    slots: deck.profile24h,
                    hasData: deck.hasProfile24h,
                    timeZone: deck.timeZone
                )
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .fieldMeterWell(padding: EdgeInsets(top: 8, leading: 11, bottom: 6, trailing: 11))

            if let telemetryHeatmap = deck.telemetryHeatmap {
                UsageHeatmapView(telemetry: telemetryHeatmap, compact: false)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Text("Daily activity is unavailable in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .fieldMeterWell()
            }
        }
    }

    // MARK: - Row 3: Left Rack (432pt) | 9-column Model Patchbay

    private func row3(_ deck: TelemetryDeck) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 8) {
                channelsModule(deck)
                devicesModule(deck)
            }
            .frame(width: 432)

            patchbayModule(deck)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func channelsModule(_ deck: TelemetryDeck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Channels (\(deck.channels.count) agent\(deck.channels.count == 1 ? "" : "s"))")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer()
                Text("Share / USD")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }
            .padding(.bottom, 1)

            if deck.channels.isEmpty {
                Text("No active channels in this window.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(deck.channels.enumerated()), id: \.element.id) { index, row in
                    let isSolo = model.soloAgent == row.agentId
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text(row.displayName)
                                .font(FieldMeterFont.tableRowBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .lineLimit(1)
                                .frame(width: 84, alignment: .leading)
                            VUMeterBar(ratio: row.peakRatio, segments: 10, height: 9, spacing: 1.5)
                            Text(String(format: "%.0f%%", row.sharePercent))
                                .font(FieldMeterFont.tableRow)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(width: 32, alignment: .trailing)
                            Text(UsageFormat.shortTokens(row.metrics.tokens))
                                .font(FieldMeterFont.tableRow)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(width: 48, alignment: .trailing)
                            Text(compactDollar(row.metrics))
                                .font(FieldMeterFont.tableRowBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: 58, alignment: .trailing)
                            Button {
                                model.toggleSoloAgent(row.agentId)
                            } label: {
                                Text("Solo")
                                    .font(FieldMeterFont.stampBold)
                                    .foregroundStyle(isSolo ? Color.white : FieldMeterColor.inkPrimary)
                                    .frame(width: 40)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(isSolo ? FieldMeterColor.accentSignal : FieldMeterColor.soloBg)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3)
                                                    .strokeBorder(
                                                        isSolo ? FieldMeterColor.soloActiveLip : FieldMeterColor.keyGroupBorder,
                                                        lineWidth: 1
                                                    )
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        if index < deck.channels.count - 1 {
                            DashedRule()
                        }
                    }
                }
            }
        }
        .fieldMeterModule(padding: EdgeInsets(top: 8, leading: 11, bottom: 8, trailing: 11))
    }

    private func devicesModule(_ deck: TelemetryDeck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Synced devices (\(deck.devices.count))")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer()
                Text(deck.syncBadgeText)
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }
            .padding(.bottom, 1)

            if deck.devices.isEmpty {
                Text("No devices reported.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(deck.devices.enumerated()), id: \.element.id) { index, dev in
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(dev.isActive ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted.opacity(0.45))
                                    .frame(width: 6, height: 6)
                                Text(dev.name)
                                    .font(FieldMeterFont.tableRowBold)
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .lineLimit(1)
                            }
                            .frame(width: 114, alignment: .leading)

                            Text(dev.statusLabel)
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .lineLimit(1)
                                .frame(width: 48, alignment: .leading)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(Color(hex: 0xDAD9D0))
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(FieldMeterColor.barLit)
                                        .frame(width: geo.size.width * CGFloat(min(100, max(0, dev.sharePercent)) / 100.0))
                                }
                            }
                            .frame(height: 7)

                            Text(UsageFormat.shortTokens(dev.metrics.tokens))
                                .font(FieldMeterFont.tableRow)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .frame(width: 48, alignment: .trailing)

                            Text(dev.metrics.tokens > 0 || dev.metrics.costUsd > 0 ? compactDollar(dev.metrics) : "—")
                                .font(FieldMeterFont.tableRowBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: 58, alignment: .trailing)
                        }
                        if index < deck.devices.count - 1 {
                            DashedRule()
                        }
                    }
                }
            }
        }
        .fieldMeterModule(padding: EdgeInsets(top: 8, leading: 11, bottom: 8, trailing: 11))
    }

    private func patchbayModule(_ deck: TelemetryDeck) -> some View {
        let total = deck.metrics
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Model patchbay · \(deck.models.count) model\(deck.models.count == 1 ? "" : "s")")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer()
                Text(total.timedRequests > 0
                     ? "Timed \(total.timedRequests.formatted(.number.locale(Locale(identifier: "en_US")))) req"
                     : "No timed req")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .monospacedDigit()
            }
            .padding(.bottom, 2)

            // Table header
            HStack(spacing: 4) {
                sortHeader("Model", .model, alignment: .leading, width: nil)
                sortHeader("Agent", .agent, alignment: .leading, width: 88)
                sortHeader("Share", .share, alignment: .trailing, width: 46)
                sortHeader("In", .input, alignment: .trailing, width: 52)
                sortHeader("Hit%", .cacheHit, alignment: .trailing, width: 46)
                sortHeader("Out", .output, alignment: .trailing, width: 48)
                sortHeader("T/s*", .tps, alignment: .trailing, width: 46)
                sortHeader("Req", .requests, alignment: .trailing, width: 56)
                sortHeader("USD", .cost, alignment: .trailing, width: 64)
            }
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.inkPrimary)
                    .frame(height: 1.5)
            }

            if deck.models.isEmpty {
                Text("No models match the active filters.")
                    .font(FieldMeterFont.tableRow)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 10)
            } else {
                ForEach(Array(deck.models.enumerated()), id: \.element.id) { index, row in
                    PatchbayRowView(row: row, compactDollar: compactDollar(row.metrics))
                    if index < deck.models.count - 1 {
                        Rectangle()
                            .fill(Color(hex: 0xE0DFD7))
                            .frame(height: 1)
                    }
                }
            }

            // Footer: Total / weighted
            HStack(spacing: 4) {
                Text("Total / weighted")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("")
                    .frame(width: 88, alignment: .leading)
                Text(deck.models.isEmpty ? "0%" : "100%")
                    .frame(width: 46, alignment: .trailing)
                Text(UsageFormat.shortTokens(total.inputTokens))
                    .frame(width: 52, alignment: .trailing)
                Text(total.inputTokens > 0 ? String(format: "%.1f%%", total.cacheHitPercent) : "—")
                    .foregroundStyle(total.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkPrimary)
                    .frame(width: 46, alignment: .trailing)
                Text(UsageFormat.shortTokens(total.outputTokens))
                    .frame(width: 48, alignment: .trailing)
                Text(UsageFormat.tokensPerSecond(total.tokensPerSecond))
                    .foregroundStyle(total.tokensPerSecond != nil ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                    .frame(width: 46, alignment: .trailing)
                Text(total.requests.formatted(.number.locale(Locale(identifier: "en_US"))))
                    .frame(width: 56, alignment: .trailing)
                Text(compactDollar(total))
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .frame(width: 64, alignment: .trailing)
            }
            .font(FieldMeterFont.tableRowBold)
            .foregroundStyle(FieldMeterColor.inkPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.top, 4)
            .padding(.bottom, 3)
            .background(FieldMeterColor.footerWash)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(FieldMeterColor.inkPrimary)
                    .frame(height: 1.5)
            }
        }
        .fieldMeterModule(padding: EdgeInsets(top: 8, leading: 11, bottom: 7, trailing: 11))
    }

    private func sortHeader(
        _ title: String,
        _ column: ModelSortColumn,
        alignment: Alignment,
        width: CGFloat?
    ) -> some View {
        let isSorted = model.sortColumn == column
        let indicator = isSorted ? (model.sortDirection == .ascending ? " ↑" : " ↓") : ""
        return Button {
            model.toggleSort(column)
        } label: {
            Text(title + indicator)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(isSorted ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                .lineLimit(1)
                .frame(maxWidth: width == nil ? .infinity : width, alignment: alignment)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func compactDollar(_ metrics: WindowMetrics) -> String {
        if metrics.requests > 0 && metrics.unpricedRequests >= metrics.requests {
            return "unp"
        }
        let prefix = metrics.unpricedRequests > 0 ? "≥" : ""
        if metrics.costUsd >= 100 {
            return "\(prefix)$\(Int(metrics.costUsd.rounded()).formatted(.number.locale(Locale(identifier: "en_US"))))"
        }
        return "\(prefix)\(UsageFormat.cost(metrics.costUsd))"
    }
}

private struct ConsoleDailyTrendSection: View {
    let bars: [TrendBar]
    @State private var hoveredDailyBar: TrendBar?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(hoveredDailyBar.map { bar in
                    "\(bar.date) · \(bar.costLabel) · \(UsageFormat.shortTokens(bar.tokens)) · 7d avg \(bar.avg7dCostText)"
                } ?? "30-day spend + 7d avg · Hover bar to inspect")
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(hoveredDailyBar != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkSecondary)
                .monospacedDigit()
                .lineLimit(1)
                Spacer()
            }

            ConsoleDailyChart(bars: bars, hoveredBar: $hoveredDailyBar)
        }
    }
}

private struct PatchbayRowView: View {
    let row: ModelRow
    let compactDollar: String
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 5) {
                Text(row.model)
                    .font(FieldMeterFont.tableRowBold)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if row.metrics.unpricedRequests > 0 {
                    Text(UsageFormat.shortTokens(row.metrics.unpricedRequests))
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(FieldMeterColor.accentSignal))
                        .help("\(row.metrics.unpricedRequests) unpriced request(s)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(row.agentName)
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
                .frame(width: 88, alignment: .leading)

            Text(String(format: "%.1f%%", row.sharePercent))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 46, alignment: .trailing)

            Text(UsageFormat.shortTokens(row.metrics.inputTokens))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 52, alignment: .trailing)

            Text(row.metrics.inputTokens > 0 ? String(format: "%.1f%%", row.metrics.cacheHitPercent) : "—")
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(row.metrics.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 46, alignment: .trailing)

            Text(UsageFormat.shortTokens(row.metrics.outputTokens))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 48, alignment: .trailing)

            Text(UsageFormat.tokensPerSecond(row.metrics.tokensPerSecond))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(row.metrics.tokensPerSecond != nil ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 46, alignment: .trailing)

            Text(row.metrics.requests.formatted(.number.locale(Locale(identifier: "en_US"))))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 56, alignment: .trailing)

            Text(compactDollar)
                .font(FieldMeterFont.tableRowBold)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 2.5)
        .background(hovering ? FieldMeterColor.rowHover : Color.clear)
        .onHover { hovering = $0 }
    }
}
