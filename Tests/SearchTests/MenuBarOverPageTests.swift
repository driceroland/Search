import XCTest
@testable import Search

/// Settings › Menu bar over the page in full screen (#2112): off unless
/// turned on, the bars and the page move down by what the menu bar brings
/// down (FullScreenReveal, ideas 854 and 926); on, nothing moves and the menu
/// bar lies over them, as before 1.0.17.
@MainActor
final class MenuBarOverPageTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultPushesAndOnKeepsThePageStill() {
        let saved = Store.settings.object(forKey: "window.menuBarOver")
        defer { Store.settings.set(saved, forKey: "window.menuBarOver") }
        Store.settings.removeObject(forKey: "window.menuBarOver")

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertFalse(browser.prefs.menuBarOverPage)
        browser.revealInset = 24
        XCTAssertEqual(browser.revealPush, 24, "off, the bars move down with the menu bar, as since 1.0.17")

        XCTAssertTrue(SettingsIndex.apply("window.menuBarOver", true, to: browser.prefs))
        XCTAssertTrue(Preferences().menuBarOverPage, "kept")
        XCTAssertEqual(browser.revealPush, 0, "on, the page stays where it is")
        XCTAssertEqual(browser.revealInset, 24, "the reveal is still measured, only not followed")

        XCTAssertTrue(SettingsIndex.apply("window.menuBarOver", false, to: browser.prefs))
        XCTAssertEqual(browser.revealPush, 24)
    }

    func testFindableAsALineOfTheColumn() {
        let row = SettingsIndex.item("window.menuBarOver")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.page, .appearance)
        XCTAssertEqual(row?.within, "window.column")
        XCTAssertTrue(SettingsIndex.find("full screen menu bar").contains { $0.id == "window.menuBarOver" })
        XCTAssertTrue(SettingsIndex.find("overlay").contains { $0.id == "window.menuBarOver" })
    }
}
