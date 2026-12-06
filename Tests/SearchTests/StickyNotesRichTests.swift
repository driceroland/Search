import AppKit
import Foundation
import XCTest
@testable import Search

/// What a sticky holds besides words (StickyNotesRich.swift): formatting
/// kept and read back, pictures scaled and kept, drops and pastes taken in.
@MainActor
final class StickyNotesRichTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var folders: [URL] = []
    private var boards: [NSPasteboard] = []

    override func tearDown() {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        for board in boards { board.releaseGlobally() }
        folders = []
        boards = []
        super.tearDown()
    }

    private func store() -> NoteImages {
        let images = NoteImages(folder: "note-images-test-\(UUID().uuidString)")
        folders.append(images.folder)
        return images
    }

    private func board() -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("notes-test-\(UUID().uuidString)"))
        board.clearContents()
        boards.append(board)
        return board
    }

    /// A picture of this many pixels, as PNG, with see-through parts or not.
    private func picture(_ width: Int, _ height: Int, clear: Bool = false) -> Data {
        let info = clear ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)!
        context.setFillColor(clear ? CGColor(red: 1, green: 0, blue: 0, alpha: 0.5) : CGColor(red: 1, green: 0.5, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    private func pixels(_ data: Data) -> (Int, Int) {
        let rep = NSBitmapImageRep(data: data)!
        return (rep.pixelsWide, rep.pixelsHigh)
    }

    // MARK: - pictures

    func testPicturesAreScaledToAtMost1600() throws {
        let (big, kind) = try XCTUnwrap(NoteImages.encoded(picture(3200, 1000)))
        XCTAssertEqual(kind, "jpg", "no see-through parts: JPEG")
        XCTAssertEqual(pixels(big).0, 1600)
        XCTAssertEqual(pixels(big).1, 500)
        let (small, _) = try XCTUnwrap(NoteImages.encoded(picture(300, 200)))
        XCTAssertEqual(pixels(small).0, 300, "a small picture is never made bigger")
        let (_, clearKind) = try XCTUnwrap(NoteImages.encoded(picture(40, 40, clear: true)))
        XCTAssertEqual(clearKind, "png", "see-through parts: PNG")
        XCTAssertNil(NoteImages.encoded(Data("not a picture".utf8)))
    }

    func testKeptPicturesAreReadBackAndTidied() throws {
        let images = store()
        let one = try XCTUnwrap(images.keep(picture(100, 80)))
        let two = try XCTUnwrap(images.keep(picture(100, 80)))
        XCTAssertNotNil(images.file(one))
        XCTAssertEqual(images.image(one)?.size, NSSize(width: 50, height: 40), "drawn at half its pixels")
        images.tidy(keeping: [one])
        let gone = expectation(description: "tidied")
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3) { gone.fulfill() }
        wait(for: [gone], timeout: 2)
        XCTAssertNotNil(images.file(one))
        XCTAssertNil(images.file(two), "a picture no note has is deleted")
    }

    func testPictureFitsTheStickysWidth() {
        XCTAssertEqual(NoteImageAttachment.fitted(NSSize(width: 800, height: 200), width: 400), NSSize(width: 400, height: 100))
        XCTAssertEqual(NoteImageAttachment.fitted(NSSize(width: 100, height: 50), width: 400), NSSize(width: 100, height: 50))
        XCTAssertEqual(NoteImageAttachment.fitted(NSSize(width: 200, height: 880), width: 400).height, NoteImageAttachment.tallest)
    }

    // MARK: - kept and shown

    func testPlainWordsKeepNoFormatting() {
        let kept = NoteRich.stored(NSAttributedString(string: "just words", attributes: NoteRich.base))
        XCTAssertEqual(kept.text, "just words")
        XCTAssertNil(kept.rich)
        XCTAssertTrue(kept.images.isEmpty)
    }

    func testFormattingAndPicturesComeBack() throws {
        let images = store()
        let first = try XCTUnwrap(images.keep(picture(60, 60)))
        let second = try XCTUnwrap(images.keep(picture(60, 60)))
        let text = NSMutableAttributedString(string: "Hello ", attributes: NoteRich.base)
        let bold = NSFontManager.shared.convert(StickyLayout.font, toHaveTrait: .boldFontMask)
        text.append(NSAttributedString(string: "bold", attributes: [.font: bold]))
        text.append(NSAttributedString(string: " ", attributes: NoteRich.base))
        var linked = NoteRich.base
        linked[.link] = URL(string: "https://example.com/")!
        text.append(NSAttributedString(string: "link", attributes: linked))
        text.append(NSAttributedString(attachment: NoteImageAttachment(id: first, image: images.image(first))))
        text.append(NSAttributedString(string: " end", attributes: NoteRich.base))
        text.append(NSAttributedString(attachment: NoteImageAttachment(id: second, image: images.image(second))))

        let kept = NoteRich.stored(text)
        XCTAssertEqual(kept.text, "Hello bold link end", "the words alone, for the list and the search")
        XCTAssertEqual(kept.images, [first, second], "the pictures, in order")
        XCTAssertNotNil(kept.rich)

        let note = PageNote(scope: .page, key: "k", url: nil, title: "", text: kept.text, rich: kept.rich,
                            images: kept.images, created: Date(), edited: Date())
        let back = NoteRich.shown(note, pictures: images)
        XCTAssertEqual(back.string.replacingOccurrences(of: NoteRich.object, with: ""), "Hello bold link end")
        var ids: [UUID] = []
        back.enumerateAttribute(.attachment, in: NSRange(location: 0, length: back.length)) { value, _, _ in
            if let picture = value as? NoteImageAttachment { ids.append(picture.id) }
        }
        XCTAssertEqual(ids, [first, second], "each picture back where it was")
        let boldAt = (back.string as NSString).range(of: "bold").location
        let font = try XCTUnwrap(back.attribute(.font, at: boldAt, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
        let linkAt = (back.string as NSString).range(of: "link").location
        XCTAssertEqual(back.attribute(.link, at: linkAt, effectiveRange: nil) as? URL, URL(string: "https://example.com/"))
        XCTAssertEqual(NoteRich.stored(back).rich, kept.rich, "read back and kept again: the same, so nothing is saved for nothing")
    }

    func testAPagesLooksAreLeftOnThePage() throws {
        let page = NSMutableAttributedString(string: "Big red serif", attributes: [
            .font: NSFont(name: "Times New Roman", size: 40) ?? NSFont.systemFont(ofSize: 40),
            .foregroundColor: NSColor.red, .backgroundColor: NSColor.blue,
        ])
        let tamed = NoteRich.tamed(page)
        let attributes = tamed.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual((attributes[.font] as? NSFont)?.pointSize, StickyLayout.font.pointSize)
        XCTAssertNil(attributes[.backgroundColor])
        XCTAssertEqual(attributes[.foregroundColor] as? NSColor, StickyColour.inkNS)
        let script = NSAttributedString(string: "x", attributes: [.link: URL(string: "javascript:alert(1)")!])
        XCTAssertNil(NoteRich.tamed(script).attribute(.link, at: 0, effectiveRange: nil), "only web and mail links")
    }

    func testAPictureMakesTheStickyTaller() throws {
        let images = store()
        let id = try XCTUnwrap(images.keep(picture(400, 200)))
        let words = NSAttributedString(string: "one line", attributes: NoteRich.base)
        let with = NSMutableAttributedString(attributedString: words)
        with.append(NSAttributedString(attachment: NoteImageAttachment(id: id, image: images.image(id))))
        XCTAssertGreaterThan(StickyLayout.measure(with, width: 300), StickyLayout.measure(words, width: 300) + 80)
    }

    // MARK: - dropped and pasted in

    func testADroppedPictureIsKept() throws {
        let images = store()
        let pb = board()
        pb.setData(picture(2000, 1000), forType: .png)
        guard case .text(let text) = NoteDrop.read(pb, pictures: images, room: 20) else { return XCTFail("not taken") }
        let picture = try XCTUnwrap(text.attribute(.attachment, at: 0, effectiveRange: nil) as? NoteImageAttachment)
        let file = try XCTUnwrap(images.file(picture.id))
        XCTAssertEqual(pixels(try Data(contentsOf: file)).0, 1600)
    }

    func testPictureFilesFromFinder() throws {
        let images = store()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("note-test-\(UUID().uuidString).png")
        try picture(50, 50).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let pb = board()
        pb.writeObjects([file as NSURL])
        guard case .text(let text) = NoteDrop.read(pb, pictures: images, room: 20) else { return XCTFail("not taken") }
        XCTAssertTrue(text.attribute(.attachment, at: 0, effectiveRange: nil) is NoteImageAttachment)
    }

    func testTwentyPicturesAtMost() {
        let images = store()
        let pb = board()
        pb.setData(picture(20, 20), forType: .png)
        guard case .full = NoteDrop.read(pb, pictures: images, room: 0) else { return XCTFail("a 21st picture taken") }
    }

    func testDroppedTextKeepsBoldAndLinks() throws {
        let images = store()
        let source = NSMutableAttributedString(string: "Read ", attributes: [.font: NSFont(name: "Georgia", size: 22) ?? NSFont.systemFont(ofSize: 22)])
        source.append(NSAttributedString(string: "this", attributes: [
            .font: NSFontManager.shared.convert(NSFont.systemFont(ofSize: 22), toHaveTrait: .boldFontMask),
            .link: URL(string: "https://example.com/a")!,
        ]))
        let rtf = try source.data(from: NSRange(location: 0, length: source.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let pb = board()
        pb.declareTypes([.rtf, .string, .tiff], owner: nil)
        pb.setData(rtf, forType: .rtf)
        pb.setString("Read this", forType: .string)
        pb.setData(NSImage(data: picture(10, 10))!.tiffRepresentation!, forType: .tiff)
        guard case .text(let text) = NoteDrop.read(pb, pictures: images, room: 20) else { return XCTFail("not taken") }
        XCTAssertEqual(text.string, "Read this", "a selection is its words, not a picture of them")
        let at = (text.string as NSString).range(of: "this").location
        XCTAssertNotNil(text.attribute(.link, at: at, effectiveRange: nil))
        XCTAssertTrue(((text.attribute(.font, at: at, effectiveRange: nil) as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold)) == true)
        XCTAssertEqual((text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, StickyLayout.font.pointSize)
    }

    func testALinkAloneIsItsNameLinked() {
        let images = store()
        let pb = board()
        pb.declareTypes([.URL, NoteDrop.urlName, .string], owner: nil)
        (URL(string: "https://example.com/page")! as NSURL).write(to: pb)
        pb.setString("A page", forType: NoteDrop.urlName)
        guard case .text(let text) = NoteDrop.read(pb, pictures: images, room: 20) else { return XCTFail("not taken") }
        XCTAssertEqual(text.string, "A page")
        XCTAssertEqual(text.attribute(.link, at: 0, effectiveRange: nil) as? URL, URL(string: "https://example.com/page"))
    }

    func testPasteGoesInAtTheCaret() {
        let images = store()
        let view = NoteTextNSView(usingTextLayoutManager: false)
        view.isRichText = true
        view.pictures = images
        view.textStorage?.setAttributedString(NSAttributedString(string: "ab", attributes: NoteRich.base))
        view.setSelectedRange(NSRange(location: 1, length: 0))
        let pb = board()
        pb.setString("XY", forType: .string)
        XCTAssertTrue(view.take(pb))
        XCTAssertEqual(view.string, "aXYb")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testAPictureGoesOnALineOfItsOwn() throws {
        let images = store()
        let view = NoteTextNSView(usingTextLayoutManager: false)
        view.isRichText = true
        view.pictures = images
        view.textStorage?.setAttributedString(NSAttributedString(string: "beforeafter", attributes: NoteRich.base))
        view.setSelectedRange(NSRange(location: 6, length: 0))
        let pb = board()
        pb.setData(picture(40, 40), forType: .png)
        XCTAssertTrue(view.take(pb))
        XCTAssertEqual(view.string, "before\n\u{FFFC}\nafter")
        XCTAssertEqual(NoteRich.stored(view.attributedString()).text, "before\n\nafter", "the words stay apart")
    }

    // MARK: - in the store

    func testANoteOfOnlyAPictureIsANote() throws {
        let notes = StickyNotes(file: "notes-test-\(UUID().uuidString).json")
        folders.append(notes.file)
        folders.append(notes.pictures.folder)
        let id = try XCTUnwrap(notes.pictures.keep(picture(30, 30)))
        let url = URL(string: "https://a.com/x")!
        let made = notes.set(.page, for: url, title: "X", text: "", rich: Data("{}".utf8), images: [id])
        XCTAssertNotNil(made, "a picture alone is something written")
        XCTAssertEqual(notes.note(.page, for: url)?.pictures, [id])
        notes.delete(try XCTUnwrap(made).id)
        XCTAssertNil(notes.all.first?.images, "deleted: nothing of it kept but the mark")
        XCTAssertNil(notes.all.first?.rich)
    }

    func testEachProfilesPicturesFolder() {
        XCTAssertEqual(StickyNotes.imagesFolder(for: "notes.json"), "note-images")
        let id = UUID()
        XCTAssertEqual(StickyNotes.imagesFolder(for: "notes-\(id.uuidString).json"), "note-images-\(id.uuidString)")
    }
}
