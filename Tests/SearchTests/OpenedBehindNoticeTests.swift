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
            tab.onMiddleClick?(tab, URL(string: "https://example.com/behind")!, false)
            XCTAssertEqual(browser.tabs.count, 2, "the link has its tab")
            XCTAssertEqual(browser.activeID, tab.id, "behind the page")
            XCTAssertEqual(browser.announcement, "Opened in a new tab")
        }
    }

    func testColumnOutSaysNothing() {
        withBrowser { browser, tab in
            browser.folded = false
            tab.onMiddleClick?(tab, URL(string: "https://example.com/behind")!, false)
            XCTAssertEqual(browser.tabs.count, 2)
            XCTAssertNil(browser.announcement, "the new row is there to see")
        }
    }

    func testOpenedInFrontSaysNothing() {
        withBrowser { browser, tab in
            browser.folded = true
            tab.onMiddleClick?(tab, URL(string: "https://example.com/front")!, true)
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
        guard let tab = browser.tabs.last else { return XCTFail("no tab") }
        browser.select(tab)
        try body(browser, tab)
    }
}
