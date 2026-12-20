import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A click on a tab's speaker, now a corner on its mark, mutes the page and
/// does nothing else: in the column and across the top.
@MainActor
final class TabSpeakerClickTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        for browser in browsers {
            browser.closeAll()
        }
        CornerSpeaker.hovered = []
        restore?()
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(200))
        try await super.tearDown()
    }

    func testTheColumnsSpeakerMutesWithoutTakingThePage() async throws {
        let (browser, playing, other) = playingPair()
        let window = try await show(
            SideBar(browser: browser, prefs: browser.prefs, onDrag: { _ in }),
            width: Metrics.side,
            height: 240
        )
        // The window is never on screen: hover it from the outside, as a
        // real pointer would, just before the press.
        CornerSpeaker.hovered.insert(playing.id)

        try await clickSpeaker(of: playing, in: window)
        XCTAssertTrue(playing.muted, "a click on the speaker mutes the page")
        XCTAssertEqual(browser.activeID, other.id, "and doesn't take the page from the tab you're on")
        try await clickSpeaker(of: playing, in: window)
        XCTAssertFalse(playing.muted, "another click unmutes it")
    }

    func testTheStripsSpeakerMutesWithoutTakingThePage() async throws {
        let (browser, playing, other) = playingPair()
        browser.prefs.tabsLayout = .top
        let window = try await show(TabBar(browser: browser), width: 900, height: Metrics.strip)
        CornerSpeaker.hovered.insert(playing.id)

        try await clickSpeaker(of: playing, in: window)
        XCTAssertTrue(playing.muted, "a click on the speaker mutes the page")
        XCTAssertEqual(browser.activeID, other.id, "and doesn't take the page from the tab you're on")
        try await clickSpeaker(of: playing, in: window)
        XCTAssertFalse(playing.muted, "another click unmutes it")
    }

    // MARK: -

    /// Two normal tabs, the first playing sound, the second on screen.
    private func playingPair() -> (Browser, Search.Tab, Search.Tab) {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (
            prefs.sidebar,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.sideWidth,
            prefs.glass,
            prefs.tabsLayout
        )
        restore = {
            (
                prefs.sidebar,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.sideWidth,
                prefs.glass,
                prefs.tabsLayout
            ) = before
        }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.sideWidth = Metrics.side
        prefs.glass = false
        prefs.tabsLayout = .left

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let tabs = (0..<2).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "https://example.com/\(i)")!)
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        let playing = tabs[0], other = tabs[1]
        browser.select(other)
        playing.noisy = true
        playing.muted = false
        return (browser, playing, other)
    }

    private func show<V: View>(_ view: V, width: CGFloat, height: CGFloat) async throws -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ZStack {
            Palette.ground
            view
        })
        window.orderFrontRegardless()
        windows.append(window)
        try await Task.sleep(for: .milliseconds(600))
        return window
    }

    /// The speaker's own middle, drawn where the mark is.
    private func clickSpeaker(of tab: Search.Tab, in window: NSWindow) async throws {
        let frame = try XCTUnwrap(CornerSpeaker.frames[tab.id], "the speaker was not drawn")
        try await click(NSPoint(x: frame.midX, y: window.frame.height - frame.midY), in: window)
    }

    private func click(_ point: NSPoint, in window: NSWindow) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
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
            NSApp.postEvent(event, atStart: true)
            let queued = try XCTUnwrap(NSApp.nextEvent(
                matching: .any,
                until: .distantPast,
                inMode: .default,
                dequeue: true
            ))
            NSApp.sendEvent(queued)
            try await Task.sleep(for: .milliseconds(60))
        }
        try await Task.sleep(for: .milliseconds(300))
    }
}
