import AppKit
import WebKit
import XCTest
@testable import Search

/// A feed or other bare XML file is drawn as a tree, JSON opens as sent with a
/// box to set it out, and pages, styled XML and broken JSON are left as
/// they are. An unshown web view, no window.
@MainActor
final class DataPagesTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("data-pages-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func open(_ name: String, _ text: String, ask js: String) async throws -> Any? {
        let file = dir.appendingPathComponent(name)
        try text.write(to: file, atomically: true, encoding: .utf8)
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(
            WKUserScript(source: DataPages.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: config)
        let loaded = expectation(description: "loaded")
        let delegate = Done { loaded.fulfill() }
        web.navigationDelegate = delegate
        web.loadFileURL(file, allowingReadAccessTo: dir)
        await fulfillment(of: [loaded], timeout: 20)
        withExtendedLifetime(delegate) {}
        return try await web.evaluateJavaScript(js, contentWorld: Web.world)
    }

    private final class Done: NSObject, WKNavigationDelegate {
        let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done() }
    }

    private let feed = """
    <?xml version="1.0"?>
    <rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel>
    <title><![CDATA[ A blog ]]></title>
    <link>https://example.com/</link>
    <item><title>One &amp; two</title><dc:creator>Someone</dc:creator></item>
    </channel></rss>
    """

    func testFeedIsATree() async throws {
        let text = try await open("feed.xml", feed, ask: """
            [document.querySelector(".note") ? "note" : "",
             document.querySelectorAll(".dp .fold").length,
             [...document.querySelectorAll(".dp .box > .line:first-child")].map(l => l.querySelector(":scope > .tag").textContent).slice(0, 4).join(" "),
             document.querySelector(".dp .cdata")?.textContent,
             [...document.querySelectorAll(".dp .line")].some(l => l.textContent === "<title>One & two</title>"),
             [...document.querySelectorAll(".dp .attr")].map(a => a.textContent).join(" ")].join("|")
            """) as? String
        XCTAssertEqual(text, "note|4|rss channel title link|<![CDATA[ A blog ]]>|true|xmlns:dc version")
    }

    func testFoldShutsAnElement() async throws {
        let shut = try await open("feed.xml", feed, ask: """
            (() => {
              const fold = document.querySelectorAll(".dp .fold")[1];
              fold.click();
              const box = fold.closest(".box");
              return box.classList.contains("shut") + " " + getComputedStyle(box.querySelector(".kids")).display;
            })()
            """) as? String
        XCTAssertEqual(shut, "true none")
    }

    func testStyledXMLIsLeftAlone() async throws {
        let styled = "<?xml version=\"1.0\"?><?xml-stylesheet type=\"text/css\" href=\"s.css\"?><rss><channel/></rss>"
        let found = try await open("styled.xml", styled, ask: "!!document.querySelector('.dp')") as? Bool
        XCTAssertEqual(found, false)
    }

    func testSVGIsLeftAlone() async throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\"/></svg>"
        let name = try await open("p.svg", svg, ask: "document.documentElement.localName") as? String
        XCTAssertEqual(name, "svg")
    }

    func testJSONIsSetOut() async throws {
        let json = #"{"name":"Search","tags":["a","b"],"site":"https://example.com/x","n":12345678901234567890,"ok":true,"none":null,"empty":{}}"#
        let text = try await open("data.json", json, ask: """
            [[...document.querySelectorAll(".dp .key")].map(k => k.textContent).join(" "),
             document.querySelector(".dp a")?.getAttribute("href"),
             document.querySelector(".dp .number")?.textContent,
             document.querySelectorAll(".dp .fold").length,
             document.querySelector("pre").hidden,
             document.querySelector(".bar input").checked].join("|")
            """) as? String
        // The long number keeps its digits only where WebKit hands its source to JSON.parse.
        let parts = text?.split(separator: "|").map(String.init) ?? []
        XCTAssertEqual(parts.count, 6)
        XCTAssertEqual(parts.first, #""name" "tags" "site" "n" "ok" "none" "empty""#)
        XCTAssertEqual(parts[safe: 1], "https://example.com/x")
        XCTAssertTrue(["12345678901234567890", "12345678901234567000"].contains(parts[safe: 2] ?? ""))
        XCTAssertEqual(parts[safe: 3], "2")
        // As sent until Pretty-print is ticked.
        XCTAssertEqual(parts[safe: 4], "false")
        XCTAssertEqual(parts[safe: 5], "false")
    }

    func testPrettyPrintOnSetsItOut() async throws {
        let shown = try await open("data.json", #"{"a":1}"#, ask: """
            (() => {
              const box = document.querySelector(".bar input");
              box.click();
              return document.querySelector("pre").hidden + " " + document.querySelector(".dp").hidden;
            })()
            """) as? String
        XCTAssertEqual(shown, "true false")
    }

    func testBrokenJSONIsLeftAlone() async throws {
        let found = try await open("bad.json", "{nope", ask: "!!document.querySelector('.dp')") as? Bool
        XCTAssertEqual(found, false)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
