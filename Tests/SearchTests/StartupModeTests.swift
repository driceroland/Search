import XCTest
@testable import Search

/// Settings › Spaces & Pins › When Search opens (#1969): a picker over the old
/// Start with a fresh window switch, kept in start.fresh alone, so a choice
/// made with the switch stands and the launch, which reads that key,
/// follows the picker. Continue where you left off by default.
@MainActor
final class StartupModeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() {
        Store.settings.removeObject(forKey: Preferences.freshKey)
        super.tearDown()
    }

    func testContinueWhereYouLeftOffByDefault() {
        Store.settings.removeObject(forKey: Preferences.freshKey)
        let prefs = Preferences()
        XCTAssertEqual(prefs.startupMode, .continueLast)
        XCTAssertFalse(prefs.startsFresh)
    }

    func testTheOldSwitchesChoiceStands() {
        Store.settings.set(true, forKey: Preferences.freshKey)
        XCTAssertEqual(Preferences().startupMode, .newTab)
        Store.settings.set(false, forKey: Preferences.freshKey)
        XCTAssertEqual(Preferences().startupMode, .continueLast)
    }

    func testThePickerWritesTheKeyTheLaunchReads() {
        Store.settings.removeObject(forKey: Preferences.freshKey)
        let prefs = Preferences()
        prefs.startupMode = .newTab
        XCTAssertTrue(Store.settings.bool(forKey: Preferences.freshKey))
        XCTAssertTrue(prefs.startsFresh)
        XCTAssertEqual(Preferences().startupMode, .newTab)
        prefs.startupMode = .continueLast
        XCTAssertFalse(Store.settings.bool(forKey: Preferences.freshKey))
        XCTAssertEqual(Preferences().startupMode, .continueLast)
    }
}
