import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SitePanelFrameRateTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testWebsitePanelFollowsFrameRateAtCreationAndWhileOpen() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let pages = SidePanelPages.shared
        let original = FrameRate.mode
        defer {
            pages.drop(in: browser)
            FrameRate.mode = original
        }

        FrameRate.mode = .always
        pages.loadSite(try XCTUnwrap(URL(string: "about:blank")), space: browser.spaceID, in: browser)
        let web = try XCTUnwrap(pages.web(in: browser))
        let preferences = web.configuration.preferences
        guard FrameRate.prefersNear60(preferences) != nil else {
            throw XCTSkip("WebKit has no frame rate preference")
        }
        XCTAssertEqual(FrameRate.prefersNear60(preferences), false)
        FrameRate.mode = .never
        XCTAssertEqual(FrameRate.prefersNear60(preferences), true)
        FrameRate.mode = .always
        XCTAssertEqual(FrameRate.prefersNear60(preferences), false)

        pages.drop(in: browser)
        XCTAssertFalse(pages.siteViews.contains { $0 === web })
    }
}
