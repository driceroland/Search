import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A click on the speaker a pinned square wears mutes its page and does
/// nothing else (idea 1328): in the pin grid and across the top, it used to
/// take the page from the pin you were on as well.
@MainActor
final class PinSpeakerClickTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        restore?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(200))
        try await super.tearDown()
    }

    func testThePinGridsSpeakerMutesWithoutTakingThePage() async throws {
        let (browser, playing) = pinned(3)
        let other = try XCTUnwrap(browser.tabs.last)
        browser.select(other)
        let window = try await show(SideBar(browser: browser, prefs: browser.prefs, onDrag: { _ in }),
                                    width: Metrics.side, height: 240)

        try await clickSpeaker(of: playing, in: window)
        XCTAssertTrue(playing.muted, "a click on the speaker mutes the page")
        XCTAssertEqual(browser.activeID, other.id, "and doesn't take the page from the pin you're on")
        try await clickSpeaker(of: playing, in: window)
        XCTAssertFalse(playing.muted, "another click unmutes it")
    }

    func testTheStripsSpeakerMutesWithoutTakingThePage() async throws {
        let (browser, playing) = pinned(3)
        browser.prefs.sidebar = false
        let window = try await show(TabBar(browser: browser), width: 900, height: Metrics.strip)

        try await clickSpeaker(of: playing, in: window)
        XCTAssertTrue(playing.muted, "a click on the speaker mutes the page")
        XCTAssertNotEqual(browser.activeID, playing.id, "and doesn't take the page from the tab you're on")
        try await clickSpeaker(of: playing, in: window)
        XCTAssertFalse(playing.muted, "another click unmutes it")
    }

    /// Same pin grid and real mute button as the normal launcher. No request
    /// leaves the test: changing the stored address never opens the page.
    func testMusicPinNoteIsStillTheSameMuteButton() async throws {
        let (browser, playing) = pinned(3)
        playing.setAddressOptimistically(try XCTUnwrap(URL(string: "https://music.vk.com/")))
        let other = try XCTUnwrap(browser.tabs.last)
        browser.select(other)
        let view = SideBar(browser: browser, prefs: browser.prefs, onDrag: { _ in })
            .environment(\.musicPinNotes, true).environment(\.musicPinMotion, false)
        let window = try await show(view, width: Metrics.side, height: 240)
        try await clickSpeaker(of: playing, in: window)
        XCTAssertTrue(playing.muted)
        XCTAssertEqual(browser.activeID, other.id)
        try await clickSpeaker(of: playing, in: window)
        XCTAssertFalse(playing.muted)
        XCTAssertEqual(browser.activeID, other.id)
    }

    // MARK: -

    /// Pins, the middle one playing sound, with another page on screen.
    private func pinned(_ count: Int) -> (Browser, Search.Tab) {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass)
        restore = { (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass) = before }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.sideWidth = Metrics.side
        prefs.glass = false

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let pins = (0..<count).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "about:blank#pin\(i)")!)
            tab.pin = ["M", "Y", "S", "P"][i]
            tab.pinID = UUID()
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        let playing = pins[1]
        let other = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
        other.setAddressOptimistically(URL(string: "about:blank#other")!)
        browser.prepare(other)
        browser.insert(other, at: count)
        browser.select(other)
        playing.noisy = true
        playing.muted = false
        return (browser, playing)
    }

    private func show<V: View>(_ view: V, width: CGFloat, height: CGFloat) async throws -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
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

    /// The speaker's own middle, drawn where the square is.
    private func clickSpeaker(of tab: Search.Tab, in window: NSWindow) async throws {
        let frame = try XCTUnwrap(CornerSpeaker.frames[tab.id], "the speaker was not drawn")
        try await click(NSPoint(x: frame.midX, y: window.frame.height - frame.midY), in: window)
    }

    private func click(_ point: NSPoint, in window: NSWindow) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1
            ))
            NSApp.postEvent(event, atStart: true)
            let queued = try XCTUnwrap(NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true))
            NSApp.sendEvent(queued)
            try await Task.sleep(for: .milliseconds(60))
        }
        try await Task.sleep(for: .milliseconds(300))
    }
}
