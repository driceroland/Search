import AppKit
import XCTest
@testable import Search

/// Words typed in an empty tab wait in it, however it is left, and ⌘K raised
/// over them only borrows them (#2771). No window is drawn, and nothing typed
/// here leaves the Mac.
@MainActor
final class EmptyTabWordsTests: XCTestCase {
    private let elsewhere = URL(string: "http://127.0.0.1:9/elsewhere")!
    private var undo: [() -> Void] = []
    private var browser: Browser!
    private var home: Search.Tab!
    private var empty: Search.Tab!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        for on in [\Preferences.splitView, \.usesSpaces, \.usesTabGroups, \.commandBar] { set(on, true) }
        for off in [\Preferences.floatingNewTab, \.addressLine, \.newTabsArePrivate, \.returnTakesTop,
                    \.engineSuggests, \.newTabEveryTime] {
            set(off, false)
        }
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        begin()
    }

    override func tearDown() async throws {
        // What is opened here writes the session at once: an empty row over
        // it, or the next suite's window opens these.
        let last = tab()
        browser.showRow([last], active: last.id)
        browser.writeSession(now: true)
        browser.closeAll()
        browser = nil
        home = nil
        empty = nil
        undo.reversed().forEach { $0() }
        undo = []
    }

    /// A preference for this test alone.
    private func set<Value>(_ path: ReferenceWritableKeyPath<Preferences, Value>, _ value: Value) {
        let was = Shared.prefs[keyPath: path]
        undo.append { Shared.prefs[keyPath: path] = was }
        Shared.prefs[keyPath: path] = value
    }

    private func tab(_ url: URL? = nil) -> Search.Tab {
        let tab = Search.Tab(configuration: Web.configuration(space: Spaces.current))
        if let url { tab.restore(url: url, title: "Kettlebell club") }
        return tab
    }

    /// A page, and beside it an empty tab in front with words in it.
    private func begin(_ words: String = "unfinished") {
        home = tab(URL(string: "http://127.0.0.1:9/page"))
        empty = tab()
        browser.showRow([home, empty], active: empty.id)
        browser.typed = words
    }

    private func comesBack(_ message: String, line: UInt = #line) {
        XCTAssertNotEqual(browser.activeID, empty.id, "\(message): still in front", line: line)
        browser.select(empty)
        XCTAssertEqual(browser.typed, "unfinished", message, line: line)
    }

    // MARK: - typed for a site

    private let site = SearchSite(name: "Site", host: "site.example", template: "http://127.0.0.1:9/site?q=%s")

    /// The words, the site they were typed for, and nothing for the engine.
    private func siteAndWordsAreBack(_ message: String, line: UInt = #line) {
        XCTAssertEqual(browser.activeID, empty.id, message, line: line)
        XCTAssertEqual(browser.typed, "unfinished", message, line: line)
        XCTAssertEqual(browser.siteChip, site, message, line: line)
        XCTAssertNil(browser.engineQuestion(for: browser.typed), message, line: line)
    }

    private func asksTheEngine() {
        set(\.engineSuggests, true)
        set(\.customSuggest, "http://127.0.0.1:9/suggest?q=%s")
        XCTAssertNotNil(browser.engineQuestion(for: "unfinished"), "asked, with no site")
    }

    func testTheSiteWaitsWithTheWordsTypedForIt() {
        asksTheEngine()
        let ways: [(String, () -> Void)] = [
            ("another tab", { self.browser.select(self.home) }),
            ("a page opened", { self.browser.open(self.elsewhere, foreground: true) }),
            ("⌘T", { self.browser.launch() }),
            ("⌘K, another tab", { self.browser.summon(); self.browser.select(self.home) }),
        ]
        for (name, leave) in ways {
            begin("")
            browser.siteChip = site
            browser.typed = "unfinished"
            leave()
            XCTAssertNotEqual(browser.activeID, empty.id, name)
            XCTAssertNil(browser.siteChip, name)
            browser.select(empty)
            siteAndWordsAreBack(name)
        }
        browser.submit()
        XCTAssertEqual(empty.address?.absoluteString, "http://127.0.0.1:9/site?q=unfinished")
    }

    func testTheSiteWaitsInEachHalfOfASplit() throws {
        begin("")
        browser.select(home)
        browser.startSplit()
        let half = try XCTUnwrap(browser.active)
        XCTAssertTrue(half.isBlank)
        browser.siteChip = site
        browser.typed = "half"
        browser.focusPane(home)
        XCTAssertNil(browser.siteChip)
        browser.focusPane(half)
        XCTAssertEqual(browser.typed, "half")
        XCTAssertEqual(browser.siteChip, site)
    }

    func testTabSearchPutAwayGivesTheSiteBackWithTheWords() {
        asksTheEngine()
        let ways: [(String, () -> Void)] = [
            ("Escape", { self.browser.dismiss() }),
            ("⌘K again", { self.browser.searchTabsKey() }),
            ("the tab clicked", { self.browser.select(self.empty) }),
            ("⌘L", { self.browser.edit() }),
        ]
        for (name, putAway) in ways {
            for words in ["unfinished", ""] {
                begin("")
                browser.siteChip = site
                browser.typed = "unfinished"
                browser.summon()
                XCTAssertNil(browser.siteChip, name)
                browser.typed = words
                putAway()
                siteAndWordsAreBack("\(name), \(words)")
            }
        }
    }

    /// What was typed in ⌘K was never for the site.
    func testWordsChangedInTabSearchHaveNoSite() {
        begin("")
        browser.siteChip = site
        browser.typed = "unfinished"
        browser.summon()
        browser.typed = "kettle"
        browser.edit()
        XCTAssertEqual(browser.typed, "kettle")
        XCTAssertNil(browser.siteChip)
    }

    func testAnotherEmptyTabHasNotTheSite() {
        browser.siteChip = site
        let other = tab()
        browser.showRow([empty, other], active: empty.id)
        browser.siteChip = site
        browser.typed = "unfinished"
        browser.select(other)
        XCTAssertEqual(browser.typed, "")
        XCTAssertNil(browser.siteChip)
        browser.select(empty)
        siteAndWordsAreBack("back from another empty tab")
        // Used, the site is gone with the words.
        browser.submit()
        XCTAssertTrue(empty.draft.isEmpty)
    }

    // MARK: - left

    func testWordsWaitWhicheverWayTheTabIsLeft() throws {
        let ways: [(String, () throws -> Void)] = [
            ("a page opened in front", { self.browser.open(self.elsewhere, foreground: true) }),
            ("a link from another app", { self.browser.arrive(self.elsewhere) }),
            ("a page in a private tab", { self.browser.openShy(self.elsewhere) }),
            ("Settings", { self.browser.show(InternalPage(.settings)) }),
            ("New Tab in Group", {
                let group = try XCTUnwrap(self.browser.addTabGroup(containing: self.home))
                self.browser.newTab(inGroup: group)
            }),
            ("a closed tab brought back", {
                let gone = self.tab(self.elsewhere)
                self.browser.insert(gone, at: 0)
                self.browser.close(gone)
                self.browser.reopen(try XCTUnwrap(self.browser.ghosts.last))
            }),
        ]
        for (name, leave) in ways {
            begin()
            try leave()
            comesBack(name)
        }
    }

    func testWordsWaitInEachHalfOfASplit() throws {
        browser.startSplit()
        let right = try XCTUnwrap(browser.active)
        XCTAssertNotEqual(right.id, empty.id)
        XCTAssertEqual(browser.typed, "")
        browser.typed = "other half"
        browser.focusPane(empty)
        XCTAssertEqual(browser.typed, "unfinished")
        browser.focusPane(right)
        XCTAssertEqual(browser.typed, "other half")
    }

    func testWordsWaitThroughASwitchOfSpace() throws {
        let first = browser.spaceID
        browser.addSpace(named: "Second")
        let second = browser.spaceID
        XCTAssertNotEqual(first, second)
        defer {
            browser.switchSpace(to: first)
            browser.deleteSpace(second)
        }
        browser.switchSpace(to: first)
        browser.select(empty)
        browser.typed = "unfinished"
        browser.switchSpace(to: second)
        XCTAssertEqual(browser.typed, "")
        browser.switchSpace(to: first)
        XCTAssertEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.typed, "unfinished")
    }

    /// Next Tab, picked in the field over the page.
    func testACommandThatLeadsToTheTabLeavesItsWords() {
        browser.select(home)
        browser.edit()
        browser.typed = "next tab"
        browser.take(.command(.menu("tabs.next")))
        XCTAssertEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.typed, "unfinished")
    }

    // MARK: - ⌘K over the words

    func testTabSearchLeavesTheTabItsWords() {
        browser.summon()
        XCTAssertEqual(browser.typed, "unfinished", "⌘K starts with them")
        browser.typed = "unfinished search"
        browser.select(home)
        comesBack("another tab clicked")
        browser.summon()
        browser.typed = "unfinished search"
        browser.open(elsewhere, foreground: true)
        comesBack("a page opened in front")
    }

    /// Found with the tab's words as they were, they are used. Changed in ⌘K,
    /// only the change is.
    func testWordsThatFoundATabAreForgottenUnlessChangedInTabSearch() throws {
        let choices: [(String, () throws -> Void)] = [
            ("Return", { self.browser.submit() }),
            ("a click", { self.browser.take(try XCTUnwrap(self.browser.offers.first)) }),
        ]
        for (name, choose) in choices {
            begin("kettle")
            browser.summon()
            try choose()
            XCTAssertEqual(browser.activeID, home.id, name)
            browser.select(empty)
            XCTAssertEqual(browser.typed, "", "\(name), as they were")

            begin()
            browser.summon()
            browser.typed = "kettle"
            try choose()
            XCTAssertEqual(browser.activeID, home.id, name)
            comesBack("\(name), changed")
        }
    }

    func testTabSearchPutAwayGivesTheTabItsWordsBack() {
        browser.summon()
        browser.typed = "kettle"
        browser.dismiss()
        XCTAssertFalse(browser.summoning)
        XCTAssertEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.typed, "unfinished")
        XCTAssertFalse(browser.offers.contains { $0.tab == home.id }, "⌘K's rows went with it")
    }

    /// Nothing typed, and none of ⌘K's rows left for Return to take.
    func testReturnAfterTabSearchIsPutAwayStaysOnTheTab() {
        for putAway in [{ $0.dismiss() }, { $0.searchTabsKey() }] as [(Browser) -> Void] {
            begin("")
            browser.summon()
            XCTAssertEqual(browser.offers.map(\.tab), [home.id])
            putAway(browser)
            XCTAssertFalse(browser.summoning)
            XCTAssertTrue(browser.offers.isEmpty)
            XCTAssertNil(browser.picked)
            browser.submit()
            XCTAssertEqual(browser.activeID, empty.id)
        }
    }

    func testTheTabClickedUnderTabSearchHasItsWordsBack() {
        browser.summon()
        browser.typed = "kettle"
        browser.select(empty)
        XCTAssertFalse(browser.summoning)
        XCTAssertEqual(browser.typed, "unfinished")
        XCTAssertFalse(browser.offers.contains { $0.tab == home.id }, "⌘K's rows went with it")
    }

    /// The empty page of a pair stays too: only ⌘K is put away.
    func testTabSearchPutAwayLeavesTheEmptyHalf() throws {
        browser.select(home)
        browser.startSplit()
        let half = try XCTUnwrap(browser.active)
        browser.typed = "half"
        browser.summon()
        browser.dismiss()
        XCTAssertEqual(browser.activeID, half.id)
        XCTAssertEqual(browser.typed, "half")
    }

    func testNewTabFromTabSearchIsAnother() {
        browser.summon()
        browser.launch()
        XCTAssertNotEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.typed, "")
        comesBack("⌘T from ⌘K")
    }

    /// New tabs are private: the words move to the private tab and the empty
    /// one goes, with ⌘K pressed on the way or not. Changed in ⌘K, both sets
    /// of words are kept.
    func testTheWordsMoveToAPrivateNewTabOnce() {
        set(\.newTabsArePrivate, true)
        let ways: [(String, String, () -> Void)] = [
            ("⌘T", "unfinished", {}),
            ("⌘K, Escape, ⌘T", "unfinished", { self.browser.summon(); self.browser.dismiss() }),
            ("⌘K, ⌘T", "unfinished", { self.browser.summon() }),
            ("⌘K, changed, ⌘T", "otters", { self.browser.summon(); self.browser.typed = "otters" }),
        ]
        for (name, words, lead) in ways {
            begin()
            lead()
            browser.launch()
            XCTAssertEqual(browser.active?.shy, true, name)
            XCTAssertEqual(browser.typed, words, name)
            let changed = words != "unfinished"
            XCTAssertEqual(browser.tabs.contains { $0.id == empty.id }, changed, name)
            if changed { XCTAssertEqual(empty.draft, "unfinished", name) }
            for secret in browser.tabs where secret.shy { browser.close(secret) }
        }
    }

    /// The field the last page leaves stands in no row, words in it or not:
    /// ⌘K over them doesn't put it there.
    func testTabSearchKeepsTheLastPagesFieldOutOfTheRow() async throws {
        set(\.floatingNewTab, true)
        let pinned = tab(URL(string: "http://127.0.0.1:9/pinned"))
        browser.showRow([pinned, home], active: home.id)
        browser.pin(pinned)
        browser.select(home)
        browser.close(home)
        let field = try XCTUnwrap(browser.active)
        XCTAssertTrue(field.isFloatingPlaceholder)
        browser.typed = "kettle"
        browser.summon()
        XCTAssertTrue(field.isFloatingPlaceholder, "⌘K up")
        browser.dismiss()
        XCTAssertTrue(field.isFloatingPlaceholder, "⌘K put away")
        // Its words found a tab: nothing is left of it.
        browser.summon()
        browser.submit()
        XCTAssertEqual(browser.activeID, pinned.id)
        for _ in 0..<50 where browser.tabs.contains(where: { $0.id == field.id }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(browser.tabs.contains { $0.id == field.id }, "used, it goes")
        browser.unpin(pinned)
    }

    /// ⌘Return in ⌘K opens behind, and the tab is as it was.
    func testATabOpenedBehindFromTabSearchLeavesTheWords() {
        browser.summon()
        browser.typed = "otters"
        browser.submit(aside: true)
        XCTAssertEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.typed, "unfinished")
    }

    func testWordsUsedInTheirOwnTabAreGone() {
        browser.submit(aside: true, front: true)
        XCTAssertNotEqual(browser.activeID, empty.id)
        browser.select(empty)
        XCTAssertEqual(browser.typed, "")
    }
}
