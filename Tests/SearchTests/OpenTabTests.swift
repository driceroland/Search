import AppKit
import XCTest
@testable import Search

/// The tab already on a page (OpenTab.swift): one set of rules for a link
/// from another app, the address field from any app and sidebar bookmarks.
@MainActor
final class OpenTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: - Which tab has the page

    func testTheSamePageWhateverItsSectionTrackingOrHostCase() {
        withWindow { browser in
            let tab = browser.newTab()
            tab.restore(url: address("https://example.com/doc?q=1#a"), title: "Doc")
            for same in ["https://example.com/doc?q=1", "https://example.com/doc?q=1#b",
                         "https://Example.com/doc/?q=1&utm_source=mail"] {
                XCTAssertTrue(browser.openTab(for: address(same)) === tab, same)
            }
            for other in ["https://example.com/doc?q=2", "https://example.com/other", "https://example.org/doc?q=1"] {
                XCTAssertNil(browser.openTab(for: address(other)), other)
            }
        }
    }

    func testTheTabInFrontFirst() throws {
        let server = try LocalPageServer(["/": .init(type: "text/html", body: "<title>Page</title>")])
        defer { server.stop() }
        withWindow { browser in
            let first = browser.newTab()
            first.restore(url: server.url("/"), title: "One")
            let second = browser.newTab()
            second.restore(url: server.url("/"), title: "Two")
            browser.select(second)
            XCTAssertTrue(browser.openTab(for: server.url("/")) === second)
            browser.select(first)
            XCTAssertTrue(browser.openTab(for: server.url("/")) === first)
        }
    }

    /// A private tab is signed in as nobody and kept apart, a script's tab
    /// is never selected for you, and a pin the window leaves out isn't there.
    func testNeverAPrivateTabAScriptsTabOrAPinTheWindowLeavesOut() throws {
        let server = try LocalPageServer(["/": .init(type: "text/html", body: "<title>Page</title>")])
        defer { server.stop() }
        let page = server.url("/")
        withWindow { browser in
            let other = browser.newTab()
            other.restore(url: address("https://example.com/other"), title: "Other")
            browser.newShyTab().restore(url: page, title: "Private")
            browser.benchOpen(page)
            browser.select(other)
            XCTAssertNil(browser.openTab(for: page))

            let pinned = browser.newTab()
            pinned.restore(url: page, title: "Pinned")
            browser.pin(pinned)
            defer { browser.unpin(pinned) }
            browser.select(other)
            XCTAssertTrue(browser.openTab(for: page) === pinned)
            browser.pinless = true
            defer { browser.pinless = false }
            XCTAssertNil(browser.openTab(for: page))
        }
    }

    /// The tab a page was opened in, redirected since, is that page's.
    func testTheTabARedirectTookAway() throws {
        let server = try LocalPageServer([
            "/start": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": "/end"]),
            "/end": .init(type: "text/html", body: "<title>End</title>"),
        ])
        defer { server.stop() }
        withWindow { browser in
            let tab = browser.open(server.url("/start"), foreground: false)
            wait(until: { tab.title == "End" })
            XCTAssertEqual(tab.address?.path, "/end")
            XCTAssertTrue(browser.openTab(for: server.url("/start")) === tab)
        }
    }

    /// A page that moved on by itself, as YouTube's next video does, is no
    /// longer the page the tab was opened at.
    func testNotTheTabAPageMovedOnFrom() throws {
        let server = try LocalPageServer(["/one": .init(type: "text/html", body: "<title>One</title>")])
        defer { server.stop() }
        withWindow { browser in
            let tab = browser.open(server.url("/one"), foreground: false)
            wait(until: { tab.title == "One" })
            tab.built?.evaluateJavaScript("history.pushState({}, '', '/two')")
            wait(until: { tab.address?.path == "/two" })
            XCTAssertEqual(tab.address?.path, "/two")
            XCTAssertTrue(browser.openTab(for: server.url("/two")) === tab)
            XCTAssertNil(browser.openTab(for: server.url("/one")))
        }
    }

    /// Sent to a sign-in page, the tab doesn't have the page asked for.
    func testNotTheTabLeftOnASignInPage() throws {
        let server = try LocalPageServer([
            "/doc": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": "/login"]),
            "/login": .init(type: "text/html", body: "<title>Sign in</title>"),
        ])
        defer { server.stop() }
        withWindow { browser in
            let tab = browser.open(server.url("/doc"), foreground: false)
            wait(until: { tab.title == "Sign in" })
            XCTAssertEqual(tab.address?.path, "/login")
            XCTAssertNil(browser.openTab(for: server.url("/doc")))
            XCTAssertTrue(browser.openTab(for: server.url("/login")) === tab)
        }
        let asked = address("https://example.com/doc")
        for signIn in ["https://example.com/users/sign_in", "https://sso.example.org/", "https://example.org/start?next=%2Fdoc",
                       "https://accounts.example.org/ServiceLogin?x=1"] {
            XCTAssertTrue(Browser.stoppedToSignIn(asked, at: address(signIn)), signIn)
        }
        for page in ["https://www.example.com/doc", "https://example.com/doc-2", "https://example.com/author/design-in-a-day",
                     "https://example.com/end?from=mail"] {
            XCTAssertFalse(Browser.stoppedToSignIn(asked, at: address(page)), page)
        }
    }

    // MARK: - The section

    func testTheSectionALinkTakesItsTabTo() {
        let here = address("https://example.com/doc?q=1#a")
        XCTAssertEqual(Browser.section(address("https://example.com/doc?q=1&utm_source=mail#b"), from: here),
                       address("https://example.com/doc?q=1#b"))
        XCTAssertNil(Browser.section(here, from: here))
        XCTAssertNil(Browser.section(address("https://example.com/doc?q=1"), from: here))
        XCTAssertNil(Browser.section(here, from: nil))
    }

    /// Moved in the page, not loaded again: the title stays.
    func testALinkFromAnotherAppMovesItsTabToTheSection() throws {
        let server = try LocalPageServer(["/doc": .init(type: "text/html", body: "<title>Doc</title><p id=a>A</p><p id=b>B</p>")])
        defer { server.stop() }
        let doc = server.url("/doc").absoluteString
        try withWindow(links: true) { browser in
            let blank = browser.newTab()
            let tab = browser.open(try XCTUnwrap(URL(string: doc + "#a")), foreground: false)
            wait(until: { tab.title == "Doc" })
            XCTAssertNotNil(tab.built)
            browser.select(blank)
            let count = browser.tabs.count

            Links.arrived(try XCTUnwrap(URL(string: doc + "?utm_source=mail#b")))
            XCTAssertEqual(browser.activeID, tab.id)
            XCTAssertEqual(browser.tabs.count, count)
            wait(until: { tab.address?.fragment == "b" })
            XCTAssertEqual(tab.address?.fragment, "b")
            XCTAssertNil(tab.address?.query)
            XCTAssertEqual(tab.title, "Doc")
        }
    }

    /// A tab still on its way to the page: its section never goes to the
    /// page being left, and the load goes on.
    func testTheSectionIsNeverGivenToThePageBefore() throws {
        let before = try LocalPageServer(["/before": .init(type: "text/html", body: """
            <title>Before</title><script>window.heard = []; onhashchange = () => heard.push(location.hash)</script>
            """)])
        defer { before.stop() }
        let server = try LocalPageServer(["/doc": .init(type: "text/html", body: "<title>Doc</title><p id=b>B</p>")])
        defer { server.stop() }
        withWindow { browser in
            let tab = browser.open(before.url("/before"), foreground: false)
            wait(until: { tab.title == "Before" })
            tab.setAddressOptimistically(server.url("/doc"))
            tab.goToSection(of: URL(string: server.url("/doc").absoluteString + "#b")!)
            wait(until: { tab.title == "Doc" && tab.address?.fragment == "b" })
            XCTAssertEqual(tab.title, "Doc")
            XCTAssertEqual(tab.address?.fragment, "b")
            XCTAssertEqual(tab.built?.backForwardList.backList.map { $0.url.fragment }, [nil])
        }
    }

    // MARK: - Each way in

    /// A site a rule sends to a space: its tab in that space, not the one
    /// with the same page in the space the window was showing.
    func testALinkSentToASpaceFindsItsTabInThatSpace() {
        let page = address("https://example.com/doc")
        withWindow(links: true) { browser in
            let prefs = browser.prefs
            let saved = (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.spaceRoutes)
            defer { (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.spaceRoutes) = saved }
            prefs.usesSpaces = true
            prefs.sendsLinksToSpaces = true

            let home = browser.spaceID
            let here = browser.newTab()
            here.restore(url: page, title: "Doc here")
            browser.addSpace(named: "Work \(UUID().uuidString.prefix(4))")
            let work = browser.spaceID
            guard work != home else { return XCTFail("addSpace didn't go to the new space") }
            defer { browser.switchSpace(to: home); browser.deleteSpace(work) }
            let there = browser.newTab()
            there.restore(url: page, title: "Doc at work")
            browser.newTab()
            let count = browser.tabs.count
            prefs.spaceRoutes = [SpaceRoute(site: "example.com", space: work)]
            browser.switchSpace(to: home)
            browser.select(here)

            XCTAssertTrue(Links.land(page) === browser)
            XCTAssertEqual(browser.spaceID, work)
            XCTAssertEqual(browser.activeID, there.id)
            XCTAssertEqual(browser.tabs.count, count)
        }
    }

    /// Everything else sent to one space: the page open in another has other
    /// sign-ins, and is not the one the link goes to.
    func testALinkNoRuleNamesLooksOnlyInTheSpaceForEverythingElse() {
        let page = address("https://example.com/doc")
        withWindow(links: true) { browser in
            let prefs = browser.prefs
            let saved = (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.spaceRoutes, prefs.spaceForOtherLinks)
            defer { (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.spaceRoutes, prefs.spaceForOtherLinks) = saved }
            prefs.usesSpaces = true
            prefs.sendsLinksToSpaces = true
            prefs.spaceRoutes = []

            let home = browser.spaceID
            let here = browser.newTab()
            here.restore(url: page, title: "Doc here")
            browser.addSpace(named: "Rest \(UUID().uuidString.prefix(4))")
            let rest = browser.spaceID
            guard rest != home else { return XCTFail("addSpace didn't go to the new space") }
            defer { browser.switchSpace(to: home); browser.deleteSpace(rest) }
            let there = browser.newTab()
            there.restore(url: page, title: "Doc there")
            browser.newTab()
            let count = browser.tabs.count
            prefs.spaceForOtherLinks = rest
            browser.switchSpace(to: home)
            browser.select(here)

            XCTAssertFalse(Links.goToOpen(page, includingSmallWindows: false, markdown: false))
            XCTAssertTrue(Links.land(page) === browser)
            XCTAssertEqual(browser.spaceID, rest)
            XCTAssertEqual(browser.activeID, there.id)
            XCTAssertEqual(browser.tabs.count, count)
        }
    }

    /// A bookmark to a site a rule sends to a space opens there once
    /// bookmarks follow the rules, and where you are before.
    /// Everything else is only for links from other apps.
    func testABookmarkFollowsTheRulesOnlyWhenAskedTo() {
        let page = address("https://example.com/doc")
        withWindow { browser in
            let prefs = browser.prefs
            let saved = (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.sendsBookmarksToSpaces,
                         prefs.spaceRoutes, prefs.spaceForOtherLinks)
            defer {
                (prefs.usesSpaces, prefs.sendsLinksToSpaces, prefs.sendsBookmarksToSpaces,
                 prefs.spaceRoutes, prefs.spaceForOtherLinks) = saved
            }
            prefs.usesSpaces = true
            prefs.sendsLinksToSpaces = true
            prefs.sendsBookmarksToSpaces = false

            let home = browser.spaceID
            browser.addSpace(named: "Work \(UUID().uuidString.prefix(4))")
            let work = browser.spaceID
            guard work != home else { return XCTFail("addSpace didn't go to the new space") }
            defer { browser.switchSpace(to: home); browser.deleteSpace(work) }
            prefs.spaceRoutes = [SpaceRoute(site: "example.com", space: work)]
            prefs.spaceForOtherLinks = work
            browser.switchSpace(to: home)
            browser.newTab().restore(url: address("https://other.example.org/"), title: "Here")

            browser.openBookmark(page)
            XCTAssertEqual(browser.spaceID, home, "off: where you are, as before")

            prefs.sendsBookmarksToSpaces = true
            browser.openBookmark(address("https://example.net/"))
            XCTAssertEqual(browser.spaceID, home, "no rule: Everything else is for other apps' links")

            browser.select(browser.newShyTab())
            browser.openBookmark(page)
            XCTAssertEqual(browser.spaceID, home, "from a private tab: stays")

            // A new tab from a private one is private too: one from the rest.
            browser.select(browser.tabs.first { !$0.shy && !$0.bench && $0.pin == nil }!)
            let here = browser.newTab()
            browser.select(here)
            browser.pickBookmark(page, inNewTab: true)
            XCTAssertEqual(browser.spaceID, work)
            XCTAssertFalse(browser.active === here, "in front")
        }
    }

    func testASidebarBookmarkGoesToItsTabAtItsSection() {
        withWindow { browser in
            let prefs = browser.prefs
            let saved = prefs.sideBookmarksReuse
            defer { prefs.sideBookmarksReuse = saved }
            prefs.sideBookmarksReuse = true
            let tab = browser.newTab()
            tab.restore(url: address("https://example.com/doc#a"), title: "Doc")
            browser.newTab()
            let count = browser.tabs.count

            browser.openSideBookmark(address("https://example.com/doc#b"), behind: false)
            XCTAssertEqual(browser.activeID, tab.id)
            XCTAssertEqual(browser.tabs.count, count)
            XCTAssertEqual(tab.address?.fragment, "b")
        }
    }

    func testTheAddressFieldFromAnyAppGoesToItsTabAtItsSection() {
        withWindow { browser in
            let prefs = browser.prefs
            let saved = (prefs.launcher, prefs.launcherLittle)
            let previous = Front.shared.browser
            let launcher = Launcher()
            defer {
                launcher.dismiss(keeping: false)
                (prefs.launcher, prefs.launcherLittle) = saved
                Front.shared.set(previous)
            }
            prefs.launcher = true
            prefs.launcherLittle = false
            Front.shared.set(browser)
            let tab = browser.newTab()
            tab.restore(url: address("https://example.com/doc#a"), title: "Doc")
            browser.newTab()
            let count = browser.tabs.count

            launcher.show()
            launcher.submit(address: address("https://example.com/doc#b"))
            XCTAssertEqual(browser.activeID, tab.id)
            XCTAssertEqual(browser.tabs.count, count)
            XCTAssertEqual(tab.address?.fragment, "b")
        }
    }

    // MARK: -

    private func address(_ text: String) -> URL { URL(string: text)! }

    /// A window registered as open, its tabs and session gone after `body`.
    /// `links`: Go to a tab that has the page on, links neither in a small
    /// window nor asking which space.
    private func withWindow(links: Bool = false, _ body: (Browser) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        Browsers.register(browser)
        let prefs = browser.prefs
        let saved = (prefs.linksFindTabs, prefs.littleLinks, prefs.asksSpaceForLinks, prefs.privateTabsInSeparateWindow)
        defer {
            browser.closeAll()
            // An empty session, so the next window doesn't open these again.
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
            Browsers.discard(browser)
            browser.window = nil
            (prefs.linksFindTabs, prefs.littleLinks, prefs.asksSpaceForLinks, prefs.privateTabsInSeparateWindow) = saved
        }
        prefs.linksFindTabs = links
        prefs.littleLinks = false
        prefs.asksSpaceForLinks = false
        prefs.privateTabsInSeparateWindow = false
        try body(browser)
    }

    private func wait(until done: () -> Bool, seconds: TimeInterval = 5) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
}
