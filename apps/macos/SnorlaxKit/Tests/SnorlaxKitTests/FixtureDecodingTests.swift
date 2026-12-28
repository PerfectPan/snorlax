import XCTest
import SnorlaxKit

final class FixtureDecodingTests: XCTestCase {
    func testDecodesEveryProtocolFixture() throws {
        _ = try JSONDecoder().decode(Bucket.self, from: Fixtures.data("bucket"))
        _ = try JSONDecoder().decode(Doctor.self, from: Fixtures.data("doctor"))
        let failure = try JSONDecoder().decode(Failure.self, from: Fixtures.data("failure"))
        XCTAssertEqual(failure.error.code, "data-dir")
        XCTAssertFalse(failure.ok)
        _ = try JSONDecoder().decode(Ok.self, from: Fixtures.data("ok"))
        _ = try JSONDecoder().decode(PairResult.self, from: Fixtures.data("pair-result"))
        let quotaResult = try JSONDecoder().decode(QuotaResult.self, from: Fixtures.data("quota-result"))
        XCTAssertTrue(quotaResult.ok)
        XCTAssertFalse(quotaResult.targets.isEmpty)
        XCTAssertFalse(quotaResult.quotas.isEmpty)
        let refresh = try JSONDecoder().decode(RefreshResult.self, from: Fixtures.data("refresh-result"))
        XCTAssertEqual(refresh.records, 412)
        XCTAssertEqual(refresh.sync.pushed, 9)
        let snapshot = try SnapshotLoader.load(Fixtures.data("snapshot"))
        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.timeZone, "Asia/Shanghai")
        XCTAssertEqual(snapshot.totals.today.tokens, 81_234_567)
        _ = try JSONDecoder().decode(Status.self, from: Fixtures.data("status"))
        let uninstall = try JSONDecoder().decode(UninstallResult.self, from: Fixtures.data("uninstall-result"))
        XCTAssertEqual(uninstall.keptEntries, ["logs/notes.txt", "photos"])
    }

    func testRefusesANewerSchemaVersionWithThePlanMessage() throws {
        let newer = try replacingSchemaVersion(Fixtures.data("snapshot"), with: 2)
        XCTAssertThrowsError(try SnapshotLoader.load(newer)) { error in
            XCTAssertEqual(error as? SchemaError, .newerCollector)
            XCTAssertEqual(
                (error as? LocalizedError)?.errorDescription,
                "The collector is newer than the app; update the app."
            )
        }
    }

    func testRefusesAnOlderSchemaVersion() throws {
        let older = try replacingSchemaVersion(Fixtures.data("snapshot"), with: 0)
        XCTAssertThrowsError(try SnapshotLoader.load(older)) { error in
            XCTAssertEqual(error as? SchemaError, .unsupported)
        }
    }

    func testDecodesLegacySnapshotWithNonEmptyDailyAndHourlyToday() throws {
        let window = """
        {"tokens": 1000, "inputTokens": 900, "outputTokens": 100, "cacheReadTokens": 800, "costUsd": 0.5, "requests": 2, "sessions": 1, "unpricedRequests": 0}
        """
        let legacy = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-10-23T02:35:12.482Z",
          "timeZone": "Asia/Shanghai",
          "totals": {"today": \(window), "last7d": \(window), "last30d": \(window)},
          "byAgent": [{"agent": "codex", "today": \(window), "last7d": \(window), "last30d": \(window)}],
          "byModel": [{"model": "gpt-6.2", "today": \(window), "last7d": \(window), "last30d": \(window)}],
          "byDevice": [{"deviceId": "6f1c8d2e-4a3b-4c5d-9e6f-7a8b9c0d1e2f", "name": "Mac", "isThisDevice": true, "lastPushAt": null, "today": \(window), "last7d": \(window), "last30d": \(window)}],
          "daily": [{"date": "2026-10-23", "tokens": 1000, "costUsd": 0.5}],
          "hourlyToday": [{"hour": "2026-10-23T09:00:00+08:00", "tokens": 1000}],
          "status": {"lastScanAt": null, "sync": {"state": "unpaired", "at": null}, "failuresByAgent": {}, "paired": false}
        }
        """
        let decoded = try SnapshotLoader.load(Data(legacy.utf8))
        XCTAssertNil(decoded.totals.today.cacheWriteTokens)
        XCTAssertNil(decoded.totals.today.durationMs)
        XCTAssertNil(decoded.totals.last180D)
        XCTAssertNil(decoded.breakdown)
        XCTAssertNil(decoded.hourlyProfile30D)
        XCTAssertEqual(decoded.daily.first?.tokens, 1000)
        XCTAssertNil(decoded.daily.first?.requests)
        XCTAssertEqual(decoded.hourlyToday.first?.tokens, 1000)
        XCTAssertNil(decoded.hourlyToday.first?.costUsd)
        XCTAssertNil(decoded.hourlyToday.first?.requests)
    }

    private func replacingSchemaVersion(_ data: Data, with version: Int) throws -> Data {
        var text = String(decoding: data, as: UTF8.self)
        guard let range = text.range(of: "\"schemaVersion\": 1") else {
            XCTFail("fixture has no schemaVersion")
            return data
        }
        text.replaceSubrange(range, with: "\"schemaVersion\": \(version)")
        return Data(text.utf8)
    }
}
