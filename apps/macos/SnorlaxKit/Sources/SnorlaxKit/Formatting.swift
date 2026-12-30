import Foundation

/// Display strings for token totals and USD cost.
///
/// Token totals use a 1000-based short form so `812345678` is `812M`.
/// Fraction digits are 0 at 100 and above, 1 at 10 and above, and 2 below that;
/// trailing zeros after the decimal point are dropped. A number that rounds to
/// 1000 of a unit is shown in the next unit (`999500` is `1M`).
/// Cost always uses a `$` prefix, two fraction digits, and `,` grouping, so the
/// menu does not follow the Mac's locale.
public enum UsageFormat {
    public static func shortTokens(_ tokens: Int) -> String {
        if tokens < 1000 {
            return String(tokens)
        }
        let suffixes = ["K", "M", "B", "T"]
        var value = Double(tokens) / 1000
        var unit = 0
        while unit < suffixes.count - 1 && value >= 1000 {
            value /= 1000
            unit += 1
        }
        var places = fractionPlaces(value)
        var rounded = round(value, places: places)
        if rounded >= 1000, unit < suffixes.count - 1 {
            rounded /= 1000
            unit += 1
            places = fractionPlaces(rounded)
            rounded = round(rounded, places: places)
        }
        return render(rounded, places: places) + suffixes[unit]
    }

    public static func cost(_ usd: Double) -> String {
        let negative = usd < 0
        let cents = Int((abs(usd) * 100).rounded())
        let whole = cents / 100
        let fraction = cents % 100
        let text = "$\(grouped(whole)).\(String(format: "%02d", fraction))"
        return negative ? "-\(text)" : text
    }

    /// Compact USD total for tight table columns and window cards (`unp`, `≥$12.34`, `$312`, `≥$1,583`, or `$1.6K` when `abbreviateThousands == true`).
    public static func compactDollar(_ metrics: WindowMetrics, abbreviateThousands: Bool = false) -> String {
        if metrics.requests > 0, metrics.unpricedRequests >= metrics.requests {
            return "unp"
        }
        let prefix = metrics.unpricedRequests > 0 ? "≥" : ""
        if abbreviateThousands, metrics.costUsd >= 999.5 {
            return "\(prefix)$\(String(format: "%.1fK", locale: Locale(identifier: "en_US_POSIX"), metrics.costUsd / 1000.0))"
        }
        if metrics.costUsd >= 99.995 {
            return "\(prefix)$\(groupedInt(Int(metrics.costUsd.rounded())))"
        }
        return "\(prefix)\(cost(metrics.costUsd))"
    }

    /// Cost plus the unpriced marker. When every request in the window
    /// is unpriced the amount says nothing, so the label is just `unpriced`;
    /// when some are, the shown total is a lower bound: `≥ $x.xx`.
    public static func costLabel(costText: String, requests: Int, unpricedRequests: Int) -> String {
        guard unpricedRequests > 0 else { return costText }
        if requests > 0, unpricedRequests >= requests {
            return "unpriced"
        }
        return "≥ \(costText)"
    }

    /// Cost per request with 3 fraction digits below `$1` and 2 at `$1+`.
    public static func costPerRequest(_ usd: Double, requests: Int, unpricedRequests: Int) -> String {
        guard requests > 0 else { return "—" }
        if unpricedRequests >= requests {
            return "unpriced"
        }
        let unit = usd / Double(requests)
        let amount = unitCost(unit)
        return unpricedRequests > 0 ? "≥ \(amount)" : amount
    }

    /// Effective cost per million tokens (`$3.84/M`, `≥ $3.84/M`, `unpriced`, or `—`).
    public static func costPerMillion(_ usd: Double, tokens: Int, requests: Int, unpricedRequests: Int) -> String {
        guard tokens > 0 else { return "—" }
        if requests > 0, unpricedRequests >= requests {
            return "unpriced"
        }
        let perMillion = usd / (Double(tokens) / 1_000_000.0)
        let amount = "\(unitCost(perMillion))/M"
        return unpricedRequests > 0 ? "≥ \(amount)" : amount
    }

    /// Formatted output generation speed (`76.4`) or `"—"` when untimed.
    public static func tokensPerSecond(_ tps: Double?, decimals: Int = 1) -> String {
        guard let tps, tps.isFinite else { return "—" }
        return String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), tps)
    }

    /// Compact output generation speed for narrow columns (`76.4`, `4119`, `12.5K`, `100K`, `1.2M`, or `"—"`).
    public static func compactTokensPerSecond(_ tps: Double?) -> String {
        guard let tps, tps.isFinite else { return "—" }
        let sign = tps < 0 ? "-" : ""
        let mag = abs(tps)
        let locale = Locale(identifier: "en_US_POSIX")
        if mag < 99.95 {
            return sign + String(format: "%.1f", locale: locale, mag)
        }
        if mag < 9_999.5 {
            return sign + String(format: "%.0f", locale: locale, mag)
        }
        if mag < 99_950 {
            return sign + String(format: "%.1fK", locale: locale, mag / 1_000.0)
        }
        if mag < 999_500 {
            return sign + String(format: "%.0fK", locale: locale, mag / 1_000.0)
        }
        if mag < 9_950_000 {
            return sign + String(format: "%.1fM", locale: locale, mag / 1_000_000.0)
        }
        if mag < 999_500_000 {
            return sign + String(format: "%.0fM", locale: locale, mag / 1_000_000.0)
        }
        if mag < 9_950_000_000 {
            return sign + String(format: "%.1fB", locale: locale, mag / 1_000_000_000.0)
        }
        if mag < 999_500_000_000 {
            return sign + String(format: "%.0fB", locale: locale, mag / 1_000_000_000.0)
        }
        return sign + ">999B"
    }

    /// Compact token text for tight instrument cells (same 1000-based rules as `shortTokens`).
    public static func shortTokensCompact(_ tokens: Int) -> String {
        shortTokens(tokens)
    }

    private static func unitCost(_ usd: Double) -> String {
        let negative = usd < 0
        let absValue = abs(usd)
        let places = absValue < 1.0 ? 3 : 2
        let factor = pow(10.0, Double(places))
        let rounded = (absValue * factor).rounded() / factor
        let formatted: String
        if rounded >= 1000 {
            let scaled = Int((rounded * pow(10.0, Double(places))).rounded())
            let scaleInt = Int(factor)
            let whole = scaled / scaleInt
            let frac = scaled % scaleInt
            formatted = "$\(grouped(whole)).\(String(format: "%0\(places)d", frac))"
        } else {
            formatted = "$\(String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), rounded))"
        }
        return negative ? "-\(formatted)" : formatted
    }

    /// Format a signed integer with `,` grouping in `en_US` style without locale lookups.
    public static func groupedInt(_ value: Int) -> String {
        if value < 0 {
            return "-" + grouped(value.magnitude)
        }
        return grouped(value.magnitude)
    }

    /// A daily date like `2026-10-22` as the start of that day in `timeZone`
    /// (R8: the snapshot cut its days there). Days whose midnight does not
    /// exist in a DST-switching zone resolve to that zone's first moment of
    /// the day. nil when unparseable; parsed components must round-trip back to
    /// the input, so separators and out-of-range days cannot drift.
    public static func dayDate(_ text: String, timeZone: TimeZone) -> Date? {
        dayDate(text, calendar: dayCalendar(timeZone))
    }

    /// Same as `dayDate(_:timeZone:)` reusing an existing Gregorian calendar for tight loops.
    public static func dayDate(_ text: String, calendar: Calendar) -> Date? {
        let bytes = Array(text.utf8)
        guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45 else { return nil }
        func digit(_ byte: UInt8) -> Int? {
            guard byte >= 48, byte <= 57 else { return nil }
            return Int(byte - 48)
        }
        guard let y0 = digit(bytes[0]), let y1 = digit(bytes[1]),
              let y2 = digit(bytes[2]), let y3 = digit(bytes[3]),
              let m0 = digit(bytes[5]), let m1 = digit(bytes[6]),
              let d0 = digit(bytes[8]), let d1 = digit(bytes[9]) else {
            return nil
        }
        let year = y0 * 1000 + y1 * 100 + y2 * 10 + y3
        let month = m0 * 10 + m1
        let day = d0 * 10 + d1
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        guard let date = calendar.date(from: components) else { return nil }
        let resolved = calendar.dateComponents([.year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day else {
            return nil
        }
        return date
    }

    /// Fast zero-padded ASCII `YYYY-MM-DD`, `YYYY-MM`, `MM-DD`, and English `MMM` helpers.
    static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func formatYearMonthDay(year: Int, month: Int, day: Int) -> String {
        let y0 = UInt8(48 + (year / 1000) % 10)
        let y1 = UInt8(48 + (year / 100) % 10)
        let y2 = UInt8(48 + (year / 10) % 10)
        let y3 = UInt8(48 + year % 10)
        let m0 = UInt8(48 + (month / 10) % 10)
        let m1 = UInt8(48 + month % 10)
        let d0 = UInt8(48 + (day / 10) % 10)
        let d1 = UInt8(48 + day % 10)
        return String(decoding: [y0, y1, y2, y3, 45, m0, m1, 45, d0, d1], as: UTF8.self)
    }

    static func formatYearMonth(year: Int, month: Int) -> String {
        let y0 = UInt8(48 + (year / 1000) % 10)
        let y1 = UInt8(48 + (year / 100) % 10)
        let y2 = UInt8(48 + (year / 10) % 10)
        let y3 = UInt8(48 + year % 10)
        let m0 = UInt8(48 + (month / 10) % 10)
        let m1 = UInt8(48 + month % 10)
        return String(decoding: [y0, y1, y2, y3, 45, m0, m1], as: UTF8.self)
    }

    static func formatMonthDay(month: Int, day: Int) -> String {
        let m0 = UInt8(48 + (month / 10) % 10)
        let m1 = UInt8(48 + month % 10)
        let d0 = UInt8(48 + (day / 10) % 10)
        let d1 = UInt8(48 + day % 10)
        return String(decoding: [m0, m1, 45, d0, d1], as: UTF8.self)
    }

    static func shortMonthLabel(_ month: Int) -> String {
        guard (1...12).contains(month) else { return "" }
        return shortMonths[month - 1]
    }

    /// Chart axis label `M/d`, formatted in the zone the days were parsed in.
    public static func dayLabel(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    /// The calendar Swift Charts must bin and stride the daily marks with:
    /// `unit: .day` follows the calendar passed to the mark and the axis, not
    /// the environment time zone (R8).
    public static func dayCalendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// An ISO 8601 instant as a relative text: `just now`, `3 min ago`,
    /// `2 hr ago`, `1 day ago`; a week or older (or in the future) shows the
    /// local date-time. nil when unparseable. Handles timestamps with and
    /// without fractional seconds.
    public static func instantText(_ iso: String, now: Date, timeZone: TimeZone) -> String? {
        guard let date = instant(iso) else { return nil }
        let delta = now.timeIntervalSince(date)
        if delta < 0 || delta >= 7 * 86_400 {
            return localText(date, timeZone: timeZone)
        }
        if delta < 60 { return "just now" }
        if delta < 3_600 { return "\(Int(delta / 60)) min ago" }
        if delta < 86_400 { return "\(Int(delta / 3_600)) hr ago" }
        let days = Int(delta / 86_400)
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    /// ISO 8601 with or without fractional seconds.
    public static func instant(_ iso: String) -> Date? {
        if let date = fractionalSecondsFormatter.date(from: iso) { return date }
        return wholeSecondsFormatter.date(from: iso)
    }

    private static func localText(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static let fractionalSecondsFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let wholeSecondsFormatter = ISO8601DateFormatter()

    private static func fractionPlaces(_ value: Double) -> Int {
        if value >= 100 { return 0 }
        if value >= 10 { return 1 }
        return 2
    }

    private static func round(_ value: Double, places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (value * factor).rounded() / factor
    }

    private static func render(_ value: Double, places: Int) -> String {
        if places == 0 {
            return String(Int(value.rounded()))
        }
        var text = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
        while text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    private static func grouped(_ whole: Int) -> String {
        grouped(whole.magnitude)
    }

    private static func grouped(_ whole: UInt) -> String {
        let digits = String(whole)
        var result = ""
        for (index, character) in digits.reversed().enumerated() {
            if index != 0, index.isMultiple(of: 3) {
                result.append(",")
            }
            result.append(character)
        }
        return String(result.reversed())
    }
}
