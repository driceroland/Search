import AppKit
import WebKit
import XCTest
@testable import Search

/// A website in the side panel is kept after the panel closes, if chosen.
@MainActor
final class SitePanelKeptTests: XCTestCase {
    private let pages = SidePanelPages.shared
    private var browser: Browser!
    private var site: URL!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        browser.prefs.panelLast = [:]
        browser.prefs.keepsPanelSite = true
        site = URL(string: "https://panel.example/new")
    }

    override func tearDown() async throws {
        pages.drop(in: browser)
        pages.forget(in: browser)
        browser.prefs.keepsPanelSite = false
        browser.prefs.panelSite = ""
        browser = nil
    }

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    /// The panel open on a page of the site, without a network.
    @discardableResult
    private func open(at place: String = "https://panel.example/chat/1") async throws -> WKWebView {
        XCTAssertTrue(browser.showSiteInPanel(site))
        let web = try XCTUnwrap(pages.web(in: browser))
        web.stopLoading()
        web.loadHTMLString("<title>chat</title><textarea></textarea>", baseURL: URL(string: place))
        try await until("the page arrives") { pages.siteArrived(in: browser)?.absoluteString == place && !web.isLoading }
        return web
    }

    func testClosedAndOpenedAgainIsTheSamePage() async throws {
        let web = try await open()
        browser.closeSidePanel()
        XCTAssertNil(browser.sidePanel)
        XCTAssertNil(pages.web(in: browser))
        XCTAssertTrue(pages.keptSite(in: browser) === web)
        XCTAssertTrue(pages.siteViews.contains { $0 === web }, "a frame rate change still reaches it")

        browser.toggleSitePanel()
        XCTAssertTrue(browser.sidePanelShown)
        XCTAssertTrue(pages.web(in: browser) === web)
        XCTAssertNil(pages.keptSite(in: browser))

        browser.closeSidePanel()
        browser.showSiteInPanel(site, resuming: true)
        XCTAssertTrue(pages.web(in: browser) === web, "from its name in the menu too")
    }

    func testAnotherSiteOrAnExactPageIsLoadedFresh() async throws {
        let web = try await open()
        browser.closeSidePanel()
        browser.showSiteInPanel(site)
        XCTAssertFalse(pages.web(in: browser) === web, "a page asked for by address is that page")
        XCTAssertNil(pages.keptSite(in: browser))

        let again = try await open()
        browser.closeSidePanel()
        browser.showSiteInPanel(try XCTUnwrap(URL(string: "https://other.example/")), resuming: true)
        XCTAssertFalse(pages.web(in: browser) === again)
        XCTAssertNil(pages.keptSite(in: browser))
    }

    func testOnlyWithItsOwnSignIns() async throws {
        let web = try await open()
        browser.closeSidePanel()
        let fresh = Space(id: UUID(), name: "Fresh", colour: 0, sharesSignIns: false)
        let home = browser.spaceID
        browser.spaces.append(fresh)
        defer { browser.spaceID = home; browser.spaces.removeAll { $0.id == fresh.id } }
        browser.spaceID = fresh.id
        XCTAssertFalse(browser.panelStore(fresh.id) === web.configuration.websiteDataStore)
        XCTAssertNil(pages.resumeSite(on: nil, in: browser))
        browser.toggleSitePanel()
        XCTAssertFalse(pages.web(in: browser) === web)
        XCTAssertEqual(browser.sidePanel, .site(url: site, space: fresh.id), "nor the address it was on")
    }

    func testOffItStartsOver() async throws {
        Store.settings.removeObject(forKey: "panel.keeps")
        XCTAssertFalse(Preferences().keepsPanelSite, "off unless chosen")

        browser.prefs.keepsPanelSite = false
        let web = try await open()
        browser.closeSidePanel()
        XCTAssertNil(pages.keptSite(in: browser))
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
        browser.toggleSitePanel()
        XCTAssertFalse(pages.web(in: browser) === web)
        XCTAssertEqual(browser.sidePanel, .site(url: site, space: browser.spaceID))
    }

    func testTurnedOffLetsTheKeptPageGo() async throws {
        try await open()
        browser.closeSidePanel()
        XCTAssertNotNil(pages.keptSite(in: browser))
        browser.prefs.keepsPanelSite = false
        XCTAssertNil(pages.keptSite(in: browser))
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
    }

    func testLetGoWhenMemoryIsShortOrTheWindowOrHistoryGoes() async throws {
        try await open()
        browser.closeSidePanel()
        pages.dropKept()
        XCTAssertNil(pages.keptSite(in: browser))

        try await open()
        browser.closeSidePanel()
        pages.forget(in: browser)
        XCTAssertNil(pages.keptSite(in: browser))

        try await open()
        browser.closeSidePanel()
        browser.clearHistory()
        XCTAssertNil(pages.keptSite(in: browser))
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
    }

    func testACrashWhileKeptEndsIt() async throws {
        let web = try await open()
        browser.closeSidePanel()
        web.navigationDelegate?.webViewWebContentProcessDidTerminate?(web)
        XCTAssertNil(pages.keptSite(in: browser))
    }

    func testAPageThatNeverArrivedIsNotKept() {
        browser.showSiteInPanel(site)
        browser.closeSidePanel()
        XCTAssertNil(pages.keptSite(in: browser))
    }

    func testNothingIsKeptOfThePrivateWindow() async throws {
        let shown = browser!
        browser = Browser(record: WindowRecord(), privateWindow: true)
        defer { pages.drop(in: browser); pages.forget(in: browser); browser = shown }
        try await open()
        browser.closeSidePanel()
        XCTAssertNil(pages.keptSite(in: browser))
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
    }

    func testThePrivateWindowIsNotToldWhereAnotherWasLeft() async throws {
        try await open()
        browser.closeSidePanel()
        XCTAssertFalse(browser.prefs.panelLast.isEmpty)
        let shown = browser!, place = browser.spaceID
        browser = Browser(record: WindowRecord(), privateWindow: true)
        defer { pages.drop(in: browser); pages.forget(in: browser); browser = shown }
        browser.spaceID = place
        browser.toggleSitePanel()
        XCTAssertEqual(browser.sidePanel, .site(url: site, space: place), "its start, not the page left in the other window")
    }

    func testAStoreErasedLetsTheKeptPageGo() async throws {
        try await open()
        browser.closeSidePanel()
        // A space deleted on another Mac, with no window showing it.
        Spaces.eraseStore(nil, id: UUID())
        XCTAssertNil(pages.keptSite(in: browser))
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
    }

    func testMovedToATabIsNotKept() async throws {
        try await open()
        browser.sitePanelToTab()
        XCTAssertNil(pages.keptSite(in: browser))
    }

    func testOpensWhereItWasLeftOnceThePageIsGone() async throws {
        try await open()
        browser.closeSidePanel()
        pages.dropKept()
        browser.toggleSitePanel()
        guard case .site(let url, _) = browser.sidePanel else { return XCTFail("no site in the panel") }
        XCTAssertEqual(url.absoluteString, "https://panel.example/chat/1")
        XCTAssertEqual(browser.prefs.panelSite, site.absoluteString, "its start stays its start")
    }

    func testAnAddressWithAPasswordIsNotWrittenDown() async throws {
        try await open(at: "https://me:secret@panel.example/chat/1")
        browser.closeSidePanel()
        XCTAssertTrue(browser.prefs.panelLast.isEmpty)
    }

    func testWanderedOffOpensAtItsStart() async throws {
        try await open(at: "https://elsewhere.example/page")
        browser.closeSidePanel()
        pages.dropKept()
        browser.toggleSitePanel()
        guard case .site(let url, _) = browser.sidePanel else { return XCTFail("no site in the panel") }
        XCTAssertEqual(url, site)
    }

    func testSameSite() {
        func same(_ page: String, _ asked: String) -> Bool { PanelSites.same(URL(string: page), as: URL(string: asked)) }
        XCTAssertTrue(same("https://www.a.example/x", "https://a.example/"))
        XCTAssertTrue(same("https://a.example/", "http://a.example/"))
        XCTAssertFalse(same("http://a.example/", "https://a.example/"))
        XCTAssertFalse(same("http://a.example:8000/", "http://a.example:9000/"))
        XCTAssertFalse(same("https://b.a.example/", "https://a.example/"))
    }
}
