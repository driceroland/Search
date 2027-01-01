import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The downloads card stands by the button that can be seen. With Settings ›
/// Buttons at the top on, the column draws the doors at its foot as well as
/// up in the lights' row and hides whichever it isn't using; both buttons
/// heard the list being asked for, and the hidden one at the top won, so the
/// card hung from the column's top instead of its foot (#1350).
@MainActor
final class DownloadsAnchorTests: XCTestCase {
    private var window: NSWindow?
    private var browser: Browser?
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        browser?.downloadsHanging = false
        window?.contentView = nil
        window?.close()
        browser?.closeAll()
        restore?()
        window = nil
        browser = nil
        try await settle()
        try await super.tearDown()
    }

    func testCardStandsByTheFootWhenTheDoorsHaveNoRoomUp() async throws {
        let panel = try await hang(columnWidth: 250)
        let column = try XCTUnwrap(window)
        XCTAssertLessThan(panel.frame.midY, column.frame.midY,
                          "the doors are at the foot: the card hangs beside them, not from the top")
    }

    func testCardHangsFromTheDoorsUpWhenTheyFit() async throws {
        let panel = try await hang(columnWidth: 420)
        let column = try XCTUnwrap(window)
        XCTAssertGreaterThan(panel.frame.midY, column.frame.midY,
                             "the doors are up in the lights' row: the card hangs from them")
    }

    /// The list asked for with the column away, then the column slid out: the
    /// card moves beside the button once it is there.
    func testCardFollowsTheColumnSlidingOut() async throws {
        let panel = try await hang(columnWidth: 250, away: true)
        let window = try XCTUnwrap(window), browser = try XCTUnwrap(browser)
        XCTAssertGreaterThanOrEqual(panel.frame.minX + DownloadsFloat.nearGap, window.frame.minX, "whole, inside the window")
        let before = panel.frame.minX
        browser.peeking = true
        try await Task.sleep(for: .milliseconds(1100))
        XCTAssertGreaterThan(panel.frame.minX, before, "beside the button, now in sight")
    }

    /// The column as Fold slides it, without the rest of the window.
    private struct Sliding: View {
        @ObservedObject var browser: Browser
        let width: CGFloat

        var body: some View {
            SideBar(browser: browser, prefs: browser.prefs)
                .frame(width: width)
                .offset(x: browser.folded && !browser.peeking ? -width - 20 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hang(columnWidth: CGFloat, away: Bool = false) async throws -> NSWindow {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.doorsUp, prefs.alwaysShowsDownloads, prefs.downloadsOpening, prefs.sideWidth)
        restore = {
            (prefs.sidebar, prefs.doorsUp, prefs.alwaysShowsDownloads, prefs.downloadsOpening, prefs.sideWidth) = before
        }
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.prefs.sidebar = true
        browser.prefs.doorsUp = true
        browser.prefs.alwaysShowsDownloads = true
        browser.prefs.downloadsOpening = .popover
        browser.prefs.sideWidth = columnWidth
        if away { browser.folded = true }
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: away ? 900 : columnWidth, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = away
            ? NSHostingView(rootView: AnyView(Sliding(browser: browser, width: columnWidth)))
            : NSHostingView(rootView: AnyView(SideBar(browser: browser, prefs: browser.prefs)))
        window.orderFrontRegardless()
        self.window = window
        try await settle()
        browser.showDownloads()
        try await settle()
        return try XCTUnwrap(window.childWindows?.first, "the card must be showing")
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }
}
