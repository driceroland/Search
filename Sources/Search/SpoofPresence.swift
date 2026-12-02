import AppKit
import WebKit

// Spoof Mode › Stay active (savannah): Teams, and pages like it, set you
// away after a few minutes with no pointer or key in the page. The page's
// script moves the pointer a little now and then (SpoofMode, stayActive),
// but those moves are the page's own, and a site may look past them. So
// while the Mac has been idle a while, the app moves the pointer into each
// spoofed page in the window in front itself, a move WebKit takes as the
// user's. Only the key window's: WebKit hands any other window's page a
// move only for its scroll bars (WebPage's handleMouseEvent), whatever the
// page is told about focus; there the page's own moves have to do. Never
// while you are using the Mac: your own moves already keep you active, and
// one from here would only get in the way of yours.

@MainActor
enum SpoofPresence {
    /// How often to look, and how long the Mac must have been idle first:
    /// well inside the five minutes after which Teams sets you away.
    static let every: TimeInterval = 60
    static let idleBefore: TimeInterval = 50

    /// How often the page's own script moves the pointer, in milliseconds.
    /// A test run asks for it sooner (Bench, spoof's nudgeEvery).
    static var scriptEvery = 45_000

    static var idleDetectionHosts: [String] {
        ["teams.microsoft.com", "teams.cloud.microsoft"] + (Store.testing ? ["127.0.0.1"] : [])
    }

    private static var timer: Timer?

    static func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: every, repeats: true) { _ in
            MainActor.assumeIsolated { tick() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Seconds since the last pointer move, click, scroll or key anywhere.
    static var idle: TimeInterval {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown,
                                    .leftMouseDragged, .flagsChanged]
        return types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }

    static func tick() {
        let store = SpoofStore.shared
        guard store.settings.stayActive, !store.sites.isEmpty, idle >= idleBefore else { return }
        for tab in SpoofStore.openTabs() {
            guard let web = tab.built, web.window?.isKeyWindow == true, store.applies(to: web.url ?? tab.pageAddress) else { continue }
            nudge(web)
        }
    }

    /// A pointer move over the middle of the page, handed to WebKit as the
    /// window would hand it one. Whether anything took it.
    @discardableResult
    static func nudge(_ web: WKWebView) -> Bool {
        guard let window = web.window, web.bounds.width > 2, web.bounds.height > 2 else { return false }
        let x = web.bounds.midX + .random(in: -8...8)
        let y = web.bounds.midY + .random(in: -8...8)
        let point = web.convert(NSPoint(x: x, y: y), to: nil)
        guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 0, pressure: 0) else { return false }
        // Where AppKit sends a move: to the owner of each of the page's
        // tracking areas that asked for one. WebKit's own is not the view,
        // which drops a move handed to it directly (see Bench's pointer,
        // and PageView's PointerGate, which keeps a page under cover deaf).
        let moved = #selector(NSResponder.mouseMoved(with:))
        var sent = false
        for area in web.trackingAreas where area.options.contains(.mouseMoved) {
            guard let owner = area.owner as? NSObject, owner.responds(to: moved) else { continue }
            _ = owner.perform(moved, with: event)
            sent = true
        }
        return sent
    }
}
