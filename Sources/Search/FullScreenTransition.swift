import AppKit

/// Search's own way into and out of full screen: the window's own frame grows
/// to the screen or shrinks back, easing out, laid out as it goes, with no
/// picture of it. macOS's crossfade drew the window at its old and its new
/// size at once, every row shown twice for a moment. The Space still slides as before, and the willEnter, didEnter,
/// willExit and didExit notices still come, on AppKit's own timing.
@MainActor
final class FullScreenTransition: NSObject, NSWindowDelegate {
    /// The window's delegate before this one, SwiftUI's for its Window scene,
    /// none for the others: told all this one does not answer itself.
    /// Held, not weak: NSWindow notes what its delegate answers when it is
    /// set, and a message on that list with the one behind gone would reach
    /// this one alone and crash. It lives as long as the window, as this does.
    private var inner: NSWindowDelegate?
    /// The window's frame before full screen, where it goes back on leaving.
    private(set) var restoreFrame: NSRect?

    /// Under AppKit's own ~0.5 s, so didEnter and didExit find it there.
    static let zoomTime: TimeInterval = 0.4

    nonisolated(unsafe) private static var key: UInt8 = 0

    /// Puts a transition in as `window`'s delegate, the one there before
    /// kept behind it. Asked again it leaves the window as it is.
    static func adopt(_ window: NSWindow) {
        if window.delegate is FullScreenTransition { return }
        let transition = FullScreenTransition()
        transition.inner = window.delegate
        // The window holds its delegate weakly: the window keeps this alive.
        objc_setAssociatedObject(window, &key, transition, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.delegate = transition
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (inner?.responds(to: selector) ?? false)
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        if let inner, inner.responds(to: selector) { return inner }
        return super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        guard inner?.windowShouldClose?(window) ?? true else { return false }
        guard let browser = Browsers.browser(for: window) else { return true }
        return Tab.reviewMarkdownChanges(in: ([browser] + OneWindow.siblings(of: browser)).flatMap(\.tabsWithMarkdownDrafts))
    }

    func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? {
        restoreFrame = window.frame
        return [window]
    }

    func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenOn screen: NSScreen, withDuration duration: TimeInterval) {
        // Below the notch, where AppKit would otherwise move the window a
        // moment after it came in, the content seen to jump down.
        var frame = screen.frame
        frame.size.height -= screen.safeAreaInsets.top
        // The mask at the end: with .fullScreen in it the traffic lights are
        // no longer placed and AppKit moved the zoom button while still seen.
        // It sets a frame of its own, so the frame again after it.
        Self.zoom(window, to: frame, within: duration) {
            window.styleMask.insert(.fullScreen)
            window.setFrame(frame, display: true)
        }
    }

    func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? {
        // A window that came into full screen some other way (put back so at
        // launch) has no frame to go back to: macOS's own way out then.
        restoreFrame == nil ? nil : [window]
    }

    func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) {
        // Only asked when customWindowsToExitFullScreen had a frame to give.
        // Out of full screen at once, still the screen's size and laid out
        // for the window already (willExit), then it shrinks to where it was.
        let start = window.frame
        window.styleMask.remove(.fullScreen)
        window.setFrame(start, display: false)
        Self.zoom(window, to: restoreFrame ?? start, within: duration) {}
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        if window.styleMask.contains(.fullScreen) { window.styleMask.remove(.fullScreen) }
        if let restoreFrame { window.setFrame(restoreFrame, display: true) }
        window.alphaValue = 1
        inner?.windowDidFailToEnterFullScreen?(window)
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        window.alphaValue = 1
        inner?.windowDidFailToExitFullScreen?(window)
    }

    /// The window's frame animated to `frame`, easing out, ended before
    /// AppKit's own `duration` is up; `done` once it is there.
    static func zoom(_ window: NSWindow, to frame: NSRect, within duration: TimeInterval, done: @escaping () -> Void) {
        window.alphaValue = 1
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Motion.seconds(min(zoomTime, duration * 0.9))
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            window.animator().setFrame(frame, display: true)
        }, completionHandler: {
            MainActor.assumeIsolated { done() }
        })
    }
}
