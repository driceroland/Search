import AppKit
import SwiftUI

/// Off to another profile's space in full screen (SpaceSwipe.leave, and
/// ⌃1–⌃9 or the menu through Browser.goToSpace): the leaving column as a
/// picture, sliding out on Core Animation. The switch under it holds the
/// main thread 50–150 ms — AppKit and SwiftUI moving a live hosting view
/// between windows (Browsers.rehost) — and a glide stepped on the main
/// thread (SwipeGlide) stood still through it; the render server's spring
/// goes on. The real rows are parked out of sight under the picture the
/// same turn, so they never show as it moves away.
@MainActor
enum ColumnCarry {
    /// The picture under way, if one is.
    private static var overlay: CALayer?
    /// A picture on its way out, for the tests.
    static var sliding: Bool { overlay != nil }

    /// The column's picture put over it in `browser`'s slot and sprung out
    /// `step`'s way at `speed` points a second (the fingers', signed as the
    /// rows' offset; nil from rest). False, with nothing done, unless in
    /// full screen with the column out and motion allowed: the caller then
    /// carries the rows as before.
    static func start(_ browser: Browser, step: Int, speed: CGFloat?) -> Bool {
        let prefs = browser.prefs
        guard let window = browser.window, window.styleMask.contains(.fullScreen),
              prefs.sidebar, !browser.folded, !browser.peeking, !Motion.reduced,
              let slot = Browsers.slot(of: window), let layer = slot.layer,
              let view = slot.shown.first(where: { $0.browser === browser }) else { return false }
        let width = prefs.columnWidth
        let rect = NSRect(x: prefs.sidePosition == .right ? slot.bounds.maxX - width : 0, y: 0,
                          width: width, height: slot.bounds.height)
        let within = view.convert(rect, from: slot)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: within) else { return false }
        view.cacheDisplay(in: within, to: rep)
        guard let image = rep.cgImage else { return false }
        if let old = overlay { remove(old) }

        let picture = CALayer()
        picture.contents = image
        picture.contentsScale = window.backingScaleFactor
        picture.zPosition = 1000
        let spring = CASpringAnimation(keyPath: "position.x")
        spring.mass = 1
        spring.stiffness = 1156
        spring.damping = 68
        // In the spring's units, the distance a second, along the way it goes.
        spring.initialVelocity = (speed ?? 0) * CGFloat(-step) / width
        spring.duration = spring.settlingDuration
        // Left on the layer, which goes at its end: in a window off screen,
        // as the tests', the flush took it off at once.
        spring.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = rect
        layer.addSublayer(picture)
        let from = picture.position.x
        spring.fromValue = from
        spring.toValue = from - CGFloat(step) * width
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                if overlay === picture { remove(picture) }
            }
        }
        picture.position.x = from - CGFloat(step) * width
        picture.add(spring, forKey: "carry")
        CATransaction.commit()

        // The rows themselves out of sight under it, the same turn.
        SwipeGlide.pause()
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { browser.spaceSwipe = SpaceSwipe.parked(browser, step: step) }
        overlay = picture
        // On screen before the switch, a turn later, holds the main thread.
        CATransaction.flush()
        return true
    }

    /// The picture taken down if it is in `slot`: its window closing.
    static func cancel(in slot: WindowSlot) {
        guard let overlay, overlay.superlayer === slot.layer else { return }
        remove(overlay)
    }

    private static func remove(_ layer: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeFromSuperlayer()
        CATransaction.commit()
        if overlay === layer { overlay = nil }
    }
}
