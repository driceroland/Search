import AppKit

/// ⌘ and a mouse wheel's notch zoom the page, as ⌘+ and ⌘− do, with
/// Settings › Keyboard & Mouse › Zoom with ⌘ and the mouse wheel on (#2451).
/// Only a wheel that steps: a trackpad, or a mouse that scrolls smoothly,
/// sends precise deltas and phases, and pinches to zoom instead. ⌘ alone:
/// with ⇧, ⌥ or ⌃ too the notch goes to the page as before.
enum WheelZoom {
    /// What of a wheel event counts here, apart from NSEvent so a test can
    /// make one.
    struct Notch: Equatable {
        var command: Bool
        var otherModifiers: Bool
        var precise: Bool
        var phased: Bool
        var deltaY: CGFloat
    }

    /// One notch's step, as ⌘+ takes (Browser.zoom(by:)).
    static let step: CGFloat = 1.1

    /// The factor to zoom by, or nil when the notch is the page's.
    static func factor(_ notch: Notch, on: Bool) -> CGFloat? {
        guard on,
              notch.command,
              !notch.otherModifiers,
              !notch.precise,
              !notch.phased,
              notch.deltaY != 0 else {
            return nil
        }
        return notch.deltaY > 0 ? step : 1 / step
    }
}

extension NSEvent {
    var wheel: WheelZoom.Notch {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        return WheelZoom.Notch(
            command: flags.contains(.command),
            otherModifiers: !flags.intersection([.shift, .option, .control]).isEmpty,
            precise: hasPreciseScrollingDeltas,
            phased: phase != [] || momentumPhase != [],
            deltaY: scrollingDeltaY
        )
    }
}
