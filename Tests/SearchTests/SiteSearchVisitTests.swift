import Foundation
import XCTest
@testable import Search

@MainActor
final class SiteSearchVisitTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTwoShortcutsToOneSiteDoNotDoubleItsVisits() throws {
        let history = History(file: "site-visits-\(UUID()).json")
        history.settleLoad()
        let url = try XCTUnwrap(URL(string: "https://second.example/"))
        history.take(url, title: "Second", count: 6, last: Date())
        let shortcuts = [
            Keyword(keyword: "zqz", template: "https://first.example/?q=%s"),
            Keyword(keyword: "zqsecond", template: "https://second.example/?q=%s"),
            Keyword(keyword: "zqthird", template: "https://second.example/other?q=%s"),
        ]
        let match = SiteSearch.match("zq", learnedToo: false, keywords: shortcuts) { sites in
            let counts = history.visits(to: sites.map(\.host))
            XCTAssertEqual(counts["second.example"], 6)
            return counts
        }
        XCTAssertEqual(match?.host, "first.example")
    }

    func testOneExactNameNeedsNoHistory() {
        let match = SiteSearch.match("google", learnedToo: false) { _ in
            XCTFail("only Google is named in full")
            return [:]
        }
        XCTAssertEqual(match?.host, "google.com")
    }
}
