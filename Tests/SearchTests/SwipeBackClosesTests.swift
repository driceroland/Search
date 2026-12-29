import AppKit
import WebKit
import XCTest
@testable import Search

/// Settings › Tabs › Swipe back closes a tab a link opened: which tabs a
/// swipe back from the first page closes, and where it lands.
@MainActor
final class SwipeBackClosesTests: XCTestCase {
    private var browser: Browser!
    private var oldSplitView = false
    private var oldCloseGoesBack = false
    private var oldSwipeBackCloses = false
    private var oldBackToClose = false

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        oldSplitView = browser.prefs.splitView
        oldCloseGoesBack = browser.prefs.closeGoesBack
        oldSwipeBackCloses = browser.prefs.swipeBackCloses
        oldBackToClose = browser.prefs.backToClose
        browser.prefs.splitView = false
        browser.prefs.closeGoesBack = false
        browser.prefs.swipeBackCloses = true
        browser.prefs.backToClose = false
        browser.closeAll()
    }

    override func tearDown() {
        browser?.closeAll()
        browser?.prefs.splitView = oldSplitView
        browser?.prefs.closeGoesBack = oldCloseGoesBack
        browser?.prefs.swipeBackCloses = oldSwipeBackCloses
        browser?.prefs.backToClose = oldBackToClose
        browser = nil
        super.tearDown()
    }

    private func tab(_ name: String, from opener: Tab? = nil, live: Bool = false) -> Tab {
        let tab = Tab(configuration: Web.configuration(space: browser.spaceID))
        tab.opener = opener?.id
        let url = URL(string: "about:blank#\(name)")!
        if live {
            tab.hold(url)
            _ = tab.web
        } else {
            tab.restore(url: url, title: name)
        }
        return tab
    }

    func testLinkTabIsArmed() {
        let a = tab("A")
        let link = tab("L", from: a)
        browser.prepare(link)
        XCTAssertNotNil(link.leave)
    }

    func testTabNoLinkOpenedIsNotArmed() {
        let a = tab("A")
        browser.prepare(a)
        XCTAssertNil(a.leave)
    }

    func testSwitchOffLeavesItAlone() {
        browser.prefs.swipeBackCloses = false
        let a = tab("A")
        let link = tab("L", from: a)
        browser.prepare(link)
        XCTAssertNil(link.leave)
    }

    func testSizedPopupIsNotArmed() {
        let a = tab("A")
        let link = tab("L", from: a)
        link.popup = true
        browser.prepare(link)
        XCTAssertNil(link.leave)
    }

    /// A, B and L, a tab a link on B opened, in the row, viewed B, then A,
    /// then L. With Closing a tab goes back off, ⌘W on L lands beside it, on
    /// B; the swipe goes back to A, the tab you were on.
    func testLeavingClosesAndGoesBackToLastViewed() {
        let (a, b) = (tab("A"), tab("B"))
        let link = tab("L", from: b)
        browser.showRow([a, b, link], active: link.id)
        browser.select(b)
        browser.select(a)
        browser.select(link)
        browser.prepare(link)
        link.leave?()
        XCTAssertFalse(browser.tabs.contains { $0 === link })
        XCTAssertEqual(browser.activeID, a.id)
    }

    func testPinningDisarms() {
        let a = tab("A")
        let link = tab("L", from: a)
        browser.showRow([a, link], active: link.id)
        browser.prepare(link)
        XCTAssertNotNil(link.leave)
        browser.pin(link)
        XCTAssertNil(link.leave)
    }

    func testFlippingTheSwitchReachesOpenTabs() {
        let a = tab("A")
        let link = tab("L", from: a)
        browser.showRow([a, link], active: link.id)
        browser.prepare(link)
        XCTAssertNotNil(link.leave)
        browser.prefs.swipeBackCloses = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(link.leave)
        browser.prefs.swipeBackCloses = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNotNil(link.leave)
    }

    func testBackButtonClosesATabOpenedByHandOnlyWhenEnabled() {
        let other = tab("A")
        let current = tab("B", live: true)
        browser.showRow([other, current], active: current.id)

        XCTAssertFalse(browser.canGoBack)
        browser.back()
        XCTAssertEqual(browser.activeID, current.id)

        browser.prefs.backToClose = true
        XCTAssertTrue(browser.canGoBack)
        browser.back(allowClosing: false)
        browser.backClick(from: current, modifiers: .command)
        XCTAssertEqual(browser.activeID, current.id)

        browser.backClick(from: current, modifiers: [])
        XCTAssertFalse(browser.tabs.contains { $0 === current })
        XCTAssertEqual(browser.activeID, other.id)
    }

    func testWebSwipeAndMouseBackFollowTheSameSetting() {
        browser.prefs.swipeBackCloses = false
        let other = tab("A")
        let current = tab("B", live: true)
        browser.showRow([other, current], active: current.id)
        browser.prepare(current)
        let page = current.web

        XCTAssertNil(current.leave)
        XCTAssertEqual(page.canCloseOnBack?(), false)
        XCTAssertEqual(page.onBackWithoutHistory?(), false)
        browser.prefs.backToClose = true
        XCTAssertEqual(page.canCloseOnBack?(), true)
        XCTAssertEqual(page.onBackWithoutHistory?(), true)
        XCTAssertFalse(browser.tabs.contains { $0 === current })
    }

    func testBackNavigatesNativeHistoryBeforeClosing() {
        browser.prefs.backToClose = true
        let other = tab("A")
        let current = Tab()
        current.show(.history)
        current.show(.downloads)
        browser.showRow([other, current], active: current.id)
        XCTAssertFalse(browser.canCloseWithBack(other))
        XCTAssertTrue(browser.canGoBack)
        browser.back()
        XCTAssertEqual(current.page, .history)
        XCTAssertEqual(browser.activeID, current.id)
        browser.back()
        XCTAssertEqual(browser.activeID, other.id)
    }

    func testBackProtectsBothKindsOfPins() {
        browser.prefs.backToClose = true
        let other = tab("A")
        let current = tab("B", live: true)
        browser.showRow([other, current], active: current.id)

        current.extensionPinned = true
        XCTAssertFalse(browser.canCloseWithBack(current))
        current.extensionPinned = false
        browser.pin(current)
        XCTAssertFalse(browser.canCloseWithBack(current))
    }

    func testBackClosesEmptyAndLastWebTabs() {
        browser.prefs.backToClose = true
        let oldClosesWindow = browser.prefs.closesWindowWithLastPage
        browser.prefs.closesWindowWithLastPage = false
        defer { browser.prefs.closesWindowWithLastPage = oldClosesWindow }
        let other = Tab()
        let empty = Tab()
        browser.showRow([other, empty], active: empty.id)

        browser.back()
        XCTAssertEqual(browser.activeID, other.id)
        let web = tab("A", live: true)
        browser.showRow([web], active: web.id)
        browser.back()
        XCTAssertFalse(browser.tabs.contains { $0 === web })
        XCTAssertEqual(browser.active?.isBlank, true)
    }

    func testNativeSwipeRequiresACompletedBackStroke() {
        var stroke = NativeBackSwipe.Stroke()
        XCTAssertFalse(stroke.track(.changed, dx: 100, dy: 0))
        XCTAssertFalse(stroke.track(.ended, dx: 0, dy: 0))
        XCTAssertFalse(stroke.track(.began, dx: 0, dy: 0))
        XCTAssertFalse(stroke.track(.changed, dx: 90, dy: 10))
        XCTAssertTrue(stroke.track(.ended, dx: 0, dy: 0))
        XCTAssertFalse(stroke.track(.began, dx: 80, dy: 70))
        XCTAssertFalse(stroke.track(.ended, dx: 0, dy: 0))
        XCTAssertFalse(stroke.track(.began, dx: 80, dy: 0))
        XCTAssertFalse(stroke.track(.cancelled, dx: 0, dy: 0))
        XCTAssertFalse(stroke.track(.ended, dx: 0, dy: 0))
    }
}
