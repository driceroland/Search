import CryptoKit
import ImageIO
import Vision
import WebKit
import XCTest
@testable import Search

final class LocalMermaidTests: XCTestCase {
    private let flow = "flowchart LR\nsubgraph Local\nA[Review] -->|Approved| B{Publish?}\nend"
    private let sequence = "sequenceDiagram\nAlice->>Bob: Draft\nBob-->>Alice: Ready"
    private let pie = "pie title Tasks\n\"Complete\" : 8\n\"Pending\" : 2"
    private let malformed = "flowchart TD\nend"
    private func fence(_ source: String) -> String { "```mermaid\n\(source)\n```" }

    func testBundleContainsUnmodifiedPinnedEngine() async throws {
        let source = try await LocalMermaid.engine()
        XCTAssertEqual(SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined(),
                       "b600fd4cc8927eb4f8f0b2883bfcd864d3575a983d07a44e243c949bdd3ea27f")
    }

    func testOnlyBoundedPlainStatementsAreSubmitted() {
        let denied = [
            "mindmap\nroot", "---\nconfig:\n---\n" + flow, "%%{init: {}}%%\n" + flow,
            flow + "\nclick A \"https://example.invalid/\"", flow + "\nstyle A fill:red",
            "flowchart LR\nA[<img src=x>] --> B", "pie\n\"https://example.invalid\" : 1",
            flow + String(repeating: "x", count: 8192), flow + String(repeating: "\nA --> B", count: 65)
        ]
        let url = URL(fileURLWithPath: "/note.md")
        let page = LocalPreviewDocument.render(text: denied.map(fence).joined(separator: "\n\n"), url: url, fullWidth: false)
        XCTAssertTrue(page.diagrams.isEmpty)
        XCTAssertFalse(page.html.contains("<img"))
        for source in denied {
            XCTAssertFalse(LocalMermaid.admits(source))
            XCTAssertTrue(page.html.contains(Markdown.escape(source)))
        }
        XCTAssertTrue(LocalMermaid.admits("graph LR\nA[Café] --> B"))
        XCTAssertTrue(LocalMermaid.admits("flowchart TD\nA --> B --> C;"))
        XCTAssertTrue(LocalMermaid.admits("sequenceDiagram\nparticipant A as Alice\nA->>Bob: Ready"))
        XCTAssertTrue(LocalMermaid.admits("flowchart LR\n   \n  A --> B\n   "))
        XCTAssertEqual(LocalPreviewDocument.render(text: Array(repeating: fence(flow), count: 12).joined(separator: "\n"),
                                                   url: url, fullWidth: false).diagrams.count, 8)
    }

    func testAdmissionAtExactByteLineAndStatementLimits() {
        let edge = "A --> B"
        let fullFence = "flowchart LR\n" + String(repeating: " ", count: 8192 - 13 - edge.utf8.count) + edge
        XCTAssertEqual(fullFence.utf8.count, 8192)
        XCTAssertTrue(LocalMermaid.admits(fullFence))
        XCTAssertFalse(LocalMermaid.admits(fullFence + " "))
        let fullLine = "A" + String(repeating: " ", count: 250) + "--> B"
        XCTAssertEqual(fullLine.utf8.count, 256)
        XCTAssertTrue(LocalMermaid.admits("flowchart LR\n" + fullLine))
        XCTAssertFalse(LocalMermaid.admits("flowchart LR\nA " + fullLine.dropFirst()))
        let fullDocument = "flowchart LR" + String(repeating: "\nA --> B", count: 64)
        XCTAssertTrue(LocalMermaid.admits(fullDocument))
        XCTAssertFalse(LocalMermaid.admits(fullDocument + "\nA --> C"))
    }

    @MainActor
    func testRealWorkerReturnsBoundedPNGsForEightDistinctFences() async throws {
        let sources = (0..<9).map { "flowchart LR\nA[Station \($0)] --> B[Review]" }
        let worker = LocalMermaidWorker()
        let result = await worker.render(sources)
        XCTAssertEqual(result.count, 8)
        XCTAssertNil(result[Data(sources[8].utf8)])
        var images = Set<Data>()
        for fence in sources.prefix(8) {
            guard case let .picture(png, width, pixels) = try XCTUnwrap(result[Data(fence.utf8)]) else {
                return XCTFail("Expected a PNG for \(fence)")
            }
            XCTAssertLessThanOrEqual(png.count, 1 << 20)
            XCTAssertTrue((1...1024).contains(width))
            let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
            XCTAssertEqual(CGImageSourceGetCount(source), 1)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertLessThanOrEqual(image.width, 2048)
            XCTAssertLessThanOrEqual(image.height, 1536)
            XCTAssertEqual(image.width * image.height, pixels)
            images.insert(png)
        }
        XCTAssertEqual(images.count, 8, "Distinct sources must not share a stale snapshot")
    }

    @MainActor
    func testDeadlineReturnsCompletedNeighborsWhileWebKitStillHasAnUnfinishedRender() async throws {
        // The real first render finishes. The second reaches WebKit but settles
        // after the deadline. A timer keeps the promise reachable in WebKit.
        let script = try await LocalMermaid.engine()
        let stuck = "flowchart LR\nA[Stall here] --> B"
        let worker = LocalMermaidWorker(timeLimit: .seconds(2)) {
            script + """

            const realRender = mermaid.render.bind(mermaid);
            Object.defineProperty(mermaid, 'render', {value: (id, source) =>
                source.includes('Stall here') ? new Promise(resolve => setTimeout(() => resolve(null), 8000))
                : realRender(id, source)});
            """
        }
        let start = ContinuousClock.now
        let result = await worker.render([flow, stuck, pie])
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .seconds(2))
        XCTAssertLessThan(start.duration(to: .now), .seconds(5))
        XCTAssertEqual(result.count, 1)
        guard case .picture? = result[Data(flow.utf8)] else { return XCTFail("The completed neighbor must survive") }
        XCTAssertNil(result[Data(stuck.utf8)])
        XCTAssertNil(result[Data(pie.utf8)])
        worker.stop() // A second teardown must not resume the continuation again.
    }

    @MainActor
    func testCancellationWhileLoadingEngineReturnsWithoutWaitingForDeadline() async throws {
        let started = expectation(description: "Started loading the engine")
        let stopped = expectation(description: "Engine load cancelled")
        let worker = LocalMermaidWorker {
            started.fulfill()
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                stopped.fulfill()
                throw error
            }
            return ""
        }
        let render = Task { await worker.render([flow]) }
        await fulfillment(of: [started], timeout: 2)
        let start = ContinuousClock.now
        render.cancel()
        let result = await render.value
        XCTAssertTrue(result.isEmpty)
        XCTAssertLessThan(start.duration(to: .now), .seconds(2))
        await fulfillment(of: [stopped], timeout: 2)
    }

    @MainActor
    func testCanonicallyEquivalentLabelsStillReplaceTheRaster() async throws {
        let composed = "flowchart LR\nA[Caf\u{e9}] --> B"
        let decomposed = "flowchart LR\nA[Cafe\u{301}] --> B"
        XCTAssertEqual(composed, decomposed)
        let coordinator = LocalMarkdownPreview.Coordinator()
        let view = coordinator.makeWebView()
        view.frame.size = CGSize(width: 650, height: 500)
        defer { LocalMarkdownPreview.dismantleNSView(view, coordinator: coordinator) }
        var preview = LocalMarkdownPreview(draft: .init(fence(composed)), url: URL(fileURLWithPath: "/Coffee.md"),
                                           fullWidth: false) { _ in }
        coordinator.update(preview, view: view)
        try await wait { view.url == coordinator.document?.url && view.url?.lastPathComponent == "rendered" && !view.isLoading }
        let first = view.url
        preview.draft = .init(fence(decomposed))
        coordinator.update(preview, view: view)
        try await wait { view.url != first && view.url == coordinator.document?.url
            && view.url?.lastPathComponent == "rendered" && !view.isLoading }
        let spelling = try await view.evaluateJavaScript("document.querySelector('figure code').textContent") as? String
        XCTAssertEqual(spelling.map { Array($0.utf8) }, Array(decomposed.utf8))
    }

    @MainActor
    private func wait(_ predicate: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(12)
        while !predicate() {
            guard Date() < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func labels(in png: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        try VNImageRequestHandler(data: png).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    @MainActor
    func testWebKitRendersLabelsAndKeepsSourceAtItsFenceAcrossEdits() async throws {
        let coordinator = LocalMarkdownPreview.Coordinator()
        let view = coordinator.makeWebView()
        view.frame.size = CGSize(width: 600, height: 900)
        defer { LocalMarkdownPreview.dismantleNSView(view, coordinator: coordinator) }
        let disallowed = flow + "\nclick A \"https://example.invalid\""
        let blocks = [flow.replacingOccurrences(of: "\nsubgraph", with: "\n   \nsubgraph"), malformed, sequence, disallowed, pie]
        var preview = LocalMarkdownPreview(draft: .init(blocks.map(fence).joined(separator: "\n\n") +
            "\n\nAfter diagrams.\n\n<script>document.body.dataset.ran='yes'</script>"),
            url: URL(fileURLWithPath: "/Notes.md"), fullWidth: false) { _ in XCTFail("Unexpected navigation") }
        coordinator.update(preview, view: view)
        try await wait { coordinator.document?.url.lastPathComponent == "rendered" && view.url == coordinator.document?.url && !view.isLoading }
        let dom = try await view.callAsyncJavaScript("""
            for (const image of document.images) await image.decode();
            return {
              kinds: [...document.querySelectorAll("figure")].map(f=>f.querySelector("img")?"PNG":f.querySelector("figcaption").textContent),
              sources: [...document.querySelectorAll("figure pre code")].map(e=>e.textContent),
              images: [...document.images].map(i=>i.src),
              isolated: !document.querySelector("svg,script,iframe") && !document.body.dataset.ran && typeof mermaid==="undefined",
              tail: document.body.innerText.includes("After diagrams.")
            }
            """, arguments: [:], in: nil, contentWorld: .defaultClient) as? [String: Any]
        XCTAssertEqual(dom?["kinds"] as? [String], ["PNG", "Couldn’t render Mermaid diagram", "PNG",
                                                   "Mermaid diagram source · outside preview support", "PNG"])
        XCTAssertEqual(dom?["sources"] as? [String], blocks)
        XCTAssertEqual(dom?["isolated"] as? Bool, true)
        XCTAssertEqual(dom?["tail"] as? Bool, true)
        XCTAssertFalse(view.configuration.defaultWebpagePreferences.allowsContentJavaScript)
        XCTAssertTrue(view.configuration.userContentController.userScripts.isEmpty)
        let addresses = try XCTUnwrap(dom?["images"] as? [String])
        XCTAssertEqual(addresses.count, 3)
        for (address, label) in zip(addresses, ["Review", "Ready", "Pending"]) {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(url.host, view.url?.host)
            let resource = try XCTUnwrap(coordinator.document?.resource(at: url))
            XCTAssertEqual(resource.mime, "image/png")
            let visible = try labels(in: resource.data)
            XCTAssertTrue(visible.localizedCaseInsensitiveContains(label), "Expected \(label) in diagram pixels: \(visible)")
        }
        // Edits to neighboring prose reuse the exact diagrams in the first
        // navigation. A burst of updates must not resurrect an older note.
        for i in 1...5 {
            preview.draft = .init(preview.draft.text + "\n\nEdit \(i)")
            coordinator.update(preview, view: view)
        }
        try await wait { coordinator.document?.html.contains("Edit 5") == true && !view.isLoading && coordinator.document?.url == view.url }
        XCTAssertEqual(view.url?.lastPathComponent, "document")
        XCTAssertNil(coordinator.diagramWorker)
        XCTAssertEqual(coordinator.document?.html.components(separatedBy: "<img ").count, 4)

        preview.draft = .init(fence("flowchart LR\nA[Changed] --> B"))
        coordinator.update(preview, view: view)
        try await wait { coordinator.document?.html.contains("Changed") == true && view.url == coordinator.document?.url
            && view.url?.lastPathComponent == "rendered" && !view.isLoading }
        let address = try await view.evaluateJavaScript("document.images[0].src") as? String
        let url = try XCTUnwrap(address.flatMap(URL.init(string:)))
        let resource = try XCTUnwrap(coordinator.document?.resource(at: url))
        XCTAssertTrue(try labels(in: resource.data).contains("Changed"), "A changed fence must not reuse stale pixels")

        preview.url = URL(fileURLWithPath: "/Other.md")
        preview.draft = .init("# Other")
        coordinator.update(preview, view: view)
        try await wait { coordinator.document?.html.contains(">Other</h1>") == true
            && view.url == coordinator.document?.url && !view.isLoading }
        XCTAssertNil(coordinator.document?.resource(at: url), "A diagram from the previous document must not remain addressable")
    }

    @MainActor
    func testNoFenceAndSupersedingAnInFlightDiagram() async throws {
        let coordinator = LocalMarkdownPreview.Coordinator()
        let view = coordinator.makeWebView()
        defer { LocalMarkdownPreview.dismantleNSView(view, coordinator: coordinator) }
        var preview = LocalMarkdownPreview(draft: .init("```swift\nlet mermaid = 1\n```"), url: URL(fileURLWithPath: "/A.md"),
                                           fullWidth: false) { _ in }
        coordinator.update(preview, view: view)
        try await wait { coordinator.document != nil }
        XCTAssertTrue(coordinator.document?.diagrams.isEmpty == true)
        XCTAssertNil(coordinator.diagramWorker)
        preview.draft = .init(fence(flow))
        coordinator.update(preview, view: view)
        try await wait { coordinator.diagramWorker != nil }
        XCTAssertTrue(coordinator.document?.html.contains(Markdown.escape(flow)) == true, "Source is immediately readable")
        preview.url = URL(fileURLWithPath: "/B.md")
        preview.draft = .init("Latest note")
        coordinator.update(preview, view: view)
        try await wait { coordinator.document?.html.contains("Latest note") == true }
        XCTAssertNil(coordinator.diagramWorker)
        XCTAssertFalse(coordinator.document?.html.contains("<figure") == true)
    }
}
