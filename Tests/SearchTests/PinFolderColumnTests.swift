import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Folders in pinned rows in a real window's model: made, filled, nested,
/// folded, deleted, the row's order kept as drawn, and the column drawn off
/// screen reading the same lines back. The column is hosted in a window
/// that is never ordered in, as the bench's `column` draws it.
@MainActor
final class PinFolderColumnTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?
    /// The four tabs makeBrowser made, in order: a session left by the
    /// test before may have brought others back first.
    private var made: [Search.Tab] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("pin-folders-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.officecommun.search.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() async throws {
        // Closed, not only emptied: ordered in far off the screens, a window
        // left open counts as shown, and later tests that check nothing was
        // shown (PopupGestureRelayTests, SidePanelPrivacyTests,
        // WebsitePopupTests) failed on it.
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers {
            PinFolders.set(browser.spaceID, [], from: nil)
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: 0))
        }
        made.removeAll()
        FolderPeek.hide()
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(200))
        try await super.tearDown()
    }

    func testHorizontalFolderHeaderWidthAndBandFollowVisiblePins() throws {
        XCTAssertFalse(Preferences().horizontalPinFolders)
        let browser = makeBrowser()
        let (one, two, three, _) = try pinned(browser)
        let folder = try XCTUnwrap(browser.newPinFolder(named: "Travel", holding: one, rename: false))
        browser.movePin(two, into: folder)
        browser.select(three)
        browser.prefs.sidebar = false
        browser.prefs.folderKeepsOpen = false
        XCTAssertFalse(browser.offersPinFolders)
        XCTAssertNil(browser.topPinLines)
        browser.prefs.horizontalPinFolders = true
        let lines = try XCTUnwrap(browser.topPinLines)
        let header = try XCTUnwrap(lines.first { $0.id == folder })
        XCTAssertGreaterThan(header.stripWidth, Metrics.pinWidth)
        XCTAssertEqual(lines.first { $0.id == one.id }?.stripWidth, Metrics.pinWidth)
        let pieces = PinFolderBand.pieces(lines, horizontal: true)
        XCTAssertEqual(pieces[folder]?.first, true)
        XCTAssertEqual(pieces[folder]?.last, false)
        XCTAssertEqual(pieces[one.id]?.first, false)
        XCTAssertEqual(pieces[two.id]?.last, true)
        XCTAssertNil(pieces[three.id])
        browser.togglePinFolder(folder)
        let folded = try XCTUnwrap(browser.topPinLines)
        XCTAssertEqual(folded.first { $0.id == folder }?.stripWidth, header.stripWidth)
        XCTAssertEqual(PinFolderBand.pieces(folded, horizontal: true)[folder]?.last, true)
        browser.renamePinFolder(folder, to: String(repeating: "Wide", count: 40))
        XCTAssertEqual(browser.topPinLines?.first { $0.id == folder }?.stripWidth, 166)
    }

    func testFarLeftDropDoesNotFileIntoFoldedHeading() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let folder = try XCTUnwrap(browser.newPinFolder(holding: one, rename: false))
        browser.movePin(two, into: folder)
        browser.select(three)
        browser.prefs.folderKeepsOpen = false
        browser.prefs.sidebar = false
        browser.prefs.horizontalPinFolders = true
        browser.togglePinFolder(folder)
        let lines = try XCTUnwrap(browser.topPinLines)
        XCTAssertEqual(lines.map(\.id), [folder, three.id, four.id])
        let frames = Dictionary(uniqueKeysWithValues: lines.enumerated().map {
            ($0.element.id, CGRect(x: 50 + $0.offset * 100, y: 0, width: 100, height: 28))
        })
        XCTAssertTrue(browser.landTopPin(four, at: CGPoint(x: 40, y: 12), frames: frames))
        XCTAssertNil(four.pinFolder)
        XCTAssertEqual(browser.topPinLines?.map(\.id), [four.id, folder, three.id], "where it was let go: before the folder (#2911)")
    }

    func testStripFoldersUseTheSameTreeAndKeepTheActivePin() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        browser.prefs.folderKeepsOpen = false
        let folder = try XCTUnwrap(browser.newPinFolder(holding: two, rename: false))
        let nested = try XCTUnwrap(browser.newPinFolder(in: folder, rename: false))
        browser.movePin(three, into: nested)
        browser.setListed(one, false)
        browser.prefs.sidebar = false
        browser.prefs.listsPins = false
        browser.prefs.horizontalPinFolders = true
        XCTAssertEqual(browser.topPinLines?.map(\.id), [one.id, folder, nested, three.id, two.id, four.id])
        browser.select(three)
        browser.togglePinFolder(folder)
        XCTAssertEqual(browser.topPinLines?.map(\.id), [one.id, folder, three.id, four.id])
        browser.select(four)
        XCTAssertEqual(browser.topPinLines?.map(\.id), [one.id, folder, four.id])
        browser.prefs.usesTabGroups = true
        browser.filePins([one], into: UUID()) { XCTFail("stale destination") }
        XCTAssertFalse(one.listed)
        let frames = Dictionary(uniqueKeysWithValues: try XCTUnwrap(browser.topPinLines).enumerated().map {
            ($0.element.id, CGRect(x: $0.offset * 100, y: 0, width: 100, height: 28))
        })
        XCTAssertTrue(browser.landTopPin(one, at: CGPoint(x: 150, y: 12), frames: frames))
        XCTAssertTrue(browser.canUndoMove)
        browser.undoMove()
        XCTAssertFalse(one.listed)
        XCTAssertNil(one.pinFolder)
        XCTAssertTrue(browser.landTopPin(one, at: CGPoint(x: 150, y: 12), frames: frames))
        XCTAssertTrue(one.listed)
        XCTAssertEqual(one.pinFolder, folder)
        browser.togglePinFolder(folder)
        XCTAssertEqual(browser.topPinLines?.map(\.id), [folder, nested, three.id, two.id, one.id, four.id])
        browser.prefs.pinFolders = false
        XCTAssertNil(browser.topPinLines)
        XCTAssertEqual(one.pinFolder, folder)
        browser.prefs.pinFolders = true
        browser.prefs.horizontalPinFolders = false
        XCTAssertNil(browser.topPinLines)
        browser.prefs.sidebar = true
        browser.prefs.listsPins = true
        XCTAssertNil(browser.topPinLines)
        XCTAssertEqual(browser.pinRowLines().map(\.id), [folder, nested, three.id, two.id, one.id, four.id])
    }

    func testFoldersKeepTheRowInTheOrderDrawn() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)

        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        XCTAssertTrue(browser.showsPinFolderRows)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 0 one", "pin 0 three", "pin 0 four"])
        XCTAssertEqual(browser.listedPins.map(\.title), ["two", "one", "three", "four"], "saved order = drawn order")

        let docs = try XCTUnwrap(browser.newPinFolder(named: "Docs", in: work, rename: false))
        browser.movePin(four, into: docs)
        XCTAssertEqual(described(browser), ["folder 0 Work", "folder 1 Docs", "pin 2 four", "pin 1 two", "pin 0 one", "pin 0 three"])
        XCTAssertEqual(browser.listedPins.map(\.title), ["four", "two", "one", "three"])
        // pins.json has it too, in the same order, each with its folder.
        let saved = Pins.defs(browser.spaceID).filter { $0.listed == true }
        XCTAssertEqual(saved.map(\.title), ["four", "two", "one", "three"])
        XCTAssertEqual(saved.map(\.folder), [docs, work, nil, nil])

        // Let go beside a pin: in its folder, before it.
        browser.movePin(three, to: PinTree.Place(folder: work, anchor: two.id, after: false))
        XCTAssertEqual(described(browser), ["folder 0 Work", "folder 1 Docs", "pin 2 four", "pin 1 three", "pin 1 two", "pin 0 one"])

        browser.setPinFolderFolded(work, true)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 one"])
        browser.setPinFolderFolded(work, false)

        // Five deep and no deeper.
        let third = try XCTUnwrap(browser.newPinFolder(named: "Third", in: docs, rename: false))
        let fourth = try XCTUnwrap(browser.newPinFolder(named: "Fourth", in: third, rename: false))
        let fifth = try XCTUnwrap(browser.newPinFolder(named: "Fifth", in: fourth, rename: false))
        XCTAssertNil(browser.newPinFolder(named: "Sixth", in: fifth, rename: false), "nothing six deep")

        // Delete: what it held goes up.
        browser.deletePinFolder(docs)
        XCTAssertEqual(four.pinFolder, work)
        XCTAssertEqual(browser.pinFolders.first { $0.id == third }?.parent, work)

        // A square is in no folder.
        browser.setListed(two, false)
        XCTAssertNil(two.pinFolder)
        _ = one
    }

    func testFolderColorsFollowVisibleRowsAndClearIndependently() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        let docs = try XCTUnwrap(browser.newPinFolder(named: "Docs", in: work, rename: false))
        browser.movePin(two, into: docs)
        let home = try XCTUnwrap(browser.newPinFolder(named: "Home", holding: three, rename: false))
        let original = browser.pinFolders
        let rows = described(browser)
        func bands() -> [UUID: PinFolderBand] { PinFolderBand.pieces(browser.pinRowLines()) }
        XCTAssertTrue(bands().isEmpty)
        browser.setPinFolderColor(work, to: 2)
        browser.setPinFolderColor(home, to: 2)
        let inherited = bands()
        XCTAssertEqual(inherited[two.id]?.folder, work)
        XCTAssertNil(browser.pinFolders.first { $0.id == docs }?.color)
        XCTAssertEqual(inherited[one.id]?.last, true)
        XCTAssertEqual(inherited[home]?.first, true, "same color, separate folders")
        XCTAssertNil(inherited[four.id], "loose pin")

        browser.setPinFolderColor(docs, to: 5)
        browser.setPinFolderColor(docs, to: -1)
        browser.setPinFolderColor(docs, to: Spaces.colours.count)
        browser.setPinFolderColor(UUID(), to: 3)
        let nested = bands()
        XCTAssertEqual(nested[docs]?.color, 5)
        XCTAssertEqual(nested[two.id]?.folder, docs)
        XCTAssertEqual(nested[one.id]?.folder, work, "the parent's own rows resume its color")
        XCTAssertEqual(nested[one.id]?.first, true)
        XCTAssertEqual(described(browser), rows)
        browser.select(two)
        browser.setPinFolderFolded(work, true)
        XCTAssertNil(bands()[docs])
        XCTAssertEqual(bands()[two.id]?.folder, work, "only the visible ancestor tints the active pin")
        browser.select(four)
        XCTAssertEqual(bands()[work]?.last, true)
        browser.setPinFolderFolded(work, false)
        XCTAssertEqual(bands(), nested)
        browser.setPinFolderColor(docs, to: 0)
        XCTAssertEqual(bands(), inherited)
        browser.setPinFolderColor(work, to: 0)
        browser.setPinFolderColor(home, to: 0)
        XCTAssertEqual(browser.pinFolders, original)
        XCTAssertTrue(bands().isEmpty)
    }

    func testLiveFolderColorStopsAtTheLastPost() throws {
        let browser = makeBrowser()
        let item = FeedItem(id: UUID(), title: "Post", link: URL(string: "https://example.com/post")!)
        let live = PinFolder(id: UUID(), name: "News", feed: URL(string: "https://example.com/feed"), items: [item])
        PinFolders.set(browser.spaceID, [live], from: nil)
        browser.setPinFolderColor(live.id, to: 3)
        let pieces = PinFolderBand.pieces(browser.pinRowLines())
        XCTAssertEqual(pieces[live.id]?.last, false)
        XCTAssertEqual(pieces[item.id]?.color, 3)
        XCTAssertEqual(pieces[item.id]?.last, true)
        XCTAssertEqual(browser.pinFolders.first?.items, [item])
    }

    func testTheColumnDrawsTheFolders() async throws {
        let browser = makeBrowser()
        let (_, two, _, _) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        _ = browser.newPinFolder(named: "Inner", in: work, rename: false)
        SideBar.drawnPinLines = []
        let width = Double(browser.prefs.columnWidth)
        let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(width: width, height: 600))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        windows.append(window)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        let drawn = SideBar.drawnPinLines.map { "\($0[0]) \($0[1]) \($0[2])" }
        XCTAssertEqual(drawn, ["folder 0 Work", "folder 1 Inner", "pin 1 two", "pin 0 one", "pin 0 three", "pin 0 four"])
        XCTAssertFalse(window.isVisible, "never ordered in")
    }

    /// A folder's row is a tab row's height, normal and roomier, its
    /// title the size of a tab's.
    func testAFolderRowIsAsTallAsATabRow() async throws {
        let browser = makeBrowser()
        let (_, two, three, _) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        browser.movePin(three, into: work)
        let roomy = browser.prefs.roomyTabs
        defer { browser.prefs.roomyTabs = roomy }
        for on in [false, true] {
            browser.prefs.roomyTabs = on
            SideBar.drawnPinFrames = [:]
            let width = Double(browser.prefs.columnWidth)
            let host = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs).frame(width: width, height: 360))
            host.appearance = NSAppearance(named: .aqua)
            host.frame = NSRect(x: 0, y: 0, width: width, height: 360)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            windows.append(window)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            host.layoutSubtreeIfNeeded()
            let folder = try XCTUnwrap(SideBar.drawnPinFrames[work])
            let pin = try XCTUnwrap(SideBar.drawnPinFrames[two.id])
            XCTAssertEqual(folder.height, browser.prefs.sideRow, "roomier \(on)")
            XCTAssertEqual(folder.height, pin.height, "roomier \(on)")
            if let out = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"],
               let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: picture)
                try picture.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: out).appendingPathComponent("pin-folder-rows-\(on ? "roomier" : "normal").png"))
            }
            XCTAssertFalse(window.isVisible, "never ordered in")
        }
    }

    /// A folder's heading dragged in the column itself: out of the folder
    /// holding it to the top, before another folder, then into one. Mouse
    /// events straight to a borderless window far off every screen, never
    /// activated.
    func testAFolderIsMovedByDraggingItsHeading() async throws {
        let browser = makeBrowser()
        let (one, two, _, _) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        let docs = try XCTUnwrap(browser.newPinFolder(named: "Docs", in: work, rename: false))
        _ = try XCTUnwrap(browser.newPinFolder(named: "Home", holding: one, rename: false))
        XCTAssertEqual(described(browser), ["folder 0 Work", "folder 1 Docs", "pin 1 two", "folder 0 Home", "pin 1 one",
                                            "pin 0 three", "pin 0 four"])
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        // Ordered in far off every screen, as PinDragTests does: a window
        // never ordered in gets no drag. The app may not activate.
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        SideBar.drawnPinFrames = [:]
        try await Task.sleep(for: .milliseconds(300))
        // Where the rows' own space is in the window: the column's 10-point
        // inset, and the lines' tops as they were drawn.
        func line(_ id: UUID) throws -> CGRect { try XCTUnwrap(SideBar.drawnPinFrames[id]) }
        let row = browser.prefs.sideRow + 2
        let origin = try XCTUnwrap(SideBar.drawnPinTop)
        func at(_ y: CGFloat) -> NSPoint { NSPoint(x: 80, y: window.frame.height - (origin + y)) }

        // Docs, out of Work, over the pin "three" at the top: to the top.
        let docsAt = try line(docs).midY
        let threeAt = try line(three(browser)).midY
        try await drag(from: at(docsAt), through: [at(docsAt + row / 2), at(threeAt)], in: window)
        XCTAssertEqual(browser.pinFolders.first { $0.id == docs }?.parent ?? nil, nil, "out of Work")
        XCTAssertEqual(described(browser).filter { $0.hasPrefix("folder") }, ["folder 0 Work", "folder 0 Home", "folder 0 Docs"])

        // Docs again, to the top of Work's heading: before Work.
        try await Task.sleep(for: .milliseconds(300))
        let docsNow = try line(docs).midY
        let workTop = try line(work).minY + 3
        try await drag(from: at(docsNow), through: [at(docsNow - row / 2), at(workTop)], in: window)
        XCTAssertEqual(described(browser).filter { $0.hasPrefix("folder") }, ["folder 0 Docs", "folder 0 Work", "folder 0 Home"])

        // Home into Work, over the middle of its heading: nested.
        try await Task.sleep(for: .milliseconds(300))
        let homeAt = try line(browser.pinFolders.first { $0.name == "Home" }!.id).midY
        let workMid = try line(work).midY + 4
        try await drag(from: at(homeAt), through: [at(homeAt - row / 2), at(workMid)], in: window)
        XCTAssertEqual(browser.pinFolders.first { $0.name == "Home" }?.parent, work, "nested")
        XCTAssertFalse(window.isKeyWindow)
    }

    func testDragFoldedFolderBelowLastPinAndOpenItThere() async throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        let docs = try XCTUnwrap(browser.newPinFolder(named: "Docs", in: work, rename: false))
        browser.movePin(three, into: docs)
        browser.setPinFolderFolded(work, true)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 600),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        windows.append(window)
        SideBar.drawnPinFrames = [:]
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) })
        try await Task.sleep(for: .milliseconds(350))
        func at(_ id: UUID, _ offset: CGFloat = 0) throws -> NSPoint {
            let frame = try XCTUnwrap(SideBar.drawnPinFrames[id])
            let top = try XCTUnwrap(SideBar.drawnPinTop)
            return NSPoint(x: 80, y: window.frame.height - (top + frame.midY + offset))
        }
        try await drag(from: at(work), through: [at(one.id), at(four.id, 28)], in: window)
        XCTAssertEqual(described(browser), ["pin 0 one", "pin 0 four", "folder 0 Work"])
        let point = try at(work)
        try await send(.leftMouseDown, at: point, in: window)
        try await send(.leftMouseUp, at: point, in: window)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(described(browser), ["pin 0 one", "pin 0 four", "folder 0 Work",
                                            "folder 1 Docs", "pin 2 three", "pin 1 two"])
        XCTAssertEqual(browser.listedPins.map(\.title), ["one", "four", "three", "two"])

        // Persist the pin's id, not the tab id of the window where it moved.
        Disk.drain()
        let saved = try XCTUnwrap(PinFolders.read(Store.file("pin-folders.json"))[browser.spaceID])
        let defs = try XCTUnwrap(Pins.decode(Data(contentsOf: Store.file("pins.json")))?.bySpace[browser.spaceID])
        XCTAssertEqual(saved.first { $0.id == work }?.afterPin, try XCTUnwrap(four.pinID))
        XCTAssertEqual(PinTree.ordered(defs, folders: saved).map(\.title), ["one", "four", "three", "two"])
        XCTAssertEqual(defs.map(\.folder), [docs, work, nil, nil], "kept, and synced, folders first on every Mac")

        // Now between the same two pins, still open.
        try await drag(from: at(work), through: [at(four.id, -8)], in: window)
        XCTAssertEqual(described(browser), ["pin 0 one", "folder 0 Work", "folder 1 Docs",
                                            "pin 2 three", "pin 1 two", "pin 0 four"])
        XCTAssertEqual(browser.pinFolders.first { $0.id == work }?.afterPin, one.pinID)
    }

    func testFolderFollowsItsGapWhenPinsMoveOrDisappear() throws {
        let browser = makeBrowser()
        let (one, two, _, four) = try pinned(browser)
        let id = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        browser.movePinFolder(id, to: .init(parent: nil, pin: one.id, after: true))
        XCTAssertEqual(described(browser), ["pin 0 one", "folder 0 Work", "pin 1 two", "pin 0 three", "pin 0 four"])
        browser.movePin(four, into: nil, anchor: one.id, after: true)
        XCTAssertEqual(described(browser), ["pin 0 one", "pin 0 four", "folder 0 Work", "pin 1 two", "pin 0 three"])
        browser.unpin(four)
        XCTAssertEqual(browser.pinFolders.first?.afterPin, one.pinID)
        browser.movePin(one, into: id)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 1 one", "pin 0 three"])
        browser.undoMove()
        XCTAssertEqual(described(browser), ["pin 0 one", "folder 0 Work", "pin 1 two", "pin 0 three"])
    }

    private func three(_ browser: Browser) -> UUID {
        browser.listedPins.first { $0.title == "three" }!.id
    }

    private func drag(from start: NSPoint, through points: [NSPoint], in window: NSWindow) async throws {
        try await send(.leftMouseDown, at: start, in: window)
        var last = start
        for target in points {
            let steps = max(1, Int((hypot(target.x - last.x, target.y - last.y) / 12).rounded(.up)))
            for step in 1...steps {
                let f = CGFloat(step) / CGFloat(steps)
                try await send(.leftMouseDragged, at: NSPoint(x: last.x + (target.x - last.x) * f,
                                                            y: last.y + (target.y - last.y) * f), in: window)
            }
            last = target
        }
        try await Task.sleep(for: .milliseconds(120))
        try await send(.leftMouseUp, at: last, in: window)
        try await Task.sleep(for: .milliseconds(250))
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
    }

    /// #2911: a pin put right above a folder, wherever the folder stands.
    func testAPinGoesAboveAFolder() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        let home = try XCTUnwrap(browser.newPinFolder(named: "Home", rename: false))
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "folder 0 Home", "pin 0 one", "pin 0 three", "pin 0 four"])
        // Above the first, both folders before every pin.
        browser.movePin(three, to: PinTree.Place(folder: nil, before: work))
        XCTAssertEqual(described(browser), ["pin 0 three", "folder 0 Work", "pin 1 two", "folder 0 Home", "pin 0 one", "pin 0 four"])
        // Between the two, which share a gap.
        browser.movePin(four, to: PinTree.Place(folder: nil, before: home))
        XCTAssertEqual(described(browser), ["pin 0 three", "folder 0 Work", "pin 1 two", "pin 0 four", "folder 0 Home", "pin 0 one"])
        // Where it already is: nothing moves.
        browser.movePin(four, to: PinTree.Place(folder: nil, before: home))
        XCTAssertEqual(described(browser), ["pin 0 three", "folder 0 Work", "pin 1 two", "pin 0 four", "folder 0 Home", "pin 0 one"])
        // Out of a folder, above that folder.
        browser.movePin(two, to: PinTree.Place(folder: nil, before: work))
        XCTAssertEqual(described(browser), ["pin 0 three", "pin 0 two", "folder 0 Work", "pin 0 four", "folder 0 Home", "pin 0 one"])
        XCTAssertEqual(Pins.defs(browser.spaceID).filter { $0.listed == true }.count, 4)
        browser.undoMove()
        XCTAssertEqual(described(browser), ["pin 0 three", "folder 0 Work", "pin 1 two", "pin 0 four", "folder 0 Home", "pin 0 one"])
        _ = one
    }

    func testWithTheSwitchOffTheRowsAreFlat() throws {
        let browser = makeBrowser()
        let (_, two, _, _) = try pinned(browser)
        let work = browser.newPinFolder(named: "Work", holding: two, rename: false)
        XCTAssertNotNil(work)
        browser.prefs.pinFolders = false
        XCTAssertFalse(browser.showsPinFolderRows)
        // Kept for the switch, as tab groups are.
        XCTAssertEqual(two.pinFolder, work)
        XCTAssertEqual(Pins.defs(browser.spaceID).first { $0.id == two.pinID }?.folder, work)
    }

    /// Peek into folded folders (FolderPeek.swift): off unless turned on;
    /// on, a folded folder's own pages, the one looked at last first, and a
    /// click on one opens it with the folder left folded. Times are made up:
    /// no clock decides the order.
    func testAFoldedFoldersPeek() throws {
        let store = Store.settings
        let saved = store.object(forKey: "pins.folderPeek")
        defer { if let saved { store.set(saved, forKey: "pins.folderPeek") } else { store.removeObject(forKey: "pins.folderPeek") } }
        store.removeObject(forKey: "pins.folderPeek")
        XCTAssertFalse(Preferences().pinFolderPeek, "off unless turned on")
        XCTAssertNotNil(SettingsIndex.items.first { $0.id == "pins.folderPeek" })

        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        browser.movePin(two, into: work)
        browser.movePin(three, into: work)
        let inner = try XCTUnwrap(browser.newPinFolder(named: "Inner", in: work, rename: false))
        browser.movePin(four, into: inner)
        // Opened behind, never looked at: after the others, however new.
        let five = browser.open(URL(string: "https://five.example/")!, foreground: false)
        browser.pin(five, listed: true)
        browser.movePin(five, into: work)
        XCTAssertFalse(five.looked)
        browser.setPinFolderFolded(work, true)
        let t = Date(timeIntervalSinceReferenceDate: 0)
        three.touch(at: t)
        one.touch(at: t.addingTimeInterval(60))
        two.touch(at: t.addingTimeInterval(120))
        four.touch(at: t.addingTimeInterval(600))

        browser.prefs.pinFolderPeek = false
        XCTAssertTrue(browser.folderPeek(work).isEmpty, "off: nothing")
        XCTAssertEqual(FolderPeek.refusal(work, in: browser), "off")
        browser.prefs.pinFolderPeek = true
        XCTAssertEqual(browser.folderPeek(work).map(\.id), [two.id, one.id, three.id, five.id], "Work's own, not Inner's")
        XCTAssertEqual(FolderPeek.refusal(work, in: browser), "window not in front")

        // Opened from it: in front, Work still folded, the page under its heading.
        FolderPeek.open(three, in: browser)
        XCTAssertTrue(browser.active === three)
        XCTAssertEqual(browser.pinFolders.first { $0.id == work }?.collapsed, true)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 three"])
        XCTAssertEqual(browser.folderPeek(work).map(\.id), [three.id, two.id, one.id, five.id], "the page on screen first")

        browser.setPinFolderFolded(work, false)
        XCTAssertTrue(browser.folderPeek(work).isEmpty, "open: nothing to peek into")
        XCTAssertEqual(FolderPeek.refusal(work, in: browser), "not a folded folder")
        XCTAssertFalse(FolderPeek.isShown)
    }

    /// Open pins stay under a folded folder (#1603), in a real window's
    /// model: pins brought back from the last session stay folded away
    /// until opened; opened, they stay under the heading once you leave
    /// them; ⌘W (close) puts one back in, still in the folder, and the
    /// window is told so, only while the switch is on.
    func testAFoldedFolderKeepsTheOpenPinsInView() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        browser.movePin(two, into: work)
        browser.movePin(three, into: work)
        browser.setPinFolderFolded(work, true)
        browser.prefs.folderKeepsOpen = true
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 four"], "not opened since they came back")

        // Brought back, then opened, then left: still under the heading.
        browser.select(two)
        XCTAssertFalse(two.asleep)
        browser.select(four)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 0 four"])

        // ⌘W on it: back in the folder, still in it.
        browser.select(two)
        browser.close(two)
        XCTAssertTrue(two.asleep)
        XCTAssertNotEqual(browser.active?.id, two.id)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 four"])
        XCTAssertEqual(browser.pinFolders.first { $0.id == work }?.collapsed, true)
        XCTAssertEqual(two.pinFolder, work, "still in the folder")

        // The switch off: as before, only the page in front.
        browser.select(two)
        browser.select(three)
        browser.select(four)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 1 three", "pin 0 four"])
        browser.prefs.folderKeepsOpen = false
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 four"])

        // A pin put away out of sight tells the window, only with the
        // switch on: the same put-away says one thing more than with it off.
        var told = 0
        let hearing = browser.objectWillChange.sink { told += 1 }
        defer { hearing.cancel() }
        three.rest()
        let off = told
        browser.prefs.folderKeepsOpen = true
        told = 0
        two.rest()
        XCTAssertGreaterThan(told, off)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 four"])
    }

    /// Only the last used: several pins viewed in an open folder, then the
    /// folder folded, leave one, the one viewed last, and it stays when you
    /// go elsewhere. The others are still open, and back with the folder.
    func testAFoldedFolderKeepsOnlyThePinUsedLast() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        browser.movePin(two, into: work)
        browser.movePin(three, into: work)
        let was = (browser.prefs.folderKeepsOpen, browser.prefs.folderKeepsLast)
        defer { (browser.prefs.folderKeepsOpen, browser.prefs.folderKeepsLast) = was }
        browser.prefs.folderKeeps = .last
        for tab in [one, three, two] { browser.select(tab) }
        browser.setPinFolderFolded(work, true)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 0 four"], "on it")
        browser.select(four)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 two", "pin 0 four"], "left: still there")
        XCTAssertFalse(one.asleep)
        // ⌘W on it: folded away, and the one before it doesn't come up.
        browser.select(two)
        browser.close(two)
        browser.select(four)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 0 four"])
        browser.select(three)
        browser.select(four)
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 three", "pin 0 four"], "another one used")
        browser.prefs.folderKeeps = .all
        XCTAssertEqual(described(browser), ["folder 0 Work", "pin 1 one", "pin 1 three", "pin 0 four"])
    }

    /// ⌘W on a pin showing one of Search's own pages (History), with Pins
    /// stay on their site off: there is no page to let go of, but the pin
    /// goes back in its folded folder all the same, and comes out once
    /// opened again (#1603).
    func testAPinOnSearchsOwnPageGoesBackInOnCommandW() throws {
        let browser = makeBrowser()
        let (one, _, _, front) = try pinned(browser)
        browser.prefs.pinsGoHome = false
        browser.prefs.pinsPeek = false
        browser.prefs.folderKeepsOpen = true
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        browser.setPinFolderFolded(work, true)
        browser.select(one)
        one.show(InternalPage(.history))
        XCTAssertNil(one.address)
        browser.select(front)
        XCTAssertEqual(described(browser).first { $0.hasPrefix("pin 1") }, "pin 1 \(one.title)", "open, so in view")
        browser.select(one)
        browser.close(one)
        XCTAssertNotEqual(browser.active?.id, one.id)
        XCTAssertFalse(described(browser).contains { $0.hasPrefix("pin 1") }, "put away with ⌘W")
        browser.select(one)
        browser.select(front)
        XCTAssertTrue(described(browser).contains { $0.hasPrefix("pin 1") }, "opened again")
    }

    /// A pin never looked at stays so across a quit: the session says it
    /// (Session.Entry.unseen), only for it, and a session without the key,
    /// older or another version's, reads as before.
    func testAPinNeverLookedAtStaysSoInTheSession() throws {
        let entry = Session.Entry(url: "https://one.example/", title: "one", pin: "O", name: nil, home: nil, unseen: true)
        let data = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(Session.Entry.self, from: data).unseen, true)
        let plain = try JSONEncoder().encode(Session.Entry(url: "https://two.example/", title: "two", pin: nil, name: nil, home: nil))
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("unseen"), "not written for any other tab")
        let old = #"{"url":"https://three.example/","title":"three","pin":"T","touched":0}"#
        XCTAssertNil(try JSONDecoder().decode(Session.Entry.self, from: Data(old.utf8)).unseen)

        let tab = Search.Tab()
        tab.touch(at: Date(timeIntervalSinceReferenceDate: 0), looked: false)
        XCTAssertFalse(tab.looked, "a time kept for a pin never looked at is no look")
        tab.touch(at: Date(timeIntervalSinceReferenceDate: 60))
        XCTAssertTrue(tab.looked)
    }

    // MARK: - helpers

    private func described(_ browser: Browser) -> [String] {
        browser.pinRowLines().map { line in
            switch line {
            case .folder(let folder, let depth): "folder \(depth) \(folder.name)"
            case .pin(let tab, let depth): "pin \(depth) \(tab.title)"
            case .item(let item, _, let depth): "item \(depth) \(item.title)"
            }
        }
    }

    /// Four tabs pinned as rows, in order, and a tab in front after them.
    private func pinned(_ browser: Browser) throws -> (Search.Tab, Search.Tab, Search.Tab, Search.Tab) {
        let tabs = made
        XCTAssertEqual(tabs.count, 4)
        for tab in tabs { browser.pin(tab, listed: true) }
        browser.newTab()
        XCTAssertEqual(browser.listedPins.map(\.title), ["one", "two", "three", "four"])
        return (tabs[0], tabs[1], tabs[2], tabs[3])
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.pinFolders,
                        prefs.usesSpaces, prefs.sharesPins, prefs.pinFolderPeek)
        let kept = (prefs.folderKeepsOpen, prefs.pinsGoHome, prefs.pinsPeek, prefs.horizontalPinFolders)
        restorePreferences = {
            (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.pinFolders,
             prefs.usesSpaces, prefs.sharesPins, prefs.pinFolderPeek) = previous
            (prefs.folderKeepsOpen, prefs.pinsGoHome, prefs.pinsPeek, prefs.horizontalPinFolders) = kept
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.usesTabGroups = false
        browser.prefs.splitView = false
        browser.prefs.listsPins = true
        browser.prefs.pinFolders = true
        browser.prefs.horizontalPinFolders = false
        browser.prefs.sharesPins = false
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://\(word).example/")!, title: word)
            if let last = browser.tabs.last { made.append(last) }
        }
        return browser
    }

    func testDeleteFolderAndPinsRemovesSubtreeAndAllowsSingleReopen() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: two, rename: false))
        let docs = try XCTUnwrap(browser.newPinFolder(named: "Docs", in: work, rename: false))
        browser.movePin(three, into: work)
        browser.movePin(four, into: docs)
        let empty = try XCTUnwrap(browser.newPinFolder(named: "Empty", rename: false))

        XCTAssertTrue(browser.hasPins(inFolder: work))
        XCTAssertTrue(browser.hasPins(inFolder: docs))
        XCTAssertFalse(browser.hasPins(inFolder: empty))

        // Delete Folder and Pins removes the folder, nested subfolders, and all pins inside (#2006).
        browser.select(one)
        browser.deletePinFolder(work, deletingPins: true)
        XCTAssertFalse(browser.pinFolders.contains { $0.id == work || $0.id == docs })
        XCTAssertTrue(browser.pinFolders.contains { $0.id == empty })
        XCTAssertEqual(browser.listedPins.map(\.id), [one.id], "Only the pin outside the deleted folder remains")
        XCTAssertFalse(browser.tabs.contains { [two.id, three.id, four.id].contains($0.id) })
        XCTAssertEqual(Pins.defs(browser.spaceID).map(\.title), ["one"])

        // One ⇧⌘T brings all 3 deleted pins back as tabs.
        browser.reopen()
        let titles = Set(browser.tabs.compactMap { $0.address?.host() })
        XCTAssertTrue(titles.contains("two.example"))
        XCTAssertTrue(titles.contains("three.example"))
        XCTAssertTrue(titles.contains("four.example"))
    }

    func testHorizontalDropLooseTabUndoStaysListedRow() throws {
        let browser = makeBrowser()
        let (one, _, _, _) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        let loose = try XCTUnwrap(browser.open(URL(string: "https://loose.example")!, foreground: true))
        browser.prefs.sidebar = false
        browser.prefs.pinFolders = true
        browser.prefs.horizontalPinFolders = true

        let lines = try XCTUnwrap(browser.topPinLines)
        var frames: [UUID: CGRect] = [:]
        var x: CGFloat = 0
        for line in lines {
            frames[line.id] = CGRect(x: x, y: 0, width: line.stripWidth, height: 28)
            x += line.stripWidth + 6
        }
        let workFrame = try XCTUnwrap(frames[work])
        XCTAssertTrue(browser.landTopPin(loose, at: CGPoint(x: workFrame.midX, y: workFrame.midY), frames: frames))
        XCTAssertEqual(loose.pinFolder, work)
        XCTAssertTrue(loose.listed)

        browser.undoMove()
        XCTAssertTrue(loose.pin != nil && loose.listed, "Undo must not convert a newly filed loose tab into a square pin")
        XCTAssertNil(loose.pinFolder)
    }

    func testHorizontalDropPastLastPinMovesToEnd() throws {
        let browser = makeBrowser()
        let (one, two, three, four) = try pinned(browser)
        let work = try XCTUnwrap(browser.newPinFolder(named: "Work", holding: one, rename: false))
        for tab in [two, three, four] { browser.movePin(tab, into: nil) }
        browser.prefs.sidebar = false
        browser.prefs.pinFolders = true
        browser.prefs.horizontalPinFolders = true

        let lines = try XCTUnwrap(browser.topPinLines)
        var frames: [UUID: CGRect] = [:]
        var x: CGFloat = 0
        for line in lines {
            frames[line.id] = CGRect(x: x, y: 0, width: line.stripWidth, height: 28)
            x += line.stripWidth + 6
        }
        let lastFrame = try XCTUnwrap(frames[lines.last!.id])
        XCTAssertTrue(browser.landTopPin(two, at: CGPoint(x: lastFrame.maxX + 40, y: lastFrame.midY), frames: frames))
        XCTAssertEqual(browser.topPinLines?.compactMap { if case .pin(let t, _) = $0, t.pinFolder == nil { return t.id }; return nil },
                       [three.id, four.id, two.id])
        XCTAssertEqual(one.pinFolder, work)
    }
}
