import AppKit
import Combine
import SwiftUI
import XCTest
@testable import Search

/// The column's edge and the side panel's handle, pulled: what they move
/// follows the pointer, and the setting is written once, when it is let go.
/// Written on every step, each one was a write to the settings and a change
/// heard by every window and everything in it.
@MainActor
final class ColumnDragTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?
    private var bag: Set<AnyCancellable> = []
    private var published = 0
    private var heard = 0
    private var written = 0

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        bag.removeAll()
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await settle()
        try await super.tearDown()
    }

    func testArcWidthTapsOnlyOnEnteringTheStop() {
        var taps = 0
        var detent = SideBar.ArcWidthDetent(start: 216)
        func pull(_ wanted: CGFloat) -> CGFloat { detent.width(wanted) { taps += 1 } }
        XCTAssertEqual(pull(227), 228)
        XCTAssertEqual(pull(230), 232)
        XCTAssertTrue(detent.accented)
        XCTAssertEqual(pull(234), 232)
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(pull(235), 232 + 4.0 / 3, accuracy: 0.0001)
        XCTAssertFalse(detent.accented)
        XCTAssertEqual(pull(234), 232)
        XCTAssertFalse(detent.accented) // No second accent while wavering.
        XCTAssertEqual(taps, 1)
        _ = pull(236)
        XCTAssertEqual(pull(234), 232)
        XCTAssertTrue(detent.accented)
        XCTAssertEqual(taps, 2)
    }

    func testArcWidthPickupAndShouldersStayContinuous() {
        for start: CGFloat in [227, 231, 232, 233, 237] {
            for direction: CGFloat in [-1, 1] {
                var detent = SideBar.ArcWidthDetent(start: start)
                var previous = detent.width(start) { XCTFail("No accent on pickup") }
                XCTAssertEqual(previous, start, accuracy: 0.0001)
                for step in 1...40 {
                    let wanted = start + direction * CGFloat(step) / 2
                    let next = detent.width(wanted) { if start == 232 { XCTFail("No tap on leaving") } }
                    XCTAssertGreaterThanOrEqual(direction * (next - previous), -0.0001)
                    XCTAssertLessThanOrEqual(abs(next - previous), 2.0 / 3 + 0.0001)
                    if start == 232 { XCTAssertFalse(detent.accented) }
                    previous = next
                }
            }
        }
    }

    func testArcEdgeSnapsOnEitherSideAndSavesOnRelease() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize) = saved }
        prefs.arcSidebar = true
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.pinSize = .compact
            prefs.sideWidth = 212
            let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
            browser.window = window
            try await settle()
            func point(_ width: CGFloat) -> NSPoint {
                NSPoint(x: side == .left ? width - 3 : 1000 - width + 3, y: 300)
            }
            try await send(.leftMouseDown, at: point(212), in: window)
            for x in [220, 226, 230, 233] {
                try await send(.leftMouseDragged, at: point(CGFloat(x)), in: window)
            }
            // The page is clipped while held. Its frame reaches beyond
            // the right edge until release (ContentView.make(room:after:)).
            XCTAssertEqual(try XCTUnwrap(browser.columnRows).width, 212, accuracy: 1)
            XCTAssertEqual(prefs.sideWidth, 212)
            try await send(.leftMouseUp, at: point(233), in: window)
            try await settle()
            XCTAssertEqual(prefs.sideWidth, 232)
            let page = try XCTUnwrap(pageFrame(in: window))
            XCTAssertEqual(side == .left ? page.minX : 1000 - page.maxX, 232, accuracy: 1)
            window.contentView = nil
        }
    }

    func testCompactArcFavouritesWrapWithNavigation() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.pinSize, prefs.addressPlace, prefs.extensionsAtTop,
                     prefs.hidesBack, prefs.hidesForward, prefs.hidesReload)
        defer {
            (prefs.arcSidebar, prefs.pinSize, prefs.addressPlace, prefs.extensionsAtTop,
             prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = saved
        }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        prefs.addressPlace = .side
        prefs.extensionsAtTop = false
        (prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = (false, false, false)
        var favourites: [Search.Tab] = []
        defer { for tab in favourites { browser.unpin(tab) } }
        for i in 0..<5 {
            browser.newTab()
            let tab = try XCTUnwrap(browser.tabs.last)
            tab.restore(url: try XCTUnwrap(URL(string: "about:blank#pin\(i)")), title: "Pin \(i)")
            browser.pin(tab)
            favourites.append(tab)
        }
        browser.newTab()
        let row = try XCTUnwrap(browser.active)
        row.restore(url: try XCTUnwrap(URL(string: "about:blank#row")), title: "Row")
        prefs.sideWidth = 176
        let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
        browser.window = window
        try await settle()
        func point(_ width: CGFloat) -> NSPoint {
            NSPoint(x: prefs.sidePosition == .left ? width - 3 : 1000 - width + 3, y: 300)
        }
        let start = try XCTUnwrap(SideBar.liveRows[row.id]).minY
        try await send(.leftMouseDown, at: point(176), in: window)
        // The tab below the five favourites should move by both rows at once.
        for width: CGFloat in [175, 173, 175, 176] {
            try await send(.leftMouseDragged, at: point(width), in: window)
            try await settle()
            let offset = try XCTUnwrap(SideBar.liveRows[row.id]).minY - start
            XCTAssertEqual(offset, width < 176 ? SideBar.helmRow + 55 : 0, accuracy: 1, "width \(width)")
        }
        try await send(.leftMouseUp, at: point(176), in: window)
    }

    func testColumnEdgeWritesItsWidthOnceAndThePageFollowsIt() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.sideWidth = Metrics.side
        let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
        browser.window = window
        try await settle()
        let start = prefs.sideWidth
        XCTAssertEqual(try XCTUnwrap(pageFrame(in: window)).minX, start, accuracy: 1, "The page starts where the column ends")
        count(browser)

        let y = window.frame.height / 2
        let grab = NSPoint(x: start - 3, y: y)
        let steps = 12
        try await send(.leftMouseDown, at: grab, in: window)
        for step in 1...steps {
            try await send(.leftMouseDragged, at: NSPoint(x: grab.x + CGFloat(step) * 4, y: y), in: window)
        }
        let moved = CGFloat(steps) * 4
        let held = try XCTUnwrap(pageFrame(in: window))
        print("column edge, \(steps) steps held: \(published) settings published, \(heard) window changes, \(written) defaults written")
        XCTAssertEqual(held.minX, start + moved, accuracy: 1, "The page follows the edge while it is held")
        XCTAssertEqual(published, 0, "Nothing about the settings is published while the edge is held")
        XCTAssertEqual(heard, 0, "Nor is the window told")
        XCTAssertEqual(prefs.sideWidth, start, "The setting waits for the edge to be let go")

        try await send(.leftMouseUp, at: NSPoint(x: grab.x + moved, y: y), in: window)
        try await settle()
        XCTAssertEqual(prefs.sideWidth, start + moved, accuracy: 1, "Let go, the width is kept")
        XCTAssertEqual(published, 1, "and published once")
        XCTAssertEqual(try XCTUnwrap(pageFrame(in: window)).minX, start + moved, accuracy: 1,
                       "The page stays where the edge was let go")
    }

    func testSidePanelHandleWritesItsWidthOnce() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.sidePanelWidth = Preferences.sidePanelStart
        let start = prefs.sidePanelWidth
        var live: [CGFloat?] = []
        let panel = SidePanelBeside(browser: browser, prefs: prefs, onLeft: false, card: true, width: start,
                                    onDrag: { live.append($0) })
        let window = makeWindow(root: panel, width: Metrics.cardGap + start, height: 500)
        try await settle()
        count(browser)

        // The handle is the card's gap, on the panel's left: pulled left, the
        // panel is wider.
        let grab = NSPoint(x: Metrics.cardGap / 2, y: 250)
        let steps = 10
        try await send(.leftMouseDown, at: grab, in: window)
        for step in 1...steps {
            try await send(.leftMouseDragged, at: NSPoint(x: grab.x - CGFloat(step) * 4, y: 250), in: window)
        }
        let moved = CGFloat(steps) * 4
        print("side panel handle, \(steps) steps held: \(published) settings published, \(heard) window changes, \(written) defaults written")
        XCTAssertEqual(live.last ?? nil, start + moved, "The width as drawn follows the handle")
        XCTAssertEqual(published, 0, "Nothing about the settings is published while the handle is held")
        XCTAssertEqual(prefs.sidePanelWidth, start, "The setting waits for the handle to be let go")

        try await send(.leftMouseUp, at: NSPoint(x: grab.x - moved, y: 250), in: window)
        try await settle()
        XCTAssertEqual(prefs.sidePanelWidth, start + moved, "Let go, the width is kept")
        XCTAssertEqual(published, 1, "and published once")
        XCTAssertNil(live.last ?? nil, "and the window goes back to the setting")
    }

    // MARK: - helpers

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.sidePanelWidth)
        restorePreferences = {
            (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.sidePanelWidth) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.splitView = false
        browser.prefs.sideHides = false
        browser.folded = false
        // The welcome would lie over the whole window.
        browser.welcoming = false
        // A tab with somewhere to be: a blank one stands the address field
        // over the page.
        browser.tabs.last?.restore(url: URL(string: "about:blank#one")!, title: "one")
        return browser
    }

    private func count(_ browser: Browser) {
        published = 0
        heard = 0
        written = 0
        browser.prefs.objectWillChange.sink { [weak self] in self?.published += 1 }.store(in: &bag)
        browser.objectWillChange.sink { [weak self] in self?.heard += 1 }.store(in: &bag)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in self?.written += 1 }.store(in: &bag)
    }

    private func makeWindow<V: View>(root: V, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    /// Where the page's stage is, in the window.
    private func pageFrame(in window: NSWindow) -> CGRect? {
        func find(_ view: NSView) -> NSView? {
            if view is StageView { return view }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        window.contentView?.layoutSubtreeIfNeeded()
        guard let root = window.contentView, let stage = find(root) else { return nil }
        return stage.convert(stage.bounds, to: nil)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(20))
    }
}
