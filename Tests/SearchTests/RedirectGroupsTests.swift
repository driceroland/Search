import JavaScriptCore
import XCTest
@testable import Search

/// A redirect rule's regex split for WebKit (no `|`, no `(?:`) keeps what
/// `\1`–`\9` name, or is left whole (#1776).
@available(macOS 15.4, *)
final class RedirectGroupsTests: XCTestCase {
    /// expandRegex, cut out of the shim and run on its own.
    private func expand(_ pattern: String) throws -> (patterns: [String], renumbered: Bool)? {
        let script = ExtensionShims.script
        let start = try XCTUnwrap(script.range(of: "const expandRegex = "))
        let end = try XCTUnwrap(script.range(
            of: "// The rules made from one are kept out of sight",
            range: start.upperBound..<script.endIndex
        ))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(String(script[start.lowerBound..<end.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        let out = try XCTUnwrap(
            js
                .evaluateScript(
                    "JSON.stringify((() => { const p = expandRegex(pattern); return p && { patterns: [...p], renumbered: !!p.groupsInChoices }; })())"
                )?
                .toString()
        )
        guard out != "null",
              let value = try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else {
            return nil
        }
        return (value["patterns"] as? [String] ?? [], value["renumbered"] as? Bool ?? false)
    }

    func testChoicesKeepTheirBrackets() throws {
        let out = try XCTUnwrap(try expand(#"^https?://example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns, [#"^https?://example\.(com)/(.*)"#, #"^https?://example\.(org)/(.*)"#])
        XCTAssertFalse(out.renumbered, "\\2 still names the path")
    }

    /// `(?:www\.)?` comes back as `(www\.)?`: a group more, remembered by
    /// number, so a redirect's `\1` and `\2` are moved past it (#2174).
    func testAnOptionalUncountedGroupIsNumbered() throws {
        let out = try XCTUnwrap(try expand(#"^https?://(?:www\.)?example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns.first, #"^https?://(www\.)?example\.(com)/(.*)"#)
        XCTAssertFalse(out.renumbered)
        XCTAssertEqual(
            try numbered(#"^https?://(?:www\.)?example\.(com|org)/(.*)"#, #"https://\1.example/\2"#),
            #"https://\2.example/\3"#
        )
    }

    /// Clickbait Remover for YouTube 2.0's cover rule: \3 and \4 come after
    /// the optional part.
    func testClickbaitRemoversRuleIsMovedPastTheOptionalPart() throws {
        let pattern = #"^https://i[19]?\.ytimg\.com/(vi|vi_webp)/([^/]+)/(?:default|hqdefault|mqdefault|sddefault|hq720)(?:_custom_[0-9]+)?\.(jpg|webp)(.*)"#
        XCTAssertEqual(
            try numbered(pattern, #"https://i.ytimg.com/\1/\2/hq1.\3\4"#),
            #"https://i.ytimg.com/\1/\2/hq1.\4\5"#
        )
    }

    /// `(?:(a))?`: the group added wraps the pattern's own first group, so
    /// it comes before it and `\1` moves too.
    func testAGroupAddedAroundAnotherComesBeforeIt() throws {
        let out = try XCTUnwrap(try expand(#"^x(?:(a)b)?/(c|d)"#))
        XCTAssertEqual(out.patterns.first, #"^x((a)b)?/(c)"#)
        XCTAssertEqual(try numbered(#"^x(?:(a)b)?/(c|d)"#, #"\1-\2"#), #"\2-\3"#)
    }

    /// An optional part in only one of the choices: the pieces count
    /// differently, so a redirect that counts is left whole.
    func testAnOptionalPartInsideAChoiceLeavesTheRuleWhole() throws {
        let out = try XCTUnwrap(try expand(#"^(?:p(?:q)?|r)/(z)"#))
        XCTAssertTrue(out.renumbered)
    }

    /// Past \9, or a backslash written out (`\\1`), as before.
    func testPastNineIsLeftWholeAndAWrittenBackslashIsText() throws {
        XCTAssertNil(try numbered(#"^(?:a)?(b)(c)(d)(e)(f)(g)(h)(i)(j)(k|l)"#, #"\9"#))
        XCTAssertEqual(try numbered(#"^(?:a)?(b|c)"#, #"\\1\1"#), #"\\1\2"#)
    }

    /// The substitution `numbered` gives a redirect over `pattern`'s pieces,
    /// or nil when the rule would be left whole.
    private func numbered(_ pattern: String, _ substitution: String) throws -> String? {
        let script = ExtensionShims.script
        let start = try XCTUnwrap(script.range(of: "const expandRegex = "))
        let end = try XCTUnwrap(script.range(
            of: "// The rules made from one are kept out of sight",
            range: start.upperBound..<script.endIndex
        ))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(String(script[start.lowerBound..<end.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        js.setObject(substitution, forKeyedSubscript: "substitution" as NSString)
        let out = js.evaluateScript("""
        (() => { const p = expandRegex(pattern); if (!p) return "none";
          const r = numbered({ action: { redirect: { regexSubstitution: substitution } } }, p);
          return r ? r.action.redirect.regexSubstitution : "none"; })()
        """)?.toString()
        XCTAssertNil(js.exception?.toString())
        return out == "none" ? nil : out
    }
}
