import AppKit

/// A row carried near the top or bottom of a list longer than its room (or
/// the ends of the run across the top) scrolls the list that way, faster
/// the closer it is held to the edge and the longer it is held there.
///
/// The list under the hand when the row is picked up is the one scrolled:
/// AppKit's own scroll view, which SwiftUI's ScrollView is on the Mac. The
/// hand holding still sends no events, so after each step of scrolling the
/// drag is told again where the hand is (a drag event at the same spot), and
/// the drop mark follows the rows as they go by.
@MainActor
final class EdgeScroll: NSObject {
    static let shared = EdgeScroll()

    /// How near the edge it starts.
    static let zone: CGFloat = 44
    /// Points a second right at the edge, when it starts.
    static let fastest: CGFloat = 900
    /// Held at the edge it keeps gathering pace, up to this many times as
    /// fast, over this long: a long list crossed in one hold, not several.
    static let boost: CGFloat = 4
    static let gathering: TimeInterval = 1.6

    private weak var window: NSWindow?
    private weak var scroll: NSScrollView?
    /// Where the hand was at the drag's last event, in the window's space:
    /// read from the event rather than the mouse, so a drag sent by a test
    /// scrolls as a real one does.
    private var hand: CGPoint = .zero
    private var vertical = true
    /// Called once a frame the display draws, so each step lands on one
    /// (a timer of its own ran beside the screen's frames, and the rows
    /// went by in uneven jumps). A timer still where there is no screen,
    /// for a test's window far off every one.
    private var link: CADisplayLink?
    private var timer: Timer?
    private var last: CFTimeInterval?
    /// Points a second now, eased toward what the hand asks, so it neither
    /// jolts off nor stops dead.
    private var velocity: CGFloat = 0
    /// How long the hand has been held at this edge.
    private var held: TimeInterval = 0
    private var edge: CGFloat = 0
    /// What is left of a step smaller than a pixel, kept for the next.
    private var remainder: CGFloat = 0
    /// A step made since the drag was last told of a list at rest.
    private var behind = false
    /// Off the list for now: over the page, or over the pins.
    private var paused = false
    /// How far the rows have gone by under the hand since it picked one up,
    /// along the list: for a carry that counts in a space outside the
    /// scroll (the run across the top), which the hand's travel misses.
    private(set) var shift: CGFloat = 0

    /// Picked up: the list under the hand, if it scrolls that way.
    func begin(vertical: Bool) {
        stop()
        guard let (window, point) = Self.drag(), let content = window.contentView else { return }
        guard let scroll = Self.scrollView(at: point, in: content, vertical: vertical) else { return }
        self.window = window
        hand = point
        self.scroll = scroll
        self.vertical = vertical
        if window.screen != nil {
            let link = scroll.displayLink(target: self, selector: #selector(frame(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
                MainActor.assumeIsolated { EdgeScroll.shared.tick(at: CACurrentMediaTime()) }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    /// The hand moved, by the drag's own event; `paused` while it is off
    /// the list, over the page or the pins.
    func follow(paused: Bool) {
        guard scroll != nil else { return }
        self.paused = paused
        if let (window, point) = Self.drag(), window === self.window { hand = point }
    }

    /// A test's drag, sent straight to its window, is no event of the
    /// app's: where its hand is, in the window's space (TabDrag.testPointer).
    static var testHand: (NSWindow, CGPoint)?

    private static func drag() -> (NSWindow, CGPoint)? {
        if Store.testing, let testHand { return testHand }
        guard let event = NSApp.currentEvent, let window = event.window,
              event.type == .leftMouseDragged || event.type == .leftMouseDown else { return nil }
        return (window, event.locationInWindow)
    }

    /// Put down, called off, or gone.
    func stop() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        scroll = nil
        window = nil
        last = nil
        velocity = 0
        held = 0
        edge = 0
        remainder = 0
        shift = 0
        behind = false
        paused = false
    }

    @objc private func frame(_ link: CADisplayLink) {
        tick(at: link.targetTimestamp)
    }

    private func tick(at now: CFTimeInterval) {
        guard let window, let scroll, let document = scroll.documentView else { return stop() }
        // A release the drag never heard of (see CarryGuard) must not leave
        // the list scrolling by itself, telling it of a hand that is gone.
        guard Store.testing || NSEvent.pressedMouseButtons & 1 != 0 else { return stop() }
        // A frame missed is not made up for all at once.
        let elapsed = min(1.0 / 30, max(0, now - (last ?? now)))
        last = now
        let pull = paused ? 0 : Self.pull(hand: scroll.convert(hand, from: nil), in: scroll.bounds,
                                          vertical: vertical, flipped: scroll.isFlipped)
        // Held at the same edge it gathers pace; anywhere else it starts over.
        held = pull != 0 && pull.sign == edge.sign ? held + elapsed : 0
        edge = pull
        let gathered = 1 + (Self.boost - 1) * CGFloat(min(1, held / Self.gathering))
        let wanted = pull * Self.fastest * gathered
        // Quick to answer the hand, but over a few frames, not one.
        velocity += (wanted - velocity) * CGFloat(min(1, elapsed * 14))
        if pull == 0, abs(velocity) < 20 { velocity = 0 }
        guard velocity != 0 else { return }

        let clip = scroll.contentView
        let scale = window.backingScaleFactor
        // Whole pixels only, the rest kept: text stays crisp as it goes by.
        let exact = velocity * CGFloat(elapsed) + remainder
        let step = (exact * scale).rounded(.towardZero) / scale
        remainder = exact - step
        guard step != 0 else { return }
        // The document's own terms, which may run either way up.
        let upright: CGFloat = vertical && !document.isFlipped ? -1 : 1
        let toward = step * upright
        var bounds = clip.bounds
        if vertical { bounds.origin.y += toward } else { bounds.origin.x += toward }
        let origin = clip.constrainBoundsRect(bounds).origin
        let before = clip.bounds.origin
        guard origin != before else {
            // At the end: nothing gathered for when it turns back.
            velocity = 0
            remainder = 0
            // Told once more now that the last step is laid out: counted
            // from the rows as they were before it, the place it would land
            // stayed a row or two short of the end under a still hand.
            if behind { behind = false; tell(window) }
            return
        }
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
        let moved = vertical ? origin.y - before.y : origin.x - before.x
        shift += moved * upright
        behind = true
        tell(window)
    }

    /// The hand still, the rows gone by under it: the drag told again.
    private func tell(_ window: NSWindow) {
        if let event = NSEvent.mouseEvent(with: .leftMouseDragged, location: hand,
                                          modifierFlags: NSEvent.modifierFlags,
                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1) {
            window.sendEvent(event)
        }
    }

    /// How hard the hand pulls the list, from -1 (toward its start, held at
    /// that edge or past it) to 1 (toward its end), for the hand at `hand`
    /// in the scroll view's own space. Eased: barely at the zone's inner
    /// side, so it starts gently. Nothing outside the list across its
    /// width, so a row lifted out to the side, over the page, leaves it.
    static func pull(hand: CGPoint, in frame: CGRect, vertical: Bool, flipped: Bool) -> CGFloat {
        let across = vertical ? (frame.minX...frame.maxX) : (frame.minY...frame.maxY)
        guard across.contains(vertical ? hand.x : hand.y) else { return 0 }
        let along = vertical ? hand.y : hand.x
        let low = vertical ? frame.minY : frame.minX
        let high = vertical ? frame.maxY : frame.maxX
        let fromLow = along - low, fromHigh = high - along
        func strength(_ distance: CGFloat) -> CGFloat {
            let near = min(1, max(0, 1 - distance / zone))
            return near * near
        }
        // The start of a list is its top: the low edge in a flipped view.
        let atStart = vertical && !flipped ? fromHigh : fromLow
        let atEnd = vertical && !flipped ? fromLow : fromHigh
        if atStart < zone, atStart <= atEnd { return -strength(atStart) }
        if atEnd < zone { return strength(atEnd) }
        return 0
    }

    /// The innermost scroll view at `point` (the window's space) whose
    /// rows run past its room that way.
    private static func scrollView(at point: CGPoint, in view: NSView, vertical: Bool) -> NSScrollView? {
        guard !view.isHidden, view.convert(view.bounds, to: nil).contains(point) else { return nil }
        for sub in view.subviews.reversed() {
            if let found = scrollView(at: point, in: sub, vertical: vertical) { return found }
        }
        guard let scroll = view as? NSScrollView, let document = scroll.documentView else { return nil }
        let room = scroll.contentView.bounds.size
        return vertical ? (document.frame.height > room.height + 1 ? scroll : nil)
                        : (document.frame.width > room.width + 1 ? scroll : nil)
    }
}
