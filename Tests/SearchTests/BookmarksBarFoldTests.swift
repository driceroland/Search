import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The bookmarks bar with the column folded away (⌘S): it goes with the
/// tabs, unless the address has its row above the page, which stays, and
/// then the bar stays under it. Reported by email: the bar was switched on
/// and never showed, under an address row with the column folded.
@MainActor
final class BookmarksBarFoldTests: XCTestCase {
    private var browser: Browser?
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        browser?.closeAll()
        restore?()
        try await super.tearDown()
    }

    /// With the tabs across the top, the bar covered the tabs and the
    /// spaces button even though the page left room for both rows (#2413).
    func testTheBarSitsBelowBothHeightsOfTopTabs() throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.sidebar, prefs.compactStrip, prefs.bookmarksBar, prefs.bookmarksNewTabOnly)
        restore = {
            (prefs.sidebar, prefs.compactStrip, prefs.bookmarksBar, prefs.bookmarksNewTabOnly) = saved
        }
        prefs.sidebar = false
        prefs.bookmarksBar = true
        prefs.bookmarksNewTabOnly = false
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        let folder = browser.bookmarks.insert(.folder("Reading", []), into: nil, at: 0)
        defer {
            browser.bookmarks.remove(folder.id)
            Bench.barFrames[folder.id] = nil
        }

        for compact in [false, true] {
            prefs.compactStrip = compact
            let host = NSHostingView(rootView: ContentView(browser: browser))
            host.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
            host.layoutSubtreeIfNeeded()
            let frame = try XCTUnwrap(Bench.barFrames[folder.id])
            XCTAssertEqual(frame.midY, Metrics.strip + BookmarksBar.height / 2, accuracy: 1)
        }
    }

    func testTheBarStaysUnderTheAddressRowWhenFolded() {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.addressLine, prefs.addressPlace, prefs.sidebar)
        restore = {
            (prefs.bookmarksBar, prefs.bookmarksNewTabOnly, prefs.addressLine, prefs.addressPlace, prefs.sidebar) = previous
        }
        prefs.sidebar = true
        prefs.bookmarksBar = true
        prefs.bookmarksNewTabOnly = false
        let browser = Browser(record: WindowRecord())
        self.browser = browser

        // No row above the page: folded, the bar goes with the tabs.
        prefs.addressLine = false
        browser.folded = false
        XCTAssertTrue(browser.bookmarksBarForTab)
        browser.folded = true
        XCTAssertFalse(browser.bookmarksBarForTab, "folded with no row above the page: the bar goes with the tabs")

        // The address in its row above the page: it stays, and the bar under it.
        prefs.addressLine = true
        prefs.addressPlace = .page
        XCTAssertTrue(prefs.toolbar)
        XCTAssertTrue(browser.bookmarksBarForTab, "folded under the address row: the bar stays")
        browser.folded = false
        XCTAssertTrue(browser.bookmarksBarForTab)

        // Switched off, it is off either way.
        prefs.bookmarksBar = false
        browser.folded = true
        XCTAssertFalse(browser.bookmarksBarForTab)
    }
}
