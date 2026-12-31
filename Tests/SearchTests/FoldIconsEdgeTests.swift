import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Idea 1604: with ⌘S making the column icons only and Only ⌘S brings the
/// folded column back off, the pointer at the window's edge did nothing: the
/// column was icons, not folded, and only a folded column was watched. Now
/// the pointer on the icons opens them with their titles over the page,
/// which stays where the icons leave it, and they go back to icons once the
/// pointer leaves. The tiles, the pinned squares and the bookmarks keep
/// their places as the titles come, so a hand on one stays on it. With both
/// switches off, ⌘S folds the column and the edge brings it out, as before.
@MainActor
final class FoldIconsEdgeTests: XCTestCase {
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

    private func set(foldsToIcons: Bool, staysPut: Bool) -> (Preferences, Browser) {
        let prefs = Shared.prefs
        let previous = (prefs.tabsLayout, prefs.sideHides, prefs.foldsToIcons, prefs.narrowsToIcons,
                        prefs.iconsTurnedByFold, prefs.foldStaysPut)
        restore = {
            prefs.iconsOpened = false
            prefs.foldsToIcons = false
            (prefs.tabsLayout, prefs.sideHides, prefs.narrowsToIcons) = (previous.0, previous.1, previous.3)
            prefs.iconsTurnedByFold = previous.4
            prefs.foldsToIcons = previous.2
            prefs.foldStaysPut = previous.5
        }
        prefs.foldsToIcons = false
        prefs.iconsTurnedByFold = false
        prefs.narrowsToIcons = false
        prefs.sideHides = false
        prefs.tabsLayout = .left
        prefs.foldsToIcons = foldsToIcons
        prefs.foldStaysPut = staysPut
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.folded = false
        return (prefs, browser)
    }

    func testIconsByCommandSOpenFromTheEdge() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        XCTAssertFalse(prefs.edgeOpensIcons, "titles: nothing to open")
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        XCTAssertFalse(browser.folded, "⌘S made icons, it didn't fold")
        XCTAssertTrue(prefs.edgeOpensIcons, "the edge opens them")
        let icons = prefs.columnWidth
        prefs.iconsOpened = true
        XCTAssertFalse(prefs.iconColumn, "opened, the column has its titles")
        XCTAssertGreaterThan(prefs.columnWidth, icons)
        XCTAssertEqual(prefs.laidColumnWidth, icons, "the page stays where the icons leave it")
    }

    func testCommandSWhileOpenGivesTheTitlesForGood() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        browser.toggleFold()
        prefs.iconsOpened = true
        browser.toggleFold()
        XCTAssertFalse(prefs.iconsOpened)
        XCTAssertFalse(prefs.sideIcons)
        XCTAssertEqual(prefs.laidColumnWidth, prefs.columnWidth, "the page beside the titles again")
    }

    func testOnlyCommandSKeepsTheIconsShut() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: true)
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        XCTAssertFalse(prefs.edgeOpensIcons)
    }

    func testIconsChosenInSettingsAreNotOpened() {
        let (prefs, _) = set(foldsToIcons: true, staysPut: false)
        prefs.tabsLayout = .icons
        XCTAssertFalse(prefs.edgeOpensIcons, "a layout chosen, not ⌘S's")
    }

    func testBothOffFoldsAndTheEdgeIsWatched() {
        let (prefs, browser) = set(foldsToIcons: false, staysPut: false)
        browser.toggleFold()
        let folded = expectation(description: "folded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { folded.fulfill() }
        wait(for: [folded], timeout: 2)
        XCTAssertTrue(browser.folded, "⌘S folds the column away")
        XCTAssertFalse(prefs.edgeOpensIcons)
        XCTAssertTrue(Fold.edgeWatched(sidebar: prefs.sidebar, hides: prefs.sideHides,
                                       staysPut: prefs.foldStaysPut, peeking: browser.peeking))
    }

    func testTheEdgeOpensAndThePointerOverTheColumnKeepsIt() {
        // Shut: anywhere on the icons, not only the edge itself, and not with
        // the button held.
        XCTAssertTrue(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 0, holding: false))
        XCTAssertTrue(Fold.iconsOpen(opened: false, over: true, distance: 30, width: 52, pressed: 0, holding: false),
                      "on a tile: the titles are what the pointer went there for")
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: true, distance: 60, width: 52, pressed: 0, holding: false),
                       "past the icons, over the page")
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 1, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: false, distance: 2, width: 52, pressed: 0, holding: false))
        // Open: as long as the pointer is over the titles' width.
        XCTAssertTrue(Fold.iconsOpen(opened: true, over: true, distance: 200, width: 240, pressed: 0, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: true, over: true, distance: 260, width: 240, pressed: 0, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: true, over: false, distance: 100, width: 240, pressed: 0, holding: false))
        XCTAssertTrue(Fold.iconsOpen(opened: true, over: false, distance: 400, width: 240, pressed: 0, holding: true),
                      "a popover of the column's holds it")
    }

    /// The titles come over the page without the tiles moving: a hand on a
    /// tile stays on it as they open (idea 1604).
    func testTheTitlesOpenWithoutMovingWhatIsOnScreen() async throws {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: prefs.columnWidth, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: prefs))
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        let icons = IconTiles.frames
        XCTAssertFalse(icons.isEmpty, "the tiles are drawn")
        prefs.iconsOpened = true
        try await Task.sleep(for: .milliseconds(500))
        let titled = IconTiles.frames
        for (id, frame) in icons {
            let now = try XCTUnwrap(titled[id], "the tile is still the tile")
            XCTAssertEqual(now.minX, frame.minX, accuracy: 0.5, "in the same place across")
            XCTAssertEqual(now.minY, frame.minY, accuracy: 0.5, "and down the column")
            XCTAssertEqual(now.size, frame.size, "the same tile")
        }
        prefs.iconsOpened = false
    }

    /// With a square pin, a listed pin, a split and a bookmark in the column,
    /// the titles come without the tiles moving down it: the tiles' own
    /// places are checked, and `SEARCH_ICONS_OPEN_PNG=<folder>` writes the
    /// column before and after for the eye (the pins and the bookmark too).
    func testTheTitlesComeOverPinsSplitsAndBookmarks() async throws {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        prefs.listsPins = true
        prefs.splitView = true
        prefs.bookmarksBar = true
        prefs.bookmarksInSidebar = true
        defer {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            for root in browser.bookmarks.roots { browser.bookmarks.remove(root.id) }
            prefs.listsPins = false
            prefs.splitView = false
            prefs.bookmarksBar = false
            prefs.bookmarksInSidebar = false
        }
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(word)")!, title: word)
        }
        browser.pin(browser.tabs[0])
        browser.pin(browser.tabs[1], listed: true)
        browser.pair(browser.tabs[3], with: browser.tabs[2], onLeft: false)
        // A folder of pins and a group, their names beside their letters.
        let was = (prefs.pinFolders, prefs.usesTabGroups)
        prefs.pinFolders = true
        prefs.usesTabGroups = true
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "https://example.com/five")!, title: "five")
        let folder = browser.newPinFolder(named: "Work", rename: false)
        browser.renameTabGroup(browser.addTabGroup(containing: browser.tabs.last!), to: "Reading")
        defer {
            if let folder { browser.deletePinFolder(folder) }
            (prefs.pinFolders, prefs.usesTabGroups) = was
        }
        _ = browser.bookmarks.add(URL(string: "https://example.com/marked")!, title: "Marked")
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        // Room for the titles as they open: the column leads in it.
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 320, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HStack(spacing: 0) {
            SideBar(browser: browser, prefs: prefs)
            Spacer(minLength: 0)
        })
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(600))
        let tiles = IconTiles.frames
        XCTAssertFalse(tiles.isEmpty, "the tiles are drawn")
        try dumpIfAsked(window, "icons")
        prefs.iconsOpened = true
        try await Task.sleep(for: .milliseconds(600))
        try dumpIfAsked(window, "opened")
        for (id, frame) in tiles {
            let now = try XCTUnwrap(IconTiles.frames[id], "the tile is still the tile")
            XCTAssertEqual(now.minY, frame.minY, accuracy: 0.5, "the tile keeps its place down the column")
        }
        prefs.iconsOpened = false
    }

    /// The column as it is drawn, for the eye: `SEARCH_ICONS_OPEN_PNG`.
    private func dumpIfAsked(_ window: NSWindow, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SEARCH_ICONS_OPEN_PNG"],
              let host = window.contentView else { return }
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }
}
