import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Find on Page looks in the peek while one is over the page, and goes back
/// to the page once it has gone (#2799).
@MainActor
final class PeekFindTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testFindLooksInThePeekInFront() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close(); browser.closeFind(); browser.closeAllPeeks(); browser.closeAll() }
        let host = NSHostingView(rootView: PeekLayer(browser: browser).frame(width: 1000, height: 700))
        window.contentView = host
        browser.window = window
        browser.welcoming = false
        browser.newsShowing = false
        let server = try LocalPageServer([
            "/page": .init(type: "text/html", body: "<!doctype html><title>page</title><p>orchid"),
            "/peek": .init(type: "text/html", body: "<!doctype html><title>peek</title><p>orchid orchid orchid"),
        ])
        defer { server.stop() }
        let tab = browser.benchOpen(server.url("/page"))
        browser.activeID = tab.id
        try await until("the page loads") { !tab.loading && tab.address?.path == "/page" }

        browser.openFind()
        browser.needle = "orchid"
        try await until("the page answers") { browser.findStatus == "1 of 1" }
        XCTAssertNil(field(in: host), "no peek: the bar is the page's")

        // Over the page, the peek is what the words are looked for in.
        browser.peek(server.url("/peek"), from: tab)
        let peek = try XCTUnwrap(browser.peekTab)
        XCTAssertNil(browser.findStatus, "the page's answer went with it")
        try await until("the peek loads") { !peek.loading && peek.address?.path == "/peek" }
        browser.look(forward: true)
        try await until("the peek answers") { browser.findStatus == "1 of 3" }
        browser.look(forward: true)
        try await until("the next one in the peek") { browser.findStatus == "2 of 3" }
        try await until("the bar is over the peek") { field(in: host) != nil }

        // Put away, the words are the page's again.
        browser.dismissPeek()
        try await until("the page answers again") { browser.findStatus == "1 of 1" }
        browser.closeFind()

        // Asked for with the peek up, from the start.
        browser.peek(server.url("/peek"), from: tab)
        let second = try XCTUnwrap(browser.peekTab)
        try await until("the second peek loads") { !second.loading && second.address?.path == "/peek" }
        browser.openFind()
        XCTAssertTrue(browser.finding)
        browser.needle = "orchid"
        try await until("the second peek answers") { browser.findStatus == "1 of 3" }
        browser.closeFind()
        XCTAssertFalse(browser.finding)
        XCTAssertNotNil(browser.peekTab, "closing find leaves the peek")
    }

    /// The find bar's text field, the only one the peeks' layer draws.
    private func field(in view: NSView) -> NSTextField? {
        if view is WKWebView { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { self.field(in: $0) }.first
    }

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<400 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("waited for: \(what)")
        throw CancellationError()
    }
}
