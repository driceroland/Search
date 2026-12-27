import AppKit
import XCTest
@testable import Search

/// The tab already on a page (OpenTab.swift): one set of rules for a link
/// from another app, the address field from any app and sidebar bookmarks.
@MainActor
final class OpenTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: - Which tab has the page

    func testTheTabInFrontFirst() throws {
        let server = try LocalPageServer(["/": .init(type: "text/html", body: "<title>Page</title>")])
        defer { server.stop() }
        withWindow { browser in
            let first = browser.newTab()
            first.restore(url: server.url("/"), title: "One")
            let second = browser.newTab()
            second.restore(url: server.url("/"), title: "Two")
            browser.select(second)
            XCTAssertTrue(browser.openTab(for: server.url("/")) === second)
            browser.select(first)
            XCTAssertTrue(browser.openTab(for: server.url("/")) === first)
        }
    }

    /// A private tab is signed in as nobody and kept apart, a script's tab
    /// is never selected for you, and a pin the window leaves out isn't there.
    func testNeverAPrivateTabAScriptsTabOrAPinTheWindowLeavesOut() throws {
        let server = try LocalPageServer(["/": .init(type: "text/html", body: "<title>Page</title>")])
        defer { server.stop() }
        let page = server.url("/")
        withWindow { browser in
            let other = browser.newTab()
            other.restore(url: address("https://example.com/other"), title: "Other")
            browser.newShyTab().restore(url: page, title: "Private")
            browser.benchOpen(page)
            browser.select(other)
            XCTAssertNil(browser.openTab(for: page))

            let pinned = browser.newTab()
            pinned.restore(url: page, title: "Pinned")
            browser.pin(pinned)
            defer { browser.unpin(pinned) }
            browser.select(other)
            XCTAssertTrue(browser.openTab(for: page) === pinned)
            browser.pinless = true
            defer { browser.pinless = false }
            XCTAssertNil(browser.openTab(for: page))
        }
    }

    /// The tab a page was opened in, redirected since, is that page's.
    func testTheTabARedirectTookAway() throws {
        let server = try LocalPageServer([
            "/start": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": "/end"]),
            "/end": .init(type: "text/html", body: "<title>End</title>"),
        ])
        defer { server.stop() }
        withWindow { browser in
            let tab = browser.open(server.url("/start"), foreground: false)
            wait(until: { tab.title == "End" })
            XCTAssertEqual(tab.address?.path, "/end")
            XCTAssertTrue(browser.openTab(for: server.url("/start")) === tab)
        }
    }

    // MARK: -

    private func address(_ text: String) -> URL { URL(string: text)! }

    /// A window registered as open, its tabs and session gone after `body`.
    /// Links from other apps neither in a small window nor asking which space.
    private func withWindow(_ body: (Browser) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        Browsers.register(browser)
        let prefs = browser.prefs
        let saved = (prefs.littleLinks, prefs.asksSpaceForLinks, prefs.privateTabsInSeparateWindow)
        defer {
            browser.closeAll()
            // An empty session, so the next window doesn't open these again.
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
            Browsers.discard(browser)
            browser.window = nil
            (prefs.littleLinks, prefs.asksSpaceForLinks, prefs.privateTabsInSeparateWindow) = saved
        }
        prefs.littleLinks = false
        prefs.asksSpaceForLinks = false
        prefs.privateTabsInSeparateWindow = false
        try body(browser)
    }

    private func wait(until done: () -> Bool, seconds: TimeInterval = 5) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
}
