import AppKit
import ObjectiveC
import SwiftUI
import XCTest
@testable import Search

/// Double-clicking the top of the window zooms once instead of zooming and
/// immediately bouncing back, and double-clicking empty tab-row space opens a
/// new tab without also zooming the window.
///
/// Since idea 744 kept `window.isMovable = true` while hovering `DragStrip`,
/// AppKit's `NSThemeFrame` title bar double-click recognizer fires inside the
/// top 32 pt `titlebarRect` unless `DragStrip.Strip` claims the double-click
/// with its own `NSClickGestureRecognizer`.
@MainActor
final class DragStripDoubleClickTests: XCTestCase {
    private var windows: [TrackingWindow] = []
    private var eventNumber = 100
    private var originalIsActive: IMP?
    private var activationPolicy: NSApplication.ActivationPolicy?

    private final class TrackingWindow: NSWindow {
        var zoomCalls = 0
        private var simulatedZoomed = false

        override var isKeyWindow: Bool {
            true
        }
        override var isZoomed: Bool {
            simulatedZoomed
        }

        override func zoom(_ sender: Any?) {
            zoomCalls += 1
            simulatedZoomed.toggle()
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
        // Never .accessory and finishLaunching: the clicks then brought the
        // test run forward over the person's own app (see CloseClickTests).
        app.setActivationPolicy(.prohibited)
        // Under headless/locked-screen `swift test`, NSApp.isActive stays false
        // and AppKit skips title bar gesture recognizers. Temporarily report
        // active and restore in tearDown.
        if let method = class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive)) {
            originalIsActive = method_getImplementation(method)
            let alwaysActive: @convention(block) (AnyObject) -> Bool = { _ in true }
            method_setImplementation(method, imp_implementationWithBlock(alwaysActive))
        }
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
        try await super.tearDown()
    }

    func testDoubleClickInTitlebarZoomsOnceWhenMovable() async throws {
        let (window, _) = makeWindow(reserved: 0, trailing: 0, onDoubleClick: nil)
        sendDoubleClick(at: NSPoint(x: 400, y: window.frame.height - 10), in: window)

        XCTAssertEqual(window.zoomCalls, 1, "AppKit and DragStrip must not both zoom on one double-click")
        XCTAssertTrue(window.isZoomed, "window stays maximized after a single double-click")
        XCTAssertTrue(window.isMovable, "window remains movable for window managers")
    }

    func testDoubleClickWhenAlreadyZoomedRestoresOnce() async throws {
        let (window, _) = makeWindow(reserved: 0, trailing: 0, onDoubleClick: nil)
        window.zoom(nil)
        window.zoomCalls = 0
        XCTAssertTrue(window.isZoomed)

        sendDoubleClick(at: NSPoint(x: 400, y: window.frame.height - 10), in: window)

        XCTAssertEqual(window.zoomCalls, 1, "already-zoomed window must restore once, not bounce back")
        XCTAssertFalse(window.isZoomed, "window stays restored after double-clicking the top")
    }

    func testDoubleClickInEmptyTabRowOpensNewTabWithoutZooming() async throws {
        var opened = 0
        let (window, _) = makeWindow(reserved: 250, trailing: 80) { opened += 1 }
        sendDoubleClick(at: NSPoint(x: 400, y: window.frame.height - 20), in: window)

        XCTAssertEqual(opened, 1, "empty tab row opens a new tab on double-click")
        XCTAssertEqual(window.zoomCalls, 0, "empty tab row double-click must not also zoom the window")
    }

    func testDoubleClickAboveReservedTabsZoomsWithoutOpeningNewTab() async throws {
        var opened = 0
        let (window, _) = makeWindow(reserved: 300, trailing: 80, band: TabBar.band) { opened += 1 }
        sendDoubleClick(at: NSPoint(x: 150, y: window.frame.height - 6), in: window)

        XCTAssertEqual(opened, 0, "margin above tabs is title bar, not empty tab row")
        XCTAssertEqual(window.zoomCalls, 1, "margin above tabs zooms once")
    }

    func testDoubleClickBelowNativeTitlebarRectZoomsOnce() async throws {
        let (window, _) = makeWindow(reserved: 0, trailing: 0, onDoubleClick: nil)
        sendDoubleClick(at: NSPoint(x: 400, y: window.frame.height - 42), in: window)

        XCTAssertEqual(window.zoomCalls, 1, "lower part of the 52 pt strip zooms once")
        XCTAssertTrue(window.isZoomed)
    }

    /// Idea 1447: off (as built in), empty tab row opens a new tab; on, it
    /// does what the title bar does, as System Settings says.
    func testDecision() {
        typealias D = DragStrip.DoubleClick
        for system in [nil, "Maximize", "Minimize", "None"] {
            XCTAssertEqual(
                D.decide(onTabRow: true, likeTitleBar: false, system: system),
                .newTab,
                "\(system ?? "unset")"
            )
        }
        XCTAssertEqual(D.decide(onTabRow: true, likeTitleBar: true, system: nil), .zoom)
        XCTAssertEqual(D.decide(onTabRow: true, likeTitleBar: true, system: "Maximize"), .zoom)
        XCTAssertEqual(D.decide(onTabRow: true, likeTitleBar: true, system: "Minimize"), .minimize)
        XCTAssertEqual(D.decide(onTabRow: true, likeTitleBar: true, system: "None"), .nothing)
        // Off the tab row it is the title bar either way.
        for like in [false, true] {
            XCTAssertEqual(D.decide(onTabRow: false, likeTitleBar: like, system: nil), .zoom)
            XCTAssertEqual(D.decide(onTabRow: false, likeTitleBar: like, system: "Minimize"), .minimize)
            XCTAssertEqual(D.decide(onTabRow: false, likeTitleBar: like, system: "None"), .nothing)
        }
    }

    func testSwitchOffUnlessTurnedOn() {
        TestWorld.enter()
        let key = "tabs.doubleClickTitleBar"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        XCTAssertFalse(Preferences().tabRowDoubleClickLikeTitleBar)
        XCTAssertTrue(SettingsIndex.find("title bar").contains { $0.id == key })
        XCTAssertTrue(SettingsIndex.find("double click zoom").contains { $0.id == key })
    }

    func testEmptyTabRowActsAsTitleBarWhenTurnedOn() async throws {
        let prefs = Shared.prefs
        let was = prefs.tabRowDoubleClickLikeTitleBar
        prefs.tabRowDoubleClickLikeTitleBar = true
        defer { prefs.tabRowDoubleClickLikeTitleBar = was }
        var opened = 0
        let (window, strip) = makeWindow(reserved: 250, trailing: 80) { opened += 1 }
        strip.performDoubleClick(at: NSPoint(x: 400, y: 26))

        XCTAssertEqual(opened, 0, "turned on, empty tab row no longer opens a new tab")
        // Only Minimize and Do Nothing leave the window as it is: unset,
        // Maximize and Fill all zoom (DoubleClick.decide), as the title
        // bar does.
        let system = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")
        XCTAssertEqual(
            window.zoomCalls,
            system == "Minimize" || system == "None" ? 0 : 1,
            "it does what the title bar does"
        )
    }

    // MARK: - harness

    private func makeWindow(
        reserved: CGFloat,
        trailing: CGFloat,
        band: CGFloat? = nil,
        onDoubleClick: (() -> Void)?
    ) -> (TrackingWindow, DragStrip.Strip) {
        let window = TrackingWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        // Off every screen, and never in the way of the pointer: the
        // events are handed to it directly.
        window.alphaValue = 0.001
        window.ignoresMouseEvents = true
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.isMovable = true

        let strip = DragStrip.Strip(frame: NSRect(x: 0, y: 600 - 52, width: 800, height: 52))
        strip.reserved = reserved
        strip.trailing = trailing
        strip.band = band
        strip.onDoubleClick = onDoubleClick
        window.contentView?.addSubview(strip)

        // Match ContentView.dress + Lights.place: 52 pt titlebar container above contentView.
        if let close = window.standardWindowButton(.closeButton),
           let container = close.superview?.superview,
           let content = window.contentView,
           let frame = content.superview {
            var rect = container.frame
            rect.size.height = 52
            rect.origin.y = window.frame.height - 52
            container.frame = rect
            frame.addSubview(container, positioned: .above, relativeTo: content)
        }

        window.orderFrontRegardless()
        windows.append(window)

        // Prime event dispatch on the freshly ordered window.
        let t = ProcessInfo.processInfo.systemUptime
        send(.leftMouseDown, at: NSPoint(x: 400, y: 300), clicks: 1, time: t, in: window)
        send(.leftMouseUp, at: NSPoint(x: 400, y: 300), clicks: 1, time: t + 0.01, in: window)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.35))
        window.zoomCalls = 0
        return (window, strip)
    }

    private func sendDoubleClick(at point: NSPoint, in window: TrackingWindow) {
        let t = ProcessInfo.processInfo.systemUptime
        for clicks in [1, 2] {
            let offset = Double(clicks - 1) * 0.05
            send(.leftMouseDown, at: point, clicks: clicks, time: t + offset, in: window)
            send(.leftMouseUp, at: point, clicks: clicks, time: t + offset + 0.01, in: window)
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    }

    private func send(
        _ type: NSEvent.EventType,
        at point: NSPoint,
        clicks: Int,
        time: TimeInterval,
        in window: NSWindow
    ) {
        eventNumber += 1
        guard let event = NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: time,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: eventNumber,
            clickCount: clicks,
            pressure: type == .leftMouseUp ? 0 : 1
        ) else {
            return
        }
        window.sendEvent(event)
    }
}
