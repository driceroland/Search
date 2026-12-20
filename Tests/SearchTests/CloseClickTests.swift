import AppKit
import ObjectiveC
import SwiftUI
import XCTest
@testable import Search

/// A click on a tab's cross closes the tab and does nothing else: the tab's
/// own press (TabPress) and click (OneClick) under the cross stand back. The
/// window lets them hear the click the cross takes, so a click on another
/// tab's cross brought that tab forward before closing it, and a video
/// playing in the tab you were on floated out, as leaving it does
/// (idea 1233, #1783).
///
/// A tab is laid out as the row's are, a cross over its end, in a window off
/// every screen and all but transparent; the press and the release go
/// through the app, as a hand's do, so the window finds the cross itself.
@MainActor
final class CloseClickTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var originalIsActive: IMP?
    private var activationPolicy: NSApplication.ActivationPolicy?
    private var eventNumber = 300

    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool {
            true
        }
        override var canBecomeKey: Bool {
            true
        }
    }

    private final class Log {
        var heard: [String] = []
    }

    /// A tab: its press and its click, and a cross over its trailing end.
    private struct Tab: View {
        let log: Log
        let armed: Bool
        @State private var selectedOnPress = false

        var body: some View {
            HStack(spacing: 0) {
                Text("tab").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear
                    .frame(width: 15, height: 15)
                    .overlay {
                        CloseClick(armed: armed) { log.heard.append("close") }
                            .frame(width: 30, height: 28)
                    }
                    .padding(.trailing, 7)
            }
            .frame(width: 240, height: 32)
            .contentShape(Rectangle())
            .modifier(TabPress(enabled: true, active: false, selected: $selectedOnPress) { log.heard.append("press") })
            .modifier(OneClick(double: false) { log.heard.append("click") })
        }
    }

    override class func setUp() {
        // Before anything reads Store: run alone, the first test here read
        // the person's own Search folder and the world's check then failed.
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        try await super.setUp()
        let app = NSApplication.shared
        activationPolicy = app.activationPolicy()
        // Never .accessory and finishLaunching here: the clicks below then
        // brought the test run forward for real, over the person's own app,
        // and it stayed in front for every test after (DownloadLifecycleTests,
        // ExtensionPopupWindowTests: "the app came forward").
        app.setActivationPolicy(.prohibited)
        // Headless, NSApp.isActive stays false and AppKit holds the first
        // click back from an inactive app's window. Reported active until
        // tearDown.
        if let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive)) {
            originalIsActive = method_getImplementation(method)
            let alwaysActive: @convention(block) (AnyObject) -> Bool = { _ in true }
            method_setImplementation(method, imp_implementationWithBlock(alwaysActive))
        }
        _ = TabClick.watching
        TabClick.forget()
        CloseClick.pressed()
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        windows.removeAll()
        if let originalIsActive,
           let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive)) {
            method_setImplementation(method, originalIsActive)
            self.originalIsActive = nil
        }
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
            self.activationPolicy = nil
        }
        CloseClick.pressed()
        try await super.tearDown()
    }

    func testCrossClickClosesWithoutTheTabHearingIt() {
        let log = Log()
        let window = makeWindow(Tab(log: log, armed: true))
        log.heard = []
        // The cross's middle: 7 points in from the tab's end, 15 across.
        click(at: NSPoint(x: 240 - 7 - 7.5, y: 16), in: window)
        XCTAssertEqual(log.heard, ["close"], "the cross closes, and the tab under it is neither pressed nor clicked")
    }

    func testClickBesideTheCrossStillReachesTheTab() {
        let log = Log()
        let window = makeWindow(Tab(log: log, armed: true))
        click(at: NSPoint(x: 240 - 7 - 7.5, y: 16), in: window)
        XCTAssertTrue(log.heard.contains("close"))
        log.heard = []
        // Straight after, elsewhere on the tab: the cross's click is over.
        click(at: NSPoint(x: 40, y: 16), in: window)
        XCTAssertTrue(
            log.heard.contains("press") || log.heard.contains("click"),
            "the tab still answers a click on itself: \(log.heard)"
        )
        XCTAssertFalse(log.heard.contains("close"))
    }

    func testCrossNotShownLeavesTheClickToTheTab() {
        let log = Log()
        let window = makeWindow(Tab(log: log, armed: false))
        log.heard = []
        click(at: NSPoint(x: 240 - 7 - 7.5, y: 16), in: window)
        XCTAssertFalse(log.heard.contains("close"), "a cross not shown closes nothing")
        XCTAssertTrue(
            log.heard.contains("press") || log.heard.contains("click"),
            "the click is the tab's: \(log.heard)"
        )
    }

    /// What the tab's gestures ask, step by step.
    func testHoldsOnlyForTheCrossesOwnClick() {
        let cross = CloseClick.Cross(frame: NSRect(x: 0, y: 0, width: 30, height: 28))
        cross.armed = true
        var closed = 0
        cross.act = { closed += 1 }
        let t = ProcessInfo.processInfo.systemUptime
        let down = event(.leftMouseDown, at: NSPoint(x: 15, y: 14), time: t)
        let up = event(.leftMouseUp, at: NSPoint(x: 15, y: 14), time: t + 0.05)
        XCTAssertFalse(CloseClick.holds(down, now: t), "nothing taken yet")
        cross.mouseDown(with: down)
        XCTAssertTrue(CloseClick.holds(down, now: t), "its press")
        XCTAssertTrue(CloseClick.holds(nil, now: t + 0.02), "held down")
        cross.mouseUp(with: up)
        XCTAssertEqual(closed, 1)
        XCTAssertTrue(CloseClick.holds(up, now: t + 0.06), "its release, a moment after")
        XCTAssertFalse(CloseClick.holds(up, now: t + 0.5), "long after its release")
        let other = event(.leftMouseDown, at: NSPoint(x: 15, y: 14), time: t + 0.1)
        XCTAssertFalse(CloseClick.holds(other, now: t + 0.1), "another press is not its")
        CloseClick.pressed()
        XCTAssertFalse(CloseClick.holds(nil, now: t + 0.06), "a press elsewhere ends it")
    }

    // MARK: - harness

    private func makeWindow<V: View>(_ view: V) -> NSWindow {
        let window = KeyWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 240, height: 32),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        // Off every screen, and never in the way of the pointer: the events
        // are posted to it by number.
        window.alphaValue = 0.001
        window.ignoresMouseEvents = true
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 240, height: 32)
        window.contentView = host
        window.orderFrontRegardless()
        windows.append(window)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        // The first click on a window just ordered in only readies it.
        click(at: NSPoint(x: 40, y: 16), in: window)
        return window
    }

    private func event(
        _ type: NSEvent.EventType,
        at point: NSPoint,
        time: TimeInterval,
        window: NSWindow? = nil
    ) -> NSEvent {
        eventNumber += 1
        return NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: time,
            windowNumber: window?.windowNumber ?? 0,
            context: nil,
            eventNumber: eventNumber,
            clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        )!
    }

    /// A press and a release, through the app's queue: what the app takes
    /// from it is its current event while the window hands it on, as for a
    /// hand's click.
    private func click(at point: NSPoint, in window: NSWindow) {
        let t = ProcessInfo.processInfo.systemUptime
        for (offset, type) in [(0.0, NSEvent.EventType.leftMouseDown), (0.03, .leftMouseUp)] {
            NSApp.postEvent(event(type, at: point, time: t + offset, window: window), atStart: false)
            pump()
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.6))
        pump()
    }

    private func pump() {
        while let next = NSApp.nextEvent(
            matching: .any,
            until: Date(timeIntervalSinceNow: 0.05),
            inMode: .default,
            dequeue: true
        ) {
            NSApp.sendEvent(next)
        }
    }
}
