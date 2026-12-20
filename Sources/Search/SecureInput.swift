import AppKit
import Carbon.HIToolbox
import WebKit

/// Keeps macOS Secure Event Input from staying stuck on Search's process after
/// a password field loses focus or its web view is hidden, detached, or left
/// behind in another tab, Space, or off-screen automation room (#1911).
@MainActor
enum SecureInput {
    /// Resigns first responder if `view` (or a descendant) currently holds
    /// focus in its window, so WebKit runs `resignFirstResponder()` and
    /// balances its own Secure Event Input state before the view is hidden or
    /// detached.
    static func resign(_ view: NSView) {
        guard let window = view.window,
              let responder = window.firstResponder as? NSView,
              responder === view || responder.isDescendant(of: view) else {
            return
        }
        window.makeFirstResponder(nil)
    }

    /// Whether Search currently has a visible key window whose first
    /// responder can legitimately hold Secure Event Input: any focused web
    /// view in the key window (active app or not), or, while Search is the
    /// active app, a secure text field (or its field editor).
    static func mayNeedSecureInput(
        appActive: Bool? = nil,
        keyWindow: NSWindow? = nil
    ) -> Bool {
        let key = keyWindow ?? NSApp.keyWindow
        guard let window = key,
              window.isVisible,
              !window.isMiniaturized,
              let responder = window.firstResponder else {
            return false
        }
        if let view = responder as? NSView, let web = enclosingWebView(of: view) {
            // Never drain while any WKWebView is first responder in the key
            // window, regardless of alpha: StageView adds a not-yet-drawn page
            // at alpha 0 right when a tab switch schedules a release, and
            // WebKit won't re-enable Secure Event Input while it thinks it is
            // still enabled. Nor whether Search is the active app: the
            // floating video window can be key while Search is in the
            // background, and WebKit balances its own count there.
            return web.window === window
        }
        // A native secure field only needs it while Search is the active app.
        guard appActive ?? NSApp.isActive else {
            return false
        }
        if responder is NSSecureTextField {
            return true
        }
        if let text = responder as? NSTextView {
            return text.delegate is NSSecureTextField || NSStringFromClass(type(of: text)).contains("Secure")
        }
        return false
    }

    private static func enclosingWebView(of view: NSView) -> WKWebView? {
        var current: NSView? = view
        while let node = current {
            if let web = node as? WKWebView {
                return web
            }
            current = node.superview
        }
        return nil
    }

    /// Drains any leftover Secure Event Input refcount held by Search when no
    /// visible key responder can legitimately require it.
    /// `DisableSecureEventInput()` only decrements this process's own count
    /// (returning an error once this process is at zero), so another app's
    /// Secure Event Input is never touched.
    @discardableResult
    static func releaseIfUnfocused(
        appActive: Bool? = nil,
        keyWindow: NSWindow? = nil
    ) -> Int {
        guard !mayNeedSecureInput(appActive: appActive, keyWindow: keyWindow) else {
            return 0
        }
        return drain()
    }

    /// Schedules a check on the next main run-loop turn so AppKit and WebKit
    /// process their normal resign/detach transitions before any leaked count
    /// is drained.
    static func scheduleRelease() {
        DispatchQueue.main.async {
            _ = releaseIfUnfocused()
        }
    }

    @discardableResult
    static func drain(limit: Int = 32) -> Int {
        var released = 0
        while released < limit, IsSecureEventInputEnabled(), DisableSecureEventInput() == noErr {
            released += 1
        }
        return released
    }
}
