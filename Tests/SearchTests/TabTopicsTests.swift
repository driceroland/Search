import AppKit
import XCTest
@testable import Search

@MainActor
final class TabTopicsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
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
