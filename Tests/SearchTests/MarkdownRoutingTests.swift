import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class MarkdownRoutingTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyLocalMarkdownExtensions() {
        for name in ["a.md", "b.MARKDOWN"] {
            let url = URL(fileURLWithPath: "/path/\(name)")
            XCTAssertTrue(LocalMarkdown.accepts(url, enabled: true))
            XCTAssertFalse(LocalMarkdown.accepts(url, enabled: false))
        }
        for address in ["https://example.org/README.md", "file://server/share/a.md", "file:///a.md.txt"] {
            XCTAssertFalse(LocalMarkdown.accepts(URL(string: address)!, enabled: true))
        }
    }

    private func finishOpening(_ tab: Tab) async throws {
        let deadline = Date().addingTimeInterval(5)
        while tab.loading && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(tab.loading)
    }

    func testRemotePreviewRequiresASuccessfulMarkdownResponse() throws {
        func accepts(_ address: String, type: String, status: Int = 200, bytes: Int = 512) throws -> Bool {
            let response = try XCTUnwrap(HTTPURLResponse(
                url: XCTUnwrap(URL(string: address)),
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": type,
                    "Content-Length": String(bytes),
                ]
            ))
            return RemoteMarkdown.accepts(response)
        }
        let note = "https://example.org/note.markdown?rev=2"
        XCTAssertTrue(try accepts(note, type: "text/plain; charset=utf-8", bytes: LocalText.largest))
        XCTAssertTrue(try accepts("https://example.org/export", type: "text/x-markdown"))
        XCTAssertFalse(try accepts(note, type: "application/octet-stream"))
        XCTAssertFalse(try accepts(note, type: "text/html"))
        XCTAssertFalse(try accepts(note, type: "text/markdown", status: 403))
        XCTAssertFalse(try accepts(note, type: "text/markdown", status: 404))
        XCTAssertFalse(try accepts(note, type: "text/markdown", bytes: LocalText.largest + 1))
        XCTAssertFalse(try accepts("https://example.org/export?name=a.md", type: "text/plain"))
        XCTAssertFalse(try accepts("file:///tmp/note.md", type: "text/markdown"))
    }

    func testRemoteMarkdownUsesLoadedResponseAndNeverOpensEditor() async throws {
        let path = "/api/sessions/sample/outputs/warehouse-access.MD"
        let server = try LocalPageServer([
            path: .init(
                type: "text/plain; charset=utf-8",
                body: "# Café\n\n[Details](details)\n\n<script>bad()</script>"
            ),
            "/notes": .init(type: "text/markdown; charset=utf-8", body: "# Notes"),
            "/login.md": .init(type: "text/html", body: "<title>Sign in</title><pre># Sign in</pre>"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let tab = browser.open(server.url(path + "?revision=2#café"), foreground: true)

        func waitForTitle(_ title: String) async throws {
            let deadline = Date().addingTimeInterval(5)
            while tab.built?.title != title && Date() < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(tab.built?.title, title)
        }
        try await waitForTitle("Café")
        let web = try XCTUnwrap(tab.built)
        let link = try await web.evaluateJavaScript("document.querySelector('main a')?.href ?? ''")
        XCTAssertEqual(link as? String, server.url("/api/sessions/sample/outputs/details").absoluteString)
        let literal = try await web.evaluateJavaScript("document.body.textContent.includes('<script>bad()</script>')")
        XCTAssertEqual(literal as? Bool, true)
        XCTAssertEqual(server.requests.filter { $0 == path }.count, 1)
        XCTAssertNil(tab.markdown)
        XCTAssertFalse(tab.saveMarkdown())

        tab.go(to: server.url("/notes"))
        try await waitForTitle("Notes")
        tab.go(to: server.url("/login.md"))
        try await waitForTitle("Sign in")
        let raw = try await web.evaluateJavaScript("document.querySelector('pre')?.textContent")
        XCTAssertEqual(raw as? String, "# Sign in")

        browser.prefs.localMarkdown = false
        let generation = tab.documentGeneration
        tab.go(to: server.url("/notes"))
        let deadline = Date().addingTimeInterval(5)
        while (tab.documentGeneration == generation || tab.loading) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let unformatted = try await web.evaluateJavaScript("document.querySelector('pre')?.textContent")
        XCTAssertEqual(unformatted as? String, "# Notes")
    }

    func testHistoryAcrossLocalMarkdownLink() async throws {
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = directory.appendingPathComponent("start.html")
        let index = directory.appendingPathComponent("index.html")
        let note = directory.appendingPathComponent("note.md")
        try Data("<title>Start</title><a href='index.html'>Index</a>".utf8).write(to: start)
        try Data("<title>Index</title><a href='note.md'>Note</a><a href='start.html'>Start</a>".utf8).write(to: index)
        try Data("# First".utf8).write(to: note)
        let tab = browser.open(start, foreground: true)
        func waitForPage(_ title: String) async throws {
            let deadline = Date().addingTimeInterval(5)
            while (tab.built?.title != title || tab.loading), Date() < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(tab.built?.title, title)
        }
        func followLink(_ selector: String = "a") async throws {
            let view = try XCTUnwrap(tab.built)
            _ = try await view.evaluateJavaScript("document.querySelector('\(selector)').click(); 1")
        }
        try await waitForPage("Start")
        try await followLink()
        try await waitForPage("Index")
        try await followLink()
        let deadline = Date().addingTimeInterval(5)
        while tab.markdown == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let draft = try XCTUnwrap(tab.markdown)
        XCTAssertNil(tab.built)
        XCTAssertEqual(tab.stepURL(back: true)?.lastPathComponent, "index.html")
        guard tab.canGoBack else {
            return XCTFail("Opening the document lost Back to Index")
        }

        draft.text += " unsaved"
        defer { draft.discardChanges() }
        let method = try XCTUnwrap(class_getInstanceMethod(NSAlert.self, #selector(NSAlert.runModal)))
        var prompts = [String]()
        let cancel: @convention(block) (NSAlert) -> Int = { alert in
            prompts.append(alert.messageText)
            return NSApplication.ModalResponse.alertSecondButtonReturn.rawValue
        }
        do {
            let previous = method_setImplementation(method, imp_implementationWithBlock(cancel))
            defer { imp_removeBlock(method_setImplementation(method, previous)) }
            tab.back()
        }
        XCTAssertEqual(prompts.count, 1)
        XCTAssertTrue(tab.markdown === draft && draft.isDirty)
        XCTAssertEqual(try Data(contentsOf: note), Data("# First".utf8))
        draft.discardChanges()
        try Data("# Reloaded".utf8).write(to: note)
        tab.reload()
        try await finishOpening(tab)
        XCTAssertEqual(tab.markdown?.text, "# Reloaded")

        tab.back()
        try await waitForPage("Index")
        XCTAssertEqual(tab.stepURL(back: false)?.lastPathComponent, "note.md")
        let generation = tab.documentGeneration
        tab.reload()
        let reloadDeadline = Date().addingTimeInterval(5)
        while tab.documentGeneration == generation && Date() < reloadDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotEqual(tab.documentGeneration, generation)
        XCTAssertEqual(tab.stepURL(back: false)?.lastPathComponent, "note.md")
        tab.back()
        try await waitForPage("Start")
        tab.forward()
        XCTAssertEqual(tab.address?.lastPathComponent, "index.html")
        tab.forward()
        try await finishOpening(tab)
        XCTAssertEqual(tab.markdown?.text, "# Reloaded")
        XCTAssertFalse(tab.canGoForward)

        tab.go(to: start)
        try await waitForPage("Start")
        tab.back()
        try await finishOpening(tab)
        XCTAssertEqual(tab.markdown?.text, "# Reloaded")
        tab.back()
        try await waitForPage("Index")
        try await followLink("a:last-child")
        try await waitForPage("Start")
        XCTAssertFalse(tab.canGoForward, "A different navigation replaces the old Forward path")
        tab.go(to: note)
        try await finishOpening(tab)
        XCTAssertTrue(tab.canGoBack)
        tab.rest()
        XCTAssertFalse(tab.canGoBack)
    }

    func testOpeningRestoringAndDisablingWithDraft() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).markdown")
        try Data("# Café\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        browser.prefs.localMarkdown = false
        let raw = browser.open(file, foreground: true)
        XCTAssertNil(raw.markdown)
        XCTAssertTrue(raw.isWeb)

        browser.prefs.localMarkdown = true
        raw.reload()
        try await finishOpening(raw)
        let doc = try XCTUnwrap(raw.markdown)
        XCTAssertFalse(raw.isWeb)
        XCTAssertNil(raw.built, "The Markdown surface has no browser bridge")
        XCTAssertFalse(doc.isEditing)
        doc.isEditing = true
        doc.text += "\nA change"
        doc.isEditing = false
        browser.prefs.localMarkdown = false
        let next = browser.open(file, foreground: true)
        XCTAssertNil(next.markdown)
        browser.select(raw)
        XCTAssertTrue(raw.markdown === doc)
        XCTAssertTrue(doc.isDirty)
        XCTAssertEqual(try Data(contentsOf: file), Data("# Café\n".utf8))
        XCTAssertTrue(raw.saveMarkdown())
        XCTAssertEqual(try Data(contentsOf: file), Data(doc.text.utf8))

        raw.reload()
        XCTAssertTrue(raw.isWeb)
        XCTAssertNil(raw.markdown)
        browser.prefs.localMarkdown = true
        next.restore(url: file, title: "Restored")
        XCTAssertTrue(next.wake())
        try await finishOpening(next)
        XCTAssertEqual(next.markdown?.text, doc.text)
    }

    func testInvalidFileNeverBecomesAnEmptyEditor() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).md")
        let bytes = Data([255, 0, 128])
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let tab = browser.open(file, foreground: true)
        try await finishOpening(tab)
        XCTAssertNil(tab.markdown)
        XCTAssertNotNil(tab.failure)
        XCTAssertFalse(tab.isWeb)
        XCTAssertFalse(tab.saveMarkdown())
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testFileDeliveryDropAndSupersededOpen() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("First.md")
        let second = folder.appendingPathComponent("Second.md")
        try Data("# First".utf8).write(to: first)
        try Data("# Second".utf8).write(to: second)

        browser.arrive(first)
        let delivered = try XCTUnwrap(browser.active)
        delivered.go(to: second)
        try await finishOpening(delivered)
        XCTAssertEqual(delivered.markdown?.url, second)
        XCTAssertEqual(delivered.markdown?.text, "# Second")

        XCTAssertTrue(browser.take([NSItemProvider(object: first as NSURL)]))
        let deadline = Date().addingTimeInterval(5)
        while browser.active === delivered && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let dropped = try XCTUnwrap(browser.active)
        XCTAssertFalse(dropped === delivered)
        try await finishOpening(dropped)
        XCTAssertEqual(dropped.markdown?.text, "# First")
        dropped.go(to: second)
        browser.close(dropped)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertNil(dropped.markdown)
        XCTAssertEqual(delivered.markdown?.text, "# Second")
    }

    func testSaveAsRetargetsOnlyTheRequestedTabAfterSuccess() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let wasEnabled = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = wasEnabled
            browser.closeAll()
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("source.md")
        let copy = directory.appendingPathComponent("revised.md")
        try Data("original".utf8).write(to: original)
        let tab = browser.open(original, foreground: true)
        try await finishOpening(tab)
        let document = try XCTUnwrap(tab.markdown)
        let other = browser.open(original, foreground: true)
        document.text = "unsaved"
        XCTAssertThrowsError(try tab.saveMarkdownCopy(document, to: directory))
        XCTAssertEqual(tab.address, original)
        XCTAssertTrue(document.isDirty)
        try tab.saveMarkdownCopy(document, to: copy)
        XCTAssertEqual(tab.address, copy)
        XCTAssertEqual(tab.title, "revised.md")
        XCTAssertEqual(other.address, original)
        document.text += " again"
        XCTAssertTrue(tab.saveMarkdown())
        XCTAssertEqual(try Data(contentsOf: copy), Data("unsaved again".utf8))
        XCTAssertEqual(try Data(contentsOf: original), Data("original".utf8))
    }

    func testIndirectTeardownKeepsTheDraftWithoutReopeningTheFile() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let original = browser.prefs.localMarkdown
        browser.prefs.localMarkdown = true
        defer {
            browser.prefs.localMarkdown = original
            browser.closeAll()
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).md")
        try Data("before".utf8).write(to: file)
        let tab = browser.open(file, foreground: true)
        try await finishOpening(tab)
        let doc = try XCTUnwrap(tab.markdown)
        doc.text = "only in memory"
        defer { doc.discardChanges() }
        try FileManager.default.removeItem(at: file)
        tab.close()
        let deadline = Date().addingTimeInterval(2)
        while browser.active === tab && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(browser.active?.markdown === doc)
        XCTAssertTrue(doc.isDirty)
        XCTAssertEqual(doc.text, "only in memory")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
