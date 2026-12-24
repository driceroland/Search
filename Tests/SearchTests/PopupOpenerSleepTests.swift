import AppKit
import WebKit
import XCTest
@testable import Search

/// A page stays awake while a sized pop-up window it opened is open: asleep,
/// the pop-up's `window.opener` was null and a sign-in had nobody to hand its
/// answer to. Once that window has closed it may sleep again. In a test world
/// of its own, nothing shown.
@MainActor
final class PopupOpenerSleepTests: XCTestCase {
    private var browser: Browser!
    /// The other windows' browsers, and the windows themselves: a browser
    /// holds its own weakly.
    private var others: [Browser] = []
    private var windows: [NSWindow] = []
    private let reason = "its pop-up window is open"

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
    }

    override func tearDown() {
        for window in windows { Browsers.closing(window) }
        others = []
        windows = []
        browser.parked = [:]
        browser.closeAll()
        browser = nil
    }

    /// A tab with its page made, last looked at long ago.
    private func page(from opener: Tab? = nil) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(URL(string: "https://page.example")!)
        _ = tab.web
        tab.opener = opener?.id
        tab.touch(at: .distantPast)
        return tab
    }

    private func behind(_ tab: Tab) {
        browser.prepare(tab)
        browser.insert(tab, at: browser.tabs.count)
    }

    /// Another window holding `tab`, never ordered in: a site's pop-up, made
    /// as createWebViewWith makes one, or an ordinary window.
    @discardableResult
    private func window(of tab: Tab, popup: Bool = true) -> Browser {
        let other = Browser(record: WindowRecord(), websitePopup: popup)
        other.prepare(tab)
        other.showRow([tab], active: tab.id)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        other.window = window
        Browsers.register(other)
        others.append(other)
        windows.append(window)
        return other
    }

    private func close(_ other: Browser) throws {
        Browsers.closing(try XCTUnwrap(other.window))
        others.removeAll { $0 === other }
    }

    func testAPageStaysAwakeUntilItsPopupWindowCloses() throws {
        let opener = page()
        behind(opener)
        XCTAssertNil(browser.awake(because: opener), "nothing keeps it before it opens a pop-up")
        let popup = window(of: page(from: opener))
        XCTAssertEqual(browser.awake(because: opener), reason, "the clock and memory pressure leave it awake")
        XCTAssertEqual(browser.awake(because: opener, byHand: true), reason, "Put to Sleep says why it stays")
        XCTAssertEqual(browser.stays(because: opener), reason, "nor is it closed as left alone")
        try close(popup)
        XCTAssertNil(browser.awake(because: opener), "the pop-up closed, it may sleep again")
    }

    func testTheClockSleepsItOnlyAfterThePopupCloses() async throws {
        let opener = page()
        behind(opener)
        let popup = window(of: page(from: opener))
        let held = await withCheckedContinuation { continuation in
            browser.sleep(opener) { continuation.resume(returning: $0) }
        }
        XCTAssertEqual(held, reason)
        XCTAssertFalse(opener.asleep, "the pop-up still needs its page")
        try close(popup)
        let slept = await withCheckedContinuation { continuation in
            browser.sleep(opener) { continuation.resume(returning: $0) }
        }
        XCTAssertEqual(slept, "asleep")
    }

    func testAPageInAnotherSpaceStaysAwakeToo() {
        let opener = page()
        browser.parked[UUID()] = Parked(tabs: [opener], active: nil)
        XCTAssertNil(browser.awake(because: opener))
        window(of: page(from: opener))
        XCTAssertEqual(browser.awake(because: opener), reason, "parked, it is still the pop-up's opener")
    }

    func testAPopupOfAPopupKeepsOnlyThePageThatOpenedIt() throws {
        let opener = page()
        behind(opener)
        let first = page(from: opener)
        let one = window(of: first)
        window(of: page(from: first))
        XCTAssertEqual(browser.busy(opener), reason, "the first pop-up is still open")
        XCTAssertEqual(one.busy(first), reason, "the first pop-up's page is the second's opener")
        try close(one)
        XCTAssertNil(browser.busy(opener), "the second pop-up never had this page as its opener")
    }

    func testAPopupWithNoWindowOpenHoldsNothing() {
        let opener = page()
        behind(opener)
        let popup = window(of: page(from: opener))
        popup.shut = true
        XCTAssertNil(browser.awake(because: opener), "a window shut is not one open")
        popup.shut = false
        XCTAssertEqual(browser.awake(because: opener), reason)
    }

    func testAnotherPagesPopupDoesNotKeepIt() {
        let opener = page(), other = page()
        behind(opener)
        behind(other)
        window(of: page(from: other))
        XCTAssertNil(browser.awake(because: opener), "the pop-up is another page's")
    }

    /// As before: a tab opened from a link keeps its page awake only while it
    /// is the one on screen, in the same window.
    func testAnOrdinaryTabFromALinkDoesNotKeepItsPage() {
        let opener = page()
        behind(opener)
        behind(page(from: opener))
        XCTAssertNil(browser.awake(because: opener), "a link's tab behind doesn't")
        window(of: page(from: opener), popup: false)
        XCTAssertNil(browser.awake(because: opener), "nor does one moved to a window of its own")
    }
}
