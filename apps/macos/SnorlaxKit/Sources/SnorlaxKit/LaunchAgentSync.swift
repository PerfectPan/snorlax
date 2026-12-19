import CryptoKit
import Foundation

/// Mirrors `SMAppService.Status` without importing `ServiceManagement` in `SnorlaxKit`,
/// keeping the registration refresh rules unit-testable without touching the host's BTM database.
public enum LaunchAgentStatus: Equatable, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
    case other
}

/// Identifies the exact app bundle, embedded plist content, and build version that owns
/// an `SMAppService` LaunchAgent registration. Any change across these three fields means
/// `smd` / `launchd` may still hold a stale plist or bundle URL until re-registered.
public struct LaunchAgentFingerprint: Equatable, Codable, Sendable {
    public let bundlePath: String
    public let plistDigest: String
    public let bundleVersion: String

    public init(bundlePath: String, plistDigest: String, bundleVersion: String) {
        self.bundlePath = bundlePath
        self.plistDigest = plistDigest
        self.bundleVersion = bundleVersion
    }
}

public protocol LaunchAgentService {
    var status: LaunchAgentStatus { get }
    func register() throws
    func unregister() throws
}

public protocol LaunchAgentFingerprintStore {
    func load() -> LaunchAgentFingerprint?
    func save(_ fingerprint: LaunchAgentFingerprint)
    func clear()
}

public final class UserDefaultsLaunchAgentFingerprintStore: LaunchAgentFingerprintStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "io.github.perfectpan.snorlax.launchAgentFingerprint") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> LaunchAgentFingerprint? {
        guard let data = defaults.data(forKey: key) else {
            return nil
        }
        return try? JSONDecoder().decode(LaunchAgentFingerprint.self, from: data)
    }

    public func save(_ fingerprint: LaunchAgentFingerprint) {
        if let data = try? JSONEncoder().encode(fingerprint) {
            defaults.set(data, forKey: key)
        }
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}

public enum LaunchAgentSyncResult: Equatable, Sendable {
    case upToDate
    case refreshed(previous: LaunchAgentFingerprint?, current: LaunchAgentFingerprint)
    case skipped(LaunchAgentStatus)
    case missingPlist
    case failed(String)
}

/// Keeps an already-enabled `SMAppService` LaunchAgent aligned with the running app bundle.
/// Launch never enables the login item on its own: when status is not `.enabled`, nothing is
/// registered. When status is `.enabled` and the bundle path, plist content, or build version
/// changed since the last registration, it unregisters and re-registers once so `smd` reloads
/// the updated `Contents/Library/LaunchAgents/<plistName>` from the running bundle.
public enum LaunchAgentSync {
    public static func fingerprint(
        bundleURL: URL,
        bundleVersion: String,
        plistName: String
    ) -> LaunchAgentFingerprint? {
        let resolvedBundle = bundleURL.resolvingSymlinksInPath()
        let plistURL = resolvedBundle
            .appendingPathComponent("Contents/Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent(plistName)
        guard let data = try? Data(contentsOf: plistURL) else {
            return nil
        }
        let digest = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
        return LaunchAgentFingerprint(
            bundlePath: resolvedBundle.path,
            plistDigest: digest,
            bundleVersion: bundleVersion
        )
    }

    public static func fingerprint(bundle: Bundle = .main, plistName: String) -> LaunchAgentFingerprint? {
        let version = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
        return fingerprint(bundleURL: bundle.bundleURL, bundleVersion: version, plistName: plistName)
    }

    @discardableResult
    public static func syncIfNeeded(
        service: LaunchAgentService,
        store: LaunchAgentFingerprintStore,
        current: LaunchAgentFingerprint?
    ) -> LaunchAgentSyncResult {
        let status = service.status
        guard status == .enabled else {
            if status == .notRegistered, store.load() != nil {
                store.clear()
            }
            return .skipped(status)
        }
        guard let current else {
            return .missingPlist
        }
        let previous = store.load()
        if previous == current {
            return .upToDate
        }
        do {
            try service.unregister()
        } catch {
            return .failed(describe(error))
        }
        do {
            try service.register()
        } catch {
            // The old registration was removed and the replacement failed, so drop the stale record.
            store.clear()
            return .failed(describe(error))
        }
        store.save(current)
        return .refreshed(previous: previous, current: current)
    }

    public static func setEnabled(
        _ on: Bool,
        service: LaunchAgentService,
        store: LaunchAgentFingerprintStore,
        current: LaunchAgentFingerprint?
    ) throws {
        if on {
            try service.register()
            if let current {
                store.save(current)
            }
        } else {
            try service.unregister()
            store.clear()
        }
    }

    private static func describe(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let text = localized.errorDescription, !text.isEmpty {
            return text
        }
        return error.localizedDescription
    }
}
