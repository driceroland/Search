import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A page of a split minimized from its toolbar: off the stage, still in the
/// split, and back in its place and at its size when gone to.
@MainActor
final class SplitMinimizeTests: XCTestCase {
    private var browsers: [Browser] = []
    private var splitView: Bool?
    private var minimizes: Bool?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        if let splitView { browsers.first?.prefs.splitView = splitView }
        if let minimizes { browsers.first?.prefs.minimizesSplitTabs = minimizes }
        for browser in browsers { browser.closeAll() }
        browsers.removeAll()
        try await super.tearDown()
    }

    private func split(_ count: Int) -> (Browser, [Search.Tab]) {
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        splitView = splitView ?? browser.prefs.splitView
        browser.prefs.splitView = true
        minimizes = minimizes ?? browser.prefs.minimizesSplitTabs
        browser.prefs.minimizesSplitTabs = true
        for n in 0..<count {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(n)")!, title: "\(n)")
        }
        let tabs = Array(browser.tabs.suffix(count))
        browser.select(tabs[0])
        for n in 1..<count { browser.pair(tabs[n], with: tabs[n - 1], onLeft: false) }
        return (browser, tabs)
    }

    func testMinimizedLeavesTheStageAndComesBack() throws {
        let (browser, tabs) = split(3)
        let id = try XCTUnwrap(browser.activeSplit?.id)
        browser.setSplitSizes(id, [0.5, 0.3, 0.2])
        let before = try XCTUnwrap(browser.activeSplit)
        browser.focusPane(tabs[1])
        browser.minimizePane(tabs[1])
        let pair = try XCTUnwrap(browser.activeSplit)
        XCTAssertEqual(pair.tabs, tabs.map(\.id), "still in its split")
        XCTAssertEqual(pair.shown.tabs, [tabs[0].id, tabs[2].id])
        XCTAssertEqual(browser.activeID, tabs[2].id, "the keys go to a page on the stage")
        XCTAssertFalse(browser.visibleTabIDs.contains(tabs[1].id))
        XCTAssertNotNil(browser.stays(because: tabs[1]), "never closed by itself")
        XCTAssertEqual(browser.awake(because: tabs[1]), "minimized in the split on screen")
        browser.focusPane(tabs[1])
        let back = try XCTUnwrap(browser.activeSplit)
        XCTAssertTrue(back.hidden.isEmpty)
        XCTAssertEqual(back.sizes, before.sizes, "at the size it had")
        XCTAssertEqual(browser.activeID, tabs[1].id)
    }

    /// WebKit hands the keys back to a page on its way off the stage; that
    /// is nobody asking for the page.
    func testTheKeysDontBringItBack() throws {
        let (browser, tabs) = split(3)
        for tab in [tabs[1], tabs[2]] {
            browser.focusPane(tab)
            browser.minimizePane(tab)
            tab.onKeys?(tab)
        }
        XCTAssertEqual(browser.activeSplit?.hidden, [tabs[1].id, tabs[2].id])
        XCTAssertEqual(browser.activeID, tabs[0].id)
    }

    /// With animations reduced nothing flies: the button is there at once.
    func testReducedMotionShowsTheButtonAtOnce() throws {
        let was = Motion.testReduceMotion
        Motion.testReduceMotion = true
        defer { Motion.testReduceMotion = was }
        let (browser, tabs) = split(2)
        browser.minimizePane(tabs[0])
        XCTAssertTrue(browser.paneTrips.isEmpty)
        XCTAssertTrue(browser.wearsMaximize(tabs[0], in: browser.activeSplit?.hidden ?? []))
    }

    /// The button sets off first, its page 0.2 s behind it.
    func testThePageLeavesAfterItsButton() async throws {
        let was = (Motion.testReduceMotion, Motion.instant)
        Motion.testReduceMotion = false
        Motion.instant = false
        defer { Motion.testReduceMotion = was.0; Motion.instant = was.1 }
        let (browser, tabs) = split(4)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 400, height: 200),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        for (n, tab) in tabs.enumerated() {
            let spot = PaneSpots.Spot(frame: NSRect(x: 20 + 40 * n, y: 20, width: 26, height: 26))
            window.contentView?.addSubview(spot)
            browser.paneSpots.put(spot, .button, for: tab.id)
        }
        window.orderBack(nil)
        let old = browser.window
        browser.window = window
        defer { browser.window = old; window.close() }

        // All four at once: three go, the last stays.
        browser.focusPane(tabs[0])
        for tab in tabs { browser.minimizePane(tab) }
        XCTAssertEqual(browser.paneTrips.map(\.tab.id), tabs.prefix(3).map(\.id))
        XCTAssertEqual(browser.activeSplit?.hidden, [], "the pages are all still there")
        XCTAssertFalse(browser.canMinimize(tabs[3]))
        // One gone to before it closed stays too.
        browser.focusPane(tabs[1])
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertEqual(browser.activeSplit?.hidden, [tabs[0].id, tabs[2].id])
        XCTAssertEqual(browser.activeID, tabs[1].id)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(browser.paneTrips.isEmpty)

        // The page with the keys hands them to one that is staying.
        browser.minimizePane(tabs[1])
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertEqual(browser.activeSplit?.shown.tabs, [tabs[3].id])
        XCTAssertEqual(browser.activeID, tabs[3].id)
    }

    /// The tab's menu as it opens: the item's state, nil where it isn't there.
    private func offered(_ browser: Browser, _ tab: Search.Tab) throws -> Bool? {
        guard #available(macOS 14.4, *) else { throw XCTSkip("needs NSHostingMenu") }
        let menu = NSHostingMenu(rootView: TabMenu(browser: browser, tab: tab, close: {}))
        menu.update()
        XCTAssertTrue(menu.items.contains { $0.title == "Rename" }, "the menu was filled")
        return menu.items.first { $0.title == "Minimize this split tab" }?.isEnabled
    }

    func testTheMenuItem() throws {
        let (browser, tabs) = split(3)
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "https://example.com/alone")!, title: "alone")
        let alone = try XCTUnwrap(browser.tabs.last)
        XCTAssertNil(try offered(browser, alone), "only on split tabs")
        // The split off the screen can lose a page too.
        XCTAssertEqual(try offered(browser, tabs[0]), true)
        browser.minimizePane(tabs[0])
        XCTAssertEqual(browser.split(for: tabs[0])?.hidden, [tabs[0].id])
        browser.select(tabs[1])
        browser.minimizePane(tabs[1])
        XCTAssertEqual(try offered(browser, tabs[2]), false, "the last one shown stays")
        browser.prefs.minimizesSplitTabs = false
        XCTAssertNil(try offered(browser, tabs[2]), "only with the setting on")
    }

    func testOffBringsThemBack() throws {
        let (browser, tabs) = split(3)
        browser.minimizePane(tabs[0])
        browser.minimizePane(tabs[1])
        browser.prefs.minimizesSplitTabs = false
        XCTAssertEqual(browser.activeSplit?.hidden, [])
        XCTAssertFalse(browser.canMinimize(tabs[0]))
        browser.minimizePane(tabs[0])
        XCTAssertEqual(browser.activeSplit?.hidden, [], "and none goes")
    }

    func testAllButOneCanGo() throws {
        let (browser, tabs) = split(4)
        for tab in tabs { browser.minimizePane(tab) }
        let pair = try XCTUnwrap(browser.activeSplit)
        XCTAssertEqual(pair.shown.tabs, [tabs[3].id])
        XCTAssertEqual(browser.activeID, tabs[3].id)
        browser.focusOtherPane()
        XCTAssertEqual(browser.activeID, tabs[3].id, "the keys don't reach a minimized page")
        browser.close(tabs[3])
        let left = try XCTUnwrap(browser.activeSplit)
        XCTAssertEqual(left.shown.tabs, [tabs[2].id], "with the last one closed, its neighbour comes back")
        XCTAssertEqual(browser.activeID, tabs[2].id)
    }

    func testTheDividerMovesOnlyThePagesShown() throws {
        let ids = (0..<3).map { _ in UUID() }
        var row = TabSplit(tabs: ids, sizes: [0.4, 0.2, 0.4], hidden: [ids[1]])
        XCTAssertEqual(row.shown.sizes[0], 0.5, accuracy: 1e-9)
        row.resizeShown([0.75, 0.25], across: nil)
        XCTAssertEqual(row.sizes[0], 0.6, accuracy: 1e-9)
        XCTAssertEqual(row.sizes[1], 0.2, accuracy: 1e-9)
        XCTAssertEqual(row.shown.sizes[0], 0.75, accuracy: 1e-9)

        // One on the left, two stacked on the right: with the left one away,
        // the two are a column of pages.
        var stacked = TabSplit(tabs: ids, sizes: [0.6, 0.4], lanes: [1, 2], across: [1, 0.5, 0.5], hidden: [ids[0]])
        XCTAssertEqual(stacked.shown.axis, .vertical)
        stacked.resizeShown([0.7, 0.3], across: nil)
        XCTAssertEqual(stacked.sizes[0], 0.6, accuracy: 1e-9)
        XCTAssertEqual(stacked.across[1], 0.7, accuracy: 1e-9)
    }

    func testNeverEveryPage() {
        let ids = [UUID(), UUID()]
        var pair = TabSplit(tabs: ids, hidden: Set(ids))
        XCTAssertEqual(pair.shown.tabs.count, 1)
        XCTAssertFalse(pair.hide(pair.shown.tabs[0]))
    }

    func testMoveStepsOverAMinimizedPage() throws {
        let (browser, tabs) = split(3)
        browser.minimizePane(tabs[1])
        browser.moveInSplit(tabs[0], by: 1)
        XCTAssertEqual(browser.activeSplit?.shown.tabs, [tabs[2].id, tabs[0].id])
    }

    func testTheSessionKeepsIt() throws {
        let split = Session.Split(tabs: [0, 1], sizes: [0.5, 0.5], hidden: [1])
        let read = try JSONDecoder().decode(Session.Split.self, from: JSONEncoder().encode(split))
        XCTAssertEqual(read.hidden, [1])
        let old = try JSONDecoder().decode(Session.Split.self, from: Data(#"{"tabs":[0,1],"axis":"horizontal","sizes":[0.5,0.5]}"#.utf8))
        XCTAssertNil(old.hidden)
    }
}
