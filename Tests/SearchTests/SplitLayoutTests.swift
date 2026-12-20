import AppKit
import XCTest
@testable import Search

/// Split View laid out as Arc lays it out: pages stacked one above the
/// other as well as side by side, in any mix up to four — one on the left
/// and two stacked on its right, four in a square — from a tab let go on a
/// page's top, bottom, left or right. Kept in the file and in a pinned
/// split's pins, and a row of pages side by side written as it always was.
@MainActor
final class SplitLayoutTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let size = CGSize(width: 1000, height: 600)
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    // MARK: - the model

    func testBelowAPageOfTwoStacksItInItsColumn() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]])
        XCTAssertTrue(split.isRow)
        XCTAssertTrue(split.insert(ids[2], beside: ids[1], on: .bottom))
        XCTAssertEqual(split.axis, .horizontal, "still columns")
        XCTAssertEqual(split.lanes, [1, 2], "the right column holds two")
        XCTAssertEqual(split.tabs, [ids[0], ids[1], ids[2]], "read column by column, top first")
        XCTAssertEqual(split.sizes, [0.5, 0.5], "the columns keep their room")
        XCTAssertEqual(split.across, [1, 0.5, 0.5], "the two in it even")
        XCTAssertFalse(split.isFlat)
        // Above the left page: a square of four.
        XCTAssertTrue(split.insert(ids[3], beside: ids[0], on: .top))
        XCTAssertEqual(split.lanes, [2, 2])
        XCTAssertEqual(split.tabs, [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertTrue(split.isFull)
    }

    func testBesideAStackedPageTakesAColumnOfItsOwn() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]])
        split.insert(ids[2], beside: ids[1], on: .bottom)
        XCTAssertTrue(split.insert(ids[3], beside: ids[2], on: .right))
        XCTAssertEqual(split.lanes, [1, 2, 1], "a third column, after the stacked one")
        XCTAssertEqual(split.tabs, [ids[0], ids[1], ids[2], ids[3]])
        XCTAssertEqual(split.sizes, TabSplit.even(3), "the columns even")
    }

    func testTwoAboveEachOtherAreAColumnOfRows() {
        let ids = (0..<3).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]], axis: .vertical)
        XCTAssertEqual(split.lanes, [1, 1])
        XCTAssertTrue(split.isFlat)
        XCTAssertFalse(split.isRow, "stacked, not side by side")
        // Beside the bottom one: that row holds two.
        XCTAssertTrue(split.insert(ids[2], beside: ids[1], on: .right))
        XCTAssertEqual(split.axis, .vertical)
        XCTAssertEqual(split.lanes, [1, 2])
        XCTAssertEqual(split.tabs, [ids[0], ids[1], ids[2]])
    }

    func testOneLaneLeftIsTheSamePagesTheOtherWay() {
        let ids = (0..<3).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]])
        split.insert(ids[2], beside: ids[1], on: .bottom)
        XCTAssertTrue(split.remove(ids[0]), "two left")
        XCTAssertEqual(split.axis, .vertical, "one column of two is two rows")
        XCTAssertEqual(split.lanes, [1, 1])
        XCTAssertEqual(split.tabs, [ids[1], ids[2]])
        XCTAssertEqual(split.sizes.reduce(0, +), 1, accuracy: 0.0001)
    }

    func testRemovingFromAStackGivesItsRoomToTheOthersThere() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: ids, sizes: [0.6, 0.4], lanes: [1, 3], across: [1, 0.5, 0.3, 0.2])
        XCTAssertEqual(split.lanes, [1, 3])
        XCTAssertTrue(split.remove(ids[2]))
        XCTAssertEqual(split.lanes, [1, 2])
        XCTAssertEqual(split.sizes, [0.6, 0.4], "the columns as they were")
        XCTAssertEqual(split.across[1], 0.5 / 0.7, accuracy: 0.0001, "in proportion")
        XCTAssertEqual(split.across[2], 0.2 / 0.7, accuracy: 0.0001)
    }

    func testEvenAndReverse() {
        let ids = (0..<3).map { _ in UUID() }
        var split = TabSplit(tabs: ids, sizes: [0.7, 0.3], lanes: [1, 2], across: [1, 0.8, 0.2])
        split.makeEven()
        XCTAssertEqual(split.sizes, [0.5, 0.5])
        XCTAssertEqual(split.across, [1, 0.5, 0.5])
        split.reverse()
        XCTAssertEqual(split.lanes, [2, 1], "mirrored")
        XCTAssertEqual(split.tabs, ids.reversed())
    }

    func testALayoutThatDoesNotAddUpIsARow() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, lanes: [2, 2])
        XCTAssertEqual(split.lanes, [1, 1, 1], "a file's lanes that don't match its pages are let go of")
        XCTAssertTrue(split.isRow)
    }

    // MARK: - where the pages go

    func testARowOfPagesIsLaidOutAsItAlwaysWas() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, sizes: [0.5, 0.25, 0.25])
        let laid = split.geometry(in: size, gutter: 7, least: CGSize(width: 250, height: 160))
        XCTAssertEqual(laid.pages.map(\.minY), [0, 0, 0])
        XCTAssertEqual(laid.pages.map(\.height), [600, 600, 600])
        // Of 986 points, a half and two quarters: the quarters short of
        // 250 take it from the half, as the stage always did.
        XCTAssertEqual(laid.pages[0].width, 486, accuracy: 0.5)
        XCTAssertEqual(laid.pages[1].width, 250, accuracy: 0.5)
        XCTAssertEqual(laid.seams.count, 2)
        XCTAssertTrue(laid.seams.allSatisfy(\.upright), "upright dividers")
    }

    func testOneBesideTwoStacked() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, lanes: [1, 2])
        let laid = split.geometry(in: size, gutter: 10)
        XCTAssertEqual(laid.pages[0], CGRect(x: 0, y: 0, width: 495, height: 600), "the left page, the whole height")
        XCTAssertEqual(laid.pages[1], CGRect(x: 505, y: 0, width: 495, height: 295), "top right")
        XCTAssertEqual(laid.pages[2], CGRect(x: 505, y: 305, width: 495, height: 295), "bottom right")
        XCTAssertEqual(laid.seams.count, 2)
        XCTAssertEqual(
            laid.seams.first { !$0.upright }?.frame,
            CGRect(x: 505, y: 295, width: 495, height: 10),
            "a divider lying down between the two on the right, as wide as their column"
        )
        XCTAssertEqual(
            laid.seams.first { $0.upright }?.frame,
            CGRect(x: 495, y: 0, width: 10, height: 600),
            "and one upright the whole height"
        )
    }

    func testFourInASquare() {
        let ids = (0..<4).map { _ in UUID() }
        let split = TabSplit(tabs: ids, axis: .vertical, lanes: [2, 2])
        let laid = split.geometry(in: size, gutter: 0)
        XCTAssertEqual(laid.pages, [
            CGRect(x: 0, y: 0, width: 500, height: 300),
            CGRect(x: 500, y: 0, width: 500, height: 300),
            CGRect(x: 0, y: 300, width: 500, height: 300),
            CGRect(x: 500, y: 300, width: 500, height: 300),
        ])
        XCTAssertEqual(laid.seams.count, 3)
    }

    func testNoPageShorterThanItsLeastWhileThereIsRoom() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, lanes: [1, 2], across: [1, 0.9, 0.1])
        let laid = split.geometry(in: size, gutter: 0, least: CGSize(width: 250, height: 160))
        XCTAssertEqual(laid.pages[2].height, 160, accuracy: 0.5)
        XCTAssertEqual(laid.pages[1].height, 440, accuracy: 0.5)
        XCTAssertTrue(split.fits(in: size, gutter: 7, least: CGSize(width: 250, height: 160)))
        XCTAssertFalse(
            split.fits(in: CGSize(width: 1000, height: 300), gutter: 7, least: CGSize(width: 250, height: 160)),
            "two stacked need twice the least height"
        )
    }

    // MARK: - where a carried tab goes

    func testTheTopAndBottomOfAPageStackIt() {
        // In screen points: the top is the maximum y.
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(TabDrag.edge(at: CGPoint(x: 500, y: 790), in: frame), .top)
        XCTAssertEqual(TabDrag.edge(at: CGPoint(x: 500, y: 10), in: frame), .bottom)
        XCTAssertEqual(TabDrag.edge(at: CGPoint(x: 20, y: 400), in: frame), .left)
        XCTAssertEqual(TabDrag.edge(at: CGPoint(x: 980, y: 400), in: frame), .right)
        XCTAssertNil(TabDrag.edge(at: CGPoint(x: 500, y: 400), in: frame), "the middle splits nothing")
        XCTAssertEqual(
            TabDrag.edge(at: CGPoint(x: 10, y: 790), in: frame),
            .left,
            "in a corner, the side it is less far into for its width"
        )
        XCTAssertEqual(TabDrag.edge(at: CGPoint(x: 300, y: 795), in: frame), .top)
        XCTAssertNil(TabDrag.edge(at: CGPoint(x: 500, y: 790), in: frame, stacks: false), "too short to stack")
        XCTAssertEqual(
            TabDrag.edge(at: CGPoint(x: 500, y: 800 - 64 - 30), in: frame, shown: .top),
            .top,
            "the side shown keeps a little more"
        )
    }

    // MARK: - in a window

    func testATabLetGoUnderAPageStacksItThere() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let split = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(split.tabs, [t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(split.lanes, [1, 2])
            XCTAssertTrue(Browser.holds(split, in: browser.tabs), "together in the row, in the split's order")
            XCTAssertEqual(browser.activeID, t[3].id, "the page let go has the keys")
            // Above the left page: the row follows the split's order.
            browser.pair(t[4], with: t[1], on: .top)
            let four = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(four.tabs, [t[4], t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(four.lanes, [2, 2])
            XCTAssertTrue(Browser.holds(four, in: browser.tabs))
        }
    }

    func testATabLetGoUnderAPageAloneMakesTwoRows() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .bottom)
            let split = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(split.axis, .vertical)
            XCTAssertEqual(split.tabs, [t[1], t[2]].map(\.id), "the page let go below")
            browser.pair(t[3], with: t[1], on: .top)
            XCTAssertEqual(browser.split(for: t[1])?.tabs, [t[3], t[1], t[2]].map(\.id))
            XCTAssertEqual(browser.split(for: t[1])?.lanes, [1, 1, 1], "three rows")
        }
    }

    func testLeavingAStackedPageAndEvenOut() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let id = try XCTUnwrap(browser.split(for: t[1])?.id)
            browser.setSplitSizes(id, [0.7, 0.3], across: [1, 0.75, 0.25])
            XCTAssertEqual(browser.split(for: t[1])?.across, [1, 0.75, 0.25])
            browser.evenSplit()
            XCTAssertEqual(browser.split(for: t[1])?.sizes, [0.5, 0.5])
            XCTAssertEqual(browser.split(for: t[1])?.across, [1, 0.5, 0.5])
            browser.leaveSplit(t[1])
            let left = try XCTUnwrap(browser.split(for: t[2]))
            XCTAssertEqual(left.axis, .vertical, "the two that were stacked stay stacked")
            XCTAssertEqual(left.tabs, [t[2], t[3]].map(\.id))
        }
    }

    // MARK: - kept

    func testAStackedSplitIsWrittenWithItsLanes() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let shape = browser.session(browser.tabs, active: browser.activeID, splits: browser.splits)
            let saved = try XCTUnwrap(shape.splits.first)
            XCTAssertEqual(saved.lanes, [1, 2])
            XCTAssertEqual(saved.across, [1, 0.5, 0.5])
            let read = try JSONDecoder().decode(Session.Split.self, from: JSONEncoder().encode(saved))
            XCTAssertEqual(read.lanes, [1, 2])
            XCTAssertEqual(read.across, [1, 0.5, 0.5])
            let back = TabSplit(
                tabs: [t[1], t[2], t[3]].map(\.id),
                axis: read.axis,
                sizes: read.sizes,
                lanes: read.lanes,
                across: read.across
            )
            XCTAssertEqual(back.lanes, [1, 2])
        }
    }

    func testARowOfPagesIsWrittenAsItAlwaysWas() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            let shape = browser.session(browser.tabs, active: browser.activeID, splits: browser.splits)
            let json = String(decoding: try JSONEncoder().encode(try XCTUnwrap(shape.splits.first)), as: UTF8.self)
            XCTAssertFalse(json.contains("lanes"), json)
            XCTAssertFalse(json.contains("across"), json)
        }
    }

    func testAPinnedStackedSplitKeepsItsLayoutInThePins() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            browser.pin(t[1])
            XCTAssertNotNil(t[1].pin)
            XCTAssertNotNil(t[3].pin, "the whole split")
            let pair = try XCTUnwrap(browser.pinnedPair(of: t[1]))
            XCTAssertEqual(pair.lanes, [1, 2])
            browser.writeSession(now: true)
            let defs = Pins.defs(browser.spaceID).filter { $0.pair == pair.id }
            XCTAssertEqual(defs.count, 3)
            XCTAssertEqual(defs.compactMap(\.shape).count, 1, "on its first pin only")
            XCTAssertEqual(defs.first?.shape?.lanes, [1, 2])
            // As another window makes it from the pins.
            let made = browser.pinnedPairs(in: browser.tabs, space: browser.spaceID, besides: [])
            XCTAssertEqual(made.first?.lanes, [1, 2])
            XCTAssertEqual(made.first?.tabs, [t[1], t[2], t[3]].map(\.id))
        }
    }

    func testAPinnedSplitIsOneSquareWithEachPagesIcon() throws {
        try withBrowser { browser, t in
            let rows = browser.prefs.listsPins, column = browser.prefs.sidebar
            defer {
                browser.prefs.listsPins = rows
                browser.prefs.sidebar = column
            }
            browser.prefs.listsPins = false
            browser.prefs.sidebar = true
            browser.pin(t[0])
            browser.pair(t[2], with: t[1], on: .right)
            XCTAssertTrue(browser.pinDropped(t[1], listed: false, at: 1), "taken by the squares")
            XCTAssertNotNil(t[1].pin)
            XCTAssertNotNil(t[2].pin)
            XCTAssertNotNil(browser.split(for: t[1]), "still a split")
            XCTAssertEqual(
                browser.squarePins.map(\.id),
                [t[0].id, t[1].id],
                "one square for the split, at its first page"
            )
            XCTAssertEqual(browser.listedPins.map(\.id), [], "no row")
        }
    }

    // MARK: - onto the whole split

    func testOnTheSideOfAWholeSplitItTakesALaneThere() {
        var split = TabSplit(tabs: [a, b])
        XCTAssertTrue(split.insert(c, onWhole: .left))
        XCTAssertEqual(split.tabs, [c, a, b])
        XCTAssertTrue(split.isRow, "three side by side")
        XCTAssertEqual(split.sizes.map { ($0 * 100).rounded() }, [33, 33, 33])
    }

    func testUnderAWholeRowItGoesAcrossTheBottom() {
        var split = TabSplit(tabs: [a, b], sizes: [0.6, 0.4])
        XCTAssertTrue(split.insert(c, onWhole: .bottom))
        XCTAssertEqual(split.axis, .vertical)
        XCTAssertEqual(split.lanes, [2, 1], "the two side by side on top, the new one across the bottom")
        XCTAssertEqual(split.tabs, [a, b, c])
        XCTAssertEqual(split.across.prefix(2).map { ($0 * 10).rounded() }, [6, 4], "keeping their shares")
    }

    func testAboveAWholeColumnItGoesAcrossTheTop() {
        var split = TabSplit(tabs: [a, b], axis: .vertical)
        XCTAssertTrue(split.insert(c, onWhole: .left))
        XCTAssertEqual(split.axis, .horizontal)
        XCTAssertEqual(split.lanes, [1, 2], "on the left, the two stacked on its right")
        XCTAssertEqual(split.tabs, [c, a, b])
    }

    func testAStackedSplitTakesOnlyTheEdgesAlongItsLanes() {
        // One on the left, two stacked on its right.
        let split = TabSplit(tabs: [a, b, c], lanes: [1, 2])
        XCTAssertTrue(split.takesWhole(.left) && split.takesWhole(.right))
        XCTAssertFalse(split.takesWhole(.top) || split.takesWhole(.bottom), "that would need a third level")
        let full = TabSplit(tabs: [a, b, c, d])
        XCTAssertTrue(TabSplit.Edge.allCases.allSatisfy { !full.takesWhole($0) }, "four is the most")
    }

    func testATabLetGoOnAPageOfASplitGoesOnTheWholeSplitsEdge() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            XCTAssertTrue(browser.dropsOnWholeSplit(t[3], onto: t[2]))
            XCTAssertFalse(browser.dropsOnWholeSplit(t[1], onto: t[2]), "within its own split, beside the page")
            // Let go on the bottom of the right page: across the bottom of both.
            browser.pair(t[3], with: t[2], on: .bottom, whole: true)
            let split = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(split.tabs, [t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(split.axis, .vertical)
            XCTAssertEqual(split.lanes, [2, 1])
        }
    }

    // MARK: - a whole split carried

    func testTwoSplitsSideBySideMakeOneRow() throws {
        let both = try XCTUnwrap(TabSplit.combine(TabSplit(tabs: [a, b]), TabSplit(tabs: [c, d]), on: .right))
        XCTAssertEqual(both.tabs, [a, b, c, d])
        XCTAssertTrue(both.isRow)
    }

    func testASplitUnderAPageKeepsItsPagesSideBySide() throws {
        let both = try XCTUnwrap(TabSplit.combine(TabSplit(tabs: [a]), TabSplit(tabs: [b, c]), on: .bottom))
        XCTAssertEqual(both.axis, .vertical)
        XCTAssertEqual(both.lanes, [1, 2], "the page across the top, the two side by side under it")
        XCTAssertEqual(both.tabs, [a, b, c])
        XCTAssertNil(TabSplit.combine(TabSplit(tabs: [a, b, c]), TabSplit(tabs: [b, d]), on: .left), "a page in both")
        XCTAssertNil(TabSplit.combine(TabSplit(tabs: [a, b, c]), TabSplit(tabs: [d, UUID()]), on: .left), "five")
        XCTAssertNil(
            TabSplit.combine(TabSplit(tabs: [a, b, c], lanes: [1, 2]), TabSplit(tabs: [d]), on: .top),
            "three deep"
        )
    }

    func testASplitCarriedOntoAPageBringsAllItsPages() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            XCTAssertEqual(browser.groupDropSides(t[2], onto: t[3]), Set(TabSplit.Edge.allCases))
            browser.dropGroup(t[2], onto: t[3], on: .left)
            let split = try XCTUnwrap(browser.split(for: t[3]))
            XCTAssertEqual(
                split.tabs,
                [t[1], t[2], t[3]].map(\.id),
                "both carried, on the page's left, none left behind"
            )
            XCTAssertTrue(split.isRow)
            XCTAssertEqual(browser.splits.count, 1, "one split, not two")
            XCTAssertTrue(browser.visibleTabIDs.isSuperset(of: [t[1], t[2], t[3]].map(\.id)), "all three on screen")
        }
    }

    func testASplitWithSettingsInItIsPinnedWhole() throws {
        try withBrowser { browser, t in
            let settings = browser.show(InternalPage(.settings))
            browser.pair(settings, with: t[1], on: .left)
            XCTAssertNotNil(browser.pinnableSplit(t[1]), "Settings goes with it")
            XCTAssertTrue(browser.pinDropped(t[1], listed: false, at: 0))
            XCTAssertNotNil(settings.pin)
            XCTAssertNotNil(t[1].pin)
            XCTAssertEqual(settings.home, InternalPage(.settings).url)
            XCTAssertEqual(browser.pinnedPair(of: t[1])?.tabs, [settings.id, t[1].id], "still together")
        }
    }

    // MARK: - helpers

    override func tearDown() async throws {
        // Pins are kept for the space in every window (Pins.swift): put
        // down, or the next test's window would start with them.
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.closeAll()
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testAPairMadeFromTwoTabsUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            let before = browser.tabs.map(\.id)
            let active = browser.activeID
            browser.pair(t[1], with: t[0], on: .right)
            XCTAssertEqual(browser.splits.count, 1)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertTrue(browser.splits.isEmpty, "the split goes")
            XCTAssertEqual(browser.tabs.map(\.id), before, "both tabs stay, in their places")
            XCTAssertEqual(browser.activeID, active, "and so does the tab in front")
            XCTAssertFalse(browser.canUndoMove)
        }
    }

    func testAPairMadeFromPickedTabsUndoesAsOneStep() {
        withBrowser { browser, t in
            let before = browser.tabs.map(\.id)
            browser.select(t[0])
            browser.extendTabSelection(to: t[1], modifiers: .command)
            browser.pairPickedTabs()
            XCTAssertEqual(browser.splits.count, 1)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertTrue(browser.splits.isEmpty)
            XCTAssertEqual(browser.tabs.map(\.id), before)
        }
    }

    func testAddingAPageToASplitUndoesOnlyThatPage() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let pair = browser.splits
            browser.pair(t[2], with: t[1], on: .bottom)
            XCTAssertEqual(browser.splits.first?.tabs.count, 3)

            browser.undoMove()
            XCTAssertEqual(browser.splits, pair, "the pair is back, not the page after it")
        }
    }

    func testResizingASplitUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let id = browser.splits[0].id
            let before = browser.splits[0].sizes
            browser.setSplitSizes(id, [0.7, 0.3])
            XCTAssertEqual(browser.splits[0].sizes[0], 0.7, accuracy: 0.0001)
            XCTAssertEqual(browser.splits[0].sizes[1], 0.3, accuracy: 0.0001)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertEqual(browser.splits[0].sizes, before, "the sizes it had before")
            XCTAssertEqual(browser.splits.count, 1, "the split stays")
        }
    }

    func testEveningASplitUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let id = browser.splits[0].id
            browser.setSplitSizes(id, [0.7, 0.3])
            browser.evenSplit()
            XCTAssertEqual(browser.splits[0].sizes[0], 0.5, accuracy: 0.0001)

            browser.undoMove()
            XCTAssertEqual(browser.splits[0].sizes[0], 0.7, accuracy: 0.0001, "back to the sizes before Even Out")
            XCTAssertEqual(browser.splits[0].sizes[1], 0.3, accuracy: 0.0001)
        }
    }

    private var browsers: [Browser] = []

    private func withBrowser(_ body: (Browser, [Tab]) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView)
        defer {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            prefs.usesTabGroups = saved.0
            prefs.splitView = saved.1
        }
        prefs.usesTabGroups = false
        prefs.splitView = true
        // Pins another run left in this world would come first in the row.
        for tab in browser.tabs where tab.pin != nil {
            browser.unpin(tab)
        }
        browser.writeSession(now: true)
        for tab in browser.tabs.dropFirst() {
            browser.close(tab)
        }
        for number in 1...5 {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "http://127.0.0.1:9/\(number)")!, title: "Tab \(number)")
        }
        try body(browser, browser.tabs)
    }
}
