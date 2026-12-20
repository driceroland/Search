import AppKit
import XCTest
@testable import Search

/// ⇧⌘B (Add This Page) files a new bookmark in the folder picked last on
/// its card, per profile, instead of the top level every time.
@MainActor
final class BookmarkFolderMemoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testNextBookmarkGoesToTheFolderPickedLast() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let bookmarks = browser.bookmarks
        let saved = bookmarks.lastFolder
        var made: [Bookmark.ID] = []
        defer {
            for id in made {
                bookmarks.remove(id)
            }
            bookmarks.lastFolder = saved
            browser.closeAll()
        }
        bookmarks.lastFolder = nil
        browser.folded = false
        let reading = bookmarks.insert(.folder("Reading", []), into: nil)
        made.append(reading.id)

        func bookmark(_ path: String) -> Bookmark.ID? {
            browser.active?.restore(url: URL(string: "https://example.com/\(path)")!, title: path)
            browser.bookmarkCurrent()
            guard let id = browser.bookmarkCard else {
                return nil
            }
            made.append(id)
            return id
        }

        // Nothing picked yet: the top level.
        let first = try! XCTUnwrap(bookmark("first"))
        XCTAssertNil(bookmarks.parent(of: first))
        // Filed in Reading on its card...
        bookmarks.file(first, into: reading.id)
        XCTAssertEqual(bookmarks.parent(of: first), reading.id)
        XCTAssertEqual(bookmarks.lastFolder, reading.id)
        // ...the next one starts there.
        let second = try! XCTUnwrap(bookmark("second"))
        XCTAssertEqual(bookmarks.parent(of: second), reading.id)
        // One kept before stays where it is.
        bookmarks.file(first, into: nil)
        bookmarks.lastFolder = reading.id
        browser.active?.restore(url: URL(string: "https://example.com/first")!, title: "first")
        browser.bookmarkCurrent()
        XCTAssertEqual(browser.bookmarkCard, first)
        XCTAssertNil(bookmarks.parent(of: first))
        // Top Level picked: back to the top.
        bookmarks.file(second, into: nil)
        XCTAssertNil(bookmarks.lastFolder)
        let third = try! XCTUnwrap(bookmark("third"))
        XCTAssertNil(bookmarks.parent(of: third))
        // The folder gone: the top level again, not nowhere.
        bookmarks.lastFolder = reading.id
        bookmarks.remove(reading.id)
        XCTAssertNil(bookmarks.lastFolder)
        let fourth = try! XCTUnwrap(bookmark("fourth"))
        XCTAssertNil(bookmarks.parent(of: fourth))
    }

    /// Bookmark This Tab / This Page (Settings › Mouse and key habits ›
    /// Bookmark from the right-click menu): the tab right-clicked, in front
    /// or not, kept as ⇧⌘B keeps the one in front; kept already, its card.
    func testBookmarkingATabBehindKeepsThatTabsPage() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let bookmarks = browser.bookmarks
        let saved = bookmarks.lastFolder
        var made: [Bookmark.ID] = []
        defer {
            for id in made {
                bookmarks.remove(id)
            }
            bookmarks.lastFolder = saved
            browser.closeAll()
        }
        bookmarks.lastFolder = nil
        browser.folded = false
        let front = try! XCTUnwrap(browser.active)
        front.restore(url: URL(string: "https://example.com/front-\(UUID().uuidString)")!, title: "front")
        browser.newTab()
        let behind = try! XCTUnwrap(browser.active)
        behind.restore(url: URL(string: "https://example.com/behind-\(UUID().uuidString)")!, title: "behind")
        browser.select(front)
        XCTAssertEqual(browser.active?.id, front.id)

        browser.bookmark(behind)
        let kept = try! XCTUnwrap(bookmarks.bookmark(for: behind.address!))
        made.append(kept.id)
        XCTAssertFalse(bookmarks.contains(front.address!), "the tab in front is left alone")
        XCTAssertEqual(browser.bookmarkCard, kept.id)
        // Again: the same one, its card, not a second.
        browser.bookmarkCard = nil
        browser.bookmark(behind)
        XCTAssertEqual(browser.bookmarkCard, kept.id)
        XCTAssertEqual(bookmarks.bookmark(for: behind.address!)?.id, kept.id)
    }

    /// ⇧⌘B with ⌘T's field up over a page and an address typed into it:
    /// the typed address is kept, not the page under the field (#2210).
    func testAddressTypedInTheNewTabFieldIsTheOneKept() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let bookmarks = browser.bookmarks
        let prefs = browser.prefs
        let saved = (bookmarks.lastFolder, prefs.floatingNewTab, prefs.newTabsArePrivate)
        var made: [Bookmark.ID] = []
        defer {
            for id in made {
                bookmarks.remove(id)
            }
            bookmarks.lastFolder = saved.0
            prefs.floatingNewTab = saved.1
            prefs.newTabsArePrivate = saved.2
            browser.closeAll()
        }
        bookmarks.lastFolder = nil
        prefs.floatingNewTab = true
        prefs.newTabsArePrivate = false
        browser.folded = false
        let below = try! XCTUnwrap(browser.active)
        below.restore(url: URL(string: "https://example.com/below-\(UUID().uuidString)")!, title: "below")
        let tag = UUID().uuidString.prefix(8).lowercased()
        browser.launch()
        XCTAssertTrue(browser.launching)
        browser.typed = "typed-\(tag).example.org"
        browser.bookmarkCurrent()
        let kept = try! XCTUnwrap(bookmarks.bookmark(for: URL(string: "https://typed-\(tag).example.org")!))
        made.append(kept.id)
        XCTAssertFalse(bookmarks.contains(below.address!), "the page under the field is left alone")
        XCTAssertEqual(browser.bookmarkCard, kept.id)
        XCTAssertFalse(browser.launching)
        // Words that are no address: the page in front, as before.
        browser.bookmarkCard = nil
        browser.launch()
        browser.typed = "hotel deals"
        browser.bookmarkCurrent()
        let page = try! XCTUnwrap(bookmarks.bookmark(for: below.address!))
        made.append(page.id)
        XCTAssertEqual(browser.bookmarkCard, page.id)
    }

    /// Each profile's bookmarks remember their own folder.
    func testEachProfileRemembersItsOwn() {
        let tag = UUID().uuidString
        let a = Bookmarks(file: "bookmarks-a-\(tag).json")
        let b = Bookmarks(file: "bookmarks-b-\(tag).json")
        defer {
            a.lastFolder = nil
            b.lastFolder = nil
            a.retire()
            b.retire()
        }
        let work = a.insert(.folder("Work", []), into: nil)
        let home = b.insert(.folder("Home", []), into: nil)
        a.lastFolder = work.id
        XCTAssertEqual(a.lastFolder, work.id)
        XCTAssertNil(b.lastFolder)
        b.lastFolder = home.id
        // Read back from its file, once the write of it on the Disk queue
        // has landed: behind a slow write of another file, it hadn't yet.
        Disk.drain()
        XCTAssertEqual(Bookmarks(file: "bookmarks-a-\(tag).json").lastFolder, work.id, "kept across launches")
        XCTAssertEqual(b.lastFolder, home.id)
        // A folder of another profile's is no folder here.
        b.lastFolder = work.id
        XCTAssertNil(b.lastFolder)
    }
}
