import XCTest
@testable import Search

/// An HTTP sign-in is filled and remembered only for the page the tab is on
/// (no keychain here: the rule alone).
final class HTTPAuthPageHostTests: XCTestCase {
    func testOnlyThePagesOwnServerIsFilledOrRemembered() {
        XCTAssertTrue(HTTPAuthentication.forPage("intranet.example", asking: "intranet.example"))
        XCTAssertTrue(HTTPAuthentication.forPage("Intranet.Example", asking: "intranet.example"))
        XCTAssertFalse(
            HTTPAuthentication.forPage("news.example", asking: "intranet.example"),
            "a picture or frame from another server"
        )
        XCTAssertFalse(HTTPAuthentication.forPage("example", asking: "intranet.example"))
        XCTAssertFalse(HTTPAuthentication.forPage(nil, asking: "intranet.example"), "a tab with no page yet")
        XCTAssertFalse(HTTPAuthentication.forPage("", asking: ""))
    }
}
