import Foundation
import XCTest
import SnorlaxKit

final class TelemetryDeckTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func makeWindowTotal(
        tokens: Int = 0,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cacheReadTokens: Int = 0,
        cacheWriteTokens: Int? = 0,
        reasoningTokens: Int? = 0,
        costUsd: Double = 0,
        requests: Int = 0,
        sessions: Int = 0,
        unpricedRequests: Int = 0,
        timedOutputTokens: Int? = nil,
        durationMs: Double? = nil,
        timedRequests: Int? = nil
    ) -> WindowTotal {
        WindowTotal(
            cacheReadTokens: cacheReadTokens,
            cacheWriteTokens: cacheWriteTokens,
            costUsd: costUsd,
            durationMs: durationMs,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            reasoningTokens: reasoningTokens,
            requests: requests,
            sessions: sessions,
            timedOutputTokens: timedOutputTokens,
            timedRequests: timedRequests,
            tokens: tokens,
            unpricedRequests: unpricedRequests
        )
    }

    private func makeSnapshot(
        breakdown: [BreakdownEntry]? = nil,
        daily: [Daily] = [],
        hourlyToday: [HourlyToday] = [],
        hourlyProfile30D: [HourlyProfileEntry]? = nil,
        byDevice: [ByDevice] = [],
        byAgent: [ByAgent] = [],
        byModel: [ByModel] = [],
        quotas: [DeviceQuota]? = nil,
        totals: Totals? = nil,
        generatedAt: String = "2026-06-15T14:30:00Z",
        timeZone: String = "UTC"
    ) -> Snapshot {
        let zero = makeWindowTotal()
        return Snapshot(
            breakdown: breakdown,
            byAgent: byAgent,
            byDevice: byDevice,
            byModel: byModel,
            daily: daily,
            generatedAt: generatedAt,
            hourlyProfile30D: hourlyProfile30D,
            hourlyToday: hourlyToday,
            quotas: quotas,
            schemaVersion: 1,
            status: SnapshotStatus(
                failuresByAgent: [:],
                lastScanAt: generatedAt,
                paired: byDevice.count > 1,
                sync: SnapshotSync(at: generatedAt, state: byDevice.count > 1 ? .ok : .unpaired)
            ),
            timeZone: timeZone,
            totals: totals ?? Totals(last180D: zero, last30D: zero, last7D: zero, today: zero)
        )
    }

    func testWindowMetricsTPSAndCachePercentages() {
        let rowA = makeWindowTotal(
            tokens: 1_000_000,
            inputTokens: 900_000,
            outputTokens: 100_000,
            cacheReadTokens: 720_000,
            cacheWriteTokens: 90_000,
            reasoningTokens: 20_000,
            costUsd: 2.50,
            requests: 50,
            sessions: 5,
            unpricedRequests: 0,
            timedOutputTokens: 400,
            durationMs: 2_500.5,
            timedRequests: 10
        )
        let rowB = makeWindowTotal(
            tokens: 500_000,
            inputTokens: 400_000,
            outputTokens: 100_000,
            cacheReadTokens: 320_000,
            cacheWriteTokens: 40_000,
            costUsd: 1.50,
            requests: 25,
            sessions: 3,
            timedOutputTokens: 600,
            durationMs: 7_499.5,
            timedRequests: 15
        )
        let combined = WindowMetrics.sum([rowA, rowB])

        // Weighted TPS: (400 + 600) * 1000 / (2500.5 + 7499.5) = 100.0
        XCTAssertEqual(combined.tokensPerSecond ?? -1, 100.0, accuracy: 0.0001)
        XCTAssertEqual(combined.timedRequests, 25)
        XCTAssertEqual(combined.uncachedInputTokens, 1_300_000 - 1_040_000 - 130_000)
        XCTAssertEqual(combined.cacheHitPercent, 80.0, accuracy: 0.0001)
        XCTAssertEqual(combined.cacheWritePercent, 10.0, accuracy: 0.0001)
        XCTAssertEqual(combined.cacheMissPercent, 10.0, accuracy: 0.0001)

        // Untimed or zero duration yields nil.
        let untimed = WindowMetrics(makeWindowTotal(tokens: 100, timedOutputTokens: 100, durationMs: 0, timedRequests: 1))
        XCTAssertNil(untimed.tokensPerSecond)
        let noTimedReqs = WindowMetrics(makeWindowTotal(tokens: 100, timedOutputTokens: 100, durationMs: 500, timedRequests: 0))
        XCTAssertNil(noTimedReqs.tokensPerSecond)

        // Timed zero output returns 0.0 honestly instead of nil.
        let zeroOut = WindowMetrics(makeWindowTotal(tokens: 100, timedOutputTokens: 0, durationMs: 500, timedRequests: 1))
        XCTAssertEqual(zeroOut.tokensPerSecond ?? -1, 0.0, accuracy: 0.0001)
    }

    func testFormattingCostPerRequestAndCostPerMillion() {
        XCTAssertEqual(UsageFormat.costPerRequest(0.54, requests: 10, unpricedRequests: 0), "$0.054")
        XCTAssertEqual(UsageFormat.costPerRequest(15.0, requests: 10, unpricedRequests: 0), "$1.50")
        XCTAssertEqual(UsageFormat.costPerRequest(0.54, requests: 10, unpricedRequests: 2), "≥ $0.054")
        XCTAssertEqual(UsageFormat.costPerRequest(0.0, requests: 10, unpricedRequests: 10), "unpriced")
        XCTAssertEqual(UsageFormat.costPerRequest(0.0, requests: 0, unpricedRequests: 0), "—")

        XCTAssertEqual(UsageFormat.costPerMillion(3.84, tokens: 1_000_000, requests: 10, unpricedRequests: 0), "$3.84/M")
        XCTAssertEqual(UsageFormat.costPerMillion(0.384, tokens: 1_000_000, requests: 10, unpricedRequests: 0), "$0.384/M")
        XCTAssertEqual(UsageFormat.costPerMillion(3.84, tokens: 1_000_000, requests: 10, unpricedRequests: 1), "≥ $3.84/M")
        XCTAssertEqual(UsageFormat.costPerMillion(0.0, tokens: 1_000_000, requests: 10, unpricedRequests: 10), "unpriced")
        XCTAssertEqual(UsageFormat.costPerMillion(0.0, tokens: 0, requests: 0, unpricedRequests: 0), "—")

        XCTAssertEqual(UsageFormat.tokensPerSecond(76.44), "76.4")
        XCTAssertEqual(UsageFormat.tokensPerSecond(nil), "—")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(nil), "—")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(76.44), "76.4")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(4_119.3), "4119")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(99.95), "100")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(9_999.5), "10.0K")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(12_460), "12.5K")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(99_950), "100K")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(999_500), "1.0M")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(10_000_000), "10M")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(1_200_000_000), "1.2B")
        XCTAssertEqual(UsageFormat.compactTokensPerSecond(10_000_000_000_000), ">999B")
    }

    func testCrossFilteringAndAllNineSortColumns() {
        let zero = makeWindowTotal()
        let entry1 = BreakdownEntry(
            agent: "codex",
            deviceId: "dev-a",
            last180D: makeWindowTotal(tokens: 5_000, inputTokens: 4_000, outputTokens: 1_000, cacheReadTokens: 3_600, costUsd: 50, requests: 100),
            last30D: makeWindowTotal(tokens: 1_000, inputTokens: 800, outputTokens: 200, cacheReadTokens: 720, costUsd: 10, requests: 20, unpricedRequests: 0, timedOutputTokens: 200, durationMs: 4_000, timedRequests: 10),
            last7D: zero,
            model: "model-alpha",
            today: zero
        )
        let entry2 = BreakdownEntry(
            agent: "claude-code",
            deviceId: "dev-a",
            last180D: makeWindowTotal(tokens: 4_000, inputTokens: 3_000, outputTokens: 1_000, cacheReadTokens: 1_500, costUsd: 80, requests: 40),
            last30D: makeWindowTotal(tokens: 3_000, inputTokens: 2_500, outputTokens: 500, cacheReadTokens: 1_250, costUsd: 40, requests: 10, unpricedRequests: 4, timedOutputTokens: 500, durationMs: 5_000, timedRequests: 5),
            last7D: zero,
            model: "model-beta",
            today: zero
        )
        let entry3 = BreakdownEntry(
            agent: "opencode",
            deviceId: "dev-b",
            last180D: makeWindowTotal(tokens: 2_000, inputTokens: 1_900, outputTokens: 100, cacheReadTokens: 1_900, costUsd: 5, requests: 50),
            last30D: makeWindowTotal(tokens: 2_000, inputTokens: 1_900, outputTokens: 100, cacheReadTokens: 1_900, costUsd: 5, requests: 50, unpricedRequests: 0, timedOutputTokens: nil, durationMs: nil, timedRequests: nil),
            last7D: zero,
            model: "model-gamma",
            today: zero
        )

        let devA = ByDevice(daily: nil, deviceId: "dev-a", hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: true, last180D: nil, last30D: makeWindowTotal(tokens: 4_000, costUsd: 50, requests: 30), last7D: zero, lastPushAt: nil, name: "work-mac", today: zero)
        let devB = ByDevice(daily: nil, deviceId: "dev-b", hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: false, last180D: nil, last30D: makeWindowTotal(tokens: 2_000, costUsd: 5, requests: 50), last7D: zero, lastPushAt: "2026-06-15T14:25:00Z", name: "desk-mac", today: zero)
        let snapshot = makeSnapshot(breakdown: [entry1, entry2, entry3], byDevice: [devA, devB])

        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!

        // Device scope filters metrics, channels, models, and device labels stay real.
        let scoped = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, deviceScope: .device("dev-a"), now: now, timeZone: utc)
        XCTAssertEqual(scoped.metrics.tokens, 4_000)
        XCTAssertEqual(scoped.models.count, 2)
        XCTAssertEqual(scoped.channels.count, 2)
        XCTAssertEqual(scoped.devices.first?.statusLabel, "LOCAL")
        XCTAssertEqual(scoped.devices.last?.statusLabel, "5m")
        XCTAssertEqual(scoped.devices.first?.sharePercent ?? -1, 4_000.0 / 6_000.0 * 100.0, accuracy: 0.01)

        // Solo agent filter.
        let solo = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, deviceScope: .all, soloAgent: "codex", now: now, timeZone: utc)
        XCTAssertEqual(solo.metrics.tokens, 1_000)
        XCTAssertEqual(solo.models.map(\.model), ["model-alpha"])

        // Unpriced only filter.
        let unpriced = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, unpricedOnly: true, now: now, timeZone: utc)
        XCTAssertEqual(unpriced.models.map(\.model), ["model-beta"])
        XCTAssertEqual(unpriced.metrics.tokens, 3_000)

        // All 9 sort columns asc/desc.
        let expectedAscFirst: [(ModelSortColumn, String)] = [
            (.model, "model-alpha"),
            (.agent, "model-beta"),      // Claude Code < Codex < opencode
            (.share, "model-alpha"),     // 1000 < 2000 < 3000
            (.input, "model-alpha"),     // 800 < 1900 < 2500
            (.cacheHit, "model-beta"),   // 50% < 90% < 100%
            (.output, "model-gamma"),    // 100 < 200 < 500
            (.tps, "model-alpha"),       // 50 < 100 < nil
            (.requests, "model-beta"),   // 10 < 20 < 50
            (.cost, "model-gamma")       // 5 < 10 < 40
        ]
        for (column, firstModel) in expectedAscFirst {
            let asc = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, sortColumn: column, sortDirection: .ascending, now: now, timeZone: utc)
            XCTAssertEqual(asc.models.first?.model, firstModel, "ascending \(column)")
        }

        let expectedDescFirst: [(ModelSortColumn, String)] = [
            (.model, "model-gamma"),
            (.agent, "model-gamma"),     // opencode > Codex > Claude Code
            (.share, "model-beta"),
            (.input, "model-beta"),
            (.cacheHit, "model-gamma"),
            (.output, "model-beta"),
            (.tps, "model-beta"),        // 100 > 50 > nil
            (.requests, "model-gamma"),
            (.cost, "model-beta")
        ]
        for (column, firstModel) in expectedDescFirst {
            let desc = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, sortColumn: column, sortDirection: .descending, now: now, timeZone: utc)
            XCTAssertEqual(desc.models.first?.model, firstModel, "descending \(column)")
        }
    }

    func testPeakOffPeakAndIntradayFutureSlots() {
        let hourly = [
            HourlyToday(costUsd: 1.0, hour: "2026-06-15T09:00:00Z", requests: 2, tokens: 100),
            HourlyToday(costUsd: 5.0, hour: "2026-06-15T11:00:00Z", requests: 8, tokens: 500),
            HourlyToday(costUsd: 2.0, hour: "2026-06-15T14:00:00Z", requests: 4, tokens: 200)
        ]
        let profile = [
            HourlyProfileEntry(costUsd: 1.0, hourOfDay: 10, requests: 10, tokens: 300), // peak
            HourlyProfileEntry(costUsd: 2.0, hourOfDay: 15, requests: 20, tokens: 300), // peak
            HourlyProfileEntry(costUsd: 1.0, hourOfDay: 20, requests: 15, tokens: 400)  // off-peak
        ]
        let snapshot = makeSnapshot(hourlyToday: hourly, hourlyProfile30D: profile, generatedAt: "2026-06-15T14:30:00Z")
        let now = UsageFormat.instant("2026-06-15T14:45:00Z")!
        let deck = TelemetryDeckBuilder.build(snapshot: snapshot, now: now, timeZone: utc)

        XCTAssertEqual(deck.nowHour, 14)
        XCTAssertEqual(deck.intradaySlots.count, 24)
        XCTAssertFalse(deck.intradaySlots[14].isFuture)
        XCTAssertTrue(deck.intradaySlots[15].isFuture)
        XCTAssertTrue(deck.intradaySlots[23].isFuture)
        XCTAssertEqual(deck.intradayPeakSlot?.hour, 11)
        XCTAssertTrue(deck.intradaySlots[11].isPeak)
        XCTAssertEqual(deck.peakSharePercent, 60.0, accuracy: 0.01)
        XCTAssertEqual(deck.offPeakSharePercent, 40.0, accuracy: 0.01)
    }

    func testPreUpgradeSnapshotFallbackWithoutBreakdown() {
        let totals = Totals(
            last180D: nil,
            last30D: makeWindowTotal(tokens: 3_000, inputTokens: 2_500, outputTokens: 500, cacheReadTokens: 2_000, cacheWriteTokens: nil, reasoningTokens: nil, costUsd: 12.0, requests: 30, sessions: 4, unpricedRequests: 0, timedOutputTokens: nil, durationMs: nil, timedRequests: nil),
            last7D: makeWindowTotal(tokens: 1_000, costUsd: 4.0, requests: 10),
            today: makeWindowTotal(tokens: 200, costUsd: 0.8, requests: 2)
        )
        let agents = [
            ByAgent(agent: "codex", last180D: nil, last30D: totals.last30D, last7D: totals.last7D, today: totals.today)
        ]
        let models = [
            ByModel(last180D: nil, last30D: totals.last30D, last7D: totals.last7D, model: "model-alpha-high", today: totals.today)
        ]
        let devices = [
            ByDevice(daily: nil, deviceId: "local-1", hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: true, last180D: nil, last30D: totals.last30D, last7D: totals.last7D, lastPushAt: nil, name: nil, today: totals.today)
        ]
        let snapshot = makeSnapshot(breakdown: nil, byDevice: devices, byAgent: agents, byModel: models, totals: totals)
        let deck = TelemetryDeckBuilder.build(snapshot: snapshot, window: .last30d, now: UsageFormat.instant("2026-06-15T14:30:00Z")!, timeZone: utc)

        XCTAssertFalse(deck.hasBreakdown)
        XCTAssertFalse(deck.hasLast180d)
        XCTAssertFalse(deck.isDeviceBreakdownUnavailable)
        XCTAssertEqual(deck.metrics.tokens, 3_000)
        XCTAssertEqual(deck.metrics.cacheWriteTokens, 0)
        XCTAssertNil(deck.metrics.tokensPerSecond)
        XCTAssertEqual(deck.channels.first?.displayName, "Codex")
        XCTAssertEqual(deck.models.first?.model, "model-alpha-high")
        XCTAssertEqual(deck.models.first?.agentName, "—")
        XCTAssertFalse(deck.hasProfile24h)
        XCTAssertNil(deck.decodeFailuresLine)

        let zero = makeWindowTotal()
        let twoDeviceSnapshot = makeSnapshot(
            breakdown: nil,
            byDevice: [
                ByDevice(daily: nil, deviceId: "local-1", hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: true, last180D: nil, last30D: zero, last7D: zero, lastPushAt: nil, name: "Idle Mac", today: zero),
                ByDevice(daily: nil, deviceId: "remote-2", hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: false, last180D: nil, last30D: totals.last30D, last7D: totals.last7D, lastPushAt: nil, name: "Busy Mac", today: totals.today)
            ],
            byAgent: agents,
            byModel: models,
            totals: totals
        )
        let scopedDeck = TelemetryDeckBuilder.build(
            snapshot: twoDeviceSnapshot,
            window: .today,
            deviceScope: .device("local-1"),
            soloAgent: "codex",
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        XCTAssertTrue(scopedDeck.isDeviceBreakdownUnavailable)
        XCTAssertEqual(scopedDeck.metrics.tokens, 0)
        XCTAssertTrue(scopedDeck.channels.isEmpty)
        XCTAssertTrue(scopedDeck.models.isEmpty)
        XCTAssertNil(scopedDeck.soloAgent)
    }

    func testDecodeFailuresLineFormatsSortedAgentCounts() {
        let zero = makeWindowTotal()
        let base = makeSnapshot(byAgent: [], generatedAt: "2026-06-15T14:30:00Z")
        let healthy = TelemetryDeckBuilder.build(snapshot: base, now: UsageFormat.instant("2026-06-15T14:30:00Z")!, timeZone: utc)
        XCTAssertNil(healthy.decodeFailuresLine)

        let failingSnapshot = Snapshot(
            breakdown: nil,
            byAgent: [],
            byDevice: [],
            byModel: [],
            daily: [],
            generatedAt: "2026-06-15T14:30:00Z",
            hourlyProfile30D: nil,
            hourlyToday: [],
            quotas: nil,
            schemaVersion: 1,
            status: SnapshotStatus(
                failuresByAgent: ["codex": 2, "claude-code": 1, "grok": 0],
                lastScanAt: "2026-06-15T14:30:00Z",
                paired: false,
                sync: SnapshotSync(at: nil, state: .unpaired)
            ),
            timeZone: "UTC",
            totals: Totals(last180D: zero, last30D: zero, last7D: zero, today: zero)
        )
        let failing = TelemetryDeckBuilder.build(snapshot: failingSnapshot, now: UsageFormat.instant("2026-06-15T14:30:00Z")!, timeZone: utc)
        XCTAssertEqual(failing.decodeFailuresLine, "Decode failures: claude-code 1, codex 2")
    }

    func testErrorDialsUseDashCenterWithoutRepeatingNotchLabel() {
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"
        let timeoutQuota = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: .timeout,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .agy,
            status: .error,
            windows: []
        )
        let timeoutDial = QuotaDialBuilder.dial(for: timeoutQuota, now: now)
        XCTAssertEqual(timeoutDial.centerText, "—")
        XCTAssertEqual(timeoutDial.notchText, "ERR")
        XCTAssertEqual(timeoutDial.subtitle, "timeout")
        XCTAssertNil(timeoutDial.outerProgress)
        XCTAssertTrue(timeoutDial.isWarning)

        let unauthQuota = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: .unauthenticated,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .codex,
            status: .error,
            windows: []
        )
        let unauthDial = QuotaDialBuilder.dial(for: unauthQuota, now: now)
        XCTAssertEqual(unauthDial.centerText, "—")
        XCTAssertEqual(unauthDial.notchText, "AUTH")
        XCTAssertEqual(unauthDial.subtitle, "sign in")
        XCTAssertNil(unauthDial.outerProgress)
        XCTAssertTrue(unauthDial.isWarning)

        let unsupportedQuota = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .zhipu,
            status: .unsupported,
            windows: []
        )
        let unsupportedDial = QuotaDialBuilder.dial(for: unsupportedQuota, now: now)
        XCTAssertEqual(unsupportedDial.centerText, "—")
        XCTAssertEqual(unsupportedDial.notchText, "OFF")
        XCTAssertEqual(unsupportedDial.subtitle, "unsupported")
        XCTAssertNil(unsupportedDial.outerProgress)
        XCTAssertFalse(unsupportedDial.isWarning)
    }

    func testAntigravityAndMonthlyQuotaDialLabelsAndDetails() {
        XCTAssertEqual(QuotaDialBuilder.providerDisplayName(.agy), "Antigravity")
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"

        let agy = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .agy,
            status: .ok,
            windows: [
                QuotaWindow(group: "Gemini Models", id: "g-7d", label: "Weekly Limit Remaining", limit: nil, remaining: nil, remainingPercent: 95, resetsAt: "2026-06-17T14:30:00Z", unit: nil, used: nil, usedPercent: 5, windowSeconds: 604_800),
                QuotaWindow(group: "Gemini Models", id: "g-5h", label: "Five Hour Limit Remaining", limit: nil, remaining: nil, remainingPercent: 79, resetsAt: "2026-06-15T16:20:00Z", unit: nil, used: nil, usedPercent: 21, windowSeconds: 18_000),
                QuotaWindow(group: "Claude and GPT models", id: "3p-7d", label: "Weekly Limit Remaining", limit: nil, remaining: nil, remainingPercent: 100, resetsAt: nil, unit: nil, used: nil, usedPercent: 0, windowSeconds: 604_800),
                QuotaWindow(group: "Claude and GPT models", id: "3p-5h", label: "Five Hour Limit Remaining", limit: nil, remaining: nil, remainingPercent: 100, resetsAt: nil, unit: nil, used: nil, usedPercent: 0, windowSeconds: 18_000)
            ]
        )
        let agyDial = QuotaDialBuilder.dial(for: agy, now: now)
        XCTAssertEqual(agyDial.title, "Antigravity")
        XCTAssertEqual(agyDial.subtitle, "Gemini · 1h 50m")
        XCTAssertEqual(agyDial.notchText, "5H")
        XCTAssertEqual(agyDial.secondarySummary, "Gemini 7d 95% · Claude/GPT 5h 100%")
        XCTAssertTrue(agyDial.detailText.contains("Gemini 5h: 79%"))
        XCTAssertTrue(agyDial.detailText.contains("Claude/GPT 7d: 100%"))
        XCTAssertTrue(agyDial.accessibilitySummary.contains("Antigravity"))
        XCTAssertTrue(agyDial.accessibilitySummary.contains("Gemini 7d 95%"))

        let mcpQuota = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: "MCP", id: "mcp-1mo", label: "MCP 1mo", limit: 4_000, remaining: 3_950, remainingPercent: 99, resetsAt: "2026-07-15T14:30:00Z", unit: .requests, used: 50, usedPercent: 1, windowSeconds: 2_592_000)
            ]
        )
        let mcpDial = QuotaDialBuilder.dial(for: mcpQuota, now: now)
        XCTAssertEqual(mcpDial.notchText, "30D")
        XCTAssertEqual(mcpDial.subtitle, "max · MCP · 30d 0h")
        XCTAssertTrue(mcpDial.detailText.contains("MCP 30d: 99% (3950 left)"))

        let expiredMcp = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T10:00:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: "MCP", id: "mcp-1mo", label: "MCP 1mo", limit: 4_000, remaining: 0, remainingPercent: 0, resetsAt: "2026-06-15T14:00:00Z", unit: .requests, used: 4_000, usedPercent: 100, windowSeconds: 2_592_000)
            ]
        )
        let expiredMcpDial = QuotaDialBuilder.dial(for: expiredMcp, now: now)
        XCTAssertEqual(expiredMcpDial.centerText, "100%")
        XCTAssertTrue(expiredMcpDial.detailText.contains("MCP 30d: resetting"))
        XCTAssertFalse(expiredMcpDial.detailText.contains("0 left"))
    }

    func testQuartileHeatmapLevelsAndSixMonthRollup() {
        let calendar = UsageFormat.dayCalendar(utc)
        let end = UsageFormat.dayDate("2026-06-15", timeZone: utc)!
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.calendar = calendar
        fmt.timeZone = utc
        fmt.dateFormat = "yyyy-MM-dd"

        var daily: [Daily] = []
        let values = [0, 10, 20, 30, 40, 50, 60, 70, 80]
        for offset in 0..<values.count {
            let day = calendar.date(byAdding: .day, value: -(values.count - 1 - offset), to: end)!
            let dateStr = fmt.string(from: day)
            daily.append(Daily(costUsd: Double(values[offset]) * 0.1, date: dateStr, requests: offset, tokens: values[offset], unpricedRequests: 0))
        }

        let snapshot = makeSnapshot(daily: daily, generatedAt: "2026-06-15T14:30:00Z")
        let deck = TelemetryDeckBuilder.build(snapshot: snapshot, now: UsageFormat.instant("2026-06-15T14:30:00Z")!, timeZone: utc)

        let hm = try! XCTUnwrap(deck.telemetryHeatmap)
        XCTAssertEqual(hm.activeDays, 8)
        XCTAssertEqual(hm.total180dTokens, 360)
        XCTAssertEqual(hm.total180dCostUsd, 36.0, accuracy: 0.001)
        XCTAssertTrue(hm.heatmap.hasMissingDays)

        // Check quartile mapping on populated cells (sorted non-zero: 10..80, q1=20, q2=40, q3=60).
        let levelByDate = Dictionary(uniqueKeysWithValues: hm.heatmap.weeks.flatMap(\.days).compactMap { day -> (String, Int)? in
            guard let date = day.date, day.tokens != nil else { return nil }
            return (date, day.level)
        })
        XCTAssertEqual(levelByDate["2026-06-07"], 0) // 0
        XCTAssertEqual(levelByDate["2026-06-08"], 1) // 10 <= q1(20)
        XCTAssertEqual(levelByDate["2026-06-09"], 1) // 20 <= q1(20)
        XCTAssertEqual(levelByDate["2026-06-10"], 2) // 30 <= q2(40)
        XCTAssertEqual(levelByDate["2026-06-11"], 2) // 40 <= q2(40)
        XCTAssertEqual(levelByDate["2026-06-12"], 3) // 50 <= q3(60)
        XCTAssertEqual(levelByDate["2026-06-13"], 3) // 60 <= q3(60)
        XCTAssertEqual(levelByDate["2026-06-14"], 4) // 70 > q3(60)
        XCTAssertEqual(levelByDate["2026-06-15"], 4) // 80 > q3(60)

        XCTAssertEqual(hm.monthlyRollup.count, 6)
        XCTAssertEqual(hm.monthlyRollup.last?.label, "JUN")
        XCTAssertEqual(hm.monthlyRollup.last?.tokens, 360)
        XCTAssertEqual(hm.monthlyRollup.last?.tokensLabel, "360")
        XCTAssertEqual(hm.monthlyRollup.last?.costLabel, "$36.00")
        XCTAssertTrue(hm.monthlyRollup.last?.hasData ?? false)
        XCTAssertEqual(hm.total180dCostLabel, "$36.00")
        XCTAssertEqual(hm.monthlyRollup.first?.label, "JAN")
        XCTAssertFalse(hm.monthlyRollup.first?.hasData ?? true)
        XCTAssertEqual(hm.monthlyRollup.first?.costLabel, "—")
        XCTAssertEqual(hm.monthlyRollup.first?.tokensLabel, "—")

        let jun06 = deck.recent30dBars.first { $0.date == "2026-06-06" }
        XCTAssertTrue(jun06?.isMissing ?? false)
        XCTAssertEqual(jun06?.rollingObservedDays, 0)
        let jun07 = deck.recent30dBars.first { $0.date == "2026-06-07" }
        XCTAssertFalse(jun07?.isMissing ?? true)
        XCTAssertEqual(jun07?.rollingObservedDays, 1)
    }

    func testSoloAgentRemainsActiveWhenSwitchingToEmptyWindow() {
        let zero = makeWindowTotal()
        let entry = BreakdownEntry(
            agent: "codex",
            deviceId: "dev-a",
            last180D: makeWindowTotal(tokens: 5_000, costUsd: 10, requests: 5),
            last30D: makeWindowTotal(tokens: 3_000, costUsd: 6, requests: 3),
            last7D: makeWindowTotal(tokens: 1_000, costUsd: 2, requests: 1),
            model: "model-alpha",
            today: zero
        )
        let other = BreakdownEntry(
            agent: "claude-code",
            deviceId: "dev-a",
            last180D: makeWindowTotal(tokens: 400, costUsd: 1, requests: 1),
            last30D: makeWindowTotal(tokens: 400, costUsd: 1, requests: 1),
            last7D: makeWindowTotal(tokens: 400, costUsd: 1, requests: 1),
            model: "model-beta",
            today: makeWindowTotal(tokens: 400, costUsd: 1, requests: 1)
        )
        let snapshot = makeSnapshot(breakdown: [entry, other])
        let deck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: .today,
            deviceScope: .all,
            soloAgent: "codex",
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )

        XCTAssertEqual(deck.soloAgent, "codex")
        XCTAssertEqual(deck.metrics.tokens, 0)
        XCTAssertTrue(deck.models.isEmpty)
        XCTAssertFalse(deck.channels.contains { $0.agentId == "codex" })
    }

    func testDailyPricingCompletenessPreservesUnknownAndUnpricedStates() {
        let daily: [Daily] = [
            // Out-of-range day (>180 days ago) must be excluded from 6-month rollup.
            Daily(costUsd: 99.0, date: "2025-12-01", requests: 5, tokens: 999, unpricedRequests: 0),
            // Legacy entry with unknown pricing completeness in May.
            Daily(costUsd: 5.0, date: "2026-05-10", requests: nil, tokens: 500, unpricedRequests: nil),
            // Fully unpriced day in April.
            Daily(costUsd: 0.0, date: "2026-04-10", requests: 4, tokens: 400, unpricedRequests: 4),
            // Partially unpriced day in June (also inside 7d/30d trend bars).
            Daily(costUsd: 12.0, date: "2026-06-14", requests: 10, tokens: 1_000, unpricedRequests: 2),
            // Duplicate date entry should be deduplicated by the map, not double-counted.
            Daily(costUsd: 12.0, date: "2026-06-14", requests: 10, tokens: 1_000, unpricedRequests: 2),
            // Fully priced day in June.
            Daily(costUsd: 8.0, date: "2026-06-15", requests: 5, tokens: 800, unpricedRequests: 0)
        ]

        let snapshot = makeSnapshot(daily: daily, generatedAt: "2026-06-15T14:30:00Z")
        let deck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: .last30d,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )

        let hm = try! XCTUnwrap(deck.telemetryHeatmap)
        XCTAssertTrue(hm.hasUnknownPricing)
        XCTAssertEqual(hm.total180dCostLabel, "cost n/a")

        let byMonth = Dictionary(uniqueKeysWithValues: hm.monthlyRollup.map { ($0.label, $0) })
        XCTAssertEqual(byMonth["APR"]?.costLabel, "unpriced")
        XCTAssertEqual(byMonth["MAY"]?.costLabel, "cost n/a")
        XCTAssertTrue(byMonth["MAY"]?.hasUnknownPricing ?? false)
        XCTAssertEqual(byMonth["JUN"]?.tokens, 1_800)
        XCTAssertEqual(byMonth["JUN"]?.costLabel, "≥ $20.00")

        // TrendBar preserves optional pricing completeness and partial/full unpriced labels.
        let jun14 = deck.recent30dBars.first { $0.date == "2026-06-14" }
        XCTAssertEqual(jun14?.costLabel, "≥ $12.00")
        XCTAssertEqual(jun14?.avg7dCostText, "≥ $1.71")
        XCTAssertEqual(jun14?.requests, 10)
        XCTAssertEqual(jun14?.unpricedRequests, 2)

        let jun15 = deck.recent30dBars.first { $0.date == "2026-06-15" }
        XCTAssertEqual(jun15?.costLabel, "$8.00")
        XCTAssertEqual(jun15?.avg7dCostText, "≥ $2.86")

        let may10 = deck.recent30dBars.first { $0.date == "2026-05-10" }
        XCTAssertNil(may10) // outside 30d window

        // Fully unpriced 7d rolling window shows "unpriced" rather than "$0.00".
        let unpricedRecent = [
            Daily(costUsd: 0.0, date: "2026-06-15", requests: 4, tokens: 400, unpricedRequests: 4)
        ]
        let unpricedDeck = TelemetryDeckBuilder.build(
            snapshot: makeSnapshot(daily: unpricedRecent, generatedAt: "2026-06-15T14:30:00Z"),
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        let unpricedJun15 = unpricedDeck.recent7dBars.first { $0.date == "2026-06-15" }
        XCTAssertEqual(unpricedJun15?.costLabel, "unpriced")
        XCTAssertEqual(unpricedJun15?.avg7dCostText, "unpriced")

        // Check a legacy entry inside 30d trend bars propagates unknown flag to avg7dCostText.
        let legacyRecent = [
            Daily(costUsd: 4.0, date: "2026-06-13", requests: nil, tokens: 400, unpricedRequests: nil),
            Daily(costUsd: 8.0, date: "2026-06-15", requests: 5, tokens: 800, unpricedRequests: 0)
        ]
        let legacyDeck = TelemetryDeckBuilder.build(
            snapshot: makeSnapshot(daily: legacyRecent, generatedAt: "2026-06-15T14:30:00Z"),
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        let jun13 = legacyDeck.recent7dBars.first { $0.date == "2026-06-13" }
        let legacyJun15 = legacyDeck.recent7dBars.first { $0.date == "2026-06-15" }
        XCTAssertNil(jun13?.requests)
        XCTAssertEqual(jun13?.costLabel, "cost n/a")
        XCTAssertTrue(legacyJun15?.hasUnknownPricingInAvg ?? false)
        XCTAssertEqual(legacyJun15?.avg7dCostText, "cost n/a")
    }

    func testDeviceRowActivityAndStableDeviceOptionsOrder() {
        let zero = makeWindowTotal()
        let devLocal = ByDevice(
            daily: nil,
            deviceId: "dev-local",
            hourlyProfile30D: nil,
            hourlyToday: nil,
            isThisDevice: true,
            last180D: nil,
            last30D: makeWindowTotal(tokens: 10_000, costUsd: 10, requests: 10),
            last7D: zero,
            lastPushAt: nil,
            name: "alpha",
            today: zero
        )
        let devRemote = ByDevice(
            daily: nil,
            deviceId: "dev-remote",
            hourlyProfile30D: nil,
            hourlyToday: nil,
            isThisDevice: false,
            last180D: nil,
            last30D: makeWindowTotal(tokens: 2_000, costUsd: 2, requests: 2),
            last7D: zero,
            lastPushAt: "2026-06-15T14:25:00Z",
            name: "beta",
            today: makeWindowTotal(tokens: 500, costUsd: 1, requests: 1)
        )
        let snapshot = makeSnapshot(byDevice: [devLocal, devRemote])
        let todayDeck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: .today,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )

        // devices sorted by selected window (today): dev-remote first.
        XCTAssertEqual(todayDeck.devices.map(\.deviceId), ["dev-remote", "dev-local"])
        // allDeviceOptions keeps stable 30d order: dev-local first.
        XCTAssertEqual(todayDeck.allDeviceOptions.map(\.deviceId), ["dev-local", "dev-remote"])
        // Local device with 30d usage remains active even when today == 0.
        XCTAssertTrue(todayDeck.devices.first { $0.deviceId == "dev-local" }?.isActive ?? false)
    }

    func testDeviceShortLabelsUseEllipsisWithoutMidWordCutAtThirteenChars() {
        let zero = makeWindowTotal()
        func dev(_ id: String, _ name: String, _ tokens: Int) -> ByDevice {
            ByDevice(
                daily: nil, deviceId: id, hourlyProfile30D: nil, hourlyToday: nil,
                isThisDevice: false, last180D: nil, last30D: makeWindowTotal(tokens: tokens),
                last7D: zero, lastPushAt: nil, name: name, today: zero
            )
        }
        let deck = TelemetryDeckBuilder.build(
            snapshot: makeSnapshot(byDevice: [
                dev("d-13", "studio-node-1", 600),
                dev("d-14", "studio-node-12", 500),
                dev("d-16", "workstation-node", 400),
                dev("d-17", "workstation-node1", 300),
                dev("d-sp", "studio-node  beta-x", 200),
                dev("d-em", "", 150),
                dev("d-un", "实验室💻笔记本-超长名称测试甲乙丙丁", 100)
            ]),
            window: .last30d,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        let byId = Dictionary(uniqueKeysWithValues: deck.devices.map { ($0.deviceId, $0) })

        XCTAssertEqual(byId["d-13"]?.shortLabel, "studio-node-1")
        XCTAssertEqual(byId["d-14"]?.shortLabel, "studio-node-…")
        XCTAssertEqual(byId["d-14"]?.consoleShortLabel, "studio-node-12")
        XCTAssertEqual(byId["d-16"]?.consoleShortLabel, "workstation-node")
        XCTAssertEqual(byId["d-17"]?.consoleShortLabel, "workstation-nod…")
        // Trailing whitespace before ellipsis is trimmed cleanly.
        XCTAssertEqual(byId["d-sp"]?.shortLabel, "studio-node…")
        // Empty name falls back to deviceId prefix.
        XCTAssertEqual(byId["d-em"]?.shortLabel, "d-em")
        // Unicode / emoji characters are sliced by grapheme cluster, never split.
        XCTAssertTrue(byId["d-un"]?.shortLabel.hasSuffix("…") ?? false)
        XCTAssertEqual(byId["d-un"]?.shortLabel.count, 13)
        XCTAssertEqual(byId["d-un"]?.consoleShortLabel.count, 16)
    }

    func testPatchbayFilterQueryFacetsAgentAndWeightedSummary() {
        let zero = makeWindowTotal()
        let entry1 = BreakdownEntry(
            agent: "codex",
            deviceId: "dev-a",
            last180D: zero,
            last30D: makeWindowTotal(
                tokens: 1_000, inputTokens: 800, outputTokens: 200, cacheReadTokens: 720,
                costUsd: 10, requests: 20, unpricedRequests: 2,
                timedOutputTokens: 200, durationMs: 4_000, timedRequests: 10
            ),
            last7D: zero,
            model: "model-alpha-pro",
            today: zero
        )
        let entry2 = BreakdownEntry(
            agent: "opencode",
            deviceId: "dev-a",
            last180D: zero,
            last30D: makeWindowTotal(
                tokens: 3_000, inputTokens: 2_500, outputTokens: 500, cacheReadTokens: 1_500,
                costUsd: 40, requests: 30, unpricedRequests: 0,
                timedOutputTokens: 500, durationMs: 5_000, timedRequests: 5
            ),
            last7D: zero,
            model: "model-beta-fast",
            today: zero
        )
        let entry3 = BreakdownEntry(
            agent: "claude-code",
            deviceId: "dev-a",
            last180D: zero,
            last30D: makeWindowTotal(
                tokens: 6_000, inputTokens: 5_000, outputTokens: 1_000, cacheReadTokens: 4_500,
                costUsd: 50, requests: 50, unpricedRequests: 5
            ),
            last7D: zero,
            model: "model-gamma-lite",
            today: zero
        )
        let snapshot = makeSnapshot(breakdown: [entry1, entry2, entry3])
        let deck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: .last30d,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )

        // Inactive filter returns full deck totals and 100% share.
        let inactive = deck.filterPatchbay(PatchbayFilter())
        XCTAssertEqual(inactive.rows.count, 3)
        XCTAssertEqual(inactive.summary.tokens, 10_000)
        XCTAssertEqual(inactive.sharePercent, 100.0, accuracy: 0.01)

        // Multi-term query matching model + agent display name.
        let multi = deck.filterPatchbay(PatchbayFilter(query: "alpha  CODEX"))
        XCTAssertEqual(multi.rows.map(\.model), ["model-alpha-pro"])
        XCTAssertEqual(multi.sharePercent, 10.0, accuracy: 0.01)
        XCTAssertEqual(multi.summary.costUsd, 10.0, accuracy: 0.001)

        // Timed facet recomputes weighted cacheHitPercent and tokensPerSecond across matched rows.
        let timed = deck.filterPatchbay(PatchbayFilter(facet: .timed))
        XCTAssertEqual(timed.rows.count, 2)
        XCTAssertEqual(timed.sharePercent, 40.0, accuracy: 0.01)
        XCTAssertEqual(timed.summary.costUsd, 50.0, accuracy: 0.001)
        XCTAssertEqual(timed.summary.cacheHitPercent, 2_220.0 / 3_300.0 * 100.0, accuracy: 0.01)
        XCTAssertEqual(timed.summary.tokensPerSecond ?? -1, 700.0 * 1000.0 / 9_000.0, accuracy: 0.01)

        // Unpriced facet.
        let unpriced = deck.filterPatchbay(PatchbayFilter(facet: .unpriced))
        XCTAssertEqual(Set(unpriced.rows.map(\.model)), Set(["model-alpha-pro", "model-gamma-lite"]))
        XCTAssertEqual(unpriced.sharePercent, 70.0, accuracy: 0.01)

        // Agent filter combined with empty-match query.
        let agentMatch = deck.filterPatchbay(PatchbayFilter(agentId: "opencode"))
        XCTAssertEqual(agentMatch.rows.map(\.model), ["model-beta-fast"])

        let empty = deck.filterPatchbay(PatchbayFilter(query: "no-such-model", agentId: "codex"))
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertEqual(empty.sharePercent, 0.0, accuracy: 0.001)
        XCTAssertEqual(empty.summary.tokens, 0)
        XCTAssertEqual(empty.summary.costUsd, 0.0, accuracy: 0.001)

        // When Solo is active, stale patchbay agentId is ignored so the UI cannot hide an active filter.
        let soloDeck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: .last30d,
            soloAgent: "claude-code",
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        XCTAssertFalse(soloDeck.showsPatchbayAgentFilter)
        let soloFiltered = soloDeck.filterPatchbay(PatchbayFilter(agentId: "codex"))
        XCTAssertEqual(soloFiltered.rows.map(\.model), ["model-gamma-lite"])
        XCTAssertEqual(soloFiltered.sharePercent, 100.0, accuracy: 0.01)

        // When only one channel is active in the window, stale patchbay agentId is ignored.
        let todaySingle = BreakdownEntry(
            agent: "opencode",
            deviceId: "dev-a",
            last180D: zero,
            last30D: zero,
            last7D: zero,
            model: "model-only-today",
            today: makeWindowTotal(tokens: 500, costUsd: 1, requests: 1)
        )
        let singleDeck = TelemetryDeckBuilder.build(
            snapshot: makeSnapshot(breakdown: [entry1, todaySingle]),
            window: .today,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        XCTAssertFalse(singleDeck.showsPatchbayAgentFilter)
        XCTAssertEqual(singleDeck.filterPatchbay(PatchbayFilter(agentId: "codex")).rows.map(\.model), ["model-only-today"])

        // Legacy snapshots without breakdown ignore agentId because model rows carry no agent id.
        let legacySnapshot = makeSnapshot(
            breakdown: nil,
            byAgent: [
                ByAgent(agent: "codex", last180D: nil, last30D: makeWindowTotal(tokens: 500, costUsd: 1, requests: 1), last7D: zero, today: zero),
                ByAgent(agent: "claude-code", last180D: nil, last30D: makeWindowTotal(tokens: 500, costUsd: 1, requests: 1), last7D: zero, today: zero)
            ],
            byModel: [
                ByModel(last180D: nil, last30D: makeWindowTotal(tokens: 1_000, costUsd: 2, requests: 2), last7D: zero, model: "model-legacy", today: zero)
            ]
        )
        let legacyDeck = TelemetryDeckBuilder.build(
            snapshot: legacySnapshot,
            window: .last30d,
            now: UsageFormat.instant("2026-06-15T14:30:00Z")!,
            timeZone: utc
        )
        XCTAssertFalse(legacyDeck.showsPatchbayAgentFilter)
        XCTAssertEqual(legacyDeck.filterPatchbay(PatchbayFilter(agentId: "codex")).rows.map(\.model), ["model-legacy"])
    }

    func testQuotaDialsPromoteBottleneckAndFlagLowBalancesAndResetExpiry() {
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"
        let devB = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3"
        let codex = DeviceQuota(
            accountKey: "acct:0123456789abcdef",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: "Work",
            observedAt: "2026-06-15T14:00:00Z",
            plan: "pro",
            provider: .codex,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "5h", label: "5h", limit: nil, remaining: nil, remainingPercent: 80, resetsAt: "2026-06-15T17:00:00Z", unit: nil, used: nil, usedPercent: 20, windowSeconds: 18_000),
                QuotaWindow(group: nil, id: "7d", label: "7d", limit: nil, remaining: nil, remainingPercent: 12, resetsAt: "2026-06-18T00:00:00Z", unit: nil, used: nil, usedPercent: 88, windowSeconds: 604_800)
            ]
        )
        let deepseekLow = DeviceQuota(
            accountKey: "slot:default",
            balances: [QuotaBalance(available: true, granted: nil, id: "cny", limit: nil, remaining: 8.5, toppedUp: nil, unit: .cny, unlimited: false)],
            deviceId: devB,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:20:00Z",
            plan: nil,
            provider: .deepseek,
            status: .ok,
            windows: []
        )
        let zhipuExpired = DeviceQuota(
            accountKey: "slot:sub2",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T10:00:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "5h", label: "5h", limit: nil, remaining: nil, remainingPercent: 10, resetsAt: "2026-06-15T14:00:00Z", unit: nil, used: nil, usedPercent: 90, windowSeconds: 18_000)
            ]
        )

        let snap = makeSnapshot(
            byDevice: [
                ByDevice(daily: nil, deviceId: devA, hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: true, last180D: nil, last30D: makeWindowTotal(), last7D: makeWindowTotal(), lastPushAt: nil, name: "A", today: makeWindowTotal()),
                ByDevice(daily: nil, deviceId: devB, hourlyProfile30D: nil, hourlyToday: nil, isThisDevice: false, last180D: nil, last30D: makeWindowTotal(), last7D: makeWindowTotal(), lastPushAt: nil, name: "B", today: makeWindowTotal())
            ],
            quotas: [codex, deepseekLow, zhipuExpired]
        )

        let allDeck = TelemetryDeckBuilder.build(snapshot: snap, deviceScope: .all, now: now, timeZone: utc)
        XCTAssertEqual(allDeck.quotaDials.count, 3)
        XCTAssertEqual(allDeck.quotaDials.map(\.provider), [.zhipu, .codex, .deepseek])

        let zpDial = allDeck.quotaDials[0]
        XCTAssertTrue(zpDial.subtitle.contains("resetting"))
        XCTAssertFalse(zpDial.isWarning)
        XCTAssertEqual(zpDial.centerText, "100%")
        XCTAssertEqual(zpDial.title, "Zhipu · sub2")

        let codexDial = allDeck.quotaDials[1]
        XCTAssertEqual(codexDial.notchText, "7D")
        XCTAssertEqual(codexDial.centerText, "12%")
        XCTAssertEqual(codexDial.innerProgress ?? -1, 0.8, accuracy: 0.001)
        XCTAssertTrue(codexDial.isWarning)
        XCTAssertEqual(codexDial.title, "Codex · Work")

        let dsDial = allDeck.quotaDials[2]
        XCTAssertEqual(dsDial.notchText, "CNY")
        XCTAssertTrue(dsDial.isWarning)

        let devADeck = TelemetryDeckBuilder.build(snapshot: snap, deviceScope: .device(devA), now: now, timeZone: utc)
        XCTAssertEqual(devADeck.quotaDials.map(\.provider), [.zhipu, .codex])
    }

    func testQuotaDialsHandleCountOnlyExhaustedHugeBalancesAndSharedSlotsAcrossDevices() {
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"
        let devB = "0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3"

        let agyExhausted = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:00:00Z",
            plan: nil,
            provider: .agy,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "daily", label: "Daily", limit: nil, remaining: 0, remainingPercent: nil, resetsAt: "2026-06-16T00:00:00Z", unit: .requests, used: nil, usedPercent: nil, windowSeconds: 86_400)
            ]
        )
        let agyDial = QuotaDialBuilder.dial(for: agyExhausted, now: now)
        XCTAssertTrue(agyDial.isWarning)
        XCTAssertEqual(agyDial.centerText, "0")
        XCTAssertEqual(agyDial.outerProgress ?? -1, 0.08, accuracy: 0.0001)

        let hugeBalance = DeviceQuota(
            accountKey: "slot:default",
            balances: [
                QuotaBalance(available: true, granted: 1e20, id: "usd", limit: nil, remaining: 1e20, toppedUp: nil, unit: .usd, unlimited: false)
            ],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:00:00Z",
            plan: nil,
            provider: .deepseek,
            status: .ok,
            windows: []
        )
        let hugeDial = QuotaDialBuilder.dial(for: hugeBalance, now: now)
        XCTAssertEqual(hugeDial.centerText, "$1e+20")
        XCTAssertEqual(hugeDial.subtitle, "gift $1e+20")

        let sharedA = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: "Alpha",
            observedAt: "2026-06-15T14:20:00Z",
            plan: "pro",
            provider: .zhipu,
            status: .ok,
            windows: []
        )
        let sharedB = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devB,
            errorCode: nil,
            label: "Beta",
            observedAt: "2026-06-15T14:10:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: []
        )
        let sharedNewerError = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devB,
            errorCode: .timeout,
            label: "Error",
            observedAt: "2026-06-15T14:29:00Z",
            plan: nil,
            provider: .zhipu,
            status: .error,
            windows: []
        )
        let allDials = QuotaDialBuilder.build(
            quotas: [sharedB, sharedNewerError, sharedA],
            deviceScope: .all,
            now: now
        )
        XCTAssertEqual(allDials.count, 1)
        XCTAssertEqual(allDials.first?.title, "Zhipu · Alpha")

        let devBDials = QuotaDialBuilder.build(
            quotas: [sharedA, sharedB],
            deviceScope: .device(devB),
            now: now
        )
        XCTAssertEqual(devBDials.count, 1)
        XCTAssertEqual(devBDials.first?.title, "Zhipu · Beta")
    }

    func testMultiCurrencyBalancePrefersHealthyBalanceAndListsSecondary() {
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"
        let multi = DeviceQuota(
            accountKey: "slot:default",
            balances: [
                QuotaBalance(available: true, granted: nil, id: "cny", limit: nil, remaining: 0, toppedUp: nil, unit: .cny, unlimited: false),
                QuotaBalance(available: true, granted: nil, id: "usd", limit: nil, remaining: 20, toppedUp: nil, unit: .usd, unlimited: false)
            ],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:00:00Z",
            plan: nil,
            provider: .deepseek,
            status: .ok,
            windows: []
        )
        let dial = QuotaDialBuilder.dial(for: multi, now: now)
        XCTAssertFalse(dial.isWarning)
        XCTAssertEqual(dial.centerText, "$20")
        XCTAssertEqual(dial.notchText, "USD")
        XCTAssertTrue(dial.subtitle.contains("¥0"))
        XCTAssertNil(dial.secondarySummary)

        let lowPositiveCny = DeviceQuota(
            accountKey: "slot:default",
            balances: [
                QuotaBalance(available: true, granted: nil, id: "cny", limit: nil, remaining: 1, toppedUp: nil, unit: .cny, unlimited: false),
                QuotaBalance(available: true, granted: nil, id: "usd", limit: nil, remaining: 20, toppedUp: nil, unit: .usd, unlimited: false)
            ],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:00:00Z",
            plan: nil,
            provider: .deepseek,
            status: .ok,
            windows: []
        )
        let dialLowCny = QuotaDialBuilder.dial(for: lowPositiveCny, now: now)
        XCTAssertFalse(dialLowCny.isWarning)
        XCTAssertEqual(dialLowCny.centerText, "$20")
        XCTAssertTrue(dialLowCny.subtitle.contains("¥1"))
    }

    func testQuotaDialAuditEdgeCases() {
        let now = UsageFormat.instant("2026-06-15T14:30:00Z")!
        let devA = "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f"

        // 1. Mixed windows + balances preserve balance lines in tooltip.
        let mixed = DeviceQuota(
            accountKey: "acct:0123456789abcdef",
            balances: [
                QuotaBalance(available: true, granted: nil, id: "credits", limit: nil, remaining: 42.5, toppedUp: nil, unit: .credits, unlimited: false)
            ],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: "pro",
            provider: .codex,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "5h", label: "5h", limit: nil, remaining: nil, remainingPercent: 73, resetsAt: "2026-06-15T17:00:00Z", unit: nil, used: nil, usedPercent: 27, windowSeconds: 18_000),
                QuotaWindow(group: nil, id: "7d", label: "7d", limit: nil, remaining: nil, remainingPercent: 50, resetsAt: "2026-06-20T00:00:00Z", unit: nil, used: nil, usedPercent: 50, windowSeconds: 604_800)
            ]
        )
        let mixedDial = QuotaDialBuilder.dial(for: mixed, now: now)
        XCTAssertTrue(mixedDial.detailText.contains("7d: 50%"))
        XCTAssertTrue(mixedDial.detailText.contains("5h: 73%"))
        XCTAssertTrue(mixedDial.detailText.contains("CR: 42.5"))

        // 2. Live primary + expired secondary reports "resetting", not "100%".
        let liveWithExpiredSecondary = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T10:00:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "5h", label: "5h", limit: nil, remaining: nil, remainingPercent: 40, resetsAt: "2026-06-15T16:00:00Z", unit: nil, used: nil, usedPercent: 60, windowSeconds: 18_000),
                QuotaWindow(group: nil, id: "7d", label: "7d", limit: nil, remaining: nil, remainingPercent: 0, resetsAt: "2026-06-15T14:00:00Z", unit: nil, used: nil, usedPercent: 100, windowSeconds: 604_800)
            ]
        )
        let secDial = QuotaDialBuilder.dial(for: liveWithExpiredSecondary, now: now)
        XCTAssertEqual(secDial.centerText, "40%")
        XCTAssertNil(secDial.innerProgress)
        XCTAssertEqual(secDial.secondarySummary, "7d resetting")
        XCTAssertTrue(secDial.detailText.contains("7d: resetting"))
        XCTAssertFalse(secDial.detailText.contains("7d: 100%"))
        XCTAssertTrue(secDial.accessibilitySummary.contains("7d resetting"))

        // 3. Derived percentage window retains finite remaining count in tooltip.
        let derived = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: "max",
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: "MCP", id: "mcp-30d", label: "MCP 30d", limit: 4_000, remaining: 3_950, remainingPercent: nil, resetsAt: "2026-07-15T14:30:00Z", unit: .requests, used: 50, usedPercent: nil, windowSeconds: 2_592_000)
            ]
        )
        let derivedDial = QuotaDialBuilder.dial(for: derived, now: now)
        XCTAssertEqual(derivedDial.centerText, "99%")
        XCTAssertTrue(derivedDial.detailText.contains("MCP 30d: 99% (3950 left)"))

        // 4. Exact day durations (28, 29, 30, 31) never collapse onto 30D/30d.
        for days in [28, 29, 30, 31] {
            let quota = DeviceQuota(
                accountKey: "slot:default",
                balances: [],
                deviceId: devA,
                errorCode: nil,
                label: nil,
                observedAt: "2026-06-15T14:25:00Z",
                plan: nil,
                provider: .zhipu,
                status: .ok,
                windows: [
                    QuotaWindow(group: nil, id: "w-\(days)", label: "\(days)d", limit: nil, remaining: nil, remainingPercent: 80, resetsAt: nil, unit: nil, used: nil, usedPercent: 20, windowSeconds: Double(days * 86_400))
                ]
            )
            let dial = QuotaDialBuilder.dial(for: quota, now: now)
            XCTAssertEqual(dial.notchText, "\(days)D")
            XCTAssertTrue(dial.detailText.contains("\(days)d: 80%"))
        }

        // 5. Empty ok Antigravity fallback uses neutral no-data state without "AGY".
        let emptyAgy = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .agy,
            status: .ok,
            windows: []
        )
        let emptyDial = QuotaDialBuilder.dial(for: emptyAgy, now: now)
        XCTAssertNil(emptyDial.outerProgress)
        XCTAssertEqual(emptyDial.centerText, "—")
        XCTAssertEqual(emptyDial.notchText, "N/A")
        XCTAssertEqual(emptyDial.subtitle, "no data")
        XCTAssertFalse(emptyDial.isWarning)
        XCTAssertFalse(emptyDial.accessibilitySummary.contains("AGY"))

        // 6. Oversized finite whole-day duration never traps on Int conversion.
        let hugeWindow = DeviceQuota(
            accountKey: "slot:default",
            balances: [],
            deviceId: devA,
            errorCode: nil,
            label: nil,
            observedAt: "2026-06-15T14:25:00Z",
            plan: nil,
            provider: .zhipu,
            status: .ok,
            windows: [
                QuotaWindow(group: nil, id: "huge", label: "Custom", limit: nil, remaining: nil, remainingPercent: 50, resetsAt: nil, unit: nil, used: nil, usedPercent: 50, windowSeconds: 1e30)
            ]
        )
        let hugeDial = QuotaDialBuilder.dial(for: hugeWindow, now: now)
        XCTAssertEqual(hugeDial.notchText, "CUST")
    }
}
