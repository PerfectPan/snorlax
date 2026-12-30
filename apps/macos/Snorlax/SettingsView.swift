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

// MARK: - Apple System Settings Palette

private enum AppleSettingsNSColor {
    static let windowBg = FieldMeterNSColor.adaptive(light: 0xF5F5F7, dark: 0x1E1E1E)
}

private enum AppleSettingsColor {
    static let windowBg = Color.adaptive(light: 0xF5F5F7, dark: 0x1E1E1E)
    static let sidebarBg = Color.adaptive(light: 0xECECEE, dark: 0x252527)
    static let sidebarDivider = Color.adaptive(light: 0xD1D1D6, dark: 0x3A3A3D)
    static let groupBg = Color.adaptive(light: 0xFFFFFF, dark: 0x2C2C2E)
    static let groupBorder = Color.adaptive(light: 0xE2E2E7, dark: 0x3C3C40)
    static let rowSeparator = Color.adaptive(light: 0xE6E6EB, dark: 0x3A3A3E)

    static let labelPrimary = Color.adaptive(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let labelSecondary = Color.adaptive(light: 0x515154, dark: 0xA8A8AE)
    static let labelTertiary = Color.adaptive(light: 0x5E5E63, dark: 0x98989F)

    static let accentBlue = Color.adaptive(light: 0x0066CC, dark: 0x0A84FF)
    static let accentBlueFill = Color(hex: 0x0066CC)
    static let statusGreen = Color.adaptive(light: 0x15803D, dark: 0x30D158)
    static let statusOrange = Color.adaptive(light: 0xC2410C, dark: 0xFF9F0A)
    static let statusRed = Color.adaptive(light: 0xC81E1E, dark: 0xFF9892)
    static let warningBg = Color.adaptive(light: 0xFFF4EC, dark: 0x3A2616)
    static let warningBorder = Color.adaptive(light: 0xF3CFAF, dark: 0x6B4323)

    static let controlBg = Color.adaptive(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let controlBorder = Color.adaptive(light: 0xCBCBD1, dark: 0x4E4E52)
    static let controlPressedBg = Color.adaptive(light: 0xEBEBF0, dark: 0x46464A)

    static let segmentedTrack = Color.adaptive(light: 0xE5E5EA, dark: 0x1B1B1D)
    static let segmentedActive = Color.adaptive(light: 0xFFFFFF, dark: 0x4A4A4E)
    static let segmentedBorder = Color.adaptive(light: 0xD4D4DA, dark: 0x3C3C40)

    static let inputBg = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let inputBorder = Color.adaptive(light: 0xCFCFD4, dark: 0x48484D)

    static let switchOffTrack = Color.adaptive(light: 0xCECED4, dark: 0x48484D)
    static let switchOnTrack = Color.adaptive(light: 0x248A3D, dark: 0x30D158)

    static let badgeTextOnBlue = Color.white
    static let sidebarSelection = Color(hex: 0x0066CC)
}

private enum AppleSettingsFont {
    static let paneTitle = Font.system(size: 16, weight: .bold)
    static let sectionHeader = Font.system(size: 13, weight: .semibold)
    static let sidebarItem = Font.system(size: 13, weight: .regular)
    static let sidebarItemSelected = Font.system(size: 13, weight: .medium)
    static let rowTitle = Font.system(size: 13, weight: .regular)
    static let rowTitleMedium = Font.system(size: 13, weight: .medium)
    static let rowValue = Font.system(size: 13, weight: .regular)
    static let button = Font.system(size: 12.5, weight: .medium)
    static let caption = Font.system(size: 11.5, weight: .regular)
    static let captionMedium = Font.system(size: 11.5, weight: .medium)
    static let mono = Font.system(size: 11.5, weight: .regular, design: .monospaced)
    static let monoMedium = Font.system(size: 11.5, weight: .medium, design: .monospaced)
}

private enum AppleSettingsMetrics {
    static let sidebarWidth: CGFloat = 208
    static let headerHeight: CGFloat = 48
    static let groupCornerRadius: CGFloat = 10
    static let detailHorizontalPadding: CGFloat = 20
    static let detailMaxWidth: CGFloat = 620
    static let rowHorizontalPadding: CGFloat = 14
    static let rowVerticalPadding: CGFloat = 10
}

// MARK: - Standalone Settings Window

/// Standalone Apple System Settings window with a fixed sidebar and inset-grouped detail panes.
struct SettingsView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel
    var isOffscreenRender: Bool = false
    @State private var windowBox = SettingsWindowBox()

    init(model: MenuModel, isOffscreenRender: Bool = false) {
        self.model = model
        self.isOffscreenRender = isOffscreenRender
        _loginItem = ObservedObject(wrappedValue: model.loginItem)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: AppleSettingsMetrics.sidebarWidth)
                .frame(maxHeight: .infinity)

            Rectangle()
                .fill(AppleSettingsColor.sidebarDivider)
                .frame(width: 1)
                .frame(maxHeight: .infinity)

            detailColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(
            HiddenTitlebarWindowConfigurator(
                toolbarIdentifier: NSToolbar.Identifier("snorlax-settings"),
                backgroundColor: AppleSettingsNSColor.windowBg,
                appearance: model.appearance,
                applyAppearance: !isOffscreenRender,
                onWindowChange: { window in
                    if windowBox.window !== window {
                        windowBox.window = window
                    }
                }
            )
        )
        .background(AppleSettingsColor.windowBg)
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
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            guard let closed = note.object as? NSWindow, closed === windowBox.window else { return }
            model.pairing.settingsDisappeared()
            model.quotaSettings.settingsDisappeared()
        }
        .onDisappear {
            model.pairing.settingsDisappeared()
            model.quotaSettings.settingsDisappeared()
        }
    }

    // MARK: - Left Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clearance for traffic lights inside the hidden-titlebar window.
            Color.clear
                .frame(height: AppleSettingsMetrics.headerHeight)
                .frame(maxWidth: .infinity)
                .background(WindowDragHandle())

            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsPane.allCases) { pane in
                    sidebarRow(pane)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)

            Spacer(minLength: 0)
        }
        .background {
            if isOffscreenRender {
                AppleSettingsColor.sidebarBg
            } else {
                ZStack {
                    WindowBackdropView(material: .sidebar)
                    AppleSettingsColor.sidebarBg.opacity(0.68)
                }
            }
        }
    }

    private func sidebarRow(_ pane: SettingsPane) -> some View {
        let isSelected = model.settingsPane == pane
        return Button {
            model.settingsPane = pane
        } label: {
            HStack(spacing: 9) {
                SidebarCategoryBadge(pane: pane)
                Text(pane.title)
                    .font(isSelected ? AppleSettingsFont.sidebarItemSelected : AppleSettingsFont.sidebarItem)
                    .foregroundStyle(isSelected ? AppleSettingsColor.badgeTextOnBlue : AppleSettingsColor.labelPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? AppleSettingsColor.sidebarSelection : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Right Detail Column

    private var detailColumn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(model.settingsPane.title)
                    .font(AppleSettingsFont.paneTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppleSettingsMetrics.detailHorizontalPadding)
            .frame(height: AppleSettingsMetrics.headerHeight)
            .background(WindowDragHandle())

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    switch model.settingsPane {
                    case .general:
                        GeneralSettingsPane(model: model, loginItem: loginItem)
                    case .sync:
                        SyncSettingsPane(pairing: model.pairing)
                    case .quotas:
                        QuotasSettingsPane(
                            quotas: model.quotaSettings,
                            deviceNameError: model.deviceNameError
                        )
                    case .diagnostics:
                        DiagnosticsSettingsPane(model: model)
                    }
                }
                .frame(maxWidth: AppleSettingsMetrics.detailMaxWidth, alignment: .leading)
                .padding(.horizontal, AppleSettingsMetrics.detailHorizontalPadding)
                .padding(.top, 2)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .background(AppleSettingsColor.windowBg)
    }
}

// MARK: - Pane 1: General

private struct GeneralSettingsPane: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel

    var body: some View {
        SettingsGroup {
            AppearancePickerRow(
                selection: Binding(
                    get: { model.appearance },
                    set: { model.setAppearance($0) }
                )
            )
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, 14)
        }

        SettingsGroup(
            title: "Startup",
            footer: "Snorlax registers this login item; snorlax install and snorlax uninstall refuse while it is registered."
        ) {
            SettingsRow(
                title: "Open at Login",
                subtitle: "Runs the bundled refresh agent automatically in the background."
            ) {
                AppleSwitch(
                    isOn: Binding(
                        get: { loginItem.enabled },
                        set: { loginItem.setEnabled($0) }
                    ),
                    accessibilityLabel: "Open at Login"
                )
            }

            SettingsRowDivider()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Background Item")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(loginItem.enabled ? AppleSettingsColor.statusGreen : AppleSettingsColor.labelTertiary.opacity(0.6))
                                .frame(width: 6.5, height: 6.5)
                            Text(loginItem.statusText)
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Open Login Items…") {
                        loginItem.openSettings()
                    }
                    .buttonStyle(AppleButtonStyle())
                }

                if let errorText = loginItem.errorText {
                    Text(errorText)
                        .font(AppleSettingsFont.caption)
                        .foregroundStyle(AppleSettingsColor.statusRed)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
        }

        SettingsGroup(
            title: "Device & Time Zone",
            footer: "\(model.deviceNameNote)\n\(model.timeZoneHelp)"
        ) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text("Device Name")
                        .font(AppleSettingsFont.rowTitle)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                    Spacer(minLength: 8)
                    Text(model.deviceName)
                        .font(AppleSettingsFont.rowValue)
                        .foregroundStyle(AppleSettingsColor.labelSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                if let deviceNameError = model.deviceNameError {
                    Text(deviceNameError)
                        .font(AppleSettingsFont.caption)
                        .foregroundStyle(AppleSettingsColor.statusRed)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            HStack(spacing: 12) {
                Text("Bundled Collector")
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                Spacer(minLength: 8)
                Text(collectorVersionText)
                    .font(AppleSettingsFont.monoMedium)
                    .foregroundStyle(AppleSettingsColor.labelSecondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
        }
    }

    private var collectorVersionText: String {
        if let version = model.collectorVersion, !version.isEmpty {
            return "v\(version)"
        }
        return "Unavailable"
    }
}

/// Visual macOS System Settings miniature window selector for Light, Dark, and Auto.
private struct AppearancePickerRow: View {
    @Binding var selection: AppAppearance

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Appearance")
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                Text("Applies to Snorlax popover, Console, and Settings.")
                    .font(AppleSettingsFont.caption)
                    .foregroundStyle(AppleSettingsColor.labelSecondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 14) {
                ForEach(AppAppearance.allCases, id: \.self) { option in
                    AppearanceThumbnailOption(
                        appearance: option,
                        isSelected: selection == option
                    ) {
                        selection = option
                    }
                }
            }
        }
    }
}

private struct AppearanceThumbnailOption: View {
    let appearance: AppAppearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    thumbnailPreview
                        .frame(width: 68, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isSelected ? AppleSettingsColor.accentBlue : AppleSettingsColor.controlBorder,
                                    lineWidth: isSelected ? 2 : 1
                                )
                        )
                }
                .padding(2)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? AppleSettingsColor.accentBlue.opacity(0.28) : Color.clear,
                            lineWidth: 2
                        )
                )

                Text(appearance.title)
                    .font(isSelected ? AppleSettingsFont.captionMedium : AppleSettingsFont.caption)
                    .foregroundStyle(isSelected ? AppleSettingsColor.labelPrimary : AppleSettingsColor.labelSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(appearance.title) appearance")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var thumbnailPreview: some View {
        switch appearance {
        case .light:
            miniWindow(isDark: false)
        case .dark:
            miniWindow(isDark: true)
        case .auto:
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    miniWindow(isDark: true)
                        .frame(width: geo.size.width, height: geo.size.height)
                    miniWindow(isDark: false)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().frame(width: geo.size.width / 2)
                                Spacer(minLength: 0)
                            }
                        )
                    Rectangle()
                        .fill(Color.black.opacity(0.18))
                        .frame(width: 0.75, height: geo.size.height)
                        .offset(x: geo.size.width / 2 - 0.375)
                }
            }
        }
    }

    private func miniWindow(isDark: Bool) -> some View {
        let wallTop = isDark ? Color(hex: 0x1D2842) : Color(hex: 0x8EC5FC)
        let wallBottom = isDark ? Color(hex: 0x2F2347) : Color(hex: 0xE0C3FC)
        let sidebar = isDark ? Color(hex: 0x2C2C2E) : Color(hex: 0xECECEF)
        let content = isDark ? Color(hex: 0x1E1E20) : Color(hex: 0xFFFFFF)
        let line = isDark ? Color.white.opacity(0.24) : Color.black.opacity(0.16)

        return ZStack(alignment: .bottomTrailing) {
            LinearGradient(
                colors: [wallTop, wallBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 2) {
                        Circle().fill(Color(hex: 0xFF5F57)).frame(width: 3.5, height: 3.5)
                        Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 3.5, height: 3.5)
                        Circle().fill(Color(hex: 0x28C840)).frame(width: 3.5, height: 3.5)
                    }
                    .padding(.bottom, 2)
                    Capsule().fill(Color(hex: 0x0A84FF)).frame(width: 11, height: 3)
                    Capsule().fill(line).frame(width: 12, height: 2.5)
                    Capsule().fill(line).frame(width: 9, height: 2.5)
                    Spacer(minLength: 0)
                }
                .padding(4)
                .frame(width: 20, alignment: .topLeading)
                .background(sidebar)

                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color(hex: 0x0A84FF).opacity(0.85))
                        .frame(width: 18, height: 5)
                    Capsule().fill(line).frame(width: 24, height: 2.5)
                    Capsule().fill(line).frame(width: 20, height: 2.5)
                    Spacer(minLength: 0)
                }
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(content)
            }
            .frame(width: 52, height: 31)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 2, x: 0, y: 1)
            .padding(.trailing, 5)
            .padding(.bottom, 5)
        }
    }
}

// MARK: - Pane 2: Cloud Sync

private struct SyncSettingsPane: View {
    @ObservedObject var pairing: PairingModel
    @State private var confirmingUnpair = false
    @FocusState private var focusedField: PairingField?

    private enum PairingField: Hashable {
        case backendURL
        case deviceName
        case adminToken
    }

    var body: some View {
        Group {
            if pairing.paired {
                SettingsGroup(title: "Sync Status") {
                    HStack(spacing: 12) {
                        Text("Status")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(AppleSettingsColor.statusGreen)
                                .frame(width: 7, height: 7)
                            Text("Paired")
                                .font(AppleSettingsFont.rowTitleMedium)
                                .foregroundStyle(AppleSettingsColor.statusGreen)
                        }
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

                    SettingsRowDivider()

                    HStack(spacing: 12) {
                        Text("Sync State")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                        Spacer(minLength: 8)
                        Text(pairing.syncStateText)
                            .font(AppleSettingsFont.monoMedium)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

                    SettingsRowDivider()

                    HStack(spacing: 12) {
                        Text("Last Sync")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                        Spacer(minLength: 8)
                        Text(pairing.lastSyncText)
                            .font(AppleSettingsFont.monoMedium)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                }

                SettingsGroup {
                    HStack(spacing: 12) {
                        if let notice = pairing.notice {
                            Text(notice)
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                                .textSelection(.enabled)
                        } else {
                            Text("Uploads sanitized hourly buckets and quota snapshots only.")
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                        }
                        Spacer(minLength: 8)
                        Button("Unpair…", role: .destructive) {
                            confirmingUnpair = true
                        }
                        .buttonStyle(AppleButtonStyle(role: .destructive))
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
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                }
            } else {
                SettingsGroup(
                    title: "Pair with Worker",
                    footer: "The admin token is used only for this pairing and is never saved. Leaving Cloud Sync, closing Settings, finishing pairing, or unpairing clears it from memory."
                ) {
                    SettingsLabeledInputRow(label: "Backend URL", isFocused: focusedField == .backendURL) {
                        TextField("Backend URL", text: $pairing.backendURL, prompt: Text("https://snorlax.example.com"))
                            .font(AppleSettingsFont.mono)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .backendURL)
                    }

                    SettingsRowDivider()

                    SettingsLabeledInputRow(label: "Device Name", isFocused: focusedField == .deviceName) {
                        TextField("Device Name", text: $pairing.deviceName, prompt: Text("my-mac"))
                            .font(AppleSettingsFont.mono)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .deviceName)
                    }

                    SettingsRowDivider()

                    SettingsLabeledInputRow(label: "Admin Token", isFocused: focusedField == .adminToken) {
                        SecureField("Admin Token", text: $pairing.adminToken, prompt: Text("Paste admin token"))
                            .font(AppleSettingsFont.mono)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                            .textFieldStyle(.plain)
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .adminToken)
                    }

                    SettingsRowDivider()

                    HStack(spacing: 10) {
                        if pairing.running {
                            ProgressView()
                                .controlSize(.small)
                            Text("Pairing can take a couple of minutes: the first sync uploads local history.")
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                        } else if let notice = pairing.notice {
                            Text(notice)
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                                .textSelection(.enabled)
                        } else {
                            Text("Status: Unpaired")
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                        }

                        Spacer(minLength: 8)

                        Button("Pair") {
                            Task { await pairing.pair() }
                        }
                        .buttonStyle(AppleButtonStyle(role: .primary))
                        .disabled(!pairing.canPair)
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                }
            }
        }
        .onDisappear {
            pairing.settingsDisappeared()
        }
    }
}

// MARK: - Pane 3: Quotas

private struct QuotasSettingsPane: View {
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
        Group {
            if let loadError = quotas.loadError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(AppleSettingsColor.statusOrange)
                        .padding(.top, 1)
                    Text(loadError == deviceNameError ? "Unavailable until the bundled collector is reachable." : loadError)
                        .font(AppleSettingsFont.captionMedium)
                        .foregroundStyle(AppleSettingsColor.statusOrange)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: AppleSettingsMetrics.groupCornerRadius, style: .continuous)
                        .fill(AppleSettingsColor.warningBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: AppleSettingsMetrics.groupCornerRadius, style: .continuous)
                                .strokeBorder(AppleSettingsColor.warningBorder, lineWidth: 1)
                        )
                )
            }

            SettingsGroup(title: "CLI Sources") {
                cliRow(provider: .codex, title: "Codex CLI")
                SettingsRowDivider()
                cliRow(provider: .agy, title: "Antigravity CLI")
            }
            .disabled(controlsDisabled)

            SettingsGroup(title: "API Accounts") {
                if apiTargets.isEmpty {
                    HStack {
                        Text(quotas.loading ? "Loading quota accounts…" : "No API keys configured")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                } else {
                    ForEach(Array(apiTargets.enumerated()), id: \.offset) { index, target in
                        let slot = target.slot ?? "default"
                        let regionText = target.region.map { " (\($0.rawValue))" } ?? ""
                        let labelText = target.label.map { " · \($0)" } ?? ""
                        let fullTitle = "\(QuotaDialBuilder.providerDisplayName(target.provider)) · \(slot)\(regionText)\(labelText)"

                        HStack(spacing: 10) {
                            FieldMeterKeycapBadge.forProvider(target.provider, size: 20)
                            Text(fullTitle)
                                .font(AppleSettingsFont.rowTitle)
                                .foregroundStyle(AppleSettingsColor.labelPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(fullTitle)
                            Spacer(minLength: 6)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(target.hasKey ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                                    .frame(width: 7, height: 7)
                                Text(target.hasKey ? "Key stored" : "Key missing")
                                    .font(AppleSettingsFont.captionMedium)
                                    .foregroundStyle(target.hasKey ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            Button("Remove…", role: .destructive) {
                                pendingRemoval = (provider: target.provider, slot: slot, fullTitle: fullTitle)
                            }
                            .buttonStyle(AppleButtonStyle(role: .destructive))
                            .accessibilityLabel("Remove \(fullTitle)")
                            .disabled(controlsDisabled)
                        }
                        .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                        .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

                        if index < apiTargets.count - 1 {
                            SettingsRowDivider()
                        }
                    }
                }
            }

            SettingsGroup(
                title: "Add or Update API Key",
                footer: "API keys are sent over stdin to the OS keychain and cleared immediately from memory when saved, on failure, when leaving Quotas, or when Settings closes."
            ) {
                HStack(spacing: 12) {
                    Text("Provider")
                        .font(AppleSettingsFont.rowTitle)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                    Spacer(minLength: 8)
                    AppleSegmentedControl(
                        items: [
                            AppleSegmentItem(value: QuotaProvider.zhipu, label: "Zhipu"),
                            AppleSegmentItem(value: QuotaProvider.deepseek, label: "DeepSeek"),
                        ],
                        selection: $quotas.selectedProvider
                    )
                }
                .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                .disabled(controlsDisabled)

                if quotas.selectedProvider == .zhipu {
                    SettingsRowDivider()
                    HStack(spacing: 12) {
                        Text("Region")
                            .font(AppleSettingsFont.rowTitle)
                            .foregroundStyle(AppleSettingsColor.labelPrimary)
                        Spacer(minLength: 8)
                        AppleSegmentedControl(
                            items: [
                                AppleSegmentItem(value: Region.cn, label: "CN (bigmodel.cn)"),
                                AppleSegmentItem(value: Region.global, label: "Global (z.ai)"),
                            ],
                            selection: $quotas.selectedRegion
                        )
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
                    .disabled(controlsDisabled)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "Slot", isFocused: focusedField == .slot) {
                    TextField("Slot", text: $quotas.slotDraft, prompt: Text("default"))
                        .font(AppleSettingsFont.mono)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .slot)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "Label", isFocused: focusedField == .label) {
                    TextField("Label", text: $quotas.labelDraft, prompt: Text("Optional (Personal / Work)"))
                        .font(AppleSettingsFont.rowTitle)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .label)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "API Key", isFocused: focusedField == .apiKey) {
                    SecureField("API Key", text: $quotas.apiKeyDraft, prompt: Text("Paste API key"))
                        .font(AppleSettingsFont.mono)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                        .textFieldStyle(.plain)
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .apiKey)
                }

                SettingsRowDivider()

                HStack(spacing: 10) {
                    if let notice = quotas.notice {
                        Text(notice)
                            .font(AppleSettingsFont.caption)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                            .textSelection(.enabled)
                    } else if quotas.loading {
                        ProgressView().controlSize(.mini)
                        Text("Loading quota configuration…")
                            .font(AppleSettingsFont.caption)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                    } else {
                        Text("\(apiTargets.count) API slot\(apiTargets.count == 1 ? "" : "s") configured")
                            .font(AppleSettingsFont.caption)
                            .foregroundStyle(AppleSettingsColor.labelSecondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    Button("Save Key") {
                        Task { await quotas.saveApiAccount() }
                    }
                    .buttonStyle(AppleButtonStyle(role: .primary))
                    .disabled(!quotas.canSaveApiKey)
                }
                .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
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
        .onDisappear {
            quotas.settingsDisappeared()
        }
    }

    private func cliRow(provider: QuotaProvider, title: String) -> some View {
        HStack(spacing: 10) {
            FieldMeterKeycapBadge.forProvider(provider, size: 20)
            Text(title)
                .font(AppleSettingsFont.rowTitle)
                .foregroundStyle(AppleSettingsColor.labelPrimary)
            Spacer(minLength: 8)
            AppleSwitch(isOn: cliBinding(provider), accessibilityLabel: title)
        }
        .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
    }
}

// MARK: - Pane 4: Diagnostics

private struct DiagnosticsSettingsPane: View {
    @ObservedObject var model: MenuModel

    private var appGroupReady: Bool {
        model.appGroupDetail.hasPrefix("/")
    }

    var body: some View {
        SettingsGroup(title: "Collector Health") {
            HStack(spacing: 10) {
                if let doctor = model.diagnostics {
                    Circle()
                        .fill(doctor.healthy ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                        .frame(width: 8, height: 8)
                    Text(doctor.healthy ? "Healthy" : "Problems Found")
                        .font(AppleSettingsFont.rowTitleMedium)
                        .foregroundStyle(doctor.healthy ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                } else {
                    Text("Collector Doctor")
                        .font(AppleSettingsFont.rowTitle)
                        .foregroundStyle(AppleSettingsColor.labelPrimary)
                }

                Spacer(minLength: 8)

                if let doctor = model.diagnostics {
                    Button("Copy") {
                        let text = doctor.checks
                            .map { "\($0.id): \($0.status.rawValue) — \($0.detail)" }
                            .joined(separator: "\n")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    .buttonStyle(AppleButtonStyle())
                }

                Button("Run Diagnostics") {
                    model.runDiagnostics()
                }
                .buttonStyle(AppleButtonStyle(role: .primary))
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

            if let diagnosticsError = model.diagnosticsError {
                SettingsRowDivider()
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "xmark.octagon.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppleSettingsColor.statusRed)
                        .padding(.top, 1)
                    Text(diagnosticsError)
                        .font(AppleSettingsFont.caption)
                        .foregroundStyle(AppleSettingsColor.statusRed)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
            }

            if let doctor = model.diagnostics {
                ForEach(Array(doctor.checks.enumerated()), id: \.offset) { _, check in
                    SettingsRowDivider()
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: Self.statusIcon(check.status))
                            .foregroundStyle(Self.statusColor(check.status))
                            .font(.system(size: 12.5))
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.id)
                                .font(AppleSettingsFont.monoMedium)
                                .foregroundStyle(AppleSettingsColor.labelPrimary)
                            Text("\(check.status.rawValue) — \(check.detail)")
                                .font(AppleSettingsFont.caption)
                                .foregroundStyle(AppleSettingsColor.labelSecondary)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, 9)
                }
            }
        }

        SettingsGroup(title: "Desktop Widget") {
            HStack(spacing: 12) {
                Text("Widget App Group")
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Circle()
                        .fill(appGroupReady ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                        .frame(width: 7, height: 7)
                    Text(appGroupReady ? "Ready" : "Check")
                        .font(AppleSettingsFont.captionMedium)
                        .foregroundStyle(appGroupReady ? AppleSettingsColor.statusGreen : AppleSettingsColor.statusOrange)
                }
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Group ID")
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                Spacer(minLength: 8)
                Text(model.appGroupIdentifier)
                    .font(AppleSettingsFont.monoMedium)
                    .foregroundStyle(AppleSettingsColor.labelSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            VStack(alignment: .leading, spacing: 3) {
                Text("Container")
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                Text(model.appGroupDetail)
                    .font(AppleSettingsFont.mono)
                    .foregroundStyle(AppleSettingsColor.labelSecondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
        }
    }

    private static func statusIcon(_ status: CheckStatus) -> String {
        switch status {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private static func statusColor(_ status: CheckStatus) -> Color {
        switch status {
        case .ok: return AppleSettingsColor.statusGreen
        case .warn: return AppleSettingsColor.statusOrange
        case .error: return AppleSettingsColor.statusRed
        }
    }
}

// MARK: - Reusable Apple System Settings Building Blocks

private struct SidebarCategoryBadge: View {
    let pane: SettingsPane

    private var gradient: LinearGradient {
        switch pane {
        case .general:
            return LinearGradient(colors: [Color(hex: 0x98989D), Color(hex: 0x6E6E73)], startPoint: .top, endPoint: .bottom)
        case .sync:
            return LinearGradient(colors: [Color(hex: 0x5AC8FA), Color(hex: 0x007AFF)], startPoint: .top, endPoint: .bottom)
        case .quotas:
            return LinearGradient(colors: [Color(hex: 0xFFB340), Color(hex: 0xFF6B00)], startPoint: .top, endPoint: .bottom)
        case .diagnostics:
            return LinearGradient(colors: [Color(hex: 0x4CD964), Color(hex: 0x248A3D)], startPoint: .top, endPoint: .bottom)
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(gradient)
                .overlay(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                )
            Image(systemName: pane.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

private struct SettingsGroup<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(AppleSettingsFont.sectionHeader)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                    .padding(.leading, 4)
            }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppleSettingsMetrics.groupCornerRadius, style: .continuous)
                    .fill(AppleSettingsColor.groupBg)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppleSettingsMetrics.groupCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppleSettingsMetrics.groupCornerRadius, style: .continuous)
                    .strokeBorder(AppleSettingsColor.groupBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )

            if let footer {
                Text(footer)
                    .font(AppleSettingsFont.caption)
                    .foregroundStyle(AppleSettingsColor.labelSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SettingsRow<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppleSettingsFont.rowTitle)
                    .foregroundStyle(AppleSettingsColor.labelPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(AppleSettingsFont.caption)
                        .foregroundStyle(AppleSettingsColor.labelSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 10)
            accessory()
        }
        .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, AppleSettingsMetrics.rowVerticalPadding)
    }
}

private struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(AppleSettingsColor.rowSeparator)
            .frame(height: 1)
            .padding(.leading, AppleSettingsMetrics.rowHorizontalPadding)
    }
}

private struct SettingsLabeledInputRow<Content: View>: View {
    let label: String
    let isFocused: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(AppleSettingsFont.rowTitle)
                .foregroundStyle(AppleSettingsColor.labelPrimary)
                .frame(width: 104, alignment: .leading)

            content()
                .padding(.horizontal, 9)
                .frame(height: 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(AppleSettingsColor.inputBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    isFocused ? AppleSettingsColor.accentBlue : AppleSettingsColor.inputBorder,
                                    lineWidth: isFocused ? 1.5 : 1
                                )
                        )
                )
        }
        .padding(.horizontal, AppleSettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, 8)
    }
}

/// Custom SwiftUI switch so offscreen non-key windows render active colors consistently.
private struct AppleSwitch: View {
    @Binding var isOn: Bool
    let accessibilityLabel: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? AppleSettingsColor.switchOnTrack : AppleSettingsColor.switchOffTrack)
                    .frame(width: 34, height: 20)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.18), radius: 1.5, x: 0, y: 0.75)
                    .frame(width: 16, height: 16)
                    .padding(2)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isOn)
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

private struct AppleSegmentItem<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

/// Custom SwiftUI segmented control matching macOS System Settings without inactive non-key graying.
private struct AppleSegmentedControl<Value: Hashable>: View {
    let items: [AppleSegmentItem<Value>]
    @Binding var selection: Value
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isActive = selection == item.value
                Button {
                    selection = item.value
                } label: {
                    Text(item.label)
                        .font(AppleSettingsFont.captionMedium)
                        .foregroundStyle(isActive ? AppleSettingsColor.labelPrimary : AppleSettingsColor.labelSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background {
                            if isActive {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(AppleSettingsColor.segmentedActive)
                                    .shadow(color: Color.black.opacity(0.12), radius: 1, x: 0, y: 0.5)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(AppleSettingsColor.segmentedTrack)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(AppleSettingsColor.segmentedBorder, lineWidth: 0.75)
                )
        )
        .opacity(isEnabled ? 1.0 : 0.48)
    }
}

/// Custom SwiftUI push button matching macOS System Settings in both key and offscreen windows.
private struct AppleButtonStyle: ButtonStyle {
    enum Role {
        case standard
        case primary
        case destructive
    }

    var role: Role = .standard
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color = {
            switch role {
            case .standard: return AppleSettingsColor.labelPrimary
            case .primary: return AppleSettingsColor.badgeTextOnBlue
            case .destructive: return AppleSettingsColor.statusRed
            }
        }()

        let bg: Color = {
            switch role {
            case .standard:
                return configuration.isPressed ? AppleSettingsColor.controlPressedBg : AppleSettingsColor.controlBg
            case .primary:
                return AppleSettingsColor.accentBlueFill.opacity(configuration.isPressed ? 0.85 : 1.0)
            case .destructive:
                return configuration.isPressed ? AppleSettingsColor.controlPressedBg : AppleSettingsColor.controlBg
            }
        }()

        let border: Color = {
            switch role {
            case .standard, .destructive: return AppleSettingsColor.controlBorder
            case .primary: return AppleSettingsColor.accentBlueFill
            }
        }()

        configuration.label
            .font(AppleSettingsFont.button)
            .foregroundStyle(fg)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 11)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(border, lineWidth: 0.75)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

// MARK: - Window Configuration

private final class SettingsWindowBox {
    weak var window: NSWindow?
}
