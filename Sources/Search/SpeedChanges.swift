import WebKit

// Changing a video's speed without the stall.
//
// While a video plays, WebKit asks the Mac for a large audio buffer, which
// lets the processor sleep longer. Each change of playbackRate then waits on
// that buffer, and the picture freezes for a moment (#2851). Turning the
// large buffer off costs energy, so it is off unless asked for, and off,
// WebKit's own choice is not touched.

enum SpeedChanges {
    static let key = "video.smoothSpeed"

    /// Settings › Browsing › Video › Auto-play › Smoother speed changes (uses more energy).
    @MainActor static var smooth = false

    private static let set = NSSelectorFromString("_setLowPowerVideoAudioBufferSizeEnabled:")

    /// Before a page's view is made, as FrameRate.apply.
    @MainActor static func apply(to preferences: WKPreferences) {
        guard smooth, preferences.responds(to: set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, false)
    }

    /// Whether the page asks for the large buffer, nil where this WebKit
    /// can't say.
    static func largeBuffer(_ preferences: WKPreferences) -> Bool? {
        let get = NSSelectorFromString("_lowPowerVideoAudioBufferSizeEnabled")
        guard preferences.responds(to: get) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(preferences.method(for: get), to: Getter.self)(preferences, get)
    }
}
