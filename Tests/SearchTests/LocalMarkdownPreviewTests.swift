import ImageIO
import WebKit
import XCTest
@testable import Search

final class LocalMarkdownPreviewTests: XCTestCase {
    private let png =
        Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aAvsAAAAASUVORK5CYII="
        )!

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testLocalMarkupAnchorsAndFallbacks() {
        XCTAssertEqual(Markdown.escape("\"\u{301}<\u{301}"), "&quot;\u{301}&lt;\u{301}")
        let page = LocalPreviewDocument.render(text: """
        # Notes
        [Contents](#notes)

        - [x] finished
        - next

        | A | B |
        |---|---|
        | 1 | 2 |

        ```swift
        let a = "<script>"
        ```

        ```mermaid
        flowchart LR
        A --> B
        ```

        <script>alert(1)</script>

        > See llms.txt for the example.

        <Card title="A component">
        Notes inside it.
        </Card>

            indented code
        """, url: URL(fileURLWithPath: "/Notes.md"), fullWidth: false)
        for fragment in [
            "<h1 id=\"notes\">",
            "href=\"#notes\"",
            "type=\"checkbox\" checked disabled",
            "<table>",
            "<span class=\"keyword\">let</span>",
            "&lt;script&gt;",
            "Mermaid diagram source",
            "A --&gt; B",
            "See llms.txt for the example.",
            "&lt;Card title=",
            "Notes inside it.",
            "<code>indented code</code>",
        ] {
            XCTAssertTrue(page.html.contains(fragment), fragment)
        }
        XCTAssertFalse(page.html.contains("<script>"))
        XCTAssertTrue(page.isAnchor(URL(string: "#notes", relativeTo: page.url)!.absoluteURL))
        XCTAssertFalse(page.isAnchor(URL(string: "https://example.com/document#notes")!))
    }

    func testReadmeExampleKeepsReferenceDefinitionsInsideItsOuterFence() {
        let page = LocalPreviewDocument.render(text: """
        ````markdown
        ```swift
        [manual]: https://example.invalid/example
        ```
        ````

        [manual]: https://example.invalid/actual
        See [manual].
        """, url: URL(fileURLWithPath: "/Notes.md"), fullWidth: false)
        XCTAssertTrue(page.html.contains("[manual]: https://example.invalid/example"))
        XCTAssertTrue(page.html.contains("href=\"https://example.invalid/actual\""))
    }

    func testOversizedDraftOrExcessiveLinesPausesOnlyThePreview() {
        let url = URL(fileURLWithPath: "/Notes.md")
        for text in [
            String(repeating: "x", count: LocalText.largest + 1),
            String(repeating: "\r\n", count: 50_000),
        ] {
            let page = LocalPreviewDocument.render(text: text, url: url, fullWidth: false)
            XCTAssertTrue(page.html.contains("Preview paused"))
            XCTAssertLessThan(page.html.utf8.count, 8192)
        }
    }

    func testOnlyRelativeSingleFrameRasterBytesAreServed() throws {
        let root = try temporaryFolder()
        let folder = root.appendingPathComponent("notes", isDirectory: true)
        let media = folder.appendingPathComponent("media", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try png.write(to: media.appendingPathComponent("a b.png"))
        try png.write(to: root.appendingPathComponent("secret.png"))
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link.png"),
            withDestinationURL: root.appendingPathComponent("secret.png")
        )
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("linked-folder"),
            withDestinationURL: root
        )
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8).write(to: media.appendingPathComponent("fake.png"))
        try Data(repeating: 0, count: 4 * 1024 * 1024 + 1).write(to: media.appendingPathComponent("large.png"))
        let path = "media/a%20b.png"
        let denied = [
            "../secret.png",
            "%2e%2e/secret.png",
            "link.png",
            "linked-folder/secret.png",
            "/absolute.png",
            "%2Fabsolute.png",
            "file:///a.png",
            "//test.invalid/pic.png",
            "https://test.invalid/pic.png",
            "data:image/png;base64,AAAA",
            "media/fake.png",
            "media/large.png",
        ]
        let text = (["![one](\(path))", "![two][img]", "[img]: \(path)"] + denied.map { "![blocked](\($0))" })
            .joined(separator: "\n\n")
        let page = LocalPreviewDocument.render(
            text: text,
            url: folder.appendingPathComponent("note.md"),
            fullWidth: true
        )
        let imageURL = page.url.deletingLastPathComponent().appendingPathComponent("image-0")
        XCTAssertEqual(page.html.components(separatedBy: "<img ").count - 1, 2)
        XCTAssertEqual(page.html.components(separatedBy: "src=\"\(imageURL.absoluteString)\"").count - 1, 2)
        XCTAssertEqual(page.resource(at: imageURL)?.data, png)
        XCTAssertEqual(page.resource(at: imageURL)?.mime, "image/png")
        XCTAssertNil(page.resource(at: imageURL.appendingPathComponent("secret.png")))
        XCTAssertFalse(page.html.contains("test.invalid"))
        XCTAssertFalse(page.html.contains(folder.path))

        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)
        let linkedParent = LocalPreviewDocument.render(
            text: "![image](\(path))",
            url: alias.appendingPathComponent("note.md"),
            fullWidth: false
        )
        XCTAssertFalse(linkedParent.html.contains("<img "))
    }

    func testPathologicalNestingAndUnclosedBracketsKeepTheirText() {
        let quotes = String(repeating: "> ", count: 2_000)
        let brackets = String(repeating: "[", count: 8_000) + "unfinished"
        let page = LocalPreviewDocument.render(
            text: "\(quotes)deep\n\n\(brackets)",
            url: URL(fileURLWithPath: "/a.md"),
            fullWidth: true
        )
        XCTAssertTrue(page.html.contains("deep"))
        XCTAssertTrue(page.html.contains(brackets))
        XCTAssertLessThanOrEqual(page.html.components(separatedBy: "<blockquote>").count - 1, 32)
    }

    func testBroadAssetRootsAreSiblingOnlyEvenUnderAnotherSpelling() throws {
        let home = try temporaryFolder()
        let project = home.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let alias = home.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: home)
        let homeFD = open(home.path, O_RDONLY | O_DIRECTORY)
        let projectFD = open(project.path, O_RDONLY | O_DIRECTORY)
        defer {
            close(homeFD)
            close(projectFD)
        }
        XCTAssertFalse(LocalAssetScope.allowsSubdirectories(fd: homeFD, folder: home, home: alias))
        XCTAssertTrue(LocalAssetScope.allowsSubdirectories(fd: projectFD, folder: project, home: alias))
        for broad in ["/", "/Users", "/Volumes", "/Volumes/FakeExternal"] {
            XCTAssertFalse(LocalAssetScope.allowsSubdirectories(
                fd: projectFD,
                folder: URL(fileURLWithPath: broad),
                home: alias
            ))
        }
    }

    func testRasterSizeAndDocumentByteBudget() throws {
        let folder = try temporaryFolder()
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: 8193,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: 0
        ))
        let image = try XCTUnwrap(context.makeImage())
        let wide = folder.appendingPathComponent("wide.png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            wide as CFURL,
            "public.png" as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let doc = folder.appendingPathComponent("note.md")
        XCTAssertFalse(
            LocalPreviewDocument.render(text: "![wide](wide.png)", url: doc, fullWidth: true).html
                .contains("<img ")
        )

        var padded = png
        padded.append(Data(repeating: 0, count: 4 * 1024 * 1024 - png.count))
        var links: [String] = []
        for i in 0..<5 {
            try padded.write(to: folder.appendingPathComponent("\(i).png"))
            links.append("![picture](\(i).png)")
        }
        let page = LocalPreviewDocument.render(text: links.joined(separator: "\n\n"), url: doc, fullWidth: true)
        XCTAssertEqual(page.html.components(separatedBy: "<img ").count - 1, 4)
    }

    @MainActor
    func testPreviewOfCodePreservesUnicodeSpellingWhenEdited() async throws {
        let coordinator = LocalMarkdownPreview.Coordinator()
        let view = coordinator.makeWebView()
        defer { LocalMarkdownPreview.dismantleNSView(view, coordinator: coordinator) }
        for spelling in ["\u{00e9}", "e\u{0301}"] {
            let preview = LocalMarkdownPreview(
                draft: .init("```\n\(spelling)\n```"),
                url: URL(fileURLWithPath: "/note.md"),
                fullWidth: false
            ) { _ in }
            coordinator.update(preview, view: view)
            let deadline = Date().addingTimeInterval(3)
            var actual: String?
            repeat {
                try await Task.sleep(for: .milliseconds(20))
                actual = try? await view.evaluateJavaScript("document.querySelector('code')?.textContent") as? String
            } while Date() < deadline && actual.map({ Array($0.utf8) }) != Array(spelling.utf8)
            XCTAssertEqual(actual.map { Array($0.utf8) }, Array(spelling.utf8))
        }
    }

    @MainActor
    func testIsolatedWebViewLoadsOnlyLatestRenderAndCancelsOnTeardown() async throws {
        let coordinator = LocalMarkdownPreview.Coordinator()
        let view = coordinator.makeWebView()
        view.frame.size = CGSize(width: 480, height: 320)
        XCTAssertFalse(view.configuration.websiteDataStore.isPersistent)
        XCTAssertFalse(view.configuration.defaultWebpagePreferences.allowsContentJavaScript)
        XCTAssertTrue(view.configuration.userContentController.userScripts.isEmpty)
        let opened = expectation(description: "Explicit external link handed to host")
        var preview = LocalMarkdownPreview(
            draft: .init("# Old"),
            url: URL(fileURLWithPath: "/Notes.md"),
            fullWidth: false
        ) { url in
            XCTAssertEqual(url.absoluteString, "https://example.invalid/")
            opened.fulfill()
        }
        coordinator.update(preview, view: view)
        preview.draft = .init(
            "# Latest\n\n[Jump](#latest) [Open](https://example.invalid/)\n\n"
                + String(repeating: "Paragraph\n\n", count: 100)
        )
        coordinator.update(preview, view: view)
        let deadline = Date().addingTimeInterval(10)
        while view.url == nil || view.isLoading {
            guard Date() < deadline else {
                XCTFail("Preview did not load")
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(view.url, coordinator.document?.url)
        let title = try await view.evaluateJavaScript("document.querySelector('h1').textContent")
        XCTAssertEqual(title as? String, "Latest")
        _ = try await view.evaluateJavaScript("document.querySelector('a').click()")
        _ = try await view.evaluateJavaScript("document.querySelectorAll('a')[1].click()")
        await fulfillment(of: [opened], timeout: 3)
        XCTAssertEqual(view.url?.fragment, "latest")
        let inert = try await view.callAsyncJavaScript("""
        const script = document.createElement('script');
        script.textContent = "document.body.dataset.ran = 'yes'";
        document.body.appendChild(script);
        return !document.body.dataset.ran;
        """, arguments: [:], in: nil, contentWorld: .defaultClient)
        XCTAssertEqual(inert as? Bool, true)
        let offset = try await view.evaluateJavaScript("window.scrollTo(0, 400); window.scrollY") as? Double
        XCTAssertEqual(offset, 400)
        let first = coordinator.document?.url
        preview.draft = .init(preview.draft.text + "One more line")
        coordinator.update(preview, view: view)
        var restored = false
        while Date() < deadline, !restored {
            try await Task.sleep(for: .milliseconds(25))
            if let updated = coordinator.document?.url, updated != first, view.url == updated, !view.isLoading {
                let current = try await view.evaluateJavaScript("window.scrollY") as? Double
                restored = current == offset
            }
        }
        XCTAssertTrue(restored, "Live edit lost the reading position")
        preview.draft = .init("# After teardown")
        coordinator.update(preview, view: view)
        LocalMarkdownPreview.dismantleNSView(view, coordinator: coordinator)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(coordinator.document)
    }
}
