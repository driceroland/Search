import WebKit
import XCTest
@testable import Search

// #2159: a page the window lets load stays in Search, never handed by WebKit
// to an app that claims its site (a web app added to the Dock from Safari).
final class StayInSearchTests: XCTestCase {
    func testAllowNeverTriesTheSitesApp() {
        // WebKit's _WKNavigationActionPolicyAllowWithoutTryingAppLink.
        XCTAssertEqual(Browser.staying(.allow).rawValue, 3)
        XCTAssertEqual(WKNavigationActionPolicy.download.rawValue, 2, "the one it follows")
    }

    func testEveryOtherAnswerIsPassedOn() {
        XCTAssertEqual(Browser.staying(.cancel), .cancel)
        XCTAssertEqual(Browser.staying(.download), .download)
    }
}
