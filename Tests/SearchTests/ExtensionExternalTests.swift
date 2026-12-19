import Foundation
import XCTest
@testable import Search

final class ExtensionExternalTests: XCTestCase {
    private func lists(_ pattern: String, _ address: String) -> Bool {
        ExtensionExternal.lists(pattern, URL(string: address)!)
    }

    func testExactHost() {
        XCTAssertTrue(lists("https://example.com/*", "https://EXAMPLE.COM"))
        XCTAssertFalse(lists("https://example.com/*", "https://www.example.com/"))
        XCTAssertFalse(lists("https://example.com/*", "https://example.com.other.org/"))
    }

    func testWildcardHostIncludesBaseAndSubdomains() {
        XCTAssertTrue(lists("https://*.example.com/*", "https://example.com/"))
        XCTAssertTrue(lists("https://*.example.com/*", "https://one.two.example.com/"))
        XCTAssertFalse(lists("https://*.example.com/*", "https://notexample.com/"))
        XCTAssertFalse(lists("https://*.com/*", "https://example.com/"))
    }

    func testSchemes() {
        XCTAssertTrue(lists("*://example.com/*", "http://example.com/"))
        XCTAssertTrue(lists("*://example.com/*", "https://example.com/"))
        XCTAssertTrue(lists("http://example.com/*", "http://example.com/"))
        XCTAssertFalse(lists("*://example.com/*", "ftp://example.com/"))
        XCTAssertFalse(lists("http://example.com/*", "https://example.com/"))
        XCTAssertFalse(lists("https://example.com/*", "http://example.com/"))
    }

    func testPorts() {
        XCTAssertTrue(lists("http://example.com:8080/*", "http://example.com:8080/"))
        XCTAssertFalse(lists("http://example.com:8080/*", "http://example.com:9000/"))
        XCTAssertFalse(lists("http://example.com:8080/*", "http://example.com/"))
        XCTAssertTrue(lists("http://example.com/*", "http://example.com:9000/"))
        XCTAssertTrue(lists("http://example.com:*/*", "http://example.com/"))
        XCTAssertTrue(lists("http://example.com:*/*", "http://example.com:9000/"))
        XCTAssertFalse(lists("https://example.com:443/*", "https://example.com:443/"))
        XCTAssertTrue(lists("http://[::1]/*", "http://[::1]:8080/"))
        XCTAssertTrue(lists("http://[::1]:8080/*", "http://[::1]:8080/"))
    }

    func testPathGlobIncludesQueryAndUsesLiteralPunctuation() {
        let pattern = "https://example.com/watch/*/chat?room=*.tv"
        XCTAssertTrue(lists(pattern, "https://example.com/watch/a/b/chat?room=news.tv#latest"))
        XCTAssertFalse(lists(pattern, "https://example.com/watch/a/chat"))
        XCTAssertFalse(lists(pattern, "https://example.com/watch/a/chat?room=newsXtv"))
        XCTAssertFalse(lists(pattern, "https://example.com/watch/a/chat?room=news.tv&volume=1"))
        XCTAssertTrue(lists("https://example.com/a%2Fb?q=a%20b", "https://example.com/a%2Fb?q=a%20b"))
        XCTAssertFalse(lists("https://example.com/a/b*", "https://example.com/a%2Fb"))
        XCTAssertTrue(lists("https://example.com/", "https://example.com?#top"))
        XCTAssertFalse(lists("https://example.com", "https://example.com/"))
        XCTAssertTrue(lists("https://example.com/a**b*c", "https://example.com/abc"))
        XCTAssertFalse(lists("https://example.com/ab*bc", "https://example.com/abc"))
        XCTAssertFalse(lists("https://example.com/a*b*c", "https://example.com/acb"))
    }

    func testStartupSkipsUnlistedPagesAndWaitsForEveryMatchingID() {
        let manifest = ["externally_connectable": ["matches": [
            "https://example.com/watch/*",
            "*://*/*",
            "https://*.google.com/*",
        ]]]
        let patterns = ExtensionExternal.patterns(in: manifest)
        XCTAssertEqual(patterns, ["https://example.com/watch/*"])
        let pending = ["first": patterns, "last": ["*://*.example.com/*"], "other": ["https://other.org/*"]]

        XCTAssertTrue(ExtensionExternal.pendingIDs(for: URL(string: "https://unlisted.org/")!, in: pending).isEmpty)
        XCTAssertTrue(
            ExtensionExternal.pendingIDs(for: URL(string: "https://accounts.google.com/")!, in: pending)
                .isEmpty
        )
        XCTAssertEqual(
            ExtensionExternal.pendingIDs(for: URL(string: "https://example.com/watch/live")!, in: pending),
            ["first", "last"]
        )
        XCTAssertEqual(
            ExtensionExternal.pendingIDs(for: URL(string: "https://example.com/about")!, in: pending),
            ["last"]
        )
    }
}
