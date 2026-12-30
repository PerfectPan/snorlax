import XCTest
import SnorlaxKit

final class FormattingTests: XCTestCase {
    func testShortTokensUseThe812MForm() {
        XCTAssertEqual(UsageFormat.shortTokens(0), "0")
        XCTAssertEqual(UsageFormat.shortTokens(999), "999")
        XCTAssertEqual(UsageFormat.shortTokens(1000), "1K")
        XCTAssertEqual(UsageFormat.shortTokens(1500), "1.5K")
        XCTAssertEqual(UsageFormat.shortTokens(12_340_000), "12.3M")
        XCTAssertEqual(UsageFormat.shortTokens(81_234_567), "81.2M")
        XCTAssertEqual(UsageFormat.shortTokens(812_345_678), "812M")
        XCTAssertEqual(UsageFormat.shortTokens(999_499), "999K")
        XCTAssertEqual(UsageFormat.shortTokens(999_500), "1M")
        XCTAssertEqual(UsageFormat.shortTokens(1_612_345_678), "1.61B")
        XCTAssertEqual(UsageFormat.shortTokens(10_000_000), "10M")
    }

    func testCostUsesTwoFractionDigitsAndGrouping() {
        XCTAssertEqual(UsageFormat.cost(0), "$0.00")
        XCTAssertEqual(UsageFormat.cost(312.4), "$312.40")
        XCTAssertEqual(UsageFormat.cost(1583.2), "$1,583.20")
        XCTAssertEqual(UsageFormat.cost(6190.7), "$6,190.70")
    }

    func testCompactDollarFormatsTightColumnsAndThousandAbbreviation() {
        func metrics(costUsd: Double, requests: Int = 10, unpriced: Int = 0) -> WindowMetrics {
            WindowMetrics(
                tokens: 1_000,
                inputTokens: 800,
                outputTokens: 200,
                cacheReadTokens: 0,
                cacheWriteTokens: 0,
                uncachedInputTokens: 800,
                reasoningTokens: 0,
                costUsd: costUsd,
                requests: requests,
                sessions: 1,
                unpricedRequests: unpriced,
                timedOutputTokens: 0,
                durationMs: 0,
                timedRequests: 0
            )
        }

        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 0, requests: 5, unpriced: 5)), "unp")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 0, requests: 0, unpriced: 0)), "$0.00")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 12.34)), "$12.34")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 12.34, unpriced: 1)), "≥$12.34")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 312.4)), "$312")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 412.0, unpriced: 2)), "≥$412")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 1583.2)), "$1,583")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 8676.79, unpriced: 3)), "≥$8,677")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 1583.2), abbreviateThousands: true), "$1.6K")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 1583.2, unpriced: 3), abbreviateThousands: true), "≥$1.6K")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 999.6), abbreviateThousands: true), "$1.0K")
        XCTAssertEqual(UsageFormat.compactDollar(metrics(costUsd: 99.996, unpriced: 1)), "≥$100")
    }

    func testCostLabelMarksUnpricedRequests() {
        XCTAssertEqual(UsageFormat.costLabel(costText: "$312.40", requests: 2210, unpricedRequests: 0), "$312.40")
        XCTAssertEqual(UsageFormat.costLabel(costText: "$312.40", requests: 2210, unpricedRequests: 3), "≥ $312.40")
        XCTAssertEqual(UsageFormat.costLabel(costText: "$0.00", requests: 5, unpricedRequests: 5), "unpriced")
        XCTAssertEqual(UsageFormat.costLabel(costText: "$0.00", requests: 0, unpricedRequests: 0), "$0.00")
    }

    func testDayCalendarFollowsTheSnapshotZone() {
        // A zone that differs from the process zone, so an implementation that
        // ignores the argument cannot pass on any machine.
        let zone = TimeZone.current.identifier == "Asia/Shanghai"
            ? TimeZone(identifier: "America/Santiago")!
            : TimeZone(identifier: "Asia/Shanghai")!
        let calendar = UsageFormat.dayCalendar(zone)

        XCTAssertEqual(calendar.identifier, .gregorian)
        XCTAssertEqual(calendar.timeZone.identifier, zone.identifier)
    }

    func testGroupedIntFormatsSignedValues() {
        XCTAssertEqual(UsageFormat.groupedInt(0), "0")
        XCTAssertEqual(UsageFormat.groupedInt(999), "999")
        XCTAssertEqual(UsageFormat.groupedInt(1_000), "1,000")
        XCTAssertEqual(UsageFormat.groupedInt(134_247), "134,247")
        XCTAssertEqual(UsageFormat.groupedInt(-1_234), "-1,234")
        XCTAssertEqual(UsageFormat.groupedInt(Int.min), "-9,223,372,036,854,775,808")
    }

    func testDayDateValidatesStrictASCIIAndCalendarDates() {
        let zone = TimeZone(identifier: "UTC")!
        XCTAssertNotNil(UsageFormat.dayDate("2024-02-29", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026-02-29", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026-13-01", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026-00-01", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026-1-02", timeZone: zone))
        XCTAssertNil(UsageFormat.dayDate("2026/10/22", timeZone: zone))
    }
}
