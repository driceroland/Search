import Foundation
import JavaScriptCore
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
            "https://example.com/watch/*", "*://*/*", "https://*.google.com/*"
        ]]]
        let patterns = ExtensionExternal.patterns(in: manifest)
        XCTAssertEqual(patterns, ["https://example.com/watch/*"])
        let pending = ["first": patterns, "last": ["*://*.example.com/*"], "other": ["https://other.org/*"]]

        XCTAssertTrue(ExtensionExternal.pendingIDs(for: URL(string: "https://unlisted.org/")!, in: pending).isEmpty)
        XCTAssertTrue(ExtensionExternal.pendingIDs(for: URL(string: "https://accounts.google.com/")!, in: pending).isEmpty)
        XCTAssertEqual(ExtensionExternal.pendingIDs(for: URL(string: "https://example.com/watch/live")!, in: pending),
                       ["first", "last"])
        XCTAssertEqual(ExtensionExternal.pendingIDs(for: URL(string: "https://example.com/about")!, in: pending),
                       ["last"])
    }

    // MARK: - a site that calls its Safari extension by name (idea 1159)

    private let recall = "ldbooahljamnocpaahaidnmlgfklbben"
    private let safari = "com.wiki.recall.SafariExtension.Extension (25UGTC8NG3)"

    /// Whom `browser.runtime.sendMessage(id, …)` reaches on a page at
    /// `address`, as Recall's site calls it, with these extensions about.
    private func reached(_ id: String, at address: String, listings: [String: [String]], store: Set<String>) throws -> String? {
        let url = try XCTUnwrap(URL(string: address)), page = try XCTUnwrap(JSContext())
        page.evaluateScript("""
            var window = this, sent = null;
            var location = { origin: "\(url.scheme!)://\(url.host!)", protocol: "\(url.scheme!):", hostname: "\(url.host!)", port: "", pathname: "/", search: "" };
            var browser = { runtime: { sendMessage: function () { sent = Array.prototype.slice.call(arguments); return "answer"; } } };
            """)
        if let script = ExtensionExternal.script(listings: listings, names: ExtensionExternal.safariNames(for: store)) { page.evaluateScript(script) }
        page.setObject(id, forKeyedSubscript: "id" as NSString)
        XCTAssertEqual(page.evaluateScript("browser.runtime.sendMessage(id, { type: 'x' }, 7)")?.toString(), "answer")
        XCTAssertNil(page.exception)
        XCTAssertEqual(page.evaluateScript("JSON.stringify(sent.slice(1))")?.toString(), #"[{"type":"x"},7]"#, "the message itself is left alone")
        return page.evaluateScript("sent[0]")?.toString()
    }

    func testRecallsSafariNameReachesTheStoresRecallOnItsOwnSiteOnly() throws {
        let listings = [recall: ["https://app.recall.it/*"]]
        XCTAssertEqual(try reached(safari, at: "https://app.recall.it/", listings: listings, store: [recall]), recall)
        for elsewhere in ["https://recall.it/", "https://www.recall.it/", "http://app.recall.it/", "https://app.recall.it.example.com/", "https://example.com/"] {
            XCTAssertEqual(try reached(safari, at: elsewhere, listings: listings, store: [recall]), safari, elsewhere)
        }
        // Not even where the extension lists another site.
        XCTAssertEqual(try reached(safari, at: "https://example.com/", listings: [recall: ["https://example.com/*"]], store: [recall]), safari)
    }

    func testRecallsSafariNameNeedsTheStoresRecallThereAndListingThePage() throws {
        let at = "https://app.recall.it/"
        XCTAssertEqual(try reached(safari, at: at, listings: [recall: ["https://app.recall.it/*"]], store: []), safari, "off, or from a folder")
        XCTAssertEqual(try reached(safari, at: at, listings: [recall: ["https://www.recall.it/*"]], store: [recall]), safari, "it no longer lists the page")
        XCTAssertEqual(try reached(safari, at: at, listings: ["other": ["https://app.recall.it/*"]], store: [recall]), safari, "only another lists it")
        XCTAssertEqual(try reached(safari, at: at, listings: [:], store: [recall]), safari)
    }

    func testEveryOtherIdIsLeftAlone() throws {
        for id in [recall, "fgmemcockgckdpnachigffjipkffdghj", "com.wiki.recall.SafariExtension.Extension", safari.lowercased(), "toString"] {
            XCTAssertEqual(try reached(id, at: "https://app.recall.it/", listings: [recall: ["https://app.recall.it/*"]], store: [recall]), id)
        }
    }
}
