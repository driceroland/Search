import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A suggestion row leads with the page's title and puts its address after
/// it, in grey (idea 1450): several Google Docs led by their address read
/// alike, docs.google.com/document/d/… with the names cut off after them.
/// The address field, the tab's own list and the launcher all draw this row.
@MainActor
final class SuggestionRowWordsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func offer(_ key: String, _ title: String, _ kind: Suggestion.Kind) -> Suggestion {
        Suggestion(key: key, title: title, url: URL(string: "https://" + key)!, kind: kind)
    }

    func testPlacesLeadWithTheirTitle() {
        for kind in [Suggestion.Kind.visited, .bookmark, .known] {
            let words = Omnibox.Row.words(for: offer("docs.google.com/document/d/1abc/edit", "Budget 2027", kind))
            XCTAssertEqual(words.lead, "Budget 2027")
            XCTAssertEqual(words.after, "docs.google.com/document/d/1abc/edit")
        }
    }

    func testTheAddressLosesItsWWWButNotItsKey() {
        let made = offer("www.example.com/a", "Example", .visited)
        XCTAssertEqual(Omnibox.Row.words(for: made).after, "example.com/a")
        XCTAssertEqual(made.key, "www.example.com/a")
    }

    func testNoTitleOrOnlyTheAddressLeavesTheAddressAlone() {
        XCTAssertEqual(Omnibox.Row.words(for: offer("example.com", "", .visited)).lead, "example.com")
        XCTAssertNil(Omnibox.Row.words(for: offer("example.com", "  ", .visited)).after)
        let echo = Omnibox.Row.words(for: offer("example.com/", "Example.com", .visited))
        XCTAssertEqual(echo.lead, "example.com/")
        XCTAssertNil(echo.after)
    }

    func testOtherRowsReadAsBefore() {
        // An open tab's key is its title already.
        let open = Omnibox.Row.words(for: offer("Inbox", "mail.example.com", .open))
        XCTAssertEqual(open.lead, "Inbox")
        XCTAssertEqual(open.after, "mail.example.com")
        let elsewhere = Omnibox.Row.words(for: offer("example.com/x", "On iPhone", .elsewhere))
        XCTAssertEqual(elsewhere.lead, "example.com/x")
        XCTAssertEqual(elsewhere.after, "On iPhone")
        let search = Omnibox.Row.words(for: Suggestion(
            key: "weather",
            title: "",
            url: URL(string: "https://example.com/?q=weather")!,
            kind: .search
        ))
        XCTAssertEqual(search.lead, "weather")
        XCTAssertNil(search.after)
    }

    /// Two docs on the same long address, drawn as wide as the field's list:
    /// they no longer come out the same picture.
    func testTwoDocsOnOneAddressLookDifferent() throws {
        _ = NSApplication.shared
        let address = "docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit"
        let first = try picture(Omnibox.Row(offer: offer(address + "?a", "Quarterly plan", .visited), picked: false))
        let second = try picture(Omnibox.Row(offer: offer(address + "?b", "Reading list", .visited), picked: false))
        XCTAssertNotEqual(first, second, "Each row shows its own title")
        let untitled = try picture(Omnibox.Row(offer: offer(address + "?a", "", .visited), picked: false))
        let alsoUntitled = try picture(Omnibox.Row(offer: offer(address + "?b", "", .visited), picked: false))
        XCTAssertEqual(untitled, alsoUntitled, "Led by the address, the two read alike: the case the title fixes")
    }

    private func picture(_ row: Omnibox.Row) throws -> Data {
        let host = NSHostingView(rootView: row.frame(width: 360))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.tiffRepresentation)
    }
}
