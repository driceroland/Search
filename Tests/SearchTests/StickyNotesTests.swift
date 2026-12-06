import Foundation
import XCTest
@testable import Search

/// Sticky Notes (StickyNotes.swift): which page and which site a note is
/// on, one note per place, deletes kept as marks, each profile's apart, and
/// still there after a relaunch.
@MainActor
final class StickyNotesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var files: [String] = []

    override func tearDown() {
        for name in files { try? FileManager.default.removeItem(at: Store.file(name)) }
        files = []
        super.tearDown()
    }

    private func fresh(_ name: String? = nil) -> StickyNotes {
        let name = name ?? "notes-test-\(UUID().uuidString).json"
        if !files.contains(name) { files.append(name) }
        return StickyNotes(file: name)
    }

    private func url(_ text: String) -> URL { URL(string: text)! }

    /// co.uk and com as public suffixes, without asking the system.
    private let suffix: (String) -> Bool = { ["com", "uk", "co.uk", "org"].contains($0) }

    // MARK: - keys

    func testSiteKeyIsTheRegistrableDomain() {
        XCTAssertEqual(StickyNotes.siteKey(for: url("https://www.site.com/a"), isSuffix: suffix), "site.com")
        XCTAssertEqual(StickyNotes.siteKey(for: url("https://site.com"), isSuffix: suffix), "site.com")
        XCTAssertEqual(StickyNotes.siteKey(for: url("https://shop.site.com/x?y=1"), isSuffix: suffix), "site.com",
                       "every subdomain shares the site's note")
        XCTAssertEqual(StickyNotes.siteKey(for: url("https://WWW.Site.COM/"), isSuffix: suffix), "site.com")
        XCTAssertEqual(StickyNotes.siteKey(for: url("https://news.bbc.co.uk/"), isSuffix: suffix), "bbc.co.uk",
                       "co.uk is a suffix, not a site")
        XCTAssertEqual(StickyNotes.siteKey(for: url("http://192.168.1.4:8080/"), isSuffix: suffix), "192.168.1.4")
    }

    func testPageKeyIgnoresFragmentAndSignIn() {
        let plain = StickyNotes.pageKey(for: url("https://site.com/page?q=1"))
        XCTAssertNotNil(plain)
        XCTAssertEqual(StickyNotes.pageKey(for: url("https://site.com/page?q=1#part")), plain)
        XCTAssertEqual(StickyNotes.pageKey(for: url("https://me:secret@site.com/page?q=1")), plain)
        XCTAssertEqual(StickyNotes.pageKey(for: url("https://site.com")), StickyNotes.pageKey(for: url("https://site.com/")))
        XCTAssertNotEqual(StickyNotes.pageKey(for: url("https://site.com/other")), plain)
        XCTAssertEqual(StickyNotes.pageKey(for: url("https://www.site.com/page?q=1")), plain, "www is the same page")
        XCTAssertNotEqual(StickyNotes.pageKey(for: url("https://shop.site.com/page?q=1")), plain,
                          "another subdomain is another page")
    }

    func testOnlyWebPagesCarryNotes() {
        for text in ["search://history", "file:///tmp/a.html", "about:blank", "data:text/plain,hi"] {
            XCTAssertNil(StickyNotes.pageKey(for: url(text)), text)
            XCTAssertNil(StickyNotes.siteKey(for: url(text), isSuffix: suffix), text)
        }
        XCTAssertNil(fresh().set(.page, for: url("search://settings"), title: "Settings", text: "no"))
    }

    // MARK: - notes

    func testPageAndSiteNotesAreApart() {
        let notes = fresh()
        notes.set(.page, for: url("https://www.example.com/one"), title: "One", text: "page note")
        notes.set(.site, for: url("https://www.example.com/one"), title: "One", text: "site note")
        let here = notes.notes(for: url("https://example.com/one#top"))
        XCTAssertEqual(here.page?.text, "page note")
        XCTAssertEqual(here.site?.text, "site note")
        let elsewhere = notes.notes(for: url("https://mail.example.com/inbox"))
        XCTAssertNil(elsewhere.page, "another page has no page note")
        XCTAssertEqual(elsewhere.site?.text, "site note", "a subdomain has the site's note")
        XCTAssertEqual(elsewhere.site?.title, "example.com", "a site's note is named for the site")
    }

    func testWritingAgainChangesTheOneNote() {
        let notes = fresh()
        let start = Date(timeIntervalSince1970: 1_000)
        let first = notes.set(.page, for: url("https://a.com/x"), title: "X", text: "one", at: start)
        let second = notes.set(.page, for: url("https://a.com/x"), title: "X", text: "two", at: start.addingTimeInterval(5))
        XCTAssertEqual(first?.id, second?.id, "one note per page")
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(second?.text, "two")
        XCTAssertEqual(second?.created, start)
        XCTAssertEqual(second?.edited, start.addingTimeInterval(5))
    }

    func testListIsNewestEditFirst() {
        let notes = fresh()
        let now = Date()
        notes.set(.page, for: url("https://a.com/"), title: "A", text: "a", at: now.addingTimeInterval(-30))
        notes.set(.page, for: url("https://b.com/"), title: "B", text: "b", at: now.addingTimeInterval(-20))
        notes.set(.site, for: url("https://c.com/"), title: "C", text: "c", at: now.addingTimeInterval(-10))
        XCTAssertEqual(notes.listed().map(\.text), ["c", "b", "a"])
        notes.set(.page, for: url("https://a.com/"), title: "A", text: "a again", at: now)
        XCTAssertEqual(notes.listed().map(\.text), ["a again", "c", "b"], "an edit moves it to the top")
        XCTAssertEqual(notes.listed(scope: .site).map(\.text), ["c"])
        XCTAssertEqual(notes.listed(matching: "AGAIN").map(\.text), ["a again"])
    }

    func testEmptyTextDeletesAndLeavesAMark() {
        let notes = fresh()
        let made = notes.set(.page, for: url("https://a.com/x"), title: "X", text: "keep")
        XCTAssertNil(notes.set(.page, for: url("https://a.com/x"), title: "X", text: "  \n "))
        XCTAssertNil(notes.note(.page, for: url("https://a.com/x")))
        XCTAssertEqual(notes.count, 0)
        XCTAssertEqual(notes.all.first?.id, made?.id)
        XCTAssertTrue(notes.all.first?.isDeleted == true, "a mark stays, for sync")
        XCTAssertEqual(notes.all.first?.text, "", "nothing of what it said")
        // Written again: a fresh note, the mark replaced.
        notes.set(.page, for: url("https://a.com/x"), title: "X", text: "back")
        XCTAssertEqual(notes.all.count, 1)
        XCTAssertEqual(notes.note(.page, for: url("https://a.com/x"))?.text, "back")
    }

    func testUndoOfADelete() {
        let notes = fresh()
        guard let made = notes.set(.site, for: url("https://a.com/"), title: "A", text: "remember") else {
            return XCTFail("no note made")
        }
        notes.delete(made.id)
        XCTAssertFalse(notes.hasNote(for: url("https://www.a.com/")))
        notes.restore(made)
        XCTAssertEqual(notes.note(.site, for: url("https://www.a.com/"))?.text, "remember")
        XCTAssertEqual(notes.all.count, 1)
    }

    func testDeleteAll() {
        let notes = fresh()
        notes.set(.page, for: url("https://a.com/"), title: "A", text: "a")
        notes.set(.site, for: url("https://b.com/"), title: "B", text: "b")
        notes.deleteAll()
        XCTAssertEqual(notes.count, 0)
        XCTAssertTrue(notes.listed().isEmpty)
    }

    func testTextIsCapped() {
        let notes = fresh()
        let long = String(repeating: "x", count: StickyNotes.longest + 50)
        XCTAssertEqual(notes.set(.page, for: url("https://a.com/"), title: "A", text: long)?.text.count, StickyNotes.longest)
    }

    func testOldMarksAreDropped() {
        let now = Date()
        let old = PageNote(scope: .page, key: "k1", url: nil, title: "", text: "", created: now,
                           edited: now.addingTimeInterval(-StickyNotes.tombstoneLasts - 60), deleted: true)
        let recent = PageNote(scope: .page, key: "k2", url: nil, title: "", text: "", created: now,
                              edited: now.addingTimeInterval(-60), deleted: true)
        let live = PageNote(scope: .page, key: "k3", url: nil, title: "", text: "x", created: now,
                            edited: now.addingTimeInterval(-StickyNotes.tombstoneLasts * 3))
        XCTAssertEqual(StickyNotes.tidied([old, recent, live], now: now).map(\.key), ["k2", "k3"],
                       "an old note stays; only old delete marks go")
    }

    func testKeptAcrossARelaunch() {
        let name = "notes-test-\(UUID().uuidString).json"
        let notes = fresh(name)
        notes.set(.page, for: url("https://a.com/x"), title: "X", text: "still here")
        Disk.drain()
        XCTAssertEqual(fresh(name).note(.page, for: url("https://a.com/x"))?.text, "still here")
    }

    func testEachProfileHasItsOwnFile() {
        XCTAssertEqual(StickyNotes.fileName(of: Profile.personalID), "notes.json")
        let other = UUID()
        XCTAssertEqual(StickyNotes.fileName(of: other), "notes-\(other.uuidString).json")
    }
}
