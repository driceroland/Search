import XCTest
@testable import Search

/// Settings › Appearance › Darken pages that stay light: hidden while Search
/// is set to Light, unless it is on, so whoever turned it on can always find
/// it to turn it off. On the model only.
@MainActor
final class DuskSwitchTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = ["look", "pages.dusk"]
    private var saved: [(String, Any?)] = []

    override func setUp() async throws {
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        keys.forEach(Store.settings.removeObject(forKey:))
    }

    override func tearDown() async throws {
        for (key, value) in saved {
            Store.settings.set(value, forKey: key)
        }
        Dusk.shared.on = Store.settings.bool(forKey: "pages.dusk")
    }

    func testShownInLightOnlyWhileOn() throws {
        let prefs = Preferences()
        let item = try XCTUnwrap(SettingsIndex.item("pages.dusk"))
        prefs.look = .dark
        XCTAssertTrue(SettingsIndex.applies(item, prefs), "dark: there to turn on")
        prefs.look = .light
        XCTAssertFalse(SettingsIndex.applies(item, prefs), "light and off: nothing to turn on")
        prefs.darkensPages = true
        XCTAssertTrue(SettingsIndex.applies(item, prefs), "light and on: shown, so it can be turned off")
    }

    /// #2617: ⇧⌘D on a site dark by itself darkened it, and ⇧⌘D again did
    /// nothing. Taken back, the choice is forgotten and the site is unsure
    /// again, and a darkened page there is let go rather than passed by.
    func testTakenBackOnADarkSiteLetsGo() {
        XCTAssertTrue(Dusk.letsGoUnsure(dusked: true, shy: false, native: true))
        XCTAssertFalse(Dusk.letsGoUnsure(dusked: false, shy: false, native: true), "not darkened: looked at as before")
        XCTAssertFalse(Dusk.letsGoUnsure(dusked: true, shy: false, native: false), "measured light: stays darkened")
        XCTAssertFalse(Dusk.letsGoUnsure(dusked: true, shy: false, native: nil), "not measured yet: looked at")
        XCTAssertFalse(Dusk.letsGoUnsure(dusked: true, shy: true, native: true), "a private tab's ⇧⌘D is its own")
    }
}
