import XCTest
@testable import Search

/// Go to a selected address (GoToSelection.swift): which selections are a
/// place to go, and what the item says.
final class SelectedAddressTests: XCTestCase {
    private func go(_ text: String) -> String? {
        SelectedAddress.url(in: text)?.absoluteString
    }

    func testAnAddressSelectedWhole() {
        XCTAssertEqual(go("example.com"), "https://example.com")
        XCTAssertEqual(go("  www.example.com/docs?x=1 \n"), "https://www.example.com/docs?x=1")
        XCTAssertEqual(go("http://example.com/a"), "http://example.com/a")
        XCTAssertEqual(go("localhost:3000/x"), "http://localhost:3000/x")
        XCTAssertEqual(go("printer.local"), "http://printer.local")
    }

    func testWhatProsePutsAroundIt() {
        XCTAssertEqual(go("example.com."), "https://example.com")
        XCTAssertEqual(go("(example.com)"), "https://example.com")
        XCTAssertEqual(go("\u{201C}example.com/docs\u{201D},"), "https://example.com/docs")
        XCTAssertEqual(go("<https://example.com/a>"), "https://example.com/a")
        XCTAssertEqual(go("en.wikipedia.org/wiki/Swift_(language)"), "https://en.wikipedia.org/wiki/Swift_(language)")
    }

    func testAnAddressBrokenOverTwoLines() {
        XCTAssertEqual(go("example.com/a-very-\nlong-path"), "https://example.com/a-very-long-path")
    }

    func testOneAddressAmongWords() {
        XCTAssertEqual(go("See example.com/docs for more."), "https://example.com/docs")
        XCTAssertEqual(go("Read https://example.com/a and then https://example.com/a again"), "https://example.com/a")
        XCTAssertEqual(go("It runs at localhost:3000/x now"), "http://localhost:3000/x")
        XCTAssertEqual(go("The router is 192.168.1.1/admin."), "http://192.168.1.1/admin")
        XCTAssertNil(go("I wrote it in Node.js today"))
    }

    func testNothingToGoTo() {
        XCTAssertNil(go(""))
        XCTAssertNil(go("hello world"))
        XCTAssertNil(go("version 1.2.3"))
        XCTAssertNil(go("todo"))
        XCTAssertNil(go("someone@example.com"))
        XCTAssertNil(go("mailto:someone@example.com"))
        XCTAssertNil(go("javascript:alert(1)"))
        XCTAssertNil(go("file:///etc/passwd"))
        // Two places: no telling which was meant.
        XCTAssertNil(go("example.com or example.org"))
    }

    func testTheItemsName() {
        XCTAssertEqual(SelectedAddress.title(for: URL(string: "https://example.com/")!), "Go to example.com")
        XCTAssertEqual(SelectedAddress.title(for: URL(string: "https://example.com/docs")!), "Go to example.com/docs")
        let long = SelectedAddress.title(for: URL(string: "https://example.com/" + String(repeating: "a", count: 80))!)
        XCTAssertTrue(long.contains("\u{2026}"))
        XCTAssertLessThanOrEqual(long.count, "Go to ".count + 40)
    }

    /// #2532: an address selected on a link has the item too, after Copy
    /// Link (and Copy Clean Link), as the link's menu has no Search with.
    func testWhereTheItemGoes() {
        XCTAssertEqual(SelectedAddress.place(in: ["WKMenuItemIdentifierCopy", "WKMenuItemIdentifierSearchWeb"]), 1)
        XCTAssertEqual(
            SelectedAddress.place(in: [
                "WKMenuItemIdentifierOpenLinkInNewWindow",
                "WKMenuItemIdentifierCopyLink",
                "WKMenuItemIdentifierShareMenu",
            ]),
            2
        )
        XCTAssertEqual(
            SelectedAddress.place(in: [
                "WKMenuItemIdentifierCopyLink",
                "SearchCopyCleanLink",
                "WKMenuItemIdentifierShareMenu",
            ]),
            2
        )
        XCTAssertEqual(SelectedAddress.place(in: ["WKMenuItemIdentifierCopyLink"]), 1)
        XCTAssertNil(SelectedAddress.place(in: ["WKMenuItemIdentifierReload", "WKMenuItemIdentifierInspectElement"]))
    }
}
