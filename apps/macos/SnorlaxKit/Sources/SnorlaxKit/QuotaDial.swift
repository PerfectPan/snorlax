import Foundation

public struct QuotaDial: Equatable, Identifiable, Sendable {
    public let id: String
    public let provider: QuotaProvider
    public let title: String
    public let subtitle: String
    public let outerProgress: Double?
    public let innerProgress: Double?
    public let centerText: String
    public let notchText: String
    public let isWarning: Bool
    public let secondarySummary: String?
    public let detailText: String
    public let accessibilitySummary: String

    public init(
        id: String,
        provider: QuotaProvider,
        title: String,
        subtitle: String,
        outerProgress: Double?,
        innerProgress: Double?,
        centerText: String,
        notchText: String,
        isWarning: Bool,
        secondarySummary: String? = nil,
        detailText: String = "",
        accessibilitySummary: String = ""
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.subtitle = subtitle
        self.outerProgress = outerProgress
        self.innerProgress = innerProgress
        self.centerText = centerText
        self.notchText = notchText
        self.isWarning = isWarning
        self.secondarySummary = secondarySummary
        self.detailText = detailText.isEmpty ? "\(title)\n\(subtitle)" : detailText
        self.accessibilitySummary = accessibilitySummary.isEmpty
            ? Self.defaultAccessibilitySummary(
                title: title,
                isWarning: isWarning,
                centerText: centerText,
                notchText: notchText,
                subtitle: subtitle,
                secondarySummary: secondarySummary
            )
            : accessibilitySummary
    }

    private static func defaultAccessibilitySummary(
        title: String,
        isWarning: Bool,
        centerText: String,
        notchText: String,
        subtitle: String,
        secondarySummary: String?
    ) -> String {
        let state = isWarning ? "\(title), warning" : title
        var parts = [state, centerText, notchText, subtitle]
        if let secondarySummary, !secondarySummary.isEmpty {
            parts.append(secondarySummary)
        }
        return parts.joined(separator: ", ")
    }
}

public enum QuotaDialBuilder {
    public static func providerDisplayName(_ provider: QuotaProvider) -> String {
        switch provider {
        case .zhipu: return "Zhipu"
        case .codex: return "Codex"
        case .deepseek: return "DeepSeek"
        case .agy: return "Antigravity"
        }
    }

    private static func providerRank(_ provider: QuotaProvider) -> Int {
        switch provider {
        case .zhipu: return 0
        case .codex: return 1
        case .deepseek: return 2
        case .agy: return 3
        }
    }

    private static func isPreferred(_ candidate: DeviceQuota, over current: DeviceQuota) -> Bool {
        let candOk = candidate.status == .ok
        let currOk = current.status == .ok
        if candOk != currOk { return candOk }
        let candDate = UsageFormat.instant(candidate.observedAt) ?? .distantPast
        let currDate = UsageFormat.instant(current.observedAt) ?? .distantPast
        if candDate != currDate { return candDate > currDate }
        return candidate.deviceId < current.deviceId
    }

    private static func compareOrder(_ lhs: DeviceQuota, _ rhs: DeviceQuota) -> Bool {
        let rankL = providerRank(lhs.provider)
        let rankR = providerRank(rhs.provider)
        if rankL != rankR { return rankL < rankR }
        if lhs.accountKey != rhs.accountKey { return lhs.accountKey < rhs.accountKey }
        return lhs.deviceId < rhs.deviceId
    }

    public static func build(
        quotas: [DeviceQuota],
        deviceScope: DeviceScope,
        now: Date
    ) -> [QuotaDial] {
        let source: [DeviceQuota]
        switch deviceScope {
        case .all:
            var winners: [String: DeviceQuota] = [:]
            for row in quotas {
                let key = "\(row.provider.rawValue):\(row.accountKey)"
                if let current = winners[key] {
                    if isPreferred(row, over: current) {
                        winners[key] = row
                    }
                } else {
                    winners[key] = row
                }
            }
            source = winners.values.sorted(by: compareOrder)
        case let .device(id):
            source = quotas.filter { $0.deviceId == id }.sorted(by: compareOrder)
        }
        return source.map { dial(for: $0, now: now) }
    }

    public static func dial(for quota: DeviceQuota, now: Date) -> QuotaDial {
        let baseTitle = providerDisplayName(quota.provider)
        let titleSuffix: String? = {
            if let label = quota.label, !label.isEmpty {
                return label
            }
            if quota.accountKey.hasPrefix("slot:") {
                let slot = String(quota.accountKey.dropFirst("slot:".count))
                return slot == "default" ? nil : slot
            }
            return nil
        }()
        let title = titleSuffix.map { "\(baseTitle) · \($0)" } ?? baseTitle
        let id = "\(quota.provider.rawValue):\(quota.accountKey)"

        if quota.status != .ok {
            let isUnsupported = quota.status == .unsupported
            let notch = isUnsupported ? "OFF" : (quota.errorCode == .unauthenticated ? "AUTH" : "ERR")
            let sub = isUnsupported ? "unsupported" : errorLabel(quota.errorCode)
            let detail = "\(title)\nStatus: \(sub)"
            return QuotaDial(
                id: id,
                provider: quota.provider,
                title: title,
                subtitle: sub,
                outerProgress: nil,
                innerProgress: nil,
                centerText: "—",
                notchText: notch,
                isWarning: !isUnsupported,
                detailText: detail
            )
        }

        let actionableWindows = quota.windows.filter { $0.remainingPercent != nil || $0.remaining != nil }
        if !actionableWindows.isEmpty {
            return buildWindowDial(id: id, title: title, quota: quota, windows: actionableWindows, now: now)
        }
        if !quota.balances.isEmpty {
            return buildBalanceDial(id: id, title: title, quota: quota, balances: quota.balances)
        }
        let fallbackSub = quota.plan.flatMap { $0.isEmpty ? nil : "\($0) · no data" } ?? "no data"
        return QuotaDial(
            id: id,
            provider: quota.provider,
            title: title,
            subtitle: fallbackSub,
            outerProgress: nil,
            innerProgress: nil,
            centerText: "—",
            notchText: "N/A",
            isWarning: false,
            detailText: "\(title)\nStatus: no quota data"
        )
    }

    private static func evaluateWindow(
        _ window: QuotaWindow,
        observed: Date?,
        now: Date
    ) -> (window: QuotaWindow, effectiveRemaining: Double, outerProgress: Double, centerText: String, isWarning: Bool, expired: Bool) {
        let resets = window.resetsAt.flatMap(UsageFormat.instant)
        let isExpired: Bool = {
            guard let resets else { return false }
            if let observed {
                return observed < resets && resets <= now
            }
            return resets <= now
        }()
        if let pctRaw = window.remainingPercent {
            let effective = isExpired ? 100.0 : min(100, max(0, pctRaw))
            return (window, effective, effective / 100.0, "\(Int(effective.rounded()))%", !isExpired && effective <= 15.0, isExpired)
        }
        if let limit = window.limit, limit > 0, let rem = window.remaining {
            let derived = min(100, max(0, (rem / limit) * 100))
            let effective = isExpired ? 100.0 : derived
            return (window, effective, effective / 100.0, "\(Int(effective.rounded()))%", !isExpired && effective <= 15.0, isExpired)
        }
        let rem = window.remaining ?? 0
        let exhausted = rem <= 0
        let effective = isExpired ? 100.0 : (exhausted ? 0.0 : 100.0)
        let outer = isExpired ? 1.0 : (exhausted ? 0.08 : 1.0)
        let center = isExpired ? "100%" : formatAmount(rem)
        return (window, effective, outer, center, !isExpired && exhausted, isExpired)
    }

    private static func buildWindowDial(
        id: String,
        title: String,
        quota: DeviceQuota,
        windows: [QuotaWindow],
        now: Date
    ) -> QuotaDial {
        let observed = UsageFormat.instant(quota.observedAt)
        let evaluated = windows.map { evaluateWindow($0, observed: observed, now: now) }
        // Promote the bottleneck (lowest effective remaining %) to the outer arc and center readout.
        let sorted = evaluated.sorted { lhs, rhs in
            if lhs.effectiveRemaining != rhs.effectiveRemaining {
                return lhs.effectiveRemaining < rhs.effectiveRemaining
            }
            return (lhs.window.windowSeconds ?? .infinity) < (rhs.window.windowSeconds ?? .infinity)
        }
        let primary = sorted[0]
        let secondary = sorted.count > 1 ? sorted[1] : nil
        let notch = shortNotchLabel(primary.window)

        var subtitleParts: [String] = []
        let primaryGroup = shortGroupName(primary.window.group)
        if let plan = quota.plan, !plan.isEmpty {
            subtitleParts.append(plan)
            if let primaryGroup {
                subtitleParts.append(primaryGroup)
            }
        } else if let primaryGroup {
            subtitleParts.append(primaryGroup)
        }
        if primary.expired {
            subtitleParts.append("resetting")
        } else if let resets = primary.window.resetsAt.flatMap(UsageFormat.instant), resets > now {
            subtitleParts.append(formatCountdown(resets.timeIntervalSince(now)))
        }
        let subtitle = subtitleParts.isEmpty ? shortWindowToken(primary.window) : subtitleParts.joined(separator: " · ")

        let secondaryItems = sorted.dropFirst().prefix(2).map { item in
            let label = qualifiedWindowLabel(item.window)
            return item.expired ? "\(label) resetting" : "\(label) \(item.centerText)"
        }
        let secondarySummary = secondaryItems.isEmpty ? nil : secondaryItems.joined(separator: " · ")

        let header = quota.plan.flatMap { $0.isEmpty ? nil : "\(title) (\($0))" } ?? title
        var detailLines = sorted.map { item -> String in
            let label = qualifiedWindowLabel(item.window)
            if item.expired {
                return "\(label): resetting"
            }
            let displaysPercent = item.window.remainingPercent != nil || (item.window.limit ?? 0) > 0
            let extraCount: String
            if displaysPercent, let rem = item.window.remaining, rem.isFinite {
                extraCount = " (\(formatAmount(rem)) left)"
            } else {
                extraCount = ""
            }
            let resetSuffix: String
            if let resets = item.window.resetsAt.flatMap(UsageFormat.instant), resets > now {
                resetSuffix = " · resets in \(formatCountdown(resets.timeIntervalSince(now)))"
            } else {
                resetSuffix = ""
            }
            return "\(label): \(item.centerText)\(extraCount)\(resetSuffix)"
        }
        if !quota.balances.isEmpty {
            detailLines.append(contentsOf: rankedBalanceDetailLines(quota.balances).lines)
        }
        let detailText = ([header] + detailLines).joined(separator: "\n")

        return QuotaDial(
            id: id,
            provider: quota.provider,
            title: title,
            subtitle: subtitle,
            outerProgress: primary.outerProgress,
            innerProgress: secondary.flatMap { $0.expired ? nil : $0.effectiveRemaining / 100.0 },
            centerText: primary.centerText,
            notchText: notch,
            isWarning: primary.isWarning,
            secondarySummary: secondarySummary,
            detailText: detailText
        )
    }

    private static func balanceSymbol(_ unit: QuotaBalanceUnit) -> String {
        switch unit {
        case .cny: return "¥"
        case .usd: return "$"
        case .credits: return ""
        }
    }

    private static func isLowBalance(_ balance: QuotaBalance) -> Bool {
        if balance.unlimited { return false }
        if !balance.available { return true }
        let remaining = balance.remaining ?? 0
        switch balance.unit {
        case .cny: return remaining < 10.0
        case .usd: return remaining < 2.0
        case .credits: return remaining <= 0
        }
    }

    private static func balancePriority(_ balance: QuotaBalance) -> Int {
        if balance.unlimited { return 4 }
        if balance.available && !isLowBalance(balance) { return 3 }
        if balance.available && (balance.remaining ?? 0) > 0 { return 2 }
        if balance.available { return 1 }
        return 0
    }

    private static func formatBalanceShort(_ balance: QuotaBalance) -> String? {
        if balance.unlimited { return "∞" }
        guard let rem = balance.remaining else { return nil }
        return formatAmount(rem, symbol: balanceSymbol(balance.unit))
    }

    private static func rankedBalanceDetailLines(_ balances: [QuotaBalance]) -> (ranked: [(offset: Int, element: QuotaBalance)], lines: [String]) {
        let ranked = balances.enumerated().sorted { lhs, rhs in
            let pLeft = balancePriority(lhs.element)
            let pRight = balancePriority(rhs.element)
            return pLeft != pRight ? pLeft > pRight : lhs.offset < rhs.offset
        }
        let lines = ranked.map { item -> String in
            let bal = item.element
            let unitLabel = bal.unit == .credits ? "CR" : bal.unit.rawValue
            let amountText = formatBalanceShort(bal) ?? "—"
            var extras: [String] = []
            if let granted = bal.granted, granted > 0 {
                extras.append("gift \(formatAmount(granted, symbol: balanceSymbol(bal.unit)))")
            }
            if !bal.available {
                extras.append("exhausted")
            }
            return extras.isEmpty
                ? "\(unitLabel): \(amountText)"
                : "\(unitLabel): \(amountText) (\(extras.joined(separator: ", ")))"
        }
        return (ranked, lines)
    }

    private static func buildBalanceDial(
        id: String,
        title: String,
        quota: DeviceQuota,
        balances: [QuotaBalance]
    ) -> QuotaDial {
        let (ranked, detailLines) = rankedBalanceDetailLines(balances)
        let balance = ranked[0].element
        let secondaries = ranked.dropFirst().compactMap { formatBalanceShort($0.element) }
        let symbol = balanceSymbol(balance.unit)
        let notch = balance.unit == .credits ? "CR" : balance.unit.rawValue
        let isLow = isLowBalance(balance)
        let centerText = formatBalanceShort(balance) ?? "—"
        let progress: Double? = {
            if balance.unlimited { return 1.0 }
            if let limit = balance.limit, limit > 0, let rem = balance.remaining {
                return min(1.0, max(0.0, rem / limit))
            }
            return isLow ? 0.12 : 1.0
        }()
        var parts: [String] = []
        if let granted = balance.granted, granted > 0 {
            parts.append("gift \(formatAmount(granted, symbol: symbol))")
        } else if !balance.available {
            parts.append("exhausted")
        } else if let plan = quota.plan, !plan.isEmpty {
            parts.append(plan)
        }
        parts.append(contentsOf: secondaries)
        let header = quota.plan.flatMap { $0.isEmpty ? nil : "\(title) (\($0))" } ?? title
        return QuotaDial(
            id: id,
            provider: quota.provider,
            title: title,
            subtitle: parts.isEmpty ? "balance" : parts.joined(separator: " · "),
            outerProgress: progress,
            innerProgress: nil,
            centerText: centerText,
            notchText: notch,
            isWarning: isLow,
            secondarySummary: nil,
            detailText: ([header] + detailLines).joined(separator: "\n")
        )
    }

    private static func exactWindowDays(_ window: QuotaWindow) -> Int? {
        guard let seconds = window.windowSeconds,
              seconds.isFinite,
              seconds >= 86_400,
              seconds <= 99 * 86_400,
              seconds.truncatingRemainder(dividingBy: 86_400) == 0 else {
            return nil
        }
        return Int(seconds / 86_400)
    }

    private static func shortNotchLabel(_ window: QuotaWindow) -> String {
        if window.windowSeconds == 18_000 { return "5H" }
        if let days = exactWindowDays(window) {
            return "\(days)D"
        }
        let cleaned = window.label.trimmingCharacters(in: .whitespaces).uppercased()
        return String(cleaned.prefix(4))
    }

    private static func shortGroupName(_ group: String?) -> String? {
        guard let trimmed = group?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        switch trimmed.lowercased() {
        case "gemini models":
            return "Gemini"
        case "claude and gpt models":
            return "Claude/GPT"
        default:
            return trimmed
        }
    }

    private static func shortWindowToken(_ window: QuotaWindow) -> String {
        if window.windowSeconds == 18_000 { return "5h" }
        if let days = exactWindowDays(window) {
            return "\(days)d"
        }
        let cleaned = window.label.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(cleaned.prefix(12))
    }

    private static func qualifiedWindowLabel(_ window: QuotaWindow) -> String {
        let token = shortWindowToken(window)
        guard let group = shortGroupName(window.group) else { return token }
        if token.lowercased().hasPrefix(group.lowercased()) {
            return token
        }
        return "\(group) \(token)"
    }

    private static func errorLabel(_ code: ErrorCode?) -> String {
        switch code {
        case .unauthenticated: return "sign in"
        case .unauthorized: return "bad key"
        case .rateLimited: return "rate limit"
        case .timeout: return "timeout"
        case .invalidResponse: return "bad resp"
        case .unavailable, nil: return "unavailable"
        }
    }

    private static func formatAmount(_ value: Double, symbol: String = "") -> String {
        guard value.isFinite else { return "—" }
        let magnitude = abs(value)
        if magnitude >= 1e12 { return "\(symbol)\(String(format: "%.0e", value))" }
        for (threshold, divisor, suffix) in [(1e9, 1e9, "B"), (1e6, 1e6, "M"), (10_000.0, 1e3, "k")] where magnitude >= threshold {
            return "\(symbol)\(String(format: "%.1f", value / divisor))\(suffix)"
        }
        let format = magnitude >= 100 || value == value.rounded() ? "%.0f" : "%.1f"
        return "\(symbol)\(String(format: format, magnitude >= 100 ? value.rounded() : value))"
    }

    private static func formatCountdown(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        let days = totalMinutes / 1_440
        let hours = (totalMinutes % 1_440) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}
