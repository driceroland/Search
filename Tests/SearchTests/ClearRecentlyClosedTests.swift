import AppKit
import XCTest
@testable import Search

/// Clearing history empties Recently Closed for the same range: the tabs
/// closed in it no longer show in History › Recently Closed or come back
/// with ⇧⌘T or ⌘Z (#749).
@MainActor
final class ClearRecentlyClosedTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testClearingAllHistoryEmptiesRecentlyClosed() throws {
        try withBrowser { browser, tabs in
            browser.close(tabs[1])
            browser.closeTabsBelow(browser.tabs[0])
            XCTAssertFalse(browser.recentlyClosed.isEmpty)
            XCTAssertTrue(browser.canUndoClose, "⌘Z would bring the last close back")

            browser.clearHistory()

            XCTAssertTrue(browser.ghosts.isEmpty)
            XCTAssertTrue(browser.recentlyClosed.isEmpty)
            XCTAssertFalse(browser.canUndoClose, "⌘Z has nothing cleared to bring back")
            let count = browser.tabs.count
            browser.reopen()
            XCTAssertEqual(browser.tabs.count, count, "⇧⌘T brings back nothing cleared")
        }
    }

    func testClearingARangeKeepsWhatWasClosedBefore() throws {
        try withBrowser { browser, tabs in
            let kept = try XCTUnwrap(tabs[1].address)
            browser.close(tabs[1])
            Thread.sleep(forTimeInterval: 0.02)
            let cutoff = Date()
            Thread.sleep(forTimeInterval: 0.02)
            // A bulk close in the range goes whole.
            browser.closeTabsBelow(browser.tabs[0])
            XCTAssertEqual(browser.recentlyClosed.count, 2)

            browser.clearHistory(span: .custom, since: cutoff, now: Date().addingTimeInterval(1))

            XCTAssertEqual(browser.ghosts.map(\.url), [kept], "only the tab closed before the range stays")
            browser.reopen()
            XCTAssertTrue(browser.tabs.contains { $0.address == kept }, "⇧⌘T still brings back what wasn't cleared")
        }
    }

    func testClearingOneSpacesHistoryLeavesRecentlyClosed() throws {
        try withBrowser { browser, tabs in
            browser.close(tabs[1])
            browser.clearHistory(in: browser.spaceID)
            XCTAssertEqual(browser.ghosts.count, 1, "a space's own history doesn't say which closed tabs were its")
        }
    }

    private func withBrowser(_ body: (Browser, [Tab]) throws -> Void) rethrows {
        let browser = makeBrowser()
        let groups = browser.prefs.usesTabGroups
        defer {
            browser.closeAll()
            browser.prefs.usesTabGroups = groups
            browser.clearHistory()
        }
        browser.prefs.usesTabGroups = false
        try body(browser, browser.tabs)
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        browser.leaveFiles()
        browser.closeAll()
        browser.record.rows = [:]
        browser.parked = [:]
        browser.tabGroups = []
        for number in 1...4 {
            browser.newTab()
            browser.tabs.last?.restore(
                url: URL(string: "https://closed-\(number).example/")!,
                title: "Tab \(number)"
            )
        }
        return browser
    }
}
