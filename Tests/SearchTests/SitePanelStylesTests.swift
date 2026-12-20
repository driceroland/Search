import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SitePanelStylesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testStyleAtDocumentStartAndLiveEditsStayOnTheirSite() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let pages = SidePanelPages.shared
        let styles = SiteStyles.shared
        let host = "127.0.0.1"
        let old = styles.written(on: host)
        let wasOn = styles.on
        defer {
            pages.drop(in: browser)
            styles.set(old, on: host)
            styles.on = wasOn
        }
        let server = try LocalPageServer(["/": .init(type: "text/html", body: """
        <html><head><script>window.early = !!document.getElementById('office-style')</script></head>
        <body><p>Test</p></body></html>
        """)])
        defer { server.stop() }
        styles.on = true
        styles.set("p { display: none }", on: host)
        let url = server.url("/")
        pages.loadSite(url, space: browser.spaceID, in: browser)
        let web = try XCTUnwrap(pages.web(in: browser))

        func check(_ address: URL, _ expected: String, in web: WKWebView) async throws {
            for _ in 0..<200 {
                if web.url == address,
                   !web.isLoading,
                   let result = try? await web
                       .evaluateJavaScript("getComputedStyle(document.querySelector('p')).display"),
                   result as? String == expected {
                    return
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            XCTFail("Expected \(expected) at \(address)")
        }
        try await check(url, "none", in: web)
        let early = try await web.evaluateJavaScript("window.early")
        XCTAssertEqual(early as? Bool, true)
        styles.set("p { display: inline }", on: host)
        try await check(url, "inline", in: web)
        styles.on = false
        try await check(url, "block", in: web)
        styles.on = true
        try await check(url, "inline", in: web)
        let other = try XCTUnwrap(URL(string: "http://localhost:\(server.port)/"))
        web.load(URLRequest(url: other))
        try await check(other, "block", in: web)
        styles.remove(on: host)
        web.goBack()
        try await check(url, "block", in: web)

        let redirect = try LocalPageServer([
            "/go": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": url.absoluteString]),
        ])
        defer { redirect.stop() }
        styles.set("p { display: none }", on: host)
        let start = try XCTUnwrap(URL(string: "http://localhost:\(redirect.port)/go"))
        pages.loadSite(start, space: browser.spaceID, in: browser)
        let redirected = try XCTUnwrap(pages.web(in: browser))
        try await check(url, "none", in: redirected)
    }
}
