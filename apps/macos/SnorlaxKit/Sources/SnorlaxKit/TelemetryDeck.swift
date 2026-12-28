import Foundation

public enum TelemetryWindowKey: String, CaseIterable, Identifiable, Sendable {
    case today
    case last7d
    case last30d
    case last180d

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .today: return "1D"
        case .last7d: return "7D"
        case .last30d: return "30D"
        case .last180d: return "180D"
        }
    }

    public var title: String {
        switch self {
        case .today: return "Today"
        case .last7d: return "7 Days"
        case .last30d: return "30 Days"
        case .last180d: return "180 Days"
        }
    }
}

public enum DeviceScope: Equatable, Hashable, Sendable {
    case all
    case device(String)
}

public enum ModelSortColumn: String, CaseIterable, Identifiable, Sendable {
    case model
    case agent
    case share
    case input
    case cacheHit
    case output
    case tps
    case requests
    case cost

    public var id: String { rawValue }
}

public enum SortDirection: Equatable, Sendable {
    case ascending
    case descending

    public var toggled: SortDirection {
        self == .ascending ? .descending : .ascending
    }
}

public struct WindowMetrics: Equatable, Sendable {
    public let tokens: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let uncachedInputTokens: Int
    public let reasoningTokens: Int
    public let costUsd: Double
    public let requests: Int
    public let sessions: Int
    public let unpricedRequests: Int
    public let timedOutputTokens: Int
    public let durationMs: Double
    public let timedRequests: Int

    public static let zero = WindowMetrics(
        tokens: 0,
        inputTokens: 0,
        outputTokens: 0,
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        uncachedInputTokens: 0,
        reasoningTokens: 0,
        costUsd: 0,
        requests: 0,
        sessions: 0,
        unpricedRequests: 0,
        timedOutputTokens: 0,
        durationMs: 0,
        timedRequests: 0
    )

    public init(
        tokens: Int,
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int,
        cacheWriteTokens: Int,
        uncachedInputTokens: Int,
        reasoningTokens: Int,
        costUsd: Double,
        requests: Int,
        sessions: Int,
        unpricedRequests: Int,
        timedOutputTokens: Int,
        durationMs: Double,
        timedRequests: Int
    ) {
        self.tokens = tokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.uncachedInputTokens = uncachedInputTokens
        self.reasoningTokens = reasoningTokens
        self.costUsd = costUsd
        self.requests = requests
        self.sessions = sessions
        self.unpricedRequests = unpricedRequests
        self.timedOutputTokens = timedOutputTokens
        self.durationMs = durationMs
        self.timedRequests = timedRequests
    }

    public init(_ total: WindowTotal) {
        let write = total.cacheWriteTokens ?? 0
        let uncached = max(0, total.inputTokens - total.cacheReadTokens - write)
        self.init(
            tokens: total.tokens,
            inputTokens: total.inputTokens,
            outputTokens: total.outputTokens,
            cacheReadTokens: total.cacheReadTokens,
            cacheWriteTokens: write,
            uncachedInputTokens: uncached,
            reasoningTokens: total.reasoningTokens ?? 0,
            costUsd: total.costUsd,
            requests: total.requests,
            sessions: total.sessions,
            unpricedRequests: total.unpricedRequests,
            timedOutputTokens: total.timedOutputTokens ?? 0,
            durationMs: total.durationMs ?? 0,
            timedRequests: total.timedRequests ?? 0
        )
    }

    public static func sum(_ items: [WindowTotal]) -> WindowMetrics {
        sumMetrics(items.map(WindowMetrics.init))
    }

    public static func sumMetrics(_ list: [WindowMetrics]) -> WindowMetrics {
        var tokens = 0
        var inputTokens = 0
        var outputTokens = 0
        var cacheReadTokens = 0
        var cacheWriteTokens = 0
        var reasoningTokens = 0
        var costUsd = 0.0
        var requests = 0
        var sessions = 0
        var unpricedRequests = 0
        var timedOutputTokens = 0
        var durationMs = 0.0
        var timedRequests = 0

        for item in list {
            tokens += item.tokens
            inputTokens += item.inputTokens
            outputTokens += item.outputTokens
            cacheReadTokens += item.cacheReadTokens
            cacheWriteTokens += item.cacheWriteTokens
            reasoningTokens += item.reasoningTokens
            costUsd += item.costUsd
            requests += item.requests
            sessions += item.sessions
            unpricedRequests += item.unpricedRequests
            timedOutputTokens += item.timedOutputTokens
            durationMs += item.durationMs
            timedRequests += item.timedRequests
        }

        let uncached = max(0, inputTokens - cacheReadTokens - cacheWriteTokens)
        return WindowMetrics(
            tokens: tokens,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            uncachedInputTokens: uncached,
            reasoningTokens: reasoningTokens,
            costUsd: costUsd,
            requests: requests,
            sessions: sessions,
            unpricedRequests: unpricedRequests,
            timedOutputTokens: timedOutputTokens,
            durationMs: durationMs,
            timedRequests: timedRequests
        )
    }

    public var cacheHitPercent: Double {
        guard inputTokens > 0 else { return 0 }
        return min(100, max(0, Double(cacheReadTokens) / Double(inputTokens) * 100.0))
    }

    public var cacheWritePercent: Double {
        guard inputTokens > 0 else { return 0 }
        return min(100, max(0, Double(cacheWriteTokens) / Double(inputTokens) * 100.0))
    }

    public var cacheMissPercent: Double {
        guard inputTokens > 0 else { return 0 }
        return max(0, 100.0 - cacheHitPercent - cacheWritePercent)
    }

    public var tokensPerSecond: Double? {
        guard durationMs > 0, timedRequests > 0 else { return nil }
        return Double(timedOutputTokens) * 1000.0 / durationMs
    }

    public var costLabel: String {
        UsageFormat.costLabel(
            costText: UsageFormat.cost(costUsd),
            requests: requests,
            unpricedRequests: unpricedRequests
        )
    }

    public var avgCostPerRequestText: String {
        UsageFormat.costPerRequest(costUsd, requests: requests, unpricedRequests: unpricedRequests)
    }

    public var costPerMillionText: String {
        UsageFormat.costPerMillion(costUsd, tokens: tokens, requests: requests, unpricedRequests: unpricedRequests)
    }
}

public struct ReferenceWindowRow: Equatable, Identifiable, Sendable {
    public let key: TelemetryWindowKey
    public let metrics: WindowMetrics
    public var id: String { key.id }
}

public struct ChannelRow: Equatable, Identifiable, Sendable {
    public let agentId: String
    public let displayName: String
    public let metrics: WindowMetrics
    public let sharePercent: Double
    public let peakRatio: Double
    public var id: String { agentId }
}

public struct ModelRow: Equatable, Identifiable, Sendable {
    public let id: String
    public let model: String
    public let agentId: String
    public let agentName: String
    public let metrics: WindowMetrics
    public let sharePercent: Double
}

public struct DeviceRow: Equatable, Identifiable, Sendable {
    public let deviceId: String
    public let name: String
    public let shortLabel: String
    public let consoleShortLabel: String
    public let isThisDevice: Bool
    public let statusLabel: String
    public let isActive: Bool
    public let metrics: WindowMetrics
    public let sharePercent: Double
    public let metrics30d: WindowMetrics
    public let share30dPercent: Double
    public var id: String { deviceId }
}

public struct IntradaySlot: Equatable, Identifiable, Sendable {
    public let hour: Int
    public let tokens: Int
    public let costUsd: Double
    public let requests: Int
    public let isFuture: Bool
    public let isPeak: Bool
    public var id: Int { hour }
}

public struct TrendBar: Equatable, Identifiable, Sendable {
    public let date: String
    public let shortLabel: String
    public let tokens: Int
    public let costUsd: Double
    public let requests: Int?
    public let unpricedRequests: Int?
    public let avg7dCostUsd: Double
    public let avg7dRequests: Int?
    public let avg7dUnpricedRequests: Int?
    public let hasUnknownPricingInAvg: Bool
    public let isPeak: Bool
    public var id: String { date }

    public var costLabel: String {
        guard let requests, let unpricedRequests else { return "cost n/a" }
        return UsageFormat.costLabel(
            costText: UsageFormat.cost(costUsd),
            requests: requests,
            unpricedRequests: unpricedRequests
        )
    }

    public var avg7dCostText: String {
        guard !hasUnknownPricingInAvg, let avg7dRequests, let avg7dUnpricedRequests else {
            return "cost n/a"
        }
        return UsageFormat.costLabel(
            costText: UsageFormat.cost(avg7dCostUsd),
            requests: avg7dRequests,
            unpricedRequests: avg7dUnpricedRequests
        )
    }
}

public struct ProfileSlot: Equatable, Identifiable, Sendable {
    public let hour: Int
    public let tokens: Int
    public let costUsd: Double
    public let requests: Int
    public let isPeak: Bool
    public var id: Int { hour }
}

public struct MonthlyRollup: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let tokens: Int
    public let costUsd: Double
    public let requests: Int?
    public let unpricedRequests: Int?
    public let hasUnknownPricing: Bool

    public var costLabel: String {
        guard !hasUnknownPricing, let requests, let unpricedRequests else { return "cost n/a" }
        return UsageFormat.costLabel(
            costText: UsageFormat.cost(costUsd),
            requests: requests,
            unpricedRequests: unpricedRequests
        )
    }
}

public struct TelemetryHeatmap: Equatable, Sendable {
    public let heatmap: UsageHeatmap
    public let activeDays: Int
    public let dayCount: Int
    public let total180dTokens: Int
    public let total180dCostUsd: Double
    public let total180dRequests: Int?
    public let total180dUnpricedRequests: Int?
    public let hasUnknownPricing: Bool
    public let monthlyRollup: [MonthlyRollup]

    public var total180dCostLabel: String {
        guard !hasUnknownPricing, let requests = total180dRequests, let unpricedRequests = total180dUnpricedRequests else {
            return "cost n/a"
        }
        return UsageFormat.costLabel(
            costText: UsageFormat.cost(total180dCostUsd),
            requests: requests,
            unpricedRequests: unpricedRequests
        )
    }
}

public enum PatchbayFacet: String, CaseIterable, Identifiable, Sendable {
    case all
    case timed
    case unpriced

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .timed: return "Timed"
        case .unpriced: return "Unp"
        }
    }
}

public struct PatchbayFilter: Equatable, Sendable {
    public var query: String
    public var facet: PatchbayFacet
    public var agentId: String?

    public init(query: String = "", facet: PatchbayFacet = .all, agentId: String? = nil) {
        self.query = query
        self.facet = facet
        self.agentId = agentId
    }

    public var isActive: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || facet != .all || agentId != nil
    }
}

public struct PatchbayFilteredView: Equatable, Sendable {
    public let rows: [ModelRow]
    public let summary: WindowMetrics
    public let sharePercent: Double
}

public struct TelemetryDeck: Equatable, Sendable {
    public let window: TelemetryWindowKey
    public let deviceScope: DeviceScope
    public let soloAgent: String?
    public let unpricedOnly: Bool
    public let sortColumn: ModelSortColumn
    public let sortDirection: SortDirection
    public let hasBreakdown: Bool
    public let hasLast180d: Bool
    public let timeZone: TimeZone
    public let nowHour: Int?
    public let statusLine: String
    public let syncBadgeText: String
    public let isSyncHealthy: Bool

    public let metrics: WindowMetrics
    public let referenceWindows: [ReferenceWindowRow]
    public let popoverWindows: [ReferenceWindowRow]
    public let channels: [ChannelRow]
    public let popoverAgents: [ChannelRow]
    public let models: [ModelRow]
    public let popoverModels: [ModelRow]
    public let popoverModelTotalCount: Int
    public let devices: [DeviceRow]
    public let allDeviceOptions: [DeviceRow]

    public let intradaySlots: [IntradaySlot]
    public let intradayPeakSlot: IntradaySlot?
    public let recent7dBars: [TrendBar]
    public let recent30dBars: [TrendBar]
    public let profile24h: [ProfileSlot]
    public let hasProfile24h: Bool
    public let peakSharePercent: Double
    public let offPeakSharePercent: Double
    public let telemetryHeatmap: TelemetryHeatmap?
    public let quotaDials: [QuotaDial]

    /// Whether the patchbay agent dropdown applies and should be shown.
    public var showsPatchbayAgentFilter: Bool {
        hasBreakdown && soloAgent == nil && channels.count > 1
    }

    public func filterPatchbay(_ filter: PatchbayFilter) -> PatchbayFilteredView {
        let effective = PatchbayFilter(
            query: filter.query,
            facet: filter.facet,
            agentId: showsPatchbayAgentFilter ? filter.agentId : nil
        )
        guard effective.isActive else {
            return PatchbayFilteredView(
                rows: models,
                summary: metrics,
                sharePercent: models.isEmpty ? 0 : 100
            )
        }

        let terms = effective.query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }

        let filtered = models.filter { row in
            if let agentId = effective.agentId, row.agentId != agentId {
                return false
            }
            switch effective.facet {
            case .all:
                break
            case .timed:
                guard row.metrics.tokensPerSecond != nil else { return false }
            case .unpriced:
                guard row.metrics.unpricedRequests > 0 else { return false }
            }
            for term in terms {
                let matched = row.model.localizedCaseInsensitiveContains(term)
                    || row.agentName.localizedCaseInsensitiveContains(term)
                    || row.agentId.localizedCaseInsensitiveContains(term)
                if !matched {
                    return false
                }
            }
            return true
        }

        let share = min(100, max(0, filtered.reduce(0.0) { $0 + $1.sharePercent }))
        return PatchbayFilteredView(
            rows: filtered,
            summary: WindowMetrics.sumMetrics(filtered.map(\.metrics)),
            sharePercent: share
        )
    }
}

public enum TelemetryDeckBuilder {
    private static let zeroWindowTotal = WindowTotal(
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        costUsd: 0,
        durationMs: 0,
        inputTokens: 0,
        outputTokens: 0,
        reasoningTokens: 0,
        requests: 0,
        sessions: 0,
        timedOutputTokens: 0,
        timedRequests: 0,
        tokens: 0,
        unpricedRequests: 0
    )

    public static func agentDisplayName(_ agentId: String) -> String {
        switch agentId {
        case "claude-code": return "Claude Code"
        case "codex": return "Codex"
        case "gemini": return "Gemini CLI"
        case "agy": return "Antigravity"
        case "grok": return "Grok"
        case "dsh": return "DeepSeek"
        case "opencode": return "opencode"
        case "zcode": return "ZCode"
        case "pi": return "Pi"
        default: return agentId
        }
    }

    public static func build(
        snapshot: Snapshot,
        window: TelemetryWindowKey = .last30d,
        deviceScope: DeviceScope = .all,
        soloAgent: String? = nil,
        unpricedOnly: Bool = false,
        sortColumn: ModelSortColumn = .cost,
        sortDirection: SortDirection = .descending,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> TelemetryDeck {
        let zone = TimeZone(identifier: snapshot.timeZone) ?? timeZone
        let effectiveDeviceScope = sanitizedDeviceScope(deviceScope, devices: snapshot.byDevice)
        let hasBreakdown = snapshot.breakdown != nil

        let allDeviceRows = buildDevices(
            snapshot.byDevice,
            window: window,
            now: now,
            timeZone: zone
        )
        let stableDeviceOptions = allDeviceRows.sorted { lhs, rhs in
            if lhs.metrics30d.tokens != rhs.metrics30d.tokens { return lhs.metrics30d.tokens > rhs.metrics30d.tokens }
            if lhs.isThisDevice != rhs.isThisDevice { return lhs.isThisDevice }
            return lhs.name < rhs.name
        }

        let activeAgentFilter: String?
        if let breakdown = snapshot.breakdown {
            let deviceEntries = filterByDevice(breakdown, scope: effectiveDeviceScope)
            activeAgentFilter = soloAgent.flatMap { id in
                deviceEntries.contains { $0.agent == id } ? id : nil
            }
        } else {
            activeAgentFilter = soloAgent.flatMap { id in
                snapshot.byAgent.contains { $0.agent == id } ? id : nil
            }
        }

        let metrics: WindowMetrics
        let referenceWindows: [ReferenceWindowRow]
        let popoverWindows: [ReferenceWindowRow]
        let channels: [ChannelRow]
        let popoverAgents: [ChannelRow]
        let models: [ModelRow]
        let popoverModels: [ModelRow]
        let popoverModelTotalCount: Int
        let hasLast180d: Bool

        if let breakdown = snapshot.breakdown {
            hasLast180d = snapshot.totals.last180D != nil || breakdown.contains { $0.last180D != nil }
            let deviceEntries = filterByDevice(breakdown, scope: effectiveDeviceScope)

            let agentScopedEntries = activeAgentFilter.map { agent in
                deviceEntries.filter { $0.agent == agent }
            } ?? deviceEntries

            let metricEntries = unpricedOnly
                ? agentScopedEntries.filter { windowTotal(for: window, in: $0).unpricedRequests > 0 }
                : agentScopedEntries

            metrics = WindowMetrics.sum(metricEntries.map { windowTotal(for: window, in: $0) })

            referenceWindows = TelemetryWindowKey.allCases.map { key in
                let totals = agentScopedEntries.map { windowTotal(for: key, in: $0) }
                return ReferenceWindowRow(key: key, metrics: WindowMetrics.sum(totals))
            }

            popoverWindows = [TelemetryWindowKey.today, .last7d, .last30d].map { key in
                let totals = deviceEntries.map { windowTotal(for: key, in: $0) }
                return ReferenceWindowRow(key: key, metrics: WindowMetrics.sum(totals))
            }

            channels = buildChannelsFromBreakdown(deviceEntries, window: window)
            popoverAgents = buildChannelsFromBreakdown(deviceEntries, window: .last30d)

            let rawModels = buildModelsFromBreakdown(
                agentScopedEntries,
                window: window,
                unpricedOnly: unpricedOnly
            )
            models = sortModels(rawModels, by: sortColumn, direction: sortDirection)

            let folded30d = buildFoldedPopoverModels(deviceEntries)
            popoverModelTotalCount = folded30d.count
            popoverModels = Array(folded30d.prefix(UsageSummaryBuilder.popoverLimit))
        } else {
            hasLast180d = snapshot.totals.last180D != nil
            let selectedDevice = selectedDeviceEntry(snapshot.byDevice, scope: effectiveDeviceScope)

            if let activeAgentFilter,
               let agentEntry = snapshot.byAgent.first(where: { $0.agent == activeAgentFilter }) {
                let targetTotal = windowTotal(for: window, in: agentEntry)
                metrics = (unpricedOnly && targetTotal.unpricedRequests == 0) ? .zero : WindowMetrics(targetTotal)
                referenceWindows = TelemetryWindowKey.allCases.map { key in
                    ReferenceWindowRow(key: key, metrics: WindowMetrics(windowTotal(for: key, in: agentEntry)))
                }
            } else if let selectedDevice {
                let targetTotal = windowTotal(for: window, in: selectedDevice)
                metrics = (unpricedOnly && targetTotal.unpricedRequests == 0) ? .zero : WindowMetrics(targetTotal)
                referenceWindows = TelemetryWindowKey.allCases.map { key in
                    ReferenceWindowRow(key: key, metrics: WindowMetrics(windowTotal(for: key, in: selectedDevice)))
                }
            } else {
                let targetTotal = windowTotal(for: window, in: snapshot.totals)
                metrics = (unpricedOnly && targetTotal.unpricedRequests == 0) ? .zero : WindowMetrics(targetTotal)
                referenceWindows = TelemetryWindowKey.allCases.map { key in
                    ReferenceWindowRow(key: key, metrics: WindowMetrics(windowTotal(for: key, in: snapshot.totals)))
                }
            }

            if let selectedDevice {
                popoverWindows = [TelemetryWindowKey.today, .last7d, .last30d].map { key in
                    ReferenceWindowRow(key: key, metrics: WindowMetrics(windowTotal(for: key, in: selectedDevice)))
                }
            } else {
                popoverWindows = [TelemetryWindowKey.today, .last7d, .last30d].map { key in
                    ReferenceWindowRow(key: key, metrics: WindowMetrics(windowTotal(for: key, in: snapshot.totals)))
                }
            }

            channels = buildChannelsFromByAgent(snapshot.byAgent, window: window)
            popoverAgents = buildChannelsFromByAgent(snapshot.byAgent, window: .last30d)

            if activeAgentFilter != nil {
                models = []
            } else {
                let rawModels = buildModelsFromByModel(
                    snapshot.byModel,
                    window: window,
                    unpricedOnly: unpricedOnly
                )
                models = sortModels(rawModels, by: sortColumn, direction: sortDirection)
            }

            let folded30d = buildFoldedPopoverModelsFromByModel(snapshot.byModel)
            popoverModelTotalCount = folded30d.count
            popoverModels = Array(folded30d.prefix(UsageSummaryBuilder.popoverLimit))
        }

        let selectedDevice = selectedDeviceEntry(snapshot.byDevice, scope: effectiveDeviceScope)
        let dailySeries = selectedDevice?.daily ?? snapshot.daily
        let hourlyTodaySeries = selectedDevice?.hourlyToday ?? snapshot.hourlyToday
        let hourlyProfileSeries = selectedDevice?.hourlyProfile30D ?? snapshot.hourlyProfile30D

        let intradayInfo = buildIntraday(
            hourlyTodaySeries,
            generatedAt: snapshot.generatedAt,
            now: now,
            timeZone: zone
        )
        let recent7dBars = buildTrendBars(dailySeries, days: 7, generatedAt: snapshot.generatedAt, timeZone: zone)
        let recent30dBars = buildTrendBars(dailySeries, days: 30, generatedAt: snapshot.generatedAt, timeZone: zone)
        let profileInfo = buildProfile24h(hourlyProfileSeries)
        let telemetryHeatmap = buildTelemetryHeatmap(
            daily: dailySeries,
            generatedAt: snapshot.generatedAt,
            timeZone: zone
        )

        let syncInfo = buildSyncBadge(snapshot.status, now: now, timeZone: zone)
        let quotaDials = QuotaDialBuilder.build(
            quotas: snapshot.quotas ?? [],
            deviceQuotas: snapshot.deviceQuotas,
            deviceScope: effectiveDeviceScope,
            now: now
        )

        return TelemetryDeck(
            window: window,
            deviceScope: effectiveDeviceScope,
            soloAgent: activeAgentFilter,
            unpricedOnly: unpricedOnly,
            sortColumn: sortColumn,
            sortDirection: sortDirection,
            hasBreakdown: hasBreakdown,
            hasLast180d: hasLast180d,
            timeZone: zone,
            nowHour: intradayInfo.nowHour,
            statusLine: UsageSummaryBuilder.statusLine(snapshot.status, now: now, timeZone: timeZone),
            syncBadgeText: syncInfo.text,
            isSyncHealthy: syncInfo.healthy,
            metrics: metrics,
            referenceWindows: referenceWindows,
            popoverWindows: popoverWindows,
            channels: channels,
            popoverAgents: popoverAgents,
            models: models,
            popoverModels: popoverModels,
            popoverModelTotalCount: popoverModelTotalCount,
            devices: allDeviceRows,
            allDeviceOptions: stableDeviceOptions,
            intradaySlots: intradayInfo.slots,
            intradayPeakSlot: intradayInfo.peak,
            recent7dBars: recent7dBars,
            recent30dBars: recent30dBars,
            profile24h: profileInfo.slots,
            hasProfile24h: profileInfo.hasData,
            peakSharePercent: profileInfo.peakShare,
            offPeakSharePercent: profileInfo.offPeakShare,
            telemetryHeatmap: telemetryHeatmap,
            quotaDials: quotaDials
        )
    }

    // MARK: - Window Accessors

    private static func windowTotal(for key: TelemetryWindowKey, in entry: BreakdownEntry) -> WindowTotal {
        switch key {
        case .today: return entry.today
        case .last7d: return entry.last7D
        case .last30d: return entry.last30D
        case .last180d: return entry.last180D ?? zeroWindowTotal
        }
    }

    private static func windowTotal(for key: TelemetryWindowKey, in entry: Totals) -> WindowTotal {
        switch key {
        case .today: return entry.today
        case .last7d: return entry.last7D
        case .last30d: return entry.last30D
        case .last180d: return entry.last180D ?? zeroWindowTotal
        }
    }

    private static func windowTotal(for key: TelemetryWindowKey, in entry: ByAgent) -> WindowTotal {
        switch key {
        case .today: return entry.today
        case .last7d: return entry.last7D
        case .last30d: return entry.last30D
        case .last180d: return entry.last180D ?? zeroWindowTotal
        }
    }

    private static func windowTotal(for key: TelemetryWindowKey, in entry: ByModel) -> WindowTotal {
        switch key {
        case .today: return entry.today
        case .last7d: return entry.last7D
        case .last30d: return entry.last30D
        case .last180d: return entry.last180D ?? zeroWindowTotal
        }
    }

    private static func windowTotal(for key: TelemetryWindowKey, in entry: ByDevice) -> WindowTotal {
        switch key {
        case .today: return entry.today
        case .last7d: return entry.last7D
        case .last30d: return entry.last30D
        case .last180d: return entry.last180D ?? zeroWindowTotal
        }
    }

    // MARK: - Device Filtering & Rows

    private static func sanitizedDeviceScope(_ scope: DeviceScope, devices: [ByDevice]) -> DeviceScope {
        guard case let .device(id) = scope else { return .all }
        return devices.contains { $0.deviceId == id } ? scope : .all
    }

    private static func selectedDeviceEntry(_ devices: [ByDevice], scope: DeviceScope) -> ByDevice? {
        guard case let .device(id) = scope else { return nil }
        return devices.first { $0.deviceId == id }
    }

    private static func filterByDevice(_ entries: [BreakdownEntry], scope: DeviceScope) -> [BreakdownEntry] {
        guard case let .device(id) = scope else { return entries }
        return entries.filter { $0.deviceId == id }
    }

    private static func buildDevices(
        _ devices: [ByDevice],
        window: TelemetryWindowKey,
        now: Date,
        timeZone: TimeZone
    ) -> [DeviceRow] {
        let totalWindowTokens = devices.reduce(0) { $0 + windowTotal(for: window, in: $1).tokens }
        let total30dTokens = devices.reduce(0) { $0 + $1.last30D.tokens }

        return devices.map { device in
            let name = resolvedDeviceName(device)
            let metrics = WindowMetrics(windowTotal(for: window, in: device))
            let metrics30d = WindowMetrics(device.last30D)
            let share = totalWindowTokens > 0 ? Double(metrics.tokens) / Double(totalWindowTokens) * 100.0 : 0
            let share30d = total30dTokens > 0 ? Double(metrics30d.tokens) / Double(total30dTokens) * 100.0 : 0
            let isActive = metrics.tokens > 0 || metrics30d.tokens > 0 || device.lastPushAt != nil
            let status: String
            if device.isThisDevice {
                status = "LOCAL"
            } else if let pushAt = device.lastPushAt, let relative = compactRelative(pushAt, now: now, timeZone: timeZone) {
                status = relative
            } else if metrics.tokens > 0 || metrics30d.tokens > 0 {
                status = "SYNCED"
            } else {
                status = "IDLE"
            }
            return DeviceRow(
                deviceId: device.deviceId,
                name: name,
                shortLabel: shortDeviceLabel(name, maxLength: 13),
                consoleShortLabel: shortDeviceLabel(name, maxLength: 16),
                isThisDevice: device.isThisDevice,
                statusLabel: status,
                isActive: isActive,
                metrics: metrics,
                sharePercent: share,
                metrics30d: metrics30d,
                share30dPercent: share30d
            )
        }
        .sorted { lhs, rhs in
            if lhs.metrics.tokens != rhs.metrics.tokens { return lhs.metrics.tokens > rhs.metrics.tokens }
            if lhs.isThisDevice != rhs.isThisDevice { return lhs.isThisDevice }
            return lhs.name < rhs.name
        }
    }

    private static func resolvedDeviceName(_ device: ByDevice) -> String {
        let trimmed = device.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        if device.isThisDevice { return UsageSummaryBuilder.thisMacName }
        return String(device.deviceId.prefix(8))
    }

    public static func shortDeviceLabel(_ name: String, maxLength: Int = 13) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        let prefix = String(trimmed.prefix(max(1, maxLength - 1)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (prefix.isEmpty ? String(trimmed.prefix(1)) : prefix) + "…"
    }

    private static func compactRelative(_ iso: String, now: Date, timeZone: TimeZone) -> String? {
        guard let date = UsageFormat.instant(iso) else { return nil }
        let delta = now.timeIntervalSince(date)
        if delta < 0 || delta >= 7 * 86_400 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "MM/dd"
            return formatter.string(from: date)
        }
        if delta < 60 { return "NOW" }
        if delta < 3_600 { return "\(Int(delta / 60))m" }
        if delta < 86_400 { return "\(Int(delta / 3_600))h" }
        return "\(Int(delta / 86_400))d"
    }

    private static func buildSyncBadge(_ status: SnapshotStatus, now: Date, timeZone: TimeZone) -> (text: String, healthy: Bool) {
        let state = status.sync.state
        let atSuffix: String
        if let at = status.sync.at, let compact = compactRelative(at, now: now, timeZone: timeZone) {
            atSuffix = " \(compact)"
        } else {
            atSuffix = ""
        }
        switch state {
        case .ok:
            return ("Sync ok\(atSuffix)", true)
        case .unpaired:
            return ("Local", true)
        case .failed:
            return ("Sync failed", false)
        case .revoked:
            return ("Sync revoked", false)
        }
    }

    // MARK: - Channels

    private static func buildChannelsFromBreakdown(_ entries: [BreakdownEntry], window: TelemetryWindowKey) -> [ChannelRow] {
        var grouped: [String: [WindowTotal]] = [:]
        for entry in entries {
            let total = windowTotal(for: window, in: entry)
            guard total.tokens > 0 || total.requests > 0 else { continue }
            grouped[entry.agent, default: []].append(total)
        }
        let raw = grouped.map { agentId, totals in
            (agentId: agentId, metrics: WindowMetrics.sum(totals))
        }
        return finalizeChannels(raw)
    }

    private static func buildChannelsFromByAgent(_ entries: [ByAgent], window: TelemetryWindowKey) -> [ChannelRow] {
        let raw = entries.compactMap { entry -> (agentId: String, metrics: WindowMetrics)? in
            let total = windowTotal(for: window, in: entry)
            guard total.tokens > 0 || total.requests > 0 else { return nil }
            return (agentId: entry.agent, metrics: WindowMetrics(total))
        }
        return finalizeChannels(raw)
    }

    private static func finalizeChannels(_ raw: [(agentId: String, metrics: WindowMetrics)]) -> [ChannelRow] {
        let totalTokens = raw.reduce(0) { $0 + $1.metrics.tokens }
        let peakTokens = raw.map(\.metrics.tokens).max() ?? 0
        return raw.map { item in
            let share = totalTokens > 0 ? Double(item.metrics.tokens) / Double(totalTokens) * 100.0 : 0
            let peakRatio = peakTokens > 0 ? Double(item.metrics.tokens) / Double(peakTokens) : 0
            return ChannelRow(
                agentId: item.agentId,
                displayName: agentDisplayName(item.agentId),
                metrics: item.metrics,
                sharePercent: share,
                peakRatio: peakRatio
            )
        }
        .sorted { lhs, rhs in
            if lhs.metrics.tokens != rhs.metrics.tokens { return lhs.metrics.tokens > rhs.metrics.tokens }
            return lhs.displayName < rhs.displayName
        }
    }

    // MARK: - Models

    private struct ModelAgentKey: Hashable {
        let agent: String
        let model: String
    }

    private static func buildModelsFromBreakdown(
        _ entries: [BreakdownEntry],
        window: TelemetryWindowKey,
        unpricedOnly: Bool
    ) -> [ModelRow] {
        var grouped: [ModelAgentKey: [WindowTotal]] = [:]
        for entry in entries {
            let total = windowTotal(for: window, in: entry)
            guard total.tokens > 0 || total.requests > 0 else { continue }
            if unpricedOnly && total.unpricedRequests == 0 { continue }
            let key = ModelAgentKey(agent: entry.agent, model: entry.model)
            grouped[key, default: []].append(total)
        }
        let summed = grouped.map { key, totals in
            (agentId: key.agent, model: key.model, metrics: WindowMetrics.sum(totals))
        }
        return finalizeModels(summed)
    }

    private static func buildModelsFromByModel(
        _ entries: [ByModel],
        window: TelemetryWindowKey,
        unpricedOnly: Bool
    ) -> [ModelRow] {
        let summed = entries.compactMap { entry -> (agentId: String, model: String, metrics: WindowMetrics)? in
            let total = windowTotal(for: window, in: entry)
            guard total.tokens > 0 || total.requests > 0 else { return nil }
            if unpricedOnly && total.unpricedRequests == 0 { return nil }
            return (agentId: "", model: entry.model, metrics: WindowMetrics(total))
        }
        return finalizeModels(summed)
    }

    private static func finalizeModels(
        _ summed: [(agentId: String, model: String, metrics: WindowMetrics)]
    ) -> [ModelRow] {
        let totalTokens = summed.reduce(0) { $0 + $1.metrics.tokens }
        return summed.map { item in
            let share = totalTokens > 0 ? Double(item.metrics.tokens) / Double(totalTokens) * 100.0 : 0
            let agentName = item.agentId.isEmpty ? "—" : agentDisplayName(item.agentId)
            return ModelRow(
                id: "\(item.agentId)::\(item.model)",
                model: item.model,
                agentId: item.agentId,
                agentName: agentName,
                metrics: item.metrics,
                sharePercent: share
            )
        }
    }

    private static func buildFoldedPopoverModels(_ entries: [BreakdownEntry]) -> [ModelRow] {
        var grouped: [String: [WindowTotal]] = [:]
        for entry in entries where entry.last30D.tokens > 0 || entry.last30D.requests > 0 {
            let folded = UsageSummaryBuilder.displayModelName(entry.model)
            grouped[folded, default: []].append(entry.last30D)
        }
        let summed = grouped.map { model, totals in
            (agentId: "", model: model, metrics: WindowMetrics.sum(totals))
        }
        return finalizeModels(summed).sorted { lhs, rhs in
            if lhs.metrics.costUsd != rhs.metrics.costUsd { return lhs.metrics.costUsd > rhs.metrics.costUsd }
            if lhs.metrics.tokens != rhs.metrics.tokens { return lhs.metrics.tokens > rhs.metrics.tokens }
            return lhs.model < rhs.model
        }
    }

    private static func buildFoldedPopoverModelsFromByModel(_ entries: [ByModel]) -> [ModelRow] {
        var grouped: [String: [WindowTotal]] = [:]
        for entry in entries where entry.last30D.tokens > 0 || entry.last30D.requests > 0 {
            let folded = UsageSummaryBuilder.displayModelName(entry.model)
            grouped[folded, default: []].append(entry.last30D)
        }
        let summed = grouped.map { model, totals in
            (agentId: "", model: model, metrics: WindowMetrics.sum(totals))
        }
        return finalizeModels(summed).sorted { lhs, rhs in
            if lhs.metrics.costUsd != rhs.metrics.costUsd { return lhs.metrics.costUsd > rhs.metrics.costUsd }
            if lhs.metrics.tokens != rhs.metrics.tokens { return lhs.metrics.tokens > rhs.metrics.tokens }
            return lhs.model < rhs.model
        }
    }

    private static func sortModels(
        _ rows: [ModelRow],
        by column: ModelSortColumn,
        direction: SortDirection
    ) -> [ModelRow] {
        let asc = direction == .ascending
        return rows.sorted { lhs, rhs in
            switch column {
            case .model:
                if lhs.model != rhs.model { return asc ? lhs.model < rhs.model : lhs.model > rhs.model }
            case .agent:
                if lhs.agentName != rhs.agentName { return asc ? lhs.agentName < rhs.agentName : lhs.agentName > rhs.agentName }
            case .share:
                if lhs.sharePercent != rhs.sharePercent { return asc ? lhs.sharePercent < rhs.sharePercent : lhs.sharePercent > rhs.sharePercent }
            case .input:
                if lhs.metrics.inputTokens != rhs.metrics.inputTokens { return asc ? lhs.metrics.inputTokens < rhs.metrics.inputTokens : lhs.metrics.inputTokens > rhs.metrics.inputTokens }
            case .cacheHit:
                if lhs.metrics.cacheHitPercent != rhs.metrics.cacheHitPercent { return asc ? lhs.metrics.cacheHitPercent < rhs.metrics.cacheHitPercent : lhs.metrics.cacheHitPercent > rhs.metrics.cacheHitPercent }
            case .output:
                if lhs.metrics.outputTokens != rhs.metrics.outputTokens { return asc ? lhs.metrics.outputTokens < rhs.metrics.outputTokens : lhs.metrics.outputTokens > rhs.metrics.outputTokens }
            case .tps:
                switch (lhs.metrics.tokensPerSecond, rhs.metrics.tokensPerSecond) {
                case let (l?, r?):
                    if l != r { return asc ? l < r : l > r }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
            case .requests:
                if lhs.metrics.requests != rhs.metrics.requests { return asc ? lhs.metrics.requests < rhs.metrics.requests : lhs.metrics.requests > rhs.metrics.requests }
            case .cost:
                if lhs.metrics.costUsd != rhs.metrics.costUsd { return asc ? lhs.metrics.costUsd < rhs.metrics.costUsd : lhs.metrics.costUsd > rhs.metrics.costUsd }
            }
            if lhs.metrics.costUsd != rhs.metrics.costUsd { return lhs.metrics.costUsd > rhs.metrics.costUsd }
            if lhs.metrics.tokens != rhs.metrics.tokens { return lhs.metrics.tokens > rhs.metrics.tokens }
            return lhs.model < rhs.model
        }
    }

    // MARK: - Series

    private static func buildIntraday(
        _ entries: [HourlyToday],
        generatedAt: String,
        now: Date,
        timeZone: TimeZone
    ) -> (slots: [IntradaySlot], peak: IntradaySlot?, nowHour: Int?) {
        let calendar = UsageFormat.dayCalendar(timeZone)
        let generatedDate = UsageFormat.instant(generatedAt)
        let isSnapshotToday: Bool
        let nowHour: Int?
        if let generatedDate, calendar.isDate(generatedDate, inSameDayAs: now) {
            isSnapshotToday = true
            nowHour = calendar.component(.hour, from: now)
        } else {
            isSnapshotToday = false
            nowHour = nil
        }

        var tokensByHour = Array(repeating: 0, count: 24)
        var costByHour = Array(repeating: 0.0, count: 24)
        var reqByHour = Array(repeating: 0, count: 24)

        for entry in entries {
            guard let hour = parseHour(entry.hour, timeZone: timeZone), (0..<24).contains(hour) else { continue }
            tokensByHour[hour] += entry.tokens
            costByHour[hour] += entry.costUsd ?? 0
            reqByHour[hour] += entry.requests ?? 0
        }

        let peakValue = tokensByHour.max() ?? 0
        let peakHour = peakValue > 0 ? tokensByHour.firstIndex(of: peakValue) : nil

        let slots = (0..<24).map { hour in
            IntradaySlot(
                hour: hour,
                tokens: tokensByHour[hour],
                costUsd: costByHour[hour],
                requests: reqByHour[hour],
                isFuture: isSnapshotToday && (nowHour.map { hour > $0 } ?? false),
                isPeak: peakHour == hour
            )
        }
        let peakSlot = peakHour.map { slots[$0] }
        return (slots: slots, peak: peakSlot, nowHour: nowHour)
    }

    private static func parseHour(_ raw: String, timeZone: TimeZone) -> Int? {
        if let date = UsageFormat.instant(raw) {
            return UsageFormat.dayCalendar(timeZone).component(.hour, from: date)
        }
        if let intValue = Int(raw.trimmingCharacters(in: .whitespaces)), (0..<24).contains(intValue) {
            return intValue
        }
        if let tIndex = raw.firstIndex(of: "T") {
            let afterT = raw[raw.index(after: tIndex)...]
            let prefix = afterT.prefix(2)
            if let hour = Int(prefix), (0..<24).contains(hour) {
                return hour
            }
        }
        return nil
    }

    private static func buildTrendBars(
        _ daily: [Daily],
        days: Int,
        generatedAt: String,
        timeZone: TimeZone
    ) -> [TrendBar] {
        guard let instant = UsageFormat.instant(generatedAt) else { return [] }
        let calendar = UsageFormat.dayCalendar(timeZone)
        let end = calendar.startOfDay(for: instant)
        let neededHistory = days + 6
        guard let historyStart = calendar.date(byAdding: .day, value: -(neededHistory - 1), to: end) else { return [] }

        let keyFormatter = DateFormatter()
        keyFormatter.locale = Locale(identifier: "en_US_POSIX")
        keyFormatter.calendar = calendar
        keyFormatter.timeZone = timeZone
        keyFormatter.dateFormat = "yyyy-MM-dd"

        let shortFormatter = DateFormatter()
        shortFormatter.locale = Locale(identifier: "en_US_POSIX")
        shortFormatter.calendar = calendar
        shortFormatter.timeZone = timeZone
        shortFormatter.dateFormat = "MM-dd"

        var byDate: [String: Daily] = [:]
        for entry in daily {
            byDate[entry.date] = entry
        }

        var history: [(date: String, short: String, tokens: Int, cost: Double, requests: Int?, unpriced: Int?)] = []
        for offset in 0..<neededHistory {
            guard let day = calendar.date(byAdding: .day, value: offset, to: historyStart) else { continue }
            let key = keyFormatter.string(from: day)
            if let entry = byDate[key] {
                history.append((
                    date: key,
                    short: shortFormatter.string(from: day),
                    tokens: entry.tokens,
                    cost: entry.costUsd,
                    requests: entry.requests,
                    unpriced: entry.unpricedRequests
                ))
            } else {
                history.append((
                    date: key,
                    short: shortFormatter.string(from: day),
                    tokens: 0,
                    cost: 0,
                    requests: 0,
                    unpriced: 0
                ))
            }
        }

        let startIndex = max(0, history.count - days)
        let windowSlice = Array(history[startIndex...])
        let maxCost = windowSlice.map(\.cost).max() ?? 0
        let peakIndex: Int?
        if maxCost > 0 {
            peakIndex = windowSlice.indices.max { windowSlice[$0].cost < windowSlice[$1].cost }
        } else {
            let maxTokens = windowSlice.map(\.tokens).max() ?? 0
            peakIndex = maxTokens > 0 ? windowSlice.indices.max { windowSlice[$0].tokens < windowSlice[$1].tokens } : nil
        }

        return windowSlice.enumerated().map { idx, item in
            let globalIdx = startIndex + idx
            let rollingStart = max(0, globalIdx - 6)
            let rollingSlice = history[rollingStart...globalIdx]
            let avgCost = rollingSlice.isEmpty ? 0 : rollingSlice.reduce(0.0) { $0 + $1.cost } / Double(rollingSlice.count)
            let hasUnknownInAvg = rollingSlice.contains { $0.requests == nil || $0.unpriced == nil }
            let avgRequests = hasUnknownInAvg ? nil : rollingSlice.reduce(0) { $0 + ($1.requests ?? 0) }
            let avgUnpriced = hasUnknownInAvg ? nil : rollingSlice.reduce(0) { $0 + ($1.unpriced ?? 0) }
            return TrendBar(
                date: item.date,
                shortLabel: item.short,
                tokens: item.tokens,
                costUsd: item.cost,
                requests: item.requests,
                unpricedRequests: item.unpriced,
                avg7dCostUsd: avgCost,
                avg7dRequests: avgRequests,
                avg7dUnpricedRequests: avgUnpriced,
                hasUnknownPricingInAvg: hasUnknownInAvg,
                isPeak: peakIndex == idx
            )
        }
    }

    private static func buildProfile24h(
        _ entries: [HourlyProfileEntry]?
    ) -> (slots: [ProfileSlot], hasData: Bool, peakShare: Double, offPeakShare: Double) {
        var tokensByHour = Array(repeating: 0, count: 24)
        var costByHour = Array(repeating: 0.0, count: 24)
        var reqByHour = Array(repeating: 0, count: 24)
        let hasData = !(entries ?? []).isEmpty

        for entry in entries ?? [] {
            guard (0..<24).contains(entry.hourOfDay) else { continue }
            tokensByHour[entry.hourOfDay] += entry.tokens
            costByHour[entry.hourOfDay] += entry.costUsd
            reqByHour[entry.hourOfDay] += entry.requests
        }

        let slots = (0..<24).map { hour in
            ProfileSlot(
                hour: hour,
                tokens: tokensByHour[hour],
                costUsd: costByHour[hour],
                requests: reqByHour[hour],
                isPeak: (9..<12).contains(hour) || (14..<18).contains(hour)
            )
        }
        let total = slots.reduce(0) { $0 + $1.tokens }
        let peakTokens = slots.filter(\.isPeak).reduce(0) { $0 + $1.tokens }
        let peakShare = total > 0 ? Double(peakTokens) / Double(total) * 100.0 : 0
        let offPeakShare = total > 0 ? max(0, 100.0 - peakShare) : 0
        return (slots: slots, hasData: hasData, peakShare: peakShare, offPeakShare: offPeakShare)
    }

    // MARK: - Quartile Heatmap & 6-Month Rollup

    private static func buildTelemetryHeatmap(
        daily: [Daily],
        generatedAt: String,
        timeZone: TimeZone
    ) -> TelemetryHeatmap? {
        guard let instant = UsageFormat.instant(generatedAt) else { return nil }
        let dayCount = UsageHeatmapBuilder.dayCount
        let calendar = UsageFormat.dayCalendar(timeZone)
        let end = calendar.startOfDay(for: instant)
        guard let start = calendar.date(byAdding: .day, value: -(dayCount - 1), to: end) else { return nil }

        let keyFormatter = DateFormatter()
        keyFormatter.locale = Locale(identifier: "en_US_POSIX")
        keyFormatter.calendar = calendar
        keyFormatter.timeZone = timeZone
        keyFormatter.dateFormat = "yyyy-MM-dd"

        let monthFormatter = DateFormatter()
        monthFormatter.locale = Locale(identifier: "en_US_POSIX")
        monthFormatter.calendar = calendar
        monthFormatter.timeZone = timeZone
        monthFormatter.dateFormat = "MMM"

        let monthKeyFormatter = DateFormatter()
        monthKeyFormatter.locale = Locale(identifier: "en_US_POSIX")
        monthKeyFormatter.calendar = calendar
        monthKeyFormatter.timeZone = timeZone
        monthKeyFormatter.dateFormat = "yyyy-MM"

        var entries: [String: Daily] = [:]
        for entry in daily {
            guard let day = UsageFormat.dayDate(entry.date, timeZone: timeZone), day >= start, day <= end else { continue }
            entries[entry.date] = entry
        }

        let nonZeroSorted = entries.values.map(\.tokens).filter { $0 > 0 }.sorted()
        let q1: Int
        let q2: Int
        let q3: Int
        if nonZeroSorted.isEmpty {
            q1 = 0
            q2 = 0
            q3 = 0
        } else {
            let maxIdx = Double(nonZeroSorted.count - 1)
            q1 = nonZeroSorted[Int((maxIdx * 0.25).rounded(.down))]
            q2 = nonZeroSorted[Int((maxIdx * 0.50).rounded(.down))]
            q3 = nonZeroSorted[Int((maxIdx * 0.75).rounded(.down))]
        }

        func level(for tokens: Int) -> Int {
            guard tokens > 0 else { return 0 }
            if tokens > q3 { return 4 }
            if tokens > q2 { return 3 }
            if tokens > q1 { return 2 }
            return 1
        }

        let leading = calendar.component(.weekday, from: start) - 1 // Sunday = 1
        let cellCount = ((leading + dayCount + 6) / 7) * 7
        var weeks: [UsageHeatmapWeek] = []
        var lastLabeledMonth: Int?
        var hasMissingDays = false
        var activeDays = 0
        var totalTokens = 0
        var totalCost = 0.0
        var totalRequests = 0
        var totalUnpriced = 0
        var totalHasUnknownPricing = false

        for week in 0..<(cellCount / 7) {
            var days: [UsageHeatmapDay] = []
            var monthLabel: String?
            for weekday in 0..<7 {
                let index = week * 7 + weekday
                let offset = index - leading
                guard offset >= 0, offset < dayCount,
                      let day = calendar.date(byAdding: .day, value: offset, to: start) else {
                    days.append(UsageHeatmapDay(id: index, date: nil, tokens: nil, costUsd: nil, requests: nil, unpricedRequests: nil, level: 0))
                    continue
                }
                let date = keyFormatter.string(from: day)
                let entry = entries[date]
                if entry == nil {
                    hasMissingDays = true
                } else if let entry {
                    if entry.tokens > 0 { activeDays += 1 }
                    totalTokens += entry.tokens
                    totalCost += entry.costUsd
                    if let reqs = entry.requests, let unp = entry.unpricedRequests {
                        totalRequests += reqs
                        totalUnpriced += unp
                    } else {
                        totalHasUnknownPricing = true
                    }
                }
                let month = calendar.component(.month, from: day)
                if (offset == 0 || calendar.component(.day, from: day) == 1), month != lastLabeledMonth {
                    monthLabel = monthFormatter.string(from: day)
                    lastLabeledMonth = month
                }
                let dayLevel = entry.map { level(for: $0.tokens) } ?? 0
                days.append(UsageHeatmapDay(
                    id: index,
                    date: date,
                    tokens: entry?.tokens,
                    costUsd: entry?.costUsd,
                    requests: entry?.requests,
                    unpricedRequests: entry?.unpricedRequests,
                    level: dayLevel
                ))
            }
            weeks.append(UsageHeatmapWeek(id: week, monthLabel: monthLabel, days: days))
        }

        let labeled = weeks.indices.filter { weeks[$0].monthLabel != nil }
        if labeled.count > 1, labeled[1] - labeled[0] < 3 {
            weeks[labeled[0]].monthLabel = nil
        }

        let heatmap = UsageHeatmap(
            weeks: weeks,
            startDate: keyFormatter.string(from: start),
            endDate: keyFormatter.string(from: end),
            hasMissingDays: hasMissingDays
        )

        // 6 calendar months ending at `end`'s month, reusing deduplicated in-range `entries`.
        let endMonthComponents = calendar.dateComponents([.year, .month], from: end)
        let endMonthStart = calendar.date(from: endMonthComponents) ?? end
        struct MonthAccumulator {
            var tokens = 0
            var cost = 0.0
            var requests = 0
            var unpriced = 0
            var hasUnknownPricing = false
        }
        var monthTotals: [String: MonthAccumulator] = [:]
        for entry in entries.values {
            guard let day = UsageFormat.dayDate(entry.date, timeZone: timeZone) else { continue }
            let key = monthKeyFormatter.string(from: day)
            var current = monthTotals[key, default: MonthAccumulator()]
            current.tokens += entry.tokens
            current.cost += entry.costUsd
            if let reqs = entry.requests, let unp = entry.unpricedRequests {
                current.requests += reqs
                current.unpriced += unp
            } else {
                current.hasUnknownPricing = true
            }
            monthTotals[key] = current
        }

        var rollup: [MonthlyRollup] = []
        for back in stride(from: 5, through: 0, by: -1) {
            guard let monthDate = calendar.date(byAdding: .month, value: -back, to: endMonthStart) else { continue }
            let key = monthKeyFormatter.string(from: monthDate)
            let label = monthFormatter.string(from: monthDate).uppercased()
            let bucket = monthTotals[key] ?? MonthAccumulator()
            rollup.append(MonthlyRollup(
                id: key,
                label: label,
                tokens: bucket.tokens,
                costUsd: bucket.cost,
                requests: bucket.hasUnknownPricing ? nil : bucket.requests,
                unpricedRequests: bucket.hasUnknownPricing ? nil : bucket.unpriced,
                hasUnknownPricing: bucket.hasUnknownPricing
            ))
        }

        return TelemetryHeatmap(
            heatmap: heatmap,
            activeDays: activeDays,
            dayCount: dayCount,
            total180dTokens: totalTokens,
            total180dCostUsd: totalCost,
            total180dRequests: totalHasUnknownPricing ? nil : totalRequests,
            total180dUnpricedRequests: totalHasUnknownPricing ? nil : totalUnpriced,
            hasUnknownPricing: totalHasUnknownPricing,
            monthlyRollup: rollup
        )
    }
}
