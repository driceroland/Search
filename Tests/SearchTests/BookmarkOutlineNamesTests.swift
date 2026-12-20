import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Showing the bookmarks leaves their names alone (#2175): a row's in-place
/// edit kept its name field as the row first showed, before anything was
/// typed, so opening the list under the bookmark button, or the Bookmarks
/// page, emptied the name of every bookmark it showed. The same pass refused
/// each row's empty address with a beep, one for every row scrolled or opened
/// into sight (#2184): the names kept here mean that pass no longer runs.
@MainActor
final class BookmarkOutlineNamesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func site(_ title: String)
        -> Bookmark {
        .site(title, URL(string: "https://\(title.lowercased()).example/")!)
    }

    private func show(_ list: Bookmarks, editable: Bool) {
        let all = Set(list.roots.filter(\.isFolder).map(\.id))
        let outline = BookmarkOutline(
            bookmarks: list,
            expanded: .constant(all),
            editable: editable,
            open: { _ in },
            openInNewTab: { _ in }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: outline.frame(width: 400, height: 400))
        window.contentView?.layoutSubtreeIfNeeded()
        // The rows' first onChange runs as they show; give it its turns.
        for _ in 0..<5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        window.contentView = nil
        window.close()
    }

    func testShowingTheListKeepsEveryName() {
        _ = NSApplication.shared
        for editable in [false, true] {
            let list = Bookmarks(file: "bookmark-outline-names.json")
            defer { list.retire() }
            list.adopt([site("Alpha"), .folder("Reading", [site("Beta")]), site("Gamma")])

            show(list, editable: editable)

            let names = Bookmarks.urls(list.roots).compactMap { list.bookmark(for: $0)?.title }
            XCTAssertEqual(
                names,
                ["Alpha", "Beta", "Gamma"],
                editable ? "the Bookmarks page" : "the list under the bookmark button"
            )
            XCTAssertEqual(list.roots[1].title, "Reading")
        }
    }
}
