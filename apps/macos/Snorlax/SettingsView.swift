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

/// 2-column 3D hardware Setup deck hosted inside the unified Console window (`Telemetry | Setup`).
struct SettingsView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel
    @State private var showingAppGroup = false

    init(model: MenuModel) {
        self.model = model
        _loginItem = ObservedObject(wrappedValue: model.loginItem)
    }

    private var appGroupReady: Bool {
        model.appGroupDetail.hasPrefix("/")
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            ProportionalHStack(ratios: [1.0, 1.18], spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    deviceModule
                    SyncSection(pairing: model.pairing)
                    launchAtLoginModule
                    dayBoundariesModule
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: 10) {
                    QuotasSection(quotas: model.quotaSettings, deviceNameError: model.deviceNameError)
                    diagnosticsModule
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(FieldMeterGrid.consoleOuterPadding)
            .frame(maxWidth: .infinity, alignment: .top)
        }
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

    // MARK: - Left Column Modules

    private var deviceModule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Device & collector")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                if let version = model.collectorVersion, !version.isEmpty {
                    HStack(spacing: 5) {
                        FieldMeterLED(color: FieldMeterColor.signalGood, size: 6, glowing: false)
                        Text("v\(version)")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.signalGood)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .fieldMeterCapSurface()
                }
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Device name")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                    Text(model.deviceName)
                        .font(FieldMeterFont.tableRowBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 6)
                Text("Read-only")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(FieldMeterColor.moduleBg)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(FieldMeterColor.wellBorder, lineWidth: 1)
                            )
                    )
            }
            .fieldMeterWell(padding: EdgeInsets(top: 7, leading: 9, bottom: 7, trailing: 9))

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
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterModule(padding: EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset))
    }

    private var launchAtLoginModule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Launch at login")
                        .font(FieldMeterFont.stampBold)
                        .tracking(0.35)
                        .foregroundStyle(FieldMeterColor.inkSecondary)
                    Text("Runs the bundled refresh agent automatically in the background.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FieldMeterColor.inkMuted)
                }
                Spacer(minLength: 6)
                FieldMeterSwitch(
                    isOn: Binding(
                        get: { loginItem.enabled },
                        set: { loginItem.setEnabled($0) }
                    ),
                    accessibilityLabel: "Launch at login"
                )
            }

            HStack(spacing: 6) {
                FieldMeterLED(
                    color: loginItem.enabled ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted.opacity(0.55),
                    size: 6,
                    glowing: false
                )
                Text("Login item: \(loginItem.statusText)")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 0)
            }
            .fieldMeterWell(padding: EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))

            Text("Snorlax registers this login item; snorlax install and snorlax uninstall refuse while it is registered.")
                .font(.system(size: 11.5))
                .foregroundStyle(FieldMeterColor.inkMuted)

            if let errorText = loginItem.errorText {
                Text(errorText)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .textSelection(.enabled)
            }

            Button("Open Login Items Settings") {
                loginItem.openSettings()
            }
            .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 5, expands: false))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterModule(padding: EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset))
    }

    private var dayBoundariesModule: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Day boundaries")
                .font(FieldMeterFont.stampBold)
                .tracking(0.35)
                .foregroundStyle(FieldMeterColor.inkSecondary)
            Text(model.timeZoneHelp)
                .font(.system(size: 11.5))
                .foregroundStyle(FieldMeterColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterModule(padding: EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset))
    }

    // MARK: - Right Column Diagnostics Module

    private var diagnosticsModule: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("Diagnostics")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                Button("Run diagnostics") {
                    model.runDiagnostics()
                }
                .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 10, verticalPadding: 4, expands: false))
            }

            // Collapsible Widget App Group recessed well
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        showingAppGroup.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: showingAppGroup ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .frame(width: 12)
                        Text("Widget App Group")
                            .font(FieldMeterFont.tableRowBold)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer(minLength: 4)
                        HStack(spacing: 5) {
                            FieldMeterLED(
                                color: appGroupReady ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                                size: 6,
                                glowing: false
                            )
                            Text(appGroupReady ? "Ready" : "Check")
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(appGroupReady ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showingAppGroup {
                    DashedRule()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.appGroupIdentifier)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                            .textSelection(.enabled)
                        Text(model.appGroupDetail)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                            .textSelection(.enabled)
                    }
                }
            }
            .fieldMeterWell(padding: EdgeInsets(top: 7, leading: 9, bottom: 7, trailing: 9))

            if let doctor = model.diagnostics {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        FieldMeterLED(
                            color: doctor.healthy ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                            size: 6,
                            glowing: false
                        )
                        Text(doctor.healthy ? "Healthy" : "Problems found")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(doctor.healthy ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                        Spacer(minLength: 4)
                        Button("Copy diagnostics") {
                            let text = doctor.checks
                                .map { "\($0.id): \($0.status.rawValue) — \($0.detail)" }
                                .joined(separator: "\n")
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                        }
                        .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 8, verticalPadding: 3, expands: false))
                    }

                    ForEach(Array(doctor.checks.enumerated()), id: \.offset) { index, check in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: Self.statusIcon(check.status))
                                    .foregroundStyle(Self.statusColor(check.status))
                                    .font(.system(size: 11.5))
                                    .padding(.top, 1)
                                Text("\(check.id): \(check.status.rawValue) — \(check.detail)")
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .textSelection(.enabled)
                            }
                            if index < doctor.checks.count - 1 {
                                DashedRule()
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }

            if let diagnosticsError = model.diagnosticsError {
                Text(diagnosticsError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.accentCost)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterModule(padding: EdgeInsets(top: 10, leading: FieldMeterGrid.cardInset, bottom: 10, trailing: FieldMeterGrid.cardInset))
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
            return FieldMeterColor.signalGood
        case .warn:
            return FieldMeterColor.accentSignal
        case .error:
            return FieldMeterColor.accentCost
        }
    }
}

/// Backend URL, admin token, and pair or unpair. The fields and the buttons bind
/// to `PairingModel`; this view does not run the collector itself.
private struct SyncSection: View {
    @ObservedObject var pairing: PairingModel
    @State private var confirmingUnpair = false
    @FocusState private var focusedField: PairingField?

    private enum PairingField: Hashable {
        case backendURL
        case deviceName
        case adminToken
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Cloud sync")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    FieldMeterLED(
                        color: pairing.paired ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted.opacity(0.55),
                        size: 6,
                        glowing: false
                    )
                    Text(pairing.paired ? "Paired" : "Unpaired")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(pairing.paired ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted)
                }
            }
            .padding(.horizontal, FieldMeterGrid.cardInset)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            if pairing.paired {
                HStack(spacing: 0) {
                    syncReadoutCell(label: "Status", value: "Paired", valueColor: FieldMeterColor.signalGood, showDivider: true)
                    syncReadoutCell(label: "Sync", value: pairing.syncStateText, valueColor: FieldMeterColor.inkPrimary, showDivider: true)
                    syncReadoutCell(label: "Last sync", value: pairing.lastSyncText, valueColor: FieldMeterColor.inkPrimary, showDivider: false)
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(height: 1)
                }

                HStack(spacing: 10) {
                    if let notice = pairing.notice {
                        Text(notice)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                            .textSelection(.enabled)
                    } else {
                        Text("Uploads sanitized hourly buckets and quota snapshots only.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FieldMeterColor.inkMuted)
                    }
                    Spacer(minLength: 8)
                    Button("Unpair", role: .destructive) {
                        confirmingUnpair = true
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(destructive: true, horizontalPadding: 12, verticalPadding: 5, expands: false))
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
                }
                .padding(.horizontal, FieldMeterGrid.cardInset)
                .padding(.vertical, 9)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    labeledInput("Backend URL", isFocused: focusedField == .backendURL) {
                        TextField("Backend URL", text: $pairing.backendURL, prompt: Text("https://snorlax.example.com"))
                            .font(FieldMeterFont.tableRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .backendURL)
                    }

                    labeledInput("Device name", isFocused: focusedField == .deviceName) {
                        TextField("Device name", text: $pairing.deviceName, prompt: Text("my-mac"))
                            .font(FieldMeterFont.tableRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .deviceName)
                    }

                    labeledInput("Admin token", isFocused: focusedField == .adminToken) {
                        SecureField("Admin token", text: $pairing.adminToken, prompt: Text("Paste admin token"))
                            .font(FieldMeterFont.tableRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .adminToken)
                    }

                    Text("The admin token is used only for this pairing and is never saved. Leaving Setup, closing this window, finishing pairing, or unpairing clears it from memory.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)

                    if pairing.running {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Pairing can take a couple of minutes: the first sync uploads the whole local history.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FieldMeterColor.inkMuted)
                        }
                    }

                    HStack(spacing: 10) {
                        Button("Pair") {
                            Task { await pairing.pair() }
                        }
                        .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 14, verticalPadding: 6, expands: false))
                        .disabled(!pairing.canPair)

                        if let notice = pairing.notice {
                            Text(notice)
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkSecondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(FieldMeterGrid.cardInset)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterPlate()
    }

    private func syncReadoutCell(label: String, value: String, valueColor: Color, showDivider: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(FieldMeterFont.stamp)
                .foregroundStyle(FieldMeterColor.inkMuted)
                .lineLimit(1)
            Text(value)
                .font(FieldMeterFont.tableRowBold)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, FieldMeterGrid.cardInset)
        .padding(.vertical, 8)
        .overlay(alignment: .trailing) {
            if showDivider {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(width: 1)
            }
        }
    }

    private func labeledInput<Content: View>(
        _ title: String,
        isFocused: Bool,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(FieldMeterColor.inkSecondary)
            FieldMeterInputWell(isFocused: isFocused, content: content)
        }
    }
}

private struct QuotasSection: View {
    @ObservedObject var quotas: QuotaSettingsModel
    let deviceNameError: String?
    @State private var pendingRemoval: (provider: QuotaProvider, slot: String, fullTitle: String)?
    @FocusState private var focusedField: QuotaField?

    private enum QuotaField: Hashable {
        case slot
        case label
        case apiKey
    }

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
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 8) {
                Text("Quota sources")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                Spacer(minLength: 4)
                if quotas.loading {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(quotas.loaded ? "\(apiTargets.count) API slot\(apiTargets.count == 1 ? "" : "s")" : "Unavailable")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(quotas.loaded ? FieldMeterColor.inkMuted : FieldMeterColor.accentCost)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, FieldMeterGrid.cardInset)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            if let loadError = quotas.loadError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .padding(.top, 1)
                    Text(loadError == deviceNameError ? "Unavailable until the bundled collector is reachable." : loadError)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, FieldMeterGrid.cardInset)
                .padding(.vertical, 8)
                .background(FieldMeterColor.peakBandWash)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(height: 1)
                }
            }

            // 2-column CLI toggles
            HStack(spacing: 0) {
                cliToggleCell(provider: .codex, title: "Codex CLI", showDivider: true)
                cliToggleCell(provider: .agy, title: "Antigravity CLI", showDivider: false)
            }
            .disabled(controlsDisabled)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(height: 1)
            }

            // Configured API key slots
            if !apiTargets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Configured API accounts")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                    ForEach(Array(apiTargets.enumerated()), id: \.offset) { index, target in
                        let slot = target.slot ?? "default"
                        let regionText = target.region.map { " (\($0.rawValue))" } ?? ""
                        let labelText = target.label.map { " · \($0)" } ?? ""
                        let fullTitle = "\(QuotaDialBuilder.providerDisplayName(target.provider)) · \(slot)\(regionText)\(labelText)"
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                FieldMeterKeycapBadge.forProvider(target.provider, size: 19)
                                Text(fullTitle)
                                    .font(FieldMeterFont.tableRow)
                                    .foregroundStyle(FieldMeterColor.inkPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(fullTitle)
                                Spacer(minLength: 4)
                                HStack(spacing: 5) {
                                    FieldMeterLED(
                                        color: target.hasKey ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                                        size: 6,
                                        glowing: false
                                    )
                                    Text(target.hasKey ? "Key stored" : "Key missing")
                                        .font(FieldMeterFont.stampBold)
                                        .foregroundStyle(target.hasKey ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                                }
                                Button("Remove", role: .destructive) {
                                    pendingRemoval = (provider: target.provider, slot: slot, fullTitle: fullTitle)
                                }
                                .buttonStyle(FieldMeterCapButtonStyle(destructive: true, horizontalPadding: 8, verticalPadding: 3, expands: false))
                                .accessibilityLabel("Remove \(fullTitle)")
                                .disabled(controlsDisabled)
                            }
                            if index < apiTargets.count - 1 {
                                DashedRule()
                            }
                        }
                    }
                }
                .padding(.horizontal, FieldMeterGrid.cardInset)
                .padding(.vertical, 9)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(FieldMeterColor.plateHairline)
                        .frame(height: 1)
                }
            }

            // Add or update API key sub-section
            VStack(alignment: .leading, spacing: 9) {
                Text("Add or update quota API key")
                    .font(FieldMeterFont.stampBold)
                    .tracking(0.35)
                    .foregroundStyle(FieldMeterColor.inkSecondary)

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Provider")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        FieldMeterKeyGroup(
                            items: [
                                FieldMeterKeyGroupItem(value: QuotaProvider.zhipu, label: "Zhipu"),
                                FieldMeterKeyGroupItem(value: QuotaProvider.deepseek, label: "DeepSeek"),
                            ],
                            selection: $quotas.selectedProvider,
                            horizontalPadding: 10,
                            verticalPadding: 3,
                            fixedHeight: 26
                        )
                    }

                    if quotas.selectedProvider == .zhipu {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Region")
                                .font(FieldMeterFont.stampBold)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                            FieldMeterKeyGroup(
                                items: [
                                    FieldMeterKeyGroupItem(value: Region.cn, label: "CN (bigmodel.cn)"),
                                    FieldMeterKeyGroupItem(value: Region.global, label: "Global (z.ai)"),
                                ],
                                selection: $quotas.selectedRegion,
                                horizontalPadding: 9,
                                verticalPadding: 3,
                                fixedHeight: 26
                            )
                        }
                    }
                    Spacer(minLength: 0)
                }
                .disabled(controlsDisabled)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Slot")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        FieldMeterInputWell(isFocused: focusedField == .slot) {
                            TextField("Slot", text: $quotas.slotDraft, prompt: Text("default"))
                                .font(FieldMeterFont.tableRow)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .textFieldStyle(.plain)
                                .autocorrectionDisabled()
                                .disabled(controlsDisabled)
                                .focused($focusedField, equals: .slot)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Label (optional)")
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        FieldMeterInputWell(isFocused: focusedField == .label) {
                            TextField("Label (optional)", text: $quotas.labelDraft, prompt: Text("Personal / Work"))
                                .font(FieldMeterFont.tableRow)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .textFieldStyle(.plain)
                                .autocorrectionDisabled()
                                .disabled(controlsDisabled)
                                .focused($focusedField, equals: .label)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("API Key")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkMuted)
                    FieldMeterInputWell(isFocused: focusedField == .apiKey) {
                        SecureField("API Key", text: $quotas.apiKeyDraft, prompt: Text("Paste API key"))
                            .font(FieldMeterFont.tableRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .disabled(controlsDisabled)
                            .focused($focusedField, equals: .apiKey)
                    }
                }

                Text("API keys are sent over stdin to the OS keychain and cleared immediately from memory when saved, on failure, when leaving Setup, or when this window closes.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("Save Key") {
                        Task { await quotas.saveApiAccount() }
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 14, verticalPadding: 6, expands: false))
                    .disabled(!quotas.canSaveApiKey)

                    if let notice = quotas.notice {
                        Text(notice)
                            .font(FieldMeterFont.stamp)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(FieldMeterGrid.cardInset)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fieldMeterPlate()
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
    }

    private func cliToggleCell(provider: QuotaProvider, title: String, showDivider: Bool) -> some View {
        HStack(spacing: 8) {
            FieldMeterKeycapBadge.forProvider(provider, size: 20)
            Text(title)
                .font(FieldMeterFont.tableRowBold)
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            FieldMeterSwitch(isOn: cliBinding(provider), accessibilityLabel: title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, FieldMeterGrid.cardInset)
        .padding(.vertical, 9)
        .overlay(alignment: .trailing) {
            if showDivider {
                Rectangle()
                    .fill(FieldMeterColor.plateHairline)
                    .frame(width: 1)
            }
        }
    }
}
