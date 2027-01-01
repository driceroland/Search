import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A tab carried down the column past a pair, which stands two lines tall:
/// the row stays under the hand and passes the pair at its middle. Hosted
/// as PinDragTests does, in a borderless window far off every screen.
@MainActor
final class RowCarryTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("row-carry-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.officecommun.search.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // MARK: - the places

    func testEvenPlacesMoveEachHalfStep() {
        let steps: [CGFloat] = [30, 30, 30, 30]
        XCTAssertEqual(Carried.leading(of: 2, in: steps), 60)
        XCTAssertEqual(Carried.slot(at: 30 + 14, carrying: 1, in: steps), 1)
        XCTAssertEqual(Carried.slot(at: 30 + 16, carrying: 1, in: steps), 2)
        XCTAssertEqual(Carried.slot(at: 30 - 16, carrying: 1, in: steps), 0)
        XCTAssertEqual(Carried.slot(at: 500, carrying: 1, in: steps), 3, "no further than the end")
        XCTAssertEqual(Carried.slot(at: -500, carrying: 1, in: steps), 0)
    }

    func testAPairIsPassedAtItsMiddle() {
        // one, a pair (two lines), four: four carried up.
        let steps: [CGFloat] = [30, 58, 30]
        XCTAssertEqual(Carried.slot(at: 88 - 28, carrying: 2, in: steps), 2, "not yet half the pair")
        XCTAssertEqual(Carried.slot(at: 88 - 30, carrying: 2, in: steps), 1)
        // Now above it: back down only past the same middle, so it can't
        // shuttle.
        XCTAssertEqual(Carried.slot(at: 88 - 30, carrying: 1, in: [30, 30, 58]), 1)
        XCTAssertEqual(Carried.slot(at: 88 - 28, carrying: 1, in: [30, 30, 58]), 2)
        // A pair carried down past one tab: the tab's half.
        XCTAssertEqual(Carried.slot(at: 30 + 16, carrying: 1, in: steps), 2)
    }

    // MARK: - the real gesture

    /// "four" carried up past the pair and let go just over "one": it
    /// lands between "one" and the pair. With one step for every row it
    /// counted the pair as one line, ran a line ahead of the hand, and
    /// landed above "one".
    func testRowCarriedPastAPairLandsWhereItWasLetGo() async throws {
        let browser = makeBrowser()
        let t = browser.tabs
        browser.pair(t[2], with: t[1], onLeft: false)
        browser.select(t[4])
        let window = makeWindow(browser)
        try await settle()
        // one 0–28, the pair 30–86, four 88–116, five 118–146.
        let grab: CGFloat = 102
        try await send(.leftMouseDown, at: point(y: grab, in: window), in: window)
        for y in stride(from: grab - 2, through: grab - 60, by: -2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await send(.leftMouseUp, at: point(y: grab - 60, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[3], t[1], t[2], t[4]].map(\.id))
        XCTAssertNotNil(browser.split(for: t[1]), "the pair stays a pair")
    }

    /// With no pin yet, a tab carried up over the window's buttons is the
    /// first one. Not while the space's pins are folded under its name:
    /// there is nowhere to see it land, and it stays a tab.
    func testTheFirstPinIsMadeAboveTheColumnButNotInAFoldedSpace() async throws {
        let prefs = Shared.prefs
        let previous = (prefs.usesSpaces, prefs.spaceHeading, prefs.collapseSpacePins)
        defer { (prefs.usesSpaces, prefs.spaceHeading, prefs.collapseSpacePins) = previous }
        for folded in [true, false] {
            let browser = makeBrowser()
            (prefs.usesSpaces, prefs.spaceHeading, prefs.collapseSpacePins) = (folded, folded, folded)
            if folded { browser.toggleSpaceCollapsed(browser.spaceID) }
            defer { if folded { browser.toggleSpaceCollapsed(browser.spaceID) } }
            let tab = browser.tabs[1]
            browser.select(tab)
            let window = makeWindow(browser)
            try await settle()
            let grab: CGFloat = 30 + 14 + (folded ? SpaceHeading.height : 0)
            try await send(.leftMouseDown, at: point(y: grab, in: window), in: window)
            for y in stride(from: grab - 4, through: -14, by: -4) {
                try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
            }
            try await send(.leftMouseUp, at: point(y: -14, in: window), in: window)
            try await settle()
            XCTAssertEqual(browser.squarePins.map(\.id), folded ? [] : [tab.id])
            if folded { XCTAssertEqual(browser.tabs.first?.id, tab.id, "carried, and still a tab") }
            if tab.pin != nil { browser.unpin(tab) }
            window.contentView = nil
        }
    }

    // MARK: - scrolled by the edges (EdgeScroll)

    func testTheEdgesScrollFasterTheCloserTheHand() {
        // A flipped column 300 tall: its top is its start.
        let frame = CGRect(x: 0, y: 0, width: 200, height: 300)
        func step(_ y: CGFloat, x: CGFloat = 100) -> CGFloat {
            EdgeScroll.pull(hand: CGPoint(x: x, y: y), in: frame, vertical: true, flipped: true)
        }
        XCTAssertEqual(step(150), 0, "the middle stays")
        XCTAssertLessThan(step(5), 0, "near the top: up")
        XCTAssertGreaterThan(step(295), 0, "near the bottom: down")
        XCTAssertGreaterThan(step(298), step(270), "faster nearer the edge")
        XCTAssertEqual(step(320), 1, "past the edge: fastest")
        XCTAssertEqual(step(295, x: 250), 0, "out to the side: still")
        // Not flipped: the top is the high edge.
        XCTAssertLessThan(EdgeScroll.pull(hand: CGPoint(x: 100, y: 295), in: frame, vertical: true, flipped: false), 0)
        // Across the top: the right end is its end.
        let run = CGRect(x: 0, y: 0, width: 600, height: 30)
        XCTAssertGreaterThan(EdgeScroll.pull(hand: CGPoint(x: 590, y: 15), in: run, vertical: false, flipped: false), 0)
        XCTAssertLessThan(EdgeScroll.pull(hand: CGPoint(x: 10, y: 15), in: run, vertical: false, flipped: false), 0)
    }

    /// The first of thirty tabs carried to the bottom of the column and held
    /// there: the column scrolls on to its end, and the tab lands last.
    func testATabHeldAtTheColumnsFootScrollsItAndLandsLast() async throws {
        let browser = makeBrowser()
        for index in 6...30 {
            browser.newTab()
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(index)")!, title: "\(index)")
        }
        browser.select(browser.tabs[0])
        let first = browser.tabs[0].id
        let window = makeWindow(browser)
        try await settle()
        let end = try await holdAtTheFoot(from: point(y: 14, in: window), in: window)
        try await send(.leftMouseUp, at: end, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.last?.id, first, "landed last")
    }

    /// In the Arc column the press leaves the page alone, so the tab carried
    /// is not the one in front, whose row is always drawn. Its own row has to
    /// be too: gone from a long list as it scrolled by, it took the drag
    /// with it, and the tab stayed first.
    func testAnArcTabThatIsNotInFrontIsCarriedDownALongList() async throws {
        let (browser, window) = try await longArcColumn()
        let first = browser.tabs[0].id, front = browser.activeID
        let end = try await holdAtTheFoot(from: point(y: 14, in: window), in: window)
        XCTAssertEqual(CarryGuard.count, 1, "still in the hand")
        XCTAssertEqual(browser.activeID, front, "the page never changes")
        try await send(.leftMouseUp, at: end, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.last?.id, first, "landed last")
        XCTAssertEqual(browser.activeID, front)
    }

    /// Out over the page nothing is shown among the rows. The row is still
    /// in the hand, however far the list has gone by since.
    func testAnArcTabCarriedDownALongListGoesOverThePageAndBack() async throws {
        let (browser, window) = try await longArcColumn()
        let first = browser.tabs[0].id
        let end = try await holdAtTheFoot(from: point(y: 14, in: window), in: window)
        for x in [browser.prefs.columnWidth + 30, end.x] {
            handAt(NSPoint(x: x, y: end.y), in: window)
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: end.y), in: window)
            // A row let go of takes its drag with it once it has faded.
            try await Task.sleep(for: .seconds(1))
            XCTAssertEqual(CarryGuard.count, 1, "still in the hand")
        }
        try await send(.leftMouseUp, at: end, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.last?.id, first, "landed last")
    }

    /// The same with a group in the space, where the hand's place is found
    /// another way (RowPlacement).
    func testAnArcTabIsCarriedDownALongListWithAGroup() async throws {
        try await carryDownALongListWithAGroup(member: false)
    }

    func testAnArcTabIsCarriedOutOfItsGroupDownALongList() async throws {
        try await carryDownALongListWithAGroup(member: true)
    }

    /// The first loose tab, or the group's first.
    private func carryDownALongListWithAGroup(member: Bool) async throws {
        let (browser, window) = try await longArcColumn(group: true)
        let held = try XCTUnwrap(browser.tabs(in: member ? browser.tabGroups[0].id : nil).first)
        let front = try XCTUnwrap(browser.tabs.last)
        // Its row is told of only while it is in front.
        browser.select(held)
        try await settle()
        let row = try XCTUnwrap(SideBar.liveRows[held.id])
        browser.select(front)
        try await settle()
        try await scrollToTheTop(window)
        let end = try await holdAtTheFoot(from: NSPoint(x: 70, y: window.frame.height - row.midY), in: window)
        XCTAssertEqual(CarryGuard.count, 1, "still in the hand")
        XCTAssertEqual(browser.activeID, front.id, "the page never changes")
        try await send(.leftMouseUp, at: end, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.last?.id, held.id, "landed last")
        XCTAssertNil(browser.group(of: held))
        XCTAssertEqual(browser.activeID, front.id)
    }

    /// A hundred and twenty tabs in the Arc column, the last in front; the
    /// first three in a group if asked for.
    private func longArcColumn(group: Bool = false) async throws -> (Browser, NSWindow) {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let hadArc = prefs.arcSidebar
        addTeardownBlock { @MainActor in
            prefs.arcSidebar = hadArc
        }
        prefs.arcSidebar = true
        for index in 6...120 {
            browser.newTab()
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(index)")!, title: "\(index)")
        }
        if group {
            prefs.usesTabGroups = true
            let tabs = browser.tabs
            let id = browser.addTabGroup(containing: tabs[0])
            for tab in tabs[1...2] { browser.move(tab, toGroup: id) }
            browser.editingGroupID = nil
        }
        browser.select(try XCTUnwrap(browser.tabs.last))
        let window = makeWindow(browser)
        browser.window = window
        try await settle()
        try await scrollToTheTop(window)
        return (browser, window)
    }

    /// A long list opens at the tab in front. To where the first ones are.
    private func scrollToTheTop(_ window: NSWindow) async throws {
        let scroll = try XCTUnwrap(window.contentView.flatMap(scrollView), "a long list scrolls")
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
    }

    /// Picked up at `start`, carried to the foot of the column and held there
    /// until it has scrolled all the way down. Where the hand is then.
    private func holdAtTheFoot(from start: NSPoint, in window: NSWindow) async throws -> NSPoint {
        let content = try XCTUnwrap(window.contentView)
        let scroll = try XCTUnwrap(scrollView(in: content), "the rows scroll")
        let frame = scroll.convert(scroll.bounds, to: nil)
        addTeardownBlock { @MainActor in
            EdgeScroll.testHand = nil
            TabDrag.testPointer = nil
        }
        handAt(start, in: window)
        try await send(.leftMouseDown, at: start, in: window)
        var hand = start
        while hand.y > frame.minY + 6 {
            hand.y = max(frame.minY + 6, hand.y - 8)
            handAt(hand, in: window)
            try await send(.leftMouseDragged, at: hand, in: window)
        }
        // Held until the column has gone all the way down.
        // The end asked for each time: a lazy column's height is a guess
        // until its rows are made.
        func atEnd() -> Bool {
            scroll.contentView.bounds.origin.y > (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height - 1
        }
        let deadline = Date().addingTimeInterval(15)
        while !atEnd(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(atEnd(), "scrolled to the end")
        // The place it would land follows the last step of the scroll: on a
        // busy Mac, let go at once it was still the one before.
        try await settle()
        return hand
    }

    /// Where the hand is, for what asks the pointer and not the event.
    private func handAt(_ point: NSPoint, in window: NSWindow) {
        EdgeScroll.testHand = (window, point)
        TabDrag.testPointer = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for sub in view.subviews { if let found = scrollView(in: sub) { return found } }
        return nil
    }

    /// The column mid-carry, with a red line where the hand is, for looking
    /// at by eye: only when ROW_CARRY_SHOTS names a folder. "five" is
    /// carried up past "four", the pair and "one", and back down.
    func testLooks() async throws {
        guard let folder = ProcessInfo.processInfo.environment["ROW_CARRY_SHOTS"] else { return }
        let browser = makeBrowser()
        let t = browser.tabs
        browser.pair(t[2], with: t[1], onLeft: false)
        browser.select(t[0])
        let window = makeWindow(browser)
        try await settle()
        // five's middle: 132.
        let path = Array(stride(from: CGFloat(132), through: 10, by: -2)) + Array(stride(from: CGFloat(12), through: 132, by: 2))
        try await send(.leftMouseDown, at: point(y: path[0], in: window), in: window)
        for (n, y) in path.enumerated() {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
            try await Task.sleep(for: .milliseconds(20))
            guard n % 3 == 0, let view = window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.systemRed.setFill()
            NSRect(x: 0, y: view.bounds.height - Metrics.strip - y - 0.5, width: 8, height: 1).fill()
            NSRect(x: view.bounds.width - 8, y: view.bounds.height - Metrics.strip - y - 0.5, width: 8, height: 1).fill()
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: String(format: "%@/%03d.png", folder, n)))
        }
        try await send(.leftMouseUp, at: point(y: path.last!, in: window), in: window)
        try await settle()
    }


    /// Carried down off the row across the top, the tab goes with the hand
    /// in a window of its own, and comes back to its row on the way back.
    /// ROW_CARRY_SHOTS: the last tab carried past the run's end, and the tab
    /// off the row, for looking at by eye.
    func testATabCarriedOffTheTopRowIsLifted() async throws {
        let browser = makeBrowser()
        browser.prefs.sidebar = false
        browser.select(browser.tabs[4])
        let shots = ProcessInfo.processInfo.environment["ROW_CARRY_SHOTS"]
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1100, height: Metrics.strip),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TabBar(browser: browser))
        window.orderFrontRegardless()
        windows.append(window)
        try await settle()
        let inside = NSPoint(x: window.frame.midX, y: window.frame.midY)
        TabDrag.testPointer = inside
        defer { TabDrag.testPointer = nil }
        let y = Metrics.strip / 2
        // The last of five, each about 150 wide after the lights.
        let grab: CGFloat = 800
        try await send(.leftMouseDown, at: NSPoint(x: grab, y: y), in: window)
        for x in stride(from: grab + 3, through: grab + 90, by: 3) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: window)
        }
        XCTAssertFalse(TabLift.shared.carrying, "still on the row")
        try shoot(window.contentView, shots, "past-the-end")
        try await send(.leftMouseDragged, at: NSPoint(x: grab + 90, y: -40), in: window)
        XCTAssertTrue(TabLift.shared.carrying, "off the row")
        XCTAssertTrue(floating, "on screen")
        let before = try XCTUnwrap(TabLift.shared.content?.window).frame.origin
        TabDrag.testPointer = NSPoint(x: inside.x + 30, y: inside.y - 20)
        try await send(.leftMouseDragged, at: NSPoint(x: grab + 92, y: -40), in: window)
        let after = try XCTUnwrap(TabLift.shared.content?.window).frame.origin
        XCTAssertEqual(after.x - before.x, 30, "with the pointer")
        XCTAssertEqual(after.y - before.y, -20, "with the pointer")
        TabDrag.testPointer = inside
        try await settle()
        try shoot(TabLift.shared.content, shots, "lifted")
        try await send(.leftMouseDragged, at: NSPoint(x: grab + 90, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "back on the row")
        try await send(.leftMouseDragged, at: NSPoint(x: grab + 90, y: -40), in: window)
        try await send(.leftMouseUp, at: NSPoint(x: grab + 90, y: -40), in: window)
        try await settle()
        XCTAssertFalse(TabLift.shared.carrying, "put down with the button")
        XCTAssertFalse(floating, "off the screen")
    }

    /// The row carried off can go while the button is down, and its drag
    /// never ends. Told only through that row, the floating tab stayed over
    /// every window after the button came up. (Checked after the release: a
    /// row leaves by its transition, and a hidden window draws no frames.)
    func testTheFloatingTabGoesWhenItsTabCloses() async throws {
        let browser = makeBrowser()
        let window = try await liftOffTheTopRow(browser)
        let held = try XCTUnwrap(browser.tabs.first { $0.id == TabLift.shared.shown })
        browser.closeTab(held)
        try await settle()
        try await send(.leftMouseUp, at: NSPoint(x: 400, y: -40), in: window)
        try await settle()
        XCTAssertFalse(floating, "gone with its tab")
    }

    func testTheFloatingTabGoesWhenItsRowBecomesAPairsRightHalf() async throws {
        let browser = makeBrowser()
        let window = try await liftOffTheTopRow(browser)
        let held = try XCTUnwrap(browser.tabs.first { $0.id == TabLift.shared.shown })
        let other = try XCTUnwrap(browser.tabs.first { $0.id != held.id })
        browser.pair(held, with: other, onLeft: false)
        try await settle()
        try await send(.leftMouseUp, at: NSPoint(x: 400, y: -40), in: window)
        try await settle()
        XCTAssertFalse(floating, "gone with its row")
    }

    /// A pair is one row, and either half can be picked up: the floating tab
    /// names the half a drop would take.
    func testTheFloatingTabNamesThePairsHalfUnderTheHand() async throws {
        let browser = makeBrowser()
        let t = browser.tabs
        browser.pair(t[2], with: t[1], onLeft: false)
        browser.select(t[4])
        let window = makeWindow(browser)
        browser.window = window
        try await settle()
        // The pair 30–86: its second half from 58.
        let y: CGFloat = 72
        TabDrag.testPointer = NSPoint(x: window.frame.minX + 70, y: window.frame.minY + point(y: y, in: window).y)
        defer { TabDrag.testPointer = nil }
        try await send(.leftMouseDown, at: point(y: y, in: window), in: window)
        for x in stride(from: CGFloat(73), through: browser.prefs.columnWidth + 30, by: 3) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: point(y: y, in: window).y), in: window)
        }
        XCTAssertEqual(TabLift.shared.shown, t[2].id)
        // Back in the column before letting go: let go out there, it would
        // leave for a window of its own.
        try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        try await send(.leftMouseUp, at: point(y: y, in: window), in: window)
        try await settle()
    }

    /// Out of the window's side, still level with the row: letting go there
    /// takes the tab away, so it has to show.
    func testLeavingTheWindowLevelWithTheRowLifts() async throws {
        let browser = makeBrowser()
        let window = try makeTopRow(browser)
        browser.window = window
        try await settle()
        let inside = NSPoint(x: window.frame.midX, y: window.frame.midY)
        TabDrag.testPointer = inside
        defer { TabDrag.testPointer = nil }
        let y = Metrics.strip / 2
        try await send(.leftMouseDown, at: NSPoint(x: 800, y: y), in: window)
        try await send(.leftMouseDragged, at: NSPoint(x: 808, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "still in the window")
        TabDrag.testPointer = NSPoint(x: window.frame.maxX + 100, y: inside.y)
        try await send(.leftMouseDragged, at: NSPoint(x: 816, y: y), in: window)
        XCTAssertTrue(TabLift.shared.carrying, "past its side")
        TabDrag.testPointer = inside
        try await send(.leftMouseUp, at: NSPoint(x: 816, y: y), in: window)
        try await settle()
    }

    /// Pulled down off the row across the top and let go over the window's
    /// own page: a window of its own, as in Chrome and Safari (#734). A
    /// window that fills the screen has no outside to let go in.
    func testATabPulledOffTheTopRowAndLetGoOverThePageGetsAWindow() async throws {
        let browser = makeBrowser()
        let before = Set(Browsers.all.map(ObjectIdentifier.init))
        addTeardownBlock { @MainActor in
            for other in Browsers.all where !before.contains(ObjectIdentifier(other)) {
                other.window?.close()
                other.closeAll()
            }
        }
        let count = browser.tabs.count
        let window = try await liftOffTheTopRow(browser)
        browser.window = window
        let carried = try XCTUnwrap(TabLift.shared.shown)
        // Let go over this window, not past its edge.
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        XCTAssertFalse(browser.isPastEdge(TabDrag.testPointer!))
        try await send(.leftMouseUp, at: NSPoint(x: 400, y: -40), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.count, count - 1, "gone from its row")
        XCTAssertFalse(browser.tabs.contains { $0.id == carried })
        let made = Browsers.all.filter { !before.contains(ObjectIdentifier($0)) }
        XCTAssertEqual(made.count, 1, "one new window")
        XCTAssertEqual(made.first?.tabs.map(\.id), [carried], "holding the tab")
    }

    /// Let go back on the row it came from: it stays, and nothing opens.
    func testATabLiftedAndPutBackOnTheRowStays() async throws {
        let browser = makeBrowser()
        let windowsBefore = Browsers.all.count
        let count = browser.tabs.count
        let window = try await liftOffTheTopRow(browser)
        browser.window = window
        try await send(.leftMouseDragged, at: NSPoint(x: 400, y: Metrics.strip / 2), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "back on the row")
        try await send(.leftMouseUp, at: NSPoint(x: 400, y: Metrics.strip / 2), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.count, count)
        XCTAssertEqual(Browsers.all.count, windowsBefore)
    }

    /// The new window is kept on the screen it lands on.
    func testANewWindowIsKeptInsideItsScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let low = Browser.keep(NSRect(x: 600, y: -500, width: 1180, height: 780), in: screen)
        XCTAssertEqual(low.origin, NSPoint(x: 260, y: 0))
        let inside = NSRect(x: 100, y: 50, width: 800, height: 600)
        XCTAssertEqual(Browser.keep(inside, in: screen), inside)
        let tall = Browser.keep(NSRect(x: -50, y: -300, width: 1000, height: 1200), in: screen)
        XCTAssertEqual(tall.minX, 0)
        XCTAssertEqual(tall.maxY, screen.maxY, "its top on the screen")
    }

    /// A pin can't leave its window (Browser.dragOut), so nothing says it could.
    func testAPinCarriedOffTheRowDoesNotLift() async throws {
        let browser = makeBrowser()
        let pinned = browser.tabs[0]
        browser.pin(pinned)
        // A pin is every window's: left in, the next test's rows start lower.
        defer { browser.unpin(pinned) }
        let window = try makeTopRow(browser)
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        defer { TabDrag.testPointer = nil }
        let x = Metrics.lights + (browser.prefs.usesSpaces ? SpaceDot.width + Metrics.tabGap : 0) + Metrics.pinWidth / 2
        try await send(.leftMouseDown, at: NSPoint(x: x, y: Metrics.strip / 2), in: window)
        for y in stride(from: Metrics.strip / 2 - 6, through: -40, by: -6) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: window)
        }
        XCTAssertEqual(CarryGuard.count, 1, "carried")
        XCTAssertFalse(TabLift.shared.carrying)
        try await send(.leftMouseUp, at: NSPoint(x: x, y: -40), in: window)
        try await settle()
    }

    /// Pulling the first pin inside a top-strip folder out to the left of the
    /// heading unfiles it while keeping it pinned and leaving sibling pins filed.
    func testFirstFolderPinPulledOutLeftUnfiles() async throws {
        try await assertFirstFolderPinPulledOutLeft { heading in
            heading.lowerBound - 12
        }
    }

    /// Releasing the first folder pin inside the heading's leading quarter
    /// also unfiles it.
    func testFirstFolderPinPulledToHeadingLeadingQuarterUnfiles() async throws {
        try await assertFirstFolderPinPulledOutLeft { heading in
            heading.lowerBound + (heading.upperBound - heading.lowerBound) * 0.125
        }
    }

    private func assertFirstFolderPinPulledOutLeft(dropX: (ClosedRange<CGFloat>) -> CGFloat) async throws {
        let browser = makeBrowser()
        let (travel, one, two, three) = try setupHorizontalPinFolder(browser)
        defer {
            PinFolders.set(browser.spaceID, [], from: nil)
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
        }
        let window = try makeTopRow(browser)
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        defer { TabDrag.testPointer = nil }

        let lines = try XCTUnwrap(browser.topPinLines)
        XCTAssertEqual(lines.map(\.id), [travel, one.id, two.id, three.id])
        XCTAssertEqual(one.pinFolder, travel)
        XCTAssertEqual(two.pinFolder, travel)
        XCTAssertNil(three.pinFolder)

        let runStart = browser.topRun.frame.minX
        XCTAssertGreaterThan(runStart, 0, "strip run laid out")
        let heading = try XCTUnwrap(itemSpan(for: travel, in: lines, runStart: runStart))
        let firstPin = try XCTUnwrap(itemSpan(for: one.id, in: lines, runStart: runStart))
        let grabX = (firstPin.lowerBound + firstPin.upperBound) / 2
        let releaseX = dropX(heading)
        let y = Metrics.strip / 2

        try await send(.leftMouseDown, at: NSPoint(x: grabX, y: y), in: window)
        for x in stride(from: grabX - 4, through: releaseX, by: -4) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: window)
        }
        try await send(.leftMouseDragged, at: NSPoint(x: releaseX, y: y), in: window)
        XCTAssertEqual(one.pinFolder, travel, "No filing while the pointer is moving")
        XCTAssertEqual(browser.topPinLines?.map(\.id), lines.map(\.id))
        try await send(.leftMouseUp, at: NSPoint(x: releaseX, y: y), in: window)
        try await settle()

        XCTAssertNotNil(one.pin, "stays pinned")
        XCTAssertNil(one.pinFolder, "first folder pin pulled out left unfiles")
        XCTAssertEqual(two.pinFolder, travel, "other pin stays in folder")
        XCTAssertNil(three.pinFolder, "unfiled pin stays unfiled")
        let after = try XCTUnwrap(browser.topPinLines)
        XCTAssertNil(PinFolderBand.pieces(after, horizontal: true)[one.id], "left the folder band")
        XCTAssertEqual(PinFolderBand.pieces(after, horizontal: true)[two.id]?.folder, travel)
    }

    private func setupHorizontalPinFolder(_ browser: Browser) throws -> (UUID, Search.Tab, Search.Tab, Search.Tab) {
        browser.prefs.listsPins = true
        browser.prefs.pinFolders = true
        browser.prefs.horizontalPinFolders = true
        browser.prefs.folderKeepsOpen = false
        let one = browser.tabs[0], two = browser.tabs[1], three = browser.tabs[2]
        for tab in [one, two, three] { browser.pin(tab, listed: true) }
        let travel = try XCTUnwrap(browser.newPinFolder(named: "Travel", holding: one, rename: false))
        browser.movePin(two, into: travel)
        browser.select(three)
        return (travel, one, two, three)
    }

    private func itemSpan(for id: UUID, in lines: [PinRowLine], runStart: CGFloat) -> ClosedRange<CGFloat>? {
        var x = runStart
        for line in lines {
            let width = line.stripWidth
            if line.id == id { return x...(x + width) }
            x += width + Metrics.tabGap
        }
        return nil
    }

    /// The rows are set in from the column's edges, and measured from there:
    /// the same few points past either edge lift the tab.
    func testTheColumnLiftsAtItsOwnEdges() async throws {
        let browser = makeBrowser()
        browser.select(browser.tabs[0])
        let window = makeWindow(browser)
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        defer { TabDrag.testPointer = nil }
        let width = browser.prefs.columnWidth
        let y = point(y: 14, in: window).y
        try await send(.leftMouseDown, at: NSPoint(x: 70, y: y), in: window)
        try await send(.leftMouseDragged, at: NSPoint(x: 60, y: y), in: window)
        try await send(.leftMouseDragged, at: NSPoint(x: -1, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "just past the left edge")
        try await send(.leftMouseDragged, at: NSPoint(x: -10, y: y), in: window)
        XCTAssertTrue(TabLift.shared.carrying, "well past the left edge")
        try await send(.leftMouseDragged, at: NSPoint(x: width + 1, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "just past the right edge")
        try await send(.leftMouseDragged, at: NSPoint(x: width + 10, y: y), in: window)
        XCTAssertTrue(TabLift.shared.carrying, "well past the right edge")
        try await send(.leftMouseDragged, at: NSPoint(x: 70, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "back in the column")
        try await send(.leftMouseUp, at: NSPoint(x: 70, y: y), in: window)
        try await settle()
    }

    /// Pulled out to the side of the column and let go over the window's own
    /// page: a window of its own, as from the row across the top (#734).
    func testARowPulledOutOfTheColumnAndLetGoOverThePageGetsAWindow() async throws {
        let browser = makeBrowser()
        let before = Set(Browsers.all.map(ObjectIdentifier.init))
        addTeardownBlock { @MainActor in
            for other in Browsers.all where !before.contains(ObjectIdentifier(other)) {
                other.window?.close()
                other.closeAll()
            }
        }
        let count = browser.tabs.count
        let (window, y) = try await liftOutOfTheColumn(browser)
        let carried = try XCTUnwrap(TabLift.shared.shown)
        XCTAssertFalse(browser.isPastEdge(TabDrag.testPointer!), "over this window")
        try await send(.leftMouseUp, at: NSPoint(x: browser.prefs.columnWidth + 60, y: y), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.count, count - 1, "gone from the column")
        XCTAssertFalse(browser.tabs.contains { $0.id == carried })
        let made = Browsers.all.filter { !before.contains(ObjectIdentifier($0)) }
        XCTAssertEqual(made.count, 1, "one new window")
        XCTAssertEqual(made.first?.tabs.map(\.id), [carried], "holding the tab")
    }

    /// Brought back into the column before letting go: it stays, and
    /// nothing opens.
    func testARowLiftedAndPutBackInTheColumnStays() async throws {
        let browser = makeBrowser()
        let windowsBefore = Browsers.all.count
        let count = browser.tabs.count
        let (window, y) = try await liftOutOfTheColumn(browser)
        try await send(.leftMouseDragged, at: NSPoint(x: 70, y: y), in: window)
        XCTAssertFalse(TabLift.shared.carrying, "back in the column")
        try await send(.leftMouseUp, at: NSPoint(x: 70, y: y), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.count, count)
        XCTAssertEqual(Browsers.all.count, windowsBefore)
    }

    /// A row of the column, carried out past its right edge and still held,
    /// with the hand over the window.
    private func liftOutOfTheColumn(_ browser: Browser) async throws -> (NSWindow, CGFloat) {
        browser.select(browser.tabs[0])
        let window = makeWindow(browser)
        browser.window = window
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        addTeardownBlock { @MainActor in TabDrag.testPointer = nil }
        let y = point(y: 14, in: window).y
        try await send(.leftMouseDown, at: NSPoint(x: 70, y: y), in: window)
        for x in stride(from: CGFloat(76), through: browser.prefs.columnWidth + 60, by: 6) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: window)
        }
        XCTAssertTrue(floating, "lifted")
        return (window, y)
    }

    private var floating: Bool { TabLift.shared.content?.window?.isVisible == true }

    private func makeTopRow(_ browser: Browser) throws -> NSWindow {
        browser.prefs.sidebar = false
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1100, height: Metrics.strip),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TabBar(browser: browser))
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    /// A tab of the row across the top, carried down off it and still held.
    private func liftOffTheTopRow(_ browser: Browser) async throws -> NSWindow {
        let window = try makeTopRow(browser)
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        addTeardownBlock { @MainActor in TabDrag.testPointer = nil }
        try await send(.leftMouseDown, at: NSPoint(x: 400, y: Metrics.strip / 2), in: window)
        for y in stride(from: Metrics.strip / 2 - 6, through: -40, by: -6) {
            try await send(.leftMouseDragged, at: NSPoint(x: 400, y: y), in: window)
        }
        XCTAssertTrue(floating, "lifted")
        return window
    }

    /// With Tabs Give on, a tab across the top has a press of its own under
    /// the drag. Holding on however far the hand went, it kept the mouse and
    /// the drag never began.
    func testATabCarriedAlongTheTopWhenTabsGive() async throws {
        let browser = makeBrowser()
        let wasGiving = browser.prefs.tabsGive
        defer { browser.prefs.tabsGive = wasGiving }
        browser.prefs.tabsGive = true
        browser.prefs.sidebar = false
        let order = browser.tabs.map(\.id)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1100, height: Metrics.strip),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TabBar(browser: browser))
        window.orderFrontRegardless()
        windows.append(window)
        try await settle()
        TabDrag.testPointer = NSPoint(x: window.frame.midX, y: window.frame.midY)
        defer { TabDrag.testPointer = nil }
        let y = Metrics.strip / 2
        let grab: CGFloat = 350
        try await send(.leftMouseDown, at: NSPoint(x: grab, y: y), in: window)
        for x in stride(from: grab + 3, through: grab + 240, by: 3) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: window)
        }
        XCTAssertEqual(CarryGuard.count, 1, "carried")
        try await send(.leftMouseUp, at: NSPoint(x: grab + 240, y: y), in: window)
        try await settle()
        XCTAssertNotEqual(browser.tabs.map(\.id), order, "moved")
    }

    private func shoot(_ view: NSView?, _ folder: String?, _ name: String) throws {
        guard let view, let folder, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    // MARK: - helpers

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs,
                        prefs.pinFolders, prefs.horizontalPinFolders, prefs.folderKeepsOpen)
        restorePreferences = {
            (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs,
             prefs.pinFolders, prefs.horizontalPinFolders, prefs.folderKeepsOpen) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.usesTabGroups = false
        browser.prefs.splitView = true
        browser.prefs.listsPins = false
        browser.prefs.roomyTabs = false
        for word in ["one", "two", "three", "four", "five"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }

    private func makeWindow(_ browser: Browser) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        return window
    }

    /// A point down the rows, from their top, in the window's terms.
    private func point(y: CGFloat, in window: NSWindow) -> NSPoint {
        NSPoint(x: 70, y: window.frame.height - Metrics.strip - y)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
    }
}
