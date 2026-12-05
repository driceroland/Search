import XCTest
@testable import Search

/// Text dropped on the tabs, down the side or across the top (reported by
/// email): an address opens, any other words are searched for with the
/// default engine, as in Safari and Chrome. Before, words were let go of.
@MainActor
final class DropTextTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testWordsAreSearchedWithTheDefaultEngine() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let saved = browser.prefs.engine
        defer { browser.prefs.engine = saved }
        browser.prefs.engine = .duckduckgo

        let word = try XCTUnwrap(browser.dropped("serendipity"))
        XCTAssertEqual(word, browser.searchURL(for: "serendipity"))
        XCTAssertEqual(word.host, "duckduckgo.com")

        // A selection over several lines is one search, its spaces kept single.
        XCTAssertEqual(browser.dropped("  hello\n\n  world\t"), browser.searchURL(for: "hello world"))
    }

    func testAnAddressOpensAsItself() {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertEqual(browser.dropped("apple.com")?.absoluteString, "https://apple.com")
        XCTAssertEqual(browser.dropped(" https://example.org/a?b=1 ")?.absoluteString, "https://example.org/a?b=1")
        XCTAssertEqual(browser.dropped("localhost:3000")?.absoluteString, "http://localhost:3000")
    }

    func testNoScriptNoBlanksNoOwnRows() {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        // Script and an extension's page are never opened: at most searched for, as words.
        for text in ["javascript:alert(1)", "javascript://x%0Aalert(1)", "chrome-extension://abc/page.html"] {
            XCTAssertEqual(browser.dropped(text), browser.searchURL(for: text), text)
        }
        XCTAssertNil(browser.dropped("   \n "))
        let id = UUID().uuidString
        for own in [id, "tab:\(id)", "group:\(id)", "search-group:\(id)"] {
            XCTAssertNil(browser.dropped(own), own)
        }
        // A sentence that merely mentions an id is still words.
        XCTAssertNotNil(browser.dropped("what is \(id)"))
    }
}
