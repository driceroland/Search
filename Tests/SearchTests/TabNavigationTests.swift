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

    private func show(_ text: String, in tab: Search.Tab, at address: String) async throws {
        tab.web.loadHTMLString("<html><body><h1>\(text)</h1></body></html>", baseURL: URL(string: address))
        try await waitUntil("\"\(text)\" loaded") {
            guard !tab.web.isLoading, !tab.nav.loading else { return false }
            let body = try? await tab.web.evaluateJavaScript("document.body.innerText")
            return (body as? String)?.contains(text) == true
        }
    }

    private func waitUntil(_ what: String, _ done: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if await done() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("never: \(what)")
        throw NSError(domain: "TabNavigationTests", code: 1)
    }
}
