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

    init(model: MenuModel) {
        self.model = model
        _loginItem = ObservedObject(wrappedValue: model.loginItem)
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
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(model.deviceNameNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let deviceNameError = model.deviceNameError {
                    Text(deviceNameError)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
            SyncSection(pairing: model.pairing)
            QuotasSection(quotas: model.quotaSettings)
            Section("Launch at login") {
                Toggle("Launch at login", isOn: Binding(
                    get: { loginItem.enabled },
                    set: { loginItem.setEnabled($0) }
                ))
                Text("Snorlax registers this login item; snorlax install and snorlax uninstall refuse while it is registered.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Login item: \(loginItem.statusText)")
                    .font(.caption)
                if let errorText = loginItem.errorText {
                    Text(errorText)
                        .font(.caption)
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
                // S1 debug info: the App Group id and where the widget copy lives.
                Text(model.appGroupIdentifier)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text(model.appGroupDetail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let doctor = model.diagnostics {
                    HStack {
                        Text(doctor.healthy ? "Healthy" : "Problems found")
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
                                .font(.caption)
                            Text("\(check.id): \(check.status.rawValue) — \(check.detail)")
                                .font(.caption)
                                .textSelection(.enabled)
                        }
                    }
                }
                if let diagnosticsError = model.diagnosticsError {
                    Text(diagnosticsError)
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
            Section("Days") {
                Text(model.timeZoneHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(8)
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
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if pairing.running {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Pairing can take a couple of minutes: the first sync uploads the whole local history.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button("Pair") {
                    Task { await pairing.pair() }
                }
                .disabled(!pairing.canPair)
            }
            if let notice = pairing.notice {
                Text(notice)
                    .font(.caption)
                    .textSelection(.enabled)
            }
        }
    }
}

private struct QuotasSection: View {
    @ObservedObject var quotas: QuotaSettingsModel

    private func cliBinding(_ provider: QuotaProvider) -> Binding<Bool> {
        Binding(
            get: { quotas.targets.first(where: { $0.provider == provider })?.enabled ?? true },
            set: { enabled in Task { await quotas.setCliProvider(provider, enabled: enabled) } }
        )
    }

    private var apiTargets: [QuotaTarget] {
        quotas.targets.filter { $0.kind == .api }
    }

    var body: some View {
        Section("Quotas") {
            Toggle("Codex CLI", isOn: cliBinding(.codex))
                .disabled(quotas.running)
            Toggle("Antigravity CLI", isOn: cliBinding(.agy))
                .disabled(quotas.running)

            if !apiTargets.isEmpty {
                ForEach(Array(apiTargets.enumerated()), id: \.offset) { _, target in
                    HStack {
                        let slot = target.slot ?? "default"
                        let regionText = target.region.map { " (\($0.rawValue))" } ?? ""
                        let labelText = target.label.map { " · \($0)" } ?? ""
                        Text("\(QuotaDialBuilder.providerDisplayName(target.provider)) \(slot)\(regionText)\(labelText)")
                        Spacer()
                        Text(target.hasKey ? "key available" : "missing")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Remove", role: .destructive) {
                            Task { await quotas.removeApiAccount(provider: target.provider, slot: slot) }
                        }
                        .disabled(quotas.running)
                    }
                }
            }

            Picker("Provider", selection: $quotas.selectedProvider) {
                Text("Zhipu").tag(QuotaProvider.zhipu)
                Text("DeepSeek").tag(QuotaProvider.deepseek)
            }
            .disabled(quotas.running)

            if quotas.selectedProvider == .zhipu {
                Picker("Region", selection: $quotas.selectedRegion) {
                    Text("CN (bigmodel.cn)").tag(Region.cn)
                    Text("Global (z.ai)").tag(Region.global)
                }
                .disabled(quotas.running)
            }

            TextField("Slot", text: $quotas.slotDraft)
                .autocorrectionDisabled()
                .disabled(quotas.running)

            TextField("Label (optional)", text: $quotas.labelDraft)
                .autocorrectionDisabled()
                .disabled(quotas.running)

            SecureField("API Key", text: $quotas.apiKeyDraft)
                .disabled(quotas.running)

            Text("API keys are sent over stdin to the OS keychain and cleared immediately from memory when saved, failed, or when this window closes.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Save Key") {
                Task { await quotas.saveApiAccount() }
            }
            .disabled(!quotas.canSaveApiKey)

            if let notice = quotas.notice {
                Text(notice)
                    .font(.caption)
                    .textSelection(.enabled)
            }
        }
    }
}
