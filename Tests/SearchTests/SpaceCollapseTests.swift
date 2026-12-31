import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The chevron beside a space's name: open unless folded, kept per space on
/// this Mac, hidden from sync and export, and the column's bookmarks, pinned
/// squares, rows, folders and preview map folding with it.
@MainActor
final class SpaceCollapseTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: - stored

    /// A list from before the chevron reads open, and is written without the
    /// field; a folded space round-trips. Sync carries none of it, and a
    /// space arriving from another Mac starts open, keeping this Mac's fold.
    func testOpenByDefaultAndKeptOnThisMacOnly() throws {
        let old = #"[{"id":"00000000-0000-0000-0000-000000000001","name":"Personal","colour":0}]"#
        let decoded = try JSONDecoder().decode([Space].self, from: Data(old.utf8))
        XCTAssertNil(decoded[0].collapsed, "open, as before the chevron")
        let written = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        XCTAssertFalse(written.contains("collapsed"), written)

        var work = Space(id: UUID(), name: "Work", colour: 1)
        XCTAssertNil(work.collapsed, "open unless folded")
        work.collapsed = true
        let back = try JSONDecoder().decode(Space.self, from: JSONEncoder().encode(work))
        XCTAssertEqual(back.collapsed, true)

        let items = SyncItems.spaces([work])
        XCTAssertFalse(items.values.contains { $0.contains("collapsed") }, "a fold never goes up: \(items)")
        let kept = SyncItems.applySpaces(items, to: [work], profile: Profile.personalID, home: Space.firstID)
        XCTAssertEqual(kept.first { $0.id == work.id }?.collapsed, true, "this Mac's fold stays")
        let fresh = SyncItems.applySpaces(items, to: [Space.first()], profile: Profile.personalID, home: Space.firstID)
        XCTAssertNil(fresh.first { $0.id == work.id }?.collapsed, "a space arriving from another Mac starts open")

        let bundle = SpacesExport.Bundle(profiles: [
            .init(name: "Personal", spaces: [SpacesExport.gather(work, rows: [])]),
        ])
        let json = String(decoding: SpacesExport.json(bundle), as: UTF8.self)
        XCTAssertFalse(json.contains("collapsed"), "a fold is not exported")
    }

    func testCollapseSettingIsOffByDefaultFindableAndOnlyWithSpaces() throws {
        let keys = [Preferences.collapseSpacePinsKey, "spaces", Preferences.spaceHeadingKey]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        XCTAssertFalse(prefs.collapseSpacePins, "off unless asked for")
        XCTAssertFalse(prefs.showsSpaceCollapse)
        let row = try XCTUnwrap(SettingsIndex.item("spaces.collapse"))
        XCTAssertEqual(row.title, "Enable Collapse & Expand of Space's Bookmarks & Pins")
        XCTAssertEqual(row.page, .spaces)
        XCTAssertTrue(SettingsIndex.find("collapse bookmarks pins").contains { $0.id == "spaces.collapse" })
        XCTAssertFalse(SettingsIndex.applies(row, prefs), "needs Spaces on")
        prefs.usesSpaces = true
        XCTAssertFalse(SettingsIndex.applies(row, prefs), "needs the space heading")
        XCTAssertEqual(SettingsIndex.needs(row, prefs), "Only with Space name above the tabs on")
        prefs.spaceHeading = true
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        prefs.collapseSpacePins = true
        XCTAssertTrue(Preferences().collapseSpacePins, "kept once turned on")
        XCTAssertTrue(prefs.showsSpaceCollapse)
        prefs.usesSpaces = false
        XCTAssertFalse(prefs.showsSpaceCollapse, "not without spaces")
    }

    /// Nothing is hidden where no chevron is drawn to bring it back, and a
    /// window that already leaves its pins out has nothing to fold.
    func testFoldsOnlyWhereTheChevronIsDrawn() {
        XCTAssertTrue(SideBar.foldable(asked: true, heading: true, bare: false, icons: false))
        XCTAssertFalse(SideBar.foldable(asked: false, heading: true, bare: false, icons: false))
        XCTAssertFalse(SideBar.foldable(asked: true, heading: false, bare: false, icons: false))
        XCTAssertFalse(SideBar.foldable(asked: true, heading: true, bare: true, icons: false))
        XCTAssertFalse(SideBar.foldable(asked: true, heading: true, bare: false, icons: true))
    }

    func testEachSpaceFoldsAndUnfoldsAndTheWindowFollows() throws {
        _ = NSApplication.shared
        let activation = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(activation) }
        let original = Spaces.read()
        let work = Space(id: UUID(), name: "Work", colour: 1)
        let play = Space(id: UUID(), name: "Play", colour: 2)
        Spaces.write(original + [work, play])
        defer { Spaces.write(original) }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }

        XCTAssertFalse(browser.isSpaceCollapsed(work.id), "open to start")
        XCTAssertFalse(browser.isSpaceCollapsed(play.id))
        browser.toggleSpaceCollapsed(work.id)
        XCTAssertTrue(browser.isSpaceCollapsed(work.id))
        XCTAssertFalse(browser.isSpaceCollapsed(play.id), "only the space it was pressed in")
        XCTAssertEqual(browser.spaces.first { $0.id == work.id }?.collapsed, true, "the window updates at once")
        XCTAssertEqual(Spaces.read().first { $0.id == work.id }?.collapsed, true)

        let second = Browser(record: WindowRecord())
        defer { second.closeAll() }
        XCTAssertTrue(second.isSpaceCollapsed(work.id), "a new window reads it back")
        XCTAssertFalse(second.isSpaceCollapsed(play.id))

        browser.toggleSpaceCollapsed(UUID())
        XCTAssertTrue(browser.isSpaceCollapsed(work.id), "an unknown space changes nothing")
        browser.toggleSpaceCollapsed(work.id)
        XCTAssertFalse(browser.isSpaceCollapsed(work.id))
        XCTAssertNil(Spaces.read().first { $0.id == work.id }?.collapsed, "opening goes back to absent, as before")
        let data = try Data(contentsOf: Store.file("spaces.json"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("collapsed"), "no field for an open space")
        XCTAssertFalse(browser.isSpaceCollapsed(play.id), "the other space stayed open throughout")
    }

    // MARK: - the column

    private func render(_ browser: Browser, width: CGFloat, height: CGFloat) async throws -> NSWindow {
        SideBar.drawnPinLines = []
        SideBar.drawnPinFrames = [:]
        SideBar.drawnPinTop = nil
        SideBar.measured = [:]
        SideBar.liveRows = [:]
        browser.mapScrolled = [:]
        let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs)
            .frame(width: width, height: height))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Until the height has stood still for a while: on a busy Mac the
        // first ones measured are from before the rows are all there.
        var last: CGFloat?
        var still = 0
        for _ in 0..<60 where still < 6 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(80))
            let needed = SideBar.measured["needed"]
            still = needed != nil && needed == last ? still + 1 : 0
            last = needed
        }
        host.layoutSubtreeIfNeeded()
        return window
    }

    private func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }

    /// Folding takes the bookmarks, the pinned rows and folders, the keep
    /// line and the pinned squares from the column and the swipe preview
    /// map, and leaves the loose tabs; opening brings them back at the same
    /// height.
    func testTheColumnAndPreviewFoldBookmarksAndPinsButKeepLooseTabs() async throws {
        _ = NSApplication.shared
        let activation = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.usesSpaces, prefs.spaceHeading, prefs.collapseSpacePins, prefs.sidebar, prefs.listsPins,
                        prefs.pinFolders, prefs.bookmarksBar, prefs.bookmarksInSidebar, prefs.bookmarksIconsOnly,
                        prefs.usesTabGroups, prefs.splitView, prefs.sharesPins, prefs.sideIcons, prefs.iconsOpened,
                        prefs.narrowsToIcons, prefs.narrowed, prefs.hidesNewTabRow)
        let original = Spaces.read()
        var windows: [NSWindow] = []
        var markIDs: [Bookmark.ID] = []
        var bookmarks: Bookmarks?
        var browsers: [Browser] = []
        defer {
            for window in windows {
                window.contentView = nil
                window.close()
            }
            if let bookmarks { for id in markIDs { bookmarks.remove(id) } }
            for browser in browsers {
                PinFolders.set(browser.spaceID, [], from: nil)
                for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
                browser.closeAll()
                Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: 0))
            }
            (prefs.usesSpaces, prefs.spaceHeading, prefs.collapseSpacePins, prefs.sidebar, prefs.listsPins,
             prefs.pinFolders, prefs.bookmarksBar, prefs.bookmarksInSidebar, prefs.bookmarksIconsOnly,
             prefs.usesTabGroups, prefs.splitView, prefs.sharesPins, prefs.sideIcons, prefs.iconsOpened,
             prefs.narrowsToIcons, prefs.narrowed, prefs.hidesNewTabRow) = previous
            Spaces.write(original)
            NSApp.setActivationPolicy(activation)
            FolderPeek.hide()
            SideBar.drawnPinLines = []
            SideBar.drawnPinFrames = [:]
            SideBar.drawnPinTop = nil
            SideBar.measured = [:]
            SideBar.liveRows = [:]
            try? await Task.sleep(for: .milliseconds(100))
        }

        prefs.usesSpaces = true
        prefs.spaceHeading = true
        prefs.collapseSpacePins = false
        prefs.sidebar = true
        prefs.listsPins = true
        prefs.pinFolders = true
        prefs.bookmarksBar = true
        prefs.bookmarksInSidebar = true
        prefs.bookmarksIconsOnly = false
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.sharesPins = false
        prefs.sideIcons = false
        prefs.iconsOpened = false
        prefs.narrowsToIcons = false
        prefs.narrowed = false
        prefs.hidesNewTabRow = false
        var space = Space(id: UUID(), name: "Folded Space", colour: 1)
        space.collapsed = true
        Spaces.write(original + [space])

        let browser = Browser(record: WindowRecord(space: space.id))
        browsers.append(browser)
        bookmarks = browser.bookmarks
        var made: [Search.Tab] = []
        for word in ["one", "two", "three", "four", "five", "six"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            let tab = try XCTUnwrap(browser.tabs.last)
            tab.restore(url: try XCTUnwrap(URL(string: "https://\(word).example/")), title: word)
            made.append(tab)
        }
        browser.pin(made[0])
        browser.pin(made[1], listed: true)
        browser.pin(made[2], listed: true)
        _ = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: made[2], rename: false))
        for n in 0..<5 {
            let url = try XCTUnwrap(URL(string: "https://fold-\(UUID().uuidString.lowercased()).example/\(n)"))
            let mark = try XCTUnwrap(browser.bookmarks.add(url, title: "Mark \(n)"))
            markIDs.append(mark.id)
        }
        browser.select(made[5])

        let width = browser.prefs.columnWidth
        let height: CGFloat = 240
        // The space is stored folded, but with the switch off nothing may
        // hide: there is no chevron to bring it back.
        let offWindow = try await render(browser, width: width, height: height)
        windows.append(offWindow)
        let expandedNeeded = try XCTUnwrap(SideBar.measured["needed"])
        XCTAssertTrue(SideBar.drawnPinLines.contains { $0.count >= 3 && "\($0[2])" == "Work" },
                      "the folder is drawn open while the switch is off: \(SideBar.drawnPinLines)")
        XCTAssertNotNil(SideBar.drawnPinFrames[made[2].id], "the pinned row is drawn open while the switch is off")
        XCTAssertNotNil(SideBar.drawnPinTop)
        let expandedPreview = try XCTUnwrap(browser.mapScrolled[browser.spaceID])
        XCTAssertGreaterThan(expandedPreview, 0, "the map has rows above the tab in front to scroll")
        close(offWindow)
        windows.removeAll { $0 === offWindow }
        try await Task.sleep(for: .milliseconds(100))

        prefs.collapseSpacePins = true
        XCTAssertTrue(prefs.showsSpaceCollapse)
        try await Task.sleep(for: .milliseconds(100))
        let foldedWindow = try await render(browser, width: width, height: height)
        windows.append(foldedWindow)
        XCTAssertTrue(SideBar.drawnPinLines.isEmpty, "no pinned rows or folders drawn")
        XCTAssertTrue(SideBar.drawnPinFrames.isEmpty)
        XCTAssertNil(SideBar.drawnPinTop)
        let foldedNeeded = try XCTUnwrap(SideBar.measured["needed"])
        XCTAssertLessThan(foldedNeeded, expandedNeeded, "bookmarks, pinned rows and the keep line are gone")
        let loose = CGFloat(browser.looseRow.count) * (prefs.sideRow + 2) + prefs.sideRow + 8
        XCTAssertEqual(foldedNeeded, loose, accuracy: 0.5, "only the loose tabs and the New tab row add up")
        XCTAssertTrue(browser.looseRow.contains { $0.id == made[5].id }, "the loose tab stays")
        let foldedPreview = try XCTUnwrap(browser.mapScrolled[browser.spaceID])
        XCTAssertLessThan(foldedPreview, expandedPreview, "the preview map hides them too")
        XCTAssertFalse(browser.squarePins.isEmpty, "the pins stay in the model")
        XCTAssertFalse(browser.listedPins.isEmpty)
        XCTAssertFalse(browser.pinFolders.isEmpty)
        close(foldedWindow)
        windows.removeAll { $0 === foldedWindow }
        try await Task.sleep(for: .milliseconds(100))

        browser.toggleSpaceCollapsed(browser.spaceID)
        XCTAssertFalse(browser.isSpaceCollapsed(browser.spaceID))
        try await Task.sleep(for: .milliseconds(100))
        let reopenedWindow = try await render(browser, width: width, height: height)
        windows.append(reopenedWindow)
        XCTAssertTrue(SideBar.drawnPinLines.contains { $0.count >= 3 && "\($0[2])" == "Work" },
                      "the folder comes back")
        XCTAssertNotNil(SideBar.drawnPinFrames[made[2].id], "the pinned row comes back")
        let reopenedNeeded = try XCTUnwrap(SideBar.measured["needed"])
        XCTAssertEqual(reopenedNeeded, expandedNeeded, accuracy: 0.5, "the column's height comes back as it was")
        close(reopenedWindow)
        windows.removeAll { $0 === reopenedWindow }
    }
}
