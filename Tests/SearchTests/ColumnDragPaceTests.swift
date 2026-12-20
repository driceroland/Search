import AppKit
import Combine
import SwiftUI
import XCTest
@testable import Search

/// A row carried down the column: the tabs stay where they are until it is
/// let go, and the place it would take is shown by a ghost (Side.columnPlan).
/// Moved on every step, each crossing published the whole window: a drag
/// over ten rows published nineteen times and a step cost up to 20 ms where
/// a frame of a 120 Hz display is 8.3. Nothing is published now.
@MainActor
final class ColumnDragPaceTests: XCTestCase {
    private var browser: Browser?
    private var window: NSWindow?
    private var restore: (() -> Void)?
    private var activation: NSApplication.ActivationPolicy?
    private var bag: Set<AnyCancellable> = []
    private var published = 0

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        bag.removeAll()
        if let window {
            window.contentView = nil
            window.close()
        }
        browser?.closeAll()
        restore?()
        if let activation {
            NSApp.setActivationPolicy(activation)
        }
        window = nil
        browser = nil
        try await Task.sleep(for: .milliseconds(300))
        try await super.tearDown()
    }

    func testCarryingARowPublishesNothingUntilItIsLetGo() async throws {
        let browser = try make()
        let prefs = browser.prefs
        let order = browser.tabs.map(\.id)
        let row = prefs.sideRow + 2
        let x: CGFloat = 120
        var y = 820 - Metrics.strip - row * 20

        try send(.leftMouseDown, at: NSPoint(x: x, y: y), in: browser)
        // Picking it up selects it, which is the window's business, not the
        // carry's: from here the count is the carry's alone.
        published = 0
        let steps = 60
        for _ in 0..<steps {
            y += row * 10 / CGFloat(steps)
            try send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: browser)
        }
        XCTAssertEqual(published, 0, "The tabs are not told where the row is going, nor moved for it")
        XCTAssertEqual(browser.tabs.map(\.id), order, "They stay where they are while it is carried")

        try send(.leftMouseUp, at: NSPoint(x: x, y: y), in: browser)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertGreaterThan(published, 0, "Moved when the hand lets go")
        var after = order
        let moved = try XCTUnwrap(after.firstIndex(of: order[20]))
        after.remove(at: moved)
        after.insert(order[20], at: 10)
        XCTAssertEqual(browser.tabs.map(\.id), after, "It lands where it was shown it would")
    }

    func testCarryingAPairPublishesNothingEither() async throws {
        let browser = try make()
        browser.prefs.splitView = true
        let tabs = browser.tabs
        browser.pair(tabs[3], with: tabs[2], onLeft: false)
        try await Task.sleep(for: .milliseconds(400))
        let order = browser.tabs.map(\.id)
        let x: CGFloat = 120
        // Three rows down: two single ones and the pair, two lines tall.
        let row = browser.prefs.sideRow + 2
        var y = 820 - Metrics.strip - row * 3
        try send(.leftMouseDown, at: NSPoint(x: x, y: y), in: browser)
        published = 0
        for _ in 0..<6 {
            y -= row / 6
            try send(.leftMouseDragged, at: NSPoint(x: x, y: y), in: browser)
        }
        XCTAssertEqual(published, 0, "A pair is carried the same way, and moves nothing")
        XCTAssertEqual(browser.tabs.map(\.id), order, "Its tabs stay where they are while it is carried")
        try send(.leftMouseUp, at: NSPoint(x: x, y: y), in: browser)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(
            browser.tabs.map(\.id).prefix(5),
            [order[0], order[1], order[4], order[2], order[3]],
            "It lands a place on, both its tabs together"
        )
    }

    private func make() throws -> Browser {
        _ = NSApplication.shared
        activation = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (
            prefs.sidebar,
            prefs.sidePosition,
            prefs.usesTabGroups,
            prefs.splitView,
            prefs.listsPins,
            prefs.roomyTabs,
            prefs.sideHides
        )
        restore = {
            (
                prefs.sidebar,
                prefs.sidePosition,
                prefs.usesTabGroups,
                prefs.splitView,
                prefs.listsPins,
                prefs.roomyTabs,
                prefs.sideHides
            ) = before
        }
        prefs.sidebar = true
        prefs.sidePosition = .left
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.listsPins = false
        prefs.roomyTabs = false
        prefs.sideHides = false
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        for n in 0..<25 {
            if browser.tabs.last?.isBlank == false || browser.tabs.isEmpty {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(n)")!, title: "tab\(n)")
        }
        browser.select(browser.tabs[0])
        browser.welcoming = false
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1100, height: 820),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderFrontRegardless()
        self.window = window
        browser.window = window
        browser.objectWillChange.sink { [weak self] in
            self?.published += 1
        }.store(in: &bag)
        return browser
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in browser: Browser) throws {
        let window = try XCTUnwrap(browser.window)
        TabDrag.testPointer = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
    }
}
