import AppKit
import XCTest
@testable import Search

@MainActor
final class BookmarkAllTabsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSavesTheWindowTabsInOrderInTheChosenFolder() throws {
        _ = NSApplication.shared
        let profile = Profiles.shared.add(named: "Work")
        defer { Profiles.shared.delete(profile.id) }
        let browser = Browser(record: WindowRecord(space: profile.home))
        let prefs = browser.prefs
        let previous = (prefs.privateTabsInSeparateWindow, prefs.newTabPlace)
        prefs.privateTabsInSeparateWindow = false
        prefs.newTabPlace = .end
        defer {
            (prefs.privateTabsInSeparateWindow, prefs.newTabPlace) = previous
            browser.closeAll()
        }

        let one = try XCTUnwrap(URL(string: "https://example.com/one"))
        let two = try XCTUnwrap(URL(string: "https://example.com/two"))
        let privateURL = try XCTUnwrap(URL(string: "https://example.com/private"))
        let first = browser.newTab()
        first.restore(url: one, title: "First")
        browser.newTab().restore(url: two, title: "Second")
        browser.newTab().restore(url: one, title: "First again")
        browser.show(InternalPage(.history))
        browser.newTab()
        browser.newShyTab().restore(url: privateURL, title: "Private")

        let books = browser.bookmarks
        let personal = Profiles.bookmarks(Profile.personalID)
        let personalBefore = personal.roots
        let reading = books.insert(.folder("Reading", []), into: nil)
        let existing = books.insert(.site("Already bookmarked", one), into: nil)
        var save: ((String, Bookmark.ID?) -> Void)?

        XCTAssertTrue(browser.canBookmarkAllTabs)
        browser.bookmarkAllTabs { count, roots, confirmed in
            XCTAssertEqual(count, 3)
            XCTAssertEqual(roots, [reading, existing])
            save = confirmed
        }
        XCTAssertEqual(books.roots, [reading, existing])

        // The saved pages are those present when the menu command was used.
        first.restore(url: two, title: "Changed")
        try XCTUnwrap(save)("Window Tabs", reading.id)

        let folder = try XCTUnwrap(books.bookmark(reading.id)?.children?.first)
        XCTAssertEqual(folder.title, "Window Tabs")
        XCTAssertEqual(folder.children?.map(\.title), ["First", "Second", "First again"])
        XCTAssertEqual(folder.children?.compactMap(\.address), [one, two, one])
        XCTAssertEqual(books.bookmark(existing.id), existing)
        XCTAssertNil(books.parent(of: existing.id))
        XCTAssertEqual(personal.roots, personalBefore)
    }

    func testDoesNotAskWithoutPagesAndDoesNotWriteWhenCancelled() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let before = browser.bookmarks.roots

        XCTAssertFalse(browser.canBookmarkAllTabs)
        browser.bookmarkAllTabs { _, _, _ in XCTFail("An empty window has no tabs to bookmark") }

        browser.newTab().restore(url: try XCTUnwrap(URL(string: "https://example.com/")), title: "Home")
        var asked = false
        browser.bookmarkAllTabs { count, _, _ in
            asked = true
            XCTAssertEqual(count, 1)
        }
        XCTAssertTrue(asked)
        XCTAssertEqual(browser.bookmarks.roots, before)
    }

    func testSavesOnlyThePickedTabsInTheirOrder() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let one = try XCTUnwrap(URL(string: "https://example.com/one"))
        let two = try XCTUnwrap(URL(string: "https://example.com/two"))
        let three = try XCTUnwrap(URL(string: "https://example.com/three"))
        let first = browser.newTab(); first.restore(url: one, title: "One")
        browser.newTab().restore(url: two, title: "Two")
        let third = browser.newTab(); third.restore(url: three, title: "Three")
        browser.select(first)
        browser.extendTabSelection(to: third, modifiers: .command)
        XCTAssertTrue(browser.pickedTabs.allSatisfy(Browser.keepsPage))

        var save: ((String, Bookmark.ID?) -> Void)?
        browser.bookmark(browser.pickedTabs) { count, _, confirmed in
            XCTAssertEqual(count, 2)
            save = confirmed
        }
        try XCTUnwrap(save)("Picked", nil)
        let folder = try XCTUnwrap(browser.bookmarks.roots.last)
        XCTAssertEqual(folder.title, "Picked")
        XCTAssertEqual(folder.children?.compactMap(\.address), [one, three])
    }
}
