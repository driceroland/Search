import XCTest
@testable import Search

/// Settings › No title bar in full screen: off unless turned on, and only
/// with the window's buttons already beside the tabs; on, macOS's title bar
/// stays away and nothing moves for it, so the menu bar comes down alone as
/// in Chrome (FullScreenReveal).
@MainActor
final class TitleBarAwayTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The window's preferences are the app's one copy, and a test beside
    /// this one may have turned any of these on: start from off, and put
    /// back what was here when the test is over.
    private func keep(_ prefs: Preferences) -> (lights: Bool, away: Bool, over: Bool) {
        let kept = (prefs.lightsInFullScreen, prefs.titleBarAway, prefs.menuBarOverPage)
        prefs.lightsInFullScreen = false
        prefs.titleBarAway = false
        prefs.menuBarOverPage = false
        return kept
    }

    private func giveBack(_ prefs: Preferences, _ kept: (lights: Bool, away: Bool, over: Bool)) {
        prefs.lightsInFullScreen = kept.lights
        prefs.titleBarAway = kept.away
        prefs.menuBarOverPage = kept.over
    }

    func testOffByDefaultAndOnlyWithTheButtons() {
        let keys = ["window.lightsFullScreen", "window.titleBarAway"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        XCTAssertFalse(Preferences().titleBarAway, "off by default")

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let prefs = browser.prefs
        let kept = keep(prefs)
        defer { giveBack(prefs, kept) }

        XCTAssertFalse(browser.titleBarAway, "a window keeps its bar")

        browser.fullScreen = true
        XCTAssertFalse(browser.ownLights, "off, the buttons are macOS's, and its bar comes down")
        XCTAssertFalse(browser.titleBarAway)

        // The bar is only ever kept away for a bar with nothing left to
        // show: with the buttons in the column, not before.
        XCTAssertTrue(SettingsIndex.apply("window.titleBarAway", true, to: prefs))
        XCTAssertTrue(Preferences().titleBarAway, "kept")
        XCTAssertFalse(browser.titleBarAway, "still macOS's buttons: its bar is the only one there is")

        XCTAssertTrue(SettingsIndex.apply("window.lightsFullScreen", true, to: prefs))
        XCTAssertTrue(browser.titleBarAway, "buttons beside the tabs: the bar need not come down")

        browser.fullScreen = false
        XCTAssertFalse(browser.titleBarAway, "out of full screen the window's title bar is untouched")
    }

    func testNothingMovesForARevealThatHasNoBar() {
        let keys = ["window.lightsFullScreen", "window.titleBarAway", "window.menuBarOver"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let prefs = browser.prefs
        let kept = keep(prefs)
        defer { giveBack(prefs, kept) }

        browser.fullScreen = true
        XCTAssertTrue(SettingsIndex.apply("window.lightsFullScreen", true, to: prefs))
        XCTAssertTrue(SettingsIndex.apply("window.titleBarAway", true, to: prefs))

        browser.revealInset = 24
        XCTAssertEqual(browser.revealPush, 0, "nothing to move for, so nothing moves")

        XCTAssertTrue(SettingsIndex.apply("window.titleBarAway", false, to: prefs))
        XCTAssertEqual(browser.revealPush, 24, "the bar is back, and moves the bars with it")

        XCTAssertTrue(SettingsIndex.apply("window.menuBarOver", true, to: prefs))
        XCTAssertEqual(browser.revealPush, 0, "the menu bar over the page, as before")
    }

    func testFindableAsALineOfTheColumnOnlyWithTheButtons() {
        let row = SettingsIndex.item("window.titleBarAway")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.page, .appearance)
        XCTAssertEqual(row?.within, "window.column")
        XCTAssertEqual(row?.parent, "window.lightsFullScreen")
        XCTAssertTrue(SettingsIndex.find("title bar full screen").contains { $0.id == "window.titleBarAway" })
        XCTAssertFalse(SettingsIndex.drawn.contains { $0.id == "window.titleBarAway" },
                       "a line of The column, not a row of its own")

        let prefs = Preferences()
        prefs.lightsInFullScreen = false
        XCTAssertFalse(SettingsIndex.applies(row!, prefs), "no buttons beside the tabs, no bar to keep away")
        prefs.lightsInFullScreen = true
        XCTAssertTrue(SettingsIndex.applies(row!, prefs))
        prefs.lightsInFullScreen = false
    }
}
