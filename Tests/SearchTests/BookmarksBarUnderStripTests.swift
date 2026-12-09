import AppKit
import SwiftUI
import XCTest
@testable import Search

/// With the tabs across the top, the bookmarks bar sits under their strip,
/// not over it (#2325). The row above the page's change (1.0.27) named the
/// band a column hidden for good keeps at the window's edge `band`, as the
/// strip's own was named, and the bar under it took the new one, nought
/// there, and was drawn at the window's top over the tabs. Beside the
/// column, which has no strip, the bar stays at the top. A window off every
/// screen: nothing is seen.
@MainActor
final class BookmarksBarUnderStripTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    /// The bar's bookmarks as laid out in a window of `browser`, each from
    /// the window's top.
    private func laidOut(sidebar: Bool) async throws -> (tops: [CGFloat], strip: CGFloat) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.sidebar, prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.bookmarksIconsOnly,
                     prefs.addressLine, prefs.showsAddress)
        prefs.sidebar = sidebar
        prefs.bookmarksBar = true
        prefs.bookmarksNewTabOnly = false
        prefs.bookmarksIconsOnly = true
        // As reported: no address above the page, nor in the strip.
        prefs.addressLine = false
        prefs.showsAddress = false
        let browser = Browser(record: WindowRecord())
        let marks = ["one", "two", "three"].compactMap {
            browser.bookmarks.add(URL(string: "https://\($0).example/")!, title: $0)
        }
        XCTAssertEqual(marks.count, 3)
        browser.tabs.first?.restore(url: URL(string: "about:blank#bar")!, title: "Tab")
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 640),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderFrontRegardless()
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            for mark in marks { browser.bookmarks.remove(mark.id) }
            browser.closeAll()
            (prefs.sidebar, prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.bookmarksIconsOnly,
             prefs.addressLine, prefs.showsAddress) = saved
        }
        for mark in marks { Bench.barFrames[mark.id] = nil }
        try await settle()
        window.contentView?.layoutSubtreeIfNeeded()
        try await settle()
        let tops = try marks.map { try XCTUnwrap(Bench.barFrames[$0.id], "\($0.title) laid out on the bar").minY }
        return (tops, Metrics.strip)
    }

    func testWithTheTabsAcrossTheTopTheBarIsUnderTheirStrip() async throws {
        let (tops, strip) = try await laidOut(sidebar: false)
        for top in tops {
            XCTAssertGreaterThanOrEqual(top, strip, "a bookmark on the bar starts below the tabs' strip, not over it")
            XCTAssertLessThan(top, strip + BookmarksBar.height, "and within the bar's own height under it")
        }
    }

    func testBesideTheColumnTheBarStaysAtTheTop() async throws {
        let (tops, _) = try await laidOut(sidebar: true)
        for top in tops {
            XCTAssertLessThan(top, BookmarksBar.height, "with no strip above it, the bar is at the window's top")
        }
    }
}
