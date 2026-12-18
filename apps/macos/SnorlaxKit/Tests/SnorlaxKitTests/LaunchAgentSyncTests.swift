import XCTest
import SnorlaxKit

final class LaunchAgentSyncTests: XCTestCase {
    private let plistName = "io.github.perfectpan.snorlax.refresh.plist"

    func testDoesNotRegisterWhenNotEnabledAndClearsStaleRecordOnNotRegistered() {
        let current = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "abc", bundleVersion: "10")

        for status in [LaunchAgentStatus.notRegistered, .requiresApproval, .notFound, .other] {
            let service = FakeLaunchAgentService(status: status)
            let store = MemoryFingerprintStore(stored: current)

            let result = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: current)
            XCTAssertEqual(result, .skipped(status))
            XCTAssertEqual(service.calls, [], "launch must never register or unregister when status is \(status)")
            if status == .notRegistered {
                XCTAssertNil(store.load(), "external disable in System Settings should clear the stale fingerprint")
            } else {
                XCTAssertEqual(store.load(), current, "non-disabled status \(status) must keep the stored fingerprint")
            }
        }
    }

    func testSkipsReloadWhenEnabledAndFingerprintMatches() {
        let current = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "abc", bundleVersion: "10")
        let service = FakeLaunchAgentService(status: .enabled)
        let store = MemoryFingerprintStore(stored: current)

        let result = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: current)
        XCTAssertEqual(result, .upToDate)
        XCTAssertEqual(service.calls, [])
        XCTAssertEqual(store.load(), current)
    }

    func testReloadsOnceWhenEnabledWithoutPreviousRecord() {
        let current = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "abc", bundleVersion: "10")
        let service = FakeLaunchAgentService(status: .enabled)
        let store = MemoryFingerprintStore(stored: nil)

        let first = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: current)
        XCTAssertEqual(first, .refreshed(previous: nil, current: current))
        XCTAssertEqual(service.calls, ["unregister", "register"])
        XCTAssertEqual(store.load(), current)

        let second = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: current)
        XCTAssertEqual(second, .upToDate)
        XCTAssertEqual(service.calls, ["unregister", "register"])
    }

    func testReloadsWhenBundlePathPlistDigestOrBundleVersionChanges() {
        let base = LaunchAgentFingerprint(
            bundlePath: "/tmp/DerivedData/Build/Products/Release/Snorlax.app",
            plistDigest: "digest-1",
            bundleVersion: "1"
        )
        let changes: [(String, LaunchAgentFingerprint)] = [
            ("moved bundle", LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "digest-1", bundleVersion: "1")),
            ("updated plist", LaunchAgentFingerprint(bundlePath: base.bundlePath, plistDigest: "digest-2", bundleVersion: "1")),
            ("bumped version", LaunchAgentFingerprint(bundlePath: base.bundlePath, plistDigest: "digest-1", bundleVersion: "120")),
        ]
        for (label, updated) in changes {
            let service = FakeLaunchAgentService(status: .enabled)
            let store = MemoryFingerprintStore(stored: base)

            let result = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: updated)
            XCTAssertEqual(result, .refreshed(previous: base, current: updated), "expected reload on \(label)")
            XCTAssertEqual(service.calls, ["unregister", "register"], "expected unregister then register on \(label)")
            XCTAssertEqual(store.load(), updated)
        }
    }

    func testKeepsPreviousRecordWhenUnregisterFailsAndClearsWhenRegisterFails() {
        let previous = LaunchAgentFingerprint(bundlePath: "/old/Snorlax.app", plistDigest: "d1", bundleVersion: "1")
        let current = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "d2", bundleVersion: "2")

        let unregisterFails = FakeLaunchAgentService(status: .enabled, unregisterError: SampleError("unregister boom"))
        let storeA = MemoryFingerprintStore(stored: previous)
        let resultA = LaunchAgentSync.syncIfNeeded(service: unregisterFails, store: storeA, current: current)
        XCTAssertEqual(resultA, .failed("unregister boom"))
        XCTAssertEqual(unregisterFails.calls, ["unregister"])
        XCTAssertEqual(storeA.load(), previous)

        let registerFails = FakeLaunchAgentService(status: .enabled, registerError: SampleError("register boom"))
        let storeB = MemoryFingerprintStore(stored: previous)
        let resultB = LaunchAgentSync.syncIfNeeded(service: registerFails, store: storeB, current: current)
        XCTAssertEqual(resultB, .failed("register boom"))
        XCTAssertEqual(registerFails.calls, ["unregister", "register"])
        XCTAssertNil(storeB.load())
    }

    func testMissingPlistDoesNotUnregisterEnabledAgent() {
        let service = FakeLaunchAgentService(status: .enabled)
        let store = MemoryFingerprintStore(stored: nil)

        let result = LaunchAgentSync.syncIfNeeded(service: service, store: store, current: nil)
        XCTAssertEqual(result, .missingPlist)
        XCTAssertEqual(service.calls, [])
    }

    func testManualToggleSavesAndClearsFingerprintSoNextLaunchIsUpToDate() throws {
        let current = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "abc", bundleVersion: "10")
        let service = FakeLaunchAgentService(status: .notRegistered)
        let store = MemoryFingerprintStore(stored: nil)

        try LaunchAgentSync.setEnabled(true, service: service, store: store, current: current)
        XCTAssertEqual(service.calls, ["register"])
        XCTAssertEqual(store.load(), current)

        service.status = .enabled
        XCTAssertEqual(LaunchAgentSync.syncIfNeeded(service: service, store: store, current: current), .upToDate)
        XCTAssertEqual(service.calls, ["register"])

        try LaunchAgentSync.setEnabled(false, service: service, store: store, current: current)
        XCTAssertEqual(service.calls, ["register", "unregister"])
        XCTAssertNil(store.load())
    }

    func testFingerprintHashesEmbeddedPlistResolvesSymlinksAndDetectsEdits() throws {
        let temp = try TempDirectory()
        defer { temp.remove() }
        let appURL = temp.url.appendingPathComponent("Snorlax.app", isDirectory: true)
        let agentsDir = appURL.appendingPathComponent("Contents/Library/LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)

        XCTAssertNil(LaunchAgentSync.fingerprint(bundleURL: appURL, bundleVersion: "42", plistName: plistName))

        let plistURL = agentsDir.appendingPathComponent(plistName)
        try Data("<plist>v1</plist>".utf8).write(to: plistURL)
        let symlinkURL = temp.url.appendingPathComponent("SnorlaxLink.app")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: appURL)

        let first = try XCTUnwrap(LaunchAgentSync.fingerprint(bundleURL: appURL, bundleVersion: "42", plistName: plistName))
        let viaLink = try XCTUnwrap(LaunchAgentSync.fingerprint(bundleURL: symlinkURL, bundleVersion: "42", plistName: plistName))
        XCTAssertEqual(viaLink, first)
        XCTAssertEqual(first.bundleVersion, "42")
        XCTAssertEqual(first.plistDigest.count, 64)

        try Data("<plist>v2</plist>".utf8).write(to: plistURL)
        let updated = try XCTUnwrap(LaunchAgentSync.fingerprint(bundleURL: appURL, bundleVersion: "42", plistName: plistName))
        XCTAssertNotEqual(updated.plistDigest, first.plistDigest)
    }

    func testUserDefaultsStoreRoundTripsAndClears() {
        let suiteName = "io.github.perfectpan.snorlax.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsLaunchAgentFingerprintStore(defaults: defaults)
        XCTAssertNil(store.load())

        let value = LaunchAgentFingerprint(bundlePath: "/Applications/Snorlax.app", plistDigest: "deadbeef", bundleVersion: "99")
        store.save(value)
        XCTAssertEqual(store.load(), value)

        store.clear()
        XCTAssertNil(store.load())
    }
}

private final class FakeLaunchAgentService: LaunchAgentService {
    var status: LaunchAgentStatus
    var calls: [String] = []
    let registerError: Error?
    let unregisterError: Error?

    init(status: LaunchAgentStatus, registerError: Error? = nil, unregisterError: Error? = nil) {
        self.status = status
        self.registerError = registerError
        self.unregisterError = unregisterError
    }

    func register() throws {
        calls.append("register")
        if let registerError {
            throw registerError
        }
    }

    func unregister() throws {
        calls.append("unregister")
        if let unregisterError {
            throw unregisterError
        }
    }
}

private final class MemoryFingerprintStore: LaunchAgentFingerprintStore {
    private var stored: LaunchAgentFingerprint?

    init(stored: LaunchAgentFingerprint?) {
        self.stored = stored
    }

    func load() -> LaunchAgentFingerprint? { stored }
    func save(_ fingerprint: LaunchAgentFingerprint) { stored = fingerprint }
    func clear() { stored = nil }
}

private struct SampleError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
