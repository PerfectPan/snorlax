import XCTest
import SnorlaxKit

final class UsageSummaryTests: XCTestCase {
    /// 3 minutes after the fixture's sync at 2026-10-23T02:35:11.901Z.
    private let now = UsageFormat.instant("2026-10-23T02:38:11.901Z")!

    func testDayWindowsTopListsAndStatusComeFromTheSnapshot() throws {
        let summary = try UsageSummaryBuilder.make(
            SnapshotLoader.load(Fixtures.data("snapshot")),
            now: now,
            timeZone: TimeZone(identifier: "Asia/Shanghai")!
        )

        XCTAssertEqual(summary.menuTitle, "81.2M")
        XCTAssertEqual(summary.windows.map(\.id), ["today", "last7d", "last30d"])
        XCTAssertEqual(summary.windows.map(\.title), ["Today", "7 days", "30 days"])
        XCTAssertEqual(summary.windows.map(\.tokensText), ["81.2M", "412M", "1.61B"])
        XCTAssertEqual(summary.windows.map(\.costText), ["$312.40", "$1,583.20", "$6,190.70"])
        XCTAssertEqual(summary.windows.map(\.unpricedRequests), [0, 0, 0])

        XCTAssertEqual(summary.topAgents.map(\.name), ["claude-code", "codex"])
        XCTAssertEqual(summary.topAgents.map(\.tokensText), ["81.2M", "12.3M"])
        XCTAssertEqual(summary.topModels.map(\.name), ["claude-opus-5-5", "gpt-6.2"])
        XCTAssertEqual(summary.devices.map(\.name), ["MacBook Pro", "Mac mini"])
        XCTAssertEqual(summary.devices.map(\.isThisDevice), [true, false])
        XCTAssertEqual(Array(summary.topAgents.prefix(UsageSummaryBuilder.widgetAgentLimit)).map(\.name), [
            "claude-code", "codex"
        ])

        XCTAssertEqual(summary.daily.map(\.date), ["2026-09-24", "2026-10-22", "2026-10-23"])
        XCTAssertEqual(summary.daily.map(\.tokens), [41_234_567, 81_234_567, 12_345_678])
        XCTAssertEqual(summary.timeZone.identifier, "Asia/Shanghai")
        XCTAssertEqual(summary.heatmap?.endDate, "2026-10-23")
        XCTAssertEqual(summary.heatmap?.weeks.flatMap(\.days).compactMap(\.date).count, 180)
        XCTAssertEqual(summary.heatmap?.weeks.flatMap(\.days).first { $0.date == "2026-10-23" }?.tokens, 12_345_678)


        XCTAssertEqual(
            summary.statusLine,
            "Last scan 3 min ago · sync ok at 3 min ago · grok 2"
        )
    }

    func testDailyBarsCarryRealDatesInTheSnapshotZone() throws {
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(Fixtures.data("snapshot")))

        XCTAssertEqual(summary.daily.map { UsageFormat.dayLabel($0.day!, timeZone: summary.timeZone) }, [
            "9/24", "10/22", "10/23"
        ])
        // 2026-10-22 00:00 in Asia/Shanghai is 2026-10-21 16:00 UTC.
        XCTAssertEqual(summary.daily[1].day?.timeIntervalSince1970, UsageFormat.dayDate("2026-10-22", timeZone: summary.timeZone)?.timeIntervalSince1970)
    }

    func testPartiallyUnpricedWindowsShowALowerBound() throws {
        var text = String(decoding: try Fixtures.data("snapshot"), as: UTF8.self)
        let range = try XCTUnwrap(text.range(of: "\"unpricedRequests\": 0"))
        text.replaceSubrange(range, with: "\"unpricedRequests\": 3")
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(Data(text.utf8)))
        XCTAssertEqual(summary.windows.map(\.unpricedRequests), [3, 0, 0])
        XCTAssertEqual(summary.windows[0].costLabel, "≥ $312.40")
        XCTAssertEqual(summary.windows[1].costLabel, "$1,583.20")
    }

    func testAFullyUnpricedWindowShowsUnpricedWithoutAnAmount() throws {
        // The fixture's today window counts 2210 requests; make all of them unpriced.
        var text = String(decoding: try Fixtures.data("snapshot"), as: UTF8.self)
        let range = try XCTUnwrap(text.range(of: "\"unpricedRequests\": 0"))
        text.replaceSubrange(range, with: "\"unpricedRequests\": 2210")
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(Data(text.utf8)))

        XCTAssertEqual(summary.windows[0].costLabel, "unpriced")
        XCTAssertEqual(summary.windows[1].costLabel, "$1,583.20")
    }

    func testRowsWithoutTodayTokensAreFiltered() throws {
        let snapshot = self.snapshot(
            agents: [("claude-code", 100), ("gemini", 0)],
            models: [("claude-opus-5-5", 100), ("idle-model", 0)],
            devices: [
                ("6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", "MacBook Pro", true, 100),
                ("0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3", "Mac mini", false, 50),
                ("c3b2a1d0-8e9f-4a1b-b3c5-d7e9f0a1b2c3", nil, false, 0)
            ]
        )
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(snapshot))

        XCTAssertEqual(summary.topAgents.map(\.name), ["claude-code"])
        XCTAssertEqual(summary.topModels.map(\.name), ["claude-opus-5-5"])
        XCTAssertEqual(summary.devices.map(\.name), ["MacBook Pro", "Mac mini"])
    }

    func testTopModelsFoldEffortSuffixesAndCasingForDisplay() throws {
        func window(_ tokens: Int, cost: Double, requests: Int, unpriced: Int) -> String {
            "{\"tokens\": \(tokens), \"inputTokens\": \(tokens), \"outputTokens\": 0, \"cacheReadTokens\": 0, \"costUsd\": \(cost), \"requests\": \(requests), \"sessions\": 0, \"unpricedRequests\": \(unpriced)}"
        }
        func model(_ name: String, _ tokens: Int, cost: Double, requests: Int, unpriced: Int) -> String {
            let w = window(tokens, cost: cost, requests: requests, unpriced: unpriced)
            return "{\"model\": \"\(name)\", \"today\": \(w), \"last7d\": \(w), \"last30d\": \(w)}"
        }
        let entries = [
            model("gemini-4-neon-medium", 200_000, cost: 1.5, requests: 2, unpriced: 0),
            model("Gemini-4-Neon-High", 300_000, cost: 2.0, requests: 3, unpriced: 0),
            model("gemini-4-neon-xhigh", 500_000, cost: 4.5, requests: 4, unpriced: 0),
            model("gemini-4-hydrogen-tiered-high", 150_000, cost: 0.4, requests: 1, unpriced: 0),
            model("GLM-5.3-Flash", 400_000, cost: 0.0, requests: 5, unpriced: 5),
            model("glm-5.3-flash", 200_000, cost: 0.25, requests: 2, unpriced: 0),
            model("gpt-5.1-codex-max", 100_000, cost: 0.8, requests: 1, unpriced: 0),
            model("-high", 50_000, cost: 0.0, requests: 1, unpriced: 1),
            model("gemini-4-neon-low", 0, cost: 0.0, requests: 0, unpriced: 0)
        ]
        let total = window(1_900_000, cost: 9.45, requests: 19, unpriced: 6)
        let text = """
        {"schemaVersion": 1, "generatedAt": "2026-10-23T02:35:12.482Z", "timeZone": "Asia/Shanghai",
         "totals": {"today": \(total), "last7d": \(total), "last30d": \(total)},
         "byAgent": [],
         "byModel": [\(entries.joined(separator: ","))],
         "byDevice": [],
         "daily": [], "hourlyToday": [],
         "status": {"lastScanAt": null, "sync": {"state": "ok", "at": null}, "failuresByAgent": {}, "paired": false}}
        """
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(Data(text.utf8)))

        XCTAssertEqual(summary.topModels.map(\.name), [
            "gemini-4-neon",
            "glm-5.3-flash",
            "gemini-4-hydrogen",
            "gpt-5.1-codex-max",
            "-high"
        ])
        XCTAssertEqual(summary.topModels[0].tokens, 1_000_000)
        XCTAssertEqual(summary.topModels[0].costLabel, "$8.00")
        XCTAssertEqual(summary.topModels[0].requests, 9)
        XCTAssertEqual(summary.topModels[1].tokens, 600_000)
        XCTAssertEqual(summary.topModels[1].costLabel, "≥ $0.25")
        XCTAssertEqual(summary.topModels[1].requests, 7)
        XCTAssertEqual(summary.topModels[1].unpricedRequests, 5)
        XCTAssertEqual(summary.topModels[2].costLabel, "$0.40")
        XCTAssertEqual(summary.topModels[3].costLabel, "$0.80")
        XCTAssertEqual(summary.topModels[4].costLabel, "unpriced")
    }

    func testUnnamedDevicesAreDescribed() throws {
        let snapshot = self.snapshot(
            agents: [("claude-code", 100)],
            models: [("claude-opus-5-5", 100)],
            devices: [
                ("aaaaaaaa-4a3b-4c5d-9e6f-7a8b9c0d1e2f", nil, true, 100),
                ("0123abcd-8e9f-4a1b-b3c5-d7e9f0a1b2c3", "  ", false, 50)
            ]
        )
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(snapshot))

        XCTAssertEqual(summary.devices.map(\.name), ["This Mac", "0123abcd"])
    }

    func testASingleLocalDeviceNeedsNoDevicesSection() throws {
        let snapshot = self.snapshot(
            agents: [("claude-code", 100)],
            models: [("claude-opus-5-5", 100)],
            devices: [("6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", "MacBook Pro", true, 100)]
        )
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(snapshot))

        XCTAssertTrue(summary.devices.isEmpty)
    }

    func testADeviceWithNoUsageTodayDoesNotLeaveALoneLocalList() throws {
        let snapshot = self.snapshot(
            agents: [("claude-code", 100)],
            models: [("claude-opus-5-5", 100)],
            devices: [
                ("6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", "MacBook Pro", true, 100),
                ("0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3", "Mac mini", false, 0)
            ]
        )
        let summary = try UsageSummaryBuilder.make(SnapshotLoader.load(snapshot))

        XCTAssertTrue(summary.devices.isEmpty, "only the zero-usage remote was filtered; the lone local row must hide too")
    }

    func testDeviceListLabelMarksThisMacOnlyWhenTheNameDoesNot() throws {
        let unnamed = try UsageSummaryBuilder.make(SnapshotLoader.load(self.snapshot(
            agents: [("claude-code", 100)],
            models: [("claude-opus-5-5", 100)],
            devices: [
                ("6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", nil, true, 100),
                ("0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3", "Mac mini", false, 50)
            ]
        )))
        XCTAssertEqual(unnamed.devices.map(\.listLabel), ["This Mac", "Mac mini"])

        let named = try UsageSummaryBuilder.make(SnapshotLoader.load(self.snapshot(
            agents: [("claude-code", 100)],
            models: [("claude-opus-5-5", 100)],
            devices: [
                ("6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", "MacBook Pro", true, 100),
                ("0b2a4d6c-8e9f-4a1b-b3c5-d7e9f0a1b2c3", "Mac mini", false, 50)
            ]
        )))
        XCTAssertEqual(named.devices.map(\.listLabel), ["MacBook Pro · this Mac", "Mac mini"])
    }

    func testRelativeTimes() throws {
        let zone = TimeZone(identifier: "Asia/Shanghai")!
        // "2026-10-23T02:35:10.205Z" with fractional seconds, and 2026-10-23T02:35:10Z without.
        let withFraction = UsageFormat.instant("2026-10-23T02:35:10.205Z")
        let withoutFraction = UsageFormat.instant("2026-10-23T02:35:10Z")

        XCTAssertNotNil(withFraction)
        // The whole-second form sits 205 ms behind the fixture's .205.
        XCTAssertEqual(withoutFraction!.timeIntervalSince(withFraction!), -0.205, accuracy: 0.0001)
        XCTAssertEqual(UsageFormat.instantText("2026-10-23T02:35:10Z", now: UsageFormat.instant("2026-10-23T02:35:40Z")!, timeZone: zone), "just now")
        XCTAssertEqual(UsageFormat.instantText("2026-10-23T02:35:10Z", now: UsageFormat.instant("2026-10-23T02:38:10Z")!, timeZone: zone), "3 min ago")
        XCTAssertEqual(UsageFormat.instantText("2026-10-23T02:35:10Z", now: UsageFormat.instant("2026-10-23T04:35:10Z")!, timeZone: zone), "2 hr ago")
        XCTAssertEqual(UsageFormat.instantText("2026-10-22T02:35:10Z", now: UsageFormat.instant("2026-10-23T02:35:10Z")!, timeZone: zone), "1 day ago")
        XCTAssertEqual(UsageFormat.instantText("2026-10-20T02:35:10Z", now: UsageFormat.instant("2026-10-23T02:35:10Z")!, timeZone: zone), "3 days ago")
        // A week old shows the local date-time in the given zone.
        XCTAssertEqual(UsageFormat.instantText("2026-10-16T02:35:10Z", now: UsageFormat.instant("2026-10-23T02:35:10Z")!, timeZone: zone), "2026-10-16 10:35")
        XCTAssertNil(UsageFormat.instantText("not a time", now: now, timeZone: zone))
    }

    func testChartDayParsing() throws {
        let zone = TimeZone(identifier: "Asia/Shanghai")!
        let day = UsageFormat.dayDate("2026-10-22", timeZone: zone)

        XCTAssertNotNil(day)
        XCTAssertEqual(UsageFormat.dayLabel(day!, timeZone: zone), "10/22")
        XCTAssertNil(UsageFormat.dayDate("2026/10/22", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026-02-30", timeZone: zone))
    }

    func testChartDayParsingAcrossDSTGapMidnights() throws {
        // Both midnights do not exist: the zones jump from 00:00 straight to
        // 01:00, and a non-lenient date formatter rejects the input entirely.
        let santiago = TimeZone(identifier: "America/Santiago")!
        let santiagoDay = UsageFormat.dayDate("2026-09-06", timeZone: santiago)
        XCTAssertNotNil(santiagoDay)
        XCTAssertEqual(UsageFormat.dayLabel(santiagoDay!, timeZone: santiago), "9/6")
        let havana = TimeZone(identifier: "America/Havana")!
        let havanaDay = UsageFormat.dayDate("2026-03-08", timeZone: havana)
        XCTAssertNotNil(havanaDay)
        XCTAssertEqual(UsageFormat.dayLabel(havanaDay!, timeZone: havana), "3/8")
    }

    // MARK: - Custom snapshots

    private func snapshot(
        agents: [(name: String, tokens: Int)],
        models: [(name: String, tokens: Int)],
        devices: [(id: String, name: String?, isThisDevice: Bool, tokens: Int)]
    ) -> Data {
        func window(_ tokens: Int) -> String {
            "{\"tokens\": \(tokens), \"inputTokens\": \(tokens), \"outputTokens\": 0, \"cacheReadTokens\": 0, \"costUsd\": 0.0, \"requests\": 1, \"sessions\": 0, \"unpricedRequests\": 0}"
        }
        func agent(_ name: String, _ tokens: Int) -> String {
            "{\"agent\": \"\(name)\", \"today\": \(window(tokens)), \"last7d\": \(window(tokens)), \"last30d\": \(window(tokens))}"
        }
        func model(_ name: String, _ tokens: Int) -> String {
            "{\"model\": \"\(name)\", \"today\": \(window(tokens)), \"last7d\": \(window(tokens)), \"last30d\": \(window(tokens))}"
        }
        func device(_ id: String, _ name: String?, _ isThisDevice: Bool, _ tokens: Int) -> String {
            let nameJson = name.map { "\"\($0)\"" } ?? "null"
            return "{\"deviceId\": \"\(id)\", \"name\": \(nameJson), \"isThisDevice\": \(isThisDevice), \"lastPushAt\": null, \"today\": \(window(tokens)), \"last7d\": \(window(tokens)), \"last30d\": \(window(tokens))}"
        }
        let text = """
        {"schemaVersion": 1, "generatedAt": "2026-10-23T02:35:12.482Z", "timeZone": "Asia/Shanghai",
         "totals": {"today": \(window(100)), "last7d": \(window(100)), "last30d": \(window(100))},
         "byAgent": [\(agents.map { agent($0.name, $0.tokens) }.joined(separator: ","))],
         "byModel": [\(models.map { model($0.name, $0.tokens) }.joined(separator: ","))],
         "byDevice": [\(devices.map { device($0.id, $0.name, $0.isThisDevice, $0.tokens) }.joined(separator: ","))],
         "daily": [], "hourlyToday": [],
         "status": {"lastScanAt": null, "sync": {"state": "ok", "at": null}, "failuresByAgent": {}, "paired": false}}
        """
        return Data(text.utf8)
    }
}
