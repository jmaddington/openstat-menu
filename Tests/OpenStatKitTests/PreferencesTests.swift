import XCTest
@testable import OpenStatKit

final class PreferencesTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "openstat.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testModulesDefaultToEnabled() {
        let prefs = Preferences(defaults: freshDefaults())
        XCTAssertTrue(prefs.isEnabled("cpu"))
        XCTAssertTrue(prefs.isEnabled("anything"))
    }

    func testDisableThenEnable() {
        let prefs = Preferences(defaults: freshDefaults())
        prefs.setEnabled(false, for: "cpu")
        XCTAssertFalse(prefs.isEnabled("cpu"))
        // Only the targeted module is affected.
        XCTAssertTrue(prefs.isEnabled("gpu"))
        prefs.setEnabled(true, for: "cpu")
        XCTAssertTrue(prefs.isEnabled("cpu"))
    }

    func testPersistsAcrossInstances() {
        let defaults = freshDefaults()
        Preferences(defaults: defaults).setEnabled(false, for: "network")
        // A new Preferences over the same defaults sees the stored value.
        XCTAssertFalse(Preferences(defaults: defaults).isEnabled("network"))
    }
}
