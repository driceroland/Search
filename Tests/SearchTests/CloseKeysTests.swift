import AppKit
import XCTest
@testable import Search

/// Two ⌘W choices, both off unless asked for: Close the window with its last
/// page (#1839) and ⌘W closes the tab under the address field (#1840).
@MainActor
final class CloseKeysTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var browser: Browser!

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
    }

    override func tearDown() {
        for key in ["tabs.closeWindowWithPage", "tabs.closeUnderField", "tabs.keepWindow"] {
            Store.settings.removeObject(forKey: key)
        }
        browser.prefs.closesWindowWithLastPage = false
        browser.prefs.keepWindowAfterLast = false
        browser.prefs.closeUnderField = false
        browser.closeAll()
        browser = nil
    }

    private func page(_ n: Int) -> Tab {
        let tab = Tab()
        tab.setAddressOptimistically(URL(string: "https://page\(n).example")!)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }

    func testTheLastPageClosesTheWindowOnlyWhenAsked() {
        let only = page(0)
        for other in browser.tabs where other !== only { browser.close(other) }
        XCTAssertEqual(browser.tabs.count, 1)
        XCTAssertFalse(browser.prefs.closesWindowWithLastPage, "off unless asked for")
        XCTAssertFalse(browser.closesWindow(withPage: only))

        browser.prefs.closesWindowWithLastPage = true
        XCTAssertTrue(browser.closesWindow(withPage: only))

        // The other end of Keep the window: one on turns the other off.
        browser.prefs.keepWindowAfterLast = true
        XCTAssertFalse(browser.prefs.closesWindowWithLastPage)
        XCTAssertFalse(browser.closesWindow(withPage: only))
        browser.prefs.closesWindowWithLastPage = true
        XCTAssertFalse(browser.prefs.keepWindowAfterLast)

        // A pin beside it: nothing changes.
        let pin = Tab()
        pin.pin = "P"
        pin.home = URL(string: "https://pin.example")
        browser.insert(pin, at: 0)
        XCTAssertFalse(browser.closesWindow(withPage: only))
    }

    func testCommandWUnderTheFieldClosesThePageOnlyWhenAsked() {
        let first = page(1)
        let second = page(2)
        browser.select(second)

        browser.editing = true
        browser.closeFront()
        XCTAssertFalse(browser.editing, "off: the field is put away first")
        XCTAssertTrue(browser.tabs.contains { $0 === second }, "off: the page stays")

        browser.prefs.closeUnderField = true
        browser.editing = true
        browser.closeFront()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.tabs.contains { $0 === second }, "on: the page under the field goes with it")
        XCTAssertTrue(browser.tabs.contains { $0 === first })
    }
}
