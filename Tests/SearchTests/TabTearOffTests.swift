import AppKit
import XCTest
@testable import Search

/// A window can give its last page to a new window, but keeps a lone blank
/// tab in place. Moving a tab to an already open window is still allowed.
@MainActor
final class TabTearOffTests: XCTestCase {
    private var browser: Browser!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        browser.closeAll()
    }

    override func tearDown() {
        browser?.closeAll()
        browser = nil
        super.tearDown()
    }

    func testLastPageCanMoveToNewWindow() {
        let page = Tab(configuration: Web.configuration(space: browser.spaceID))
        page.restore(url: URL(string: "https://example.test/")!, title: "Example")
        browser.showRow([page], active: page.id)

        XCTAssertTrue(browser.canMoveToWindow(page, to: nil))
        XCTAssertEqual(browser.tabs.count, 1, "the source row may start with one page")
    }

    func testLastBlankTabStaysInItsWindow() {
        let blank = browser.tabs[0]

        XCTAssertFalse(browser.canMoveToWindow(blank, to: nil))
    }

    func testLastBlankTabCanMoveToAnExistingWindow() {
        let blank = browser.tabs[0]
        let destination = Browser(record: WindowRecord())
        defer { destination.closeAll() }

        XCTAssertTrue(browser.canMoveToWindow(blank, to: destination))
    }
}
