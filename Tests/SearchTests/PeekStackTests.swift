import AppKit
import WebKit
import XCTest
@testable import Search

/// A link a peek's page opens in a new window — a target="_blank" click —
/// opens as another peek over it, rather than a tab the peek would cover
/// (Peek.swift, Browser.createWebViewWith): the stack goes down and left
/// under the one in front, and Escape, the cross or a click beside it puts
/// away only the one in front. Each tab keeps its own stack, in front or
/// waiting in `parkedPeeks`.
@MainActor
final class PeekStackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testATargetBlankClickInAPeekStacksAnotherOverIt() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let server = try LocalPageServer([
            "/page": .init(type: "text/html", body: #"""
            <!doctype html><title>page</title>
            <a id="out" href="/opened" target="_blank"
               style="display:block;margin:300px 0 0;width:200px;height:40px">open</a>
            """#),
            "/opened": .init(type: "text/html", body: "<!doctype html><title>opened</title><p>opened"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer {
            browser.window = nil
            browser.closeAllPeeks()
            browser.closeAll()
        }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        window.contentView = host
        browser.window = window
        browser.welcoming = false
        browser.newsShowing = false

        let tab = browser.benchOpen(server.url("/page"))
        browser.activeID = tab.id
        try await settle(tab, at: "/page")

        browser.peek(server.url("/page"), from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        try await settle(first, at: "/page")
        // The peek's page in a window, so a real click can reach it.
        host.addSubview(first.web)
        first.web.frame = host.bounds
        try await Task.sleep(for: .milliseconds(300))

        let located = try await first.web.evaluateJavaScript("""
        (() => { const r = document.getElementById('out').getBoundingClientRect();
                 return [r.x + r.width / 2, r.y + r.height / 2] })()
        """) as? [Double]
        let point = try XCTUnwrap(located)
        let tabs = browser.tabs.count
        XCTAssertTrue(PageHands.click(first.web, at: point))

        for _ in 0..<200 where browser.peekTab === first {
            try await Task.sleep(for: .milliseconds(25))
        }
        let second = try XCTUnwrap(browser.peekTab)
        XCTAssertFalse(second === first, "a new peek, not the tab under it")
        XCTAssertTrue(browser.peekBelow.count == 1 && browser.peekBelow[0] === first)
        XCTAssertEqual(browser.peekFrom, tab.id, "the stack belongs to the tab in the row")
        XCTAssertEqual(browser.tabs.count, tabs, "nothing was added to the row")
        try await settle(second, at: "/opened")

        // Escape, the cross and a click beside the panel put away only the
        // one in front: the one under comes forward.
        browser.dismissPeek()
        XCTAssertTrue(browser.peekTab === first)
        XCTAssertTrue(browser.peekBelow.isEmpty)
        XCTAssertEqual(browser.peekFrom, tab.id)
        browser.dismissPeek()
        XCTAssertNil(browser.peekTab)
        XCTAssertNil(browser.peekFrom)
    }

    func testEachTabKeepsItsOwnStack() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.prefs.peekStays = stays
            browser.closeAllPeeks()
            browser.closeAll()
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        browser.peek(URL(string: "https://example.com/first")!, from: one)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.activeID = two.id
        browser.peek(URL(string: "https://example.com/third")!, from: two)
        let third = try XCTUnwrap(browser.peekTab)
        XCTAssertEqual(browser.peekFrom, two.id)
        let waiting = try XCTUnwrap(browser.parkedPeeks[one.id])
        XCTAssertEqual(
            waiting.map(ObjectIdentifier.init),
            [first, second].map(ObjectIdentifier.init),
            "the first tab's whole stack waited"
        )
        XCTAssertTrue(browser.peekPage(for: one) === second, "its badge shows the top of its stack")
        XCTAssertTrue(browser.allPeekPages.contains { $0 === first })
        XCTAssertTrue(browser.allPeekPages.contains { $0 === second })
        XCTAssertTrue(browser.allPeekPages.contains { $0 === third })
        XCTAssertTrue(browser.shownApart.contains { $0 === first }, "the pages under a peek are looked after too")

        browser.activeID = one.id
        XCTAssertEqual(browser.peekFrom, one.id)
        XCTAssertTrue(browser.peekTab === second)
        XCTAssertTrue(browser.peekBelow.count == 1 && browser.peekBelow[0] === first)
        let parked = try XCTUnwrap(browser.parkedPeeks[two.id])
        XCTAssertEqual(
            parked.map(ObjectIdentifier.init),
            [third].map(ObjectIdentifier.init),
            "the second tab's stack waits in its turn"
        )
    }

    func testClosingATabClosesItsWholeStack() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
        }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "https://example.com/first")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.closePeek(for: tab)
        XCTAssertNil(browser.peekTab)
        XCTAssertTrue(browser.peekBelow.isEmpty)
        XCTAssertNil(browser.peekFrom)
        XCTAssertFalse(browser.allPeekPages.contains { $0 === first || $0 === second })
    }

    func testAStackCanBeHandedOverWithItsTab() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let one = Browser(record: WindowRecord())
        let two = Browser(record: WindowRecord())
        defer {
            one.closeAllPeeks()
            one.closeAll()
            two.closeAllPeeks()
            two.closeAll()
        }
        let tab = one.benchOpen(URL(string: "about:blank")!)
        one.peek(URL(string: "about:blank")!, from: tab)
        let first = try XCTUnwrap(one.peekTab)
        _ = one.peekWindow(WKWebViewConfiguration(), from: first, going: URL(string: "about:blank")!)
        let second = try XCTUnwrap(one.peekTab)
        XCTAssertTrue(one.peekBelow.count == 1 && one.peekBelow[0] === first)

        let moved = try XCTUnwrap(one.handOverPeek(for: tab.id))
        XCTAssertTrue(one.peekTab == nil && one.peekBelow.isEmpty)
        XCTAssertEqual(
            moved.map(\.page).map(ObjectIdentifier.init),
            [first, second].map(ObjectIdentifier.init),
            "the stack keeps its order"
        )

        let home = two.benchOpen(URL(string: "about:blank")!)
        two.takePeek(moved, over: home)
        XCTAssertTrue(two.peekTab === second)
        XCTAssertTrue(two.peekBelow.count == 1 && two.peekBelow[0] === first, "the same pages, in the same order")
        XCTAssertEqual(two.peekFrom, home.id)
    }

    func testThePagesUnderThePeekAreFoundForQuestionsAndPopups() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
        }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "about:blank")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "about:blank")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        XCTAssertTrue(browser.peekPage(of: first.web) === first)
        XCTAssertTrue(browser.peekPage(of: second.web) === second)
        XCTAssertTrue(browser.popupTab(for: first.web) === first)
        XCTAssertTrue(browser.popupTab(for: second.web) === second)
        XCTAssertTrue(browser.isFrontPeek(first) && browser.isFrontPeek(second))
    }

    private func settle(_ tab: Search.Tab, at path: String) async throws {
        for _ in 0..<600 {
            if !tab.loading,
               !tab.web.isLoading,
               let done = try? await tab.web
                   .evaluateJavaScript("location.pathname === '\(path)' && document.readyState === 'complete'"),
               done as? Bool == true {
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("the page at \(path) did not finish loading")
        throw NSError(domain: "PeekStackTests", code: 1)
    }
}
