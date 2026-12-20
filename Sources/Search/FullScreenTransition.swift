import AppKit

/// The window's delegate in front of SwiftUI's, kept and forwarded to: it
/// asks about unsaved Markdown drafts before the window closes.
///
/// It once ran Search's own way into and out of full screen too, the window's
/// frame growing to the screen (#2081). The page could not lay itself out at
/// every step of that and caught up in jumps, torn for a frame, and macOS's
/// buttons went in one frame at the end. Full screen is macOS's own again: it
/// animates a picture of the window, so nothing is laid out half way.
/// FullScreenTransitionTests fails if a custom animation is answered again.
@MainActor
final class FullScreenTransition: NSObject, NSWindowDelegate {
    /// The window's delegate before this one, SwiftUI's for its Window scene,
    /// none for the others: told all this one does not answer itself.
    /// Held, not weak: NSWindow notes what its delegate answers when it is
    /// set, and a message on that list with the one behind gone would reach
    /// this one alone and crash. It lives as long as the window, as this does.
    private var inner: NSWindowDelegate?
    private nonisolated(unsafe) static var key: UInt8 = 0

    /// Puts a transition in as `window`'s delegate, the one there before
    /// kept behind it. Asked again it leaves the window as it is.
    static func adopt(_ window: NSWindow) {
        if window.delegate is FullScreenTransition {
            return
        }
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
        if let inner, inner.responds(to: selector) {
            return inner
        }
        return super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        guard inner?.windowShouldClose?(window) ?? true else {
            return false
        }
        guard let browser = Browsers.browser(for: window) else {
            return true
        }
        return Tab
            .reviewMarkdownChanges(in: ([browser] + OneWindow.siblings(of: browser)).flatMap(\.tabsWithMarkdownDrafts))
    }
}
