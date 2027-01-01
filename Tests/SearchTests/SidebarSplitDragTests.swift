import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A tab carried from the column onto the page splits it again (#625 left
/// it doing nothing): the press opens the tab, so the page under the hand
/// was the tab itself. The page that was on screen before the press comes
/// back once the hand is over the page, and the split is shown and made
/// with it. Let go over the page with no split shown, the tab leaves for a
/// window of its own, as from the row across the top (#734). Hosted as PairSeparateTests does, far off every screen, the
/// column beside a stand-in for the page that carries the stage's marker.
@MainActor
final class SidebarSplitDragTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?
    /// The windows there were before the test, so the ones a tab left for
    /// are closed after it.
    private var before: Set<ObjectIdentifier> = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("sidebar-split-drag-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.officecommun.search.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() async throws {
        TabDrag.testPointer = nil
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.window = nil; browser.closeAll() }
        for other in Browsers.all where !before.contains(ObjectIdentifier(other)) {
            other.window?.close()
            other.closeAll()
        }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // The rows: one 0–28, two 28–56, three 56–84, four 84–112. "one" is on
    // screen; "three" is pressed and carried onto the page.

    func testCarriedOntoThePageSplitsWithThePageThatWasThere() async throws {
        let (browser, t, window) = try await setUp()
        try await carry(row: 2, toPage: 0.95, in: window)
        XCTAssertEqual(browser.activeID, t[0].id, "the page from before the press is back under the hand")
        try await rest()
        XCTAssertEqual(TabDrag.shared.preview?.targetID, t[0].id, "the split is shown, with that page")
        XCTAssertEqual(TabDrag.shared.preview?.side, .right)
        try await send(.leftMouseUp, at: pagePoint(0.95, in: window), in: window)
        try await settle()
        let pair = try XCTUnwrap(browser.split(for: t[2]), "a pair")
        XCTAssertEqual(pair.tabs, [t[0].id, t[2].id], "the carried tab on the right")
        XCTAssertEqual(browser.activeID, t[2].id, "the carried tab has the keys, as with any drop onto a page")
    }

    /// As in the recording: a line of a split carried onto the page brings
    /// the whole split, beside the page there; no page of it is left behind,
    /// and none on screen is put away.
    func testASplitCarriedOntoThePageComesWhole() async throws {
        let (browser, t, window) = try await setUp()
        browser.pair(t[3], with: t[2], on: .right)
        browser.select(t[0])
        try await settle()
        try await carry(row: 2, toPage: 0.95, in: window)
        XCTAssertEqual(browser.activeID, t[0].id, "the page from before the press is back under the hand")
        try await rest()
        XCTAssertEqual(TabDrag.shared.preview?.targetID, t[0].id, "shown with that page")
        XCTAssertEqual(TabDrag.shared.preview?.side, .right)
        try await send(.leftMouseUp, at: pagePoint(0.95, in: window), in: window)
        try await settle()
        let split = try XCTUnwrap(browser.split(for: t[0]), "one split")
        XCTAssertEqual(split.tabs, [t[0], t[2], t[3]].map(\.id), "the page, then the whole carried split on its right")
        XCTAssertEqual(browser.splits.count, 1)
    }

    func testCarriedOntoTheMiddleGetsAWindow() async throws {
        let (browser, t, window) = try await setUp()
        try await carry(row: 2, toPage: 0.5, in: window)
        try await rest()
        XCTAssertNil(TabDrag.shared.preview, "no split shown over the middle")
        try await send(.leftMouseUp, at: pagePoint(0.5, in: window), in: window)
        try await settle()
        XCTAssertTrue(browser.splits.isEmpty, "no pair")
        XCTAssertEqual(browser.activeID, t[0].id, "the page from before stays, as when tabs opened on letting go")
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[1], t[3]].map(\.id), "gone from the column")
        XCTAssertEqual(made().map { $0.tabs.map(\.id) }, [[t[2].id]], "in a window of its own")
    }

    func testCarriedAlongTheColumnStillOpensAndReorders() async throws {
        let (browser, t, window) = try await setUp()
        let start = rowPoint(2, in: window)
        try await send(.leftMouseDown, at: start, in: window)
        // The press opens the tab on the main queue; on a loaded Mac (the
        // full suite beside probes) that can take longer than one event's
        // 30 ms, so wait for it, as a hand would, before carrying.
        try await until(2) { browser.activeID == t[2].id }
        XCTAssertEqual(browser.activeID, t[2].id, "opened as the button goes down")
        for distance in stride(from: CGFloat(4), through: 40, by: 4) {
            try await send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - distance), in: window)
        }
        try await send(.leftMouseUp, at: NSPoint(x: start.x, y: start.y - 40), in: window)
        try await settle()
        XCTAssertEqual(browser.activeID, t[2].id, "never over the page: still the one on screen")
        XCTAssertTrue(browser.splits.isEmpty)
        XCTAssertEqual(browser.tabs.last?.id, t[2].id, "moved down the column")
    }

    func testCarriedOverThePageLeavesTheColumn() async throws {
        let (browser, t, window) = try await setUp()
        try await carry(row: 2, toPage: 0.5, in: window)
        var hand = pagePoint(0.5, in: window)
        for _ in 0..<20 { hand.y -= 6; try await send(.leftMouseDragged, at: hand, in: window) }
        try await send(.leftMouseUp, at: hand, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[1], t[3]].map(\.id), "the others where they were")
        XCTAssertEqual(made().map { $0.tabs.map(\.id) }, [[t[2].id]], "the carried tab in a window of its own")
    }

    func testLooseRowReturnedFromPageResumesCarry() async throws {
        let (browser, t, window) = try await setUp()
        let hadDrop = browser.prefs.splitsOnDrop
        defer { browser.prefs.splitsOnDrop = hadDrop }
        browser.prefs.splitsOnDrop = false
        try await until(2) { SideBar.window["units"] == 4 }
        let units = try XCTUnwrap(SideBar.window["units"])
        XCTAssertEqual(units, 4, "fixture has all four original rows before picking one up")
        try await carry(row: 2, toPage: 0.5, in: window)
        try await rest()
        XCTAssertTrue(TabLift.shared.carrying)
        XCTAssertEqual(try XCTUnwrap(SideBar.window["units"]), units, "no stale loose-row ghost on the page")
        XCTAssertEqual(browser.tabs.map(\.id), t.map(\.id), "still no reordering over the page")
        let start = rowPoint(2, in: window)
        var x = pagePoint(0.5, in: window).x
        while x > start.x {
            x = max(start.x, x - 6)
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: start.y), in: window)
        }
        XCTAssertFalse(TabLift.shared.carrying, "back in the original window's sidebar")
        XCTAssertNil(TabDrag.shared.preview, "the page hint is gone")
        for distance in stride(from: CGFloat(4), through: 40, by: 4) {
            try await send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - distance), in: window)
        }
        try await send(.leftMouseUp, at: NSPoint(x: start.x, y: start.y - 40), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.map(\.id), [t[0], t[1], t[3], t[2]].map(\.id), "the returned carry lands at its new row")
        XCTAssertTrue(browser.splits.isEmpty)
        XCTAssertTrue(made().isEmpty, "no unintended tear-out")
    }

    func testArcLooseCarryKeepsCurrentPageAndSplitsOnlyOnDrop() async throws {
        let (browser, t, window) = try await setUp(arc: true)
        let start = rowPoint(2, in: window)
        let end = pagePoint(0.95, in: window)
        try await send(.leftMouseDown, at: start, in: window)
        XCTAssertEqual(browser.activeID, t[0].id, "pressing a loose tab does not open its page")
        var x = start.x
        while x < end.x {
            x = min(end.x, x + 24)
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: start.y), in: window)
            XCTAssertEqual(browser.activeID, t[0].id, "the page under the drag never changes")
        }
        try await rest()
        XCTAssertEqual(TabDrag.shared.preview?.targetID, t[0].id)
        XCTAssertTrue(browser.splits.isEmpty, "not split until release")
        try await send(.leftMouseUp, at: end, in: window)
        try await settle()
        XCTAssertEqual(browser.split(for: t[2])?.tabs, [t[0].id, t[2].id])
    }

    func testArcLooseCarryUsesOneCardAcrossTheSidebarEdge() async throws {
        let (browser, t, window) = try await setUp(arc: true)
        let previous = browser.prefs.splitsOnDrop
        defer { browser.prefs.splitsOnDrop = previous }
        browser.prefs.splitsOnDrop = false
        let start = rowPoint(2, in: window)
        try await send(.leftMouseDown, at: start, in: window)
        let first = NSPoint(x: start.x + 12, y: start.y)
        try await send(.leftMouseDragged, at: first, in: window)
        guard let panel = TabLift.shared.content?.window, panel.isVisible else {
            try await send(.leftMouseUp, at: start, in: window)
            XCTFail("a continuous card is visible while still inside the column")
            return
        }
        let initial = panel.frame
        XCTAssertEqual(TabLift.shared.shown, t[2].id)
        XCTAssertEqual(initial.width - 48, browser.prefs.columnWidth - 20, accuracy: 1)
        XCTAssertEqual(initial.height - 48, browser.prefs.sideRow, accuracy: 1)
        for point in [NSPoint(x: start.x + 54, y: start.y - 8),
                      NSPoint(x: browser.prefs.columnWidth + 34, y: start.y - 8),
                      NSPoint(x: start.x + 15, y: start.y)] {
            try await send(.leftMouseDragged, at: point, in: window)
            XCTAssertTrue(TabLift.shared.content?.window === panel, "the same card throughout")
            XCTAssertTrue(panel.isVisible)
            XCTAssertEqual(panel.frame.size, initial.size, "no size jump at the edge")
            XCTAssertEqual(panel.frame.minX - initial.minX, point.x - first.x, accuracy: 1)
            XCTAssertEqual(panel.frame.minY - initial.minY, point.y - first.y, accuracy: 1)
        }
        try await send(.leftMouseUp, at: start, in: window)
        try await settle()
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(made().isEmpty)
        XCTAssertTrue(browser.splits.isEmpty)
    }

    /// A group in the space changes how the place is found (RowPlacement),
    /// not what is seen: the same card off the same row, and the same line,
    /// for a loose tab and for one of the group's own.
    func testArcCarryIsTheSameCardAndLineWithAGroup() async throws {
        let (browser, t, window) = try await setUp(arc: true)
        let previous = browser.prefs.splitsOnDrop
        defer { browser.prefs.splitsOnDrop = previous }
        browser.prefs.splitsOnDrop = false
        browser.prefs.usesTabGroups = true
        let group = browser.addTabGroup(containing: t[1])
        browser.move(t[2], toGroup: group)
        browser.editingGroupID = nil
        // The rows spring to make room for the group.
        try await Task.sleep(for: .seconds(1))
        for held in [t[0], t[1]] {
            // A row is told of only while it is in front.
            browser.select(held)
            try await settle()
            let row = try XCTUnwrap(SideBar.liveRows[held.id])
            browser.select(t[3])
            try await settle()
            let start = NSPoint(x: 90, y: window.frame.height - row.midY)
            try await send(.leftMouseDown, at: start, in: window)
            try await send(.leftMouseDragged, at: NSPoint(x: start.x + 12, y: start.y), in: window)
            let panel = try XCTUnwrap(TabLift.shared.content?.window)
            XCTAssertTrue(panel.isVisible, "a card while still inside the column")
            XCTAssertEqual(TabLift.shared.shown, held.id)
            let card = panel.frame.insetBy(dx: 24, dy: 24)
            XCTAssertEqual(card.width, row.width, accuracy: 1, "its row's size")
            XCTAssertEqual(card.height, row.height, accuracy: 1)
            XCTAssertEqual(card.minX - window.frame.minX, row.minX + 12, accuracy: 1, "lifted off its row")
            XCTAssertEqual(window.frame.maxY - card.maxY, row.minY, accuracy: 1)
            XCTAssertEqual(SideBar.window["looseLine"], -1, "nothing to show where it already is")
            let foot = NSPoint(x: start.x, y: 60)
            try await send(.leftMouseDragged, at: foot, in: window)
            try await settle()
            XCTAssertEqual(try XCTUnwrap(SideBar.window["looseLine"]), try XCTUnwrap(SideBar.window["total"]), accuracy: 1,
                           "under the last row")
            XCTAssertEqual(panel.frame.size, card.insetBy(dx: -24, dy: -24).size)
            XCTAssertEqual(browser.activeID, t[3].id, "the page under the drag never changes")
            try await send(.leftMouseUp, at: foot, in: window)
            try await settle()
            XCTAssertFalse(panel.isVisible)
            XCTAssertEqual(browser.tabs.last?.id, held.id, "lands where the line was")
            XCTAssertNil(browser.group(of: held))
            XCTAssertEqual(browser.activeID, t[3].id)
            XCTAssertEqual(SideBar.window["looseLine"], -1)
        }
    }

    /// Draw both actual floating cards away from the screen. The loose row
    /// keeps its label (including a manual rename), sizing and selected
    /// ground; the ordinary tear-out pill keeps its page title and shape.
    func testLiftedFacesKeepTheirOwnLabelAndAppearance() async throws {
        let (browser, t, window) = try await setUp(arc: true)
        let tab = t[2]
        let pointer = window.convertToScreen(NSRect(x: 70, y: 200, width: 0, height: 0)).origin
        defer { TabLift.shared.put(); tab.name = nil }

        func bitmap() async throws -> NSBitmapImageRep {
            try await settle()
            let host = try XCTUnwrap(TabLift.shared.content)
            let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: picture)
            return picture
        }
        func luma(_ picture: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            let px = Int(x * CGFloat(picture.pixelsWide) / picture.size.width)
            let py = Int(y * CGFloat(picture.pixelsHigh) / picture.size.height)
            let c = try XCTUnwrap(picture.colorAt(x: px, y: py)?.usingColorSpace(.sRGB))
            return c.redComponent * 0.2126 + c.greenComponent * 0.7152 + c.blueComponent * 0.0722
        }
        func labelPixels(_ picture: NSBitmapImageRep) throws -> [CGFloat] {
            try (60..<150).flatMap { x in
                try (-8...8).map { y in try luma(picture, CGFloat(x), picture.size.height / 2 + CGFloat(y)) }
            }
        }
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let width = browser.prefs.columnWidth - 20
            let height = browser.prefs.sideRow
            let row = TabLift.RowFace(width: width, height: height, titleSize: browser.prefs.sideTitle,
                                      markSize: 16, dark: dark, grab: CGPoint(x: 60, y: 12))
            for style in [nil, row] as [TabLift.RowFace?] {
                tab.name = "I"
                TabLift.shared.carry(tab, browser: browser, at: pointer, row: style)
                let panel = try XCTUnwrap(TabLift.shared.content?.window)
                XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(panel.frame) })
                XCTAssertEqual(panel.frame.width, (style?.width ?? 180) + 48, accuracy: 1)
                XCTAssertEqual(panel.frame.height, (style?.height ?? 30) + 48, accuracy: 1)
                let before = try await bitmap()
                let ground = try luma(before, before.size.width - 36, before.size.height / 2)
                if dark { XCTAssertLessThan(ground, 0.5) }
                else { XCTAssertGreaterThan(ground, 0.9) }
                tab.name = "MMMMMMMM"
                let after = try await bitmap()
                let changes = zip(try labelPixels(before), try labelPixels(after))
                    .filter { abs($0 - $1) > 0.15 }.count
                if style != nil { XCTAssertGreaterThan(changes, 30, "renamed Arc label") }
                else { XCTAssertLessThan(changes, 5, "ordinary pill retains the page title") }
                TabLift.shared.put()
            }
        }
    }

    func testTheTabAlreadyOnScreenCarriedOntoItsPageSplitsNothing() async throws {
        let (browser, t, window) = try await setUp()
        try await carry(row: 0, toPage: 0.95, in: window)
        try await rest()
        XCTAssertNil(TabDrag.shared.preview, "nothing to split with: the press opened nothing")
        try await send(.leftMouseUp, at: pagePoint(0.95, in: window), in: window)
        try await settle()
        XCTAssertTrue(browser.splits.isEmpty)
        XCTAssertEqual(made().map { $0.tabs.map(\.id) }, [[t[0].id]], "nothing to split with: a window of its own")
    }

    /// The windows made since the test began.
    private func made() -> [Browser] {
        Browsers.all.filter { !before.contains(ObjectIdentifier($0)) }
    }

    /// The column and the page mid-carry, for looking at by eye: only when
    /// SIDEBAR_SPLIT_SHOTS names a folder.
    func testLooks() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SIDEBAR_SPLIT_SHOTS"] else { return }
        let (_, _, window) = try await setUp()
        func shoot(_ name: String) throws {
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        try await carry(row: 2, toPage: 0.95, in: window)
        try await rest()
        try shoot("shown")
        try await send(.leftMouseUp, at: pagePoint(0.95, in: window), in: window)
        try await settle()
        try shoot("after")
    }

    // MARK: - helpers

    private func setUp(arc: Bool = false) async throws -> (Browser, [Search.Tab], NSWindow) {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs, prefs.arcSidebar)
        restorePreferences = {
            (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.roomyTabs, prefs.arcSidebar) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        before = Set(Browsers.all.map(ObjectIdentifier.init))
        browser.prefs.sidebar = true
        browser.prefs.arcSidebar = arc
        browser.prefs.usesTabGroups = false
        browser.prefs.splitView = true
        browser.prefs.listsPins = false
        browser.prefs.roomyTabs = false
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        let t = browser.tabs
        browser.select(t[0])
        let side = browser.prefs.sideWidth
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: side + 600, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ColumnAndPage(browser: browser, side: side))
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        browser.window = window
        try await settle()
        return (browser, t, window)
    }

    /// Down on a row, then a hand's pace out of the column and across the
    /// page to `share` of its width, 6 points a move, so it never reads as
    /// at rest on the way.
    private func carry(row: Int, toPage share: CGFloat, in window: NSWindow) async throws {
        let start = rowPoint(row, in: window)
        let end = pagePoint(share, in: window)
        try await send(.leftMouseDown, at: start, in: window)
        var x = start.x
        while x < end.x {
            x = min(end.x, x + 6)
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: start.y), in: window)
        }
    }

    /// Still for longer than the split waits for.
    private func rest() async throws {
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Polls `done` every 20 ms for up to `seconds`.
    private func until(_ seconds: Double, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    private func rowPoint(_ index: Int, in window: NSWindow) -> NSPoint {
        NSPoint(x: 70, y: window.frame.height - Metrics.strip - 14 - CGFloat(index) * 28)
    }

    private func pagePoint(_ share: CGFloat, in window: NSWindow) -> NSPoint {
        let side = window.frame.width - 600
        return NSPoint(x: side + 600 * share, y: window.frame.height - Metrics.strip - 70)
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        TabDrag.testPointer = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
    }
}

/// The column, and beside it a stand-in for the page: the stage's marker for
/// the tab on screen, which is what a carried tab asks about (see
/// SplitStage's PaneLayers), with its title so a picture says which it is.
private struct ColumnAndPage: View {
    @ObservedObject var browser: Browser
    let side: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            SideBar(browser: browser, prefs: browser.prefs)
                .frame(width: side)
            ZStack {
                Rectangle().fill(Color.white)
                Text(browser.active?.label ?? "").font(.system(size: 22, weight: .semibold)).foregroundStyle(.black)
            }
            .background { SplitDropZone(browser: browser, tab: browser.active, kind: .stage) }
            .frame(width: 600)
        }
    }
}
