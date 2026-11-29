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
        let end = try XCTUnwrap(script.range(of: "// The rules made from one are kept out of sight", range: start.upperBound..<script.endIndex))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(String(script[start.lowerBound..<end.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        let out = try XCTUnwrap(js.evaluateScript("JSON.stringify((() => { const p = expandRegex(pattern); return p && { patterns: [...p], renumbered: !!p.groupsInChoices }; })())")?.toString())
        guard out != "null",
              let value = try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else { return nil }
        return (value["patterns"] as? [String] ?? [], value["renumbered"] as? Bool ?? false)
    }

    func testChoicesKeepTheirBrackets() throws {
        let out = try XCTUnwrap(try expand(#"^https?://example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns, [#"^https?://example\.(com)/(.*)"#, #"^https?://example\.(org)/(.*)"#])
        XCTAssertFalse(out.renumbered, "\\2 still names the path")
    }

    /// `(?:www\.)?` comes back as `(www\.)?`: `\2` would name the domain's
    /// ending instead of the path, so a redirect that counts is left whole.
    func testAnOptionalUncountedGroupMarksTheSplitRenumbered() throws {
        let out = try XCTUnwrap(try expand(#"^https?://(?:www\.)?example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns.first, #"^https?://(www\.)?example\.(com)/(.*)"#)
        XCTAssertTrue(out.renumbered, "a group more before \\1 and \\2")
    }
}
