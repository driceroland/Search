import AppKit

// The traffic lights, where a Mac app with a toolbar has them — set in from the
// corner and centred in the strip's height — without the toolbar.
//
// An empty toolbar is the public way to move them, and it was how this window
// did it. On macOS 26 a toolbar also rounds the window's corners almost twice
// as much: 31.5 points against 17.5 for a window without one, measured, and
// 17.5 is what Claude's window and the Finder have. So the window has no
// toolbar, and the three buttons are put where one would have put them, by
// hand — which is how Claude's own window does it. AppKit lays its title bar
// out again whenever it sees fit (a resize, full screen, the window becoming
// key), so every time it does, the buttons are put back.

@MainActor
final class Lights: NSObject {
    /// Where the close button's centre goes, from the window's top-left: where
    /// a unified toolbar put it, which Metrics.lights and sideLights are
    /// measured from. Down the strip's middle, however tall it is.
    // [savannah]: where a window without a toolbar has them, 16 in from the
    // edge as in other apps, not a toolbar's 26 (the row's gaps below give
    // back the same 10, see Metrics.lights and sideLights).
    // With the titles in the column, Sidebar sizing (experimental) may set
    // them elsewhere: their own two sliders, which are these while it is off.
    static var centre: CGPoint {
        let prefs = Shared.prefs
        guard prefs.sidebar, !prefs.iconColumn else { return CGPoint(x: homeX, y: Metrics.strip / 2) }
        return CGPoint(x: prefs.sidebarSize(.lightsLeft), y: prefs.sidebarSize(.lightsTop))
    }
    static let homeX: CGFloat = 16
    /// How much further right than at home the lights are set, for the
    /// column's first row to give the doors after them the same room
    /// (SideBar.lights).
    static var shift: CGFloat { centre.x - homeX }
    /// Stacked down the column of icons: its middle, as before.
    static let stackedX: CGFloat = 26

    private static var kept: [ObjectIdentifier: Lights] = [:]

    /// Starts looking after a window's lights, once. `moved` hears each time
    /// they have been put in place. Neither may hold the window: it is
    /// handed to `centreX`, so that a window closed for good is freed.
    /// `vertical`: the three one above the other, for a column too narrow
    /// to hold them side by side (the column of icons, Metrics.iconColumn).
    /// `drop`: how far the stacked three are carried down below where they
    /// stand, by the folded column coming out as a card a gap in from the
    /// window's top (see Fold.lightsInset); the band is made that much
    /// taller, so zoom is neither cut off nor out of reach under it. Asked
    /// once when the card starts floating and once when it docks, not on
    /// every frame of the slide, so the title bar isn't resized as it goes.
    static func keep(_ window: NSWindow, centreX: @escaping (NSWindow) -> CGFloat,
                     vertical: @escaping (NSWindow) -> Bool = { _ in false },
                     drop: @escaping (NSWindow) -> CGFloat = { _ in 0 }, moved: @escaping () -> Void) {
        // A freed window's entry goes, and with it the one a new window at
        // the same address would otherwise be taken for.
        kept = kept.filter { $0.value.window != nil }
        guard kept[ObjectIdentifier(window)] == nil else { return }
        kept[ObjectIdentifier(window)] = Lights(window, centreX: centreX, vertical: vertical, drop: drop, moved: moved)
    }

    static func refresh(_ window: NSWindow?) {
        guard let window else { return }
        kept[ObjectIdentifier(window)]?.place()
    }

    /// Puts the lights back only when something moved them. A page whose
    /// title changes every second asks for this each time, so it only looks.
    static func refreshIfMoved(_ window: NSWindow?) {
        guard let window, let lights = kept[ObjectIdentifier(window)], lights.misplaced() else { return }
        lights.place()
    }

    private weak var window: NSWindow?
    private let moved: () -> Void
    private let centreX: (NSWindow) -> CGFloat
    private let vertical: (NSWindow) -> Bool
    private let drop: (NSWindow) -> CGFloat
    private var placing = false
    /// A move heard while placing, to be looked at once the pass is over.
    /// Most are the pass's own, so a look follows nearly every pass that
    /// moves a button. But AppKit seems to lay the title bar out again
    /// inside a pass too: with a window manager sizing the window the moment
    /// it opens (OmniWM, for one), the zoom button was left where AppKit lays
    /// it out on about half of launches, and with that move dropped, nothing
    /// came after it to put the button right. The look is made on the next turn of the main loop, and
    /// a pass started by it may start only one more, so the two of them
    /// cannot go on taking the button from each other.
    private var heard = false
    private var retries = 0
    /// AppKit's own spacing between the three, read once from its first
    /// layout and kept. Read again on every pass, it was caught while AppKit
    /// was halfway through putting them back after a resize — one button
    /// moved, the next not yet — and the three closed up from 23 points apart
    /// to 13, on top of each other, a spacing each later pass then copied
    /// from the one before. Reproduced with ./bench resize, 23 Sep 2026.
    private let spacing: CGFloat

    private init(_ window: NSWindow, centreX: @escaping (NSWindow) -> CGFloat,
                 vertical: @escaping (NSWindow) -> Bool, drop: @escaping (NSWindow) -> CGFloat,
                 moved: @escaping () -> Void) {
        self.window = window
        self.centreX = centreX
        self.vertical = vertical
        self.drop = drop
        self.moved = moved
        let row = [NSWindow.ButtonType.closeButton, .miniaturizeButton].compactMap { window.standardWindowButton($0) }
        let measured = row.count == 2 ? row[1].frame.minX - row[0].frame.minX : 0
        spacing = (16...32).contains(measured) ? measured : 20
        super.init()
        let centre = NotificationCenter.default
        for name in [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.didExitFullScreenNotification, NSWindow.didChangeScreenNotification,
        ] {
            centre.addObserver(self, selector: #selector(place), name: name, object: window)
        }
        // The title bar's own views moving is the surest sign AppKit has just
        // laid them out again.
        let buttons = self.buttons
        if let bar = buttons.first?.superview, let container = bar.superview {
            for view in [container, bar] + buttons {
                view.postsFrameChangedNotifications = true
                centre.addObserver(self, selector: #selector(place), name: NSView.frameDidChangeNotification, object: view)
            }
        }
        place()
    }

    private var buttons: [NSButton] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window?.standardWindowButton($0) }
    }

    /// Whether `place` would move anything: the same arithmetic, changing nothing.
    private func misplaced() -> Bool {
        guard !placing, let window, !window.styleMask.contains(.fullScreen) else { return false }
        let buttons = self.buttons
        guard buttons.count == 3, let bar = buttons[0].superview, let container = bar.superview else { return false }
        if container.frame.height != band(window) || container.frame.maxY != window.frame.height { return true }
        for (index, button) in buttons.enumerated() where button.frame.origin != origin(of: button, at: index, in: bar, window) {
            return true
        }
        return false
    }

    /// How tall the title bar is: the strip's height, or, with the three
    /// stacked, as tall as they need, and as much again as the floating
    /// card carries them down (`drop`).
    private func band(_ window: NSWindow) -> CGFloat {
        // Set lower than the strip holds (Sidebar sizing), as tall as they need.
        vertical(window) ? Metrics.iconLights + drop(window) : max(Metrics.strip, Lights.centre.y + 12)
    }

    /// Where one button goes: along the row, or down the column, the
    /// spacing AppKit gave them either way.
    private func origin(of button: NSButton, at index: Int, in bar: NSView, _ window: NSWindow) -> NSPoint {
        let size = button.frame.size
        if vertical(window) {
            return NSPoint(x: centreX(window) - size.width / 2,
                           y: bar.bounds.height - (Lights.stackTop + CGFloat(index) * spacing) - size.height / 2)
        }
        return NSPoint(x: centreX(window) - size.width / 2 + CGFloat(index) * spacing,
                       y: bar.bounds.height - Lights.centre.y - size.height / 2)
    }

    /// The close button's centre from the top, with the three stacked.
    static let stackTop: CGFloat = 22

    @objc private func place() {
        if !placing { retries = 0 }
        placeOnce()
    }

    private func placeOnce() {
        if placing { heard = true; return }
        // Full screen keeps its title bar in a window of its own, laid out by
        // macOS; it is left to it.
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let buttons = self.buttons
        guard buttons.count == 3, let bar = buttons[0].superview, let container = bar.superview else { return }
        placing = true
        heard = false
        defer {
            placing = false
            if heard, retries < 2 {
                heard = false
                retries += 1
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.misplaced() else { return }
                    self.placeOnce()
                }
            }
        }

        // A title bar as tall as the strip, so the buttons can sit lower in it.
        let height = band(window)
        var frame = container.frame
        if frame.height != height || frame.maxY != window.frame.height {
            frame.size.height = height
            frame.origin.y = window.frame.height - height
            container.frame = frame
        }
        // Only the row moves; the spacing is AppKit's, from its first layout.
        for (index, button) in buttons.enumerated() {
            let origin = origin(of: button, at: index, in: bar, window)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
        moved()
    }
}
