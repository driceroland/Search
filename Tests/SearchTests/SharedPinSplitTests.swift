import AppKit
import XCTest
@testable import Search

/// A pinned Split View kept in every space (#2663): Keep in Every Space on
/// any page of it shares the whole split, never half, and every space shows
/// it as one split with the same id, its pages in order and its sizes, a
/// divider moved in one moving in the others. Only in This Space takes it
/// back whole, Separate Split Tabs and Unpin act in every space, and a row
/// read from its file builds it from pins.json, so a space switch writes
/// nothing new there, three or four pages at their sizes to the last bit.
/// Another window and the same tab across spaces show it whole, each space
/// with its own page in front. A space's own pinned split is as it always was.
@MainActor
final class SharedPinSplitTests: XCTestCase {
    private var browsers: [Browser] = []
    /// The tabs each test made, in order: one session serves every suite
    /// in the process, so a window may open with tabs left from another.
    private var made: [Tab] = []
    /// The spaces each test added, forgotten again afterwards, pins and all.
    private var added: [UUID] = []
    private var restorePreferences: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        // Pins every space shows are kept for the profile in every window
        // (Pins.swift): put down, or the next test's window would hold them.
        for browser in browsers {
            if let first = browser.spaces.first(where: { !added.contains($0.id) }) { browser.switchSpace(to: first.id) }
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            if !Pins.shared(browser.profileID).isEmpty { Pins.setShared([], from: browser) }
            for space in added {
                browser.parked.removeValue(forKey: space)?.tabs.forEach { $0.close() }
                Pins.forget(space)
                Spaces.known[space] = nil
            }
            browser.spaces.removeAll { added.contains($0.id) }
            browser.closeAll()
        }
        restorePreferences?()
        browsers.removeAll()
        made.removeAll()
        added.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // MARK: - kept in every space, whole

    /// Keep in Every Space on a page of a pinned split: both pages go, in
    /// their order, its sizes on the first, and it stays the split here.
    func testKeepInEverySpaceOnOnePageSharesTheWholeSplit() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[0])

        XCTAssertTrue(tabs[0].everywhere && tabs[1].everywhere, "both pages are kept in every space")
        let shared = Pins.shared(browser.profileID)
        XCTAssertEqual(shared.map(\.id), [tabs[0].pinID, tabs[1].pinID], "both pins, in the split's order")
        XCTAssertEqual(Set(shared.map(\.pair)), [pair.id], "both name the split")
        XCTAssertEqual(shared.first?.shape?.sizes, [0.75, 0.25], "its sizes go with it, side by side as it is")
        XCTAssertNil(shared.last?.shape, "on its first pin only")
        XCTAssertFalse(Pins.defs(browser.spaceID).contains { $0.pair == pair.id }, "none left among the space's own")
        let here = try XCTUnwrap(browser.pinnedPair(of: tabs[0]), "still a split here")
        XCTAssertEqual(here.id, pair.id, "the same split")
        XCTAssertEqual(here.sizes, [0.75, 0.25], "its sizes as they were, not made even")
    }

    /// The bench, and any page of the split: the second page shares it whole too.
    func testKeepInEverySpaceOnTheOtherPageNeverSharesHalf() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[1])

        XCTAssertTrue(tabs[0].everywhere && tabs[1].everywhere, "the page not asked for goes too")
        XCTAssertEqual(Pins.shared(browser.profileID).map(\.id), [tabs[0].pinID, tabs[1].pinID], "both pins, in order")
        XCTAssertEqual(browser.pinnedPair(of: tabs[1])?.id, pair.id, "still one split")
    }

    /// Another space shows it as the same split, a space in memory and one
    /// read afresh alike, each with tabs of its own.
    func testAnotherSpaceBuildsTheSplitWithItsIDOrderAndSizes() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(tabs[0])

        // A space already in memory takes it as it changes.
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        let theirs = try XCTUnwrap(sharedSplit(row.splits, in: row.tabs), "the parked space shows the split")
        XCTAssertEqual(theirs.id, pair.id, "the same split")
        XCTAssertEqual(theirs.tabs.compactMap { id in row.tabs.first { $0.id == id }?.pinID }, [tabs[0].pinID, tabs[1].pinID],
                       "its pages in their order")
        XCTAssertEqual(theirs.sizes, [0.75, 0.25], "with its sizes")

        // A space read afresh makes it from pins.json.
        let fresh = addSpace("Fresh", to: browser)
        browser.switchSpace(to: fresh.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "a space gone to for the first time shows it")
        XCTAssertEqual(there.id, pair.id, "the same split there too")
        XCTAssertEqual(there.sizes, [0.75, 0.25], "with its sizes")
        XCTAssertEqual(browser.tabs.filter { $0.pin != nil }.map(\.pinID), [tabs[0].pinID, tabs[1].pinID], "one square's two pins")
        XCTAssertFalse(there.tabs.contains(tabs[0].id), "each space its own tab for each page")
    }

    /// A split with pages stacked reaches the other spaces stacked, its
    /// sizes both ways with it.
    func testAStackedSplitReachesAnotherSpaceStacked() throws {
        let browser = makeBrowser()
        let t = made
        browser.pair(t[1], with: t[0], on: .right)
        browser.pair(t[2], with: t[1], on: .bottom)
        browser.pin(t[0])
        let pair = try XCTUnwrap(browser.pinnedPair(of: t[0]), "pinned whole")
        browser.setSplitSizes(pair.id, [0.625, 0.375], across: [1, 0.75, 0.25])
        browser.writeSession(now: true)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(t[2])

        XCTAssertEqual(Pins.shared(browser.profileID).map(\.id), [t[0], t[1], t[2]].map(\.pinID), "all three pages")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        let theirs = try XCTUnwrap(sharedSplit(row.splits, in: row.tabs), "the parked space shows the split")
        XCTAssertEqual(theirs.lanes, [1, 2], "one page on the left, two stacked on its right")
        XCTAssertEqual(theirs.sizes, [0.625, 0.375], "its lanes' sizes")
        XCTAssertEqual(theirs.across, [1, 0.75, 0.25], "and the stacked pages' sizes")
        XCTAssertEqual(browser.pinnedPair(of: t[0])?.across, [1, 0.75, 0.25], "and here as it was")
    }

    // MARK: - taken back, apart, resized

    /// Only in This Space on either page takes the whole split back, first
    /// among the space's own pins, and the other spaces let it go.
    func testOnlyInThisSpaceTakesTheWholeSplitBackInOrder() throws {
        let browser = makeBrowser()
        let tabs = made
        browser.pin(tabs[2])
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(tabs[0])
        browser.keepHere(tabs[1])

        XCTAssertFalse(tabs[0].everywhere || tabs[1].everywhere, "both pages are this space's again")
        XCTAssertTrue(Pins.shared(browser.profileID).isEmpty, "none left in every space")
        XCTAssertEqual(Pins.defs(browser.spaceID).map(\.id), [tabs[0], tabs[1], tabs[2]].map(\.pinID),
                       "first among the space's own, in the split's order")
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.id, pair.id, "still the split here")
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, [0.75, 0.25], "at its sizes")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        XCTAssertFalse(row.tabs.contains { $0.pin != nil }, "the other space lets go of both pages")
        XCTAssertTrue(row.splits.isEmpty, "and of the split")

        // The space's own again: written as an own pinned split always was.
        browser.writeSession(now: true)
        XCTAssertNil(Pins.defs(browser.spaceID).first?.shape, "a split side by side keeps no shape among a space's own")
    }

    /// Separate Split Tabs in one space: apart in every space, and a visit
    /// to another space doesn't put it back together.
    func testSeparateInOneSpaceSeparatesItInEverySpace() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        _ = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(tabs[0])
        XCTAssertNotNil(browser.parked[parked.id].flatMap { sharedSplit($0.splits, in: $0.tabs) }, "shown there first")

        browser.detachSplit(tabs[0])
        browser.writeSession(now: true)
        XCTAssertTrue(Pins.shared(browser.profileID).allSatisfy { $0.pair == nil }, "no split among the pins")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        XCTAssertEqual(row.tabs.filter { $0.pin != nil }.count, 2, "both pages still pins there")
        XCTAssertTrue(row.splits.isEmpty, "and apart there too")

        // A visit to the other space doesn't bring it back.
        browser.switchSpace(to: parked.id)
        XCTAssertTrue(browser.splits.isEmpty, "apart in the other space")
        browser.switchSpace(to: first)
        XCTAssertNil(browser.split(for: tabs[0]), "still apart here")
        XCTAssertTrue(tabs[0].everywhere && tabs[1].everywhere, "both pages still in every space")
        XCTAssertTrue(Pins.shared(browser.profileID).allSatisfy { $0.pair == nil }, "still no split among the pins")
    }

    /// A divider moved in one space moves in the others, either way round.
    func testADividerMovedInOneSpaceMovesInTheOthers() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(tabs[0])

        browser.setSplitSizes(pair.id, [0.375, 0.625])
        browser.writeSession(now: true)
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        XCTAssertEqual(sharedSplit(row.splits, in: row.tabs)?.sizes, [0.375, 0.625], "the other space follows")

        // And the other way round.
        browser.switchSpace(to: parked.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "the split in the other space")
        browser.setSplitSizes(there.id, [0.25, 0.75])
        browser.writeSession(now: true)
        browser.switchSpace(to: first)
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, [0.25, 0.75], "moved there, moved here")
    }

    /// The pins changed in another window: a split every space shows that
    /// didn't change is the one it was, in its place among the row's, so ⌘Z
    /// still takes back the last resize.
    func testAnUnchangedSplitStaysAsItWasWhenThePinsChangeElsewhere() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[0])
        browser.pair(tabs[3], with: tabs[2], onLeft: false)
        browser.setSplitSizes(pair.id, [0.625, 0.375])
        browser.writeSession(now: true)
        XCTAssertTrue(browser.canUndoMove, "a resize ⌘Z takes back")

        let before = browser.splits
        browser.sharedPinsChanged()
        XCTAssertEqual(browser.splits, before, "the same splits, in the same order")
        XCTAssertTrue(browser.canUndoMove, "⌘Z still takes the resize back")
    }

    /// Unpin on either page: both out of every space, still a split here.
    func testUnpinTakesItOutOfEverySpaceAndLeavesTheSplitHere() throws {
        let browser = makeBrowser()
        let tabs = made
        _ = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(tabs[0])

        browser.unpin(tabs[1])
        XCTAssertNil(tabs[0].pin, "the page asked for comes out")
        XCTAssertNil(tabs[1].pin, "and so does the other")
        XCTAssertEqual(browser.split(for: tabs[0])?.tabs, [tabs[0].id, tabs[1].id], "still a Split View among the tabs here")
        XCTAssertTrue(Pins.shared(browser.profileID).isEmpty, "out of every space")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        XCTAssertFalse(row.tabs.contains { $0.pin != nil }, "the other space closes its pages")
        XCTAssertTrue(row.splits.isEmpty, "and lets go of the split")
    }

    /// Only in This Space on another pin a moment after a divider moved
    /// (#2663): the session is written first, as Keep in Every Space writes
    /// it, so the split made again from the pins has the new sizes, not
    /// those it had before the drag.
    func testOnlyInThisSpaceOnAnotherPinJustAfterAResizeKeepsTheResize() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[0])
        browser.pin(tabs[2])
        browser.shareEverywhere(tabs[2])

        browser.setSplitSizes(pair.id, [0.375, 0.625])
        browser.keepHere(tabs[2])
        XCTAssertFalse(tabs[2].everywhere, "the other pin is this space's alone")
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, [0.375, 0.625], "the split keeps the sizes just set")
        XCTAssertEqual(Pins.shared(browser.profileID).first?.shape?.sizes, [0.375, 0.625], "and pins.json has them")
    }

    /// The same a moment after Separate Split Tabs: the pages stay apart.
    func testOnlyInThisSpaceOnAnotherPinJustAfterSeparateKeepsThePagesApart() throws {
        let browser = makeBrowser()
        let tabs = made
        _ = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[0])
        browser.pin(tabs[2])
        browser.shareEverywhere(tabs[2])

        browser.detachSplit(tabs[0])
        browser.keepHere(tabs[2])
        XCTAssertFalse(tabs[2].everywhere, "the other pin is this space's alone")
        XCTAssertNil(browser.split(for: tabs[0]), "the pages stay apart")
        XCTAssertTrue(Pins.shared(browser.profileID).allSatisfy { $0.pair == nil }, "and pins.json has no split")
    }

    /// Remove from Split View on the first page of a split of three kept in
    /// every space: the other two stay one split in every space, and the
    /// page taken out a pin every space shows (#2663).
    func testRemoveFromSplitViewOnTheFirstPageLeavesTheOtherTwoASplitInEverySpace() throws {
        let browser = makeBrowser()
        let t = made
        browser.pair(t[1], with: t[0], on: .right)
        browser.pair(t[2], with: t[1], on: .right)
        browser.pin(t[0])
        let pair = try XCTUnwrap(browser.pinnedPair(of: t[0]), "pinned whole")
        XCTAssertEqual(pair.tabs, [t[0].id, t[1].id, t[2].id], "one split of three, side by side")
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(t[0])

        browser.leaveSplit(t[0])
        browser.writeSession(now: true)
        XCTAssertNil(browser.split(for: t[0]), "the first page out of the split")
        XCTAssertEqual(browser.pinnedPair(of: t[1])?.tabs, [t[1].id, t[2].id], "the other two one split here")
        XCTAssertTrue(t.prefix(3).allSatisfy(\.everywhere), "all three still in every space")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        let theirs = try XCTUnwrap(sharedSplit(row.splits, in: row.tabs), "the parked space still shows a split")
        XCTAssertEqual(theirs.id, pair.id, "the same split")
        XCTAssertEqual(theirs.tabs.compactMap { id in row.tabs.first { $0.id == id }?.pinID }, [t[1].pinID, t[2].pinID],
                       "of the other two, in their order")
        XCTAssertEqual(row.tabs.filter { $0.pin != nil }.count, 3, "the page taken out still a pin there")

        let fresh = addSpace("Fresh", to: browser)
        browser.switchSpace(to: fresh.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "a space read afresh shows the split too")
        XCTAssertEqual(there.tabs.compactMap { id in browser.tabs.first { $0.id == id }?.pinID }, [t[1].pinID, t[2].pinID],
                       "the same two pages")
    }

    /// The same on the middle page: it goes after the other two among the
    /// pins, so they stand side by side as pins.json has them, and stay
    /// one split in every space and here after a relaunch. Left between
    /// them, every space took the split apart.
    func testRemoveFromSplitViewOnTheMiddlePageLeavesTheOtherTwoASplitInEverySpace() throws {
        let browser = makeBrowser()
        let t = made
        browser.pair(t[1], with: t[0], on: .right)
        browser.pair(t[2], with: t[1], on: .right)
        browser.pin(t[0])
        let pair = try XCTUnwrap(browser.pinnedPair(of: t[0]), "pinned whole")
        XCTAssertEqual(pair.tabs, [t[0].id, t[1].id, t[2].id], "one split of three, side by side")
        let parked = addSpace("Parked", to: browser, loaded: true)
        browser.shareEverywhere(t[0])

        browser.leaveSplit(t[1], inRow: true)
        browser.writeSession(now: true)
        XCTAssertNil(browser.split(for: t[1]), "the middle page out of the split")
        XCTAssertEqual(browser.pinnedPair(of: t[0])?.tabs, [t[0].id, t[2].id], "the other two one split here")
        XCTAssertEqual(browser.tabs.filter(\.everywhere).map(\.id), [t[0].id, t[2].id, t[1].id],
                       "the page out after the other two among the pins")
        let shared = Pins.shared(browser.profileID)
        XCTAssertEqual(shared.map(\.id), [t[0].pinID, t[2].pinID, t[1].pinID], "pins.json in that order")
        XCTAssertEqual(shared.map(\.pair), [pair.id, pair.id, nil], "the other two one split there")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        let theirs = try XCTUnwrap(sharedSplit(row.splits, in: row.tabs), "the parked space still shows a split")
        XCTAssertEqual(theirs.id, pair.id, "the same split")
        XCTAssertEqual(theirs.tabs.compactMap { id in row.tabs.first { $0.id == id }?.pinID }, [t[0].pinID, t[2].pinID],
                       "of the other two, in their order")

        let first = browser.spaceID
        let fresh = addSpace("Fresh", to: browser)
        browser.switchSpace(to: fresh.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "a space read afresh shows the split too")
        XCTAssertEqual(there.tabs.compactMap { id in browser.tabs.first { $0.id == id }?.pinID }, [t[0].pinID, t[2].pinID],
                       "the same two pages")
        browser.switchSpace(to: first)
        Disk.drain()

        let again = browser.loadRow(first)
        defer { again.tabs.forEach { $0.close() } }
        let read = try XCTUnwrap(sharedSplit(again.splits, in: again.tabs), "read back from its file, as after a relaunch, still the split")
        XCTAssertEqual(read.tabs.compactMap { id in again.tabs.first { $0.id == id }?.pinID }, [t[0].pinID, t[2].pinID],
                       "of the same two pages")
    }

    // MARK: - from its files

    /// A row read from its file has the pins' split, and going to a space
    /// read so and back leaves pins.json as it was.
    func testReadFromItsFilesItIsThePinsSplitAndASpaceSwitchWritesNothingNew() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        browser.shareEverywhere(tabs[0])
        browser.writeSession(now: true)
        Disk.drain()

        let again = browser.loadRow(first)
        let read = try XCTUnwrap(sharedSplit(again.splits, in: again.tabs), "the row read back has the split")
        XCTAssertEqual(read.id, pair.id, "the pins' split, not one made anew from the session")
        XCTAssertEqual(read.sizes, [0.75, 0.25], "at the pins' sizes")
        again.tabs.forEach { $0.close() }

        // Another space, written, then read back from its file as after a
        // relaunch: going there and back leaves pins.json as it was.
        let other = addSpace("Other", to: browser)
        browser.switchSpace(to: other.id)
        browser.switchSpace(to: first)
        Disk.drain()
        browser.parked.removeValue(forKey: other.id)?.tabs.forEach { $0.close() }
        let before = Pins.shared(browser.profileID)
        var heard = 0
        let listening = NotificationCenter.default.addObserver(forName: Pins.changed, object: nil, queue: nil) { note in
            let shared = note.userInfo?["shared"] as? Bool == true
            MainActor.assumeIsolated { if shared { heard += 1 } }
        }
        defer { NotificationCenter.default.removeObserver(listening) }
        browser.switchSpace(to: other.id)
        XCTAssertEqual(sharedSplit(browser.splits, in: browser.tabs)?.id, pair.id, "read from its file, the pins' split")
        browser.switchSpace(to: first)
        XCTAssertEqual(Pins.shared(browser.profileID), before, "the pins as they were")
        XCTAssertEqual(heard, 0, "no change to them told to the other windows")
    }

    // MARK: - three and four pages

    /// Three pages at shares a second TabSplit.clamp moves by a hair
    /// (#2663): made again from pins.json, the split takes the shares
    /// written there as they are, so a change to the pins elsewhere leaves
    /// it as it was and a space switch writes nothing.
    func testThreePagesAtUnevenSizesSettleAndASpaceSwitchWritesNothingNew() throws {
        try settles(pages: 3, at: [0.18, 0.69, 0.13])
    }

    /// The same for four pages.
    func testFourPagesAtUnevenSizesSettleAndASpaceSwitchWritesNothingNew() throws {
        try settles(pages: 4, at: [0.1, 0.25, 0.3, 0.35])
    }

    // MARK: - the same tab, another window, the page in front

    /// With Use the same tab across spaces on, the split's pages go from
    /// space to space as the same tabs, and each space shows them as the
    /// one split, at the sizes a divider moved in any of them left (#2663).
    func testWithTheSameTabAcrossSpacesTheSplitComesAlongWhole() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        browser.prefs.pinsSameTab = true
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let other = addSpace("Other", to: browser)
        browser.shareEverywhere(tabs[0])

        browser.switchSpace(to: other.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "the other space shows the split")
        XCTAssertEqual(there.id, pair.id, "the same split")
        XCTAssertEqual(there.tabs, [tabs[0].id, tabs[1].id], "its pages the same tabs, come along")
        XCTAssertEqual(there.sizes, [0.75, 0.25], "with its sizes")

        browser.setSplitSizes(there.id, [0.375, 0.625])
        browser.writeSession(now: true)
        browser.switchSpace(to: first)
        let here = try XCTUnwrap(browser.pinnedPair(of: tabs[0]), "back here, still the split")
        XCTAssertEqual(here.id, pair.id, "the same split")
        XCTAssertEqual(here.tabs, [tabs[0].id, tabs[1].id], "the same tabs back")
        XCTAssertEqual(here.sizes, [0.375, 0.625], "at the sizes set there")
    }

    /// Another window, open before the split is kept in every space, shows
    /// it after as the one split with tabs of its own, and follows a divider
    /// moved in this one, as this one follows it (#2663).
    func testAnotherWindowShowsTheSplitAndFollowsAResize() throws {
        let browser = makeBrowser()
        let tabs = made
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let other = Browser(record: WindowRecord())
        browsers.append(other)
        browser.shareEverywhere(tabs[0])

        let theirs = try XCTUnwrap(sharedSplit(other.splits, in: other.tabs), "the other window shows the split")
        XCTAssertEqual(theirs.id, pair.id, "the same split")
        XCTAssertFalse(theirs.tabs.contains(tabs[0].id) || theirs.tabs.contains(tabs[1].id), "with tabs of its own")
        XCTAssertEqual(theirs.tabs.compactMap { id in other.tabs.first { $0.id == id }?.pinID }, [tabs[0].pinID, tabs[1].pinID],
                       "its pages in their order")
        XCTAssertEqual(theirs.sizes, [0.75, 0.25], "with its sizes")

        browser.setSplitSizes(pair.id, [0.375, 0.625])
        browser.writeSession(now: true)
        XCTAssertEqual(sharedSplit(other.splits, in: other.tabs)?.sizes, [0.375, 0.625], "the other window follows")

        other.setSplitSizes(theirs.id, [0.25, 0.75])
        other.writeSession(now: true)
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, [0.25, 0.75], "and this one follows the other")
    }

    /// Each space keeps the page of the split it last had in front: made
    /// again from the pins, the split takes only its pages, their order and
    /// its sizes from them (#2663).
    func testEachSpaceKeepsItsOwnPageInFront() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser)
        browser.shareEverywhere(tabs[0])
        browser.select(tabs[0])
        browser.select(tabs[2])
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.focused, tabs[0].id, "here, the first page last in front")

        browser.switchSpace(to: parked.id)
        let there = try XCTUnwrap(sharedSplit(browser.splits, in: browser.tabs), "the other space shows the split")
        let second = try XCTUnwrap(browser.tabs.first { $0.id == there.tabs[1] }, "its second page there")
        browser.select(second)
        browser.newTab()
        XCTAssertEqual(sharedSplit(browser.splits, in: browser.tabs)?.focused, second.id, "there, the second page last in front")
        browser.switchSpace(to: first)

        // A divider moved here: every space makes the split again from the pins.
        browser.setSplitSizes(pair.id, [0.375, 0.625])
        browser.writeSession(now: true)
        browser.sharedPinsChanged()
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.focused, tabs[0].id, "here, still the first page")
        let row = try XCTUnwrap(browser.parked[parked.id], "the parked space's row")
        let theirs = try XCTUnwrap(sharedSplit(row.splits, in: row.tabs), "still the split there")
        XCTAssertEqual(theirs.sizes, [0.375, 0.625], "made again there, at the new sizes")
        XCTAssertEqual(theirs.focused, second.id, "there, still the second page")
    }

    // MARK: - a space's own

    /// A split of the space's own pins: no shape in pins.json side by side,
    /// never in another space, its sizes from the session as before.
    func testASpacesOwnPinnedSplitIsAsItAlwaysWas() throws {
        let browser = makeBrowser()
        let tabs = made
        let first = browser.spaceID
        let pair = try pinnedSplit(tabs[0], tabs[1], in: browser)
        let parked = addSpace("Parked", to: browser, loaded: true)

        let defs = Pins.defs(first)
        XCTAssertEqual(Set(defs.map(\.pair)), [pair.id], "both pins name the split")
        XCTAssertTrue(defs.allSatisfy { $0.shape == nil }, "side by side: no shape in pins.json, as before")
        XCTAssertTrue(Pins.shared(browser.profileID).isEmpty, "none in every space")
        XCTAssertFalse(browser.parked[parked.id]?.tabs.contains { $0.pin != nil } ?? true, "the other space never shows it")

        browser.switchSpace(to: parked.id)
        browser.switchSpace(to: first)
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.id, pair.id, "the same split after a trip away")
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, [0.75, 0.25], "at its sizes")
        browser.writeSession(now: true)
        Disk.drain()
        let again = browser.loadRow(first)
        let read = again.splits.first { split in split.tabs.allSatisfy { id in again.tabs.first { $0.id == id }?.pin != nil } }
        XCTAssertEqual(read?.sizes, [0.75, 0.25], "read back, its sizes from the session")
        again.tabs.forEach { $0.close() }
    }

    // MARK: - helpers

    /// `one` and `two` paired and pinned whole, sized 0.75 and 0.25 and written.
    private func pinnedSplit(_ one: Tab, _ two: Tab, in browser: Browser) throws -> TabSplit {
        browser.pair(two, with: one, onLeft: false)
        browser.pin(one)
        let pair = try XCTUnwrap(browser.pinnedPair(of: one), "pinned whole")
        browser.setSplitSizes(pair.id, [0.75, 0.25])
        browser.writeSession(now: true)
        return try XCTUnwrap(browser.pinnedPair(of: one), "still the split, sized")
    }

    /// The first `pages` tabs one split side by side, pinned, kept in every
    /// space and sized `sizes`: a change to the pins in another window, or
    /// two trips to a space read from its file and back, leave its sizes
    /// exactly as they were and pins.json unwritten, and ⌘Z still takes
    /// back a resize.
    private func settles(pages: Int, at sizes: [Double]) throws {
        let browser = makeBrowser()
        let tabs = Array(made.prefix(pages))
        let first = browser.spaceID
        for (left, page) in zip(tabs, tabs.dropFirst()) { browser.pair(page, with: left, on: .right) }
        browser.pin(tabs[0])
        let pair = try XCTUnwrap(browser.pinnedPair(of: tabs[0]), "pinned whole")
        XCTAssertEqual(pair.tabs, tabs.map(\.id), "one split of \(pages), side by side")
        browser.shareEverywhere(tabs[0])
        browser.setSplitSizes(pair.id, sizes)
        browser.writeSession(now: true)
        let sized = try XCTUnwrap(browser.pinnedPair(of: tabs[0])?.sizes, "still the split")
        XCTAssertEqual(Pins.shared(browser.profileID).first?.shape?.sizes, sized, "pins.json has the sizes the split has")
        XCTAssertTrue(browser.canUndoMove, "⌘Z takes the resize back")

        // The pins changed in another window: made again, the same split.
        let before = browser.splits
        browser.sharedPinsChanged()
        XCTAssertEqual(browser.splits, before, "the same split, its sizes to the last bit")
        XCTAssertTrue(browser.canUndoMove, "⌘Z still takes the resize back")

        // Two trips to a space read from its file, and back.
        let other = addSpace("Other", to: browser)
        let pins = Pins.shared(browser.profileID)
        var heard = 0
        let listening = NotificationCenter.default.addObserver(forName: Pins.changed, object: nil, queue: nil) { note in
            let shared = note.userInfo?["shared"] as? Bool == true
            MainActor.assumeIsolated { if shared { heard += 1 } }
        }
        defer { NotificationCenter.default.removeObserver(listening) }
        for _ in 0..<2 {
            browser.switchSpace(to: other.id)
            XCTAssertEqual(sharedSplit(browser.splits, in: browser.tabs)?.sizes, sized, "the other space has the same sizes")
            browser.switchSpace(to: first)
        }
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, sized, "here, the sizes as they were")
        XCTAssertEqual(Pins.shared(browser.profileID), pins, "the pins as they were")
        XCTAssertEqual(heard, 0, "pins.json not written again, nothing told to the other windows")

        // Another resize, the pins changed elsewhere, then ⌘Z.
        browser.setSplitSizes(pair.id, sizes.reversed())
        browser.writeSession(now: true)
        browser.sharedPinsChanged()
        XCTAssertTrue(browser.canUndoMove, "⌘Z takes the new resize back")
        browser.undoMove()
        XCTAssertEqual(browser.pinnedPair(of: tabs[0])?.sizes, sized, "back at the sizes before")
        XCTAssertEqual(Pins.shared(browser.profileID).first?.shape?.sizes, sized, "and so in pins.json")
    }

    /// The split in `splits` made of pins every space shows.
    private func sharedSplit(_ splits: [TabSplit], in row: [Tab]) -> TabSplit? {
        splits.first { split in
            split.tabs.allSatisfy { id in row.first { $0.id == id }.map { $0.pin != nil && $0.everywhere } == true }
        }
    }

    /// One more space for the window, signed in with its first; `loaded`:
    /// its row read into memory, as for a space already gone to.
    private func addSpace(_ name: String, to browser: Browser, loaded: Bool = false) -> Space {
        let space = Space(id: UUID(), name: name, colour: 1, sharesSignIns: true)
        Spaces.known[space.id] = space
        browser.spaces.append(space)
        added.append(space.id)
        if loaded { browser.parked[space.id] = browser.loadRow(space.id) }
        return space
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        // Not closeAll() first: a window closed that way writes nothing,
        // pins.json included.
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let prefs = browser.prefs
        let saved = (prefs.usesSpaces, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins, prefs.pinsSameTab)
        restorePreferences = {
            (prefs.usesSpaces, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins, prefs.pinsSameTab) = saved
        }
        prefs.usesSpaces = true
        prefs.usesTabGroups = false
        prefs.splitView = true
        prefs.listsPins = false
        prefs.sharesPins = true
        prefs.pinsSameTab = false
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://\(word).example/")!, title: word)
            if let last = browser.tabs.last { made.append(last) }
        }
        return browser
    }
}
