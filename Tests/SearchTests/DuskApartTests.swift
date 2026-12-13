import AppKit
import XCTest
@testable import Search

/// Darken pages looks after the peek's page as it does a tab's (#2368): the
/// first page of a site not seen yet is looked at as it is drawn, in a tab
/// found by the page's view. The peek is no tab of the row's, and wasn't
/// found, so it was never looked at and stayed light. Small windows' pages
/// are checked the same way in Tests/dark_pages_peek.py.
@MainActor
final class DuskApartTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testThePeeksPageIsFoundAndLookedAfter() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer { browser.closeAll() }
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "https://under.example/")!)
        browser.peek(URL(string: "https://peek.example/story")!, from: tab)
        let peek = try XCTUnwrap(browser.peekTab)
        let page = peek.web  // made as the peek is drawn

        XCTAssertNil(browser.anyTab(for: page), "no tab of the row's: why it was missed")
        XCTAssertTrue(browser.popupTab(for: page) === peek, "found as its page draws and comes in")
        XCTAssertTrue(browser.shownApart.contains { $0 === peek }, "and when the setting or the look changes")
        XCTAssertFalse(browser.shownApart.contains { $0 === tab }, "a tab of the row's isn't counted twice")

        browser.closePeek()
        XCTAssertFalse(browser.shownApart.contains { $0 === peek }, "gone with the peek")
    }
}
