import AppKit
import SnorlaxKit
import SwiftUI

struct ConsoleView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject private var pricingRebuild: PricingRebuildModel
    var referenceNow: Date?
    @State private var confirmingRebuild = false
    @State private var usesOuterScroll = false
    @State private var layoutBox = ConsoleLayoutBox()
    @State private var legacyScrollerWidth: CGFloat = ScrollerMetrics.legacyWidth()
    @State private var windowBox = ConsoleWindowBox()
    @State private var visibilityRevision: UInt64 = 0
    @FocusState private var patchbaySearchFocused: Bool
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(model: MenuModel, referenceNow: Date? = nil) {
        self.model = model
        self.pricingRebuild = model.pricingRebuild
        self.referenceNow = referenceNow
    }

    var body: some View {
        let deckEntry = model.consoleDeckEntry(referenceNow: referenceNow)
        let deck = deckEntry?.deck

        GeometryReader { rootGeo in
            let bodyHeight = max(0, rootGeo.size.height - 40)
            VStack(spacing: 0) {
                topbar(deck, topbarWidth: rootGeo.size.width)

                Group {
                    if usesOuterScroll && deck != nil {
                        ScrollView(.vertical, showsIndicators: true) {
                            consoleBody(
                                deckEntry,
                                bodyWidth: max(0, rootGeo.size.width - legacyScrollerWidth),
                                bodyHeight: bodyHeight,
                                minRow3Height: 320,
                                expandsRow3: false
                            )
                        }
                    } else {
                        consoleBody(deckEntry, bodyWidth: rootGeo.size.width, bodyHeight: bodyHeight, minRow3Height: 200, expandsRow3: true)
                    }
                }
                .frame(width: rootGeo.size.width, height: bodyHeight, alignment: .top)
            }
            .frame(width: rootGeo.size.width, height: rootGeo.size.height, alignment: .top)
            .onAppear {
                updateOuterScroll(availableHeight: bodyHeight, hasDeck: deck != nil)
            }
            .onChange(of: bodyHeight) { _, height in
                updateOuterScroll(availableHeight: height, hasDeck: deck != nil)
            }
            .onChange(of: deck != nil) { _, hasDeck in
                updateOuterScroll(availableHeight: bodyHeight, hasDeck: hasDeck)
            }
        }
        .hiddenTitlebarWindowChrome(
            toolbarId: "snorlax-console",
            colorScheme: model.resolvedColorScheme,
            isLive: referenceNow == nil,
            onWindowChange: { window in
                if windowBox.window !== window {
                    windowBox.window = window
                    windowBox.wasVisible = window.occlusionState.contains(.visible)
                }
                if referenceNow == nil {
                    AppWindowRouter.shared.consoleWindow = window
                }
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard let window = note.object as? NSWindow, window === windowBox.window else { return }
            let isVisible = window.occlusionState.contains(.visible)
            if isVisible && !windowBox.wasVisible {
                visibilityRevision &+= 1
            }
            windowBox.wasVisible = isVisible
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
            let next = ScrollerMetrics.legacyWidth()
            if abs(next - legacyScrollerWidth) > 0.5 {
                legacyScrollerWidth = next
            }
        }
        .pricingRebuildAlert(isPresented: $confirmingRebuild, model: model, pricingRebuild: pricingRebuild)
        .onAppear {
            if referenceNow == nil {
                AppWindowRouter.shared.registerOpenWindowHandler({ id in
                    openWindow(id: id)
                }, for: .console)
            }
            model.reloadSnapshot()
            model.loadDeviceName()
        }
        .onDisappear {
            if referenceNow == nil {
                AppWindowRouter.shared.unregisterOpenWindowHandler(for: .console)
            }
        }
    }

    private func updateOuterScroll(availableHeight: CGFloat, hasDeck: Bool) {
        guard availableHeight > 0 else { return }
        guard hasDeck else {
            if usesOuterScroll { usesOuterScroll = false }
            return
        }
        if availableHeight < layoutBox.upperContentHeight + 238 {
            if !usesOuterScroll { usesOuterScroll = true }
        } else if availableHeight > layoutBox.upperContentHeight + 258 {
            if usesOuterScroll { usesOuterScroll = false }
        }
    }

    private func consoleBody(_ deckEntry: (key: MenuModel.DeckCacheKey, deck: TelemetryDeck)?, bodyWidth: CGFloat, bodyHeight: CGFloat, minRow3Height: CGFloat, expandsRow3: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let deckEntry {
                let deck = deckEntry.deck
                let baseCell: CGFloat = deck.quotaDials.isEmpty ? 17.5 : 13.5
                let maxHeatmapCellHeight = (baseCell + max(0, bodyHeight - 776) * 0.075).rounded()
                VStack(alignment: .leading, spacing: 8) {
                    OperationalBannersView(model: model, pricingRebuild: pricingRebuild, compact: false)
                        .fixedSize(horizontal: false, vertical: true)
                    ConsoleRow1View(
                        deckKey: deckEntry.key,
                        deck: deck,
                        onClearSolo: { model.soloAgent = nil }
                    )
                    .equatable()
                    .fixedSize(horizontal: false, vertical: true)
                    ConsoleRow2View(
                        deckKey: deckEntry.key,
                        deck: deck,
                        maxHeatmapCellHeight: maxHeatmapCellHeight
                    )
                    .equatable()
                    .fixedSize(horizontal: false, vertical: true)
                    if !deck.quotaDials.isEmpty {
                        ConsoleQuotasBank(dials: deck.quotaDials, availableWidth: max(0, bodyWidth - FieldMeterGrid.consoleOuterPadding * 2))
                            .equatable()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: ConsoleUpperHeightKey.self, value: geo.size.height)
                    }
                )
                .onPreferenceChange(ConsoleUpperHeightKey.self) { height in
                    guard height > 0 else { return }
                    layoutBox.upperContentHeight = height
                    updateOuterScroll(availableHeight: bodyHeight, hasDeck: true)
                }

                row3(deckEntry, bodyWidth: bodyWidth)
                    // Why: keep outer-scroll height stable when filtering Patchbay.
                    .frame(
                        maxWidth: .infinity,
                        minHeight: minRow3Height,
                        maxHeight: expandsRow3 ? .infinity : minRow3Height,
                        alignment: .top
                    )
            } else {
                OperationalBannersView(model: model, pricingRebuild: pricingRebuild, compact: false)
                    .fixedSize(horizontal: false, vertical: true)
                if model.loadError == nil {
                    emptyState
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(FieldMeterGrid.consoleOuterPadding)
        .frame(maxWidth: .infinity, maxHeight: expandsRow3 ? .infinity : nil, alignment: .top)
    }

    // MARK: - Topbar

    private func topbar(_ deck: TelemetryDeck?, topbarWidth: CGFloat) -> some View {
        GlassGroupContainer(spacing: 8) {
            HStack(spacing: 8) {
                FieldMeterBrandPill()

                // Range keys: Today | 7D | 30D | 180D
                FieldMeterKeyGroup(
                    items: TelemetryWindowKey.allCases.map {
                        FieldMeterKeyGroupItem(
                            value: $0,
                            label: $0 == .today ? "Today" : $0.shortLabel
                        )
                    },
                    selection: $model.consoleWindow,
                    horizontalPadding: 8,
                    verticalPadding: 3,
                    fixedHeight: 28
                )

                // Device keys: inline when space allows, overflow Menu on narrow widths / many devices
                if let deck, deck.allDeviceOptions.count > 1 {
                    deviceFilterControl(deck, topbarWidth: topbarWidth)
                }

                Spacer(minLength: 8)

                if let deck {
                    let unpCount = deck.metrics.unpricedRequests
                    let label = unpCount > 0
                        ? "Unpriced (\(UsageFormat.shortTokens(unpCount)))"
                        : "Unpriced"
                    FieldMeterToggleCap(
                        label: label,
                        isActive: model.unpricedOnly,
                        fixedHeight: 28,
                        horizontalPadding: 11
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
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 12, verticalPadding: 6, expands: false))
                .frame(height: 28)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.refreshing || pricingRebuild.running)

                if model.pricingNotice != nil || pricingRebuild.running {
                    Button {
                        confirmingRebuild = true
                    } label: {
                        Text(pricingRebuild.running ? "Rebuilding…" : "Rebuild")
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 12, verticalPadding: 6, expands: false))
                    .frame(height: 28)
                    .disabled(pricingRebuild.running || model.refreshing)
                }

                Button {
                    AppWindowRouter.shared.openSettings(using: openWindow)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Settings")
                    }
                }
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 11, verticalPadding: 6, expands: false))
                .frame(height: 28)
                .keyboardShortcut(",", modifiers: .command)
                .help("Open settings (⌘,)")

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
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .liquidGlassCapsule(prominent: false, interactive: false)
                    .help(deck.statusLine)
                }
            }
        }
        .padding(.leading, 78)
        .padding(.trailing, FieldMeterGrid.consoleOuterPadding)
        .frame(height: 40)
        .background(WindowDragHandle())
    }

    private func estimatedMonoWidth(_ text: String, fontSize: CGFloat = 11) -> CGFloat {
        var units: CGFloat = 0
        for scalar in text.unicodeScalars {
            units += scalar.isASCII ? 0.63 : 1.1
        }
        return units * fontSize
    }

    private func deviceChipBudget(_ deck: TelemetryDeck, topbarWidth: CGFloat) -> CGFloat {
        let chrome: CGFloat = 78 + FieldMeterGrid.consoleOuterPadding
        let brand: CGFloat = 104
        let rangeKeys: CGFloat = 180
        let unpCount = deck.metrics.unpricedRequests
        let unpLabel = unpCount > 0 ? "Unpriced (\(UsageFormat.shortTokens(unpCount)))" : "Unpriced"
        let syncLabel = model.refreshing ? "Syncing…" : "Sync"
        let rebuildWidth: CGFloat = (model.pricingNotice != nil || pricingRebuild.running)
            ? (estimatedMonoWidth(pricingRebuild.running ? "Rebuilding…" : "Rebuild") + 26 + 8)
            : 0
        let settingsWidth: CGFloat = estimatedMonoWidth("Settings") + 15 + 24 + 8
        let versionWidth: CGFloat = estimatedMonoWidth(versionStamp(deck)) + 34
        let rightControls = (estimatedMonoWidth(unpLabel) + 24)
            + 8
            + (estimatedMonoWidth(syncLabel) + 26)
            + rebuildWidth
            + settingsWidth
            + 8
            + versionWidth
        let spacingSafety: CGFloat = 8 + 8 + 8 + 12 + 16
        return max(0, topbarWidth - chrome - brand - rangeKeys - rightControls - spacingSafety)
    }

    private func inlineDeviceCount(_ devices: [DeviceRow], budget: CGFloat) -> Int {
        let allChipWidth = estimatedMonoWidth("All (\(devices.count))") + 18 + 6
        var best = 0
        for count in 1...devices.count {
            var width = allChipWidth
            for dev in devices.prefix(count) {
                width += estimatedMonoWidth(dev.consoleShortLabel) + 18 + 2
            }
            if count < devices.count {
                let overflow = devices.dropFirst(count)
                let activeOverflowWidth: CGFloat
                if case let .device(id) = model.deviceScope,
                   let dev = overflow.first(where: { $0.deviceId == id }) {
                    activeOverflowWidth = estimatedMonoWidth(dev.shortLabel) + 20 + 6
                } else {
                    activeOverflowWidth = estimatedMonoWidth("+\(overflow.count)") + 20 + 6
                }
                width += 4 + activeOverflowWidth
            }
            if width <= budget {
                best = count
            } else {
                break
            }
        }
        return best
    }

    @ViewBuilder
    private func deviceFilterControl(_ deck: TelemetryDeck, topbarWidth: CGFloat) -> some View {
        let devices = deck.allDeviceOptions
        let maxInline = inlineDeviceCount(devices, budget: deviceChipBudget(deck, topbarWidth: topbarWidth))
        if maxInline == 0 {
            let activeLabel: String = {
                if case let .device(id) = model.deviceScope,
                   let dev = devices.first(where: { $0.deviceId == id }) {
                    return dev.consoleShortLabel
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
        } else {
            let inline = Array(devices.prefix(maxInline))
            let overflow = Array(devices.dropFirst(maxInline))
            let isOverflowActive: Bool = {
                guard case let .device(id) = model.deviceScope else { return false }
                return overflow.contains { $0.deviceId == id }
            }()
            let items = [FieldMeterKeyGroupItem(value: DeviceScope.all, label: "All (\(devices.count))")] +
                inline.map {
                    FieldMeterKeyGroupItem(value: DeviceScope.device($0.deviceId), label: $0.consoleShortLabel)
                }
            HStack(spacing: 4) {
                FieldMeterKeyGroup(
                    items: items,
                    selection: $model.deviceScope,
                    horizontalPadding: 8,
                    verticalPadding: 3,
                    fixedHeight: 28
                )
                if !overflow.isEmpty {
                    let overflowTitle: String = {
                        if case let .device(id) = model.deviceScope,
                           let dev = overflow.first(where: { $0.deviceId == id }) {
                            return dev.shortLabel
                        }
                        return "+\(overflow.count)"
                    }()
                    Menu {
                        ForEach(overflow) { dev in
                            FieldMeterMenuCheckItem(title: dev.name, isSelected: model.deviceScope == .device(dev.deviceId)) {
                                model.deviceScope = .device(dev.deviceId)
                            }
                        }
                    } label: {
                        Text(overflowTitle)
                            .font(FieldMeterFont.stampBold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .menuStyle(.borderlessButton)
                    .tint(isOverflowActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
                    .foregroundStyle(isOverflowActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .fieldMeterCapSurface(isActive: isOverflowActive)
                }
            }
        }
    }

    private func versionStamp(_ deck: TelemetryDeck) -> String {
        if let version = model.collectorVersion, !version.isEmpty {
            return "\(deck.syncBadgeText) · v\(version)"
        }
        return deck.syncBadgeText
    }

    // MARK: - Empty State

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

    // MARK: - Row 3: Left Rack (416pt) | 9-column Model Patchbay

    private func row3(_ deckEntry: (key: MenuModel.DeckCacheKey, deck: TelemetryDeck), bodyWidth: CGFloat) -> some View {
        let deck = deckEntry.deck
        return HStack(alignment: .top, spacing: 10) {
            ConsoleLeftRackView(
                deckKey: deckEntry.key,
                deck: deck,
                soloAgent: model.soloAgent,
                legacyScrollerWidth: legacyScrollerWidth,
                colorScheme: colorScheme,
                onToggleSolo: { model.toggleSoloAgent($0) }
            )
            .equatable()
            .frame(width: 416)
            .frame(maxHeight: .infinity)

            let patchbayWidth = max(0, bodyWidth - FieldMeterGrid.consoleOuterPadding * 2 - 416 - 10 - (FieldMeterGrid.cardInset + 3))
            patchbayModule(deckEntry, containerWidth: patchbayWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func patchbayModule(_ deckEntry: (key: MenuModel.DeckCacheKey, deck: TelemetryDeck), containerWidth: CGFloat) -> some View {
        let deck = deckEntry.deck
        let showAgentMenu = deck.showsPatchbayAgentFilter
        let effectiveFilter = PatchbayFilter(
            query: model.patchbayFilter.query,
            facet: model.patchbayFilter.facet,
            agentId: showAgentMenu ? model.patchbayFilter.agentId : nil
        )
        let filtered = deck.filterPatchbay(effectiveFilter)
        let total = filtered.summary
        let isFiltered = effectiveFilter.isActive
        let scrollbarWidth: CGFloat = deck.models.isEmpty ? 0 : legacyScrollerWidth
        let trailingInset: CGFloat = 8 + scrollbarWidth
        let rowWidth = max(0, containerWidth - trailingInset)
        let contentWidth = max(480, rowWidth)
        let quantizedContentWidth = max(480, (contentWidth / 16).rounded(.down) * 16)
        let columns = PatchbayColumnLayout(availableWidth: quantizedContentWidth)
        let searchWidth = min(184, max(132, (containerWidth - 450).rounded()))
        let headerTitle = isFiltered
            ? "Model patchbay · \(filtered.rows.count)/\(deck.models.count)"
            : "Model patchbay · \(deck.models.count) model\(deck.models.count == 1 ? "" : "s")"
        let shareFooterText: String = {
            if filtered.rows.isEmpty { return "0%" }
            if isFiltered && filtered.sharePercent < 99.95 {
                return String(format: "%.1f%%", filtered.sharePercent)
            }
            return "100%"
        }()
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
                Text(headerTitle)
                    .font(FieldMeterFont.sectionHeader)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                    .monospacedDigit()
                    .rollingNumericText(value: Double(filtered.rows.count))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 6)

                if showAgentMenu {
                    patchbayAgentMenu(deck.channels)
                }

                FieldMeterKeyGroup(
                    items: PatchbayFacet.allCases.map {
                        FieldMeterKeyGroupItem(value: $0, label: $0.label)
                    },
                    selection: $model.patchbayFilter.facet,
                    horizontalPadding: 8,
                    verticalPadding: 0,
                    fixedHeight: 24
                )

                FieldMeterInputWell(isFocused: patchbaySearchFocused, height: 24, isCapsule: true) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        TextField("Filter… ⌘F", text: $model.patchbayFilter.query)
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .focused($patchbaySearchFocused)
                            .onKeyPress(.escape) {
                                if !model.patchbayFilter.query.isEmpty {
                                    model.patchbayFilter.query = ""
                                    return .handled
                                }
                                patchbaySearchFocused = false
                                return .handled
                            }
                            .onExitCommand {
                                if !model.patchbayFilter.query.isEmpty {
                                    model.patchbayFilter.query = ""
                                } else {
                                    patchbaySearchFocused = false
                                }
                            }
                        if !model.patchbayFilter.query.isEmpty {
                            PatchbayClearQueryButton {
                                model.patchbayFilter.query = ""
                            }
                        }
                    }
                }
                .frame(width: searchWidth)
            }
            .frame(height: 26)
            .background {
                Button("") {
                    patchbaySearchFocused = true
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .padding(.trailing, trailingInset)
            .padding(.bottom, 3)

            // Pinned table header
            HStack(spacing: columns.spacing) {
                sortHeader("Model", .model, alignment: .leading, width: columns.modelWidth)
                sortHeader("Agent", .agent, alignment: .leading, width: columns.agentWidth)
                Spacer(minLength: 4)
                sortHeader("Share", .share, alignment: .trailing, width: columns.shareWidth)
                sortHeader("In", .input, alignment: .trailing, width: columns.inputWidth)
                sortHeader("Hit%", .cacheHit, alignment: .trailing, width: columns.hitWidth)
                sortHeader("Out", .output, alignment: .trailing, width: columns.outputWidth)
                sortHeader("T/s", .tps, alignment: .trailing, width: columns.tpsWidth)
                    .help("Weighted output tokens per second across timed requests")
                sortHeader("Req", .requests, alignment: .trailing, width: columns.reqWidth)
                sortHeader("USD", .cost, alignment: .trailing, width: columns.usdWidth)
            }
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.strongDivider)
                    .frame(height: 1)
            }
            .padding(.trailing, trailingInset)

            Group {
                if deck.isDeviceBreakdownUnavailable {
                    Text("Per-device breakdown is unavailable in this snapshot.")
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .padding(.vertical, 12)
                        .padding(.trailing, trailingInset)
                    Spacer(minLength: 0)
                } else if filtered.rows.isEmpty {
                    HStack(spacing: 10) {
                        Text(isFiltered ? "No models match the patchbay filter." : "No models match the active filters.")
                            .font(FieldMeterFont.tableRow)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        if isFiltered {
                            Button("Reset") {
                                model.resetPatchbayFilter()
                            }
                            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 8, verticalPadding: 3, expands: false))
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.trailing, trailingInset)
                    Spacer(minLength: 0)
                } else {
                    PatchbayTableRowsView(
                        deckKey: deckEntry.key,
                        filter: effectiveFilter,
                        rows: filtered.rows,
                        columns: columns,
                        rowWidth: rowWidth,
                        colorScheme: colorScheme,
                        visibilityRevision: visibilityRevision
                    )
                    .equatable()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            // Why: parent withAnimation tab transitions must not animate Patchbay row/empty swaps or scroll offsets.
            .transaction { $0.animation = nil }

            // Pinned footer: Total / weighted (or Filtered / weighted)
            HStack(spacing: columns.spacing) {
                Text(isFiltered ? "Filtered / weighted" : "Total / weighted")
                    .frame(width: columns.modelWidth, alignment: .leading)
                Text("")
                    .frame(width: columns.agentWidth, alignment: .leading)
                Spacer(minLength: 4)
                Text(shareFooterText)
                    .rollingNumericText()
                    .frame(width: columns.shareWidth, alignment: .trailing)
                Text(UsageFormat.shortTokens(total.inputTokens))
                    .rollingNumericText()
                    .frame(width: columns.inputWidth, alignment: .trailing)
                Text(total.inputTokens > 0 ? String(format: "%.1f%%", total.cacheHitPercent) : "—")
                    .rollingNumericText()
                    .foregroundStyle(total.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkPrimary)
                    .frame(width: columns.hitWidth, alignment: .trailing)
                Text(UsageFormat.shortTokens(total.outputTokens))
                    .rollingNumericText()
                    .frame(width: columns.outputWidth, alignment: .trailing)
                Text(UsageFormat.compactTokensPerSecond(total.tokensPerSecond))
                    .rollingNumericText()
                    .foregroundStyle(total.tokensPerSecond != nil ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                    .frame(width: columns.tpsWidth, alignment: .trailing)
                Text(UsageFormat.groupedInt(total.requests))
                    .rollingNumericText()
                    .frame(width: columns.reqWidth, alignment: .trailing)
                Text(UsageFormat.compactDollar(total))
                    .rollingNumericText()
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .frame(width: columns.usdWidth, alignment: .trailing)
            }
            .animation(referenceNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: total)
            .font(FieldMeterFont.tableRowBold)
            .foregroundStyle(FieldMeterColor.inkPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.top, 4)
            .padding(.bottom, 3)
            .background(FieldMeterColor.footerWash)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(FieldMeterColor.strongDivider)
                    .frame(height: 1)
            }
            .padding(.trailing, trailingInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .fieldMeterModule(padding: EdgeInsets(top: 6, leading: FieldMeterGrid.cardInset, bottom: 7, trailing: 3))
    }

    @ViewBuilder
    private func patchbayAgentMenu(_ channels: [ChannelRow]) -> some View {
        let activeId = model.patchbayFilter.agentId
        let isActive = activeId != nil
        let labelText = activeId.map { TelemetryDeckBuilder.agentDisplayName($0) } ?? "Agent"
        Menu {
            FieldMeterMenuCheckItem(title: "All agents", isSelected: activeId == nil) {
                model.patchbayFilter.agentId = nil
            }
            Divider()
            ForEach(channels) { channel in
                FieldMeterMenuCheckItem(title: channel.displayName, isSelected: activeId == channel.agentId) {
                    model.patchbayFilter.agentId = channel.agentId
                }
            }
        } label: {
            Text(labelText)
                .font(FieldMeterFont.stampBold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .menuStyle(.borderlessButton)
        .tint(isActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
        .foregroundStyle(isActive ? FieldMeterColor.inkOnAccent : FieldMeterColor.inkPrimary)
        .fixedSize()
        .padding(.horizontal, 9)
        .frame(height: 24)
        .fieldMeterCapSurface(isActive: isActive)
    }

    @ViewBuilder
    private func sortHeader(
        _ title: String,
        _ column: ModelSortColumn,
        alignment: Alignment,
        width: CGFloat?
    ) -> some View {
        let isSorted = model.sortColumn == column
        let indicator = isSorted ? (model.sortDirection == .ascending ? " ↑" : " ↓") : ""
        PatchbaySortHeaderButton(
            title: title + indicator,
            isSorted: isSorted,
            alignment: alignment,
            width: width
        ) {
            model.toggleSort(column)
        }
    }

}

private struct PatchbaySortHeaderButton: View {
    let title: String
    let isSorted: Bool
    let alignment: Alignment
    let width: CGFloat?
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fg = (isSorted || isHovered) ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted
        Button(action: action) {
            Text(title)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(fg)
                .lineLimit(1)
                .background {
                    if isHovered {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FieldMeterColor.controlHover)
                            .padding(.horizontal, -4)
                            .padding(.vertical, -1.5)
                    }
                }
                .frame(width: width, alignment: alignment)
                .frame(maxWidth: width == nil ? .infinity : nil, alignment: alignment)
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

private struct PatchbayClearQueryButton: View {
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(isHovered ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
        }
        .buttonStyle(.plain)
        .help("Clear filter")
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

private struct ConsoleClearSoloButton: View {
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button("Clear solo", action: action)
            .buttonStyle(.plain)
            .font(FieldMeterFont.stampBold)
            .foregroundStyle(isHovered ? FieldMeterColor.accentCostHover : FieldMeterColor.accentCost)
            .background {
                if isHovered {
                    Capsule()
                        .fill(FieldMeterColor.controlHover)
                        .padding(.horizontal, -5)
                        .padding(.vertical, -1.5)
                }
            }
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

private final class ConsoleLayoutBox {
    var upperContentHeight: CGFloat = 390
}

private final class ConsoleWindowBox {
    weak var window: NSWindow?
    var wasVisible = true
}

private struct ConsoleRow1View: View, Equatable {
    let deckKey: MenuModel.DeckCacheKey
    let deck: TelemetryDeck
    let onClearSolo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.deckKey == rhs.deckKey
    }

    var body: some View {
        ProportionalHStack(ratios: [1.24, 1.0], spacing: 10) {
            consumptionPlate
            efficiencyModule
        }
        .animation(deckKey.exactNow == nil ? FieldMeterMotion.readout(reduceMotion: reduceMotion) : nil, value: deckKey)
    }

    private var consumptionPlate: some View {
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
                                .foregroundStyle(FieldMeterColor.inkOnAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(FieldMeterColor.accentBadgeFill))
                        }
                        if deck.soloAgent != nil {
                            ConsoleClearSoloButton(action: onClearSolo)
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(UsageFormat.shortTokens(m.tokens))
                            .font(FieldMeterFont.consoleHeadline)
                            .tracking(-1.0)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .monospacedDigit()
                            .rollingNumericText(value: Double(m.tokens))
                            .lineLimit(1)
                        Text(m.costLabel)
                            .font(FieldMeterFont.consoleCost)
                            .foregroundStyle(FieldMeterColor.accentCost)
                            .monospacedDigit()
                            .rollingNumericText()
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        Text("\(UsageFormat.groupedInt(m.requests)) req · \(m.avgCostPerRequestText)/req")
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .monospacedDigit()
                            .rollingNumericText()
                        if m.unpricedRequests > 0 {
                            Text("· \(UsageFormat.groupedInt(m.unpricedRequests)) unp")
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(FieldMeterColor.accentCost)
                                .monospacedDigit()
                                .rollingNumericText()
                        }
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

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
                            Text(UsageFormat.compactDollar(row.metrics))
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
            .padding(EdgeInsets(top: 8, leading: FieldMeterGrid.cardInset, bottom: 8, trailing: FieldMeterGrid.cardInset))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            HStack(spacing: 0) {
                anatomyCell(
                    label: "Cache read",
                    value: UsageFormat.shortTokens(m.cacheReadTokens),
                    valueColor: FieldMeterColor.signalGood,
                    sub: "\(String(format: "%.1f%%", m.cacheHitPercent)) of in",
                    showDivider: true
                )
                anatomyCell(
                    label: "Cache write",
                    value: UsageFormat.shortTokens(m.cacheWriteTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: "\(String(format: "%.1f%%", m.cacheWritePercent)) of in",
                    showDivider: true
                )
                anatomyCell(
                    label: "Uncached in",
                    value: UsageFormat.shortTokens(m.uncachedInputTokens),
                    valueColor: FieldMeterColor.accentCost,
                    sub: "\(String(format: "%.1f%%", m.cacheMissPercent)) of in",
                    showDivider: true
                )
                anatomyCell(
                    label: "Output / rsn",
                    value: UsageFormat.shortTokens(m.outputTokens),
                    valueColor: FieldMeterColor.inkPrimary,
                    sub: m.reasoningTokens > 0
                        ? "\(UsageFormat.shortTokens(m.reasoningTokens)) rsn"
                        : "\(m.tokens > 0 ? String(format: "%.2f%%", Double(m.outputTokens) / Double(m.tokens) * 100.0) : "0%")",
                    showDivider: false
                )
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .fieldMeterPlate()
    }

    private func anatomyCell(label: String, value: String, valueColor: Color, sub: String, showDivider: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.microValue)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, FieldMeterGrid.cardInset)
        .padding(.vertical, 6)
        .overlay(alignment: .trailing) {
            if showDivider {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(width: 1)
            }
        }
    }

    private var efficiencyModule: some View {
        let m = deck.metrics
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                effCell(
                    label: "Cache hit",
                    value: m.inputTokens > 0 ? String(format: "%.1f%%", m.cacheHitPercent) : "—",
                    valueColor: m.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkPrimary,
                    sub: "Eff \(m.costPerMillionText)"
                )
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(FieldMeterColor.moduleDivider)
                        .frame(width: 1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Output speed")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(UsageFormat.compactTokensPerSecond(m.tokensPerSecond))
                            .font(FieldMeterFont.efficiencyValue)
                            .tracking(-0.6)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .monospacedDigit()
                            .rollingNumericText()
                        if m.tokensPerSecond != nil {
                            Text("t/s")
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                        }
                    }
                    Text(m.timedRequests > 0
                         ? "\(UsageFormat.groupedInt(m.timedRequests)) timed"
                         : "untimed")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .monospacedDigit()
                        .rollingNumericText()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FieldMeterGrid.cardInset)
                .padding(.vertical, 9)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(FieldMeterColor.moduleDivider)
                        .frame(width: 1)
                }
                .help("Weighted output tokens per second across timed requests")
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
                                .rollingNumericText(value: deck.peakSharePercent)
                            Text(String(format: "/%.0f%%", deck.offPeakSharePercent))
                                .font(FieldMeterFont.display(14, weight: .medium))
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .monospacedDigit()
                                .rollingNumericText(value: deck.offPeakSharePercent)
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
                .padding(.horizontal, FieldMeterGrid.cardInset)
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
                missPercent: m.cacheMissPercent
            )
            .padding(EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 9, trailing: FieldMeterGrid.cardInset))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .fieldMeterModule(padding: EdgeInsets())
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
                .rollingNumericText()
                .lineLimit(1)
            Text(sub)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .monospacedDigit()
                .rollingNumericText()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, FieldMeterGrid.cardInset)
        .padding(.vertical, 9)
    }
}

private struct ConsoleRow2View: View, Equatable {
    let deckKey: MenuModel.DeckCacheKey
    let deck: TelemetryDeck
    let maxHeatmapCellHeight: CGFloat

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.deckKey == rhs.deckKey && lhs.maxHeatmapCellHeight == rhs.maxHeatmapCellHeight
    }

    var body: some View {
        ProportionalHStack(ratios: [1.04, 1.12], spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                ConsoleDailyTrendSection(bars: deck.recent30dBars)
                    .frame(maxHeight: .infinity, alignment: .top)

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
            .fieldMeterWell(padding: EdgeInsets(top: 8, leading: FieldMeterGrid.cardInset, bottom: 6, trailing: FieldMeterGrid.cardInset))

            if let telemetryHeatmap = deck.telemetryHeatmap {
                UsageHeatmapView(telemetry: telemetryHeatmap, maxCellHeight: maxHeatmapCellHeight)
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
}

private struct ConsoleLeftRackView: View, Equatable {
    let deckKey: MenuModel.DeckCacheKey
    let deck: TelemetryDeck
    let soloAgent: String?
    let legacyScrollerWidth: CGFloat
    // Why: passed explicitly and included in `==` so `.equatable()` redraws the inline `Canvas` on theme switches.
    let colorScheme: ColorScheme
    let onToggleSolo: (String) -> Void
    @State private var channelsOverflows = false
    @State private var devicesOverflows = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.deckKey == rhs.deckKey
            && lhs.soloAgent == rhs.soloAgent
            && lhs.legacyScrollerWidth == rhs.legacyScrollerWidth
            && lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        VStack(spacing: 8) {
            channelsModule
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            devicesModule
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var channelsModule: some View {
        let scrollbarWidth: CGFloat = (deck.isDeviceBreakdownUnavailable || deck.channels.isEmpty || !channelsOverflows)
            ? 0
            : legacyScrollerWidth
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                Text("Channels (\(deck.channels.count) agent\(deck.channels.count == 1 ? "" : "s"))")
                    .font(FieldMeterFont.sectionHeader)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                Text("Share")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 38, alignment: .trailing)
                Text("Tok")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 48, alignment: .trailing)
                Text("USD")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 58, alignment: .trailing)
                Color.clear
                    .frame(width: 40, height: 1)
            }
            .frame(height: 22)
            .padding(.trailing, 4 + scrollbarWidth)
            .padding(.bottom, 1)

            if deck.isDeviceBreakdownUnavailable {
                Text("Per-device breakdown is unavailable in this snapshot.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 4)
                Spacer(minLength: 0)
            } else if deck.channels.isEmpty {
                Text("No active channels in this window.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 4)
                Spacer(minLength: 0)
            } else {
                LegacyOverflowScrollView(
                    tracksOverflow: legacyScrollerWidth > 0,
                    onOverflowChange: { overflows in
                        if channelsOverflows != overflows {
                            channelsOverflows = overflows
                        }
                    }
                ) {
                    // Why: `VStack` avoids macOS 27 `AppKitWindow` blanking `LazyVStack` rows after theme switches or order-out.
                    VStack(spacing: 3) {
                        ForEach(Array(deck.channels.enumerated()), id: \.element.id) { index, row in
                            let isSolo = soloAgent == row.agentId
                            VStack(spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(row.displayName)
                                        .font(FieldMeterFont.tableRowBold)
                                        .foregroundStyle(FieldMeterColor.inkPrimary)
                                        .lineLimit(1)
                                        .frame(width: 96, alignment: .leading)
                                    VUMeterBar(ratio: row.peakRatio, segments: 10, height: 8, spacing: 2)
                                    Text(String(format: "%.0f%%", row.sharePercent))
                                        .font(FieldMeterFont.tableRow)
                                        .foregroundStyle(FieldMeterColor.inkMuted)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .frame(width: 38, alignment: .trailing)
                                    Text(UsageFormat.shortTokens(row.metrics.tokens))
                                        .font(FieldMeterFont.tableRow)
                                        .foregroundStyle(FieldMeterColor.inkPrimary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .frame(width: 48, alignment: .trailing)
                                    Text(UsageFormat.compactDollar(row.metrics))
                                        .font(FieldMeterFont.tableRowBold)
                                        .foregroundStyle(FieldMeterColor.inkPrimary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .frame(width: 58, alignment: .trailing)
                                    FieldMeterToggleCap(
                                        label: "Solo",
                                        isActive: isSolo,
                                        fixedWidth: 40,
                                        verticalPadding: 1.5
                                    ) {
                                        onToggleSolo(row.agentId)
                                    }
                                }
                                if index < deck.channels.count - 1 {
                                    DashedRule()
                                }
                            }
                        }
                    }
                    .padding(.trailing, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .fieldMeterModule(padding: EdgeInsets(top: 6, leading: FieldMeterGrid.cardInset, bottom: 6, trailing: 7))
    }

    private var devicesModule: some View {
        let usesScroll = deck.devices.count > 4
        let scrollbarWidth: CGFloat = (usesScroll && devicesOverflows) ? legacyScrollerWidth : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Synced devices (\(deck.devices.count))")
                    .font(FieldMeterFont.sectionHeader)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                Text("Tok")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 46, alignment: .trailing)
                Text("USD")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .frame(width: 56, alignment: .trailing)
            }
            .padding(.trailing, usesScroll ? (4 + scrollbarWidth) : 0)
            .padding(.bottom, 1)

            if deck.devices.isEmpty {
                Text("No devices reported.")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.vertical, 4)
            } else {
                // Why: `VStack` avoids macOS 27 `AppKitWindow` blanking `LazyVStack` rows after theme switches or order-out.
                let deviceRowsContent = VStack(spacing: 3) {
                    ForEach(Array(deck.devices.enumerated()), id: \.element.id) { index, dev in
                        VStack(spacing: 3) {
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
                                .frame(width: 112, alignment: .leading)

                                Text(dev.statusLabel)
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkMuted)
                                    .lineLimit(1)
                                    .frame(width: 46, alignment: .leading)

                                Canvas { context, size in
                                    let track = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 2)
                                    context.fill(track, with: .color(FieldMeterColor.vuUnlitResolved(for: colorScheme)))
                                    let ratio = CGFloat(min(100, max(0, dev.sharePercent)) / 100.0)
                                    if ratio > 0 {
                                        let fill = Path(
                                            roundedRect: CGRect(x: 0, y: 0, width: size.width * ratio, height: size.height),
                                            cornerRadius: 2
                                        )
                                        context.fill(fill, with: .color(FieldMeterColor.barLitResolved(for: colorScheme)))
                                    }
                                }
                                .frame(height: 6)

                                Text(UsageFormat.shortTokens(dev.metrics.tokens))
                                    .font(FieldMeterFont.tableRow)
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .frame(width: 46, alignment: .trailing)

                                Text(dev.metrics.tokens > 0 || dev.metrics.costUsd > 0 ? UsageFormat.compactDollar(dev.metrics) : "—")
                                    .font(FieldMeterFont.tableRowBold)
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .frame(width: 56, alignment: .trailing)
                            }
                            if index < deck.devices.count - 1 {
                                DashedRule()
                            }
                        }
                    }
                }
                if usesScroll {
                    LegacyOverflowScrollView(
                        tracksOverflow: legacyScrollerWidth > 0,
                        onOverflowChange: { overflows in
                            if devicesOverflows != overflows {
                                devicesOverflows = overflows
                            }
                        }
                    ) {
                        deviceRowsContent
                            .padding(.trailing, 4)
                    }
                    .frame(maxHeight: 100)
                } else {
                    deviceRowsContent
                }
            }
        }
        .fieldMeterModule(
            padding: EdgeInsets(
                top: 6,
                leading: FieldMeterGrid.cardInset,
                bottom: 6,
                trailing: usesScroll ? 7 : FieldMeterGrid.cardInset
            )
        )
    }
}

private struct PatchbayTableRowsView: View, Equatable {
    let deckKey: MenuModel.DeckCacheKey
    let filter: PatchbayFilter
    let rows: [ModelRow]
    let columns: PatchbayColumnLayout
    let rowWidth: CGFloat
    // Why: passed explicitly and compared in `==` so large-table `LazyVStack` rematerializes on theme/visibility changes.
    let colorScheme: ColorScheme
    let visibilityRevision: UInt64

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.deckKey == rhs.deckKey
            && lhs.filter == rhs.filter
            && lhs.columns == rhs.columns
            && lhs.rowWidth == rhs.rowWidth
            && lhs.colorScheme == rhs.colorScheme
            && (lhs.rows.count <= 80 && rhs.rows.count <= 80 || lhs.visibilityRevision == rhs.visibilityRevision)
    }

    private var rowStack: some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
            // Why: keep each row and its 1pt divider as one `ForEach` child so `LazyVStack` preserves scroll offset across `.id(...)` rematerializations.
            VStack(spacing: 0) {
                PatchbayRowView(
                    row: row,
                    compactDollar: UsageFormat.compactDollar(row.metrics),
                    columns: columns
                )
                if index < rows.count - 1 {
                    Rectangle()
                        .fill(FieldMeterColor.subtleDivider)
                        .frame(height: 1)
                }
            }
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            // Why: use `VStack` for bounded lists (<= 80 rows) so macOS 27 `AppKitWindow` never blanks cells;
            // switch to keyed `LazyVStack` above 80 rows so 500-model snapshots stay virtualized on open.
            Group {
                if rows.count <= 80 {
                    VStack(spacing: 0) {
                        rowStack
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        rowStack
                    }
                    .id("\(colorScheme == .dark ? "dark" : "light")-\(visibilityRevision)")
                }
            }
            .frame(width: rowWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ConsoleDailyTrendSection: View {
    let bars: [TrendBar]
    @State private var hoveredDailyBar: TrendBar?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(hoveredDailyBar.map { bar in
                    if bar.isMissing {
                        return "\(bar.date) · no data in snapshot"
                    }
                    return "\(bar.date) · \(bar.costLabel) · \(UsageFormat.shortTokens(bar.tokens)) · 7d avg \(bar.avg7dCostText)"
                } ?? "30-day spend + 7d avg · Hover bar to inspect")
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(hoveredDailyBar != nil ? FieldMeterColor.inkPrimary : FieldMeterColor.inkSecondary)
                .monospacedDigit()
                .lineLimit(1)
                Spacer()
            }

            ConsoleDailyChart(bars: bars, hoveredBar: $hoveredDailyBar)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct PatchbayColumnLayout: Equatable {
    let spacing: CGFloat
    let modelWidth: CGFloat
    let agentWidth: CGFloat
    let shareWidth: CGFloat
    let inputWidth: CGFloat
    let hitWidth: CGFloat
    let outputWidth: CGFloat
    let tpsWidth: CGFloat
    let reqWidth: CGFloat
    let usdWidth: CGFloat

    init(availableWidth: CGFloat) {
        let extra = max(0, availableWidth - 730)
        spacing = extra > 0 ? min(14, 4 + extra * 0.025) : 4
        shareWidth = extra > 0 ? min(68, 48 + extra * 0.04) : 48
        inputWidth = extra > 0 ? min(74, 50 + extra * 0.045) : 50
        hitWidth = extra > 0 ? min(64, 44 + extra * 0.04) : 44
        outputWidth = extra > 0 ? min(68, 46 + extra * 0.04) : 46
        tpsWidth = extra > 0 ? min(72, 52 + extra * 0.04) : 52
        reqWidth = extra > 0 ? min(78, 54 + extra * 0.045) : 54
        usdWidth = extra > 0 ? min(88, 62 + extra * 0.05) : 62
        agentWidth = extra > 0 ? min(130, 84 + extra * 0.08) : 84
        let fixedNumeric = shareWidth + inputWidth + hitWidth + outputWidth + tpsWidth + reqWidth + usdWidth
        let gaps = spacing * 9 + 4
        let remaining = availableWidth - fixedNumeric - agentWidth - gaps
        modelWidth = min(300, max(100, remaining))
    }
}

private struct PatchbayRowView: View {
    let row: ModelRow
    let compactDollar: String
    let columns: PatchbayColumnLayout
    @State private var hovering = false

    var body: some View {
        HStack(spacing: columns.spacing) {
            HStack(spacing: 5) {
                Text(row.model)
                    .font(FieldMeterFont.codeRow)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if row.metrics.unpricedRequests > 0 {
                    Text(UsageFormat.shortTokens(row.metrics.unpricedRequests))
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkOnAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(FieldMeterColor.accentBadgeFill))
                        .help("\(row.metrics.unpricedRequests) unpriced request(s)")
                }
            }
            .frame(width: columns.modelWidth, alignment: .leading)

            Text(row.agentName)
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
                .frame(width: columns.agentWidth, alignment: .leading)

            Spacer(minLength: 4)

            Text(String(format: "%.1f%%", row.sharePercent))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.shareWidth, alignment: .trailing)

            Text(UsageFormat.shortTokens(row.metrics.inputTokens))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.inputWidth, alignment: .trailing)

            Text(row.metrics.inputTokens > 0 ? String(format: "%.1f%%", row.metrics.cacheHitPercent) : "—")
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(row.metrics.cacheHitPercent > 0 ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.hitWidth, alignment: .trailing)

            Text(UsageFormat.shortTokens(row.metrics.outputTokens))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.outputWidth, alignment: .trailing)

            Text(UsageFormat.compactTokensPerSecond(row.metrics.tokensPerSecond))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(row.metrics.tokensPerSecond != nil ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.tpsWidth, alignment: .trailing)

            Text(UsageFormat.groupedInt(row.metrics.requests))
                .font(FieldMeterFont.tableRow)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.reqWidth, alignment: .trailing)

            Text(compactDollar)
                .font(FieldMeterFont.tableRowBold)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: columns.usdWidth, alignment: .trailing)
        }
        .frame(height: 23)
        .background(hovering ? FieldMeterColor.rowHover : Color.clear)
        .onHover { hovering = $0 }
    }
}

private struct ConsoleUpperHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private final class LegacyOverflowTracker {
    private var viewportHeight: CGFloat = 0
    private var contentHeight: CGFloat = 0
    private var lastReported: Bool?

    func updateViewport(_ height: CGFloat, onChange: @escaping (Bool) -> Void) {
        viewportHeight = height
        emit(onChange)
    }

    func updateContent(_ height: CGFloat, onChange: @escaping (Bool) -> Void) {
        contentHeight = height
        emit(onChange)
    }

    func reset(onChange: @escaping (Bool) -> Void) {
        viewportHeight = 0
        contentHeight = 0
        guard lastReported != false else { return }
        lastReported = false
        DispatchQueue.main.async {
            onChange(false)
        }
    }

    private func emit(_ onChange: @escaping (Bool) -> Void) {
        guard viewportHeight > 0 else { return }
        let overflows = contentHeight > viewportHeight + 0.5
        guard lastReported != overflows else { return }
        lastReported = overflows
        DispatchQueue.main.async {
            onChange(overflows)
        }
    }
}

/// Vertical `ScrollView` that detects content overflow only when `.legacy`
/// scrollbars are active, without `PreferenceKey` propagation across `ScrollView`
/// or `GeometryReader` overhead under default `.overlay` scrollbars.
private struct LegacyOverflowScrollView<Content: View>: View {
    let tracksOverflow: Bool
    let onOverflowChange: (Bool) -> Void
    @ViewBuilder let content: () -> Content
    @State private var tracker = LegacyOverflowTracker()

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            content()
                .background {
                    if tracksOverflow {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear {
                                    tracker.updateContent(geo.size.height, onChange: onOverflowChange)
                                }
                                .onChange(of: geo.size.height) { _, next in
                                    tracker.updateContent(next, onChange: onOverflowChange)
                                }
                        }
                    }
                }
        }
        .background {
            if tracksOverflow {
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            tracker.updateViewport(geo.size.height, onChange: onOverflowChange)
                        }
                        .onChange(of: geo.size.height) { _, next in
                            tracker.updateViewport(next, onChange: onOverflowChange)
                        }
                }
            }
        }
        .onChange(of: tracksOverflow) { _, enabled in
            if !enabled {
                tracker.reset(onChange: onOverflowChange)
            }
        }
    }
}
