import AppKit
import XCTest
@testable import Search

/// Links from pinned tabs open in a new tab holds on every way a pin's link
/// can open, X's included: its links out are target="_blank" links to t.co,
/// a new window the click asks for, which used to open in the peek.
@MainActor
final class PinLinkWayTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let x = URL(string: "https://x.com/someone/status/1")!
    private let tco = URL(string: "https://t.co/abc123")!
    private let article = URL(string: "https://news.example/story")!

    private func way(_ url: URL, from page: URL?, newWindow: Bool, peek: Bool = true, tab: Bool) -> Browser.PinWay {
        Browser.pinWay(url, from: page, newWindow: newWindow, pinsPeek: peek, linksNewTab: tab)
    }

    func testTargetBlankLinkFromPinOpensATabWhenAskedFor() {
        // X's link out of a post: a new window for t.co, from the click.
        XCTAssertEqual(way(tco, from: x, newWindow: true, tab: true), .tab)
        XCTAssertEqual(way(tco, from: nil, newWindow: true, tab: true), .tab, "createWebViewWith knows no page")
        // Off, the peek as before.
        XCTAssertEqual(way(tco, from: nil, newWindow: true, tab: false), .peek)
        XCTAssertEqual(way(tco, from: nil, newWindow: true, peek: false, tab: false), .tab)
    }

    func testWindowOpenFromTheClickOpensATabWhenAskedFor() {
        // window.open from the click, to the pin's own site or another: same answer.
        let same = URL(string: "https://x.com/i/redirect?url=elsewhere")!
        XCTAssertEqual(way(same, from: nil, newWindow: true, tab: true), .tab)
        XCTAssertEqual(way(article, from: nil, newWindow: true, tab: true), .tab)
        XCTAssertEqual(way(article, from: nil, newWindow: true, tab: false), .peek)
        // about:blank, then filled by script: never the peek either way.
        XCTAssertEqual(way(URL(string: "about:blank")!, from: nil, newWindow: true, tab: false), .tab)
    }

    func testRedirectByWayOfAnotherHostNeverPeeksWhenAskedForTabs() {
        // The same click asked about again at the redirect (t.co → the
        // article): by then it is still a click, the pin's page in history.
        XCTAssertEqual(way(article, from: x, newWindow: false, tab: true), .tab)
        XCTAssertEqual(way(tco, from: x, newWindow: false, tab: true), .tab)
        // A sign-in on the way stays in the pin rather than peeking.
        let signIn = URL(string: "https://accounts.example/login")!
        XCTAssertEqual(way(signIn, from: x, newWindow: false, tab: true), .stays)
        // Off: Arc's way, another site peeks, the pin's own site stays.
        XCTAssertEqual(way(article, from: x, newWindow: false, tab: false), .peek)
        XCTAssertEqual(way(URL(string: "https://x.com/home")!, from: x, newWindow: false, tab: false), .stays)
        XCTAssertEqual(way(URL(string: "https://mobile.x.com/a")!, from: x, newWindow: false, tab: false), .stays)
    }

    func testPlainLinksInThePageAsBefore() {
        XCTAssertEqual(way(URL(string: "https://x.com/explore")!, from: x, newWindow: false, tab: true), .tab)
        XCTAssertEqual(
            way(URL(string: "https://x.com/someone/status/1#reply")!, from: x, newWindow: false, tab: true),
            .stays
        )
        XCTAssertEqual(way(article, from: x, newWindow: false, peek: false, tab: false), .stays)
    }

    func testPeeksFromPinFollowsTheSetting() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let savedPeek = browser.prefs.pinsPeek, savedTabs = browser.prefs.pinLinksOpenTabs
        defer {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.prefs.pinsPeek = savedPeek
            browser.prefs.pinLinksOpenTabs = savedTabs
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        browser.tabs.last?.restore(url: x, title: "X")
        let pin = try XCTUnwrap(browser.tabs.last)
        browser.pin(pin, listed: true)
        browser.prefs.pinsPeek = true
        browser.prefs.pinLinksOpenTabs = false
        XCTAssertTrue(browser.peeksFromPin(article, in: pin, on: x))
        browser.prefs.pinLinksOpenTabs = true
        XCTAssertFalse(browser.peeksFromPin(article, in: pin, on: x), "the new tab wins over the peek")
    }
}
