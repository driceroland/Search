import AppKit
import Combine
import WebKit
import XCTest
@testable import Search

/// A tab's load and Back/Forward are published on `tab.nav`, not on the tab:
/// on the tab, every load redrew every view watching it (#999).
@MainActor
final class TabNavigationTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "a window was shown")
    }

    func testTheTabDoesNotPublishLoadOrBackForward() throws {
        let browser = Browser(record: WindowRecord())
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        let stored = Set(Mirror(reflecting: tab).children.compactMap(\.label))
        XCTAssertTrue(stored.contains("_title"), "a published field shows as _name: \(stored.sorted())")
        XCTAssertTrue(stored.contains("nav"))
        for name in ["_loading", "_canGoBack", "_canGoForward"] {
            XCTAssertFalse(stored.contains(name), "\(name) is published on the tab again")
        }
    }

    func testNavFollowsTheLoadAndBackForward() async throws {
        let browser = Browser(record: WindowRecord())
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        var loads: [Bool] = []
        let watching = tab.nav.$loading.dropFirst().sink { loads.append($0) }
        defer { watching.cancel() }

        try await show("First page", in: tab, at: "https://example.invalid/first")
        XCTAssertEqual(loads.first, true, "nav never said the page was loading: \(loads)")
        XCTAssertEqual(loads.last, false, "nav still says loading: \(loads)")
        XCTAssertFalse(tab.loading)

        // A page loaded from a string leaves nothing behind it to go back
        // to; a step of the page's own history does.
        XCTAssertFalse(tab.nav.canGoBack)
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/second')")
        try await waitUntil("Back turned on") { tab.nav.canGoBack }
        XCTAssertEqual(tab.canGoBack, tab.nav.canGoBack)
        XCTAssertEqual(tab.canGoForward, tab.nav.canGoForward)
    }

    func testCommandClickBackAndForwardOpenHistoryInNewTab() async throws {
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        try await show("First", in: tab, at: "https://example.invalid/")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/first')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/second')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/third')")
        try await waitUntil("at third") { tab.web.url?.path == "/third" && tab.nav.canGoBack }

        // Step back once so both Back (/first) and Forward (/third) exist.
        tab.back()
        try await waitUntil("at second with both directions") {
            tab.web.url?.path == "/second" && tab.nav.canGoBack && tab.nav.canGoForward
        }
        XCTAssertEqual(tab.stepURL(back: true)?.path, "/first")
        XCTAssertEqual(tab.stepURL(back: false)?.path, "/third")

        let beforeCount = browser.tabs.count
        // ⌘-click Back opens /first in a new background tab and leaves `tab` active at /second.
        browser.backClick(from: tab, modifiers: .command)
        XCTAssertEqual(browser.tabs.count, beforeCount + 1)
        XCTAssertEqual(browser.activeID, tab.id, "⌘-click opens in background")
        XCTAssertEqual(tab.web.url?.path, "/second", "Current tab stays where it was")
        XCTAssertTrue(browser.tabs.contains { $0.id != tab.id && $0.address?.path == "/first" })

        // ⇧⌘-click Forward opens /third in a new foreground tab and leaves `tab` at /second.
        browser.forwardClick(from: tab, modifiers: [.command, .shift])
        XCTAssertEqual(browser.tabs.count, beforeCount + 2)
        let activeTab = try XCTUnwrap(browser.active)
        XCTAssertNotEqual(activeTab.id, tab.id, "⇧⌘-click opens in foreground")
        XCTAssertEqual(activeTab.address?.path, "/third")
        XCTAssertEqual(tab.web.url?.path, "/second")
    }

    func testCommandSwipeBackAndForwardOpenHistoryInNewTab() async throws {
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        try await show("One", in: tab, at: "https://example.invalid/")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/one')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/two')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/three')")
        try await waitUntil("at three") { tab.web.url?.path == "/three" && tab.nav.canGoBack }
        tab.back()
        try await waitUntil("at two") {
            tab.web.url?.path == "/two" && tab.nav.canGoBack && tab.nav.canGoForward
        }

        let startCount = browser.tabs.count
        // Plain swipe (no ⌘) does not open a new tab.
        XCTAssertFalse(tab.web.commitSwipeInNewTab(back: true, modifiers: []))
        XCTAssertEqual(browser.tabs.count, startCount)

        // ⌘+swipe back opens /one in a new background tab.
        XCTAssertTrue(tab.web.commitSwipeInNewTab(back: true, modifiers: .command))
        XCTAssertEqual(browser.tabs.count, startCount + 1)
        XCTAssertEqual(browser.activeID, tab.id)
        XCTAssertTrue(browser.tabs.contains { $0.id != tab.id && $0.address?.path == "/one" })

        // ⇧⌘+swipe forward opens /three in a new foreground tab.
        XCTAssertTrue(tab.web.commitSwipeInNewTab(back: false, modifiers: [.command, .shift]))
        XCTAssertEqual(browser.tabs.count, startCount + 2)
        XCTAssertEqual(browser.active?.address?.path, "/three")
        XCTAssertEqual(tab.web.url?.path, "/two")
    }

    func testSwipeBackWhileWaitingForTheNextPage() async throws {
        let gate = DispatchSemaphore(value: 0)
        let server = try LocalPageServer([
            "/first": .init(type: "text/html", body: "<p>First</p>"),
            "/second": .init(type: "text/html", body: "<p>Second</p>"),
            "/third": .init(type: "text/html", body: "<p>Third</p>"),
            "/pending": .init(type: "text/html", body: "<p>Pending</p>", beforeHeaders: gate),
        ])
        let browser = Browser(record: WindowRecord())
        let testing = Swipe.testing
        let taps = PageView.swipeTaps
        Swipe.testing = true
        PageView.swipeTaps = false
        defer {
            browser.closeAll()
            server.stop()
            Swipe.testing = testing
            PageView.swipeTaps = taps
        }
        let tab = try XCTUnwrap(browser.active)
        let page = tab.web
        page.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        func wheel(_ phase: Int64, dx: Int32 = 0) throws {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: 0,
                wheel2: dx,
                wheel3: 0
            ))
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
            page.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
        }

        // No back item the first time. The second time, don't skip /second.
        // The third response can arrive while the page is answering the swipe.
        for path in ["/first", "/second", "/third"] {
            let respondAtLift = path == "/third"
            defer {
                if !respondAtLift {
                    gate.signal()
                }
            }
            let url = server.url(path)
            tab.go(to: url)
            try await waitUntil(path) { page.url == url && !page.isLoading }
            let item = try XCTUnwrap(page.backForwardList.currentItem)
            XCTAssertEqual(page.canGoBack, path != "/first")
            let pending = server.url("/pending")
            let start = server.requests.count
            tab.go(to: pending)
            try await waitUntil("request before commit from " + path) {
                page.url == pending && page.pendingPage != nil && server.requests.dropFirst(start).contains("/pending")
            }
            try wheel(1)
            for _ in 0..<6 {
                try wheel(2, dx: 18)
            }
            try wheel(4)
            if respondAtLift {
                gate.signal()
            }
            try await waitUntil("back at " + path) { !page.isLoading && page.url == url }
            XCTAssertTrue(page.backForwardList.currentItem === item)
            XCTAssertEqual(page.canGoBack, path != "/first")
        }
    }

    private func show(_ text: String, in tab: Search.Tab, at address: String) async throws {
        tab.web.loadHTMLString("<html><body><h1>\(text)</h1></body></html>", baseURL: URL(string: address))
        try await waitUntil("\"\(text)\" loaded") {
            guard !tab.web.isLoading, !tab.nav.loading else {
                return false
            }
            let body = try? await tab.web.evaluateJavaScript("document.body.innerText")
            return (body as? String)?.contains(text) == true
        }
    }

    private func waitUntil(_ what: String, _ done: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if await done() {
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("never: \(what)")
        throw NSError(domain: "TabNavigationTests", code: 1)
    }
}
