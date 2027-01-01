import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SiteDataReloadTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testDomainAndShortcut() throws {
        let command = try XCTUnwrap(Command.named(SiteDataReload.command))
        XCTAssertEqual(command.section, .view)
        XCTAssertNil(command.defaultKey)
        XCTAssertTrue(command.found(by: "Clear Site Data", key: nil))
        let saved = Store.settings.object(forKey: "shortcuts")
        defer { Store.settings.set(saved, forKey: "shortcuts") }
        let shortcut = KeyCombo("r", shift: true, option: true, control: true)
        ShortcutStore().assign(shortcut, to: command.id)
        XCTAssertEqual(ShortcutStore().customCommand(on: shortcut)?.id, command.id)
        XCTAssertEqual(SiteDataReload.site(at: URL(string: "https://app.example.co.uk:8080/login")), "example.co.uk")
        XCTAssertTrue(SiteDataReload.includes(".accounts.example.co.uk", in: "example.co.uk"))
        XCTAssertFalse(SiteDataReload.includes("notexample.co.uk", in: "example.co.uk"))
        XCTAssertNotEqual(SiteDataReload.site(at: URL(string: "https://one.github.io")), "github.io")
        XCTAssertEqual(SiteDataReload.site(at: URL(string: "http://[::1]:8080")), "::1")
        XCTAssertTrue(SiteDataReload.includes("[::1]", in: "::1"))
        XCTAssertNil(SiteDataReload.site(at: URL(string: "file:///tmp/index.html")))
        XCTAssertNil(SiteDataReload.site(at: URL(string: "search://settings")))
    }

    func testAsksAgainAfterCancel() {
        _ = NSApplication.shared
        let web = view(in: .nonPersistent())
        var prompts = 0
        for _ in 0..<2 {
            SiteDataReload.run(site: "example.com", in: web.configuration.websiteDataStore, over: web,
                               stillThere: { true }, reload: { XCTFail("A cancelled reset reloaded the page") },
                               present: { alert, _, reply in
                prompts += 1
                XCTAssertEqual(alert.messageText, "Clear data for example.com and reload?")
                XCTAssertFalse(alert.showsSuppressionButton)
                reply(.alertSecondButtonReturn)
            })
        }
        XCTAssertEqual(prompts, 2)
    }

    func testClearsBeforeReloadAndKeepsOtherSitesAndStores() async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer(["/page": .init(type: "text/html", body: "<title>Page</title>")])
        let address = server.url("/page")
        var other = try XCTUnwrap(URLComponents(url: address, resolvingAgainstBaseURL: false))
        other.host = "localhost"
        let otherAddress = try XCTUnwrap(other.url)
        let store = WKWebsiteDataStore.nonPersistent()
        let target = view(in: store)
        let otherSite = view(in: store)
        let otherStore = view(in: .nonPersistent())
        try await open(target, at: address)
        try await open(otherSite, at: otherAddress)
        try await open(otherStore, at: address)
        for web in [target, otherSite, otherStore] {
            _ = try await web.evaluateJavaScript("""
                localStorage.setItem('kept', 'yes');
                sessionStorage.setItem('kept', 'yes');
                document.cookie = 'searchTest=kept; path=/';
                """)
            let hasData = try await data(in: web)
            XCTAssertEqual(hasData, "yes|yes|searchTest=kept")
        }
        let loaded = expectation(description: "reloaded after clearing")
        let delegate = Navigation { loaded.fulfill() }
        target.navigationDelegate = delegate
        let site = try XCTUnwrap(SiteDataReload.site(at: address))
        SiteDataReload.run(site: site, in: store, over: target, stillThere: { true },
                           reload: { target.reloadFromOrigin() }, present: { _, _, reply in
            reply(.alertFirstButtonReturn)
        })
        await fulfillment(of: [loaded], timeout: 10)
        withExtendedLifetime(delegate) {}
        let reset = try await data(in: target)
        let keptSite = try await data(in: otherSite)
        let keptStore = try await data(in: otherStore)
        XCTAssertEqual(reset, "||")
        XCTAssertEqual(keptSite, "yes|yes|searchTest=kept")
        XCTAssertEqual(keptStore, "yes|yes|searchTest=kept")
    }

    func testClearsTheSitesSavedSessionCookiesOnly() async throws {
        let id = UUID()
        let file = Store.file("session-cookies-\(id.uuidString.lowercased()).json")
        do {
            let store = WKWebsiteDataStore(forIdentifier: id)
            SessionCookies.keep(store)
            let jar = store.httpCookieStore
            defer { SessionCookies.forget(identifier: id) }
            func cookie(for host: String) throws -> HTTPCookie {
                try XCTUnwrap(HTTPCookie(properties: [.name: "marker", .value: "test", .domain: host, .path: "/"]))
            }
            let target = try cookie(for: ".accounts.example.com")
            let other = try cookie(for: ".other-example.com")
            await jar.setCookie(target)
            await jar.setCookie(other)
            XCTAssertTrue(SessionCookies.write(.keeping([target, other]), to: file))
            await SiteDataReload.clear("example.com", in: store)
            let live = await jar.allCookies()
            let saved = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: file))
            XCTAssertEqual(live.map(\.domain), [other.domain])
            XCTAssertEqual(saved.cookies.map(\.domain), [other.domain])
        }
        // WebKit can keep the named store open for a turn after its last use.
        try? await WKWebsiteDataStore.remove(forIdentifier: id)
    }

    /// Neighbours under a public suffix are other sites, and so is the
    /// suffix itself when it has a page.
    func testNeighboursUnderAPublicSuffixAreOtherSites() {
        func site(_ text: String) -> String? { SiteDataReload.site(at: URL(string: text)) }
        XCTAssertEqual(site("https://one.github.io/page"), "one.github.io")
        XCTAssertEqual(site("https://a.one.github.io"), "one.github.io")
        XCTAssertFalse(SiteDataReload.includes("two.github.io", in: "one.github.io"))
        XCTAssertFalse(SiteDataReload.includes("github.io", in: "one.github.io"))
        XCTAssertFalse(SiteDataReload.includes("one.github.io", in: site("https://github.io") ?? ""))
        XCTAssertFalse(SiteDataReload.includes("other.co.uk", in: site("https://www.example.co.uk") ?? ""))
        XCTAssertEqual(site("https://WWW.Example.com./"), "example.com")
        XCTAssertFalse(SiteDataReload.includes("192.168.1.2", in: site("http://192.168.1.20") ?? ""))
    }

    // MARK: - the card's line, on a real tab

    func testTheCardHasItOnAWebPageOnly() async throws {
        try await withTab { tab, _, browser in
            XCTAssertTrue(SiteCard.clears(tab))

            let asleep = browser.newTab()
            asleep.restore(url: try XCTUnwrap(URL(string: "https://example.com")), title: "Asleep")
            XCTAssertTrue(asleep.asleep)
            XCTAssertFalse(SiteCard.clears(asleep))

            let blank = Tab(shy: true)
            defer { blank.close() }
            XCTAssertFalse(SiteCard.clears(blank))

            // On its way: the address is not yet the page that is there.
            tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://example.com")))
            XCTAssertFalse(SiteCard.clears(tab))
            tab.show(InternalPage(.settings))
            XCTAssertFalse(SiteCard.clears(tab))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("clear-\(UUID().uuidString).html")
        try Data("<title>File</title>".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = browser.open(file, foreground: false)
        try await until { tab.title == "File" }
        XCTAssertFalse(SiteCard.clears(tab))
    }

    /// The card's tab is cleared in its own store, whichever tab is in
    /// front, and only once the question naming its site is answered.
    func testClearsTheTabsOwnStoreAfterAsking() async throws {
        try await withTab { tab, address, browser in
            let front = browser.open(address, foreground: true)
            try await until { front.title == "Page" }
            XCTAssertTrue(browser.active === front)
            let web = try XCTUnwrap(tab.built), other = try XCTUnwrap(front.built)
            XCTAssertFalse(web.configuration.websiteDataStore === other.configuration.websiteDataStore)
            try await mark(web)
            try await mark(other)

            // The real question, which a test run answers with Cancel.
            let asked = Dialogs.askedInTest.count
            tab.clearSiteAndReload()
            XCTAssertEqual(Dialogs.askedInTest.dropFirst(asked), ["Clear data for 127.0.0.1 and reload?"])
            var kept = try await data(in: web)
            XCTAssertEqual(kept, "yes|yes|searchTest=kept")

            tab.clearSiteAndReload { _, over, reply in
                XCTAssertTrue(over === web)
                reply(.alertFirstButtonReturn)
            }
            try await until { await self.cookies(web).isEmpty }
            kept = try await data(in: other)
            XCTAssertEqual(kept, "yes|yes|searchTest=kept")
        }
    }

    func testNothingIsClearedOnceThePageMovedOnOrTheTabClosed() async throws {
        try await withTab { tab, _, _ in
            let web = try XCTUnwrap(tab.built)
            let store = web.configuration.websiteDataStore
            try await mark(web)
            var answer: ((NSApplication.ModalResponse) -> Void)?

            // The page goes elsewhere on its own while the question is up.
            tab.clearSiteAndReload { _, _, reply in answer = reply }
            _ = try await web.evaluateJavaScript("location.href = '/next'; null")
            try await until { tab.title == "Next" }
            try XCTUnwrap(answer)(.alertFirstButtonReturn)
            try await Task.sleep(for: .milliseconds(500))
            var left = await store.httpCookieStore.allCookies().map(\.name)
            XCTAssertEqual(left, ["searchTest"])

            // The tab is closed while it is up.
            answer = nil
            tab.clearSiteAndReload { _, _, reply in answer = reply }
            tab.close()
            try XCTUnwrap(answer)(.alertFirstButtonReturn)
            try await Task.sleep(for: .milliseconds(500))
            left = await store.httpCookieStore.allCookies().map(\.name)
            XCTAssertEqual(left, ["searchTest"])
        }
    }

    /// A private tab on a page of this Mac's own, behind the one in front.
    private func withTab(_ body: (Search.Tab, URL, Browser) async throws -> Void) async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer(["/page": .init(type: "text/html", body: "<title>Page</title>"),
                                          "/next": .init(type: "text/html", body: "<title>Next</title>")])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = browser.benchOpen(server.url("/page"), shy: true)
        defer { tab.close() }
        try await until { tab.title == "Page" && tab.siteDataReloadAddress != nil }
        try await body(tab, server.url("/page"), browser)
    }

    private func until(_ done: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out")
    }

    private func mark(_ web: WKWebView) async throws {
        _ = try await web.evaluateJavaScript("""
            localStorage.setItem('kept', 'yes');
            sessionStorage.setItem('kept', 'yes');
            document.cookie = 'searchTest=kept; path=/';
            """)
        let marked = try await data(in: web)
        XCTAssertEqual(marked, "yes|yes|searchTest=kept")
    }

    private func cookies(_ web: WKWebView) async -> [HTTPCookie] {
        await web.configuration.websiteDataStore.httpCookieStore.allCookies()
    }

    private func view(in store: WKWebsiteDataStore) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: config)
    }

    private func open(_ web: WKWebView, at address: URL) async throws {
        let loaded = expectation(description: "loaded \(address)")
        let delegate = Navigation { loaded.fulfill() }
        web.navigationDelegate = delegate
        web.load(URLRequest(url: address))
        await fulfillment(of: [loaded], timeout: 10)
        withExtendedLifetime(delegate) {}
        XCTAssertEqual(web.url, address)
    }

    private func data(in web: WKWebView) async throws -> String? {
        try await web.evaluateJavaScript("[localStorage.getItem('kept'), sessionStorage.getItem('kept'), document.cookie].join('|')") as? String
    }

    private final class Navigation: NSObject, WKNavigationDelegate {
        let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done() }
    }
}
