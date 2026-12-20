import AppKit
import XCTest
@testable import Search

/// With the column folded away, a link opened behind the page left nothing
/// on screen to say it had opened (#1773). The window's line says so then,
/// and only then: with the column out, the new row is the sign.
@MainActor
final class OpenedBehindNoticeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testFoldedSaysALinkOpenedBehind() {
        withBrowser { browser, tab in
            browser.folded = true
            tab.onLinkClick?(tab, URL(string: "https://example.com/behind")!, .middle)
            XCTAssertEqual(browser.tabs.count, 2, "the link has its tab")
            XCTAssertEqual(browser.activeID, tab.id, "behind the page")
            XCTAssertEqual(browser.announcement, "Opened in a new tab")
        }
    }

    /// A click on the line goes to the tab it is about (#1897).
    func testClickingTheLineGoesToTheTab() {
        withBrowser { browser, tab in
            browser.folded = true
            tab.onLinkClick?(tab, URL(string: "https://example.com/behind")!, .middle)
            let opened = browser.tabs.first { $0.id != tab.id }
            XCTAssertNotNil(opened)
            XCTAssertEqual(browser.announcedTab, opened?.id)
            browser.goToAnnouncedTab()
            XCTAssertEqual(browser.activeID, opened?.id, "went to the tab")
            XCTAssertNil(browser.announcement, "and the line went")
        }
    }

    /// Settings › Appearance › The column: off, the line says nothing (#1897).
    func testSwitchedOffSaysNothing() {
        withBrowser { browser, tab in
            let was = browser.prefs.saysOpenedBehind
            defer { browser.prefs.saysOpenedBehind = was }
            browser.prefs.saysOpenedBehind = false
            browser.folded = true
            tab.onLinkClick?(tab, URL(string: "https://example.com/behind")!, .middle)
            XCTAssertEqual(browser.tabs.count, 2)
            XCTAssertNil(browser.announcement)
        }
    }

    func testColumnOutSaysNothing() {
        withBrowser { browser, tab in
            browser.folded = false
            tab.onLinkClick?(tab, URL(string: "https://example.com/behind")!, .middle)
            XCTAssertEqual(browser.tabs.count, 2)
            XCTAssertNil(browser.announcement, "the new row is there to see")
        }
    }

    func testOpenedInFrontSaysNothing() {
        withBrowser { browser, tab in
            browser.folded = true
            tab.onLinkClick?(tab, URL(string: "https://example.com/front")!, .shiftCommand)
            XCTAssertNotEqual(browser.activeID, tab.id, "went to the new tab")
            XCTAssertNil(browser.announcement, "the new page is the sign")
        }
    }

    private func withBrowser(_ body: (Browser, Tab) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.tabs.last?.restore(url: URL(string: "about:blank#page")!, title: "Page")
        guard let tab = browser.tabs.last else {
            return XCTFail("no tab")
        }
        browser.select(tab)
        try body(browser, tab)
    }
}
