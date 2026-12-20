import AppKit
import Darwin
import Foundation
import XCTest
@testable import Search

@MainActor
final class MarkdownDocumentTests: XCTestCase {
    private func directory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func file(_ text: String = "base") throws -> URL {
        let url = try directory().appendingPathComponent("notes #1.md")
        try Data(text.utf8).write(to: url)
        return url
    }

    func testMixedEndingsBOMAndDecomposedUnicodeSurviveAnEdit() throws {
        let body = "e\u{301}\r\none\rtwo\n🇳🇿"
        let url = try file("\u{feff}" + body)
        let document = try MarkdownDocument(url: url)
        XCTAssertEqual(document.url, url)
        XCTAssertEqual(Array(document.text.utf8), Array(body.utf8))
        let openedDraft = document.draft
        document.text = body.precomposedStringWithCanonicalMapping
        XCTAssertTrue(document.isDirty, "Canonically equivalent strings may have different bytes.")
        XCTAssertFalse(document.draft === openedDraft)
        XCTAssertEqual(Array(openedDraft.text.utf8), Array(body.utf8), "An in-flight preview keeps its original bytes.")
        document.text = body
        XCTAssertFalse(document.isDirty)
        document.text += "!"
        try document.save()
        XCTAssertEqual(try Data(contentsOf: url), Data(("\u{feff}" + body + "!").utf8))
        XCTAssertFalse(document.isDirty)
    }

    func testEmptyAndBOMOnlyAndLeadingLiteralBOM() throws {
        for input in ["", "\u{feff}", "\u{feff}\u{feff}title"] {
            let url = try file(input)
            let document = try MarkdownDocument(url: url)
            XCTAssertFalse(document.isDirty)
            document.text += "."
            try document.save()
            XCTAssertEqual(try Data(contentsOf: url), Data((input + ".").utf8))
        }
    }

    func testEditorReturnInUniformFilesAndMixedEndings() throws {
        for (original, expected) in [
            ("a\r\nb\r\n", "a\r\nb\r\n\r\nc"),
            ("a\rb\r", "a\rb\r\rc"),
            ("a\nb\n", "a\nb\n\nc"),
            ("a\r\nb\r", nil),
        ] {
            let url = try file(original)
            let document = try MarkdownDocument(url: url)
            let editor = NSTextView()
            editor.string = document.text
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            editor.insertNewline(nil)
            editor.insertText("c", replacementRange: editor.selectedRange())
            document.text = editor.string
            try document.save()
            XCTAssertEqual(try Data(contentsOf: url), Data((expected ?? editor.string).utf8))
            XCTAssertEqual(Data(document.text.utf8), Data(editor.string.utf8))
            XCTAssertFalse(document.isDirty)
        }
    }

    func testSavedEditorBaselineSurvivesRepeatedSaveMoreTypingUndoAndCleanSaveAs() throws {
        let original = "\u{feff}a\r\n"
        let url = try file(original)
        let document = try MarkdownDocument(url: url)
        let typed = "a\r\nb\n"
        document.text = typed
        try document.save()
        try document.save()
        XCTAssertEqual(document.text, typed)
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(try Data(contentsOf: url), Data((original + "b\r\n").utf8))
        document.text += "c\n"
        XCTAssertTrue(document.isDirty)
        document.text = typed
        XCTAssertFalse(document.isDirty)
        document.text += "d"
        document.discardChanges()
        XCTAssertEqual(document.text, typed)
        document.text += "e\n"
        try document.save()
        let expected = Data((original + "b\r\ne\r\n").utf8)
        XCTAssertEqual(try Data(contentsOf: url), expected)
        let copy = url.deletingLastPathComponent().appendingPathComponent("copy.md")
        try document.saveAs(to: copy)
        XCTAssertEqual(try Data(contentsOf: copy), expected)
        let opened = try MarkdownDocument(url: copy)
        XCTAssertEqual(opened.text, "a\r\nb\r\ne\r\n")
        XCTAssertFalse(opened.isDirty)
        let cleanCopy = copy.deletingLastPathComponent().appendingPathComponent("clean.md")
        try opened.saveAs(to: cleanCopy)
        XCTAssertEqual(try Data(contentsOf: cleanCopy), expected)
    }

    func testPastedWindowsLinesStaySingleLinesInCRFile() throws {
        let url = try file("\u{feff}one\r")
        let document = try MarkdownDocument(url: url)
        let editor = MarkdownEditor(document: document)
        let view = try XCTUnwrap(editor.scroll.documentView as? NSTextView)
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertNewline(nil)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("two\r\nthree", forType: .string)
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        try document.save()
        XCTAssertEqual(try Data(contentsOf: url), Data("\u{feff}one\r\rtwo\rthree".utf8))
        XCTAssertFalse(document.isDirty)
    }

    func testOffMainOpenKeepsOriginalRevisionForConflictDetection() async throws {
        let url = try file()
        let loaded = try await Task.detached {
            try MarkdownDocument.preload(url: url)
        }.value
        try Data("new contents".utf8).write(to: url)
        let document = MarkdownDocument(loaded: loaded)
        XCTAssertEqual(document.text, "base")
        document.text = "edit"
        XCTAssertThrowsError(try document.save())
        XCTAssertEqual(try Data(contentsOf: url), Data("new contents".utf8))
    }

    func testNoOpSaveDoesNotReplaceOrTouchFile() throws {
        let url = try file()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)
        let document = try MarkdownDocument(url: url)
        document.isEditing = true
        document.fullWidth = true
        document.text += "x"
        document.text.removeLast()
        try document.save()
        let after = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual(before[.systemFileNumber] as? NSNumber, after[.systemFileNumber] as? NSNumber)
        XCTAssertEqual(after[.modificationDate] as? Date, date)
        XCTAssertFalse(document.isDirty)
    }

    func testDuplicateTabsAndExternalInPlaceEditDoNotOverwriteNewerBytes() throws {
        let url = try file()
        let first = try MarkdownDocument(url: url)
        let second = try MarkdownDocument(url: url)
        first.text = "one!"
        second.text = "two!"
        try first.save()
        XCTAssertThrowsError(try second.save())
        XCTAssertTrue(second.isDirty)
        XCTAssertEqual(second.text, "two!")
        XCTAssertEqual(try Data(contentsOf: url), Data("one!".utf8))

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let date = try XCTUnwrap(attributes[.modificationDate] as? Date)
        try Data("ext!".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        first.text = "more"
        XCTAssertThrowsError(try first.save())
        XCTAssertEqual(try Data(contentsOf: url), Data("ext!".utf8))
    }

    func testSameBytesAtReplacedPathAreADifferentFile() throws {
        let url = try file()
        let document = try MarkdownDocument(url: url)
        document.text = "unsaved"
        try Data("base".utf8).write(to: url, options: .atomic)
        XCTAssertThrowsError(try document.saveAs(to: url))
        let alias = try directory().appendingPathComponent("folder")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url.deletingLastPathComponent())
        XCTAssertThrowsError(try document.saveAs(to: alias.appendingPathComponent(url.lastPathComponent)))
        XCTAssertEqual(try Data(contentsOf: url), Data("base".utf8))
        XCTAssertTrue(document.isDirty)
        let copy = try directory().appendingPathComponent(url.lastPathComponent)
        try document.saveAs(to: copy)
        document.text += " again"
        try document.save()
        XCTAssertEqual(try Data(contentsOf: copy), Data("unsaved again".utf8))
        XCTAssertEqual(try Data(contentsOf: url), Data("base".utf8))
    }

    func testDiscardRestoresLastSavedBytesInMemoryEvenAfterDeletion() throws {
        let url = try file("\u{feff}e\u{301}\r\n")
        let document = try MarkdownDocument(url: url)
        document.text += "saved"
        try document.save()
        document.text = "discard this"
        try FileManager.default.removeItem(at: url)
        document.discardChanges()
        XCTAssertEqual(Array(document.text.utf8), Array("e\u{301}\r\nsaved".utf8))
        XCTAssertFalse(document.isDirty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAtomicSavePreservesPermissionsAndOldOpenDescriptor() throws {
        let url = try file()
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: url.path)
        let old = try FileHandle(forReadingFrom: url)
        defer { try? old.close() }
        let document = try MarkdownDocument(url: url)
        document.text += "!"
        try document.save()
        XCTAssertEqual(try old.readToEnd(), Data("base".utf8))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o640)
        document.text += "?"
        try document.save()
        XCTAssertEqual(try Data(contentsOf: url), Data("base!?".utf8))
    }

    private func assertSaveConflictsWithPendingWrite(at url: URL, save: () throws -> Void) throws {
        let holdsFile = DispatchSemaphore(value: 0)
        let releaseFile = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            defer { finished.signal() }
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &error) { target in
                holdsFile.signal()
                guard releaseFile.wait(timeout: .now() + 5) == .success else {
                    return
                }
                do {
                    try Data("other edit".utf8).write(to: target)
                } catch {
                    XCTFail("Coordinated writer failed: \(error)")
                }
            }
            XCTAssertNil(error)
        }
        guard holdsFile.wait(timeout: .now() + 5) == .success else {
            return XCTFail("Writer never acquired file")
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { releaseFile.signal() }
        XCTAssertThrowsError(try save())
        XCTAssertEqual(finished.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(try Data(contentsOf: url), Data("other edit".utf8))
    }

    func testSaveChecksForConflictAfterAnAlreadyCoordinatedWriterFinishes() throws {
        let url = try file()
        let document = try MarkdownDocument(url: url)
        document.text = "my edit"
        try assertSaveConflictsWithPendingWrite(at: url) { try document.save() }
        XCTAssertTrue(document.isDirty)
    }

    func testSaveAsDoesNotOverwriteDestinationCreatedOrEditedWhileWaiting() throws {
        let source = try file()
        let document = try MarkdownDocument(url: source)
        document.text = "my draft"
        let destination = source.deletingLastPathComponent().appendingPathComponent("copy.md")
        for original in [nil, "old contents"] {
            if let original {
                try Data(original.utf8).write(to: destination)
            }
            try assertSaveConflictsWithPendingWrite(at: destination) { try document.saveAs(to: destination) }
            XCTAssertEqual(document.url, source)
            XCTAssertTrue(document.isDirty)
        }
    }

    func testMissingAndReadOnlyFilesKeepDraftRecoverableWithSaveAs() throws {
        let url = try file()
        let document = try MarkdownDocument(url: url)
        document.text = "mine"
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        XCTAssertThrowsError(try document.save())
        XCTAssertEqual(try Data(contentsOf: url), Data("base".utf8))
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try document.save())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(document.isDirty)
        let rescued = url.deletingLastPathComponent().appendingPathComponent("rescued.md")
        try document.saveAs(to: rescued)
        XCTAssertEqual(try Data(contentsOf: rescued), Data("mine".utf8))
        XCTAssertFalse(document.isDirty)
    }

    func testCancelFailedAndSuccessfulSaveAsAndSubsequentSave() throws {
        let url = try file("\u{feff}source\r\n")
        let document = try MarkdownDocument(url: url)
        document.text += "draft"
        let parent = url.deletingLastPathComponent()
        try document.saveAs(to: nil)
        XCTAssertEqual(document.url, url)
        XCTAssertTrue(document.isDirty)
        XCTAssertThrowsError(try document.saveAs(to: parent.appendingPathComponent("missing/draft.md")))
        XCTAssertEqual(document.url, url)
        XCTAssertTrue(document.isDirty)
        let destination = parent.appendingPathComponent("copy.md")
        try Data("replace me".utf8).write(to: destination)
        try document.saveAs(to: destination)
        XCTAssertEqual(document.url.standardizedFileURL, destination.standardizedFileURL)
        XCTAssertFalse(document.isDirty)
        document.text += "!"
        try document.save()
        XCTAssertEqual(try Data(contentsOf: url), Data("\u{feff}source\r\n".utf8))
        XCTAssertEqual(try Data(contentsOf: destination), Data("\u{feff}source\r\ndraft!".utf8))
    }

    func testWriteFailureRetainsOriginalTargetAndDraftForRetry() throws {
        let url = try file()
        let document = try MarkdownDocument(url: url)
        let folder = try directory()
        let destination = folder.appendingPathComponent("copy.md")
        document.text = "draft"
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: folder.path), "Requires an unprivileged user.")
        XCTAssertThrowsError(try document.saveAs(to: destination))
        XCTAssertEqual(document.url, url)
        XCTAssertTrue(document.isDirty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(try Data(contentsOf: url), Data("base".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try document.saveAs(to: destination)
        XCTAssertEqual(try Data(contentsOf: destination), Data("draft".utf8))
    }

    func testRejectsRemoteNonregularBinaryAndOversizeFiles() throws {
        let url = try file()
        let parent = url.deletingLastPathComponent()
        let fifo = parent.appendingPathComponent("pipe.md")
        XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
        let link = parent.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        for invalid in [
            URL(string: "https://example.invalid/a.md")!,
            URL(string: "file://example.invalid\(url.absoluteURL.path(percentEncoded: true))")!,
            parent,
            fifo,
            link,
        ] {
            XCTAssertThrowsError(try MarkdownDocument(url: invalid), invalid.absoluteString)
        }
        for invalid in [Data([0xFF]), Data([65, 0, 66]), Data(repeating: 65, count: LocalText.largest + 1)] {
            try invalid.write(to: url)
            XCTAssertThrowsError(try MarkdownDocument(url: url))
        }
    }

    func testOversizeOrNULDraftDoesNotModifyFile() throws {
        let url = try file()
        let document = try MarkdownDocument(url: url)
        for invalid in ["x\0y", String(repeating: "x", count: LocalText.largest + 1)] {
            document.text = invalid
            XCTAssertThrowsError(try document.save())
            XCTAssertTrue(document.isDirty)
            XCTAssertEqual(try Data(contentsOf: url), Data("base".utf8))
        }
    }
}
