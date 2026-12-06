import AppKit
import Combine

/// In full screen, moving the pointer to the top of the screen brings macOS's
/// menu bar and the bar with the window's buttons down over the window. With
/// the content running under the title bar, as it does here, they lay over
/// the strip of tabs and the bookmarks bar and covered them (idea 854).
/// Safari and Chrome push their bars down instead, by exactly what came down.
///
/// What came down is measured, not inferred: the bottom of the title bar's
/// container (the buttons' bar and its accessories), on the screen, against
/// the top of the window's content. In 1.0.17 the window's
/// contentLayoutRect stood in for it, kept moving by an accessory that stayed
/// a point tall even with the menu bar away; the menu bar's reveal did not
/// carry that rect with it the whole way, so the bars stayed under what came
/// down, and the accessory kept in full screen gave the title bar a ground
/// and room of its own, the grey strip seen taller than in 1.0.16 (idea 926).
/// The accessory now hides with the menu bar and only says, as it slides,
/// how far it is out (its revealAmount, which Chrome follows the same way),
/// and sits beside the window's buttons, where it adds no height to what
/// comes down (idea 934, see makeAccessory).
///
/// That is the bars' way by default. With Settings' No title bar in full
/// screen on, and the window's buttons already beside the tabs, there is
/// nothing in the bar worth bringing down: it is kept hidden, and the menu
/// bar comes down alone, as in Chrome, with nothing moving under it
/// (barAway).
@MainActor
final class FullScreenReveal: NSObject {
    private weak var window: NSWindow?
    private weak var browser: Browser?
    private var watch: NSKeyValueObservation?
    private var accessory: NSTitlebarAccessoryViewController?
    private var sliding = false
    private var moves: [NSObjectProtocol] = []
    private weak var watched: NSWindow?
    /// Settings asked for while the window is in full screen: the title bar
    /// goes, or comes back, without waiting for the pointer to go to the top.
    private var watchPrefs: AnyCancellable?

    /// The accessory's own word for how far the title bar is out in full
    /// screen, 0 to 1, changed at every step of the slide. Not in AppKit's
    /// headers; read only where it answers.
    private static let revealKey = "revealAmount"

    /// One reveal to a window, not to a view: a window in full screen handed
    /// to another browser (the profiles trading windows) takes that one's
    /// view, and a second reveal would put a second accessory in the title
    /// bar. The entry holds the reveal and not the window.
    private struct Entry { weak var window: NSWindow?; let reveal: FullScreenReveal }
    private static var kept: [ObjectIdentifier: Entry] = [:]

    /// The reveal for `window`, made on first ask. Asked again for another
    /// browser it lets the one that was in the window go with no inset, since
    /// nothing of it is left to be pushed down, and follows the new one.
    static func of(_ window: NSWindow, browser: Browser) -> FullScreenReveal {
        // A freed window's reveal still observes its accessory: let that go
        // with it, and with it the entry a new window at the same address
        // would otherwise be taken for.
        for (key, entry) in kept where entry.window == nil {
            entry.reveal.leaving()
            kept[key] = nil
        }
        if let reveal = kept[ObjectIdentifier(window)]?.reveal {
            // Unless another window's reveal follows it now: after a trade
            // the browser that left this window is in the other one.
            if let old = reveal.browser, old !== browser,
               !kept.values.contains(where: { $0.reveal !== reveal && $0.reveal.browser === old }) {
                old.revealInset = 0
            }
            reveal.browser = browser
            reveal.measure()
            return reveal
        }
        let reveal = FullScreenReveal(window: window, browser: browser)
        kept[ObjectIdentifier(window)] = Entry(window: window, reveal: reveal)
        return reveal
    }

    init(window: NSWindow, browser: Browser) {
        self.window = window
        self.browser = browser
        super.init()
        watch = window.observe(\.contentLayoutRect, options: [.new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.measure() }
        }
        // The two switches that decide whether the bar is there at all; the
        // other prefs say nothing of it. Their willChange comes before the
        // value, so the look is made on the next turn of the run loop.
        watchPrefs = browser.prefs.$titleBarAway
            .merge(with: browser.prefs.$lightsInFullScreen)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.measure() }
                }
            }
    }

    /// Entering full screen: the accessory goes in, so there is something in
    /// the title bar to say how far the reveal is out.
    func entering() {
        guard let window, accessory == nil else { return }
        let bar = Self.makeAccessory()
        window.addTitlebarAccessoryViewController(bar)
        accessory = bar
        if bar.responds(to: NSSelectorFromString(Self.revealKey)) {
            bar.addObserver(self, forKeyPath: Self.revealKey, options: [.new], context: nil)
            sliding = true
        }
        measure()
    }

    /// The accessory: nothing to see, and no room taken. At the bottom of
    /// the title bar, as it was until 1.0.18, AppKit gives an accessory a
    /// row of its own at least 36 points tall whatever its view says (macOS
    /// 26, measured: the title bar went from 32 points to 68, and so did
    /// the full-screen title bar's most), so the strip with the window's
    /// buttons came down that much taller than the menu bar and Safari's
    /// (idea 934). Beside the buttons, at the trailing end of their own
    /// row, a view of no width adds nothing, and the accessory still says how
    /// far the reveal is out. Away with the menu bar: nothing of the title
    /// bar stays on screen.
    static func makeAccessory() -> NSTitlebarAccessoryViewController {
        let bar = NSTitlebarAccessoryViewController()
        bar.view = NSView(frame: .zero)
        bar.layoutAttribute = .trailing
        bar.fullScreenMinHeight = 0
        return bar
    }

    /// Leaving it: out again, and nothing is kept for the reveal.
    func leaving() {
        if let accessory, sliding { accessory.removeObserver(self, forKeyPath: Self.revealKey) }
        sliding = false
        if let accessory, let window, let at = window.titlebarAccessoryViewControllers.firstIndex(of: accessory) {
            window.removeTitlebarAccessoryViewController(at: at)
        }
        accessory = nil
        follow(nil)
        browser?.revealInset = 0
        barAway()
    }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == Self.revealKey else { return }
        MainActor.assumeIsolated { measure() }
    }

    /// The title bar's container: the buttons' bar's parent, which holds the
    /// accessories too. In full screen it lives in a window of its own.
    private var container: NSView? {
        window?.standardWindowButton(.closeButton)?.superview?.superview
    }

    /// Settings › No title bar in full screen: with the window's buttons
    /// already beside the tabs, the bar macOS brings down for its own has
    /// nothing left to show, and it is hidden. Nothing of it is measured
    /// while it is away, so the tabs and the page keep their place and the
    /// menu bar comes down alone, as in Chrome. Out of full screen the
    /// window's own title bar is untouched.
    private func barAway() {
        guard let window, let bar = container else { return }
        let away = window.styleMask.contains(.fullScreen) && browser?.titleBarAway == true
        if bar.isHidden != away { bar.isHidden = away }
    }

    /// The window the title bar slides in, followed as it moves.
    private func follow(_ bar: NSWindow?) {
        guard bar !== watched else { return }
        for move in moves { NotificationCenter.default.removeObserver(move) }
        moves = []
        watched = bar
        guard let bar else { return }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            moves.append(NotificationCenter.default.addObserver(forName: name, object: bar, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.measure() }
            })
        }
    }

    func measure() {
        guard let window, let browser else { return }
        barAway()
        let full = window.styleMask.contains(.fullScreen)
        var inset: CGFloat = 0
        if full, let content = window.contentView, let bar = container, let barWindow = bar.window {
            if barWindow !== window { follow(barWindow) }
            let contentTop = window.convertToScreen(content.convert(content.bounds, to: nil)).maxY
            let barBottom = barWindow.convertToScreen(bar.convert(bar.bounds, to: nil)).minY
            let amount = sliding ? (accessory?.value(forKey: Self.revealKey) as? NSNumber).map { CGFloat($0.doubleValue) } : nil
            inset = FullScreenReveal.inset(
                fullScreen: true,
                shown: barWindow.isVisible && barWindow.alphaValue > 0.01 && !bar.isHiddenOrHasHiddenAncestor,
                revealAmount: amount,
                contentTop: contentTop,
                barBottom: barBottom)
        }
        // Set only when it moves: each set redraws the whole window and
        // rebuilds its menus, and the layout rect changes at every step of
        // a resize.
        if browser.revealInset != inset { browser.revealInset = inset }
    }

    /// How far down from the top of the window's content the bars start:
    /// what of the title bar macOS brought down lies over it, once and only
    /// once, whatever room the window already left for it, and nothing
    /// outside full screen (where the buttons' own room is kept by the bars
    /// themselves), with the title bar away, or before it has begun to slide.
    nonisolated static func inset(fullScreen: Bool, shown: Bool, revealAmount: CGFloat?,
                                  contentTop: CGFloat, barBottom: CGFloat) -> CGFloat {
        guard fullScreen, shown else { return 0 }
        if let revealAmount, revealAmount <= 0 { return 0 }
        return max(0, (contentTop - barBottom).rounded())
    }
}
