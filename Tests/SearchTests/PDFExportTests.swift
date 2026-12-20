import AppKit
import PDFKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class PDFExportTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        // Nothing shown; whether the app is active is the system's to say
        // in a busy run (see PopupGestureRelayTests).
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "a window was shown")
    }

    func testExportKeepsRequestedTabAfterActiveTabChanges() async throws {
        let browser = Browser(record: WindowRecord())
        let requested = try await page("Requested page", in: browser)
        let other = try await page("Different active page", in: browser)
        browser.activeID = requested.id
        let captured = try XCTUnwrap(browser.active)
        browser.activeID = other.id

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Search-PDF-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(captured, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let text = try XCTUnwrap(PDFDocument(url: file)?.string)
        XCTAssertTrue(text.contains("Requested page"), "Exported the wrong tab: \(text)")
        XCTAssertFalse(text.contains("Different active page"))
    }

    /// A bank statement's way: the document one window tall, the lines
    /// scrolling in a box inside it. The PDF has every line, and the page
    /// is left as it was, the box scrolled where it was (idea 1762).
    func testExportTakesAllOfABoxThatScrolls() async throws {
        let browser = Browser(record: WindowRecord())
        let lines = (1...300).map { "<p>Statement line \($0)</p>" }.joined()
        let html = """
        <html><body style="margin:0;height:100vh;overflow:hidden">
        <div id="app" style="position:absolute;top:0;bottom:0;left:0;right:0;display:flex;flex-direction:column">
        <header style="height:40px">Bank</header>
        <main id="box" style="flex:1;overflow-y:auto">\(lines)<p>End of statement</p></main>
        </div></body></html>
        """
        let tab = try await page("End of statement", html: html, in: browser)
        _ = try await tab.web.evaluateJavaScript("document.getElementById('box').scrollTop = 120")

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Search-PDF-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(tab, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let text = try XCTUnwrap(PDFDocument(url: file)?.string)
        XCTAssertTrue(text.contains("Statement line 300"), "The box was cut at the window")
        XCTAssertTrue(text.contains("End of statement"))

        let after = try await tab.web.evaluateJavaScript("""
        [getComputedStyle(document.getElementById('box')).overflowY,
         document.getElementById('box').scrollTop,
         document.getElementById('box').getAttribute('style'),
         document.getElementById('app').getAttribute('style'),
         document.scrollingElement.scrollHeight <= innerHeight + 2,
         typeof window.__searchPDFKept]
        """) as? [Any]
        let values = try XCTUnwrap(after)
        XCTAssertEqual(values[0] as? String, "auto")
        XCTAssertEqual((values[1] as? NSNumber)?.intValue, 120)
        XCTAssertEqual(values[2] as? String, "flex:1;overflow-y:auto")
        XCTAssertEqual(
            values[3] as? String,
            "position:absolute;top:0;bottom:0;left:0;right:0;display:flex;flex-direction:column"
        )
        XCTAssertEqual(values[4] as? Bool, true)
        XCTAssertEqual(values[5] as? String, "undefined", "the page saw what Search kept")
    }

    /// A page that scrolls itself is exported as before, its styles never
    /// touched.
    func testExportLeavesAPageThatScrollsItself() async throws {
        let browser = Browser(record: WindowRecord())
        let lines = (1...200).map { "<p>Article line \($0)</p>" }.joined()
        let html = "<html><body><div id=\"side\" style=\"height:200px;overflow:auto\">\((1...50).map { "<p>side \($0)</p>" }.joined())</div>\(lines)<p>The end</p></body></html>"
        let tab = try await page("The end", html: html, in: browser)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Search-PDF-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(tab, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let text = try XCTUnwrap(PDFDocument(url: file)?.string)
        XCTAssertTrue(text.contains("Article line 200"))
        XCTAssertFalse(text.contains("side 50"), "a small box inside a scrolling page was let out")
    }

    /// A PDF open in a tab (a bill, a statement) is saved whole, as it
    /// came, not as the part of WebKit's viewer that was on screen.
    func testExportOfAnOpenPDFKeepsEveryPage() async throws {
        let browser = Browser(record: WindowRecord())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Search-PDF-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("bill.pdf")
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for n in 1...3 {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            NSAttributedString(string: "Bill page \(n)", attributes: [.font: NSFont.systemFont(ofSize: 24)])
                .draw(at: NSPoint(x: 72, y: 700))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        try (data as Data).write(to: source)

        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 300)
        let opened = Date().addingTimeInterval(15)
        while tab.web.url?.absoluteString != "about:blank" || tab.web.isLoading {
            guard Date() < opened else {
                throw XCTSkip("about:blank never opened")
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        tab.web.loadFileURL(source, allowingReadAccessTo: folder)
        let deadline = Date().addingTimeInterval(15)
        while !(tab.showsPDF && !tab.web.isLoading) {
            guard Date() < deadline else {
                throw XCTSkip("this WebKit didn't show the PDF itself")
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let handed = await withCheckedContinuation { continuation in
            Browser.displayedPDF(in: tab) { continuation.resume(returning: $0) }
        }
        try XCTSkipIf(handed == nil, "this WebKit doesn't hand over the PDF")

        let file = folder.appendingPathComponent("export.pdf")
        let worked = await withCheckedContinuation { continuation in
            browser.exportPDF(tab, to: file) { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(worked)
        let exported = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertEqual(exported.pageCount, 3, "only part of the PDF was exported")
        XCTAssertTrue(exported.string?.contains("Bill page 3") == true)
    }

    private func page(_ text: String, html: String? = nil, in browser: Browser) async throws -> Search.Tab {
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        // Browser.open doesn't load at once: the tab's address goes in at
        // its turn (Shield.whenReady, LoadTurns). Loaded before that, the
        // page was replaced by about:blank a moment later.
        let opened = Date().addingTimeInterval(15)
        while tab.web.url?.absoluteString != "about:blank" || tab.web.isLoading {
            guard Date() < opened else {
                throw NSError(
                    domain: "PDFExportTests",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "about:blank never opened"]
                )
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        tab.web.loadHTMLString(
            html ?? "<html><body><h1>\(text)</h1></body></html>",
            baseURL: URL(string: "https://example.invalid/")
        )
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if !tab.web.isLoading,
               let body = try? await tab.web.evaluateJavaScript("document.body.innerText"),
               (body as? String)?.contains(text) == true {
                XCTAssertFalse(tab.isBlank)
                return tab
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw NSError(domain: "PDFExportTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Page did not load"])
    }
}
