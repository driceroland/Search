import JavaScriptCore
import XCTest
@testable import Search

/// A redirect whose pattern names its host beside a list of sites loses the
/// list only where the host is one the list names (#1975).
@available(macOS 15.4, *)
final class PinToSiteTests: XCTestCase {
    /// pinToSite, cut out of the shim and run on its own → the rule's
    /// condition as it comes back, or nil where the rule is left as it was.
    private func pin(
        _ pattern: String,
        _ sites: [String],
        substitution: String? = #"https://www.tampermonkey.net/script_installation.php#url=\0"#
    ) throws -> [String: Any]? {
        let script = ExtensionShims.script
        let start = try XCTUnwrap(script.range(of: "const pinToSite = "))
        let end = try XCTUnwrap(script.range(of: "const mendRule = ", range: start.upperBound..<script.endIndex))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(String(script[start.lowerBound..<end.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        let action: [String: Any] = substitution
            .map { ["type": "redirect", "redirect": ["regexSubstitution": $0]] } ?? ["type": "block"]
        let rule: [String: Any] = [
            "id": 4,
            "priority": 3,
            "action": action,
            "condition": [
                "regexFilter": pattern,
                "requestDomains": sites,
                "requestMethods": ["get"],
                "resourceTypes": ["main_frame"],
            ],
        ]
        js.setObject(
            String(decoding: try JSONSerialization.data(withJSONObject: rule), as: UTF8.self),
            forKeyedSubscript: "rule" as NSString
        )
        let out = try XCTUnwrap(js.evaluateScript("JSON.stringify(pinToSite(JSON.parse(rule)))")?.toString())
        XCTAssertNil(js.exception?.toString())
        guard out != "null",
              let value = try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else {
            return nil
        }
        XCTAssertEqual(
            (value["action"] as? [String: Any])?["redirect"] as? [String: String],
            substitution.map { ["regexSubstitution": $0] },
            "the redirect is untouched"
        )
        return value["condition"] as? [String: Any]
    }

    /// Tampermonkey's rule for Greasy Fork's install links, as it sets it.
    func testTampermonkeysGreasyForkRuleLetsGoOfItsList() throws {
        let condition = try XCTUnwrap(try pin(
            ##"^https?://update.greasyfork\.org/(?:[^/]+/)?scripts/([^/-]+).*/.*\.user\.js(?:$|\?|\#)"##,
            ["greasyfork.org", "update.greasyfork.org"]
        ))
        XCTAssertNil(condition["requestDomains"])
        XCTAssertEqual(
            condition["regexFilter"] as? String,
            ##"^https?://update\.greasyfork\.org/(?:[^/]+/)?scripts/([^/-]+).*/.*\.user\.js(?:$|\?|\#)"##,
            "the bare dot no longer matches any character; nothing else changes"
        )
        XCTAssertEqual(condition["resourceTypes"] as? [String], ["main_frame"])
        XCTAssertEqual(condition["requestMethods"] as? [String], ["get"])
    }

    func testAHostUnderAListedSiteCounts() throws {
        let condition = try XCTUnwrap(try pin(#"^https?://www\.fbpurity\.com/.*\.user\.js"#, ["fbpurity.com"]))
        XCTAssertEqual(condition["regexFilter"] as? String, #"^https?://www\.fbpurity\.com/.*\.user\.js"#)
        let escaped = try XCTUnwrap(try pin(#"^(?:https?|ftp):\/\/gitlab\.com\/.*\.user\.js"#, ["gitlab.com"]))
        XCTAssertNil(escaped["requestDomains"])
        let port = try XCTUnwrap(try pin(#"^https?://greasyfork.org:8080/x"#, ["greasyfork.org"]))
        XCTAssertEqual(
            port["regexFilter"] as? String,
            #"^https?://greasyfork\.org:8080/x"#,
            "the port stays as written"
        )
    }

    /// The list still matters: a host it doesn't name, one that only ends
    /// in a listed name, or one that isn't written out keeps the rule as it
    /// was, which is then left out.
    func testAHostTheListDoesntNameKeepsTheRule() throws {
        XCTAssertNil(try pin(#"^https?://example\.com/.*\.user\.js"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://notgreasyfork\.org/.*\.user\.js"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://(([^\.]+).github\.io)/(.*)\.user\.js"#, ["github.io"]))
        XCTAssertNil(try pin(#"^https?://.*\.greasyfork\.org/x"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://greasyfork\.org:[0-9]+/x"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://greasyfork.?org/x"#, ["greasyfork.org"]))
        // Nothing past the named host: an alternative outside a group, a
        // slash made optional or repeated.
        XCTAssertNil(try pin(#"^https?://greasyfork.org/x|https?://bank\.com/"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://greasyfork.org/[]|https?://bank\.com/"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://greasyfork.org/?evil\.com/"#, ["greasyfork.org"]))
        XCTAssertNil(try pin(#"^https?://greasyfork.org/*evil\.com/"#, ["greasyfork.org"]))
        XCTAssertNotNil(
            try pin(##"^https?://greasyfork.org/(?:a|b)\.user\.js(?:$|\?|\#)"##, ["greasyfork.org"]),
            "inside a group is fine"
        )
    }

    /// A long host that never ends in a slash is turned down at once: the
    /// host pattern has no nested repetition to backtrack through.
    func testALongHostDoesntHang() throws {
        let start = Date()
        XCTAssertNil(try pin("^https://" + String(repeating: "a", count: 4000) + "!", ["greasyfork.org"]))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    /// The older case, a pattern opening on a listed site, is pinned as before.
    func testAPatternOpeningOnASiteIsPinnedAsBefore() throws {
        let condition = try XCTUnwrap(try pin(#"\.site\.com\/ads\.js"#, ["site.com"], substitution: nil))
        XCTAssertEqual(condition["regexFilter"] as? String, #"^[^:\/?#]+:\/\/[^\/?#]*\.site\.com\/ads\.js"#)
        XCTAssertNil(
            try pin(#"\.site\.com\/ads\.js"#, ["site.com"]),
            "with a substitution, the group it adds would renumber \\1"
        )
    }
}
