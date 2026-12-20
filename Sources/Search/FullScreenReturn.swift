import AppKit
import WebKit

// Back to a page's full screen. A video, or a page that asked for full
// screen, is lent to WebKit's own full-screen window, in a Space of its own;
// the browser's window is left behind with WebKit's placeholder in it, the
// page blurred under "Click to Exit Full Screen". Left with ⌘Tab from the
// video and come back to with ⌘Tab, macOS made the browser's window key and
// showed its desktop: the placeholder, not the video (25 Nov 2026).
// Nothing of Search's fronts a window on coming back (the app's didBecomeActive
// watchers only note the time, put the launcher away and bring a floating
// video home), so the choice was the system's.
//
// Now the window that was key as the app was left is noted, if it is WebKit's
// full-screen window with a page still in it; coming back, if another window
// has been made key since, the full-screen window is made key and front again,
// and macOS goes to its Space. Nor when a click brought the app back: the
// click is where you meant to be, and on the placeholder it is how full
// screen is left.
//
// The same goes for any other way of landing on the placeholder (idea 1046,
// Drice's call, 29 Nov 2026): a swipe to the browser's Space, Mission
// Control, ⌘`, the Window menu or the Dock make the browser's window key, or
// bring its Space into view, while the tab in front of it has its page in
// WebKit's full-screen window: that window is made key and front, as when
// the tab is chosen again (`front`). Not when a mouse-down in the window made
// it key (a click on the placeholder ends full screen, as WebKit says; one on
// the tab's row brings the video by `front`, one on another tab ends it by
// Stage.release); not while the page is on its way in or out (Esc), so
// nothing comes back once it has left; not with Preferences.keepsWindow,
// whose window is meant to be used beside the video. The whole-window mode
// also skips the return. Otherwise, at most once in `gap`.
@MainActor
enum FullScreenReturn {
    /// WebKit's full-screen window, key as the app was left.
    private weak static var left: NSWindow?
    private static var watches: [NSObjectProtocol] = []
    /// When a full-screen window was last brought back on a landing.
    private static var lastBounce: TimeInterval = -.infinity
    /// The least time between two landings that bring the video back.
    static let gap: TimeInterval = 0.3

    static func start() {
        guard watches.isEmpty else {
            return
        }
        let center = NotificationCenter.default
        watches = [
            // Before the key window resigns, which it does as the app goes.
            center.addObserver(forName: NSApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { leaving(key: NSApp.keyWindow) }
            },
            // A turn later: AppKit hands out the key window as it activates.
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { back() } }
            },
            // A browser's window made key: by a click, or by a swipe, Mission
            // Control, ⌘`, the Window menu, the Dock. The click is read now,
            // while it is the event in hand; the rest a turn later, once
            // AppKit and WebKit have settled.
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let window = note.object as? NSWindow, Browsers.browser(for: window) != nil else {
                        return
                    }
                    let clicked = mouseDown(in: window)
                    DispatchQueue.main.async { MainActor.assumeIsolated { landed(on: window, clicked: clicked) } }
                }
            },
            // The Space of a browser's window that is already key come into view.
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard NSApp.isActive,
                          let window = NSApp.keyWindow,
                          Browsers.browser(for: window) != nil else {
                        return
                    }
                    let clicked = mouseDown(in: window)
                    DispatchQueue.main.async { MainActor.assumeIsolated { landed(on: window, clicked: clicked) } }
                }
            },
        ]
    }

    /// Whether the event in hand is a mouse-down in `window`, just now: a
    /// click made it key. One left over from long ago is no click.
    static func mouseDown(in window: NSWindow) -> Bool {
        guard let event = NSApp.currentEvent,
              [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        else {
            return false
        }
        return event.window === window && ProcessInfo.processInfo.systemUptime - event.timestamp < 1
    }

    /// Landed on `window`, a browser's window now key: if the tab in front of
    /// it has its page in WebKit's full-screen window, that window key and
    /// front again (`landing`). Never in a test run.
    static func landed(on window: NSWindow, clicked: Bool) {
        guard !Store.testing,
              let browser = Browsers.browser(for: window),
              NSApp.keyWindow === window,
              let tab = browser.active
        else {
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard let full = landing(
            front: tab.built?.window,
            key: window,
            clicked: clicked,
            keepsWindow: browser.prefs.keepsWindow,
            fullScreenInWindow: browser.prefs.fullScreenInWindow && InWindowFullScreen.available,
            sinceLast: now - lastBounce,
            fills: holdsFullScreenPage
        )
        else {
            return
        }
        lastBounce = now
        full.makeKeyAndOrderFront(nil)
    }

    /// The window to go to on landing on a browser's window (`key`) whose
    /// tab in front has its page in `front`, or none: `front` must hold a
    /// page in full screen (`fills`, which a page on its way in or out
    /// doesn't), be on screen and not key already; and the landing must not
    /// be a click (`clicked`), the window not one kept beside the video
    /// (`keepsWindow`), and the last such return at least `gap` ago
    /// (`sinceLast`). Whole-window fullscreen skips the return.
    static func landing(
        front: NSWindow?,
        key: NSWindow?,
        clicked: Bool,
        keepsWindow: Bool,
        fullScreenInWindow: Bool = false,
        sinceLast: TimeInterval,
        fills: (NSWindow) -> Bool
    ) -> NSWindow? {
        guard !keepsWindow, !fullScreenInWindow, sinceLast >= gap else {
            return nil
        }
        return returning(left: front, key: key, clicked: clicked, fills: fills)
    }

    /// The app being left with `key` the key window.
    static func leaving(key: NSWindow?) {
        left = key.flatMap { holdsFullScreenPage($0) ? $0 : nil }
    }

    /// The app back: the full-screen window it was left from, key and front
    /// again. Never in a test run, whose windows stay off every screen.
    static func back() {
        defer { left = nil }
        guard !Store.testing,
              let window = returning(
                  left: left,
                  key: NSApp.keyWindow,
                  clicked: NSEvent.pressedMouseButtons != 0,
                  fills: holdsFullScreenPage
              )
        else {
            return
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// `tab`, the one on show in its browser's window, chosen there again —
    /// its row or its pin clicked, its number pressed — while its page is in
    /// WebKit's full-screen window: the window has only the placeholder of
    /// it, so that full-screen window is made key and front, and macOS goes
    /// to its Space (idea 1046). Before, the click opened the address over
    /// the placeholder, and a pin or a number did nothing. True if so, and
    /// the click is spent; false, with nothing done, for any other page, or
    /// pressed in the full-screen window itself. A test run never fronts.
    @discardableResult
    static func front(_ tab: Tab) -> Bool {
        guard let window = returning(
            left: tab.built?.window,
            key: NSApp.keyWindow,
            clicked: false,
            fills: holdsFullScreenPage
        )
        else {
            return false
        }
        if !Store.testing {
            window.makeKeyAndOrderFront(nil)
        }
        return true
    }

    /// The window to bring back to, or none to leave things as they are:
    /// `left`, the window key as the app was left, if it still holds a page in
    /// full screen (`fills`), is still on screen, and isn't already key; and
    /// the app wasn't brought back by a click (`clicked`).
    static func returning(
        left: NSWindow?,
        key: NSWindow?,
        clicked: Bool,
        fills: (NSWindow) -> Bool
    ) -> NSWindow? {
        guard !clicked, let left, left !== key, left.isVisible, fills(left) else {
            return nil
        }
        return left
    }

    /// Whether `window` is WebKit's full-screen window for a tab's page: the
    /// page is in it, not in its browser's window, and full screen.
    static func holdsFullScreenPage(_ window: NSWindow) -> Bool {
        Browsers.all.contains { browser in
            window !== browser.window && browser.tabs.contains { tab in
                guard let page = tab.built else {
                    return false
                }
                return page.window === window && page.fullscreenState == .inFullscreen
            }
        }
    }
}
