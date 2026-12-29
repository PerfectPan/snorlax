import SnorlaxKit
import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let state: WidgetSnapshotState
    let todayCacheHitPercent: Double?

    init(date: Date, state: WidgetSnapshotState, todayCacheHitPercent: Double? = nil) {
        self.date = date
        self.state = state
        self.todayCacheHitPercent = todayCacheHitPercent
    }
}

struct UsageProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), state: .noSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(load())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let entry = load()
        // One entry, refreshed after 15 minutes.
        let next = entry.date.addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func load() -> UsageEntry {
        let now = Date()
        var cacheHitPercent: Double?
        let state = WidgetSnapshot.state(
            containerURL: AppGroup.containerURL(),
            now: now,
            timeZone: .current,
            load: { url in
                // A missing file is the widget's "no data yet" state; a file
                // that exists but cannot be read is a different message.
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw WidgetSnapshotLoadError.missing
                }
                let snapshot = try SnapshotLoader.load(contentsOf: url)
                let today = snapshot.totals.today
                if today.cacheReadTokens > 0 && today.inputTokens > 0 {
                    cacheHitPercent = WindowMetrics(today).cacheHitPercent
                }
                return snapshot
            }
        )
        return UsageEntry(date: now, state: state, todayCacheHitPercent: cacheHitPercent)
    }
}

private enum WidgetPalette {
    static func costOrange(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color(.sRGB, red: 0xFF / 255.0, green: 0x8A / 255.0, blue: 0x50 / 255.0, opacity: 1.0)
        }
        return Color(.sRGB, red: 0x9E / 255.0, green: 0x2F / 255.0, blue: 0x00 / 255.0, opacity: 1.0)
    }

    static func cacheGreen(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color(.sRGB, red: 0x56 / 255.0, green: 0xD3 / 255.0, blue: 0x64 / 255.0, opacity: 1.0)
        }
        return Color(.sRGB, red: 0x11 / 255.0, green: 0x63 / 255.0, blue: 0x29 / 255.0, opacity: 1.0)
    }
}

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: UsageEntry

    var body: some View {
        Group {
            switch entry.state {
            case .containerUnavailable:
                message("App Group container is unavailable")
            case .noSnapshot:
                message("No snapshot yet")
            case .unreadableSnapshot:
                message("Snapshot unreadable")
            case .newerSnapshot:
                message("The collector is newer than the app; update the app.")
            case let .usable(usage):
                switch family {
                case .systemSmall:
                    small(usage)
                default:
                    medium(usage)
                }
            }
        }
        .containerBackground(.background, for: .widget)
    }

    private func message(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("—")
                .font(.title)
                .monospacedDigit()
            Text(text)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Today's numbers, or "—" when the snapshot's today is a past day (R8).
    private func small(_ usage: WidgetUsage) -> some View {
        let today = usage.summary.windows.first { $0.id == "today" }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Today")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(usage.isToday ? today?.tokensText ?? "—" : "—")
                .font(.system(size: 24, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(usage.isToday ? today?.costLabel ?? "—" : "—")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(WidgetPalette.costOrange(for: colorScheme))
                .monospacedDigit()
            if usage.isToday, let hit = entry.todayCacheHitPercent {
                Text("Hit \(String(format: "%.1f%%", hit))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetPalette.cacheGreen(for: colorScheme))
                    .monospacedDigit()
            }
            if let caption = usage.asOfCaption {
                Spacer(minLength: 2)
                Text(caption)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ usage: WidgetUsage) -> some View {
        let today = usage.summary.windows.first { $0.id == "today" }
        let week = usage.summary.windows.first { $0.id == "last7d" }
        let agents = Array(usage.agentRows.prefix(UsageSummaryBuilder.widgetAgentLimit))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                figure("Today", usage.isToday ? today : nil, cacheHit: usage.isToday ? entry.todayCacheHitPercent : nil)
                figure("7 days", week, cacheHit: nil)
            }
            ForEach(agents) { agent in
                HStack {
                    Text(TelemetryDeckBuilder.agentDisplayName(agent.name))
                        .lineLimit(1)
                    Spacer()
                    Text(agent.tokensText)
                        .monospacedDigit()
                }
                .font(.system(size: 11.5, design: .monospaced))
            }
            if let caption = usage.asOfCaption {
                Spacer(minLength: 0)
                Text(caption)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func figure(_ title: String, _ window: DayWindowModel?, cacheHit: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(window?.tokensText ?? "—")
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(window?.costLabel ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetPalette.costOrange(for: colorScheme))
                    .monospacedDigit()
                if let cacheHit {
                    Text("Hit \(String(format: "%.0f%%", cacheHit))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(WidgetPalette.cacheGreen(for: colorScheme))
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SnorlaxWidget: Widget {
    private let kind = "io.github.perfectpan.snorlax.usage"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsageProvider()) { entry in
            UsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Snorlax")
        .description("Today's tokens and cost, and the last 7 days.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct SnorlaxWidgetBundle: WidgetBundle {
    var body: some Widget {
        SnorlaxWidget()
    }
}
