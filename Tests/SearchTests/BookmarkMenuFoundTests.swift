import AppKit
import XCTest
@testable import Search

/// The Bookmarks menu is kept once found, rather than looked for by its
/// title at every turn of the run loop, and let go of once the menu bar
/// holds another (BookmarkMenu.menu).
@MainActor
final class BookmarkMenuFoundTests: XCTestCase {
    private func bar() -> (bar: NSMenu, item: NSMenuItem, menu: NSMenu) {
        let bar = NSMenu(title: "Main")
        let item = NSMenuItem(title: "Bookmarks", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: "Bookmarks")
        item.submenu = menu
        bar.addItem(item)
        return (bar, item, menu)
    }

    func testAMenuOnTheBarIsKept() {
        let one = bar()
        XCTAssertTrue(BookmarkMenu.hangs(one.menu, from: one.bar))
    }

    func testAMenuReplacedOnItsItemIsLetGo() {
        let one = bar()
        one.item.submenu = NSMenu(title: "Bookmarks")
        XCTAssertFalse(BookmarkMenu.hangs(one.menu, from: one.bar))
    }

    func testAMenuWhoseItemLeftTheBarIsLetGo() {
        let one = bar()
        one.bar.removeItem(one.item)
        XCTAssertFalse(BookmarkMenu.hangs(one.menu, from: one.bar))
    }

    func testAMenuOfAnotherBarIsLetGo() {
        let one = bar(), other = bar()
        XCTAssertFalse(BookmarkMenu.hangs(one.menu, from: other.bar))
    }
}
