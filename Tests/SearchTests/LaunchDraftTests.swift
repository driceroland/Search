import AppKit
import XCTest
@testable import Search

/// What ⌘T's floating field was left with comes back at the next ⌘T, but
/// words typed over a private page never come back over a regular one
/// (#2771).
@MainActor
final class LaunchDraftTests: XCTestCase {
    private var browser: Browser!
    private var floating = false

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        floating = browser.prefs.floatingNewTab
        browser.prefs.floatingNewTab = true
    }

    override func tearDown() {
        browser.prefs.floatingNewTab = floating
        browser.closeAll()
        browser = nil
        super.tearDown()
    }

    private func page(_ name: String, shy: Bool = false) -> Tab {
        let tab = shy ? Tab(shy: true) : Tab(configuration: Web.configuration(space: browser.spaceID))
        tab.restore(url: URL(string: "https://example.com/\(name)")!, title: name)
        return tab
    }

    private func leave(_ words: String, over tab: Tab) {
        browser.select(tab)
        browser.launch()
        XCTAssertTrue(browser.launching)
        browser.typed = words
        browser.dismiss()
        XCTAssertFalse(browser.launching)
    }

    func testWordsFromAPrivatePageDoNotReachARegularOne() {
        let secret = page("secret", shy: true), regular = page("regular")
        browser.showRow([secret, regular], active: secret.id)
        leave("a private matter", over: secret)
        browser.select(regular)
        browser.launch()
        XCTAssertTrue(browser.launching)
        XCTAssertEqual(browser.typed, "")
        // Nor later, back over the private page: they are let go of.
        browser.dismiss()
        browser.select(secret)
        browser.launch()
        XCTAssertEqual(browser.typed, "")
    }

    func testWordsComeBackOverPrivatePagesAndFromRegularOnes() {
        let secret = page("secret", shy: true), regular = page("regular"), other = page("other")
        browser.showRow([secret, regular, other], active: secret.id)
        leave("a private matter", over: secret)
        browser.launch()
        XCTAssertEqual(browser.typed, "a private matter")
        browser.typed = ""
        browser.dismiss()
        leave("swift actors", over: regular)
        browser.select(other)
        browser.launch()
        XCTAssertEqual(browser.typed, "swift actors")
    }

    private let site = SearchSite(name: "Site", host: "site.example", template: "http://127.0.0.1:9/site?q=%s")

    private func leave(_ words: String, for site: SearchSite, over tab: Tab) {
        browser.select(tab)
        browser.launch()
        browser.siteChip = site
        browser.typed = words
        browser.dismiss()
        XCTAssertNil(browser.siteChip)
    }

    /// The words came back alone, for the engine to be asked about.
    func testTheSiteComesBackWithItsWords() {
        let was = (browser.prefs.engineSuggests, browser.prefs.engine)
        browser.prefs.engineSuggests = true
        browser.prefs.engine = .google
        defer { (browser.prefs.engineSuggests, browser.prefs.engine) = was }
        let one = page("one"), two = page("two")
        browser.showRow([one, two], active: one.id)
        leave("otters", for: site, over: one)
        browser.select(two)
        for _ in 1...2 {
            browser.launch()
            XCTAssertEqual(browser.typed, "otters")
            XCTAssertEqual(browser.siteChip, site)
            XCTAssertNil(browser.engineQuestion(for: browser.typed))
            browser.dismiss()
        }
        // Emptied, nothing of it is left for the next.
        browser.launch()
        browser.typed = ""
        browser.dismiss()
        browser.launch()
        XCTAssertNil(browser.siteChip)
    }

    func testASiteFromAPrivatePageDoesNotReachARegularOne() {
        let secret = page("secret", shy: true), regular = page("regular")
        browser.showRow([secret, regular], active: secret.id)
        leave("a private matter", for: site, over: secret)
        browser.launch()
        XCTAssertEqual(browser.siteChip, site, "the same page")
        browser.dismiss()
        browser.select(regular)
        browser.launch()
        XCTAssertEqual(browser.typed, "")
        XCTAssertNil(browser.siteChip)
    }

    /// The window's only tab, private, moved to another space with the field
    /// up: the regular tab left in its place has none of its words, nor a
    /// question for the engine. Each key's field alike.
    func testTheOnlyPrivateTabMovedAwayTakesItsWordsWithIt() {
        let prefs = browser.prefs
        let was = (prefs.usesSpaces, prefs.engineSuggests)
        prefs.usesSpaces = true
        prefs.engineSuggests = true
        let other = Space(id: UUID(), name: "Other", colour: 0, sharesSignIns: true)
        browser.spaces.append(other)
        defer {
            browser.spaces.removeAll { $0.id == other.id }
            (prefs.usesSpaces, prefs.engineSuggests) = was
        }
        let raise: [(String, () -> Void)] = [
            ("⌘T", { self.browser.launch() }), ("⌘K", { self.browser.summon() }), ("⌘L", { self.browser.edit() })]
        for (key, up) in raise {
            let secret = page("secret", shy: true)
            browser.showRow([secret], active: secret.id)
            up()
            browser.typed = "a private matter"
            browser.move(secret, toSpace: other.id, follow: false)
            XCTAssertEqual(browser.active?.shy, false, key)
            XCTAssertEqual(browser.typed, "", key)
            XCTAssertNil(browser.engineQuestion(for: browser.typed), key)
            browser.dismiss()
            let regular = page("regular")
            browser.showRow([regular], active: regular.id)
            browser.launch()
            XCTAssertEqual(browser.typed, "", key)
            browser.dismiss()
        }
    }

    /// A page that opens a window in front puts its tab there without
    /// picking it (createWebViewWith): the words of a private new tab stay
    /// out of the field there, a site to search in it or not.
    func testARegularTabPutInFrontHasNoneOfThePrivateWords() {
        let secret = Tab(shy: true), regular = Tab(configuration: Web.configuration(space: browser.spaceID))
        for site in [nil, SearchSite(name: "Example", host: "example.com", template: "https://example.com/?q=%s")] {
            browser.showRow([secret, regular], active: secret.id)
            browser.siteChip = site
            browser.typed = "a private matter"
            browser.activeID = regular.id
            XCTAssertEqual(browser.typed, "")
            XCTAssertNil(browser.siteChip)
            browser.editing = false
            XCTAssertFalse(browser.offers.contains { $0.key.contains("private") })
            browser.select(secret)
            XCTAssertEqual(regular.draft, "")
        }
    }

    func testARegularTabsWordsAreStillItsDraft() {
        let one = Tab(configuration: Web.configuration(space: browser.spaceID)), two = page("two"), secret = page("secret", shy: true)
        browser.showRow([one, two, secret], active: one.id)
        browser.typed = "swift actors"
        browser.select(secret)
        browser.select(two)
        browser.select(one)
        XCTAssertEqual(browser.typed, "swift actors")
        // And a private new tab's own words, back in it alone.
        let blank = Tab(shy: true)
        browser.showRow([one, blank], active: blank.id)
        browser.typed = "a private matter"
        browser.select(one)
        XCTAssertNotEqual(browser.typed, "a private matter")
        browser.select(blank)
        XCTAssertEqual(browser.typed, "a private matter")
    }

    /// The field over other apps, raised with a private page in front in
    /// Search, then with a regular one.
    func testTheFieldFromAnyAppKeepsNoPrivateWordsForARegularPage() {
        let prefs = Shared.prefs, launcher = Launcher.shared, front = Front.shared.browser
        let was = (prefs.launcher, prefs.bench)
        prefs.launcher = true
        // Its panel and key left alone, as the bench has them.
        prefs.bench = true
        Front.shared.set(browser)
        defer {
            launcher.dismiss(keeping: false)
            Front.shared.set(front)
            (prefs.launcher, prefs.bench) = was
        }
        let secret = page("secret", shy: true), regular = page("regular")
        browser.showRow([secret, regular], active: secret.id)
        launcher.show()
        launcher.type("a private matter")
        launcher.dismiss()
        launcher.show()
        XCTAssertEqual(launcher.typed, "a private matter", "the same page")
        launcher.dismiss()
        browser.select(regular)
        launcher.show()
        XCTAssertEqual(launcher.typed, "")
        launcher.type("swift actors")
        launcher.dismiss()
        launcher.show()
        XCTAssertEqual(launcher.typed, "swift actors")
    }
}
