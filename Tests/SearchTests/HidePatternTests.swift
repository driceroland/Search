import JavaScriptCore
import XCTest
@testable import Search

/// What an ⌥-click with Hide Elements keeps (idea 1586): every steady class
/// of the element picked, not its first two, so a drive list whose products
/// all share their first classes loses only the ones like the one picked.
final class HidePatternTests: XCTestCase {
    private func pattern(_ tag: String, _ classes: String) -> String? {
        let js = JSContext()!
        js.evaluateScript("var CSS = { escape: function (s) { return s; } };")
        js.evaluateScript(Veiling.pattern)
        return js.evaluateScript("pattern({ tagName: '\(tag)', className: '\(classes)' })")?.toString()
    }

    func testEveryClassOfTheOnePickedCounts() {
        XCTAssertEqual(pattern("DIV", "card tile sponsored"), "div.card.tile.sponsored")
        XCTAssertEqual(pattern("LI", "  product   product--promo  "), "li.product.product--promo")
    }

    func testBuildArtefactsAreLeftOut() {
        XCTAssertEqual(pattern("DIV", "card css-1x2y3z sc-abc item123456 promo"), "div.card.promo")
        XCTAssertEqual(pattern("DIV", "css-abc"), "")
    }

    func testAtMostSixClasses() {
        XCTAssertEqual(pattern("A", "one two three four five six seven"), "a.one.two.three.four.five.six")
    }
}
