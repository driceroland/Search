import AppKit
import XCTest
@testable import Search

/// File › Export Bookmarks… and its way back: the bookmarks page written
/// as Chrome writes one, read back by the same reader every import uses,
/// and a file brought in replacing the bookmarks rather than joining them
/// (see BookmarksExport.swift). Made-up bookmarks only.
@MainActor
final class BookmarksExportTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func site(_ title: String, _ url: String) -> Bookmark {
        Bookmark(title: title, url: url, children: nil)
    }

    private func sample() -> [Bookmark] {
        [
            site("Mail", "https://mail.example.com/"),
            .folder("Work & <Play>", [
                site("Docs \"quoted\"", "https://docs.example.com/?a=1&b=2"),
                .folder("Inner", [site("Deep", "https://deep.example.com/x#y")]),
                .folder("Empty", []),
            ]),
            site("Café ☕︎", "https://cafe.example.com/menu?q=%C3%BC"),
        ]
    }

    /// Titles, addresses and nesting, without the ids a read makes anew.
    private struct Shape: Equatable {
        let title: String
        let url: String?
        let children: [Shape]?
        init(_ node: Bookmark) {
            title = node.title
            url = node.url
            children = node.children?.map(Shape.init)
        }
    }

    func testThePageIsChromesShape() {
        let html = BookmarksFile.html(sample())
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE NETSCAPE-Bookmark-file-1>"))
        XCTAssertTrue(html.contains("<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">"))
        XCTAssertTrue(html.contains("<TITLE>Bookmarks</TITLE>"))
        XCTAssertTrue(
            html.contains("<DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">Bookmarks bar</H3>"),
            "the top level in the bar's folder"
        )
        XCTAssertTrue(html.contains("HREF=\"https://docs.example.com/?a=1&amp;b=2\""), "attributes escaped")
        XCTAssertTrue(html.contains(">Work &amp; &lt;Play&gt;</H3>"), "names escaped")
        XCTAssertEqual(
            html.components(separatedBy: "<DL><p>").count,
            html.components(separatedBy: "</DL><p>").count,
            "every list closed"
        )
    }

    func testWhatGoesOutComesBackAsItWent() {
        let back = BookmarksFile.parse(BookmarksFile.html(sample()))
        XCTAssertEqual(
            back.map(Shape.init),
            sample().map(Shape.init),
            "the bar's folder lifted back to the top, folders empty or not"
        )
    }

    func testNothingKeptIsStillAPageAnyBrowserReads() {
        let html = BookmarksFile.html([])
        XCTAssertTrue(html.contains("Bookmarks bar"))
        XCTAssertTrue(BookmarksFile.parse(html).isEmpty)
    }

    func testReplacingPutsTheFilesInPlaceOfEveryOneHere() {
        _ = NSApplication.shared
        let list = Bookmarks(file: "bookmarks-export-replace.json")
        defer { list.retire() }
        list.adopt([site("Old", "https://old.example/"), .folder("Gone", [site("Also old", "https://also.example/")])])

        // Exported, tidied elsewhere (one taken out, one renamed), brought back.
        var tidied = BookmarksFile.parse(BookmarksFile.html(list.roots))
        tidied.removeFirst()
        tidied[0].title = "Kept"
        XCTAssertEqual(list.replace(with: tidied, from: "Search Bookmarks"), 1)
        XCTAssertEqual(list.roots.map(\.title), ["Kept"], "nothing merged: what the tidying took out stays out")
        XCTAssertFalse(list.contains(URL(string: "https://old.example/")!))
        XCTAssertTrue(list.contains(URL(string: "https://also.example/")!))
    }

    func testMergingStillAddsWithoutDoubles() {
        _ = NSApplication.shared
        let list = Bookmarks(file: "bookmarks-export-merge.json")
        defer { list.retire() }
        list.adopt(sample())
        let again = BookmarksFile.parse(BookmarksFile.html(sample()))
        let took = list.take(again, from: "Search Bookmarks")
        XCTAssertEqual(took.added, 0, "the same file merged adds nothing")
        XCTAssertEqual(list.count, Bookmarks.count(sample()))
    }

    func testTheFileIsNamedForItsProfileOnlyWhenThereAreSeveral() {
        let work = Profile(id: UUID(), name: "Work", home: UUID())
        XCTAssertEqual(Browser.bookmarksFileName(work, several: false), "Search Bookmarks.html")
        XCTAssertEqual(Browser.bookmarksFileName(work, several: true), "Search Bookmarks (Work).html")
    }

    /// Before a file takes their place, the bookmarks here are kept in
    /// Backups as they were, the last five of each list; a deleted
    /// profile's copies go with it.
    func testReplacingKeepsTheLastFiveCopiesFirst() throws {
        _ = NSApplication.shared
        let name = "bookmarks-export-backup.json"
        let list = Bookmarks(file: name)
        Backups.forgetBookmarks(of: name)
        list.adopt([site("Before", "https://before.example/")])
        list.replace(with: [site("First", "https://first.example/")], from: "Search Bookmarks")
        let first = try XCTUnwrap(Backups.bookmarkCopies(of: name).first)
        let kept = try JSONDecoder().decode([Bookmark].self, from: Data(contentsOf: first))
        XCTAssertEqual(kept.map(\.title), ["Before"], "the ones replaced, as they were")
        XCTAssertTrue(first.lastPathComponent.hasPrefix("bookmarks-export-backup."))

        for n in 0..<7 {
            Thread.sleep(forTimeInterval: 0.002)
            list.replace(with: [site("Next \(n)", "https://next\(n).example/")], from: "Search Bookmarks")
        }
        let copies = Backups.bookmarkCopies(of: name)
        XCTAssertEqual(copies.count, Backups.bookmarkCopies)
        let newest = try JSONDecoder().decode([Bookmark].self, from: Data(contentsOf: copies[0]))
        XCTAssertEqual(newest.map(\.title), ["Next 5"], "newest first")

        list.retire()
        XCTAssertTrue(Backups.bookmarkCopies(of: name).isEmpty, "a deleted profile's copies go with it")
    }

    /// Nothing here: nothing to keep.
    func testReplacingNothingKeepsNoCopy() {
        _ = NSApplication.shared
        let name = "bookmarks-export-empty.json"
        let list = Bookmarks(file: name)
        defer { list.retire() }
        Backups.forgetBookmarks(of: name)
        list.replace(with: [site("New", "https://new.example/")], from: "Search Bookmarks")
        XCTAssertTrue(Backups.bookmarkCopies(of: name).isEmpty)
    }

    /// Links that aren't web addresses are left out, and counted, for the
    /// confirmation to say.
    func testLinksLeftOutAreCounted() throws {
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <DL><p>
            <DT><A HREF="https://kept.example/">Kept</A>
            <DT><A HREF="javascript:alert(1)">Bookmarklet</A>
            <DT><A HREF="file:///Users/someone/notes.txt">File</A>
            <DT><A HREF="http://also.example/">Also</A>
        </DL><p>
        """
        let dropped = BookmarksFile.Dropped()
        let nodes = try BookmarksFile.parse(html, control: ImportFile.Control(), dropped: dropped)
        XCTAssertEqual(nodes.map(\.title), ["Kept", "Also"])
        XCTAssertEqual(dropped.count, 2)
    }

    /// The confirmation says sync takes it everywhere, and how many links won't come.
    func testTheConfirmationSaysSyncAndWhatWontCome() {
        let none = Browser.replacingDetail(dropped: 0)
        XCTAssertTrue(none.contains("With sync on, your other devices get the change too."))
        XCTAssertFalse(none.contains("won't come in"))
        XCTAssertTrue(Browser.replacingDetail(dropped: 1).contains("1 link in the file isn't a web address"))
        XCTAssertTrue(Browser.replacingDetail(dropped: 3).contains("3 links in the file aren't web addresses"))
    }
}
