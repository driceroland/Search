import AppKit
import XCTest
@testable import Search

/// The sidebar's + New Tab never makes a tab of its own: over a page it
/// raises the field and makes nothing until Return; Escape makes nothing at
/// all; over a blank tab it just puts the field up on that tab.
@MainActor
final class SidebarNewTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func window() -> (Browser, () -> Void) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        return (browser, { browser.closeAll() })
    }

    func testPlusOverAPageMakesNoTab() {
        let (browser, done) = window()
        defer { done() }
        let page = browser.tabs[0]
        page.restore(url: URL(string: "https://example.com/a")!, title: "A")
        let before = browser.tabs.count
        browser.launchFromSidebar()
        XCTAssertTrue(browser.launching, "the floating field is up")
        XCTAssertEqual(browser.tabs.count, before, "no tab is made by +")
        XCTAssertEqual(browser.activeID, page.id, "the page stays in front")
        XCTAssertFalse(browser.tabs.contains { $0.isBlank }, "no blank tab appears")
    }

    func testEscapeAfterPlusMakesNoTab() {
        let (browser, done) = window()
        defer { done() }
        browser.tabs[0].restore(url: URL(string: "https://example.com/a")!, title: "A")
        let before = browser.tabs.count
        browser.launchFromSidebar()
        browser.dismiss()
        XCTAssertFalse(browser.launching)
        XCTAssertEqual(browser.tabs.count, before)
    }

    func testPlusOverABlankTabOnlyPutsTheFieldUpOnIt() {
        let (browser, done) = window()
        defer { done() }
        let blank = browser.tabs[0]
        XCTAssertTrue(blank.isBlank)
        let before = browser.tabs.count
        browser.launchFromSidebar()
        XCTAssertFalse(browser.launching, "no new-tab state over a blank")
        XCTAssertEqual(browser.tabs.count, before)
        XCTAssertEqual(browser.activeID, blank.id)
        XCTAssertTrue(browser.editing)
    }

    func testReturnFromPlusMakesOneTab() throws {
        let (browser, done) = window()
        defer { done() }
        browser.tabs[0].restore(url: URL(string: "https://example.com/a")!, title: "A")
        let before = browser.tabs.count
        browser.launchFromSidebar()
        browser.typed = "example.org"
        browser.submit()
        XCTAssertEqual(browser.tabs.count, before + 1, "Return makes one tab")
        XCTAssertFalse(browser.launching)
    }
}
