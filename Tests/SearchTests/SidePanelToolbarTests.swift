import XCTest
@testable import Search

/// The Side Panel's own toolbar (#2658): off until chosen, its field takes
/// the panel's page only to a website, it offers the address that arrived to
/// type over, and at rest a long site is cut at its start, never its end.
@MainActor
final class SidePanelToolbarTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testBothSwitchesOffByDefault() {
        let keys = ["address.panelBeside", "address.panelToolbar"]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, saved) {
                Store.settings.set(value, forKey: key)
            }
        }
        for key in keys {
            Store.settings.removeObject(forKey: key)
        }
        let prefs = Preferences()
        XCTAssertFalse(prefs.panelToolbarBeside)
        XCTAssertFalse(prefs.panelToolbar)
        for key in keys {
            XCTAssertEqual(SettingsIndex.item(key)?.within, "address.shown", key)
        }
    }

    func testTheFieldGoesOnlyToTheWeb() {
        XCTAssertEqual(SidePanelToolbar.target("example.com")?.absoluteString, "https://example.com")
        XCTAssertEqual(SidePanelToolbar.target("http://example.com/a")?.absoluteString, "http://example.com/a")
        for typed in [
            "javascript:alert(1)",
            "javascript://%0aalert(1)",
            "file:///etc/passwd",
            "data:text/html,<b>hi</b>",
            "search://settings",
            "about:blank",
            "webkit-extension://abc/page.html",
            "ftp://example.com",
            "hello world",
            "",
        ] {
            XCTAssertNil(SidePanelToolbar.target(typed), typed)
        }
    }

    func testTheFieldOffersTheAddressThatArrived() {
        XCTAssertEqual(SidePanelToolbar.editable(URL(string: "https://example.com/a?b=1")), "https://example.com/a?b=1")
        XCTAssertEqual(SidePanelToolbar.editable(nil), "")
    }

    func testALongSiteKeepsItsEndInSight() {
        XCTAssertEqual(SidePanelToolbar.restTruncation, .head)
    }
}
