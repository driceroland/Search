import AppKit
import XCTest
@testable import Search

/// File › Export Notes… (StickyNotesExport.swift): Markdown with the note's
/// formatting and pictures, JSON as data, pictures in a folder beside it.
@MainActor
final class StickyNotesExportTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func note(_ text: String, scope: PageNote.Scope = .page, rich: Data? = nil, images: [UUID]? = nil) -> PageNote {
        PageNote(scope: scope, key: scope == .site ? "example.com" : "example.com/a",
                 url: "https://example.com/a", title: "A page", text: text, rich: rich, images: images,
                 created: Date(timeIntervalSince1970: 1_000), edited: Date(timeIntervalSince1970: 2_000))
    }

    private func rich(_ parts: [(String, [NSAttributedString.Key: Any])]) -> Data {
        let made = NSMutableAttributedString()
        for (text, attributes) in parts {
            var all = NoteRich.base
            all.merge(attributes) { $1 }
            made.append(NSAttributedString(string: text, attributes: all))
        }
        return try! made.data(from: NSRange(location: 0, length: made.length),
                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    func testPlainNoteIsItsText() {
        XCTAssertEqual(NotesExport.markdown(note("Call back\nOn Tuesday"), picture: { _ in nil }), "Call back\nOn Tuesday")
    }

    func testFormattingBecomesMarkdown() {
        let size = NSFont.systemFontSize
        let bold = NSFontManager.shared.convert(NSFont.systemFont(ofSize: size), toHaveTrait: .boldFontMask)
        let data = rich([("Remember ", [:]), ("this ", [.font: bold]), ("and ", [:]),
                         ("the docs", [.link: URL(string: "https://docs.example.com/")!])])
        let made = NotesExport.markdown(note("Remember this and the docs", rich: data), picture: { _ in nil })
        XCTAssertEqual(made, "Remember **this** and [the docs](https://docs.example.com/)",
                       "marks round the words, the space after them outside")
    }

    func testPicturesStandWhereTheyAre() {
        let one = UUID(), two = UUID()
        let data = rich([("Before\n", [:]), (NoteRich.marker, [:]), ("\nAfter", [:])])
        let names = [one: "Search Notes pictures/1.png", two: "Search Notes pictures/2.jpg"]
        let made = NotesExport.markdown(note("Before\nAfter", rich: data, images: [one, two]), picture: { names[$0] })
        XCTAssertEqual(made, "Before\n![](Search%20Notes%20pictures/1.png)\nAfter\n\n![](Search%20Notes%20pictures/2.jpg)",
                       "the first in its place, one with no place at the end")
    }

    func testMarkdownFileHeadsEachNote() {
        let file = NotesExport.markdownFile([note("site words", scope: .site), note("page words")],
                                            exported: Date(), picture: { _ in nil })
        XCTAssertTrue(file.hasPrefix("# Search Notes\n\n2 notes, exported "), file)
        XCTAssertTrue(file.contains("## example.com\n\nEvery page on example.com · edited "), file)
        XCTAssertTrue(file.contains("## A page\n\n<https://example.com/a> · edited "), file)
        XCTAssertTrue(file.contains("page words"))
    }

    func testExportWritesBothKindsWithPictures() throws {
        let profile = UUID()
        let notes = StickyNotes.of(profile)
        defer { StickyNotes.forget(profile: profile) }
        let url = URL(string: "https://www.example.com/a")!
        notes.set(.page, for: url, title: "A page", text: "words")
        let picture = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let png = NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        let id = try XCTUnwrap(notes.pictures.keep(png))
        notes.set(.site, for: url, title: "", text: "", images: [id])

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notes-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let browser = Browser()
        let md = folder.appendingPathComponent("Search Notes.md")
        XCTAssertEqual(browser.exportNotes(profile, to: md), "2 notes exported")
        let text = try String(contentsOf: md, encoding: .utf8)
        XCTAssertTrue(text.contains("![](Search%20Notes%20pictures/1.png)"), text)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Search Notes pictures/1.png").path))

        let json = folder.appendingPathComponent("notes.json")
        browser.exportNotes(profile, to: json)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle = try decoder.decode(NotesExport.Bundle.self, from: Data(contentsOf: json))
        XCTAssertEqual(bundle.format, "search-notes")
        XCTAssertEqual(Set(bundle.notes.map(\.scope)), [.page, .site])
        XCTAssertEqual(bundle.notes.first { $0.scope == .site }?.pictures, ["notes pictures/1.png"])
        XCTAssertEqual(bundle.notes.first { $0.scope == .site }?.place, "example.com")
    }
}
