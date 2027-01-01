import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Kept in the browser's row (Open in, or Open in another space), the small
/// window lets go of its page before the browser takes it, so its stage,
/// left behind in the closed window, can't take the page back (#2477).
@MainActor
final class LittleKeepTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    func testKeptTheClosedWindowHoldsNothingThatCouldTakeThePageBack() throws {
        let browser = Browser(record: WindowRecord())
        let tab = Tab()
        LittleWindow.show(tab, for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.holding(tab.id))
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        XCTAssertNotNil(window.contentView)

        little.keep(into: browser)

        XCTAssertNil(window.contentView, "the closed small window still holds its page stage")
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(browser.tabs.contains { $0 === tab })
        XCTAssertNil(LittleWindow.holding(tab.id))
    }

    /// The small window's page starts below the line drawn over it. In the
    /// browser's window there is no such line, whichever stage shows the
    /// page: Split View's, or the one with it off.
    func testKeptThePageStartsAtTheTopOfTheBrowsersWindow() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("the line lies over the page from macOS 26") }
        let prefs = Shared.prefs
        let saved = (prefs.splitView, prefs.glass, prefs.welcomed)
        // Closing, a small window keeps its place for the next one.
        let place = Store.settings.object(forKey: "little.frame")
        defer {
            (prefs.splitView, prefs.glass, prefs.welcomed) = saved
            Store.settings.set(place, forKey: "little.frame")
        }
        prefs.glass = true
        prefs.welcomed = true
        for split in [true, false] {
            for lifted in [false, true] {
                prefs.splitView = split
                try await keepFromUnderTheLine(lifted: lifted, "Split View \(split ? "on" : "off"), \(lifted ? "a tab" : "a link")")
            }
        }
    }

    /// A link's page kept in the row, or (`lifted`) a tab of the row, out
    /// in a small window and back.
    @available(macOS 26, *)
    private func keepFromUnderTheLine(lifted: Bool, _ setup: String) async throws {
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 640),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        let tab = Tab()
        defer {
            // Still out only if the test stopped short of keeping it.
            LittleWindow.holding(tab.id)?.close()
            ContentView.forget(browser)
            Browsers.discard(browser)
            window.contentView = nil
            window.close()
        }
        tab.restore(url: URL(string: "about:blank#kept")!, title: "Kept")
        _ = tab.wake()
        let web = tab.web
        if lifted {
            browser.receive(tab)
            try await settle(window) { web.window === window }
            XCTAssertTrue(web.window === window, "\(setup): the row's tab is on screen")
            browser.openInLittleWindow(tab)
        } else {
            LittleWindow.show(tab, for: browser, front: false)
        }
        let little = try XCTUnwrap(LittleWindow.holding(tab.id), setup)
        let small = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber), setup)
        try await settle(small) { web.window === small && web.obscuredContentInsets.top > 0 }
        XCTAssertTrue(web.window === small, "\(setup): the small window has the page")
        XCTAssertEqual(web.obscuredContentInsets.top, 34, "\(setup): in the small window, out from under its line")

        little.keep(into: browser)
        try await settle(window) { web.window === window && web.obscuredContentInsets.top == 0 }
        XCTAssertTrue(web.window === window, "\(setup): the browser's window has the page")
        XCTAssertEqual(web.obscuredContentInsets.top, 0, "\(setup): an empty strip above the page")
    }

    /// Lays the window out until `done`, for five seconds at most.
    private func settle(_ window: NSWindow, until done: () -> Bool) async throws {
        for _ in 0..<100 where !done() {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
