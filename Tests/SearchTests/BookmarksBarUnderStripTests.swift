import AppKit
import SwiftUI
import XCTest
@testable import Search

/// With the tabs across the top, the bookmarks bar sits under their strip,
/// not over it (#2325, #2331, #2345, #2376, #2393, #2413). The row above the
/// page's change (1.0.27) named the band a column hidden for good keeps at
/// the window's edge `band`, as the strip's own was named, and the bar under
/// it took the new one, nought there, and was drawn at the window's top over
/// the tabs and the window's buttons. Checked in a window, in full screen,
/// with the window buttons beside the tabs there, with the menu bar brought
/// down, and with the shorter strip. Beside the column, which has no strip,
/// the bar stays at the top. A window off every screen: nothing is seen.
@MainActor
final class BookmarksBarUnderStripTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    private struct Case {
        var sidebar = false
        var compact = false
        var fullScreen = false
        var lightsInFullScreen = false
        var reveal: CGFloat = 0
    }

    /// The bar's bookmarks as laid out in a window, each from the window's
    /// top, with the strip's height and what the menu bar pushed down.
    private func laidOut(_ setup: Case) async throws -> (tops: [CGFloat], strip: CGFloat, push: CGFloat) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.sidebar, prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.bookmarksIconsOnly,
                     prefs.addressLine, prefs.showsAddress, prefs.compactStrip, prefs.lightsInFullScreen)
        prefs.sidebar = setup.sidebar
        prefs.bookmarksBar = true
        prefs.bookmarksNewTabOnly = false
        prefs.bookmarksIconsOnly = true
        // As reported: no address above the page, nor in the strip.
        prefs.addressLine = false
        prefs.showsAddress = false
        prefs.compactStrip = setup.compact
        prefs.lightsInFullScreen = setup.lightsInFullScreen
        let browser = Browser(record: WindowRecord())
        browser.fullScreen = setup.fullScreen
        browser.revealInset = setup.reveal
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
            browser.revealInset = 0
            browser.fullScreen = false
            browser.closeAll()
            (prefs.sidebar, prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.bookmarksIconsOnly,
             prefs.addressLine, prefs.showsAddress, prefs.compactStrip, prefs.lightsInFullScreen) = saved
        }
        for mark in marks { Bench.barFrames[mark.id] = nil }
        try await settle()
        window.contentView?.layoutSubtreeIfNeeded()
        try await settle()
        let tops = try marks.map { try XCTUnwrap(Bench.barFrames[$0.id], "\($0.title) laid out on the bar").minY }
        return (tops, Metrics.strip, browser.revealPush)
    }

    private func assertUnderTheStrip(_ setup: Case, _ what: String) async throws {
        let (tops, strip, push) = try await laidOut(setup)
        XCTAssertGreaterThan(strip, BookmarksBar.height / 2, "\(what): the strip has a height to go under")
        for top in tops {
            XCTAssertGreaterThanOrEqual(top, push + strip - 0.5, "\(what): a bookmark on the bar starts below the tabs' strip, not over it")
            XCTAssertLessThan(top, push + strip + BookmarksBar.height, "\(what): and within the bar's own height under it")
        }
    }

    func testWithTheTabsAcrossTheTopTheBarIsUnderTheirStrip() async throws {
        try await assertUnderTheStrip(Case(), "in a window")
    }

    func testUnderTheShorterStripToo() async throws {
        try await assertUnderTheStrip(Case(compact: true), "shorter strip")
    }

    func testUnderTheStripInFullScreen() async throws {
        try await assertUnderTheStrip(Case(fullScreen: true), "full screen")
    }

    func testUnderTheStripWithTheWindowButtonsBesideTheTabsInFullScreen() async throws {
        try await assertUnderTheStrip(Case(fullScreen: true, lightsInFullScreen: true), "full screen, buttons beside the tabs")
    }

    func testUnderTheStripWithTheMenuBarDownInFullScreen() async throws {
        try await assertUnderTheStrip(Case(fullScreen: true, lightsInFullScreen: true, reveal: 24),
                                      "full screen, menu bar down")
    }

    func testBesideTheColumnTheBarStaysAtTheTop() async throws {
        let (tops, _, _) = try await laidOut(Case(sidebar: true))
        for top in tops {
            XCTAssertLessThan(top, BookmarksBar.height, "with no strip above it, the bar is at the window's top")
        }
    }
}
