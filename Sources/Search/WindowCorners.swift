import AppKit

extension Browser {
    /// The window's own corners square (Preferences.squareFolded): from the
    /// moment ⌘S gives the page the column's room until the column is back,
    /// and not with the window filling the screen, where it has none.
    /// Never with ArcLook: the column comes out over the page as a card
    /// concentric with the window's round corner, which a square one breaks.
    var squareCorners: Bool {
        prefs.squareFolded && !prefs.arcLook && prefs.sidebar && !isPopup && !fullScreen && (folded || foldingAway)
    }
}

/// The window's own corners, squared while ⌘S has the column folded away and
/// the page reaches every edge of the window (Settings › Appearance › Window
/// › The column › Square window corners with the column folded away).
///
/// macOS has no public way to change them. AppKit's own `_setCornerRadius:`
/// does it, and the window server takes the new shape at once: about a tenth
/// of a millisecond a step, so the radius is walked there frame by frame
/// rather than jumped. Zero reads as "the system's own", so square is a
/// radius too small to see. A macOS without the call keeps its corners.
@MainActor
enum WindowCorners {
    /// Too small to see, and not zero, which AppKit reads as its default.
    private static let flat: Double = 0.01
    /// About as long as the column takes to go or come (Motion.fold).
    private static let duration: TimeInterval = 0.18

    private static let getter = NSSelectorFromString("_cornerRadius")
    private static let setter = NSSelectorFromString("_setCornerRadius:")
    private typealias Get = @convention(c) (AnyObject, Selector) -> Double
    private typealias Set = @convention(c) (AnyObject, Selector, Double) -> Void

    /// Each window's radius as macOS gave it, read before the first change.
    /// A closed window's stays behind: a number, and the same for any
    /// window that might later take its place.
    private static var natural: [ObjectIdentifier: Double] = [:]
    /// The radius macOS gives a window here, read once off the first window
    /// that has one: the page's card takes it less its gap, so the card's
    /// corner sits inside the window's on the same centre, as Arc's does.
    private static var measured: Double?
    static var systemCorner: Double {
        if let measured { return measured }
        for window in NSApp?.windows ?? [] where window.isVisible && window.responds(to: getter) {
            let r = natural[ObjectIdentifier(window)] ?? radius(of: window)
            if r > 1 { measured = r; return r }
        }
        return 16
    }

    /// The walk under way for each window.
    private static var walks: [ObjectIdentifier: Timer] = [:]

    /// Square or round, walked there unless `animated` is false or motion is
    /// reduced. Asked again for where it already is or is going, nothing new
    /// starts.
    static func set(_ window: NSWindow?, square: Bool, animated: Bool) {
        guard let window, window.responds(to: getter), window.responds(to: setter) else { return }
        let id = ObjectIdentifier(window)
        let now = radius(of: window)
        if natural[id] == nil {
            // Square already, and not by us: nothing to give back later.
            guard now > flat else { return }
            natural[id] = now
        }
        guard let round = natural[id] else { return }
        let target = square ? flat : round
        walks[id]?.invalidate()
        walks[id] = nil
        guard abs(now - target) > 0.001 else { return }
        guard animated, !Motion.reduced else {
            apply(target, to: window)
            return
        }
        let start = now
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak window] timer in
            MainActor.assumeIsolated {
                guard let window else { timer.invalidate(); return }
                let t = min(1, (ProcessInfo.processInfo.systemUptime - began) / duration)
                // Ease out: most of the way at once, as the column moves.
                let eased = 1 - pow(1 - t, 3)
                apply(start + (target - start) * eased, to: window)
                if t >= 1 {
                    timer.invalidate()
                    if walks[id] === timer { walks[id] = nil }
                }
            }
        }
        walks[id] = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// The radius AppKit has for the window now; 0 on a macOS without the call.
    static func radius(of window: NSWindow) -> Double {
        guard window.responds(to: getter) else { return 0 }
        return unsafeBitCast(window.method(for: getter), to: Get.self)(window, getter)
    }

    private static func apply(_ radius: Double, to window: NSWindow) {
        unsafeBitCast(window.method(for: setter), to: Set.self)(window, setter, radius)
    }
}
