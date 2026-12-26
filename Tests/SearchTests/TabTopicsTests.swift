import AppKit
import XCTest
@testable import Search

@MainActor
final class TabTopicsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTopicsIsAStandaloneTabsAdvancedRowAndFindable() throws {
        let key = "tabs.topics"
        let row = try XCTUnwrap(SettingsIndex.item(key))
        XCTAssertEqual(row.page, .tabs)
        XCTAssertEqual(row.keys, [key])
        XCTAssertTrue(row.advanced)
        XCTAssertNil(row.within)
        XCTAssertNil(row.parent)
        XCTAssertTrue(SettingsIndex.advanced(of: .tabs).contains { $0.id == key })
        XCTAssertFalse(SettingsIndex.items(in: row.group).contains { $0.id == key })
        for query in ["topics", "related tabs", "apple intelligence", "sparkles"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == key }, query)
        }
    }

    func testTopicModeDefaultsToOffAndPersistsEveryChoice() {
        let key = "tabs.topics"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }

        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertEqual(prefs.topicMode, .never)
        XCTAssertNil(Store.settings.object(forKey: key))

        for mode in [TopicMode.suggest, .automatic, .never] {
            prefs.topicMode = mode
            XCTAssertEqual(Store.settings.string(forKey: key), mode.rawValue)
            XCTAssertEqual(Preferences().topicMode, mode)
        }

        Store.settings.set("unknown", forKey: key)
        XCTAssertEqual(Preferences().topicMode, .never)
    }

    func testOnlyWebHostsAndBoundedSingleLineTitles() throws {
        let page = try XCTUnwrap(TopicPage(id: UUID(), title: "A\nB\tC",
            address: URL(string: "https://user:pass@example.org/private?q=token#fragment")))
        XCTAssertEqual(page.title, "A B C")
        XCTAssertEqual(page.host, "example.org")
        XCTAssertNil(TopicPage(id: UUID(), title: "Private", address: URL(string: "file:///tmp/a")))
        XCTAssertNil(TopicPage(id: UUID(), title: "Blank", address: nil))
    }

    func testSuggestionsAreCachedAndAutomaticGroupingIsOptIn() async {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.topicMode, prefs.usesTabGroups)
        prefs.topicMode = .never
        prefs.usesTabGroups = true
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            (prefs.topicMode, prefs.usesTabGroups) = saved
        }
        let pages = [Tab(), Tab()]
        for tab in pages { tab.restore(url: URL(string: "https://example.org/")!, title: "Reading") }
        browser.tabGroups = []
        browser.showRow(pages, active: pages[0].id)
        var calls = 0
        let search = TopicSearch { input in
            calls += 1
            return [TabTopic(name: "Reading", pages: input)]
        }
        await search.run(browser, manual: false)
        XCTAssertEqual(calls, 0)
        prefs.topicMode = .suggest
        await search.run(browser, manual: false)
        await search.run(browser, manual: false)
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(search.matches.count, 1)
        XCTAssertTrue(browser.tabGroups.isEmpty)
        search.stop()
        prefs.topicMode = .automatic
        await search.run(browser, manual: false)
        XCTAssertEqual(browser.tabGroups.map(\.name), ["Reading"])
        XCTAssertTrue(browser.canUndoMove)
        browser.undoMove()
        XCTAssertTrue(browser.tabGroups.isEmpty)
        XCTAssertEqual(browser.topicPages.count, 2)
        await search.run(browser, manual: false)
        XCTAssertTrue(browser.tabGroups.isEmpty, "Undo must survive the next automatic scan")
        await search.run(browser, manual: true)
        XCTAssertEqual(browser.tabGroups.map(\.name), ["Reading"])
    }

    func testRepeatedResearchSearchesAndProviderBoilerplate() {
        let titles = ["Cellular automata research", "Game theory", "Neural cellular automata",
                      "Group theory", "Music", "Inbox"]
        let pages = titles.map { TopicPage(id: UUID(), title: $0 + " - Google Search",
                                           address: URL(string: "https://www.google.com"))! }
        for _ in 0..<2 {
            let groups = TabTopic.phrases(pages)
            XCTAssertEqual(groups.map(\.name), ["Cellular Automata", "Theory"])
            XCTAssertEqual(groups.map(\.pages), [[pages[0], pages[2]], [pages[1], pages[3]]])
        }
        XCTAssertTrue(TabTopic.phrases(Array(pages.suffix(2))).isEmpty)
    }

    func testManualRetryBypassesEmptyCacheAndSurvivesBackgroundNotification() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.topicMode, prefs.usesTabGroups)
        prefs.topicMode = .suggest
        prefs.usesTabGroups = true
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            (prefs.topicMode, prefs.usesTabGroups) = saved
        }
        let pages = [Tab(), Tab()]
        for tab in pages { tab.restore(url: URL(string: "https://example.org/")!, title: "Reading") }
        var calls = 0
        let search = TopicSearch { input in
            calls += 1
            if calls == 1 { return [] }
            try await Task.sleep(for: .milliseconds(30))
            return [TabTopic(name: "Reading", pages: input)]
        }
        defer { search.stop() }
        browser.showRow([pages[0]], active: pages[0].id)
        await search.run(browser, manual: false)
        XCTAssertEqual(calls, 0)
        browser.showRow(pages, active: pages[0].id)
        await search.run(browser, manual: false)
        XCTAssertEqual(calls, 1)
        search.schedule(browser, manual: true)
        await Task.yield()
        search.schedule(browser)
        for _ in 0..<100 where search.matches.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(search.matches.map(\.name), ["Reading"])
        XCTAssertFalse(search.searching)
    }

    func testBadModelIDsNeverClaimPages() {
        let pages = (1...4).compactMap { TopicPage(id: UUID(), title: String($0), address: URL(string: "https://example.org")) }
        let results = TabTopic.validated([("One", [1]), ("Duplicate", [1,1]), ("Outside", [0,2]),
                                          ("Missing", [3,5]), (" ", [1,2]), ("A", [1,2]),
                                          ("Overlap", [2,3]), ("B", [3,4])], pages: pages)
        XCTAssertEqual(results.map(\.name), ["A", "B"])
        XCTAssertEqual(results.flatMap(\.pages), pages)
    }

    func testGroupingOnlyEligibleCurrentPagesAndFoldingInBothLayouts() throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.topicMode, prefs.sidebar, prefs.usesTabGroups)
        prefs.topicMode = .never
        prefs.usesTabGroups = true
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            (prefs.topicMode, prefs.sidebar, prefs.usesTabGroups) = saved
        }
        XCTAssertFalse(browser.showsTopicMenu)
        prefs.topicMode = .suggest
        let tabs = [Tab(), Tab(), Tab(shy: true), Tab(), Tab(), Tab(), Tab(bench: true), Tab()]
        for (index, tab) in tabs.enumerated() {
            tab.restore(url: URL(string: "https://example.org/\(index)")!, title: "Page \(index)")
        }
        tabs[3].pin = "Pin"
        let existing = TabGroup(id: UUID(), name: "Mine", collapsed: false)
        tabs[7].groupID = existing.id
        browser.tabGroups = [existing]
        browser.showRow(tabs, active: tabs[0].id, splits: [TabSplit(left: tabs[4].id, right: tabs[5].id)])
        let pages = browser.topicPages
        XCTAssertEqual(pages.map(\.id), [tabs[0].id, tabs[1].id])
        let match = TabTopic(name: "Reading", pages: pages)
        tabs[1].restore(url: URL(string: "https://another.example")!, title: "Changed")
        browser.collect([match])
        XCTAssertEqual(browser.tabGroups, [existing])
        browser.collect([TabTopic(name: "Reading", pages: browser.topicPages)])
        XCTAssertEqual(browser.tabGroups.map(\.name), ["Mine", "Reading"])
        let group = try XCTUnwrap(browser.tabGroups.last)
        browser.toggleTabGroup(group.id)
        for sidebar in [true, false] {
            prefs.sidebar = sidebar
            XCTAssertTrue(browser.showsTopicMenu)
            XCTAssertEqual(browser.visibleTabs(in: try XCTUnwrap(browser.tabGroups.last)).map(\.id), [tabs[0].id])
        }
        browser.removeTabGroup(group.id)
        XCTAssertEqual(browser.topicPages.count, 2)
        XCTAssertEqual(tabs[7].groupID, existing.id)
    }
}
