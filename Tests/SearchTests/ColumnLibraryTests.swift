import AppKit
import XCTest
@testable import Search

/// Bookmarks and Downloads over the column's rows (ColumnLibrary): each off
/// unless asked for, each button bringing and taking away its own sheet, and
/// a step past the first space going Bookmarks, then Downloads, and back
/// the same way. On the model only: no window is ever shown.
@MainActor
final class ColumnLibraryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = ["sidebar", "downloads.open", "bookmarks.open"]
    private var saved: [(String, Any?)] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
    }

    override func tearDown() async throws {
        for (key, value) in saved { Store.settings.set(value, forKey: key) }
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "a window was shown")
    }

    private func browser(downloads: Bool, bookmarks: Bool) -> Browser {
        let browser = Browser(record: WindowRecord())
        browser.prefs.sidebar = true
        browser.prefs.downloadsOpening = downloads ? .column : .tab
        browser.prefs.bookmarksOpening = bookmarks ? .column : .button
        return browser
    }

    func testOffUnlessAskedFor() {
        Store.settings.removeObject(forKey: "bookmarks.open")
        XCTAssertEqual(Preferences().bookmarksOpening, .button)
        let browser = browser(downloads: false, bookmarks: false)
        XCTAssertFalse(browser.libraryHas(.downloads))
        XCTAssertFalse(browser.libraryHas(.bookmarks))
        XCTAssertFalse(browser.libraryStep(-1, atFirstSpace: true), "the swipe is the spaces' own")
        browser.toggleBookmarks()
        XCTAssertNil(browser.library)
        XCTAssertTrue(browser.bookmarksOpen, "the list under the button, as before")
    }

    func testOnlyInTheColumnInSight() {
        let browser = browser(downloads: true, bookmarks: true)
        XCTAssertTrue(browser.libraryHas(.bookmarks))
        browser.folded = true
        XCTAssertFalse(browser.libraryHas(.bookmarks))
        // Slid out over the page, as the column hidden until the pointer
        // is at its edge always is: in sight.
        browser.peeking = true
        XCTAssertTrue(browser.libraryHas(.bookmarks))
        browser.peeking = false
        browser.folded = false
        browser.prefs.sidebar = false
        XCTAssertFalse(browser.libraryHas(.downloads))
        // No column for the sheet: Downloads in their tab.
        browser.showDownloads()
        XCTAssertNil(browser.library)
        XCTAssertTrue(browser.hoarding)
    }

    func testEachButtonItsOwnSheet() {
        let browser = browser(downloads: true, bookmarks: true)
        browser.toggleBookmarks()
        XCTAssertEqual(browser.library, .bookmarks)
        XCTAssertFalse(browser.bookmarksOpen, "no list under the button too")
        browser.showDownloads(toggles: true)
        XCTAssertEqual(browser.library, .downloads)
        // ⇧⌘J only ever shows.
        browser.showDownloads()
        XCTAssertEqual(browser.library, .downloads)
        browser.showDownloads(toggles: true)
        XCTAssertNil(browser.library)
        XCTAssertFalse(browser.hoarding, "never a tab as well")
    }

    func testStepsPastTheFirstSpaceAndBack() {
        let browser = browser(downloads: true, bookmarks: true)
        XCTAssertFalse(browser.libraryStep(-1, atFirstSpace: false), "from another space, the space before")
        XCTAssertFalse(browser.libraryStep(1, atFirstSpace: true), "toward the spaces: theirs")
        XCTAssertTrue(browser.libraryStep(-1, atFirstSpace: true))
        XCTAssertEqual(browser.library, .bookmarks)
        XCTAssertTrue(browser.libraryStep(-1, atFirstSpace: true))
        XCTAssertEqual(browser.library, .downloads)
        XCTAssertTrue(browser.libraryStep(-1, atFirstSpace: true), "nothing further, still the sheets'")
        XCTAssertEqual(browser.library, .downloads)
        XCTAssertTrue(browser.libraryStep(1, atFirstSpace: true))
        XCTAssertEqual(browser.library, .bookmarks)
        XCTAssertTrue(browser.libraryStep(1, atFirstSpace: true))
        XCTAssertNil(browser.library)
    }

    func testBookmarksInATab() {
        let browser = browser(downloads: false, bookmarks: false)
        browser.prefs.bookmarksOpening = .tab
        browser.toggleBookmarks()
        XCTAssertTrue(browser.bookmarking)
        XCTAssertFalse(browser.bookmarksOpen)
        browser.toggleBookmarks()
        XCTAssertFalse(browser.bookmarking)
    }

    func testEitherAlone() {
        let downloads = browser(downloads: true, bookmarks: false)
        XCTAssertTrue(downloads.libraryStep(-1, atFirstSpace: true))
        XCTAssertEqual(downloads.library, .downloads)
        XCTAssertTrue(downloads.libraryStep(1, atFirstSpace: true))
        XCTAssertNil(downloads.library)

        let bookmarks = browser(downloads: false, bookmarks: true)
        XCTAssertTrue(bookmarks.libraryStep(-1, atFirstSpace: true))
        XCTAssertEqual(bookmarks.library, .bookmarks)
        XCTAssertTrue(bookmarks.libraryStep(-1, atFirstSpace: true))
        XCTAssertEqual(bookmarks.library, .bookmarks)
        // Downloads, not in the sidebar, where the setting says.
        bookmarks.prefs.downloadsOpening = .popover
        bookmarks.showDownloads(toggles: true)
        XCTAssertTrue(bookmarks.downloadsHanging)
        XCTAssertEqual(bookmarks.library, .bookmarks)
    }
}
