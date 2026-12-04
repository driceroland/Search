import AppKit
import XCTest
@testable import Search

/// A window can give its last page to a new window, but keeps a lone blank
/// tab in place. Moving a tab to an already open window is still allowed
/// (#2036).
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
    }

    private func blankRow() -> Tab {
        let blank = Tab(configuration: Web.configuration(space: browser.spaceID))
        browser.showRow([blank], active: blank.id)
        return blank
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
        XCTAssertEqual(browser.tabs.count, 1, "the source row starts with one page")

        XCTAssertTrue(browser.canTearOff([page], to: nil))
    }

    func testLastPageMovedLeavesABlankTab() {
        let page = Tab(configuration: Web.configuration(space: browser.spaceID))
        page.restore(url: URL(string: "https://example.test/")!, title: "Example")
        browser.showRow([page], active: page.id)
        let destination = Browser(record: WindowRecord())
        defer { destination.closeAll() }

        browser.moveToWindow(page, destination)
        XCTAssertEqual(browser.tabs.count, 1)
        XCTAssertTrue(browser.tabs[0].isBlank, "a blank tab takes its place")
        XCTAssertTrue(destination.tabs.contains { $0.id == page.id })
    }

    func testLastBlankTabStaysInItsWindow() {
        let blank = blankRow()

        XCTAssertFalse(browser.canTearOff([blank], to: nil))
    }

    func testLastBlankTabCanMoveToAnExistingWindow() {
        let blank = blankRow()
        let destination = Browser(record: WindowRecord())
        defer { destination.closeAll() }

        XCTAssertTrue(browser.canTearOff([blank], to: destination))
    }

    func testEveryTabPickedCanGoWhenOneIsAPage() {
        let page = Tab(configuration: Web.configuration(space: browser.spaceID))
        page.restore(url: URL(string: "https://example.test/")!, title: "Example")
        let blank = Tab(configuration: Web.configuration(space: browser.spaceID))
        browser.showRow([page, blank], active: page.id)

        XCTAssertTrue(browser.canTearOff([page, blank], to: nil))
        XCTAssertTrue(browser.canTearOff([blank], to: nil), "the page stays behind")
    }
}
