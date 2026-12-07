import AppKit
import XCTest
@testable import Search

@MainActor
final class BookmarkAllTabsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testMenuCommandSavesWindowTabsInChosenFolderInTabOrder() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let bookmarks = browser.bookmarks
        let destination = bookmarks.insert(.folder("Reading", []), into: nil)
        let choice = Dialogs.bookmarkAllTabsChoice
        Dialogs.bookmarkAllTabsChoice = ("Friday", destination.id)
        defer {
            Dialogs.bookmarkAllTabsChoice = choice
            bookmarks.remove(destination.id)
            browser.closeAll()
        }

        let first = try XCTUnwrap(browser.active)
        first.restore(url: URL(string: "https://example.com/first")!, title: "First")
        browser.newTab()
        let second = try XCTUnwrap(browser.active)
        second.restore(url: URL(string: "https://example.com/second")!, title: "Second")

        let command = try XCTUnwrap(Command.named("bookmarks.allTabs"))
        XCTAssertEqual(command.title, "Bookmark All Tabs…")
        XCTAssertEqual(command.defaultKey, KeyCombo("d", shift: true))
        XCTAssertNil(ShortcutStore().key(for: "view.dusk"))
        command.run(browser)

        let folder = try XCTUnwrap(bookmarks.bookmark(destination.id)?.children?.first { $0.title == "Friday" })
        XCTAssertEqual(bookmarks.parent(of: folder.id), destination.id)
        XCTAssertEqual(folder.children?.map(\.title), ["First", "Second"])
        XCTAssertEqual(folder.children?.compactMap(\.address).map(\.absoluteString), [
            "https://example.com/first", "https://example.com/second",
        ])
    }
}
