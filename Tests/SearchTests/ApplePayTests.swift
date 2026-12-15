import AppKit
import WebKit
import XCTest
@testable import Search

/// #2498: a tab's page has Apple Pay, as Safari's does. WebKit leaves its
/// ApplePayEnabled flag off in an app's web views, so checkout pages found
/// no ApplePaySession and showed no Apple Pay button.
@MainActor
final class ApplePayTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testATabsPageHasApplePaySession() async throws {
        _ = NSApplication.shared
        try XCTSkipIf(ApplePay.flag == nil, "this WebKit has no ApplePayEnabled flag")
        let tab = Tab()
        let web = tab.web
        web.loadHTMLString("<p>shop</p>", baseURL: URL(string: "https://shop.example/"))
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let kind = try await web.evaluateJavaScript("typeof ApplePaySession") as? String
        XCTAssertEqual(kind, "function")

        let plain = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        plain.loadHTMLString("<p>shop</p>", baseURL: URL(string: "https://shop.example/"))
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let before = try await plain.evaluateJavaScript("typeof ApplePaySession") as? String
        XCTAssertEqual(before, "undefined", "WebKit's own default, which a tab no longer has")
    }
}
