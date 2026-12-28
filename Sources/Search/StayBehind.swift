import AppKit

/// The browser's windows left behind the app a small window was opened
/// over (reported by email, idea 1834). Activated "alone" (idea 1675),
/// Search still brought its main window forward: macOS brings the main
/// window with the key one, the app that sent the link may activate Search
/// itself before the small window exists, and when Search isn't let in
/// front, the second ask (Links.comeForward) brought every window. So
/// once Search is in front, each browser window that was behind the app
/// you were in goes back under that app's front window, in the order it
/// had; the small window, alone, stays over it.
@MainActor
enum StayBehind {
    /// The app in front before Search, and when Search took over from it.
    private static var lastOther: pid_t?
    private static var becameActive: TimeInterval = 0
    private static var watching: [NSObjectProtocol] = []
    /// The app's window to go under while a small window comes in, and
    /// until when that is still being asked.
    private static var pending: (window: Int, until: TimeInterval)?

    /// How long after Search came in front a small window still counts as
    /// what brought it: the app sending a link may activate Search a moment
    /// before the window is made.
    static let window: TimeInterval = 1.5

    /// The app the last small window came over, and when: taken by the
    /// small window as it comes forward (LittleWindow.cameOver).
    private static var cameOver: (pid: pid_t, at: TimeInterval)?

    /// The app a small window coming forward now came over, if it just
    /// came: once, so a later one brought forward from inside Search
    /// doesn't take it.
    static func takeCameOver() -> pid_t? {
        defer { cameOver = nil }
        guard let cameOver, ProcessInfo.processInfo.systemUptime - cameOver.at < window else { return nil }
        return cameOver.pid
    }

    static func start() {
        guard watching.isEmpty else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        watching.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let pid = app?.processIdentifier else { return }
                if pid == own { becameActive = ProcessInfo.processInfo.systemUptime } else { lastOther = pid }
            }
        })
        watching.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { settle() }
        })
    }

    /// A small window is coming forward for a link from another app, or
    /// the address field from any app: note the window of the app it
    /// came over, to put the browser's windows back under once Search is
    /// in front (now, or when it gets there).
    static func smallWindowComing() {
        let now = ProcessInfo.processInfo.systemUptime
        guard let other = appInFront(now: now) else { return }
        // The app to hand the front back to once the small window closes.
        cameOver = (other, now)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let cover = frontWindow(of: other, in: list)
        else { return }
        pending = (cover, now + window)
        if NSApp.isActive { settle() }
        // Once more after the second ask (comeForward's, at 0.25 s), which
        // brings every window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { settle(last: true) }
    }

    /// The other app in front now, or the one Search took over from a
    /// moment ago; nil when Search was already the app in use.
    private static func appInFront(now: TimeInterval) -> pid_t? {
        let other = !NSApp.isActive
            ? NSWorkspace.shared.frontmostApplication?.processIdentifier
            : now - becameActive < window ? lastOther : nil
        return other == ProcessInfo.processInfo.processIdentifier ? nil : other
    }

    /// Whether a small window opened now comes over another app in full
    /// screen (see LittleWindow.make).
    static func overFullScreenApp() -> Bool {
        guard let other = appInFront(now: ProcessInfo.processInfo.systemUptime),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
              let cover = frontWindow(of: other, in: list),
              let info = list.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == cover }),
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return false }
        // The window list counts down from the first screen's top.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return NSScreen.screens.contains { screen in
            let whole = CGRect(x: screen.frame.minX, y: top - screen.frame.maxY,
                               width: screen.frame.width, height: screen.frame.height)
            return fillsScreen(frame, screen: whole, notch: screen.safeAreaInsets.top)
        }
    }

    /// A window over the whole of a screen, less the strip beside a notch,
    /// which macOS keeps out of a full-screen window. A window merely as
    /// large as that, with the Dock hidden, counts too: there the small
    /// window works the same.
    nonisolated static func fillsScreen(_ window: CGRect, screen: CGRect, notch: CGFloat) -> Bool {
        abs(window.minX - screen.minX) <= 1 && abs(window.maxX - screen.maxX) <= 1
            && abs(window.maxY - screen.maxY) <= 1
            && window.minY >= screen.minY - 1 && window.minY <= screen.minY + notch + 1
    }

    private static func settle(last: Bool = false) {
        guard let pending, ProcessInfo.processInfo.systemUptime < pending.until, NSApp.isActive else { return }
        // Done once the second ask is past: a window brought forward by
        // hand after that is left where it was brought.
        if last { self.pending = nil }
        let windows = NSApp.orderedWindows.filter {
            $0.isVisible && !$0.isMiniaturized && $0.isOnActiveSpace && Browsers.isBrowserWindow($0)
                && !$0.styleMask.contains(.fullScreen)
        }
        // Back first, so each lands just under the app's window above the
        // one put there before it: their order among themselves is kept.
        for window in windows.reversed() {
            window.order(.below, relativeTo: pending.window)
        }
    }

    /// The front window of the app with `pid` in a window list as
    /// CGWindowListCopyWindowInfo gives it, front first: a plain window
    /// (layer 0), not its menu bar items or panels above.
    nonisolated static func frontWindow(of pid: pid_t, in list: [[String: Any]]) -> Int? {
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue
            else { continue }
            return number
        }
        return nil
    }
}
