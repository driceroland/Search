import XCTest
@testable import Search

@MainActor
final class SwitchOfferLabelTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAnOpenTabAndASearchWithTheSameWordsAreDifferentRows() throws {
        let page = try XCTUnwrap(URL(string: "https://example.com/"))
        let engine = try XCTUnwrap(URL(string: "https://example.com/search?q=notes"))
        let first = UUID(), second = UUID()
        let rows = [
            Suggestion(key: "notes", title: "example.com", url: page, kind: .open, tab: first),
            Suggestion(key: "notes", title: "example.com", url: page, kind: .open, tab: second),
            Suggestion(key: "notes", title: "Search", url: engine, kind: .search)
        ]
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
        XCTAssertEqual(Suggestion(key: "New title", title: "example.com", url: page, kind: .open, tab: first).id, rows[0].id)
    }

    func testOnlyARealOtherTabCanBeCalledASwitch() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.welcoming = false
        let tab = try XCTUnwrap(browser.active)
        let url = try XCTUnwrap(URL(string: "https://example.com/page"))
        tab.restore(url: url, title: "Example")
        var offer = Suggestion(key: "Example", title: "example.com/page", url: url, kind: .open, tab: tab.id)
        XCTAssertFalse(browser.switchesToTab(offer), "Already on this tab")
        browser.newTab()
        XCTAssertTrue(browser.switchesToTab(offer))
        // An open tab offered to an empty split pane fills it, rather than
        // simply moving the focus to that tab.
        let other = try XCTUnwrap(browser.active)
        other.restore(url: try XCTUnwrap(URL(string: "https://example.com/other")), title: "Other")
        browser.startSplit()
        XCTAssertTrue(try XCTUnwrap(browser.active).isBlank)
        XCTAssertFalse(browser.switchesToTab(offer))
        offer.tab = nil
        XCTAssertFalse(browser.switchesToTab(offer))
        offer.tab = UUID()
        XCTAssertFalse(browser.switchesToTab(offer))
        XCTAssertFalse(browser.switchesToTab(Suggestion(key: "example", title: "", url: url, kind: .visited)))
    }
}
