import WebKit
import XCTest
@testable import Search

/// Runs converted rules through WebKit's own content blocker: a page asks for
/// subresources on a custom scheme, and the scheme handler records which
/// requests got past the rules.
final class FilterRulesWebKitMatchTests: XCTestCase {
    private final class Recorder: NSObject, WKURLSchemeHandler {
        var seen: [String] = []
        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            seen.append(task.request.url?.absoluteString ?? "")
            let response = URLResponse(
                url: task.request.url!,
                mimeType: "text/plain",
                expectedContentLength: 0,
                textEncodingName: nil
            )
            task.didReceive(response)
            task.didFinish()
        }
        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    }

    @MainActor
    private func loaded(rules text: String, page: String, requests: [String]) async throws -> Set<String> {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try XCTUnwrap(WKContentRuleListStore(url: folder))
        let result = FilterRules.convert(text)
        XCTAssertEqual(result.skipped, 0)
        let data = try JSONSerialization.data(withJSONObject: try XCTUnwrap(result.chunks.first))
        let list = try await store.compileContentRuleList(
            forIdentifier: "match",
            encodedContentRuleList: String(decoding: data, as: UTF8.self)
        )
        let recorder = Recorder()
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(recorder, forURLScheme: "probe")
        config.userContentController.add(try XCTUnwrap(list))
        let web = WKWebView(frame: .zero, configuration: config)
        let tags = requests.enumerated().map { "<img src='\($0.element)'>" }.joined()
        web.loadHTMLString("<body>\(tags)<img src='probe://done.invalid/last'></body>", baseURL: URL(string: page))
        for _ in 0..<500 where !recorder.seen.contains(where: { $0.hasSuffix("/last") }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(recorder.seen.contains { $0.hasSuffix("/last") }, "page never finished")
        return Set(recorder.seen)
    }

    @MainActor
    func testDomainOnlyBlockRuleInWebKit() async throws {
        let blocked = [
            "probe://ads.example.invalid/a",
            "probe://sub.ads.example.invalid/b",
            "probe://ads.example.invalid:8443/c",
            "probe://ADS.Example.invalid/d",
            "probe://user@ads.example.invalid/e",
            "probe://user:pw@ads.example.invalid/f",
            // Made up to look like the host with a port: blocked too, by design (FilterRules).
            "probe://ads.example.invalid:123@evil.invalid/k",
        ]
        let allowed = [
            "probe://notads.example.invalid/g",
            "probe://ads.example.invalid.evil.invalid/h",
            "probe://example.invalid/ads.example.invalid/i",
            "probe://ads.example.invalid@evil.invalid/j",
        ]
        let seen = try await loaded(
            rules: "||ads.example.invalid^",
            page: "probe://page.invalid/",
            requests: blocked + allowed
        )
        for url in blocked {
            XCTAssertFalse(
                seen.contains { $0.hasSuffix(String(url.suffix(2))) },
                "should be blocked: \(url) seen: \(seen.sorted())"
            )
        }
        for url in allowed {
            XCTAssertTrue(seen.contains { $0.hasSuffix(String(url.suffix(2))) }, "should load: \(url)")
        }
    }

    @MainActor
    func testDomainOnlyExceptionDoesNotReachIntoUserinfo() async throws {
        let seen = try await loaded(
            rules: "||tracker.invalid^\n@@||good.invalid^",
            page: "probe://page.invalid/",
            requests: ["probe://good.invalid:x@tracker.invalid/m", "probe://good.invalid/n"]
        )
        XCTAssertTrue(seen.contains { $0.hasSuffix("/n") })
        XCTAssertFalse(
            seen.contains { $0.hasSuffix("/m") },
            "exception for good.invalid let tracker.invalid through: \(seen.sorted())"
        )
    }

    @MainActor
    func testDomainOptionReachesSubdomainsInWebKit() async throws {
        let blocked = try await loaded(
            rules: "||ads.invalid^$domain=site.invalid",
            page: "probe://www.site.invalid/",
            requests: ["probe://ads.invalid/a"]
        )
        XCTAssertFalse(
            blocked.contains { $0.hasSuffix("/a") },
            "$domain=site.invalid should block on www.site.invalid: \(blocked.sorted())"
        )
        let bare = try await loaded(
            rules: "||ads.invalid^$domain=site.invalid",
            page: "probe://site.invalid/",
            requests: ["probe://ads.invalid/a"]
        )
        XCTAssertFalse(
            bare.contains { $0.hasSuffix("/a") },
            "$domain=site.invalid should block on site.invalid itself: \(bare.sorted())"
        )
        let other = try await loaded(
            rules: "||ads.invalid^$domain=site.invalid",
            page: "probe://notsite.invalid/",
            requests: ["probe://ads.invalid/a"]
        )
        XCTAssertTrue(other.contains { $0.hasSuffix("/a") }, "$domain=site.invalid should not block on notsite.invalid")
        let excepted = try await loaded(
            rules: "||ads.invalid^$domain=~site.invalid",
            page: "probe://www.site.invalid/",
            requests: ["probe://ads.invalid/a"]
        )
        XCTAssertTrue(
            excepted.contains { $0.hasSuffix("/a") },
            "$domain=~site.invalid should not block on www.site.invalid"
        )
    }
}
