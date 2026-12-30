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

private enum SettingsMetrics {
    static let sidebarWidth: CGFloat = 196
    static let outerPadding: CGFloat = 10
    static let headerHeight: CGFloat = 48
    static let detailHorizontalPadding: CGFloat = 14
    static let detailMaxWidth: CGFloat = 640
    static let rowHorizontalPadding: CGFloat = 14
    static let rowVerticalPadding: CGFloat = 10
}

// MARK: - Standalone Liquid Glass Settings Window

/// Standalone Settings window matching macOS System Settings navigation while sharing
/// Snorlax's Liquid Glass surfaces, capsules, typography, and adaptive theme with Console.
struct SettingsView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel
    @ObservedObject private var quotas: QuotaSettingsModel
    @ObservedObject private var pairing: PairingModel
    var isOffscreenRender: Bool = false
    @State private var windowBox = SettingsWindowBox()
    @Environment(\.colorScheme) private var colorScheme

    init(model: MenuModel, isOffscreenRender: Bool = false) {
        self.model = model
        self.isOffscreenRender = isOffscreenRender
        _loginItem = ObservedObject(wrappedValue: model.loginItem)
        _quotas = ObservedObject(wrappedValue: model.quotaSettings)
        _pairing = ObservedObject(wrappedValue: model.pairing)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebarColumn
                .frame(width: SettingsMetrics.sidebarWidth + SettingsMetrics.outerPadding)
                .frame(maxHeight: .infinity)

            detailColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
        .modifier(LivePreferredColorSchemeModifier(enabled: !isOffscreenRender, colorScheme: model.resolvedColorScheme))
        .background(
            HiddenTitlebarWindowConfigurator(
                toolbarIdentifier: NSToolbar.Identifier("snorlax-settings"),
                backgroundColor: FieldMeterNSColor.chassisBg,
                colorScheme: model.resolvedColorScheme,
                applyAppearance: !isOffscreenRender,
                onWindowChange: { window in
                    if windowBox.window !== window {
                        windowBox.window = window
                    }
                }
            )
        )
        .background {
            if !isOffscreenRender {
                ZStack {
                    WindowBackdropView(material: .underWindowBackground)
                    FieldMeterColor.chassisBg.opacity(0.76)
                }
                .ignoresSafeArea()
            } else {
                FieldMeterColor.chassisBg
                    .ignoresSafeArea()
            }
        }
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

    // MARK: - Left Floating Liquid Glass Sidebar

    private var sidebarColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clearance for traffic lights inside the hidden-titlebar window.
            Color.clear
                .frame(height: SettingsMetrics.headerHeight)
                .frame(maxWidth: .infinity)
                .background(WindowDragHandle())

            floatingSidebarCard
                .frame(width: SettingsMetrics.sidebarWidth)
                .frame(maxHeight: .infinity)
                .padding(.leading, SettingsMetrics.outerPadding)
                .padding(.bottom, SettingsMetrics.outerPadding)
        }
    }

    @ViewBuilder
    private var floatingSidebarCard: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let cardContent = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                FieldMeterKeycapBadge.brand(size: 18)
                Text("Snorlax Settings")
                    .font(FieldMeterFont.stampBold)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)

            DashedRule()
                .padding(.horizontal, 6)
                .padding(.bottom, 2)

            ForEach(SettingsPane.allCases) { pane in
                sidebarRow(pane)
            }

            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(shape)
        .background(
            shape
                .fill(FieldMeterGradient.plate(for: colorScheme))
                .opacity(isOffscreenRender ? 1.0 : 0.68)
                .shadow(
                    color: colorScheme == .dark ? .black.opacity(0.30) : Color(hex: 0x0F172A, opacity: 0.05),
                    radius: 6,
                    x: 0,
                    y: 2
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(FieldMeterGradient.specularRim(for: colorScheme), lineWidth: 1)
                .padding(1)
                .allowsHitTesting(false)
        )
        .overlay(
            shape
                .strokeBorder(FieldMeterColor.plateBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            cardContent.glassEffect(.regular, in: shape)
        } else {
            cardContent
        }
        #else
        cardContent
        #endif
    }

    private func sidebarRow(_ pane: SettingsPane) -> some View {
        let isSelected = model.settingsPane == pane
        let rowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            model.settingsPane = pane
        } label: {
            HStack(spacing: 9) {
                FieldMeterKeycapBadge.forSettingsPane(pane, size: 22)
                Text(pane.title)
                    .font(FieldMeterFont.display(13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? FieldMeterColor.inkPrimary : FieldMeterColor.inkSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isSelected {
                    FieldMeterLED(color: FieldMeterColor.accentSignal, size: 5.5, glowing: false)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    rowShape
                        .fill(FieldMeterGradient.activePill(for: colorScheme))
                        .overlay(
                            rowShape
                                .strokeBorder(FieldMeterGradient.glassRim(for: colorScheme), lineWidth: 0.75)
                                .allowsHitTesting(false)
                        )
                        .shadow(
                            color: colorScheme == .dark ? .black.opacity(0.32) : Color(hex: 0x0F172A, opacity: 0.08),
                            radius: 3,
                            x: 0,
                            y: 1
                        )
                }
            }
            .contentShape(rowShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Right Detail Column

    private var detailColumn: some View {
        VStack(spacing: 0) {
            GlassGroupContainer(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        FieldMeterKeycapBadge.forSettingsPane(model.settingsPane, size: 20)
                        Text(model.settingsPane.title)
                            .font(FieldMeterFont.brand)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 11)
                    .frame(height: 28)
                    .liquidGlassCapsule(prominent: false, interactive: false)

                    Spacer(minLength: 8)

                    contextStatusCapsule
                }
                .frame(maxWidth: SettingsMetrics.detailMaxWidth)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, SettingsMetrics.detailHorizontalPadding)
            .frame(height: SettingsMetrics.headerHeight)
            .background(WindowDragHandle())

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.settingsPane {
                    case .general:
                        GeneralSettingsPane(model: model, loginItem: loginItem)
                    case .sync:
                        SyncSettingsPane(pairing: pairing)
                    case .quotas:
                        QuotasSettingsPane(
                            quotas: quotas,
                            deviceNameError: model.deviceNameError
                        )
                    case .diagnostics:
                        DiagnosticsSettingsPane(model: model)
                    }
                }
                .frame(maxWidth: SettingsMetrics.detailMaxWidth, alignment: .leading)
                .padding(.horizontal, SettingsMetrics.detailHorizontalPadding)
                .padding(.top, 2)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    private var contextStatusInfo: (text: String, color: Color, textColor: Color) {
        switch model.settingsPane {
        case .general:
            if let version = model.collectorVersion, !version.isEmpty {
                return ("v\(version)", FieldMeterColor.signalGood, FieldMeterColor.signalGood)
            }
            if model.deviceNameError == nil {
                return ("Checking…", FieldMeterColor.inkMuted.opacity(0.65), FieldMeterColor.inkMuted)
            }
            return ("Collector unavailable", FieldMeterColor.accentSignal, FieldMeterColor.accentCost)
        case .sync:
            return pairing.paired
                ? ("Paired", FieldMeterColor.signalGood, FieldMeterColor.signalGood)
                : ("Unpaired", FieldMeterColor.inkMuted.opacity(0.65), FieldMeterColor.inkMuted)
        case .quotas:
            if quotas.loaded {
                let count = quotas.targets.filter { $0.kind == .api }.count
                return ("\(count) API slot\(count == 1 ? "" : "s")", FieldMeterColor.signalGood, FieldMeterColor.inkSecondary)
            }
            if quotas.loading {
                return ("Loading…", FieldMeterColor.inkMuted.opacity(0.65), FieldMeterColor.inkMuted)
            }
            return ("Unavailable", FieldMeterColor.accentSignal, FieldMeterColor.accentCost)
        case .diagnostics:
            if let doctor = model.diagnostics {
                return doctor.healthy
                    ? ("Healthy", FieldMeterColor.signalGood, FieldMeterColor.signalGood)
                    : ("Problems found", FieldMeterColor.accentSignal, FieldMeterColor.accentCost)
            }
            let ready = model.appGroupDetail.hasPrefix("/")
            return ready
                ? ("Widget Ready", FieldMeterColor.signalGood, FieldMeterColor.signalGood)
                : ("Widget Check", FieldMeterColor.accentSignal, FieldMeterColor.accentCost)
        }
    }

    private var contextStatusCapsule: some View {
        let info = contextStatusInfo
        return HStack(spacing: 5) {
            FieldMeterLED(color: info.color, size: 6, glowing: false)
            Text(info.text)
                .font(FieldMeterFont.stampBold)
                .foregroundStyle(info.textColor)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .liquidGlassCapsule(prominent: false, interactive: false)
    }
}

// MARK: - Pane 1: General

private struct GeneralSettingsPane: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var loginItem: LoginItemModel

    var body: some View {
        LiquidGlassSettingsGroup {
            AppearancePickerRow(
                selection: Binding(
                    get: { model.appearance },
                    set: { model.setAppearance($0) }
                )
            )
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, 13)
        }

        LiquidGlassSettingsGroup(
            title: "Startup",
            footer: "Snorlax registers this login item; snorlax install and snorlax uninstall refuse while it is registered."
        ) {
            SettingsRow(
                title: "Open at Login",
                subtitle: "Runs the bundled refresh agent automatically in the background."
            ) {
                LiquidGlassSwitch(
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
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Background Item")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        HStack(spacing: 6) {
                            FieldMeterLED(
                                color: loginItem.enabled ? FieldMeterColor.signalGood : FieldMeterColor.inkMuted.opacity(0.6),
                                size: 6,
                                glowing: false
                            )
                            Text(loginItem.statusText)
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Open Login Items…") {
                        loginItem.openSettings()
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, expands: false))
                }

                if let errorText = loginItem.errorText {
                    Text(errorText)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)
        }

        LiquidGlassSettingsGroup(
            title: "Device & Time Zone",
            footer: "\(model.deviceNameNote)\n\(model.timeZoneHelp)"
        ) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text("Device Name")
                        .font(FieldMeterFont.display(13, weight: .medium))
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                    Spacer(minLength: 8)
                    Text(model.deviceName)
                        .font(FieldMeterFont.display(13, weight: .regular))
                        .foregroundStyle(FieldMeterColor.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                if let deviceNameError = model.deviceNameError {
                    Text(deviceNameError)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            HStack(spacing: 12) {
                Text("Bundled Collector")
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                Spacer(minLength: 8)
                Text(collectorVersionText)
                    .font(FieldMeterFont.codeRow)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)
        }
    }

    private var collectorVersionText: String {
        if let version = model.collectorVersion, !version.isEmpty {
            return "v\(version)"
        }
        return "Unavailable"
    }
}

/// Visual thumbnail selector depicting Snorlax's own Liquid Glass windows in Light, Dark, and Auto.
private struct AppearancePickerRow: View {
    @Binding var selection: AppAppearance

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Appearance")
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                Text("Applies to Popover, Console, and Settings.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
            }
            Spacer(minLength: 10)
            HStack(spacing: 12) {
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

private struct AppearanceOptionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct AppearanceThumbnailOption: View {
    let appearance: AppAppearance
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                thumbnailPreview
                    .frame(width: 70, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isSelected ? FieldMeterColor.accentSignal : FieldMeterColor.plateBorder,
                                lineWidth: isSelected ? 2 : 1
                            )
                    )
                    .padding(2.5)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                            .strokeBorder(
                                isSelected ? FieldMeterColor.accentSignal.opacity(0.24) : Color.clear,
                                lineWidth: 2.5
                            )
                    )

                Text(appearance.title)
                    .font(isSelected ? FieldMeterFont.stampBold : FieldMeterFont.stamp)
                    .foregroundStyle(isSelected ? FieldMeterColor.inkPrimary : FieldMeterColor.inkMuted)
                    .lineLimit(1)
            }
        }
        .buttonStyle(AppearanceOptionButtonStyle())
        .accessibilityLabel("\(appearance.title) appearance")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var thumbnailPreview: some View {
        switch appearance {
        case .light:
            miniSnorlaxWindow(isDark: false)
        case .dark:
            miniSnorlaxWindow(isDark: true)
        case .auto:
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    miniSnorlaxWindow(isDark: true)
                        .frame(width: geo.size.width, height: geo.size.height)
                    miniSnorlaxWindow(isDark: false)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().frame(width: geo.size.width / 2)
                                Spacer(minLength: 0)
                            }
                        )
                    Rectangle()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 1, height: geo.size.height)
                        .offset(x: geo.size.width / 2 - 0.5)
                }
            }
        }
    }

    private func miniSnorlaxWindow(isDark: Bool) -> some View {
        let chassis = isDark ? Color(hex: 0x13151B) : Color(hex: 0xEEF1F6)
        let plateTop = isDark ? Color(hex: 0x242936) : Color(hex: 0xFFFFFF)
        let plateBottom = isDark ? Color(hex: 0x1B1F29) : Color(hex: 0xF5F7FB)
        let plateBorder = isDark ? Color.white.opacity(0.14) : Color(hex: 0xCBD5E1)
        let green = isDark ? Color(hex: 0x30D158) : Color(hex: 0x16A34A)
        let orange = isDark ? Color(hex: 0xFF692E) : Color(hex: 0xEA580C)
        let ink = isDark ? Color.white.opacity(0.28) : Color(hex: 0x334155).opacity(0.26)

        return ZStack {
            chassis

            VStack(spacing: 4) {
                // Mini floating glass header pills
                HStack(spacing: 3) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 3.5, height: 3.5)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 3.5, height: 3.5)
                    Capsule()
                        .fill(plateTop.opacity(isDark ? 0.85 : 0.95))
                        .frame(width: 18, height: 4.5)
                        .overlay(Capsule().strokeBorder(plateBorder, lineWidth: 0.4))
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(orange.opacity(0.85))
                        .frame(width: 9, height: 4.5)
                }

                // Mini telemetry plates with emerald / vermilion meter bars
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule().fill(ink).frame(width: 18, height: 2.5)
                        HStack(alignment: .bottom, spacing: 2) {
                            RoundedRectangle(cornerRadius: 0.8).fill(green).frame(width: 4, height: 10)
                            RoundedRectangle(cornerRadius: 0.8).fill(green).frame(width: 4, height: 14)
                            RoundedRectangle(cornerRadius: 0.8).fill(orange).frame(width: 4, height: 17)
                            RoundedRectangle(cornerRadius: 0.8).fill(green.opacity(0.75)).frame(width: 4, height: 8)
                        }
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(LinearGradient(colors: [plateTop, plateBottom], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(plateBorder, lineWidth: 0.5))
                    )

                    VStack(alignment: .leading, spacing: 3.5) {
                        Capsule().fill(green).frame(width: 14, height: 3)
                        Capsule().fill(ink).frame(width: 16, height: 2.2)
                        Capsule().fill(ink).frame(width: 12, height: 2.2)
                        Spacer(minLength: 0)
                        Capsule().fill(orange).frame(width: 15, height: 2.5)
                    }
                    .padding(4)
                    .frame(width: 24)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(LinearGradient(colors: [plateTop, plateBottom], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(plateBorder, lineWidth: 0.5))
                    )
                }
            }
            .padding(5)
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
                LiquidGlassSettingsGroup(title: "Sync Status") {
                    HStack(spacing: 12) {
                        Text("Status")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            FieldMeterLED(color: FieldMeterColor.signalGood, size: 6.5, glowing: false)
                            Text("Paired")
                                .font(FieldMeterFont.display(13, weight: .semibold))
                                .foregroundStyle(FieldMeterColor.signalGood)
                        }
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)

                    SettingsRowDivider()

                    HStack(spacing: 12) {
                        Text("Sync State")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer(minLength: 8)
                        Text(pairing.syncStateText)
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)

                    SettingsRowDivider()

                    HStack(spacing: 12) {
                        Text("Last Sync")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer(minLength: 8)
                        Text(pairing.lastSyncText)
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkSecondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)
                }

                LiquidGlassSettingsGroup {
                    GlassGroupContainer(spacing: 8) {
                        HStack(spacing: 12) {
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
                            Button("Unpair…", role: .destructive) {
                                confirmingUnpair = true
                            }
                            .buttonStyle(FieldMeterCapButtonStyle(destructive: true, horizontalPadding: 12, verticalPadding: 5.5, expands: false))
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
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)
                }
            } else {
                LiquidGlassSettingsGroup(
                    title: "Pair with Worker",
                    footer: "The admin token is used only for this pairing and is never saved. Leaving Cloud Sync, closing Settings, finishing pairing, or unpairing clears it from memory."
                ) {
                    SettingsLabeledInputRow(label: "Backend URL", isFocused: focusedField == .backendURL) {
                        TextField("Backend URL", text: $pairing.backendURL, prompt: Text("https://snorlax.example.com"))
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .backendURL)
                    }

                    SettingsRowDivider()

                    SettingsLabeledInputRow(label: "Device Name", isFocused: focusedField == .deviceName) {
                        TextField("Device Name", text: $pairing.deviceName, prompt: Text("my-mac"))
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .deviceName)
                    }

                    SettingsRowDivider()

                    SettingsLabeledInputRow(label: "Admin Token", isFocused: focusedField == .adminToken) {
                        SecureField("Admin Token", text: $pairing.adminToken, prompt: Text("Paste admin token"))
                            .font(FieldMeterFont.codeRow)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                            .textFieldStyle(.plain)
                            .disabled(pairing.running)
                            .focused($focusedField, equals: .adminToken)
                    }

                    SettingsRowDivider()

                    GlassGroupContainer(spacing: 8) {
                        HStack(spacing: 10) {
                            if pairing.running {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Pairing can take a couple of minutes: the first sync uploads local history.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(FieldMeterColor.inkMuted)
                            } else if let notice = pairing.notice {
                                Text(notice)
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkSecondary)
                                    .textSelection(.enabled)
                            } else {
                                Text("Status: Unpaired")
                                    .font(FieldMeterFont.stamp)
                                    .foregroundStyle(FieldMeterColor.inkMuted)
                            }

                            Spacer(minLength: 8)

                            Button("Pair") {
                                Task { await pairing.pair() }
                            }
                            .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 14, verticalPadding: 5.5, expands: false))
                            .disabled(!pairing.canPair)
                        }
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)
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
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .padding(.top, 1)
                    Text(loadError == deviceNameError ? "Unavailable until the bundled collector is reachable." : loadError)
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, 9)
                .fieldMeterPlate(background: FieldMeterColor.peakBandWash)
            }

            LiquidGlassSettingsGroup(title: "CLI Sources") {
                cliRow(provider: .codex, title: "Codex CLI")
                SettingsRowDivider()
                cliRow(provider: .agy, title: "Antigravity CLI")
            }
            .disabled(controlsDisabled)

            LiquidGlassSettingsGroup(title: "API Accounts") {
                if apiTargets.isEmpty {
                    HStack {
                        Text(quotas.loading ? "Loading quota accounts…" : "No API keys configured")
                            .font(FieldMeterFont.display(13, weight: .regular))
                            .foregroundStyle(FieldMeterColor.inkMuted)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)
                } else {
                    ForEach(Array(apiTargets.enumerated()), id: \.offset) { index, target in
                        let slot = target.slot ?? "default"
                        let regionText = target.region.map { " (\($0.rawValue))" } ?? ""
                        let labelText = target.label.map { " · \($0)" } ?? ""
                        let fullTitle = "\(QuotaDialBuilder.providerDisplayName(target.provider)) · \(slot)\(regionText)\(labelText)"

                        HStack(spacing: 10) {
                            FieldMeterKeycapBadge.forProvider(target.provider, size: 20)
                            Text(fullTitle)
                                .font(FieldMeterFont.display(12.5, weight: .medium))
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(fullTitle)
                            Spacer(minLength: 6)
                            HStack(spacing: 5) {
                                FieldMeterLED(
                                    color: target.hasKey ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                                    size: 6,
                                    glowing: false
                                )
                                Text(target.hasKey ? "Key stored" : "Key missing")
                                    .font(FieldMeterFont.stampBold)
                                    .foregroundStyle(target.hasKey ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            Button("Remove…", role: .destructive) {
                                pendingRemoval = (provider: target.provider, slot: slot, fullTitle: fullTitle)
                            }
                            .buttonStyle(FieldMeterCapButtonStyle(destructive: true, horizontalPadding: 11, verticalPadding: 4.5, expands: false))
                            .accessibilityLabel("Remove \(fullTitle)")
                            .disabled(controlsDisabled)
                        }
                        .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                        .padding(.vertical, SettingsMetrics.rowVerticalPadding)

                        if index < apiTargets.count - 1 {
                            SettingsRowDivider()
                        }
                    }
                }
            }

            LiquidGlassSettingsGroup(
                title: "Add or Update API Key",
                footer: "API keys are sent over stdin to the OS keychain and cleared immediately from memory when saved, on failure, when leaving Quotas, or when Settings closes."
            ) {
                HStack(spacing: 12) {
                    Text("Provider")
                        .font(FieldMeterFont.display(13, weight: .medium))
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                    Spacer(minLength: 8)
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
                .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, SettingsMetrics.rowVerticalPadding)
                .disabled(controlsDisabled)

                if quotas.selectedProvider == .zhipu {
                    SettingsRowDivider()
                    HStack(spacing: 12) {
                        Text("Region")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer(minLength: 8)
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
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, SettingsMetrics.rowVerticalPadding)
                    .disabled(controlsDisabled)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "Slot", isFocused: focusedField == .slot) {
                    TextField("Slot", text: $quotas.slotDraft, prompt: Text("default"))
                        .font(FieldMeterFont.codeRow)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .slot)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "Label", isFocused: focusedField == .label) {
                    TextField("Label", text: $quotas.labelDraft, prompt: Text("Optional (Personal / Work)"))
                        .font(FieldMeterFont.tableRow)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .label)
                }

                SettingsRowDivider()

                SettingsLabeledInputRow(label: "API Key", isFocused: focusedField == .apiKey) {
                    SecureField("API Key", text: $quotas.apiKeyDraft, prompt: Text("Paste API key"))
                        .font(FieldMeterFont.codeRow)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .textFieldStyle(.plain)
                        .disabled(controlsDisabled)
                        .focused($focusedField, equals: .apiKey)
                }

                SettingsRowDivider()

                GlassGroupContainer(spacing: 8) {
                    HStack(spacing: 10) {
                        if let notice = quotas.notice {
                            Text(notice)
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkSecondary)
                                .textSelection(.enabled)
                        } else if quotas.loading {
                            ProgressView().controlSize(.mini)
                            Text("Loading quota configuration…")
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                        } else {
                            Text("\(apiTargets.count) API slot\(apiTargets.count == 1 ? "" : "s") configured")
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        Button("Save Key") {
                            Task { await quotas.saveApiAccount() }
                        }
                        .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 14, verticalPadding: 5.5, expands: false))
                        .disabled(!quotas.canSaveApiKey)
                    }
                }
                .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, SettingsMetrics.rowVerticalPadding)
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
            FieldMeterKeycapBadge.forProvider(provider, size: 22)
            Text(title)
                .font(FieldMeterFont.display(13, weight: .medium))
                .foregroundStyle(FieldMeterColor.inkPrimary)
            Spacer(minLength: 8)
            LiquidGlassSwitch(isOn: cliBinding(provider), accessibilityLabel: title)
        }
        .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, SettingsMetrics.rowVerticalPadding)
    }
}

// MARK: - Pane 4: Diagnostics

private struct DiagnosticsSettingsPane: View {
    @ObservedObject var model: MenuModel

    private var appGroupReady: Bool {
        model.appGroupDetail.hasPrefix("/")
    }

    var body: some View {
        LiquidGlassSettingsGroup(title: "Collector Health") {
            GlassGroupContainer(spacing: 8) {
                HStack(spacing: 10) {
                    if let doctor = model.diagnostics {
                        FieldMeterLED(
                            color: doctor.healthy ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                            size: 7,
                            glowing: false
                        )
                        Text(doctor.healthy ? "Healthy" : "Problems Found")
                            .font(FieldMeterFont.display(13, weight: .semibold))
                            .foregroundStyle(doctor.healthy ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                    } else {
                        Text("Collector Doctor")
                            .font(FieldMeterFont.display(13, weight: .medium))
                            .foregroundStyle(FieldMeterColor.inkPrimary)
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
                        .buttonStyle(FieldMeterCapButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, expands: false))
                    }

                    Button("Run Diagnostics") {
                        model.runDiagnostics()
                    }
                    .buttonStyle(FieldMeterCapButtonStyle(primary: true, horizontalPadding: 14, verticalPadding: 5.5, expands: false))
                }
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)

            if let diagnosticsError = model.diagnosticsError {
                SettingsRowDivider()
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "xmark.octagon.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .padding(.top, 1)
                    Text(diagnosticsError)
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.accentCost)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                .padding(.vertical, SettingsMetrics.rowVerticalPadding)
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
                                .font(FieldMeterFont.codeRow)
                                .foregroundStyle(FieldMeterColor.inkPrimary)
                            Text("\(check.status.rawValue) — \(check.detail)")
                                .font(FieldMeterFont.stamp)
                                .foregroundStyle(FieldMeterColor.inkMuted)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
                    .padding(.vertical, 9)
                }
            }
        }

        LiquidGlassSettingsGroup(title: "Desktop Widget") {
            HStack(spacing: 12) {
                Text("Widget App Group")
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    FieldMeterLED(
                        color: appGroupReady ? FieldMeterColor.signalGood : FieldMeterColor.accentSignal,
                        size: 6.5,
                        glowing: false
                    )
                    Text(appGroupReady ? "Ready" : "Check")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(appGroupReady ? FieldMeterColor.signalGood : FieldMeterColor.accentCost)
                }
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Group ID")
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                Text(model.appGroupIdentifier)
                    .font(FieldMeterFont.codeRow)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(model.appGroupIdentifier)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)

            SettingsRowDivider()

            VStack(alignment: .leading, spacing: 3) {
                Text("Container")
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                Text(model.appGroupDetail)
                    .font(FieldMeterFont.codeRow)
                    .foregroundStyle(FieldMeterColor.inkMuted)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
            .padding(.vertical, SettingsMetrics.rowVerticalPadding)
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
        case .ok: return FieldMeterColor.signalGood
        case .warn: return FieldMeterColor.accentSignal
        case .error: return FieldMeterColor.accentCost
        }
    }
}

// MARK: - Reusable Liquid Glass Settings Components

private struct LiquidGlassSettingsGroup<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(FieldMeterFont.sectionHeader)
                    .foregroundStyle(FieldMeterColor.inkSecondary)
                    .padding(.leading, 4)
            }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fieldMeterPlate()

            if let footer {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FieldMeterColor.inkMuted)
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
                    .font(FieldMeterFont.display(13, weight: .medium))
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FieldMeterColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 10)
            accessory()
        }
        .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, SettingsMetrics.rowVerticalPadding)
    }
}

private struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(FieldMeterColor.plateHairline)
            .frame(height: 1)
            .padding(.leading, SettingsMetrics.rowHorizontalPadding)
    }
}

private struct SettingsLabeledInputRow<Content: View>: View {
    let label: String
    let isFocused: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(FieldMeterFont.display(13, weight: .medium))
                .foregroundStyle(FieldMeterColor.inkPrimary)
                .frame(width: 96, alignment: .leading)

            FieldMeterInputWell(isFocused: isFocused, height: 29, content: content)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, SettingsMetrics.rowHorizontalPadding)
        .padding(.vertical, 8)
    }
}

/// Liquid Glass capsule switch aligned with Snorlax's emerald active tokens and safe in offscreen renders.
private struct LiquidGlassSwitch: View {
    @Binding var isOn: Bool
    let accessibilityLabel: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let offTrack = colorScheme == .dark ? Color(hex: 0x262B38) : Color(hex: 0xD8DEE8)
        let onTrack = LinearGradient(
            colors: colorScheme == .dark
                ? [Color(hex: 0x32D74B), Color(hex: 0x24A83A)]
                : [Color(hex: 0x16A34A), Color(hex: 0x15803D)],
            startPoint: .top,
            endPoint: .bottom
        )
        let switchBody = ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? AnyShapeStyle(onTrack) : AnyShapeStyle(offTrack))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isOn ? Color.black.opacity(0.16) : FieldMeterColor.inputWellBorder,
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                )
                .frame(width: 36, height: 20)

            Circle()
                .fill(Color.white)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.16), radius: 1.5, x: 0, y: 0.75)
                .frame(width: 16, height: 16)
                .padding(2)
        }
        .contentShape(Capsule())

        let button = Button {
            isOn.toggle()
        } label: {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                switchBody.glassEffect(.regular.interactive(isEnabled), in: Capsule())
            } else {
                switchBody
            }
            #else
            switchBody
            #endif
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isOn)
        .opacity(isEnabled ? 1.0 : 0.45)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOn ? "On" : "Off")

        return button
    }
}

// MARK: - Window Configuration

private final class SettingsWindowBox {
    weak var window: NSWindow?
}
