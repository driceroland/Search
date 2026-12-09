import AppKit
import WebKit
import XCTest
@testable import Search

/// A link a peek's page opens in a new window — a target="_blank" click —
/// opens as another peek over it, rather than a tab the peek would cover
/// (Peek.swift, Browser.createWebViewWith): the stack goes down and left
/// under the one in front, and Escape, the cross or a click beside it puts
/// away only the one in front.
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
        defer { browser.window = nil; browser.closePeek(); browser.closeAll() }
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: true)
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

    func testANewWindowFromAPeekCanBeHandedOverWithTheStack() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let one = Browser(record: WindowRecord())
        let two = Browser(record: WindowRecord())
        defer {
            one.closePeek(); one.closeAll()
            two.closePeek(); two.closeAll()
        }
        let tab = one.benchOpen(URL(string: "about:blank")!)
        one.peek(URL(string: "about:blank")!, from: tab)
        let first = try XCTUnwrap(one.peekTab)
        _ = one.peekWindow(WKWebViewConfiguration(), from: first, going: URL(string: "about:blank")!)
        let second = try XCTUnwrap(one.peekTab)
        XCTAssertTrue(one.peekBelow.count == 1 && one.peekBelow[0] === first)

        let moved = try XCTUnwrap(one.handOverPeek())
        XCTAssertTrue(one.peekTab == nil && one.peekBelow.isEmpty)
        XCTAssertEqual(moved.map(\.page).map(ObjectIdentifier.init),
                       [first, second].map(ObjectIdentifier.init), "the stack keeps its order")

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
        defer { browser.closePeek(); browser.closeAll() }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "about:blank")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "about:blank")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        XCTAssertTrue(browser.peekPage(of: first.web) === first)
        XCTAssertTrue(browser.peekPage(of: second.web) === second)
        XCTAssertTrue(browser.popupTab(for: first.web) === first)
        XCTAssertTrue(browser.popupTab(for: second.web) === second)
        XCTAssertTrue(browser.isPeek(first) && browser.isPeek(second))
    }

    private func settle(_ tab: Search.Tab, at path: String) async throws {
        for _ in 0..<600 {
            if !tab.loading, !tab.web.isLoading,
               let done = try? await tab.web.evaluateJavaScript("location.pathname === '\(path)' && document.readyState === 'complete'"),
               done as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("the page at \(path) did not finish loading")
        throw NSError(domain: "PeekStackTests", code: 1)
    }
}
