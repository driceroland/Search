import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A bookmark's right-click menu is the bookmarks bar's wherever it shows:
/// the list under the bookmark button and the manager hand their rows the
/// bar's BookmarkActions, and its Move to can take a bookmark out of its
/// folder, as the manager's own menu could (#1802).
@MainActor
final class BookmarkMenuEverywhereTests: XCTestCase {
    func testMoveToOffersTheTopLevelOnlyInAFolder() {
        let inside = Bookmark(title: "Inside", url: "https://example.com/a", children: nil)
        let top = Bookmark(title: "Top", url: "https://example.com/b", children: nil)
        let folder = Bookmark.folder("Reading", [inside])
        let roots = [folder, top]
        XCTAssertTrue(BookmarkActions.inFolder(inside, roots))
        XCTAssertFalse(BookmarkActions.inFolder(top, roots))
        XCTAssertFalse(BookmarkActions.inFolder(folder, roots))
    }

    func testTheDropdownAndTheManagerUseTheBarsMenu() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/Search/Bookmarks.swift"),
            encoding: .utf8
        )
        // Both outlines are given the window, which turns on BookmarkActions.
        XCTAssertTrue(
            source
                .contains(
                    "BookmarkOutline(bookmarks: bookmarks, expanded: $expanded, browser: browser, commandClickInNewTab: true)"
                ),
            "the dropdown"
        )
        XCTAssertTrue(
            source
                .contains(
                    "BookmarkOutline(bookmarks: bookmarks, expanded: $expanded, shown: shown, browser: browser, editable: true)"
                ),
            "the manager"
        )
        XCTAssertTrue(
            source
                .contains("actions: browser.map { BookmarkActions(browser: $0, bookmarks: bookmarks, node: node) }")
        )
    }
}
