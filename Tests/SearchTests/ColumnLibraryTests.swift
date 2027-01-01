import AppKit
import SwiftUI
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

    func testGoesWhenNoLongerInTheColumn() {
        let more = ["sidebar.icons"]
        let kept = more.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in kept { Store.settings.set(value, forKey: key) } }
        let browser = browser(downloads: true, bookmarks: true)
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

        // Open Downloads back to a tab, Downloads up.
        browser.showDownloads()
        browser.prefs.downloadsOpening = .tab
        settle()
        XCTAssertNil(browser.library, "no rows left undrawn over an empty column")
        browser.prefs.downloadsOpening = .column
        settle()
        XCTAssertNil(browser.library, "not back with the setting")

        // The column to icons.
        browser.toggleBookmarks()
        browser.prefs.sideIcons = true
        settle()
        XCTAssertNil(browser.library)
        browser.prefs.sideIcons = false

        // The tabs to the top and back.
        browser.toggleBookmarks()
        browser.prefs.sidebar = false
        settle()
        XCTAssertNil(browser.library)
        browser.prefs.sidebar = true
        settle()
        XCTAssertNil(browser.library)

        // Another setting leaves it up.
        browser.toggleBookmarks()
        browser.prefs.bookmarksOpening = .column
        browser.prefs.downloadsOpening = .popover
        settle()
        XCTAssertEqual(browser.library, .bookmarks)
    }

    func testAnotherTabBringsTheSpaceBack() throws {
        let browser = browser(downloads: true, bookmarks: true)
        let first = browser.newTab()
        browser.activeID = first.id
        browser.toggleBookmarks()
        // A tab opened behind: the page stays, for the next.
        browser.open(URL(string: "https://example.com/")!, foreground: false, from: first)
        XCTAssertEqual(browser.library, .bookmarks)
        XCTAssertEqual(browser.activeID, first.id)
        // ⌘T, ⌘1–⌘9, ⌃Tab or a link from another app: another tab in front.
        let other = try XCTUnwrap(browser.tabs.first { $0.id != first.id })
        browser.activeID = other.id
        XCTAssertNil(browser.library)
        browser.showDownloads()
        browser.open(URL(string: "https://example.org/")!, foreground: true, from: other)
        XCTAssertNil(browser.library)
    }

    /// Pictures of the column for a review: a space, then Bookmarks, then
    /// Downloads, light and dark, from made-up tabs, bookmarks and files.
    /// Only with SEARCH_LIBRARY_SHOTS naming a folder to put them in.
    func testPicturesForAReview() throws {
        guard let folder = ProcessInfo.processInfo.environment["SEARCH_LIBRARY_SHOTS"] else {
            throw XCTSkip("SEARCH_LIBRARY_SHOTS names no folder")
        }
        let more = ["sidebar.position", "sidebar.hides", "spaces", "spaces.buttons"]
        let kept = more.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in kept { Store.settings.set(value, forKey: key) } }

        let browser = browser(downloads: true, bookmarks: true)
        browser.prefs.sidePosition = .left
        browser.prefs.sideHides = false
        browser.prefs.usesSpaces = true
        browser.prefs.spaceButtons = true
        browser.welcoming = false
        browser.folded = false
        for name in ["Work", "Home"] { browser.addSpace(named: name) }
        browser.switchSpace(index: 1)
        // The switch lands a moment later, and a page closes when it does.
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let pages = [("Search · GitHub", "https://github.com/driceroland/Search"),
                     ("Apple", "https://www.apple.com/"),
                     ("Wikipedia", "https://en.wikipedia.org/")]
        browser.tabs.last?.restore(url: URL(string: "https://www.example.com/")!, title: "Example Domain")
        for (title, address) in pages {
            let tab = Tab(space: browser.spaceID)
            tab.restore(url: URL(string: address)!, title: title)
            browser.insert(tab, at: browser.tabs.count)
        }

        let marks = browser.bookmarks
        let saved = marks.roots.compactMap(\.address)
        for (title, address) in [("Hacker News", "https://news.ycombinator.com/"), ("Swift Forums", "https://forums.swift.org/"),
                                 ("MDN Web Docs", "https://developer.mozilla.org/")] where !saved.contains(URL(string: address)!) {
            marks.add(URL(string: address)!, title: title)
        }

        let files = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: files); browser.loot.forgetAll() }
        browser.loot.forgetAll()
        for name in ["Search.dmg", "report.pdf", "photo.jpg"] {
            let file = files.appendingPathComponent(name)
            FileManager.default.createFile(atPath: file.path, contents: Data())
            browser.loot.add(Keep(name: name, from: "example.com", path: file.path, date: Date()))
        }

        let width = Double(browser.prefs.columnWidth), height = 420.0
        for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (name, page) in [("space", nil), ("bookmarks", ColumnLibrary.bookmarks), ("downloads", .downloads)] {
                browser.library = page
                let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(width: width, height: height))
                host.frame = NSRect(x: 0, y: 0, width: width, height: height)
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: picture)
                try picture.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(look).png"))
                window.contentView = nil
            }
        }
        browser.library = nil
    }
}
