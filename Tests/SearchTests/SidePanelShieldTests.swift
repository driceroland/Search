import AppKit
import WebKit
import XCTest
@testable import Search

/// A website in the side panel is under the blocker as a tab's page is
/// (#2660): its page's controller is registered with Shield and tuned for
/// the site it opens on. Before, the panel's page was made apart from the
/// tabs' and never given the blocker's lists, nor your own filters.
@MainActor
final class SidePanelShieldTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    func testTheSidePanelsPageIsTunedForItsSite() throws {
        let browser = Browser(record: WindowRecord())
        defer {
            SidePanelPages.shared.drop(in: browser)
            browser.closeAll()
        }
        SidePanelPages.shared.loadSite(URL(string: "https://www.example.com/panel")!, space: browser.spaceID, in: browser)
        let web = try XCTUnwrap(SidePanelPages.shared.web(in: browser))

        let tuned = Shield.shared.tuned(web.configuration.userContentController)
        XCTAssertTrue(tuned.watched, "the blocker has the panel's page")
        XCTAssertEqual(tuned.host, browser.curtain.host(of: URL(string: "https://www.example.com/panel")),
                       "tuned for the site it opens on, as a tab's page is")
    }

    func testATabsPageIsTunedTheSameWay() throws {
        // The rule the panel now follows: a tab's page, made, is the blocker's.
        let tab = Tab()
        tab.restore(url: URL(string: "https://example.com/")!, title: "Example")
        let controller = tab.web.configuration.userContentController
        XCTAssertTrue(Shield.shared.tuned(tab.contentController ?? controller).watched)
    }
}
