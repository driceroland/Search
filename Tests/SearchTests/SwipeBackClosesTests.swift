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
    private var oldBackClosesLinkTab = false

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
        oldBackClosesLinkTab = browser.prefs.backClosesLinkTab
        browser.prefs.splitView = false
        browser.prefs.closeGoesBack = false
        browser.prefs.swipeBackCloses = true
        browser.prefs.backClosesLinkTab = false
        browser.closeAll()
    }

    override func tearDown() {
        browser?.closeAll()
        browser?.prefs.splitView = oldSplitView
        browser?.prefs.closeGoesBack = oldCloseGoesBack
        browser?.prefs.swipeBackCloses = oldSwipeBackCloses
        browser?.prefs.backClosesLinkTab = oldBackClosesLinkTab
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

    func testBackButtonClosesOnlyWhenEnabled() {
        let opener = tab("A")
        let link = tab("L", from: opener, live: true)
        browser.showRow([opener, link], active: link.id)

        XCTAssertFalse(browser.canGoBack)
        browser.back()
        XCTAssertEqual(browser.activeID, link.id)

        browser.prefs.backClosesLinkTab = true
        XCTAssertTrue(browser.canGoBack)
        browser.back(allowClosing: false)
        browser.backClick(from: link, modifiers: .command)
        XCTAssertEqual(browser.activeID, link.id)

        browser.backClick(from: link, modifiers: [])
        XCTAssertFalse(browser.tabs.contains { $0 === link })
        XCTAssertEqual(browser.activeID, opener.id)
    }

    func testMouseBackUsesItsOwnSetting() {
        browser.prefs.swipeBackCloses = false
        let opener = tab("A")
        let link = tab("L", live: true)
        link.forLink = true
        browser.showRow([opener, link], active: link.id)
        browser.prepare(link)
        let page = link.web

        XCTAssertNil(link.leave)
        XCTAssertEqual(page.onBackWithoutHistory?(), false)
        browser.prefs.backClosesLinkTab = true
        XCTAssertEqual(page.onBackWithoutHistory?(), true)
        XCTAssertFalse(browser.tabs.contains { $0 === link })
    }

    func testBackProtectsHistoryPinsAndTabsOpenedByHand() {
        browser.prefs.backClosesLinkTab = true
        let opener = tab("A", live: true)
        let link = tab("L", from: opener, live: true)
        browser.showRow([opener, link], active: opener.id)
        XCTAssertFalse(browser.canCloseWithBack(opener))
        XCTAssertFalse(browser.canCloseWithBack(link))

        browser.showRow([opener, link], active: link.id)
        link.nav.canGoBack = true
        XCTAssertTrue(browser.canGoBack)
        XCTAssertFalse(browser.closeWithBack(link))
        link.nav.canGoBack = false
        browser.pin(link)
        XCTAssertFalse(browser.closeWithBack(link))
        XCTAssertTrue(browser.tabs.contains { $0 === link })
    }
}
