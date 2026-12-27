import AppKit

/// A player's controls on Search's floating video, as Chrome's picture in
/// picture has them (#2848): a bar to seek with, the volume, ten seconds
/// either way, − putting the video back in its tab still playing, and ×
/// closing the window with it paused. Off unless asked for (Settings ›
/// Browsing › Video): the window is the picture and little else.
enum FloatPlayer {
    static let key = "float.player"

    /// What the page says of its video, for the controls.
    struct Playback {
        /// Nought to one.
        var through: Double
        var playing: Bool
        var canSkipAd: Bool
        /// Nil for a live stream, which has no end to seek towards.
        var timeline: MediaTimeline?
        /// Nought while muted.
        var volume: Double

        /// From the list `Isolate.controls` answers with.
        init?(_ found: Any?) {
            guard let state = found as? [Any], state.count == 6,
                  let through = state[0] as? Double,
                  let playing = state[1] as? Bool
            else { return nil }
            self.through = through
            self.playing = playing
            canSkipAd = state[2] as? Bool == true
            timeline = MediaTimeline(state[3] as? Double ?? 0, state[4] as? Double ?? 0)
            volume = state[5] as? Double ?? 1
        }
    }

    /// The row along the bottom of the window.
    struct Row: Equatable {
        var speaker, volume, seek, clock: NSRect
    }

    /// Clear of the bottom corners and edge, which resize the window (see
    /// Float.resizeHandle), of the buttons in the middle at the smallest size
    /// the window goes to, and of Skip Ad while it is up: the bar stops short
    /// of it, and the time, an ad's and not the video's, makes way.
    static func row(in bounds: NSRect, besideSkipAd: Bool) -> Row {
        let start: CGFloat = 112
        let end = bounds.width - (besideSkipAd ? 102 : 26)
        return Row(
            speaker: NSRect(x: 26, y: 10, width: 24, height: 24),
            volume: NSRect(x: 54, y: 12, width: 48, height: 20),
            seek: NSRect(x: start, y: 12, width: max(0, end - start), height: 20),
            clock: besideSkipAd ? .zero : NSRect(x: start, y: 32, width: 120, height: 14)
        )
    }
}

/// A thin bar with a handle to drag: where the video is, or how loud.
final class FloatTrack: NSView {
    /// Nought to one.
    var value: Double = 0 {
        didSet { if value != oldValue { needsDisplay = true } }
    }
    /// Each step of a drag, then once as it is let go.
    var onMove: ((Double) -> Void)?
    var onSettle: ((Double) -> Void)?
    /// While it is held, what the page answers is already out of date.
    private(set) var held = false

    private static let knob: CGFloat = 10
    private let name: String

    init(_ name: String) {
        self.name = name
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Where along a bar `width` wide a pointer at `x` is, the handle's
    /// middle under it.
    static func fraction(at x: CGFloat, width: CGFloat) -> Double {
        guard width > knob else { return 0 }
        return min(1, max(0, Double((x - knob / 2) / (width - knob))))
    }

    override func draw(_ dirty: NSRect) {
        let knob = Self.knob
        let x = (bounds.width - knob) * value
        let groove = NSRect(x: 0, y: bounds.midY - 1.5, width: bounds.width, height: 3)
        NSColor(white: 1, alpha: 0.3).setFill()
        NSBezierPath(roundedRect: groove, xRadius: 1.5, yRadius: 1.5).fill()
        NSColor(white: 1, alpha: 0.95).setFill()
        var filled = groove
        filled.size.width = x + knob / 2
        NSBezierPath(roundedRect: filled, xRadius: 1.5, yRadius: 1.5).fill()
        NSBezierPath(ovalIn: NSRect(x: x, y: bounds.midY - knob / 2, width: knob, height: knob)).fill()
    }

    // The window moves by its background, which a drag here is not.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        held = true
        follow(event)
    }

    override func mouseDragged(with event: NSEvent) { follow(event) }

    override func mouseUp(with event: NSEvent) {
        guard held else { return }
        follow(event)
        held = false
        onSettle?(value)
    }

    private func follow(_ event: NSEvent) {
        guard held else { return }
        value = Self.fraction(at: convert(event.locationInWindow, from: nil).x, width: bounds.width)
        onMove?(value)
    }

    // MARK: - VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityValue() -> Any? { "\(Int((value * 100).rounded()))%" }
    override func accessibilityPerformIncrement() -> Bool { step(0.05) }
    override func accessibilityPerformDecrement() -> Bool { step(-0.05) }

    private func step(_ by: Double) -> Bool {
        value = min(1, max(0, value + by))
        onMove?(value)
        onSettle?(value)
        return true
    }
}
