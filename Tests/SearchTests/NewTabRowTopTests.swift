import XCTest
@testable import Search

/// Settings › Tabs › New tab position › New tab row on top: moves only the
/// column's New tab row, leaving where new tabs open to New tab position.
@MainActor
final class NewTabRowTopTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndALineOfNewTabPosition() {
        Store.settings.removeObject(forKey: "column.newTab.top")
        let prefs = Preferences()
        XCTAssertFalse(prefs.newTabRowOnTop)
        let item = SettingsIndex.item("tabs.newRowTop")
        XCTAssertEqual(item?.within, "tabs.newPlace", "a line of New tab position, not a row of its own")
        XCTAssertEqual(item?.keys, ["column.newTab.top"])
    }

    func testOnlyWithTheColumn() throws {
        let prefs = Shared.prefs
        let sidebar = prefs.sidebar
        defer { prefs.sidebar = sidebar }
        let item = try XCTUnwrap(SettingsIndex.item("tabs.newRowTop"))
        prefs.sidebar = true
        XCTAssertTrue(SettingsIndex.applies(item, prefs))
        prefs.sidebar = false
        XCTAssertFalse(SettingsIndex.applies(item, prefs))
        XCTAssertEqual(SettingsIndex.needs(item), "Only with the tabs down a side")
    }
}
