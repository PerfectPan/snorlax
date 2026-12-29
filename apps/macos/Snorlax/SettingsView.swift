import AppKit
import ServiceManagement
import SnorlaxKit
import SwiftUI

/// File name passed to `SMAppService.agent(plistName:)`. The plist is copied to
/// `Contents/Library/LaunchAgents`. Launch never enables the login item on its own;
/// when it is already enabled, `syncIfNeeded()` unregisters and re-registers once if
/// the bundle path, plist content, or build version changed so `smd` drops any stale plist.
enum LaunchAgentPlist {
    static let name = "io.github.perfectpan.snorlax.refresh.plist"
}

private final class SMAppServiceAdapter: LaunchAgentService {
    private let service: SMAppService

    init(plistName: String) {
        service = SMAppService.agent(plistName: plistName)
    }

    var status: LaunchAgentStatus {
        switch service.status {
        case .notRegistered:
            return .notRegistered
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .notFound
        @unknown default:
            return .other
        }
    }

    func register() throws {
        try service.register()
    }

    func unregister() throws {
        try service.unregister()
    }
}

@MainActor
final class LoginItemModel: ObservableObject {
    @Published private(set) var statusText = "not read"
    @Published private(set) var enabled = false
    @Published private(set) var errorText: String?

    private var service: LaunchAgentService?
    private let store: LaunchAgentFingerprintStore

    init(store: LaunchAgentFingerprintStore = UserDefaultsLaunchAgentFingerprintStore()) {
        self.store = store
    }

    func refreshStatus() {
        let status = currentService().status
        statusText = Self.describe(status)
        enabled = status == .enabled || status == .requiresApproval
    }

    func syncIfNeeded() {
        let result = LaunchAgentSync.syncIfNeeded(
            service: currentService(),
            store: store,
            current: LaunchAgentSync.fingerprint(plistName: LaunchAgentPlist.name)
        )
        if case let .failed(message) = result {
            errorText = message
        } else {
            errorText = nil
        }
        refreshStatus()
    }

    func setEnabled(_ on: Bool) {
        do {
            try LaunchAgentSync.setEnabled(
                on,
                service: currentService(),
                store: store,
                current: LaunchAgentSync.fingerprint(plistName: LaunchAgentPlist.name)
            )
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        refreshStatus()
    }

    func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func currentService() -> LaunchAgentService {
        if let service { return service }
        let created = SMAppServiceAdapter(plistName: LaunchAgentPlist.name)
        service = created
        return created
    }

    private static func describe(_ status: LaunchAgentStatus) -> String {
        switch status {
        case .notRegistered:
            return "not registered"
        case .enabled:
            return "enabled"
        case .requiresApproval:
            return "requires approval in System Settings"
        case .notFound:
            return "not found (plist is missing from the bundle)"
        case .other:
            return "unknown"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel
    @State private var showingAppGroup = false

    init(model: MenuModel) {
        self.model = model
        _loginItem = ObservedObject(wrappedValue: model.loginItem)
    }

    private var appGroupStatusText: String {
        model.appGroupDetail.hasPrefix("/") ? "Ready" : "Check"
    }

    var body: some View {
        Form {
            Section("Device") {
                TextField("Device name", text: Binding(
                    get: { model.deviceName },
                    set: { _ in }
                ))
                .disabled(true)
                if let version = model.collectorVersion {
                    Text("Collector: \(version)")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                }
                Text(model.deviceNameNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
                if let deviceNameError = model.deviceNameError {
                    Text(deviceNameError)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                }
            }
            SyncSection(pairing: model.pairing)
            QuotasSection(quotas: model.quotaSettings, deviceNameError: model.deviceNameError)
            Section("Launch at login") {
                Toggle("Launch at login", isOn: Binding(
                    get: { loginItem.enabled },
                    set: { loginItem.setEnabled($0) }
                ))
                Text("Snorlax registers this login item; snorlax install and snorlax uninstall refuse while it is registered.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
                Text("Login item: \(loginItem.statusText)")
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                if let errorText = loginItem.errorText {
                    Text(errorText)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                }
                Button("Open Login Items Settings") {
                    loginItem.openSettings()
                }
            }
            Section("Diagnostics") {
                Button("Run diagnostics") {
                    model.runDiagnostics()
                }
                DisclosureGroup(isExpanded: $showingAppGroup) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.appGroupIdentifier)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                            .textSelection(.enabled)
                        Text(model.appGroupDetail)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .textSelection(.enabled)
                    }
                    .padding(.top, 2)
                } label: {
                    HStack {
                        Text("Widget App Group")
                        Spacer()
                        Text(appGroupStatusText)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(model.appGroupDetail.hasPrefix("/") ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                    }
                }
                if let doctor = model.diagnostics {
                    HStack {
                        Text(doctor.healthy ? "Healthy" : "Problems found")
                            .font(FieldMeterFont.stampBold)
                        Spacer()
                        Button("Copy diagnostics") {
                            let text = doctor.checks
                                .map { "\($0.id): \($0.status.rawValue) — \($0.detail)" }
                                .joined(separator: "\n")
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                        }
                        .buttonStyle(.borderless)
                    }
                    ForEach(Array(doctor.checks.enumerated()), id: \.offset) { _, check in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: Self.statusIcon(check.status))
                                .foregroundStyle(Self.statusColor(check.status))
                                .font(.system(size: 11.5))
                            Text("\(check.id): \(check.status.rawValue) — \(check.detail)")
                                .font(FieldMeterFont.stamp)
                                .textSelection(.enabled)
                        }
                    }
                }
                if let diagnosticsError = model.diagnosticsError {
                    Text(diagnosticsError)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                }
            }
            Section("Days") {
                Text(model.timeZoneHelp)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(8)
        .background(SettingsWindowConfigurator())
        .background(FieldMeterColor.chassisBg)
        .environment(\.colorScheme, .light)
        .onAppear {
            loginItem.refreshStatus()
            model.loadDeviceName()
            model.pairing.apply(status: model.snapshotStatus)
            Task { await model.pairing.loadDefaultDeviceName() }
            Task { await model.quotaSettings.load() }
        }
        .onChange(of: model.snapshotStatus) { _, status in
            model.pairing.apply(status: status)
        }
        .onDisappear {
            model.pairing.settingsDisappeared()
            model.quotaSettings.settingsDisappeared()
        }
    }

    private static func statusIcon(_ status: CheckStatus) -> String {
        switch status {
        case .ok:
            return "checkmark.circle.fill"
        case .warn:
            return "exclamationmark.triangle.fill"
        case .error:
            return "xmark.octagon.fill"
        }
    }

    private static func statusColor(_ status: CheckStatus) -> Color {
        switch status {
        case .ok:
            return .green
        case .warn:
            return .yellow
        case .error:
            return .red
        }
    }
}

/// Backend URL, admin token, and pair or unpair. The fields and the buttons bind
/// to `PairingModel`; this view does not run the collector itself.
private struct SyncSection: View {
    @ObservedObject var pairing: PairingModel
    @State private var confirmingUnpair = false

    var body: some View {
        Section("Sync") {
            if pairing.paired {
                Text("Paired")
                Text("Sync: \(pairing.syncStateText)")
                Text("Last sync: \(pairing.lastSyncText)")
                Button("Unpair", role: .destructive) {
                    confirmingUnpair = true
                }
                .disabled(pairing.running)
                .confirmationDialog(
                    "Unpair this device?",
                    isPresented: $confirmingUnpair,
                    titleVisibility: .visible
                ) {
                    Button("Unpair", role: .destructive) {
                        Task { await pairing.unpair() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Sync stops; the local data is kept.")
                }
            } else {
                TextField("Backend URL", text: $pairing.backendURL)
                    .autocorrectionDisabled()
                    .disabled(pairing.running)
                TextField("Device name", text: $pairing.deviceName)
                    .autocorrectionDisabled()
                    .disabled(pairing.running)
                SecureField("Admin token", text: $pairing.adminToken)
                    .disabled(pairing.running)
                Text("The admin token is used only for this pairing. It is not saved. Closing this window, finishing pairing, or unpairing clears it. Minimizing, hiding, or switching apps does not, so close the window when you are done.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
                if pairing.running {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Pairing can take a couple of minutes: the first sync uploads the whole local history.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FieldMeterColor.inkMuted)
                    }
                }
                Button("Pair") {
                    Task { await pairing.pair() }
                }
                .disabled(!pairing.canPair)
            }
            if let notice = pairing.notice {
                Text(notice)
                    .font(FieldMeterFont.stamp)
                    .textSelection(.enabled)
            }
        }
    }
}

private struct QuotasSection: View {
    @ObservedObject var quotas: QuotaSettingsModel
    let deviceNameError: String?
    @State private var pendingRemoval: (provider: QuotaProvider, slot: String, fullTitle: String)?

    private func cliBinding(_ provider: QuotaProvider) -> Binding<Bool> {
        Binding(
            get: {
                guard quotas.loaded else { return false }
                return quotas.targets.first(where: { $0.provider == provider })?.enabled ?? true
            },
            set: { enabled in Task { await quotas.setCliProvider(provider, enabled: enabled) } }
        )
    }

    private var apiTargets: [QuotaTarget] {
        quotas.targets.filter { $0.kind == .api }
    }

    private var controlsDisabled: Bool {
        !quotas.loaded || quotas.loading || quotas.running
    }

    var body: some View {
        Section("Quota Sources") {
            if let loadError = quotas.loadError {
                Text(loadError == deviceNameError ? "Unavailable until the bundled collector is reachable." : loadError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .textSelection(.enabled)
            }

            Toggle("Codex CLI", isOn: cliBinding(.codex))
                .disabled(controlsDisabled)
            Toggle("Antigravity CLI", isOn: cliBinding(.agy))
                .disabled(controlsDisabled)

            ForEach(Array(apiTargets.enumerated()), id: \.offset) { _, target in
                HStack(spacing: 8) {
                    let slot = target.slot ?? "default"
                    let regionText = target.region.map { " (\($0.rawValue))" } ?? ""
                    let labelText = target.label.map { " · \($0)" } ?? ""
                    let fullTitle = "\(QuotaDialBuilder.providerDisplayName(target.provider)) · \(slot)\(regionText)\(labelText)"
                    Text(fullTitle)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(fullTitle)
                    Spacer()
                    Text(target.hasKey ? "Key stored" : "Key missing")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(target.hasKey ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                    Button("Remove", role: .destructive) {
                        pendingRemoval = (provider: target.provider, slot: slot, fullTitle: fullTitle)
                    }
                    .accessibilityLabel("Remove \(fullTitle)")
                    .disabled(controlsDisabled)
                }
            }
        }
        .confirmationDialog(
            pendingRemoval.map { "Remove API key for \($0.fullTitle)?" } ?? "Remove API key?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = pendingRemoval {
                Button("Remove", role: .destructive) {
                    pendingRemoval = nil
                    Task { await quotas.removeApiAccount(provider: pending.provider, slot: pending.slot) }
                }
            }
            Button("Cancel", role: .cancel) {
                pendingRemoval = nil
            }
        } message: {
            Text("The stored key will be removed from the OS keychain.")
        }

        Section("Add or Update Quota API Key") {
            Picker("Provider", selection: $quotas.selectedProvider) {
                Text("Zhipu").tag(QuotaProvider.zhipu)
                Text("DeepSeek").tag(QuotaProvider.deepseek)
            }
            .disabled(controlsDisabled)

            if quotas.selectedProvider == .zhipu {
                Picker("Region", selection: $quotas.selectedRegion) {
                    Text("CN (bigmodel.cn)").tag(Region.cn)
                    Text("Global (z.ai)").tag(Region.global)
                }
                .disabled(controlsDisabled)
            }

            TextField("Slot", text: $quotas.slotDraft)
                .autocorrectionDisabled()
                .disabled(controlsDisabled)

            TextField("Label (optional)", text: $quotas.labelDraft)
                .autocorrectionDisabled()
                .disabled(controlsDisabled)

            SecureField("API Key", text: $quotas.apiKeyDraft)
                .disabled(controlsDisabled)

            Text("API keys are sent over stdin to the OS keychain and cleared immediately from memory when saved, failed, or when this window closes.")
                .font(.system(size: 11.5))
                .foregroundStyle(FieldMeterColor.inkMuted)

            Button("Save Key") {
                Task { await quotas.saveApiAccount() }
            }
            .disabled(!quotas.canSaveApiKey)

            if let notice = quotas.notice {
                Text(notice)
                    .font(FieldMeterFont.stamp)
                    .textSelection(.enabled)
            }
        }
    }
}

/// Forces light daylight Aqua chrome on the Settings window to match Popover and Console in Dark Mode.
private struct SettingsWindowConfigurator: NSViewRepresentable {
    static func configure(_ window: NSWindow) {
        if window.appearance?.name != .aqua {
            window.appearance = NSAppearance(named: .aqua)
        }
        let targetBg = NSColor(FieldMeterColor.chassisBg)
        if window.backgroundColor != targetBg {
            window.backgroundColor = targetBg
        }
    }

    final class ConfiguratorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                SettingsWindowConfigurator.configure(window)
            }
        }
    }

    func makeNSView(context: Context) -> ConfiguratorView {
        ConfiguratorView()
    }

    func updateNSView(_ nsView: ConfiguratorView, context: Context) {
        if let window = nsView.window {
            Self.configure(window)
        }
    }
}
