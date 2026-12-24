import AppKit
import XCTest
@testable import Search

/// The hidden column over the page keeps the page's hover where it was, as
/// Arc does (idea 1703): Gmail's collapsed rail, which the pointer crosses
/// on its way to the edge, goes on opening under the column and is open as
/// the column goes. A peek, a field or a panel over the page still tells it
/// the pointer has gone, so nothing stays lit up under them (idea 418).
@MainActor
final class ColumnCoverHoverTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyWhatIsNotTheColumnTellsThePageThePointerWent() {
        XCTAssertTrue(PageView.toldGone(by: .over))
        XCTAssertFalse(PageView.toldGone(by: .column))
    }

    func testFoldedStripFollowsTheFullScreenMenuBar() throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.menuBarOverPage, prefs.lightsInFullScreen)
        defer { (prefs.sidebar, prefs.menuBarOverPage, prefs.lightsInFullScreen) = previous }
        prefs.sidebar = false
        prefs.menuBarOverPage = false
        prefs.lightsInFullScreen = false
        let browser = Browser(record: WindowRecord())
        defer { browser.window = nil; browser.closeAll() }
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let page = try XCTUnwrap(window.contentView)
        browser.window = window
        browser.welcoming = false
        browser.newsShowing = false
        browser.fullScreen = true
        browser.folded = true
        browser.revealInset = 63

        let edge = NSPoint(x: 400, y: 600 - 63 - 2)
        let tab = NSPoint(x: 400, y: 600 - 63 - Metrics.strip + 2)
        let top = NSPoint(x: 400, y: 598)
        XCTAssertNil(browser.cover(page, at: top))
        XCTAssertEqual(browser.cover(page, at: edge), .column)
        XCTAssertNil(browser.cover(page, at: edge, press: true))
        XCTAssertNil(browser.cover(page, at: tab))
        browser.peeking = true
        XCTAssertEqual(browser.cover(page, at: tab, press: true), .column)
        XCTAssertNil(browser.cover(page, at: NSPoint(x: 400, y: tab.y - 4)))

        // The menu bar over the page: the tabs come out under it, on their
        // ground up to the top.
        prefs.menuBarOverPage = true
        XCTAssertEqual(browser.stripDrop, 63)
        XCTAssertEqual(browser.cover(page, at: tab), .column)
        XCTAssertEqual(browser.cover(page, at: top), .column)
        prefs.menuBarOverPage = false
        prefs.lightsInFullScreen = true
        browser.revealInset = 0
        XCTAssertEqual(browser.stripDrop, 0, "off every screen, no menu bar over it")
        XCTAssertNil(browser.cover(page, at: tab))
        XCTAssertEqual(browser.cover(page, at: top), .column)

        // Desktop window at the top of the screen: moves nothing unless the menu bar is auto-hidden and triggered.
        browser.fullScreen = false
        browser.peeking = true
        browser.testAutoHiddenMenuBar = false
        browser.desktopMenuDropped = true
        XCTAssertEqual(browser.stripDrop, 0)
        browser.testAutoHiddenMenuBar = true
        browser.desktopMenuDropped = false
        XCTAssertEqual(browser.stripDrop, 0)
        browser.desktopMenuDropped = true
        XCTAssertGreaterThan(browser.stripDrop, 0)
    }

    func testTheColumnOutOverThePageIsAColumnCover() throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.sidePosition, prefs.sideHides)
        defer { (prefs.sidebar, prefs.sidePosition, prefs.sideHides) = previous }
        let browser = Browser(record: WindowRecord())
        defer { browser.window = nil; browser.closeAll() }
        browser.prefs.sidebar = true
        browser.prefs.sidePosition = .left
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        window.contentView = content
        let page = NSView(frame: content.bounds)
        content.addSubview(page)
        browser.window = window
        // A fresh window's first-run cards, out of the way.
        browser.welcoming = false
        browser.newsShowing = false

        let underColumn = NSPoint(x: 40, y: 300)
        let beside = NSPoint(x: browser.prefs.columnWidth + 200, y: 300)
        XCTAssertNil(browser.cover(page, at: underColumn), "column beside the page: nothing over it")

        browser.folded = true
        browser.peeking = true
        XCTAssertEqual(browser.cover(page, at: underColumn), .column)
        XCTAssertNil(browser.cover(page, at: beside), "past the column, the page's")

        // Something over the whole window wins, and tells the page.
        browser.welcoming = true
        XCTAssertEqual(browser.cover(page, at: underColumn), .over)
        XCTAssertEqual(browser.cover(page, at: beside), .over)
        browser.welcoming = false
    }
}
