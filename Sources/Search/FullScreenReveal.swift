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
/// With the buttons beside the tabs, only the menu bar comes down. The
/// native title bar stays hidden and the browser stays in place (#2135).
/// How far it is out is still measured, and Search's own buttons show only
/// then, as in Safari (Browser.showsOwnLights).
@MainActor
final class FullScreenReveal: NSObject {
    private weak var window: NSWindow?
    private weak var browser: Browser?
    private var watch: NSKeyValueObservation?
    private var watchLights: AnyCancellable?
    private var accessory: NSTitlebarAccessoryViewController?
    private var sliding = false
    private var moves: [NSObjectProtocol] = []
    private weak var watched: NSWindow?
    private weak var hiddenTitleBar: NSView?
    private weak var clickThroughWindow: NSWindow?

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
        watchLights = browser.prefs.$lightsInFullScreen.dropFirst().sink { [weak self] _ in
            // Published sends before storing the new preference.
            DispatchQueue.main.async { self?.measure() }
        }
    }

    /// Entering full screen: the accessory goes in, so there is something in
    /// the title bar to say how far the reveal is out. Measured again when
    /// called on didEnterFullScreen, once the style mask says full screen.
    func entering() {
        guard let window else { return }
        if accessory == nil {
            let bar = Self.makeAccessory()
            window.addTitlebarAccessoryViewController(bar)
            accessory = bar
            if bar.responds(to: NSSelectorFromString(Self.revealKey)) {
                bar.addObserver(self, forKeyPath: Self.revealKey, options: [.new], context: nil)
                sliding = true
            }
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
        let accessory = self.accessory
        self.accessory = nil
        setSuppressedTitleBar(nil)
        if let accessory, let window, let at = window.titlebarAccessoryViewControllers.firstIndex(of: accessory) {
            window.removeTitlebarAccessoryViewController(at: at)
        }
        follow(nil)
        browser?.revealInset = 0
    }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == Self.revealKey else { return }
        MainActor.assumeIsolated { measure() }
    }

    /// The title bar's container: the buttons' bar's parent, which holds the
    /// accessories too. In full screen it lives in a window of its own.
    /// Ask the window first: its close button's grandparent, as before. In
    /// full screen, with our own buttons on, the window answers with ours
    /// (FullScreenLights). They sit in the content the push moves, so each
    /// pass added their slot again: 208 points after four (#2135). An answer
    /// in the content is no good. Then walk up from our accessory, to the
    /// outermost title bar view short of a window's root or content.
    var container: NSView? {
        if let window, let content = window.contentView,
           let asked = window.standardWindowButton(.closeButton)?.superview?.superview,
           !asked.isDescendant(of: content) { return asked }
        guard var view = accessory?.view else { return nil }
        while let parent = view.superview {
            // Stop below a window's root or its content: the container sits in one.
            if parent.superview == nil || parent === parent.window?.contentView { return view }
            view = parent
        }
        return nil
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

    /// AppKit can move or replace the title bar during a transition. Restore
    /// the exact view we hid when it changes, the setting is off, or we exit.
    private func setSuppressedTitleBar(_ bar: NSView?) {
        if let previous = hiddenTitleBar, previous !== bar {
            hiddenTitleBar = nil
            previous.isHidden = false
        }
        if let bar, !bar.isHidden {
            hiddenTitleBar = bar
            bar.isHidden = true
        }

        // The detached title bar's window can still receive clicks even
        // with its view hidden. Let them reach the browser underneath.
        let overlay = bar?.window === window ? nil : bar?.window
        if let previous = clickThroughWindow, previous !== overlay {
            clickThroughWindow = nil
            previous.ignoresMouseEvents = false
        }
        if let overlay, !overlay.ignoresMouseEvents {
            clickThroughWindow = overlay
            overlay.ignoresMouseEvents = true
        }
    }

    func measure() {
        guard let window, let browser else { return }
        let full = accessory != nil && window.styleMask.contains(.fullScreen)
        let content = window.contentView
        let bar = full ? container : nil
        if let content, let bar, browser.ownLights, !bar.isDescendant(of: content) {
            setSuppressedTitleBar(bar)
        } else {
            setSuppressedTitleBar(nil)
        }
        var inset: CGFloat = 0
        if let content, let bar, let barWindow = bar.window {
            if barWindow !== window { follow(barWindow) }
            let contentTop = window.convertToScreen(content.convert(content.bounds, to: nil)).maxY
            let barBottom = barWindow.convertToScreen(bar.convert(bar.bounds, to: nil)).minY
            let amount = sliding ? (accessory?.value(forKey: Self.revealKey) as? NSNumber).map { CGFloat($0.doubleValue) } : nil
            // Hidden by us while Search draws its own buttons: the title bar
            // still comes down, and how far it is out is what shows them.
            let hiddenByUs = browser.ownLights && bar === hiddenTitleBar
            inset = FullScreenReveal.inset(
                fullScreen: true,
                shown: barWindow.isVisible && barWindow.alphaValue > 0.01
                    && (!bar.isHiddenOrHasHiddenAncestor || hiddenByUs),
                inContent: bar.isDescendant(of: content),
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
    /// Nothing from a bar in the content either (`inContent`). The push moves
    /// that bar, so each measure would add to the last (#2135).
    nonisolated static func inset(fullScreen: Bool, shown: Bool, inContent: Bool, revealAmount: CGFloat?,
                                  contentTop: CGFloat, barBottom: CGFloat) -> CGFloat {
        guard fullScreen, shown, !inContent else { return 0 }
        if let revealAmount, revealAmount <= 0 { return 0 }
        return max(0, (contentTop - barBottom).rounded())
    }
}
