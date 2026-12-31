import AppKit
import SnorlaxKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject private var pricingRebuild: PricingRebuildModel
    var referenceNow: Date?
    @State private var confirmingRebuild = false
    @Namespace private var windowTabNamespace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(model: MenuModel, referenceNow: Date? = nil) {
        self.model = model
        self.pricingRebuild = model.pricingRebuild
        self.referenceNow = referenceNow
    }

    private var currentDeck: TelemetryDeck? {
        model.popoverDeck(referenceNow: referenceNow)
    }

    var body: some View {
        let deck = currentDeck

        VStack(alignment: .leading, spacing: 0) {
            topbar(deck)
            VStack(alignment: .leading, spacing: 10) {
                OperationalBannersView(model: model, pricingRebuild: pricingRebuild, compact: true)

                if let deck {
                    deckContent(deck)
                } else if model.loadError == nil {
                    emptyPlate
                }

                if let failureLine = deck?.decodeFailuresLine {
                    Text(failureLine)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }

                bottomBar
            }
            .padding(FieldMeterGrid.popoverOuterPadding)
        }
        .frame(width: 448)
        .background {
            if referenceNow == nil {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    FieldMeterColor.chassisBg.opacity(0.76)
                }
                .ignoresSafeArea()
            } else {
                FieldMeterColor.chassisBg
            }
        }
        .modifier(OffscreenPopoverFrame(enabled: referenceNow != nil))
        .modifier(LiveAppearanceModifier(enabled: referenceNow == nil, colorScheme: model.resolvedColorScheme))
        .pricingRebuildAlert(isPresented: $confirmingRebuild, model: model, pricingRebuild: pricingRebuild)
        .onAppear {
            if referenceNow == nil {
                AppWindowRouter.shared.registerOpenWindowHandler({ id in
                    openWindow(id: id)
                }, for: .popover)
                AppWindowRouter.shared.dismissPopoverHandler = {
                    dismiss()
                }
            }
            model.reloadSnapshot()
            model.loadDeviceName()
        }
        .onDisappear {
            if referenceNow == nil {
                AppWindowRouter.shared.unregisterOpenWindowHandler(for: .popover)
                AppWindowRouter.shared.dismissPopoverHandler = nil
            }
        }
    }

    // MARK: - Topbar

    private func topbar(_ deck: TelemetryDeck?) -> some View {
        GlassGroupContainer(spacing: 6) {
            HStack(spacing: 6) {
                FieldMeterBrandPill()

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
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .liquidGlassCapsule(prominent: false, interactive: false)
                    .help(deck.statusLine)
                }

                Spacer(minLength: 4)

                if let deck, deck.allDeviceOptions.count > 1 {
                    deviceFilterKeys(deck.allDeviceOptions)
                }
            }
        }
        .padding(.horizontal, FieldMeterGrid.popoverOuterPadding)
        .padding(.top, 10)
        .padding(.bottom, 1)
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
                verticalPadding: 2.5,
                fixedHeight: 28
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
                FieldMeterMenuCheckItem(title: "All (\(devices.count))", isSelected: model.deviceScope == .all) {
                    model.deviceScope = .all
                }
                Divider()
                ForEach(devices) { dev in
                    FieldMeterMenuCheckItem(title: dev.name, isSelected: model.deviceScope == .device(dev.deviceId)) {
                        model.deviceScope = .device(dev.deviceId)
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
            .padding(.horizontal, 10)
            .frame(height: 28)
            .fieldMeterCapSurface()
        }
    }

    private func compactPopoverDeviceLabel(_ name: String) -> String {
        TelemetryDeckBuilder.shortDeviceLabel(name, maxLength: 10)
    }

    // MARK: - Empty State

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
        .padding(FieldMeterGrid.cardInset)
        .fieldMeterPlate()
    }

    // MARK: - Main Content

    @ViewBuilder
    private func deckContent(_ deck: TelemetryDeck) -> some View {
        primaryReadoutPlate(deck)

        if !deck.quotaDials.isEmpty {
            PopoverQuotasPlate(dials: deck.quotaDials)
        }

        agentsModule(deck)
    }

    private func primaryReadoutPlate(_ deck: TelemetryDeck) -> some View {
        let activeMetrics = deck.popoverWindows.first { $0.key == model.popoverWindow }?.metrics
            ?? deck.popoverWindows.first?.metrics
            ?? deck.metrics

        return VStack(spacing: 0) {
            // 3-column clickable window strip
            HStack(spacing: 0) {
                ForEach(Array(deck.popoverWindows.enumerated()), id: \.element.id) { index, row in
                    PopoverWindowCell(
                        row: row,
                        allWindows: deck.popoverWindows,
                        isSelected: model.popoverWindow == row.key,
                        showDivider: index < deck.popoverWindows.count - 1,
                        referenceNow: referenceNow,
                        namespace: windowTabNamespace
                    ) {
                        withAnimation(FieldMeterMotion.glassSlide(reduceMotion: reduceMotion)) {
                            model.popoverWindow = row.key
                        }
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
                .padding(EdgeInsets(top: 9, leading: FieldMeterGrid.cardInset, bottom: 8, trailing: FieldMeterGrid.cardInset))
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
                    sub: "\(UsageFormat.shortTokensCompact(activeMetrics.cacheReadTokens)) rd",
                    showDivider: true
                )
                microCell(
                    label: "Eff / 1M",
                    value: activeMetrics.costPerMillionText,
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.cacheWriteTokens > 0
                        ? "\(UsageFormat.shortTokensCompact(activeMetrics.cacheWriteTokens)) wr"
                        : "miss \(String(format: "%.1f%%", activeMetrics.cacheMissPercent))",
                    showDivider: true
                )
                microCell(
                    label: "Output",
                    value: UsageFormat.shortTokensCompact(activeMetrics.outputTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.tokensPerSecond.map { "\(UsageFormat.compactTokensPerSecond($0)) t/s" } ?? "untimed",
                    showDivider: true
                )
                microCell(
                    label: "Avg/req",
                    value: activeMetrics.avgCostPerRequestText,
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: activeMetrics.unpricedRequests > 0
                        ? "\(activeMetrics.unpricedRequests) unp"
                        : "priced",
                    showDivider: false
                )
            }
            .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: activeMetrics)
        }
        .fieldMeterPlate()
        .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: model.deviceScope)
    }

    private func microCell(label: String, value: String, valueColor: Color, sub: String, showDivider: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.popoverMicroValue)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .rollingNumericText()
                .lineLimit(1)
            Text(sub)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .rollingNumericText()
                .lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 8, leading: FieldMeterGrid.cardInset, bottom: 8, trailing: showDivider ? 8 : FieldMeterGrid.cardInset))
        .overlay(alignment: .trailing) {
            if showDivider {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(width: 1)
            }
        }
    }

    private func agentsModule(_ deck: TelemetryDeck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Agents · \(model.popoverWindow.title)")
                    .font(FieldMeterFont.sectionHeader)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                Text("Tok")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 52, alignment: .trailing)
                Text("USD")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 56, alignment: .trailing)
            }

            let rows = Array(deck.channels.prefix(4))
            if deck.isDeviceBreakdownUnavailable {
                Text("Per-device agent breakdown is unavailable in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            } else if rows.isEmpty {
                Text(model.popoverWindow == .today ? "No agent usage today" : "No agent usage in \(model.popoverWindow.title.lowercased())")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    VStack(spacing: 5) {
                        HStack(spacing: 8) {
                            Text(row.displayName)
                                .font(FieldMeterFont.tableRowBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .lineLimit(1)
                                .frame(width: 112, alignment: .leading)
                            VUMeterBar(ratio: row.peakRatio, segments: 10, height: 7, spacing: 2.5)
                            Text(UsageFormat.shortTokens(row.metrics.tokens))
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .monospacedDigit()
                                .rollingNumericText()
                                .frame(width: 52, alignment: .trailing)
                                .lineLimit(1)
                            Text(UsageFormat.compactDollar(row.metrics, abbreviateThousands: true))
                                .font(FieldMeterFont.tableRowBold)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .monospacedDigit()
                                .rollingNumericText()
                                .frame(width: 56, alignment: .trailing)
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
        .fieldMeterModule(padding: EdgeInsets(top: 9, leading: FieldMeterGrid.cardInset, bottom: 9, trailing: FieldMeterGrid.cardInset))
        .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: model.popoverWindow)
        .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: model.deviceScope)
        .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: deck.channels)
    }

    // MARK: - Bottom Keycap Bar

    private var bottomBar: some View {
        let showRebuild = model.pricingNotice != nil || pricingRebuild.running
        let ratios: [CGFloat] = showRebuild
            ? [1.42, 0.88, 1.02, 0.98, 0.65]
            : [1.55, 1.0, 1.0, 0.72]
        return GlassGroupContainer(spacing: 6) {
            ProportionalHStack(ratios: ratios, spacing: 6) {
                Button {
                    AppWindowRouter.shared.openConsole(using: openWindow, dismissPopover: { dismiss() })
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
                .keyboardShortcut("r", modifiers: .command)
                .help("Sync now (⌘R)")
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
                    AppWindowRouter.shared.openSettings(using: openWindow, dismissPopover: { dismiss() })
                } label: {
                    Text("Settings")
                        .lineLimit(1)
                }
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 6, verticalPadding: 6, expands: true))
                .keyboardShortcut(",", modifiers: .command)
                .help("Open settings (⌘,)")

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
    }
}

private struct PopoverWindowCell: View {
    let row: ReferenceWindowRow
    let allWindows: [ReferenceWindowRow]
    let isSelected: Bool
    let showDivider: Bool
    let referenceNow: Date?
    let namespace: Namespace.ID
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let readoutAnimation = referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil
        let showHover = !isSelected && isHovered
        let subText: String = {
            switch row.key {
            case .today:
                return "\(UsageFormat.groupedInt(row.metrics.requests)) req"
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

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(row.key.title)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(showHover ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(UsageFormat.compactDollar(row.metrics))
                        .font(FieldMeterFont.tableRowBold)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .monospacedDigit()
                        .rollingNumericText()
                        .animation(readoutAnimation, value: allWindows)
                        .lineLimit(1)
                }
                Text(UsageFormat.shortTokens(row.metrics.tokens))
                    .font(FieldMeterFont.windowTotal)
                    .tracking(-0.6)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .monospacedDigit()
                    .rollingNumericText()
                    .animation(readoutAnimation, value: allWindows)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subText)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(showHover ? FieldMeterColor.inkSecondary : FieldMeterColor.inkMuted)
                    .monospacedDigit()
                    .rollingNumericText()
                    .animation(readoutAnimation, value: allWindows)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 8, leading: FieldMeterGrid.cardInset, bottom: 8, trailing: FieldMeterGrid.cardInset))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    FieldMeterGradient.plateActive(for: colorScheme)
                        .matchedGeometryEffect(id: "popoverWindowBg", in: namespace)
                } else if showHover {
                    FieldMeterColor.rowHover
                } else {
                    Color.clear
                }
            }
            .overlay(alignment: .top) {
                if isSelected {
                    Rectangle()
                        .fill(FieldMeterColor.accentSignal)
                        .frame(height: 2)
                        .matchedGeometryEffect(id: "popoverWindowBar", in: namespace)
                }
            }
            .overlay(alignment: .trailing) {
                if showDivider {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(width: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(FieldMeterMotion.hover(reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .onDisappear {
            isHovered = false
        }
    }
}

private struct OffscreenPopoverFrame: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(FieldMeterColor.chassisBorder, lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            content
        }
    }
}
