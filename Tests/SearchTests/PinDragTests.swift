import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A tab dragged onto the pins, and a pin dragged out among the tabs, with
/// the column's own gestures: the column is hosted in a borderless window
/// far off every screen (as SidebarPressTests does), never activated, and
/// the mouse events go to that window alone.
@MainActor
final class PinDragTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// This run's world is its own (by pid): gone with it.
    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("pin-drag-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.officecommun.search.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        // Pins are kept for the space in every window (Pins.swift): put
        // down, or the next test's window would hold them too.
        for browser in browsers {
            browser.cancelTabEdit()
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // MARK: - the pure parts

    func testZones() {
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: 10), width: 212, gridBottom: 34, listed: nil), .squares)
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: 38), width: 212, gridBottom: 34, listed: nil), .squares, "the upper half of the margin is the grid's")
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: 41), width: 212, gridBottom: 34, listed: nil), .loose)
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: -20), width: 212, gridBottom: nil, listed: nil), .squares, "no pins: above the rows makes the first")
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: 5), width: 212, gridBottom: nil, listed: nil), .loose)
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 50, y: 60), width: 212, gridBottom: 34,
                                    listed: CGRect(x: 0, y: 44, width: 212, height: 58)), .listed)
        XCTAssertEqual(PinDrop.zone(CGPoint(x: 400, y: 10), width: 212, gridBottom: 34, listed: nil), .none, "over the page: not the column")
    }

    func testRowSlots() {
        let rows: [CGFloat] = [28, 28, 28]
        XCTAssertEqual(PinDrop.rowSlot(y: 5, heights: rows, gap: 2, ghost: nil), 0)
        XCTAssertEqual(PinDrop.rowSlot(y: 20, heights: rows, gap: 2, ghost: nil), 1)
        XCTAssertEqual(PinDrop.rowSlot(y: 200, heights: rows, gap: 2, ghost: nil), 3)
        // A line open at 1: anywhere on it keeps it, and the rows after it
        // are where they now are.
        XCTAssertEqual(PinDrop.rowSlot(y: 31, heights: rows, gap: 2, ghost: (1, 28)), 1)
        XCTAssertEqual(PinDrop.rowSlot(y: 57, heights: rows, gap: 2, ghost: (1, 28)), 1)
        XCTAssertEqual(PinDrop.rowSlot(y: 70, heights: rows, gap: 2, ghost: (1, 28)), 1, "upper half of the row now under it")
        XCTAssertEqual(PinDrop.rowSlot(y: 80, heights: rows, gap: 2, ghost: (1, 28)), 2)
    }

    func testLooseInsertionAndSlotAreInverses() {
        // Of five loose rows, the second carried: a slot above it stands
        // as it is, a slot past a row down stands past that row — the
        // end slot (among the other four) stands after the last row.
        XCTAssertEqual(PinDrop.looseInsertion(slot: 0, carrying: 1), 0)
        XCTAssertEqual(PinDrop.looseInsertion(slot: 2, carrying: 1), 3, "past one row down: after it, not before it")
        XCTAssertEqual(PinDrop.looseInsertion(slot: 4, carrying: 1), 5, "the end: after the last row, where it lands")
        XCTAssertEqual(PinDrop.looseSlot(insertion: 0, carrying: 1), 0)
        XCTAssertEqual(PinDrop.looseSlot(insertion: 3, carrying: 1), 2)
        XCTAssertEqual(PinDrop.looseSlot(insertion: 5, carrying: 1), 4)
        XCTAssertEqual(PinDrop.looseInsertion(slot: 1, carrying: 1), 1, "its own place: the ghost stands there")
        XCTAssertEqual(PinDrop.looseSlot(insertion: 1, carrying: 1), 1)
        for carrying in 0..<5 {
            for slot in 0..<5 where slot != carrying {
                XCTAssertEqual(PinDrop.looseSlot(insertion: PinDrop.looseInsertion(slot: slot, carrying: carrying),
                                                  carrying: carrying), slot)
            }
        }
    }

    func testLooseInsertionLineKeepsOriginalRowHeights() {
        // A two-line split and different heights on either side.
        let steps: [CGFloat] = [30, 60, 30, 42]
        let gap: CGFloat = 2
        let expected: [[CGFloat?]] = [
            [nil, 89, 119, 160],
            [-1, nil, 119, 160],
            [-1, 29, nil, 160],
            [-1, 29, 89, nil],
        ]
        for source in steps.indices {
            for slot in steps.indices {
                let insertion = PinDrop.looseInsertion(slot: slot, carrying: source)
                XCTAssertEqual(PinDrop.looseLine(insertion: insertion, carrying: source, steps: steps, gap: gap),
                               expected[source][slot], "source \(source), slot \(slot)")
            }
        }
        // Out of a group it has no row here, so every place is a new one.
        XCTAssertEqual((0...4).map { PinDrop.looseLine(insertion: $0, carrying: nil, steps: steps, gap: gap) },
                       [-1, 29, 89, 119, 160])
        XCTAssertNil(PinDrop.looseLine(insertion: -1, carrying: 0, steps: steps, gap: gap))
        XCTAssertNil(PinDrop.looseLine(insertion: 5, carrying: 0, steps: steps, gap: gap))
        XCTAssertNil(PinDrop.looseLine(insertion: 0, carrying: 4, steps: steps, gap: gap))
    }

    func testGridSlots() {
        let cells = (0..<3).map { CGRect(x: CGFloat($0) * 70, y: 0, width: 66, height: 34) }
        XCTAssertEqual(PinDrop.gridSlot(CGPoint(x: 10, y: 17), cells: cells), 0)
        XCTAssertEqual(PinDrop.gridSlot(CGPoint(x: 100, y: 17), cells: cells), 1)
        XCTAssertEqual(PinDrop.gridSlot(CGPoint(x: 300, y: 60), cells: cells), 2)
    }

    func testPinSlotKeepsSharedPinsAhead() {
        let browser = makeBrowser(count: 4)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        t[0].everywhere = true
        browser.prefs.usesSpaces = true
        browser.prefs.sharesPins = true
        XCTAssertEqual(browser.pinSlot(t[2], listed: false, proposed: 0), 1, "after the one every space shows")
        XCTAssertEqual(browser.pinSlot(t[2], listed: false, proposed: 9), 2)
        browser.prefs.sharesPins = false
        XCTAssertEqual(browser.pinSlot(t[2], listed: false, proposed: 0), 0)
    }

    // MARK: - the model, as the drop calls it

    func testDroppedOnThePinsPinsInPlaceAndKeepsThePage() {
        let browser = makeBrowser(count: 5)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        let page = t[3].built
        XCTAssertTrue(browser.pinDropped(t[3], listed: false, at: 1))
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[3], t[1], t[2], t[4]].map(\.id))
        XCTAssertNotNil(t[3].pin)
        XCTAssertTrue(t[3].built === page, "the same web view, not a reload")
        XCTAssertTrue(browser.unpinDropped(t[0], at: 1))
        XCTAssertEqual(browser.tabs.map(\.id), [t[3], t[1], t[2], t[0], t[4]].map(\.id))
        XCTAssertNil(t[0].pin)
        XCTAssertNil(t[0].home)
    }

    func testAPairIsPinnedWholeByADrag() {
        let browser = makeBrowser(count: 4)
        let t = browser.tabs
        browser.prefs.splitView = true
        browser.pair(t[2], with: t[1], onLeft: false)
        XCTAssertTrue(browser.pinsByDrag(t[2]))
        XCTAssertTrue(browser.pinDropped(t[2], listed: false, at: 0))
        XCTAssertNotNil(t[1].pin)
        XCTAssertNotNil(t[2].pin)
        XCTAssertFalse(t[1].listed || t[2].listed, "one square, both")
        XCTAssertEqual(browser.squarePins.map(\.id), [t[1].id], "drawn as one square")
        XCTAssertEqual(browser.tabs.prefix(2).map(\.id), [t[1].id, t[2].id], "the split lands whole, in its order")
        XCTAssertEqual(browser.pinnedPair(of: t[1])?.tabs, [t[1].id, t[2].id], "the pair stays a pair")
    }

    // MARK: - the real gestures

    func testTwoArcFavouritesDragBetweenWideCells() async throws {
        let browser = makeBrowser(count: 3)
        let prefs = browser.prefs
        let previous = (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize)
        defer { (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize) = previous }
        prefs.arcSidebar = true
        prefs.sideWidth = 232
        prefs.addressLine = false
        prefs.pinSize = .compact
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        browser.select(t[2])
        let window = makeWindow(browser)
        try await settle()
        // 212pt split into 102pt, an 8pt gap, then 102pt.
        let row = Metrics.strip + 23.5
        try await drag(from: point(x: 61, y: row, in: window), through: [
            point(x: 90, y: row, in: window),
            point(x: 128, y: row, in: window),
            point(x: 171, y: row, in: window),
        ], in: window)
        XCTAssertEqual(browser.squarePins.map(\.id), [t[1], t[0]].map(\.id))
    }

    func testArcFavouritesDragFromFirstToFourthCell() async throws {
        let browser = makeBrowser(count: 5)
        let prefs = browser.prefs
        let previous = (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize)
        defer { (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize) = previous }
        prefs.arcSidebar = true
        prefs.sideWidth = 232
        prefs.addressLine = false
        prefs.pinSize = .compact
        let t = browser.tabs
        for tab in t.prefix(4) { browser.pin(tab) }
        browser.select(t[4])
        let window = makeWindow(browser)
        try await settle()
        let row = Metrics.strip + 23.5
        try await drag(from: point(x: 33.5, y: row, in: window), through: [
            point(x: 88.5, y: row, in: window),
            point(x: 143.5, y: row, in: window),
            point(x: 198.5, y: row, in: window),
        ], in: window)
        XCTAssertEqual(browser.squarePins.map(\.id), [t[1], t[2], t[3], t[0]].map(\.id))
    }

    func testRowDraggedOntoTheGridBecomesAPinWhereItWasLetGo() async throws {
        let browser = makeBrowser(count: 5)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        // On screen first, so its page is made before the drag, as a tab
        // you pick up is selected by the press that picks it up.
        browser.select(t[3])
        let window = makeWindow(browser)
        try await settle()
        let page = t[3].built
        XCTAssertNotNil(page)
        // The rows start under the grid: 34 + 10.
        let start = point(x: 70, y: Metrics.strip + 44 + 14 + 30, in: window)
        // Between the two squares: the middle of three places.
        let room = browser.prefs.sideWidth - 20
        let middle = 10 + room / 2
        try await drag(from: start, through: [
            point(x: 70, y: Metrics.strip + 44, in: window),
            point(x: middle, y: Metrics.strip + 30, in: window),
            point(x: middle, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[3], t[1], t[2], t[4]].map(\.id))
        XCTAssertNotNil(t[3].pin, "pinned")
        XCTAssertFalse(t[3].listed)
        XCTAssertTrue(t[3].built === page, "the same web view")
    }

    func testPinDraggedAmongTheRowsBecomesATabThere() async throws {
        let browser = makeBrowser(count: 5)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        try await wake(t[0], then: t[2], in: browser)
        let window = makeWindow(browser)
        try await settle()
        let room = browser.prefs.sideWidth - 20
        let start = point(x: 10 + room / 6, y: Metrics.strip + 17, in: window)
        // Into the upper half of the second row (t[3]), as the rows stand
        // once a line has opened for it above the first: 30 lower.
        try await drag(from: start, through: [
            point(x: 10 + room / 6, y: Metrics.strip + 40, in: window),
            point(x: 80, y: Metrics.strip + 44 + 30 + 30 + 4, in: window),
            point(x: 80, y: Metrics.strip + 44 + 30 + 30 + 4, in: window),
        ], in: window)
        XCTAssertNil(t[0].pin, "unpinned")
        XCTAssertEqual(browser.tabs.map(\.id), [t[1], t[2], t[0], t[3], t[4]].map(\.id))
    }

    func testDropsWhileTheRowsScroll() async throws {
        // More rows than the window holds: they scroll, under the grid.
        let browser = makeBrowser(count: 20)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        try await wake(t[0], then: t[2], in: browser)
        let window = makeWindow(browser)
        try await settle()
        let room = browser.prefs.sideWidth - 20
        try await drag(from: point(x: 10 + room / 6, y: Metrics.strip + 17, in: window), through: [
            point(x: 10 + room / 6, y: Metrics.strip + 40, in: window),
            point(x: 80, y: Metrics.strip + 44 + 30 + 30 + 4, in: window),
        ], in: window)
        XCTAssertNil(t[0].pin)
        XCTAssertEqual(browser.tabs.prefix(4).map(\.id), [t[1], t[2], t[0], t[3]].map(\.id))
        // And back up into the grid, first.
        try await drag(from: point(x: 70, y: Metrics.strip + 44 + 14 + 30, in: window), through: [
            point(x: 30, y: Metrics.strip + 30, in: window),
            point(x: 20, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertEqual(browser.squarePins.map(\.id), [t[0], t[1]].map(\.id))
    }

    func testFirstPinMadeAboveTheRows() async throws {
        let browser = makeBrowser(count: 3)
        let t = browser.tabs
        let window = makeWindow(browser)
        try await settle()
        try await drag(from: point(x: 70, y: Metrics.strip + 14 + 30, in: window), through: [
            point(x: 70, y: Metrics.strip + 4, in: window),
            point(x: 70, y: Metrics.strip - 12, in: window),
            point(x: 70, y: Metrics.strip + 10, in: window),
        ], in: window)
        XCTAssertNotNil(t[1].pin)
        XCTAssertEqual(browser.tabs.first?.id, t[1].id)
    }

    /// While creating the first square, only its 47 point row and the
    /// margin under it should move the untouched rows. The carried row
    /// must not enlarge the ZStack by its travel above the row's origin.
    func testFirstArcPinDoesNotStretchLooseRowsWhileHeld() async throws {
        let browser = makeBrowser(count: 4)
        let prefs = browser.prefs
        let previous = (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize,
                        prefs.newTabPlace, prefs.newTabRowOnTop, prefs.hidesNewTabRow)
        defer {
            (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine, prefs.pinSize,
             prefs.newTabPlace, prefs.newTabRowOnTop, prefs.hidesNewTabRow) = previous
        }
        prefs.arcSidebar = true
        prefs.sideWidth = 232
        prefs.addressLine = false
        prefs.pinSize = .compact
        prefs.newTabPlace = .end
        prefs.newTabRowOnTop = false
        prefs.hidesNewTabRow = false
        let tabs = browser.tabs
        browser.select(tabs[0])
        let window = makeWindow(browser)
        let until = Date().addingTimeInterval(3)
        let expectedFit: CGFloat = 1
        while Date() < until,
              SideBar.liveRows[tabs[0].id] == nil || SideBar.measured["fits"] != expectedFit {
            try await Task.sleep(for: .milliseconds(50))
        }
        try await settle()
        let lead = try XCTUnwrap(SideBar.liveRows[tabs[0].id], "the source row is visible").midY
        let before = try XCTUnwrap(SideBar.measured["drawn"])
        let rowBefore = SideBar.newTabRow?.midY
        let fitBefore = try XCTUnwrap(SideBar.measured["fits"])
        XCTAssertEqual(fitBefore, expectedFit, "the viewport fits all original rows")
        let start = point(x: 70, y: lead, in: window)
        let last = try await carry(from: start, through: [
            point(x: 70, y: lead - prefs.sideRow, in: window),
            point(x: 70, y: lead - prefs.sideRow - 12, in: window),
            point(x: 70, y: lead - 6, in: window),
        ], in: window)
        // A drop has not happened yet, but the first favourite's place
        // is open. An unaffected row moves exactly by that block's height.
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(browser.pinnedCount, 0)
        XCTAssertEqual(try XCTUnwrap(SideBar.measured["drawn"]), before, accuracy: 2)
        XCTAssertEqual(try XCTUnwrap(SideBar.newTabRow).midY - XCTUnwrap(rowBefore), 59, accuracy: 2)
        XCTAssertEqual(SideBar.measured["fits"], fitBefore, "No artificial scroll room")
        try await send(.leftMouseUp, at: last, in: window)
        try await settle()
        XCTAssertEqual(browser.squarePins.map(\.id), [tabs[0].id])
        XCTAssertEqual(try XCTUnwrap(SideBar.measured["drawn"]), before - prefs.sideRow - 2, accuracy: 2)
        XCTAssertEqual(try XCTUnwrap(SideBar.newTabRow).midY - XCTUnwrap(rowBefore),
                       59 - prefs.sideRow - 2, accuracy: 2)
        browser.unpin(tabs[0])
        window.contentView = nil
        window.close()
    }

    func testArcLooseOriginAndLayoutStayPutUntilDrop() async throws {
        let browser = makeBrowser(count: 4)
        let prefs = browser.prefs
        let previous = (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine)
        defer { (prefs.arcSidebar, prefs.sideWidth, prefs.addressLine) = previous }
        prefs.arcSidebar = true
        prefs.sideWidth = 232
        prefs.addressLine = false
        let tabs = browser.tabs
        let source = try XCTUnwrap(tabs.last)
        browser.select(source)
        let window = makeWindow(browser)
        try await settle()
        let before = try XCTUnwrap(SideBar.liveRows[source.id])
        let total = try XCTUnwrap(SideBar.window["total"])
        XCTAssertEqual(SideBar.window["looseLine"], -1)
        let step = before.height + 2 // the column gap
        let last = try await carry(from: point(x: 70, y: before.midY, in: window), through: [
            point(x: 70, y: before.midY - step, in: window),
            point(x: 70, y: before.midY - 2 * step, in: window),
            point(x: 70, y: before.midY - 3 * step, in: window),
        ], in: window)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(browser.tabs.map(\.id), tabs.map(\.id), "the list stays in its own order until drop")
        XCTAssertEqual(try XCTUnwrap(SideBar.window["total"]), total, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(SideBar.liveRows[source.id]).minY, before.minY, accuracy: 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(SideBar.window["looseLine"]), 1)
        try await send(.leftMouseUp, at: last, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.map(\.id), [source.id] + tabs.dropLast().map(\.id))
        XCTAssertEqual(SideBar.window["looseLine"], -1)
    }

    func testReorderingStaysWithinEachBlock() async throws {
        let browser = makeBrowser(count: 5)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1])
        browser.select(t[2])
        let window = makeWindow(browser)
        try await settle()
        // A row carried down its own list.
        try await drag(from: point(x: 70, y: Metrics.strip + 44 + 14, in: window), through: [
            point(x: 70, y: Metrics.strip + 44 + 14 + 30, in: window),
            point(x: 70, y: Metrics.strip + 44 + 14 + 62, in: window),
        ], in: window)
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[1], t[3], t[4], t[2]].map(\.id))
        XCTAssertEqual(browser.pinnedCount, 2)
        // A square carried along the grid.
        let room = browser.prefs.sideWidth - 20
        try await drag(from: point(x: 10 + room / 6, y: Metrics.strip + 17, in: window), through: [
            point(x: 10 + room / 2, y: Metrics.strip + 17, in: window),
            point(x: 10 + room / 2 + 4, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertEqual(browser.tabs.prefix(2).map(\.id), [t[1], t[0]].map(\.id))
        XCTAssertEqual(browser.pinnedCount, 2)
    }

    /// #1406: among pin folders, a row carried down onto the lower half of
    /// the row under it went nowhere (carried up, it moved). The carried
    /// row, drawn under the hand, was found there first.
    func testPinnedRowCarriedDownAmongFolders() async throws {
        let prefs = Shared.prefs
        let hadFolders = prefs.pinFolders
        defer { prefs.pinFolders = hadFolders }
        for (over, expected) in [(CGFloat(-6), [0, 1, 2]), (4, [0, 2, 1]), (12, [0, 2, 1])] {
            let browser = makeBrowser(count: 4, rows: true)
            prefs.pinFolders = true
            let t = browser.tabs
            for tab in t.prefix(3) { browser.pin(tab, listed: true) }
            browser.newPinFolder(named: "Kept", holding: t[0], rename: false)
            browser.select(t[3])
            let window = makeWindow(browser)
            try await settle()
            XCTAssertTrue(browser.showsPinFolderRows)
            // The folder, its pin, then the two rows at the top: the second
            // carried onto the last, `over` from its middle.
            let from = try XCTUnwrap(SideBar.drawnPinFrames[t[1].id])
            let start = point(x: 70, y: Metrics.strip + from.midY, in: window)
            _ = try await carry(from: start, through: [NSPoint(x: start.x, y: start.y - 8)], in: window)
            try await settle()
            // Aim at the row as drawn after lift, once the gaps have opened.
            let onto = try XCTUnwrap(SideBar.drawnPinFrames[t[2].id])
            let end = onto.midY + over
            var y = from.midY + 8
            while y < end {
                y = min(end, y + 6)
                try await send(.leftMouseDragged, at: point(x: 70, y: Metrics.strip + y, in: window), in: window)
            }
            try await send(.leftMouseUp, at: point(x: 70, y: Metrics.strip + end, in: window), in: window)
            try await settle()
            let order = browser.listedPins.map { pin in t.firstIndex { $0 === pin } ?? -1 }
            XCTAssertEqual(order, expected, "let go \(over) from the last row's middle")
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            for folder in browser.pinFolders { browser.deletePinFolder(folder.id) }
            window.contentView = nil
            window.close()
        }
    }

    func testRowDraggedOntoThePinnedRows() async throws {
        let browser = makeBrowser(count: 5, rows: true)
        let t = browser.tabs
        browser.pin(t[0]); browser.pin(t[1], listed: true)
        browser.select(t[2])
        let window = makeWindow(browser)
        try await settle()
        // Grid 34 + 10; the pinned row 28 + 2 under it; the line 18 + 2; the rows.
        let rowsTop = Metrics.strip + 44 + 30 + 20
        try await drag(from: point(x: 70, y: rowsTop + 14 + 30, in: window), through: [
            point(x: 70, y: rowsTop, in: window),
            point(x: 70, y: Metrics.strip + 44 + 20, in: window),
            point(x: 70, y: Metrics.strip + 44 + 22, in: window),
        ], in: window)
        XCTAssertNotNil(t[3].pin)
        XCTAssertTrue(t[3].listed, "a pinned row")
        XCTAssertEqual(browser.listedPins.map(\.id), [t[1], t[3]].map(\.id))
        // And that pinned row carried up into the grid: a square, first.
        try await drag(from: point(x: 70, y: Metrics.strip + 44 + 30 + 14, in: window), through: [
            point(x: 40, y: Metrics.strip + 30, in: window),
            point(x: 20, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertFalse(t[3].listed)
        XCTAssertEqual(browser.squarePins.map(\.id), [t[3], t[0]].map(\.id))
    }

    /// A split carried onto the squares is pinned whole, as Arc's pinned
    /// splits are: one square showing each page's icon, still a split.
    func testAPairCarriedOntoTheGridIsPinnedWholeAsOneSquare() async throws {
        let browser = makeBrowser(count: 4)
        let t = browser.tabs
        browser.prefs.splitView = true
        browser.pin(t[0])
        browser.pair(t[2], with: t[1], onLeft: false)
        browser.select(t[3])
        let window = makeWindow(browser)
        try await settle()
        try await drag(from: point(x: 70, y: Metrics.strip + 44 + 14, in: window), through: [
            point(x: 70, y: Metrics.strip + 30, in: window),
            point(x: 70, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertFalse(browser.prefs.showsPinRows, "with the rows off, as they are unless turned on")
        XCTAssertNotNil(t[1].pin, "pinned")
        XCTAssertNotNil(t[2].pin, "the whole split")
        XCTAssertNotNil(browser.split(for: t[1]), "still a split")
        XCTAssertEqual(browser.split(for: t[1])?.tabs, [t[1], t[2]].map(\.id))
        XCTAssertEqual(Set(browser.squarePins.map(\.id)), Set([t[0].id, t[1].id]), "one square for the split")
        XCTAssertEqual(browser.listedPins.map(\.id), [], "no row")
        XCTAssertEqual(browser.pinnedCount, 3)
    }

    /// As in the recording: Settings, YouTube and Google in one split,
    /// a line of it carried up onto the squares — pinned whole, never a
    /// page pulled out of it.
    func testASplitWithSettingsCarriedOntoTheGridIsPinnedWhole() async throws {
        let browser = makeBrowser(count: 4)
        let t = browser.tabs
        browser.prefs.splitView = true
        browser.pin(t[0])
        let settings = browser.show(InternalPage(.settings))
        browser.pair(t[2], with: t[1], onLeft: false)
        browser.pair(settings, with: t[1], onLeft: true)
        browser.select(t[3])
        let window = makeWindow(browser)
        try await settle()
        try await drag(from: point(x: 70, y: Metrics.strip + 44 + 14, in: window), through: [
            point(x: 70, y: Metrics.strip + 30, in: window),
            point(x: 70, y: Metrics.strip + 17, in: window),
        ], in: window)
        XCTAssertNotNil(settings.pin, "Settings pinned with it")
        XCTAssertNotNil(t[1].pin)
        XCTAssertNotNil(t[2].pin)
        XCTAssertEqual(browser.split(for: t[1])?.tabs, [settings, t[1], t[2]].map(\.id), "still one split, none pulled out")
        XCTAssertEqual(browser.squarePins.count, 2, "one square for the split")
        browser.unpin(t[1])
        browser.detachSplit(settings)
        browser.close(settings)
    }

    // MARK: - helpers

    /// `pin`'s page loaded before it is carried, and `front` in front again.
    /// The press that picks up a sleeping pin wakes it, and a page off every
    /// window waits a second before it loads (Tab.continueLoadAndVerify,
    /// exactly a second since #1074): about as long as a carry here takes.
    /// The ring then put in place of its letter changed the square under the
    /// hand, and SwiftUI called the carry off (see CarryGuard), so the pin
    /// stayed put. A hand on screen is pressing a page that loads at once.
    private func wake(_ pin: Search.Tab, then front: Search.Tab, in browser: Browser) async throws {
        browser.select(pin)
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, pin.built?.url == nil || pin.loading {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNotNil(pin.built?.url, "the pin's page loaded")
        browser.select(front)
    }

    private func makeBrowser(count: Int, rows: Bool = false) -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs,
                        prefs.usesSpaces, prefs.sharesPins)
        // Once a test: a second window in it would keep the first's.
        if restorePreferences == nil {
            restorePreferences = {
                (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs,
                 prefs.usesSpaces, prefs.sharesPins) = previous
            }
        }
        // These coordinates describe exactly the rows made below, not a
        // session that an earlier hosted window left in the test world.
        Session.write(now: true, space: Space.firstID, Session.Shape(tabs: [], active: 0))
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.usesTabGroups = false
        browser.prefs.splitView = false
        browser.prefs.listsPins = rows
        browser.prefs.roomyTabs = false
        browser.prefs.sharesPins = false
        for word in ["one", "two", "three", "four", "five", "six"].prefix(count) {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }

    private func makeWindow(_ browser: Browser) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        return window
    }

    /// A point given from the column's top-left, in the window's terms.
    private func point(x: CGFloat, y: CGFloat, in window: NSWindow) -> NSPoint {
        NSPoint(x: x, y: window.frame.height - y)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    /// Down at `start`, through `points` a few points at a time, and up at
    /// the last. Not held still long before letting go: a window that isn't
    /// on a screen gets these events from the test, not from the mouse, so
    /// AppKit doesn't know a button is down and puts up a pin's tooltip after
    /// half a second at rest, which ends the drag. A real hand's button is
    /// down, and no tooltip comes during a drag.
    private func drag(from start: NSPoint, through points: [NSPoint], in window: NSWindow) async throws {
        let last = try await carry(from: start, through: points, in: window)
        try await Task.sleep(for: .milliseconds(120))
        try await send(.leftMouseUp, at: last, in: window)
        try await settle()
    }

    private func carry(from start: NSPoint, through points: [NSPoint], in window: NSWindow) async throws -> NSPoint {
        try await send(.leftMouseDown, at: start, in: window)
        var last = start
        for target in points {
            // As a hand moves: a few points at a time.
            let steps = max(1, Int((hypot(target.x - last.x, target.y - last.y) / 4).rounded(.up)))
            for step in 1...steps {
                let f = CGFloat(step) / CGFloat(steps)
                let p = NSPoint(x: last.x + (target.x - last.x) * f, y: last.y + (target.y - last.y) * f)
                try await send(.leftMouseDragged, at: p, in: window)
            }
            last = target
        }
        return last
    }

    /// What the column looks like mid-drag, for looking at by eye: only
    /// when PIN_DRAG_SHOTS names a folder. The column is drawn into a
    /// picture, never onto a screen.
    func testLooks() async throws {
        guard let folder = ProcessInfo.processInfo.environment["PIN_DRAG_SHOTS"] else { return }
        func shoot(_ name: String, _ window: NSWindow) async throws {
            try await Task.sleep(for: .milliseconds(350))
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        let room = Shared.prefs.sideWidth - 20
        for (name, rows) in [("row-over-grid", false), ("pin-over-rows", false), ("row-over-pinned-rows", true), ("first-pin", false), ("pair-refused", false)] {
            let browser = makeBrowser(count: 5, rows: rows)
            let t = browser.tabs
            if name == "pair-refused" { browser.prefs.splitView = true; browser.pair(t[3], with: t[2], onLeft: false) }
            if name != "first-pin" { browser.pin(t[0]); browser.pin(t[1], listed: rows) }
            browser.select(t[4])
            let window = makeWindow(browser)
            try await settle()
            var last: NSPoint
            switch name {
            case "row-over-grid", "pair-refused":
                last = try await carry(from: point(x: 70, y: Metrics.strip + 44 + 14 + (name == "pair-refused" ? 0 : 30), in: window), through: [
                    point(x: 10 + room / 2, y: Metrics.strip + 30, in: window), point(x: 10 + room / 2, y: Metrics.strip + 17, in: window)], in: window)
            case "pin-over-rows":
                last = try await carry(from: point(x: 10 + room / 6, y: Metrics.strip + 17, in: window), through: [
                    point(x: 80, y: Metrics.strip + 44 + 64, in: window)], in: window)
            case "row-over-pinned-rows":
                let rowsTop = Metrics.strip + 44 + 30 + 20
                last = try await carry(from: point(x: 70, y: rowsTop + 14 + 30, in: window), through: [
                    point(x: 70, y: Metrics.strip + 44 + 22, in: window)], in: window)
            default:
                last = try await carry(from: point(x: 70, y: Metrics.strip + 14 + 30, in: window), through: [
                    point(x: 70, y: Metrics.strip - 12, in: window), point(x: 70, y: Metrics.strip + 10, in: window)], in: window)
            }
            try await shoot(name, window)
            try await send(.leftMouseUp, at: last, in: window)
            try await settle()
            try await shoot(name + "-after", window)
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            window.contentView = nil
            window.close()
        }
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
