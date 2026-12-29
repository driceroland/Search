import AppKit
import SwiftUI

/// Empty tabs and native pages have no PageView to read a trackpad swipe.
/// Observe the page's events without taking scrolling away from its controls.
struct NativeBackSwipe: NSViewRepresentable {
    let browser: Browser
    let tab: Tab

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        if view.tab !== tab { view.stroke.reset() }
        view.browser = browser
        view.tab = tab
    }

    static func dismantleNSView(_ view: Surface, coordinator: ()) {
        view.stop()
    }

    final class Surface: NSView {
        weak var browser: Browser?
        weak var tab: Tab?
        var stroke = Stroke()
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseDown]) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.takes(event) == true }
                return taken ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            stroke.reset()
        }

        private func takes(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, let browser, let tab,
                  browser.canCloseWithBack(tab),
                  !isHiddenOrHasHiddenAncestor, !browser.peeking,
                  visibleRect.contains(convert(event.locationInWindow, from: nil)) else {
                stroke.reset()
                return false
            }
            if event.type == .otherMouseDown {
                guard event.buttonNumber == 3 else { return false }
                closeSoon(browser, tab)
                return true
            }
            guard event.momentumPhase.isEmpty else { return false }
            guard event.hasPreciseScrollingDeltas, Swipe.followsTheMac,
                  !event.modifierFlags.contains(.command) else {
                stroke.reset()
                return false
            }
            if event.phase == .began, Self.hasSidewaysScroll(at: event.locationInWindow, in: window) {
                stroke.reset()
                return false
            }
            if stroke.track(event.phase, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY) {
                closeSoon(browser, tab)
            }
            return false
        }

        private func closeSoon(_ browser: Browser, _ tab: Tab) {
            DispatchQueue.main.async { [weak browser, weak tab] in
                guard let browser, let tab else { return }
                browser.closeWithBack(tab)
            }
        }

        private static func hasSidewaysScroll(at point: NSPoint, in window: NSWindow) -> Bool {
            guard let content = window.contentView else { return false }
            let location = content.superview?.convert(point, from: nil) ?? point
            var hit = content.hitTest(location)
            while let view = hit {
                if view is NSTextView { return true }
                if let scroll = view as? NSScrollView, let document = scroll.documentView,
                   document.frame.width > scroll.contentView.bounds.width + 1 { return true }
                hit = view.superview
            }
            return false
        }
    }

    struct Stroke {
        private var distance: CGSize?

        mutating func reset() { distance = nil }

        mutating func track(_ phase: NSEvent.Phase, dx: CGFloat, dy: CGFloat) -> Bool {
            if phase == .began { distance = .zero }
            guard phase == .began || phase == .changed || phase == .ended,
                  var distance else {
                reset()
                return false
            }
            distance.width += dx
            distance.height += abs(dy)
            if phase == .ended {
                reset()
                return distance.width >= 70 && distance.width > 1.3 * distance.height
            }
            self.distance = distance
            return false
        }
    }
}
