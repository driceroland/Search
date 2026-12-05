import AppKit
import WebKit
import XCTest
@testable import Search

/// Always allow a site to open an app (#909, idea 567; AppSites.swift).
@MainActor
final class AppSitesTests: XCTestCase {
    private var browser: Browser!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        browser.prefs.appSites = [:]
    }

    override func tearDown() {
        browser.closeAll()
        browser.prefs.appSites = [:]
        browser = nil
    }

    private func tab(_ url: String, privateMode: Bool = false) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(shy: privateMode, configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        return tab
    }

    func testOnlyTheKeptPairIsAllowed() {
        let kept = ["zoom.us": Set(["us.zoom.xos"])]
        XCTAssertTrue(AppSites.allows(kept, site: "zoom.us", app: "us.zoom.xos"))
        // Another app for the same site, the same app for another site.
        XCTAssertFalse(AppSites.allows(kept, site: "zoom.us", app: "com.microsoft.teams2"))
        XCTAssertFalse(AppSites.allows(kept, site: "zoom-meetings.example", app: "us.zoom.xos"))
        // No site (a file, about:blank) or no app id: never allowed.
        XCTAssertFalse(AppSites.allows(kept, site: nil, app: "us.zoom.xos"))
        XCTAssertFalse(AppSites.allows(kept, site: "zoom.us", app: nil))
        XCTAssertFalse(AppSites.allows([:], site: "zoom.us", app: "us.zoom.xos"))
    }

    func testTheSiteIsTheRegistrableDomain() {
        // A meeting on a subdomain counts as the site's own.
        XCTAssertEqual(BlockedPopups.site(of: URL(string: "https://us02web.zoom.us/j/123")), "zoom.us")
    }

    func testAddingAndRemovingKeepNoEmptySite() {
        var kept = AppSites.adding("us.zoom.xos", for: "zoom.us", to: [:])
        kept = AppSites.adding("com.microsoft.teams2", for: "zoom.us", to: kept)
        XCTAssertEqual(kept["zoom.us"], ["us.zoom.xos", "com.microsoft.teams2"])
        kept = AppSites.removing("us.zoom.xos", for: "zoom.us", from: kept)
        XCTAssertEqual(kept["zoom.us"], ["com.microsoft.teams2"])
        kept = AppSites.removing("com.microsoft.teams2", for: "zoom.us", from: kept)
        XCTAssertNil(kept["zoom.us"])
        XCTAssertTrue(AppSites.removing("x", for: "nowhere.test", from: kept).isEmpty)
    }

    func testTheBoxSaysForHowLong() {
        XCTAssertEqual(AppSites.offer(site: "zoom.us", app: "zoom.us", shy: false), "Always allow zoom.us to open zoom.us")
        XCTAssertEqual(AppSites.offer(site: "zoom.us", app: "zoom.us", shy: true), "Allow zoom.us to open zoom.us in this tab")
    }

    func testAllowingIsKeptInSettingsAndRemovedFromThere() {
        let page = tab("https://us02web.zoom.us/j/123")
        browser.allowApp("us.zoom.xos", site: "zoom.us", in: page)
        XCTAssertEqual(browser.prefs.appSites, ["zoom.us": ["us.zoom.xos"]])
        XCTAssertEqual(Preferences().appSites, ["zoom.us": ["us.zoom.xos"]])
        XCTAssertTrue(page.appSites.isEmpty)
        XCTAssertTrue(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: page))
        XCTAssertTrue(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: nil))
        browser.prefs.appSites = AppSites.removing("us.zoom.xos", for: "zoom.us", from: browser.prefs.appSites)
        XCTAssertTrue(Preferences().appSites.isEmpty)
        XCTAssertFalse(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: page))
    }

    func testPrivateTabAllowsOnlyForItselfAndWritesNothing() {
        let page = tab("https://us02web.zoom.us/j/123", privateMode: true)
        browser.allowApp("us.zoom.xos", site: "zoom.us", in: page)
        XCTAssertEqual(page.appSites, ["zoom.us": ["us.zoom.xos"]])
        XCTAssertTrue(browser.prefs.appSites.isEmpty)
        XCTAssertTrue(Preferences().appSites.isEmpty)
        XCTAssertTrue(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: page))
        // Another tab, private or not, is still asked.
        XCTAssertFalse(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: tab("https://zoom.us/j/1", privateMode: true)))
        XCTAssertFalse(browser.appAllowed("us.zoom.xos", site: "zoom.us", in: tab("https://zoom.us/j/1")))
        // But the saved list does apply in a private tab.
        browser.prefs.appSites = ["microsoft.com": ["com.microsoft.teams2"]]
        XCTAssertTrue(browser.appAllowed("com.microsoft.teams2", site: "microsoft.com", in: page))
    }

    func testAStoredListThatIsNotAListReadsAsEmpty() {
        Store.settings.set("zoom.us", forKey: "privacy.appSites")
        XCTAssertTrue(Preferences().appSites.isEmpty)
        Store.settings.removeObject(forKey: "privacy.appSites")
    }
}
