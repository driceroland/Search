import AppKit
import XCTest
@testable import Search

/// Remove from Split View on a page between the others of a split of three
/// or four: the page goes after the last of them in the row, so the others
/// still stand side by side there, as a split is written (Browser.holds).
/// Left between them, the split looked right but was never written, and was
/// gone after a relaunch: in the session, and for a pinned split in
/// pins.json, so a new window and the next launch had the pins apart. The
/// tab's menu and the capsule over a page, ⌥-click and Put Away (⌘W on a
/// grouped page) all take it out so; the first or last page out leaves the
/// row as it was.
@MainActor
final class LeaveSplitTests: XCTestCase {
    private var browsers: [Browser] = []
    /// The tabs each test made, in order: one session serves every suite
    /// in the process, so a window may open with tabs left from another.
    private var made: [Tab] = []
    /// Rows read back from their files, closed again afterwards.
    private var read: [Tab] = []
    private var restorePreferences: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        // Pins are kept in pins.json for every window: put down, or the
        // next test's window would open with them.
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        read.forEach { $0.close() }
        restorePreferences?()
        browsers.removeAll()
        made.removeAll()
        read.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // MARK: - side by side

    /// The middle page of three: after the other two, which stay one split
    /// after a relaunch.
    func testTheMiddlePageOfThreeGoesAfterTheOthersWhichStayOneSplitAfterARelaunch() throws {
        let browser = makeBrowser("three")
        let t = made
        split(t[1], t[2], t[3], in: browser)

        remove(t[2], in: browser)
        XCTAssertEqual(order(browser.tabs), [0, 1, 3, 2, 4, 5], "the page out goes after the last of the others")
        let rest = try XCTUnwrap(browser.split(for: t[1]), "the other two still one split")
        XCTAssertEqual(rest.tabs, [t[1].id, t[3].id], "the first and the last, in their order")
        XCTAssertTrue(Browser.holds(rest, in: browser.tabs), "side by side in the row, as a split is written")
        XCTAssertNil(browser.split(for: t[2]), "the page out is a tab of its own")
        XCTAssertEqual(written(browser), [[1, 3]], "the session file has the split")

        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "after a relaunch, the same split")
        XCTAssertEqual(order(back.tabs), [0, 1, 3, 2, 4, 5], "and the row as it was left")
    }

    /// Of four, either page between the others: the other three stay one
    /// split after a relaunch.
    func testEitherInnerPageOfFourGoesAfterTheOthersWhichStayOneSplitAfterARelaunch() throws {
        for (inner, row) in [(2, [0, 1, 3, 4, 2, 5]), (3, [0, 1, 2, 4, 3, 5])] {
            let browser = makeBrowser("four\(inner)")
            let t = Array(made.suffix(6))
            split(t[1], t[2], t[3], t[4], in: browser)

            remove(t[inner], in: browser)
            let others = [1, 2, 3, 4].filter { $0 != inner }
            XCTAssertEqual(order(browser.tabs, of: t), row, "page \(inner) out goes after the last of the others")
            let rest = try XCTUnwrap(browser.split(for: t[1]), "page \(inner) out: the other three still one split")
            XCTAssertEqual(pages(rest, in: browser.tabs, of: t), others, "page \(inner) out: the others in their order")
            XCTAssertTrue(Browser.holds(rest, in: browser.tabs), "page \(inner) out: side by side in the row")

            let back = relaunch(browser)
            XCTAssertEqual(ours(back.splits, in: back.tabs, of: t), [others],
                           "page \(inner) out: after a relaunch, the same split of three")
            browser.closeAll()
        }
    }

    /// The first page or the last: the row stays as it was, and the others
    /// a split after a relaunch, as they always were.
    func testTheFirstOrLastPageOutLeavesTheRowAsItWas() throws {
        for (end, others) in [(1, [2, 3]), (3, [1, 2])] {
            let browser = makeBrowser("end\(end)")
            let t = Array(made.suffix(6))
            split(t[1], t[2], t[3], in: browser)

            remove(t[end], in: browser)
            XCTAssertEqual(order(browser.tabs, of: t), [0, 1, 2, 3, 4, 5], "page \(end) out: nothing moves in the row")
            XCTAssertEqual(pages(browser.split(for: t[2]), in: browser.tabs, of: t), others, "page \(end) out: the others one split")
            let back = relaunch(browser)
            XCTAssertEqual(ours(back.splits, in: back.tabs, of: t), [others], "page \(end) out: still so after a relaunch")
            browser.closeAll()
        }
    }

    /// The page with the keys keeps them, and the split remembers it.
    func testThePageWithTheKeysKeepsThem() throws {
        let browser = makeBrowser("keys")
        let t = made
        split(t[1], t[2], t[3], in: browser)
        browser.focusPane(t[3])

        remove(t[2], in: browser)
        XCTAssertEqual(browser.activeID, t[3].id, "the page in front stays in front")
        XCTAssertEqual(browser.activeSplit?.tabs, [t[1].id, t[3].id], "with the other page beside it")
        XCTAssertEqual(browser.split(for: t[1])?.focused, t[3].id, "the split's page with the keys as it was")
    }

    /// The page taken out is the one with the keys (the menu's Remove on
    /// the page in front): it stays in front, and goes right under the
    /// split in the column.
    func testTheMiddlePageWithTheKeysStaysInFrontRightUnderTheSplit() throws {
        let browser = makeBrowser("front")
        let t = made
        split(t[1], t[2], t[3], in: browser)
        browser.focusPane(t[2])
        XCTAssertEqual(browser.activeID, t[2].id, "the middle page has the keys")

        remove(t[2], in: browser)
        XCTAssertEqual(browser.activeID, t[2].id, "the page taken out keeps the keys")
        XCTAssertEqual(order(browser.displayedTabs), [0, 1, 2, 4, 5], "in the column it comes right under the split")
        XCTAssertEqual(order(browser.tabs), [0, 1, 3, 2, 4, 5], "after the last of the others in the row")
    }

    // MARK: - stacked

    /// One page beside two stacked: the top one of the two out leaves the
    /// other two a split after a relaunch.
    func testOneOfTwoStackedPagesOutLeavesTheOthersASplitAfterARelaunch() throws {
        let browser = makeBrowser("stacked")
        let t = made
        browser.pair(t[2], with: t[1], on: .right)
        browser.pair(t[3], with: t[2], on: .bottom)
        XCTAssertEqual(browser.split(for: t[1])?.lanes, [1, 2], "one page, two stacked beside it")

        remove(t[2], in: browser)
        XCTAssertEqual(order(browser.tabs), [0, 1, 3, 2, 4, 5], "the page out goes after the others")
        let rest = try XCTUnwrap(browser.split(for: t[1]), "the other two still one split")
        XCTAssertTrue(Browser.holds(rest, in: browser.tabs), "side by side in the row")
        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "after a relaunch, the same split")
    }

    /// Four in a square: the page under the first one out leaves three,
    /// one beside two stacked, a split after a relaunch.
    func testAPageOutOfFourInASquareLeavesTheOtherThreeASplitAfterARelaunch() throws {
        let browser = makeBrowser("square")
        let t = made
        browser.pair(t[2], with: t[1], on: .right)
        browser.pair(t[3], with: t[1], on: .bottom)
        browser.pair(t[4], with: t[2], on: .bottom)
        let square = try XCTUnwrap(browser.split(for: t[1]), "four pages")
        XCTAssertEqual(square.lanes, [2, 2], "in a square")
        XCTAssertEqual(pages(square, in: browser.tabs), [1, 3, 2, 4], "column by column")
        XCTAssertEqual(order(browser.tabs), [0, 1, 3, 2, 4, 5], "the row in the split's order")

        remove(t[3], in: browser)
        XCTAssertEqual(order(browser.tabs), [0, 1, 2, 4, 3, 5], "the page out goes after the others")
        let rest = try XCTUnwrap(browser.split(for: t[1]), "the other three still one split")
        XCTAssertEqual(rest.lanes, [1, 2], "one page beside two stacked")
        XCTAssertTrue(Browser.holds(rest, in: browser.tabs), "side by side in the row")
        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 2, 4]], "after a relaunch, the same split")
        XCTAssertEqual(back.splits.first { pages($0, in: back.tabs).count == $0.tabs.count }?.lanes, [1, 2], "laid out as it was")
    }

    // MARK: - pinned

    /// A split pinned whole, the space's own: the middle pin goes after the
    /// others among the pins, and pins.json keeps the other two one split,
    /// for a relaunch and for a window opened after.
    func testThePinnedMiddlePageGoesAfterTheOthersAndPinsJSONKeepsTheirSplit() throws {
        let browser = makeBrowser("pinned")
        let t = made
        split(t[1], t[2], t[3], in: browser)
        browser.pin(t[1])
        let pair = try XCTUnwrap(browser.pinnedPair(of: t[1]), "pinned whole")
        XCTAssertEqual(pair.tabs, [t[1].id, t[2].id, t[3].id], "one pinned split of three")
        browser.writeSession(now: true)

        remove(t[2], in: browser)
        XCTAssertNotNil(t[2].pin, "the page out is still a pin")
        XCTAssertEqual(order(browser.tabs.filter { $0.pin != nil }), [1, 3, 2], "after the other two among the pins")
        XCTAssertEqual(browser.pinnedPair(of: t[1])?.tabs, [t[1].id, t[3].id], "the other two still a pinned split")
        browser.writeSession(now: true)
        Disk.drain()
        let defs = Pins.defs(browser.spaceID)
        XCTAssertEqual(defs.map(\.id), [t[1].pinID, t[3].pinID, t[2].pinID], "pins.json has them in the row's order")
        XCTAssertEqual(defs.map(\.pair), [pair.id, pair.id, nil], "the first two one split, the third a pin alone")

        let back = relaunch(browser)
        XCTAssertEqual(order(back.tabs.filter { $0.pin != nil }), [1, 3, 2], "after a relaunch, the pins in that order")
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "and the other two one split")

        let other = Browser(record: WindowRecord())
        browsers.append(other)
        XCTAssertEqual(ours(other.splits, in: other.tabs), [[1, 3]], "a window opened after has the split too")
    }

    /// A pin alone after the pinned split keeps its place: the middle pin
    /// goes after the other two of its split, in front of the lone one.
    func testALonePinAfterAPinnedSplitStaysLastWhenTheMiddlePinGoesOut() throws {
        let browser = makeBrowser("lone")
        let t = made
        split(t[1], t[2], t[3], in: browser)
        browser.pin(t[1])
        browser.pin(t[4])
        XCTAssertEqual(order(browser.tabs.filter { $0.pin != nil }), [1, 2, 3, 4], "the split's pins, then the lone one")
        let pair = try XCTUnwrap(browser.pinnedPair(of: t[1]), "pinned whole")

        remove(t[2], in: browser)
        XCTAssertEqual(order(browser.tabs.filter { $0.pin != nil }), [1, 3, 2, 4], "the middle pin between the others and the lone one")
        XCTAssertEqual(browser.pinnedPair(of: t[1])?.tabs, [t[1].id, t[3].id], "the other two still a pinned split")
        browser.writeSession(now: true)
        Disk.drain()
        let defs = Pins.defs(browser.spaceID)
        XCTAssertEqual(defs.map(\.id), [t[1].pinID, t[3].pinID, t[2].pinID, t[4].pinID], "pins.json in the row's order")
        XCTAssertEqual(defs.map(\.pair), [pair.id, pair.id, nil, nil], "the other two one split, the others pins alone")
        let back = relaunch(browser)
        XCTAssertEqual(order(back.tabs.filter { $0.pin != nil }), [1, 3, 2, 4], "after a relaunch, the pins in that order")
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "and the other two one split")
    }

    // MARK: - in a group

    /// Put Away on the middle page of a grouped split: the page stays in
    /// the group, after the others, and they stay one split after a relaunch.
    func testPutAwayOnTheMiddlePageKeepsItInTheGroupAndTheOthersASplit() throws {
        let browser = makeBrowser("grouped")
        let t = made
        let group = grouped(t[1], t[2], t[3], in: browser)
        split(t[1], t[2], t[3], in: browser)
        XCTAssertEqual(order(browser.tabs), [1, 2, 3, 0, 4, 5], "the group's pages first")

        browser.putAway(t[2])
        XCTAssertEqual(t[2].groupID, group, "the page put away stays in the group")
        XCTAssertEqual(order(browser.tabs), [1, 3, 2, 0, 4, 5], "after the others, still among the group's pages")
        XCTAssertEqual(browser.split(for: t[1])?.tabs, [t[1].id, t[3].id], "the other two one split")
        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "after a relaunch, the same split")
        XCTAssertEqual(back.tabs.filter { $0.groupID == group }.compactMap(number), [1, 3, 2], "and all three in the group")
    }

    /// ⌘W on the middle page of a grouped split puts it away the same way.
    func testCloseTabOnAGroupedMiddlePagePutsItAwayAfterTheOthers() throws {
        let browser = makeBrowser("closing")
        let t = made
        let group = grouped(t[1], t[2], t[3], in: browser)
        split(t[1], t[2], t[3], in: browser)
        browser.focusPane(t[2])
        XCTAssertTrue(browser.canPutAway(t[2]), "a grouped page with a page of its own, which ⌘W puts away")

        browser.closeTab(t[2])
        XCTAssertTrue(browser.tabs.contains { $0 === t[2] }, "put away, not closed")
        XCTAssertEqual(t[2].groupID, group, "still in the group")
        XCTAssertEqual(order(browser.tabs), [1, 3, 2, 0, 4, 5], "after the others")
        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "the other two one split after a relaunch")
    }

    /// With Split View off the splits only wait, and the column shows
    /// every page as a row of its own: Put Away (⌘W) on one of them moves
    /// nothing else, as no split is on screen to keep together.
    func testPutAwayOnAGroupedMiddlePageWithSplitViewOffLeavesTheRowAsItWas() throws {
        let browser = makeBrowser("off")
        let t = made
        let group = grouped(t[1], t[2], t[3], in: browser)
        split(t[1], t[2], t[3], in: browser)
        browser.prefs.splitView = false
        XCTAssertEqual(order(browser.tabs), [1, 2, 3, 0, 4, 5], "the group's pages first")

        browser.putAway(t[2])
        XCTAssertTrue(browser.tabs.contains { $0 === t[2] }, "put away, not closed")
        XCTAssertEqual(t[2].groupID, group, "still in the group")
        XCTAssertEqual(order(browser.tabs), [1, 2, 3, 0, 4, 5], "the row as it was, nothing moved")
    }

    // MARK: - ⌥-click

    /// ⌥-click on the middle page on screen: out of the split, the page
    /// beside it in front, and the others one split after a relaunch.
    func testOptionClickOnTheMiddlePageTakesItOutAfterTheOthers() throws {
        let browser = makeBrowser("option")
        let t = made
        split(t[1], t[2], t[3], in: browser)
        browser.focusPane(t[2])

        browser.optionClick(t[2])
        XCTAssertNil(browser.split(for: t[2]), "out of the split")
        XCTAssertEqual(browser.activeID, t[3].id, "the page beside it in front")
        XCTAssertEqual(order(browser.tabs), [0, 1, 3, 2, 4, 5], "after the others")
        let back = relaunch(browser)
        XCTAssertEqual(ours(back.splits, in: back.tabs), [[1, 3]], "the other two one split after a relaunch")
    }

    // MARK: - helpers

    /// What the tab's menu and the capsule over a page call for Remove
    /// from Split View.
    private func remove(_ tab: Tab, in browser: Browser) {
        browser.leaveSplit(tab, inRow: true)
    }

    /// The tabs side by side, one split, in this order.
    private func split(_ pages: Tab..., in browser: Browser) {
        for (left, page) in zip(pages, pages.dropFirst()) { browser.pair(page, with: left, on: .right) }
    }

    /// The tabs in one new group, with groups on.
    private func grouped(_ pages: Tab..., in browser: Browser) -> UUID {
        browser.prefs.usesTabGroups = true
        let group = TabGroup(id: UUID(), name: "Work", collapsed: false)
        browser.tabGroups = [group]
        for page in pages { page.groupID = group.id }
        return group.id
    }

    /// The splits of this test's tabs the session file would have, as
    /// numbers of them.
    private func written(_ browser: Browser) -> [[Int]] {
        let shape = browser.session(browser.tabs, active: browser.activeID, splits: browser.splits)
        let numbers = shape.tabs.map { entry in made.firstIndex { $0.title == entry.title } }
        return shape.splits.compactMap { split in
            let pages = split.tabs.compactMap { numbers.indices.contains($0) ? numbers[$0] : nil }
            return pages.count == split.tabs.count ? pages : nil
        }
    }

    /// The row as the next launch reads it: written, then read back from
    /// its file (and pins.json), its tabs closed after the test.
    private func relaunch(_ browser: Browser) -> Parked {
        browser.writeSession(now: true)
        Disk.drain()
        let row = browser.loadRow(browser.spaceID)
        read += row.tabs
        return row
    }

    /// This test's tabs in `row`, in order, as places in `tabs` (`made`
    /// unless given), matched by title: a row read back has tabs of its own.
    private func order(_ row: [Tab], of tabs: [Tab]? = nil) -> [Int] {
        row.compactMap { number($0, of: tabs) }
    }

    /// The splits of this test's tabs alone, each as its pages' places in
    /// `tabs`: a row read back may have another test's too.
    private func ours(_ splits: [TabSplit], in row: [Tab], of tabs: [Tab]? = nil) -> [[Int]] {
        splits.filter { pages($0, in: row, of: tabs).count == $0.tabs.count }.map { pages($0, in: row, of: tabs) }
    }

    /// The pages of `split`, as places in `tabs`.
    private func pages(_ split: TabSplit?, in row: [Tab], of tabs: [Tab]? = nil) -> [Int] {
        split?.tabs.compactMap { id in row.first { $0.id == id }.flatMap { number($0, of: tabs) } } ?? []
    }

    private func number(_ tab: Tab) -> Int? { number(tab, of: nil) }

    private func number(_ tab: Tab, of tabs: [Tab]?) -> Int? {
        (tabs ?? made).firstIndex { $0.title == tab.title }
    }

    /// A window with six tabs of this test's own, titled `name` 0 to 5:
    /// Split View on, groups, spaces and the pins' rows off.
    private func makeBrowser(_ name: String) -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let prefs = browser.prefs
        if restorePreferences == nil {
            let saved = (prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins, prefs.usesSpaces,
                         prefs.closesGroupedTabs)
            restorePreferences = {
                (prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins, prefs.usesSpaces,
                 prefs.closesGroupedTabs) = saved
            }
        }
        prefs.usesTabGroups = false
        prefs.splitView = true
        prefs.listsPins = false
        prefs.sharesPins = false
        prefs.usesSpaces = false
        prefs.closesGroupedTabs = false
        for number in 0..<6 {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://\(name)-\(number).example/")!, title: "\(name) \(number)")
            if let last = browser.tabs.last { made.append(last) }
        }
        return browser
    }
}
