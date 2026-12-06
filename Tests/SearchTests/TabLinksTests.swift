import AppKit
import WebKit
import XCTest
@testable import Search

/// #2107: Tab skipped the links on a page that Safari reached, with Safari's
/// "Press Tab to highlight each item on a webpage" on. Settings › Keyboard &
/// Mouse › Tab highlights each item on a page is that switch: off by
/// default as in Safari, given to every new page, and to the pages already
/// open the moment it turns. No window is shown.
@MainActor
final class TabLinksTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAsInSafari() {
        Store.settings.removeObject(forKey: Preferences.tabLinksKey)
        XCTAssertFalse(Preferences().tabHighlightsLinks)
        XCTAssertFalse(Web.configuration().preferences.tabFocusesLinks, "a new page: Tab goes to fields and buttons")
    }

    func testTheSwitchReachesNewAndOpenPages() {
        let prefs = Shared.prefs
        let before = prefs.tabHighlightsLinks
        defer { prefs.tabHighlightsLinks = before }
        prefs.tabHighlightsLinks = false
        let open = PageView(frame: .zero, configuration: Web.configuration())
        Web.pages.add(open)
        defer { Web.pages.remove(open) }
        XCTAssertFalse(open.configuration.preferences.tabFocusesLinks)

        prefs.tabHighlightsLinks = true
        XCTAssertTrue(open.configuration.preferences.tabFocusesLinks, "a page already open follows the switch")
        XCTAssertTrue(Web.configuration().preferences.tabFocusesLinks, "and a new one starts with it")

        prefs.tabHighlightsLinks = false
        XCTAssertFalse(open.configuration.preferences.tabFocusesLinks)
    }

    func testFoundInSettings() {
        for words in ["tab key", "keyboard navigation", "highlight each item"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "keys.tabLinks" }, words)
        }
    }
}
