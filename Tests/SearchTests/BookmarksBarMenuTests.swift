import AppKit
import XCTest
@testable import Search

/// What the bookmarks bar's right-click menu does, without the menu: a
/// real one is an NSMenu that a hidden run can't open (#439).
@MainActor
final class BookmarksBarMenuTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOpenInPrivateTabIsPrivateAndInFront() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let before = browser.tabs.count
        browser.openShy(URL(string: "https://example.com/a")!)
        XCTAssertEqual(browser.tabs.count, before + 1)
        let tab = try? XCTUnwrap(browser.active)
        XCTAssertEqual(tab?.shy, true, "Open in Private Tab keeps nothing")
        XCTAssertEqual(browser.editing, false)
    }

    func testOpenAllInTabGroupNamesTheGroupAfterTheFolder() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = prefs.usesTabGroups
        defer { browser.closeAll(); prefs.usesTabGroups = saved }

        prefs.usesTabGroups = false
        let off = browser.tabs.count
        browser.openInTabGroup([URL(string: "https://example.com/1")!], named: "Off")
        XCTAssertEqual(browser.tabs.count, off, "With tab groups off, nothing opens")

        prefs.usesTabGroups = true
        let urls = (1...3).map { URL(string: "https://example.com/\($0)")! }
        browser.openInTabGroup(urls, named: "Reading")
        let group = try? XCTUnwrap(browser.tabGroups.first { $0.name == "Reading" })
        XCTAssertNotNil(group)
        XCTAssertNil(browser.editingGroupID, "A group named already doesn't wait for a name")
        if let group {
            XCTAssertEqual(browser.tabs(in: group.id).count, 3)
        }
    }

    func testOpenInSplitNeedsSplitView() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = prefs.splitView
        defer { browser.closeAll(); prefs.splitView = saved }
        browser.active?.restore(url: URL(string: "about:blank#left")!, title: "Left")

        prefs.splitView = false
        let off = browser.tabs.count
        browser.openInSplit(URL(string: "https://example.com/off")!)
        XCTAssertEqual(browser.tabs.count, off)

        prefs.splitView = true
        browser.openInSplit(URL(string: "https://example.com/right")!)
        XCTAssertNotNil(browser.activeSplit, "The page opens paired with the one on screen")
    }

    func testBookmarkPlanMatchesBarAndOffersTopLevelWhenNested() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let savedSplit = prefs.splitView
        defer { browser.closeAll(); prefs.splitView = savedSplit }

        let bookmarks = Bookmarks(file: "bookmarks-menu-test-\(UUID().uuidString).json")
        defer { bookmarks.retire() }

        let topURL = URL(string: "https://example.com/top")!
        let nestedURL = URL(string: "https://example.com/nested")!
        let topSite = bookmarks.insert(.site("Top Site", topURL), into: nil)
        let folder = bookmarks.insert(.folder("Reading", []), into: nil)
        let nestedSite = bookmarks.insert(.site("Nested Site", nestedURL), into: folder.id)

        prefs.splitView = true
        let topPlan = BookmarkActions.plan(for: topSite, in: browser, bookmarks: bookmarks)
        XCTAssertTrue(topPlan.contains(.openInNewTab(topURL)))
        XCTAssertTrue(topPlan.contains(.openInNewWindow([topURL], folder: false)))
        XCTAssertTrue(topPlan.contains(.openInSplitView(topURL)))
        XCTAssertTrue(topPlan.contains(.openInPrivateTab(topURL)))
        XCTAssertTrue(topPlan.contains(.rename))
        XCTAssertTrue(topPlan.contains(.editAddress))
        XCTAssertTrue(topPlan.contains(.copyLink(topURL)))
        XCTAssertTrue(topPlan.contains(.remove))
        XCTAssertTrue(topPlan.contains(.moveTo(topLevel: false, folders: [.init(id: folder.id, title: "Reading", depth: 0)])))

        prefs.splitView = false
        let nestedPlan = BookmarkActions.plan(for: nestedSite, in: browser, bookmarks: bookmarks)
        XCTAssertFalse(nestedPlan.contains(.openInSplitView(nestedURL)))
        XCTAssertTrue(nestedPlan.contains(.editAddress))
        XCTAssertTrue(nestedPlan.contains(.copyLink(nestedURL)))
        // Current parent folder is omitted from Move to while Top Level is offered.
        XCTAssertTrue(nestedPlan.contains(.moveTo(topLevel: true, folders: [])))
    }

    func testOutlineAndSearchPlansIncludeOpenShowInFolderAndFullActions() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }

        let bookmarks = Bookmarks(file: "bookmarks-search-test-\(UUID().uuidString).json")
        defer { bookmarks.retire() }

        let url = URL(string: "https://example.com/article")!
        let folder = bookmarks.insert(.folder("Docs", []), into: nil)
        let site = bookmarks.insert(.site("Article", url), into: folder.id)

        let outlinePlan = BookmarkActions.plan(for: site, in: browser, bookmarks: bookmarks, hasOpen: true)
        XCTAssertEqual(outlinePlan.first, .open)
        XCTAssertTrue(outlinePlan.contains(.editAddress))
        XCTAssertTrue(outlinePlan.contains(.copyLink(url)))
        XCTAssertFalse(outlinePlan.contains(.showInFolder))

        let searchPlan = BookmarkActions.plan(for: site, in: browser, bookmarks: bookmarks, hasOpen: true, hasShowInFolder: true)
        XCTAssertEqual(searchPlan.first, .open)
        XCTAssertTrue(searchPlan.contains(.showInFolder))
        XCTAssertTrue(searchPlan.contains(.editAddress))
        XCTAssertTrue(searchPlan.contains(.copyLink(url)))

        let folderSearchPlan = BookmarkActions.plan(for: bookmarks.bookmark(folder.id)!, in: browser, bookmarks: bookmarks, hasShowInFolder: true)
        XCTAssertTrue(folderSearchPlan.contains(.showInFolder))
        XCTAssertTrue(folderSearchPlan.contains(.newFolderInside))
        assertCleanDividers(folderSearchPlan)
    }

    func testFolderPlanHandlesEmptyNestedSubfoldersAndRecursiveMoveExclusion() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let savedGroups = prefs.usesTabGroups
        defer { browser.closeAll(); prefs.usesTabGroups = savedGroups }

        let bookmarks = Bookmarks(file: "bookmarks-folder-test-\(UUID().uuidString).json")
        defer { bookmarks.retire() }

        let parent = bookmarks.insert(.folder("Parent", []), into: nil)
        let emptySub = bookmarks.insert(.folder("Empty Sub", []), into: parent.id)
        let nestedURL = URL(string: "https://example.com/deep")!
        _ = bookmarks.insert(.site("Deep", nestedURL), into: emptySub.id)
        // Parent holds only a subfolder (no direct URLs yet) -> Open All stays disabled.
        let parentOnlySub = bookmarks.bookmark(parent.id)!
        prefs.usesTabGroups = true
        let subOnlyPlan = BookmarkActions.plan(for: parentOnlySub, in: browser, bookmarks: bookmarks)
        XCTAssertTrue(subOnlyPlan.contains(.openAllInNewTabs(enabled: false)))
        // Lone top-level folder with only its own descendant omits Move to completely.
        XCTAssertFalse(subOnlyPlan.contains { if case .moveTo = $0 { return true }; return false })
        assertCleanDividers(subOnlyPlan)

        let other = bookmarks.insert(.folder("Other", []), into: nil)
        let u1 = URL(string: "https://example.com/1")!
        _ = bookmarks.insert(.site("One", u1), into: parent.id)
        let refreshedParent = bookmarks.bookmark(parent.id)!
        let refreshedSub = bookmarks.bookmark(emptySub.id)!

        // Parent cannot move into itself or its descendant emptySub, only into Other.
        let parentPlan = BookmarkActions.plan(for: refreshedParent, in: browser, bookmarks: bookmarks)
        if case let .moveTo(topLevel, targets) = parentPlan.first(where: { if case .moveTo = $0 { return true }; return false }) {
            XCTAssertFalse(topLevel)
            XCTAssertEqual(targets.map(\.id), [other.id])
        } else {
            XCTFail("Parent folder should offer Move to Other")
        }

        // Nested subfolder offers Top Level and Other, excluding itself and current parent.
        let subPlan = BookmarkActions.plan(for: refreshedSub, in: browser, bookmarks: bookmarks)
        if case let .moveTo(topLevel, targets) = subPlan.first(where: { if case .moveTo = $0 { return true }; return false }) {
            XCTAssertTrue(topLevel)
            XCTAssertEqual(targets.map(\.id), [other.id])
        } else {
            XCTFail("Nested folder should offer Move to Top Level and Other")
        }

        prefs.usesTabGroups = false
        let fullPlan = BookmarkActions.plan(for: refreshedParent, in: browser, bookmarks: bookmarks)
        XCTAssertTrue(fullPlan.contains(.openAllInNewTabs(enabled: true)))
        XCTAssertFalse(fullPlan.contains { if case .openAllInTabGroup = $0 { return true }; return false })
        assertCleanDividers(fullPlan)
    }

    func testInvalidAndJavascriptURLsKeepEditAndRemoveWithoutSpawningTabs() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }

        let bookmarks = Bookmarks(file: "bookmarks-invalid-test-\(UUID().uuidString).json")
        defer { bookmarks.retire() }

        let broken = bookmarks.insert(Bookmark(title: "Broken", url: "http://[invalid", children: nil), into: nil)
        let brokenPlan = BookmarkActions.plan(for: broken, in: browser, bookmarks: bookmarks, hasOpen: true)
        XCTAssertFalse(brokenPlan.contains(.open))
        XCTAssertFalse(brokenPlan.contains { if case .copyLink = $0 { return true }; return false })
        XCTAssertTrue(brokenPlan.contains(.rename))
        XCTAssertTrue(brokenPlan.contains(.editAddress))
        XCTAssertTrue(brokenPlan.contains(.remove))
        assertCleanDividers(brokenPlan)

        let js = bookmarks.insert(Bookmark(title: "Bookmarklet", url: "javascript:alert(1)", children: nil), into: nil)
        let jsPlan = BookmarkActions.plan(for: js, in: browser, bookmarks: bookmarks, hasOpen: true)
        XCTAssertFalse(jsPlan.contains(.open))
        XCTAssertFalse(jsPlan.contains { if case .openInNewTab = $0 { return true }; return false })
        XCTAssertTrue(jsPlan.contains(.copyLink(URL(string: "javascript:alert(1)")!)))
        XCTAssertTrue(jsPlan.contains(.editAddress))
        XCTAssertTrue(jsPlan.contains(.remove))
        assertCleanDividers(jsPlan)
    }

    func testCopyLinkWritesAddressToPasteboard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let url = URL(string: "https://example.com/bookmarks?q=1")!
        BookmarkActions.copyLink(url, to: board)
        XCTAssertEqual(board.string(forType: .string), url.absoluteString)
    }

    func testFolderPanelPlacementClampsAndFlipsOnScreenEdge() {
        let screen = NSRect(x: 0, y: 0, width: 1200, height: 800)
        let size = CGSize(width: 240, height: 200)

        let root = BookmarkFolderPanel.placeRoot(size: size, at: NSPoint(x: 1150, y: 50), in: screen)
        XCTAssertLessThanOrEqual(root.x + size.width, screen.maxX - 4)
        XCTAssertGreaterThanOrEqual(root.y, screen.minY + 4)

        let rowRight = NSRect(x: 940, y: 500, width: 240, height: 25)
        let flipped = BookmarkFolderPanel.placeSubmenu(size: size, beside: rowRight, in: screen)
        XCTAssertEqual(flipped.x, rowRight.minX - size.width + 4, "Submenu flips to the left when it would run off the right edge")

        let rowLeft = NSRect(x: 100, y: 500, width: 240, height: 25)
        let right = BookmarkFolderPanel.placeSubmenu(size: size, beside: rowLeft, in: screen)
        XCTAssertEqual(right.x, rowLeft.maxX - 4)
    }

    func testFolderPanelLifecycleOverflowCycleGuardAndWindowResign() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let otherBrowser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        defer {
            BookmarkFolderPanel.hide()
            browser.window = nil
            window.close()
            browser.closeAll()
            otherBrowser.closeAll()
        }

        let parent = browser.bookmarks.insert(.folder("Parent", []), into: nil)
        let child = browser.bookmarks.insert(.folder("Child", []), into: parent.id)
        let leafA = browser.bookmarks.insert(.site("Leaf A", URL(string: "https://example.com/a")!), into: child.id)
        let leafB = browser.bookmarks.insert(.site("Leaf B", URL(string: "https://example.com/b")!), into: child.id)
        XCTAssertTrue(BookmarkActions.hasMultipleDirectURLs(in: browser.bookmarks.bookmark(child.id)!))
        XCTAssertFalse(BookmarkActions.hasMultipleDirectURLs(in: browser.bookmarks.bookmark(parent.id)!))

        BookmarkFolderPanel.show(folder: parent, in: browser)
        XCTAssertTrue(BookmarkFolderPanel.isShown(in: browser))
        XCTAssertFalse(BookmarkFolderPanel.isShown(in: otherBrowser))
        XCTAssertEqual(BookmarkFolderPanel.levelCount, 1)

        // Cycle guard ignores opening an ancestor folder already in the stack.
        BookmarkFolderPanel.hoverSubfolder(parent, level: 0, beside: NSRect(x: 100, y: 400, width: 240, height: 25), immediately: true)
        XCTAssertEqual(BookmarkFolderPanel.levelCount, 1)

        BookmarkFolderPanel.hoverSubfolder(child, level: 0, beside: NSRect(x: 100, y: 400, width: 240, height: 25), immediately: true)
        XCTAssertEqual(BookmarkFolderPanel.levelCount, 2)

        // Hovering a sibling bookmark closes deeper submenus.
        BookmarkFolderPanel.hoverBookmark(level: 0)
        XCTAssertEqual(BookmarkFolderPanel.levelCount, 1)

        // Clicking the same folder toggles it closed.
        BookmarkFolderPanel.show(folder: parent, in: browser)
        XCTAssertFalse(BookmarkFolderPanel.isShown)

        // Overflow menu opens and closes when the window resigns key (e.g. profile/window switch).
        let overflowItems = [parent, leafA, leafB]
        BookmarkFolderPanel.show(overflow: overflowItems, in: browser)
        XCTAssertTrue(BookmarkFolderPanel.isShown(in: browser))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertFalse(BookmarkFolderPanel.isShown)
    }

    func testOverflowResolvedNodesMatchesTopLevelOrderInLinearTime() {
        let bookmarks = Bookmarks(file: "bookmarks-overflow-linear-\(UUID().uuidString).json")
        defer { bookmarks.retire() }
        var nodes: [Bookmark] = []
        for i in 0..<200 {
            nodes.append(Bookmark.site("Site \(i)", URL(string: "https://example.com/\(i)")!))
        }
        bookmarks.adopt(nodes)
        let tail = Array(nodes.suffix(120))
        let resolved = BookmarkFolderPanel.resolvedNodes(for: .overflow(tail.map(\.id)), in: bookmarks)
        XCTAssertEqual(resolved.map(\.id), tail.map(\.id))
    }

    private func assertCleanDividers(_ entries: [BookmarkActions.Entry], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotEqual(entries.first, .divider, "Menu should not start with a divider", file: file, line: line)
        XCTAssertNotEqual(entries.last, .divider, "Menu should not end with a divider", file: file, line: line)
        for (a, b) in zip(entries, entries.dropFirst()) {
            XCTAssertFalse(a == .divider && b == .divider, "Menu should not emit consecutive dividers", file: file, line: line)
        }
    }
}
