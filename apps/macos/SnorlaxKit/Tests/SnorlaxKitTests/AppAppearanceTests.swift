import XCTest
import SnorlaxKit

final class AppAppearanceTests: XCTestCase {
    func testAllCasesOrderAndTitles() {
        XCTAssertEqual(AppAppearance.allCases, [.light, .dark, .auto])
        XCTAssertEqual(AppAppearance.light.title, "Light")
        XCTAssertEqual(AppAppearance.dark.title, "Dark")
        XCTAssertEqual(AppAppearance.auto.title, "Auto")
    }

    func testUserDefaultsStoreDefaultsToAutoAndFallsBackOnInvalidValue() {
        let suiteName = "io.github.perfectpan.snorlax.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let key = "io.github.perfectpan.snorlax.appearance"
        let store = UserDefaultsAppearanceStore(defaults: defaults, key: key)
        XCTAssertEqual(store.load(), .auto)

        defaults.set("sepia", forKey: key)
        XCTAssertEqual(store.load(), .auto)
    }

    func testUserDefaultsStoreRoundTripsAllAppearances() {
        let suiteName = "io.github.perfectpan.snorlax.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsAppearanceStore(defaults: defaults)
        for appearance in AppAppearance.allCases {
            store.save(appearance)
            XCTAssertEqual(store.load(), appearance)
        }
    }

    func testInMemoryStoreIsolatesState() {
        let store = InMemoryAppearanceStore()
        XCTAssertEqual(store.load(), .auto)

        store.save(.dark)
        XCTAssertEqual(store.load(), .dark)

        let seeded = InMemoryAppearanceStore(initial: .light)
        XCTAssertEqual(seeded.load(), .light)
        seeded.save(.auto)
        XCTAssertEqual(seeded.load(), .auto)
    }
}
