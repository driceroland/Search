import AppKit
import QuartzCore

// A mouse wheel's notches, glided. WebKit on the Mac moves a page the whole
// notch at once — 40 points a line, in one frame — where Chrome eases it over
// a few frames. A trackpad or a mouse that scrolls in points is smooth
// already and is left alone.
//
// On unless turned off in Settings › Keyboard & Mouse. Each notch is taken
// from the page and given back as small steps in points, driven on display
// vsync with a critically-damped spring so velocity ramps smoothly from zero,
// chains seamlessly across rapid notches, clamps frame-drop spikes on heavy
// pages, and settles cleanly without 1-pixel tail jitter (#1979). With ⌘, ⌃
// or ⌥ held — zooming, as maps and some pages do — the notch goes to the
// page as it came.

@MainActor
final class WheelGlide: NSObject {
    /// Settings › Keyboard & Mouse › Smooth scrolling with a mouse wheel.
    static var on = false

    /// What WebKit moves for one line of a notch (Scrollbar::pixelsPerLineStep).
    nonisolated static let line: CGFloat = 40
    /// Critically-damped spring time constant (τ = 1 / ω): peaks near τ and
    /// settles smoothly over ~220–250 ms, matching Chrome's wheel glide.
    nonisolated static let tau: CFTimeInterval = 0.042
    nonisolated static let minFrame: CFTimeInterval = 1.0 / 240
    /// Caps frame-drop spikes on media-heavy pages (e.g. Reddit) so a single
    /// main-thread hitch cannot dump most of a glide in one jump (#1979).
    nonisolated static let maxFrame: CFTimeInterval = 1.0 / 30

    /// Exact closed-form critically-damped spring (ζ = 1, ω = 1 / tau).
    struct Spring {
        var target = CGVector.zero
        var moved = CGVector.zero
        var velocity = CGVector.zero
        var done = CGVector.zero

        mutating func add(_ delta: CGVector) {
            if (target.dx - moved.dx) * delta.dx < 0 {
                target.dx = moved.dx
                velocity.dx = 0
            }
            if (target.dy - moved.dy) * delta.dy < 0 {
                target.dy = moved.dy
                velocity.dy = 0
            }
            target.dx += delta.dx
            target.dy += delta.dy
        }

        mutating func step(dt rawDt: CFTimeInterval) -> (delta: CGVector, settled: Bool) {
            let dt = min(max(WheelGlide.minFrame, rawDt), WheelGlide.maxFrame)
            let w = 1.0 / WheelGlide.tau
            let decay = exp(-w * dt)

            let dx0 = moved.dx - target.dx
            let cx = velocity.dx + w * dx0
            moved.dx = target.dx + (dx0 + cx * dt) * decay
            velocity.dx = (velocity.dx - w * cx * dt) * decay

            let dy0 = moved.dy - target.dy
            let cy = velocity.dy + w * dy0
            moved.dy = target.dy + (dy0 + cy * dt) * decay
            velocity.dy = (velocity.dy - w * cy * dt) * decay

            let settled = abs(target.dx - moved.dx) < 0.75 && abs(target.dy - moved.dy) < 0.75
                && abs(velocity.dx) < 15 && abs(velocity.dy) < 15
            if settled {
                moved = target
                velocity = .zero
            }

            let emit = CGVector(dx: moved.dx.rounded() - done.dx, dy: moved.dy.rounded() - done.dy)
            done.dx += emit.dx
            done.dy += emit.dy
            return (emit, settled)
        }
    }

    private weak var view: NSView?
    /// Where a made step goes: straight to what scrolls, past this glide.
    private let send: (NSEvent) -> Void
    /// The notch the steps are made from: its window, place and flags.
    private var template: CGEvent?
    private var spring = Spring()
    private var link: CADisplayLink?
    private var timer: Timer?
    private var last: CFTimeInterval = 0
    /// For the bench: steps sent since the last notch.
    private(set) var steps = 0

    init(_ view: NSView, send: @escaping (NSEvent) -> Void) {
        self.view = view
        self.send = send
    }

    /// Takes a mouse wheel's notch, or says no and leaves it to the page.
    func take(_ event: NSEvent) -> Bool {
        guard Self.on,
              !event.hasPreciseScrollingDeltas,
              event.phase == [],
              event.momentumPhase == [],
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let view,
              let cg = event.cgEvent?.copy()
        else {
            return false
        }
        let add = CGVector(dx: event.scrollingDeltaX * Self.line, dy: event.scrollingDeltaY * Self.line)
        guard add.dx != 0 || add.dy != 0 else {
            return false
        }
        // A made step must read as a step in points, from the same window
        // and place as the notch; a WebKit or a Mac that reads them some
        // other way gets its notches as they came.
        template = cg
        guard let check = make(0, 3),
              check.hasPreciseScrollingDeltas,
              check.scrollingDeltaY == 3,
              check.window === event.window,
              check.locationInWindow == event.locationInWindow
        else {
            template = nil
            return false
        }
        spring.add(add)
        steps = 0
        if link == nil, timer == nil {
            last = 0
            // In step with the screen (requesting 120 Hz on ProMotion displays);
            // a window on none, as a hidden probe's, is stepped by a timer instead.
            if view.window?.occlusionState.contains(.visible) == true {
                let link = view.displayLink(target: self, selector: #selector(frame(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                self.link = link
            } else {
                let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.frame(nil) }
                }
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
        }
        return true
    }

    /// Stops a glide, as when the page goes.
    func stop() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        last = 0
        spring = Spring()
    }

    @objc private func frame(_ sender: Any?) {
        let displayLink = sender as? CADisplayLink
        let now = displayLink?.timestamp ?? CACurrentMediaTime()
        let dt: CFTimeInterval
        if last == 0 {
            let nominal = displayLink.map { $0.targetTimestamp - $0.timestamp } ?? (1.0 / 120)
            dt = nominal > 0 ? nominal : (1.0 / 120)
        } else {
            dt = now - last
        }
        last = now

        let (step, settled) = spring.step(dt: dt)
        if step.dx != 0 || step.dy != 0, let event = make(step.dx, step.dy), view != nil {
            steps += 1
            send(event)
        }
        if settled || view == nil {
            stop()
        }
    }

    /// The notch made a step of dx, dy points, as a mouse that scrolls in
    /// points sends it. The point deltas go last: setting the line or fixed
    /// deltas after them clears what NSEvent reads.
    private func make(_ dx: CGFloat, _ dy: CGFloat) -> NSEvent? {
        guard let cg = template?.copy() else {
            return nil
        }
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(dy.sign == .minus ? -1 : dy == 0 ? 0 : 1))
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx.sign == .minus ? -1 : dx == 0 ? 0 : 1))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy) / 10)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx) / 10)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        return NSEvent(cgEvent: cg)
    }
}
