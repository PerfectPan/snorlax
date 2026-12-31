import AppKit
import SnorlaxKit
import SwiftUI
import WidgetKit

enum SettingsPane: String, CaseIterable, Hashable, Identifiable {
    case general
    case sync
    case quotas
    case diagnostics

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return "General"
        case .sync: return "Cloud Sync"
        case .quotas: return "Quotas"
        case .diagnostics: return "Diagnostics"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape.fill"
        case .sync: return "icloud.fill"
        case .quotas: return "gauge.with.dots.needle.67percent"
        case .diagnostics: return "stethoscope"
        }
    }
}

/// Menu bar state. Launch discovers Node, watches the data directory, and reloads an
/// already-enabled `SMAppService` agent if the bundle path, plist content, or build
/// version changed (never enabling a disabled login item on launch).
@MainActor
final class MenuModel: ObservableObject {
    @Published private(set) var menuTitle = "Snorlax"
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var summary: UsageSummary?
    @Published var deviceScope: DeviceScope = .all
    @Published var popoverWindow: TelemetryWindowKey = .today
    @Published var consoleWindow: TelemetryWindowKey = .last30d
    @Published var settingsPane: SettingsPane = .general
    @Published private(set) var appearance: AppAppearance
    @Published private(set) var systemColorScheme: ColorScheme
    @Published var soloAgent: String?
    @Published var unpricedOnly = false
    @Published var sortColumn: ModelSortColumn = .cost
    @Published var sortDirection: SortDirection = .descending
    @Published var patchbayFilter = PatchbayFilter()
    @Published private(set) var loadError: String?
    @Published private(set) var nodeHint: String?
    @Published private(set) var discoveringNode = false
    @Published private(set) var appGroupIdentifier = AppGroup.identifierSuffix
    @Published private(set) var appGroupDetail = "App Group container has not been read yet."
    @Published private(set) var refreshError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var deviceName = "…"
    @Published private(set) var deviceNameError: String?
    @Published private(set) var collectorVersion: String?
    @Published private(set) var pricingNotice: String?
    @Published private(set) var diagnostics: Doctor?
    @Published private(set) var diagnosticsError: String?
    /// `snapshot.status`. Settings uses it for paired, sync state, and last sync.
    @Published private(set) var snapshotStatus: SnapshotStatus?

    let deviceNameNote = "Shown from snorlax status. Pairing sets the name; this field does not edit it."
    let timeZoneHelp =
        "Days follow the time zone recorded in the snapshot. A bucket belongs to the local day that contains its UTC hour. In a time zone whose offset is not a whole number of hours, that assignment is an approximation."

    private let dataDirectory: URL
    private let enableHostEffects: Bool
    private let appearanceStore: AppearanceStore
    private let client: CollectorClient
    private let watcher: SnapshotWatcher
    private let reloader: WidgetCenterReloader
    private var publisher: AppGroupSnapshotPublisher?
    private var systemAppearanceObservation: NSKeyValueObservation?
    private var snapshotRevision: UInt64 = 0
    private var cachedConsoleDeck: (key: DeckCacheKey, deck: TelemetryDeck)?
    private var cachedPopoverDeck: (key: DeckCacheKey, deck: TelemetryDeck)?
    let pairing: PairingModel
    let pricingRebuild: PricingRebuildModel
    let quotaSettings: QuotaSettingsModel
    let loginItem: LoginItemModel

    struct DeckCacheKey: Equatable {
        let modelId: ObjectIdentifier
        let snapshotRevision: UInt64
        let window: TelemetryWindowKey
        let deviceScope: DeviceScope
        let soloAgent: String?
        let unpricedOnly: Bool
        let sortColumn: ModelSortColumn
        let sortDirection: SortDirection
        let exactNow: Date?
        let timeBucket: Int64
        let timeZoneId: String
    }

    init(enableHostEffects: Bool = true, appearanceStore: AppearanceStore? = nil, client: CollectorClient? = nil) {
        self.enableHostEffects = enableHostEffects
        let store = appearanceStore ?? (enableHostEffects ? UserDefaultsAppearanceStore() : InMemoryAppearanceStore())
        self.appearanceStore = store
        self.appearance = store.load()
        self.systemColorScheme = enableHostEffects ? Self.currentSystemColorScheme() : .dark
        let directory = DataDirectory.resolve()
        dataDirectory = directory
        let client = client ?? CollectorClient(executable: CollectorBundle.launcherURL())
        self.client = client
        pricingRebuild = PricingRebuildModel(client: client)
        quotaSettings = QuotaSettingsModel(client: client)
        loginItem = LoginItemModel()
        reloader = WidgetCenterReloader()
        let watcher = SnapshotWatcher(scheduler: DispatchWatchScheduler())
        self.watcher = watcher
        let pairing = PairingModel(client: client)
        self.pairing = pairing
        watcher.setHandler { [weak self] in
            Task { @MainActor in
                self?.reloadSnapshot()
            }
        }
        pairing.refreshSnapshot = { [weak self] in
            guard let self else { return nil }
            self.reloadSnapshot()
            await self.reloadDeviceName()
            return self.snapshotStatus
        }
        pricingRebuild.refreshSnapshot = { [weak self] in
            self?.reloadSnapshot()
            await self?.reloadDeviceName()
        }
        quotaSettings.onDidMutate = { [weak self] in
            self?.reloadSnapshot()
        }
        if enableHostEffects {
            AppWindowRouter.shared.installShortcutMonitorIfNeeded()
            systemAppearanceObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self else { return }
                    let next = Self.currentSystemColorScheme()
                    if self.systemColorScheme != next {
                        self.systemColorScheme = next
                    }
                }
            }
            Task { bootstrap() }
        } else {
            reloadSnapshot()
        }
    }

    var resolvedColorScheme: ColorScheme {
        switch appearance {
        case .light: return .light
        case .dark: return .dark
        case .auto: return systemColorScheme
        }
    }

    private static func currentSystemColorScheme() -> ColorScheme {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    }

    func reloadSnapshot() {
        appGroupIdentifier = AppGroup.identifier()
        let url = SnapshotFile.url(in: dataDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            snapshot = nil
            snapshotRevision &+= 1
            cachedConsoleDeck = nil
            cachedPopoverDeck = nil
            summary = nil
            menuTitle = "Snorlax"
            loadError = nil
            snapshotStatus = nil
            deviceScope = .all
            soloAgent = nil
            patchbayFilter.agentId = nil
            removeAppGroupCopy()
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try SnapshotLoader.load(data)
            let next = UsageSummaryBuilder.make(decoded)
            snapshot = decoded
            snapshotRevision &+= 1
            cachedConsoleDeck = nil
            cachedPopoverDeck = nil
            summary = next
            menuTitle = next.menuTitle
            loadError = nil
            snapshotStatus = decoded.status
            reconcileFilters(with: decoded)
            publish(data)
        } catch {
            snapshot = nil
            snapshotRevision &+= 1
            cachedConsoleDeck = nil
            cachedPopoverDeck = nil
            summary = nil
            menuTitle = "Snorlax"
            loadError = Self.loadErrorMessage(error)
            snapshotStatus = nil
            deviceScope = .all
            soloAgent = nil
            patchbayFilter.agentId = nil
            noteContainer()
        }
    }

    func consoleDeckEntry(referenceNow: Date?) -> (key: DeckCacheKey, deck: TelemetryDeck)? {
        guard let snapshot else { return nil }
        let now = referenceNow ?? Date()
        let timeZone = TimeZone.current
        let key = DeckCacheKey(
            modelId: ObjectIdentifier(self),
            snapshotRevision: snapshotRevision,
            window: consoleWindow,
            deviceScope: deviceScope,
            soloAgent: soloAgent,
            unpricedOnly: unpricedOnly,
            sortColumn: sortColumn,
            sortDirection: sortDirection,
            exactNow: referenceNow,
            timeBucket: referenceNow == nil ? Int64(now.timeIntervalSince1970 / 30) : 0,
            timeZoneId: timeZone.identifier
        )
        if let cached = cachedConsoleDeck, cached.key == key {
            return cached
        }
        let deck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: consoleWindow,
            deviceScope: deviceScope,
            soloAgent: soloAgent,
            unpricedOnly: unpricedOnly,
            sortColumn: sortColumn,
            sortDirection: sortDirection,
            now: now,
            timeZone: timeZone
        )
        let entry = (key: key, deck: deck)
        cachedConsoleDeck = entry
        return entry
    }

    func popoverDeck(referenceNow: Date?) -> TelemetryDeck? {
        guard let snapshot else { return nil }
        let now = referenceNow ?? Date()
        let timeZone = TimeZone.current
        let key = DeckCacheKey(
            modelId: ObjectIdentifier(self),
            snapshotRevision: snapshotRevision,
            window: popoverWindow,
            deviceScope: deviceScope,
            soloAgent: nil,
            unpricedOnly: false,
            sortColumn: .cost,
            sortDirection: .descending,
            exactNow: referenceNow,
            timeBucket: referenceNow == nil ? Int64(now.timeIntervalSince1970 / 30) : 0,
            timeZoneId: timeZone.identifier
        )
        if let cached = cachedPopoverDeck, cached.key == key {
            return cached.deck
        }
        let deck = TelemetryDeckBuilder.build(
            snapshot: snapshot,
            window: popoverWindow,
            deviceScope: deviceScope,
            soloAgent: nil,
            unpricedOnly: false,
            sortColumn: .cost,
            sortDirection: .descending,
            now: now,
            timeZone: timeZone
        )
        cachedPopoverDeck = (key, deck)
        return deck
    }

    func setAppearance(_ next: AppAppearance) {
        guard appearance != next else { return }
        appearance = next
        appearanceStore.save(next)
    }

    func toggleSort(_ column: ModelSortColumn) {
        if sortColumn == column {
            sortDirection = sortDirection.toggled
        } else {
            sortColumn = column
            sortDirection = (column == .model || column == .agent) ? .ascending : .descending
        }
    }

    func toggleSoloAgent(_ agentId: String) {
        if soloAgent == agentId {
            soloAgent = nil
        } else {
            soloAgent = agentId
        }
    }

    func resetPatchbayFilter() {
        patchbayFilter = PatchbayFilter()
    }

    private func reconcileFilters(with decoded: Snapshot) {
        if case let .device(id) = deviceScope,
           !decoded.byDevice.contains(where: { $0.deviceId == id }) {
            deviceScope = .all
        }
        let hasAgent: (String) -> Bool = { agent in
            (decoded.breakdown?.contains(where: { $0.agent == agent }) ?? false)
                || decoded.byAgent.contains(where: { $0.agent == agent })
        }
        if let agent = soloAgent, !hasAgent(agent) {
            soloAgent = nil
        }
        if let agent = patchbayFilter.agentId, !hasAgent(agent) {
            patchbayFilter.agentId = nil
        }
    }

    /// SchemaGate's refusals already read as sentences. Anything else is a file
    /// this app cannot decode, which a refresh rewrites; the raw reason stays
    /// selectable behind the sentence.
    private static func loadErrorMessage(_ error: Error) -> String {
        guard !(error is SchemaError) else {
            return Presenter.message(for: error)
        }
        return "The snapshot file could not be read. Run `snorlax refresh` to rewrite it. (\(Presenter.message(for: error)))"
    }

    func refreshNow() {
        guard !refreshing, !pricingRebuild.running else { return }
        refreshing = true
        refreshError = nil
        Task {
            defer { refreshing = false }
            do {
                _ = try await client.run(["refresh", "--quota"], as: RefreshResult.self)
                reloadSnapshot()
                await reloadDeviceName()
            } catch {
                refreshError = Presenter.message(for: error)
            }
        }
    }

    func loadDeviceName() {
        Task { await reloadDeviceName() }
    }

    private func reloadDeviceName() async {
        do {
            let status = try await client.run(["status"], as: Status.self)
            let name = status.device.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            deviceName = name.isEmpty ? "Unnamed" : name
            collectorVersion = status.version
            pricingNotice = status.pricingNotice
            deviceNameError = nil
        } catch {
            deviceName = "Unavailable"
            // The device name is its own section; its failure must not surface
            // under Diagnostics, which only reports what Run diagnostics ran.
            deviceNameError = Presenter.message(for: error)
        }
    }

    func runDiagnostics() {
        diagnostics = nil
        diagnosticsError = nil
        Task {
            do {
                // `doctor` exits 0 healthy and 1 unhealthy, with the same
                // payload either way; both are a finished diagnostics run.
                diagnostics = try await client.run(["doctor"], as: Doctor.self, acceptingExitStatus: [0, 1])
            } catch {
                diagnosticsError = Presenter.message(for: error)
            }
        }
    }

    /// Runs Node discovery again from the popover's Try again button, off the
    /// main actor like launch does: the login-shell probe can take its whole
    /// 5 s budget.
    func retryNodeDiscovery() {
        guard enableHostEffects, !discoveringNode else { return }
        discoveringNode = true
        let directory = dataDirectory
        Task.detached(priority: .utility) { [weak self] in
            let outcome: Result<NodeResolution, Error>
            do {
                outcome = .success(try NodeDiscovery.resolve(dataDirectory: directory, probe: ProcessNodeProbe()))
            } catch {
                outcome = .failure(error)
            }
            await MainActor.run { [weak self] in
                switch outcome {
                case let .success(resolution):
                    self?.applyDiscovery(resolution: resolution, error: nil)
                case let .failure(error):
                    self?.applyDiscovery(resolution: nil, error: error)
                }
                self?.discoveringNode = false
            }
        }
    }

    private func applyDiscovery(resolution: NodeResolution?, error: Error?) {
        if let error {
            nodeHint = Presenter.message(for: error)
        } else if case .missing = resolution {
            nodeHint = NodeDiscovery.installHint
        } else {
            nodeHint = nil
        }
    }

    private func bootstrap() {
        guard enableHostEffects else {
            reloadSnapshot()
            return
        }
        loginItem.syncIfNeeded()
        let directory = dataDirectory
        LaunchSequence.run(
            dataDirectory: directory,
            watcher: watcher,
            reloadSnapshot: { [weak self] in self?.reloadSnapshot() },
            discover: { try NodeDiscovery.resolve(dataDirectory: directory, probe: ProcessNodeProbe()) },
            onDiscovery: { [weak self] resolution, error in
                Task { @MainActor in
                    self?.applyDiscovery(resolution: resolution, error: error)
                }
            }
        )
    }

    private func publish(_ data: Data) {
        guard enableHostEffects else { return }
        guard let container = AppGroup.containerURL() else {
            appGroupDetail = "App Group container is unavailable for this signature."
            return
        }
        if publisher?.container != container {
            publisher = AppGroupSnapshotPublisher(container: container, reloader: reloader)
        }
        do {
            if try publisher?.publish(data) == true {
                appGroupDetail = publisher.map(\.fileURL.path) ?? appGroupDetail
            }
        } catch {
            appGroupDetail = Presenter.message(for: error)
        }
    }

    private func noteContainer() {
        guard enableHostEffects else { return }
        guard let container = AppGroup.containerURL() else {
            appGroupDetail = "App Group container is unavailable for this signature."
            return
        }
        appGroupDetail = container.path
    }

    /// The data directory has no snapshot: a fresh install, or the data directory went away while the app
    /// runs (`snorlax uninstall --data`, or it was deleted by hand). The widget must not keep showing the
    /// deleted numbers, so the App Group copy goes too. macOS protects the container, so the CLI
    /// cannot delete it; the app does when it sees the loss.
    private func removeAppGroupCopy() {
        guard enableHostEffects else { return }
        guard let container = AppGroup.containerURL() else {
            appGroupDetail = "App Group container is unavailable for this signature."
            return
        }
        if publisher?.container != container {
            publisher = AppGroupSnapshotPublisher(container: container, reloader: reloader)
        }
        do {
            _ = try publisher?.removePublishedSnapshot()
            appGroupDetail = container.path
        } catch {
            appGroupDetail = Presenter.message(for: error)
        }
    }
}

enum CollectorBundle {
    static func launcherURL(bundle: Bundle = .main) -> URL {
        bundle.bundleURL.appendingPathComponent("Contents/Helpers/snorlax")
    }
}

final class WidgetCenterReloader: TimelineReloading {
    func reloadAllTimelines() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

enum Presenter {
    static func message(for error: Error) -> String {
        if let described = error as? LocalizedError, let text = described.errorDescription, !text.isEmpty {
            return text
        }
        return error.localizedDescription
    }
}
