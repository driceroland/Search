import JavaScriptCore
import WebKit
import XCTest
@testable import Search

/// The Mac's text replacements where a page turned spell checking off
/// (TextReplacer.swift): what the app answers, and to whom. What is typed is
/// Tests/text_replacement.py's.
@MainActor final class TextReplacerTests: XCTestCase {
    func testOnlyAWholeShortcutIsAnswered() {
        let list = ["omw": "On my way!", "@1": "1 rue de la Paix", "same": "same", "none": "", "two words": "no"]
        XCTAssertEqual(TextReplacer.phrase(for: "omw", in: list), "On my way!")
        XCTAssertEqual(TextReplacer.phrase(for: "@1", in: list), "1 rue de la Paix")
        for word in ["", "o", "om", "omwx", "@", "same", "none", "two words", " omw"] {
            XCTAssertNil(TextReplacer.phrase(for: word, in: list), word)
        }
        let long = String(repeating: "a", count: TextReplacer.longest + 1)
        XCTAssertNil(TextReplacer.phrase(for: long, in: [long: "x"]))
    }

    /// One answer per key pressed in the view, none without one.
    func testAnswersAreSpentByKeyPresses() {
        XCTAssertFalse(PageView(frame: .zero, configuration: WKWebViewConfiguration()).spendKey())
    }

    func testAnAllowanceNeitherAddsUpNorLasts() {
        var keys = KeyAllowance()
        XCTAssertFalse(keys.spend(at: 0))
        for _ in 0..<100 { keys.press(at: 10) }
        XCTAssertEqual((0..<100).filter { _ in keys.spend(at: 10.5) }.count, KeyAllowance.most)
        keys.press(at: 20)
        XCTAssertFalse(keys.spend(at: 20 + KeyAllowance.lasts + 0.1), "too long ago")
        keys.press(at: 30)
        XCTAssertTrue(keys.spend(at: 30.1))
        XCTAssertFalse(keys.spend(at: 30.1), "spent once")
    }

    func testTheScriptReadsAndAgreesOnTheLongest() {
        let context = JSContext()!
        context.evaluateScript("var window = { addEventListener() { throw 'listens' } }; " + TextReplacer.script)
        XCTAssertNil(context.exception, "nothing without the handler: \(String(describing: context.exception))")
        XCTAssertTrue(TextReplacer.script.contains("const longest = \(TextReplacer.longest);"))
        XCTAssertTrue(TextReplacer.script.contains("messageHandlers?.\(TextReplacer.name)"))
    }
}
