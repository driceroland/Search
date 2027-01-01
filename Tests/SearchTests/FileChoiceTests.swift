import UniformTypeIdentifiers
import WebKit
import XCTest
@testable import Search

/// A page's file chooser is answered exactly once: WebKit ends Search when
/// its reply is let go unanswered, or called twice.
@MainActor
final class FileChoiceTests: XCTestCase {
    func testLetGoUnansweredAnswersCancelled() {
        var answers: [[URL]?] = []
        var choice: FileChoice? = FileChoice { answers.append($0) }
        // As AppKit does when it drops a sheet's completion without calling it.
        var finish: (([URL]?) -> Void)? = choice!.answer
        choice = nil
        XCTAssertTrue(answers.isEmpty)
        finish = nil
        XCTAssertNil(finish)
        XCTAssertEqual(answers.count, 1)
        XCTAssertNil(answers[0] as [URL]?)
    }

    func testAnsweredOnceOnly() {
        var answers: [[URL]?] = []
        let file = URL(fileURLWithPath: "/tmp/a.txt")
        do {
            let answer = FileChoice { answers.append($0) }.answer
            answer([file])
            answer(nil)
        }
        XCTAssertEqual(answers.count, 1)
        XCTAssertEqual(answers[0], [file])
    }

    func testTypesAFieldTakes() {
        let xlsx = UTType(filenameExtension: "xlsx")!
        XCTAssertEqual(FileChoice.types(mimes: [], extensions: ["xlsx"]), [xlsx])
        XCTAssertEqual(FileChoice.types(mimes: ["application/pdf"], extensions: ["pdf"]), [.pdf])
        XCTAssertEqual(FileChoice.types(mimes: ["image/*"], extensions: ["png"]), [.png])
        // A file is typed by its last extension.
        XCTAssertEqual(FileChoice.types(mimes: [], extensions: ["tar.gz"]), [.gzip])
        // An extension no app has claimed still picks its own files.
        XCTAssertEqual(FileChoice.types(mimes: [], extensions: ["foo"]), [UTType(filenameExtension: "foo")!])
    }

    func testEveryFileWhenATypeIsUnknownOrNoneIsNamed() {
        XCTAssertEqual(FileChoice.types(mimes: [], extensions: []), [])
        XCTAssertEqual(FileChoice.types(mimes: ["*/*"], extensions: ["pdf"]), [])
        XCTAssertEqual(FileChoice.types(mimes: ["application/x-unknown"], extensions: ["pdf"]), [])
        XCTAssertEqual(FileChoice.types(mimes: ["application/octet-stream"], extensions: ["bin"]), [], "any file at all")
    }

    /// Any file can still be chosen, a tick away.
    @MainActor
    func testShowAllFilesLiftsTheFilter() throws {
        _ = NSApplication.shared
        let panel = NSOpenPanel()
        FileChoice.offer([], in: panel)
        XCTAssertNil(panel.accessoryView, "nothing filtered, nothing to lift")
        FileChoice.offer([.pdf], in: panel)
        XCTAssertEqual(panel.allowedContentTypes, [.pdf])
        let box = try XCTUnwrap(panel.accessoryView?.subviews.compactMap { $0 as? NSButton }.first)
        box.performClick(nil)
        XCTAssertEqual(panel.allowedContentTypes, [])
        box.performClick(nil)
        XCTAssertEqual(panel.allowedContentTypes, [.pdf])
    }

    /// The names WebKit keeps the field's accept under, still there.
    func testWebKitStillSaysWhatAFieldTakes() {
        for name in ["_acceptedMIMETypes", "_allowedFileExtensions"] {
            XCTAssertTrue(WKOpenPanelParameters.instancesRespond(to: NSSelectorFromString(name)), name)
        }
    }

    /// What WebKit really hands over, from a page's own field: photos in every
    /// format a Mac keeps them in, and every file where nothing usable is named.
    @MainActor
    func testWhatAPagesFieldComesTo() async throws {
        final class Asked: NSObject, WKUIDelegate {
            var types: (([UTType]) -> Void)?
            func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                         initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
                types?(FileChoice.types(for: parameters))
                completionHandler(nil)
            }
        }
        let asked = Asked()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        web.uiDelegate = asked
        func types(_ accept: String) async -> [UTType]? {
            var got: [UTType]?
            let done = expectation(description: accept)
            asked.types = { got = $0; done.fulfill() }
            _ = try? await web.evaluateJavaScript(
                "document.body.innerHTML = \"<input type=file accept='\(accept)'>\"; document.querySelector('input').click(); 1")
            await fulfillment(of: [done], timeout: 20)
            return got
        }
        for accept in ["image/*", "IMAGE/*", ".jpg"] {
            let given = await types(accept)
            let photos = try XCTUnwrap(given, accept)
            XCTAssertTrue(photos.contains(.jpeg) && photos.contains(.heic), accept)
            XCTAssertFalse(photos.contains(.pdf), accept)
        }
        for accept in ["", "*", "pdf", "*/*", "text/*", "application/x-unknown,.pdf"] {
            let given = await types(accept)
            XCTAssertEqual(given, [], "\(accept): every file")
        }
    }
}
