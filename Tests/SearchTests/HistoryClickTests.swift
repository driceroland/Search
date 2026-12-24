import AppKit
import SwiftUI
import XCTest
@testable import Search

/// ⌘-click on a page in History opens it in a tab behind the one listing it,
/// as Chrome's history does, and leaves the list open for the page after;
/// a plain click still goes to it in the tab the list is on. The clicks go
/// through NSApp, as a hand's do, so the ⌘ they carry is the one the row
/// reads (TabClick.flags), and hosted as OptionClickTests hosts the column.
@MainActor
final class HistoryClickTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        TabClick.forget()
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers {
            browser.window = nil
            browser.cancelTabEdit()
            browser.closeAll()
        }
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await super.tearDown()
    }

    func testCommandClickOpensThePageInATabBehind() async throws {
        let (browser, first) = try await listed()
        let window = try panel(browser)
        let before = browser.tabs.count

        let opened = try await clickRow(in: window, browser: browser, command: true)
        XCTAssertEqual(browser.tabs.count, before + 1, "a tab of its own")
        XCTAssertEqual(opened.address, first, "the page the row names")
        XCTAssertNotEqual(browser.active?.id, opened.id, "behind the list, not over it")
        XCTAssertEqual(browser.active?.page?.kind, .history, "History is still the page on screen")
    }

    func testShiftCommandClickOpensThePageInATabInFront() async throws {
        let (browser, first) = try await listed()
        let window = try panel(browser)
        let before = browser.tabs.count

        let opened = try await clickRow(in: window, browser: browser, command: true, shift: true)
        XCTAssertEqual(browser.tabs.count, before + 1, "a tab of its own")
        XCTAssertEqual(opened.address, first, "the page the row names")
        XCTAssertEqual(browser.active?.id, opened.id, "in front, as a link's ⇧⌘-click is")
    }

    func testPlainClickGoesToThePageItIsListedOn() async throws {
        let (browser, first) = try await listed()
        let window = try panel(browser)
        let before = browser.tabs.count

        _ = try await clickRow(in: window, browser: browser, command: false)
        XCTAssertEqual(browser.tabs.count, before, "no tab added")
        XCTAssertEqual(browser.active?.address, first, "the page, in the tab that listed it")
        XCTAssertNil(browser.pageTab(.history), "the list gave way to the page")
    }

    /// The check, where the site's mark is, picks the row and opens nothing;
    /// Delete then removes it, and only it.
    func testTheCheckPicksARowAndDeleteRemovesIt() async throws {
        let (browser, first) = try await listed()
        let window = try panel(browser)
        browser.window = window
        window.contentView?.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(listBounds(in: window), "the list of pages")
        // The first row, found from its top: a click on the day's name does
        // nothing, and the click after the row's would be the second row's.
        for y in stride(from: list.maxY - 10, through: list.minY + 10, by: -8) {
            try await click(NSPoint(x: list.minX + 24, y: y), in: window, command: false)
            if HistoryPickKeys.handlers.picked() { break }
        }
        XCTAssertTrue(HistoryPickKeys.handlers.picked(), "a row is picked")
        XCTAssertEqual(browser.active?.page?.kind, .history, "nothing opened")
        HistoryPickKeys.handlers.remove()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(browser.history.everything().count, 1, "one page gone")
        XCTAssertNotEqual(browser.history.everything().first?.url, first, "the one picked")
    }

    // MARK: - the panel under the hand

    /// A browser with History open on it, and two pages listed today.
    private func listed() async throws -> (Browser, URL) {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.recalling = true
        browser.select(try XCTUnwrap(browser.pageTab(.history), "History, in a tab"))
        let first = URL(string: "https://example.invalid/alpha")!
        let second = URL(string: "https://example.invalid/beta")!
        browser.history.take(first, title: "Alpha", count: 1, last: Date())
        browser.history.take(second, title: "Beta", count: 1, last: Date().addingTimeInterval(-60))
        // The file is read off the main thread, and a page taken while it
        // loads is kept until it has been: the panel's onAppear must find
        // them there, or it opens on a list with no rows.
        for _ in 0..<100 {
            if browser.history.everything().count == 2 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(browser.history.everything().count, 2, "both pages are listed")
        return (browser, first)
    }

    private func panel(_ browser: Browser) throws -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 600, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Flexible, so the hosting view fills the window: the card keeps its
        // own height, its list the 420 points it asks for.
        let host = NSHostingView(rootView: HistoryPanel(browser: browser)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 700)
        window.contentView = host
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        return window
    }

    /// Clicks down the list, top to bottom, until a row answers: the first
    /// is the page last seen, which is the one the assertions expect.
    @discardableResult
    private func clickRow(in window: NSWindow, browser: Browser, command: Bool, shift: Bool = false) async throws -> (id: UUID, address: URL?) {
        let before = browser.tabs.count
        let first = try XCTUnwrap(browser.history.everything().first?.url)
        // Inside the list, never the field above it, whose press waits for
        // the up in a tracking loop of its own.
        window.contentView?.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(listBounds(in: window), "the list of pages")
        for y in stride(from: list.maxY - 10, through: list.minY + 10, by: -8) {
            try await click(NSPoint(x: list.midX, y: y), in: window, command: command, shift: shift)
            if command, browser.tabs.count == before + 1 {
                let tab = try XCTUnwrap(browser.tabs.last { tab in tab.address == first }, "the row's page")
                return (tab.id, tab.address)
            }
            if !command, let active = browser.active, active.address == first { return (active.id, active.address) }
        }
        XCTFail("no history row was under the clicks")
        throw CocoaError(.fileNoSuchFile)
    }

    /// The tall scrolling list of pages, in the window's coordinates: the
    /// field's own scroll view, a line high, is not it.
    private func listBounds(in window: NSWindow) -> NSRect? {
        func all(_ view: NSView, _ into: inout [NSScrollView]) {
            if let scroll = view as? NSScrollView { into.append(scroll) }
            for sub in view.subviews { all(sub, &into) }
        }
        guard let host = window.contentView else { return nil }
        var scrolls: [NSScrollView] = []
        all(host, &scrolls)
        return scrolls
            .map { $0.convert($0.bounds, to: nil) }
            .filter { $0.height > 200 }
            .max { $0.height < $1.height }
    }

    /// Down and up, through NSApp as the hand's are, with ⌘ (and ⇧) on both or not.
    private func click(_ point: NSPoint, in window: NSWindow, command: Bool, shift: Bool = false) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: NSEvent.ModifierFlags(command ? [.command] : []).union(shift ? [.shift] : []),
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1
            ))
            NSApp.sendEvent(event)
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(120))
    }
}
