import XCTest
@testable import Search

/// Float the video on its own › Float a video you scroll past (ScrolledPast.swift):
/// off unless turned on, apart from the choice above it, and picture in
/// picture let in for it. What the page says: Tests/float_scrolled.py.
@MainActor
final class ScrolledPastTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffUnlessTurnedOnAndApartFromTheOtherChoices() {
        let keys = ["float.leave", "float.away", ScrolledPast.key, "float.style"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer {
            for (key, value) in saved { Store.settings.set(value, forKey: key) }
            NativePiP.allowEverywhere()
        }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        XCTAssertFalse(prefs.floatsScrolled)
        prefs.floatOwn = .tabsOrApps
        XCTAssertFalse(prefs.floatsScrolled || NativePiP.allowed, "Tabs or apps is as it was")

        prefs.floatOwn = .never
        prefs.floatsScrolled = true
        XCTAssertTrue(NativePiP.allowed, "with Search's window chosen too")
        XCTAssertEqual(prefs.floatOwn, .never)
        prefs.floatOwn = .tabs
        XCTAssertTrue(Preferences().floatsScrolled)
        prefs.floatsScrolled = false
        XCTAssertFalse(NativePiP.allowed)
    }

    func testALineUnderFloatTheVideoOnItsOwn() {
        XCTAssertEqual(SettingsIndex.item(ScrolledPast.key)?.within, "float.own")
        XCTAssertTrue(SettingsIndex.find("scroll").contains { $0.id == ScrolledPast.key })
    }

    func testOnlyAVideoScrolledPastFliesFromThePagesEdge() {
        XCTAssertTrue(NativePiP.script(toggle: false, scrolled: true).contains("__officeFlying"))
        XCTAssertFalse(NativePiP.script(toggle: false).contains("__officeFlying"))
        XCTAssertFalse(NativePiP.script(toggle: true).contains("__officeFlying"))
    }
}
