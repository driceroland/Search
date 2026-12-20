import AppKit
import Combine
import SwiftUI

// Several windows, each with its tabs (Drice: "un search dans une window et
// un nouveau search dans une autre window").
//
// Each window has a Browser of its own: its tabs, the space it shows, its
// field and panels. What every window shares lives in `Shared` — settings,
// History, bookmarks, downloads — and the spaces and pins are the same
// everywhere: each window shows one space at a time, of its own choosing.
//
// The first window is SwiftUI's scene, as it always was; any other is an
// AppKit window around the same ContentView. With one window, and nobody
// pressing ⌘N, nothing is different from before.
//
// The session: session.json and the other spaces' files belong to the
// oldest window still open — so 1.0.3 reads a real window's tabs — and every
// other window is a line in windows.json, frame and space included.

/// A window's saved state: where it was, which space it showed, and its
/// row of tabs in every space it has one in. The oldest window's rows are
/// in the session files instead, and its line here only holds the frame.
struct WindowRecord: Codable {
    var id = UUID()
    var frame: String?
    var space: UUID = Space.firstID
    /// Rows by space, keyed by the space's identifier.
    var rows: [String: Session.Shape] = [:]
    /// The merged window it was one of, and whether it was tucked behind
    /// the one on screen (see OneWindow.swift). A window of its own has no
    /// merge, and is tucked only while out of sight (see Browsers.outOfSight).
    var merge: UUID?
    var tucked: Bool?
    /// Its column, or the strip across the top, folded away with ⌘S (see
    /// Fold.swift). Nil, as in any line written before it was kept: shown.
    var folded: Bool?
    /// Its pins left out of its column and its strip (see Pinless.swift).
    /// Nil, as in any line written before it was kept: shown.
    var pinless: Bool?
    /// Last space holding this window’s shared pin pages while a separate sign-in space is open.
    var sharedPinOwner: UUID?

    init(space: UUID = Space.firstID) {
        self.space = space
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? values.decode(UUID.self, forKey: .id)) ?? UUID()
        frame = try? values.decode(String.self, forKey: .frame)
        space = (try? values.decode(UUID.self, forKey: .space)) ?? Space.firstID
        rows = (try? values.decode([String: Session.Shape].self, forKey: .rows)) ?? [:]
        merge = try? values.decode(UUID.self, forKey: .merge)
        tucked = try? values.decode(Bool.self, forKey: .tucked)
        sharedPinOwner = try? values.decode(UUID.self, forKey: .sharedPinOwner)
        folded = try? values.decode(Bool.self, forKey: .folded)
        pinless = try? values.decode(Bool.self, forKey: .pinless)
    }

    var rect: NSRect? {
        frame.map(NSRectFromString).flatMap { $0.width > 100 && $0.height > 100 ? $0 : nil }
    }
}

/// The browser whose window is in front, for the menus and everything else
/// that acts on "the" window. It passes on that browser's changes, so a menu
/// item's state follows the window you are in.
@MainActor
final class Front: ObservableObject {
    static let shared = Front()
    @Published private(set) var browser: Browser?
    /// The last regular window in front (see Browser.regularWindow): the one
    /// a private window's links to Settings, a compose page or an
    /// extension's page go to, as the one you were last in.
    private(set) weak var regular: Browser?
    private var relay: AnyCancellable?

    func set(_ browser: Browser?) {
        guard browser !== self.browser else {
            return
        }
        self.browser = browser
        if browser?.regularWindow == true {
            regular = browser
        }
        relay = browser?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

/// One browser's live view: made once, with its window or the first time
/// a window shows the browser, and from then on moved, never made again,
/// when the browser trades windows (Browsers.rehost). Rebuilt, it laid
/// itself out afresh, favicons and all, at the moment a switch began.
final class BrowserView: NSHostingView<ContentView> {
    var browser: Browser {
        rootView.browser
    }

    required init(rootView: ContentView) {
        super.init(rootView: rootView)
        // Its window's slot sizes it, filling it; the window's least size
        // is the slot's (see Browsers.open, SceneRoot).
        sizingOptions = []
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    /// How deep in its own layout passes it is now.
    private var layingOut = 0
    /// A constraints update asked for in one of them, still to be passed on.
    private var constraintsDue = false
    /// Constraints updates passed on at once in this turn of the run loop.
    private var markedThisTurn = 0
    /// How many a turn passes on at once: SwiftUI asks for one or two in a
    /// turn of its own; any more in the same turn is a loop.
    static let marksPerTurn = 8

    override func layout() {
        duringLayout { super.layout() }
    }

    /// `body` run as part of this view's layout pass.
    func duringLayout(_ body: () -> Void) {
        layingOut += 1
        defer { layingOut -= 1 }
        body()
    }

    /// A constraints update SwiftUI asks for while this view lays itself out,
    /// or past the first few in one turn, is passed on at the next turn
    /// rather than at once. On macOS 15, in SwiftUI's own window, where the
    /// view sits in a constraint-based host (SceneRoot), each animation frame
    /// rendered in layout asked for one, and so did each Update Constraints
    /// pass that called off SwiftUI's drawing in the background
    /// (cancelAsyncRendering), which marked the window for another pass
    /// inside the same one. A window ran over AppKit's limit, "Update
    /// Constraints in Window" raised and Search quit: once the last tab
    /// closed, with few views left (crash report, 1.0.25), and as tabs
    /// opened, changed or had their address typed in (#2139). Sized by its slot (sizingOptions empty above), the view has
    /// no constraints of its own to wait for.
    override var needsUpdateConstraints: Bool {
        get { super.needsUpdateConstraints }
        set {
            guard newValue else {
                super.needsUpdateConstraints = false
                return
            }
            if layingOut == 0, markedThisTurn < Self.marksPerTurn {
                if markedThisTurn == 0 {
                    DispatchQueue.main.async { [weak self] in self?.markedThisTurn = 0 }
                }
                markedThisTurn += 1
                super.needsUpdateConstraints = true
                return
            }
            guard !constraintsDue else {
                return
            }
            constraintsDue = true
            DispatchQueue.main.async { [weak self] in self?.passConstraintsOn() }
        }
    }

    private func passConstraintsOn() {
        constraintsDue = false
        super.needsUpdateConstraints = true
    }
}

/// What a browser window shows: the live view of the browser it holds,
/// and for a turn after a trade in full screen (see Browsers.rehost), the
/// one leaving, hidden, over it. Each window `open` makes has one as its
/// content view; SwiftUI's shows its own (SceneSlot) through SceneRoot. A
/// window keeps its slot, and only the views in it move.
@MainActor
class WindowSlot: NSView {
    private(set) var browser: Browser
    /// Each browser's view here, bottom to top. Empty while the browser
    /// this slot holds is still leaving another window, hidden there for a
    /// turn: its web views can be in one view only.
    var shown: [BrowserView] {
        subviews.compactMap { $0 as? BrowserView }
    }
    /// The last step of a trade here still to come, if one is: the leaving
    /// view's move to the window out of sight (Browsers.rehost).
    fileprivate var move: (() -> Void)?
    /// The leaving view still to be hidden over the coming one, if it is:
    /// with rows on their way in, it stays until their glide sets off.
    fileprivate var reveal: (() -> Void)?
    /// A leaving view still showing over the coming one (see `reveal`).
    var revealing: Bool {
        reveal != nil
    }

    init(_ browser: Browser) {
        self.browser = browser
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        // A layer of its own, for the leaving column's picture over the views
        // as it slides out (ColumnCarry).
        wantsLayer = true
        if WindowSlot.viewsAtOnce || !(self is SceneSlot) {
            put(BrowserView(rootView: ContentView(browser: browser)))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    /// Whether a slot makes its browser's live view as it is made. Not the
    /// scene's on macOS 14: SwiftUI makes SceneSlot.shared while it builds
    /// the App's scenes (the Window's content, the menus' `browser`), before
    /// NSApplication is up, and an NSHostingView made in the middle of that
    /// left SwiftUI 14 with no subgraph to add the scene's next attribute
    /// to: "attempting to create attribute with no subgraph", SIGTRAP at
    /// launch on every macOS 14 Mac since 1.0.25, where BrowserView came in
    /// (crash reports, 1.0.26 on 14.8.9). There the view is made as the slot
    /// goes into its window, below. macOS 15.0 traps the same way (1.0.29 on
    /// 15.0, AttributeGraph 6.0.87, same stack under Scene.makeBody), so every
    /// macOS before 26 takes the later path, which 14 has run since 1.0.28.
    static var viewsAtOnce: Bool {
        if #available(macOS 26, *) {
            return true
        }
        return false
    }

    /// Whether the scene's first live view was made (see `viewWillMove`).
    private var madeOnce = false

    /// The scene's live view, made as the slot joins its window if it
    /// wasn't made with it (`viewsAtOnce`); a browser still leaving another
    /// window (see `shown`) gets its own when it comes.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard !WindowSlot.viewsAtOnce, self is SceneSlot, newWindow != nil, !madeOnce else {
            return
        }
        madeOnce = true
        if shown.isEmpty, move == nil, browser.window == nil || browser.window === newWindow {
            put(BrowserView(rootView: ContentView(browser: browser)))
        }
    }

    /// The trade's move still to come here, if one is, done at once: its
    /// leaving view where it was going.
    func endMove() {
        move?()
    }

    /// The coming view shown now, the leaving one hidden over it, if a trade
    /// here left it for this (Browsers.rehost, SpaceSwipe.arrive).
    func revealComing() {
        let reveal = reveal
        self.reveal = nil
        reveal?()
    }

    /// `browser` held from now on, drawn at once: its view here if it has
    /// one, or a fresh one.
    func hold(_ browser: Browser) {
        endMove()
        let view = shown.first { $0.browser === browser } ?? BrowserView(rootView: ContentView(browser: browser))
        take(browser)
        for other in shown where other !== view {
            other.removeFromSuperview()
        }
        if view.superview !== self {
            put(view)
        }
    }

    /// The one place `browser` changes, for the scene's to follow.
    fileprivate func take(_ browser: Browser) {
        self.browser = browser
    }

    /// `browser`'s view, taken out of here to go elsewhere; made now if it
    /// has none here yet.
    fileprivate func give(_ browser: Browser) -> BrowserView {
        let view = shown.first { $0.browser === browser } ?? BrowserView(rootView: ContentView(browser: browser))
        view.removeFromSuperview()
        return view
    }

    /// `view` filling this slot: on top, or under `below`.
    fileprivate func put(_ view: BrowserView, below: NSView? = nil) {
        view.frame = bounds
        addSubview(view, positioned: below == nil ? .above : .below, relativeTo: below)
    }
}

/// The browser in SwiftUI's own window. Closed while other windows stay
/// open, that window's tabs go (⇧⌘T brings them back) and the scene, opened
/// again, comes with a fresh browser rather than the old one.
@MainActor
final class SceneSlot: WindowSlot {
    static let shared = SceneSlot()

    private init() {
        let browser = Browser()
        browser.inScene = true
        super.init(browser)
        Browsers.register(browser)
    }

    /// Its browser gone with its window: the next time the scene shows, a
    /// fresh one, counted once its window is really there.
    func refresh() {
        let fresh = Browser(record: WindowRecord(space: Browsers.front?.spaceID ?? Space.firstID))
        fresh.inScene = true
        hold(fresh)
    }

    /// `browser` the scene's from now on, in place of the one there, which
    /// goes on in a window made for it (see Browsers.rehost).
    override fileprivate func take(_ browser: Browser) {
        if browser !== self.browser {
            self.browser.inScene = false
            browser.inScene = true
        }
        super.take(browser)
    }
}

@MainActor
enum Browsers {
    /// Every window's browser, oldest first. The first is the one whose tabs
    /// the session files hold.
    private(set) static var all: [Browser] = []
    /// The window around each browser that isn't the scene's: kept, since
    /// AppKit only lends it.
    private static var frames: [ObjectIdentifier: NSWindow] = [:]
    /// Windows closed while others were open, newest last, for ⇧⌘T.
    private(set) static var closed: [(record: WindowRecord, at: Date)] = []

    /// SwiftUI's window's id, which is also the name its frame is kept
    /// under (#204); a test run's own.
    static let sceneID = Store.world.map { "search (\($0))" } ?? "search"

    static var primary: Browser? {
        all.first { $0.regularWindow }
    }
    static var front: Browser? {
        Front.shared.browser ?? all.last
    }
    /// The browser to act on when a menu or a link needs one.
    static var acting: Browser {
        front ?? SceneSlot.shared.browser
    }
    /// As `acting`, but never a popup's: with one in front, the first
    /// window's. The one whose space a link from another app takes when
    /// nothing asks for another.
    static var frontBrowser: Browser {
        if let front, front.privateWindow, let regular = lastRegular(profile: front.profileID) {
            return regular
        }
        return front.flatMap { $0.regularWindow ? $0 : nil } ?? primary ?? SceneSlot.shared.browser
    }

    static func register(_ browser: Browser) {
        guard !all.contains(where: { $0 === browser }) else {
            return
        }
        all.append(browser)
        if Front.shared.browser == nil {
            Front.shared.set(browser)
        }
        // Start each controller once, then attach subsequent windows to it.
        if #available(macOS 15.4, *) {
            Extensions.of(browser.profileID).start(for: browser)
        }
    }

    static func browser(for window: NSWindow?) -> Browser? {
        guard let window else {
            return nil
        }
        return all.first { $0.window === window }
    }

    /// Whether `window` holds a browser other than `mine` by now: a trade
    /// (rehost) gave it away after a view of `mine` was put in it.
    static func tradedAway(_ window: NSWindow, from mine: Browser) -> Bool {
        browser(for: window).map { $0 !== mine } ?? false
    }

    /// A window of ours came to the front.
    static func becameKey(_ browser: Browser) {
        // One kept away for a small window, brought forward by something
        // other than bringBack: off screen again (see putAway).
        if keptAway, isAway(browser.window) {
            return putAway()
        }
        // A tucked window brought forward by something else — SwiftUI
        // showing its own window again, a script: it is the one in front
        // now, and the one it was tucked behind steps out of sight.
        if browser.tucked, let head = OneWindow.head(of: browser) {
            bring(browser, over: head)
            return
        }
        // One out of sight on its own (see outOfSight), its window made key
        // by something other than show, which brings it into sight first
        // (the bench's windows front, for one): a window like any other
        // now, or closing it would retire it.
        if browser.tucked, browser.mergeID == nil {
            OneWindow.untuck(browser)
        }
        register(browser)
        // In the Window menu and the Dock icon's, where ⌘` finds it too:
        // SwiftUI leaves its own window out of both (idea 1047).
        if !browser.tucked,
           let window = browser.window,
           window.isExcludedFromWindowsMenu {
            window.isExcludedFromWindowsMenu = false
        }
        browser.shut = false
        if !browser.isPopup, !browser.tucked, browser.window?.isVisible == true {
            everShown = true
        }
        Front.shared.set(browser)
        // A private window's space is only its profile's home: new pages
        // stay in the space of the regular window you were in.
        if !browser.privateWindow {
            Spaces.current = browser.spaceID
        }
        if #available(macOS 15.4, *) {
            Extensions.of(browser.profileID).focused(browser)
        }
    }

    // MARK: - opening

    /// The profile's private window, with Settings › Tabs › Open private
    /// tabs in a separate window: one for every private tab of the profile,
    /// whichever space it was asked for in, as Safari and Chrome keep
    /// theirs. Made when there is none. `add` puts the tab in before the
    /// window comes forward, so a new one never opens empty.
    static func privateWindow<Result>(profile: UUID, _ add: (Browser) -> Result) -> Result {
        if let there = all.first(where: { $0.privateWindow && $0.profileID == profile && $0.window != nil }) {
            let result = add(there)
            show(there)
            if let window = there.window, window.isMiniaturized {
                window.deminiaturize(nil)
            }
            return result
        }
        let made = Browser(record: WindowRecord(space: Profiles.shared.profile(profile).home), privateWindow: true)
        let result = add(made)
        open(made, frame: nil)
        return result
    }

    /// The window in front once the front one has closed: an open regular
    /// one, else a regular one closed but kept.
    static func nextFront(in browsers: [Browser]) -> Browser? {
        browsers.last { $0.isOpen && $0.regularWindow } ?? browsers.last { $0.regularWindow }
    }

    /// An open regular window of the profile, the one last in front first.
    static func lastRegular(profile: UUID) -> Browser? {
        let last = Front.shared.regular.flatMap { regular in all.first { $0 === regular } }
        return ([last].compactMap { $0 } + all.reversed())
            .first { $0.isOpen && $0.regularWindow && $0.profileID == profile }
    }

    /// A regular window of the profile, for what a private window doesn't
    /// hold: Search's own pages, an extension's, a compose page that needs
    /// your sign-ins. The one you were last in; the one closed but kept; or
    /// a new one. `foreground` false leaves the private window in front.
    static func regularWindow(profile: UUID, foreground: Bool) -> Browser {
        if let there = lastRegular(profile: profile) {
            if foreground {
                show(there)
                if let window = there.window, window.isMiniaturized {
                    window.deminiaturize(nil)
                }
            }
            return there
        }
        if let kept = all.first(where: { $0.shut && $0.regularWindow && $0.profileID == profile }) {
            // Behind the private window, when it has its window still: the
            // scene's, closed, has none to order back, and is shown instead.
            if foreground || kept.window == nil {
                show(kept)
            } else {
                kept.shut = false
                kept.window?.orderBack(nil)
            }
            return kept
        }
        if foreground {
            return open(profile: profile)
        }
        let made = Browser(record: WindowRecord(space: lastSpace(profile: profile)))
        open(made, frame: nil, foreground: false)
        return made
    }

    /// ⌘N. With Settings › Tabs › New tabs are private, as Safari's New
    /// windows open with a private window: the private window, when private
    /// tabs have one of their own; otherwise the regular window below, with
    /// a private tab in front.
    static func newWindow() {
        let prefs = Shared.prefs
        if prefs.newTabsArePrivate, prefs.privateTabsInSeparateWindow {
            let profile = front?.profileID ?? Spaces.profile(of: Spaces.current)
            privateWindow(profile: profile) { $0.newShyTab() }
            return
        }
        let window = regularWindowForNew()
        if prefs.newTabsArePrivate {
            window?.beginPrivate()
        }
    }

    /// ⌘N's regular window. One that is closed but kept — the last one,
    /// closed with the app running — comes back first, with its tabs, as a
    /// window always did; otherwise a new one, with one empty tab, in the
    /// space of the window in front.
    private static func regularWindowForNew() -> Browser? {
        if bringBack() {
            return front
        }
        if let kept = all.first(where: { !$0.isOpen && !$0.tucked }) {
            show(kept)
            return kept
        }
        // Folded or not as the window it came from, as in Safari and Arc.
        // From a private window, in the space you were last in.
        var fresh = WindowRecord(space: front.map { $0.privateWindow ? Spaces.current : $0.spaceID } ?? Space.firstID)
        if front?.isPopup == false, front?.folded == true {
            fresh.folded = true
        }
        let browser = Browser(record: fresh)
        open(browser, frame: nil)
        return browser
    }

    /// The window whose row holds the tab.
    static func holding(_ tab: Tab) -> Browser? {
        all.first { browser in browser.tabs.contains { $0.id == tab.id } }
    }

    /// Brings a browser's window on screen, the scene's included.
    static func show(_ browser: Browser) {
        // One tucked behind another profile's window: it takes that one's place.
        if browser.tucked {
            if let head = OneWindow.head(of: browser) {
                bring(browser, over: head)
                comeForward()
                return
            }
            browser.tucked = false
            browser.fullScreen = browser.window?.styleMask.contains(.fullScreen) ?? false
            // Out of sight on its own (see outOfSight): a window like any
            // other from now on.
            browser.window?.isExcludedFromWindowsMenu = false
        }
        browser.shut = false
        if let window = browser.window {
            Bench.keepOff(window)
            // A hidden probe stays hidden: ordered front, its window shows
            // the app again (an extension's windows.update focused, which
            // Claude's panel asks for whenever its window isn't key).
            if !(Store.testing && NSApp.isHidden) {
                window.makeKeyAndOrderFront(nil)
            }
        } else if browser.inScene {
            _ = NSApp.delegate?.applicationOpenUntitledFile?(NSApp)
        }
        comeForward()
    }

    /// Some window on screen for a link or a menu to act in: the one in
    /// front, or one brought back.
    @discardableResult
    static func ensureWindow() -> Browser {
        bringBack()
        if let front, front.isOpen, front.regularWindow {
            return front
        }
        // A private window in front: the window of its profile you were last in.
        if let front, front.privateWindow, let regular = lastRegular(profile: front.profileID) {
            return regular
        }
        if let open = all.last(where: { $0.isOpen && $0.regularWindow }) {
            return open
        }
        let kept = all.first { $0.shut && $0.regularWindow } ?? primary ?? SceneSlot.shared.browser
        if kept.shut, kept.prefs.startsFresh {
            kept.startFreshAgain()
        }
        show(kept)
        return kept
    }

    /// Whether a click on the Dock icon brings a browser window, given
    /// whether AppKit counts any window of the app as shown (`anyShown`).
    /// The small window on screen counts as one to macOS, and so do the
    /// floating video's, a download's and a recording's: with the browser's
    /// windows minimised, covered or on another Space, the click did
    /// nothing, the browser nowhere to be seen (idea 1047). So one comes
    /// whenever none is in sight; one already in sight is macOS's to bring
    /// forward with the app.
    static func reopening(anyShown: Bool) -> Bool {
        if !anyShown || keptAway {
            return true
        }
        return !all.contains { browser in
            guard browser.isOpen, !browser.isPopup, let window = browser.window, !isAway(window) else {
                return false
            }
            return !window.isMiniaturized && window.occlusionState.contains(.visible)
        }
    }

    /// The Dock icon clicked with no browser window in sight (see
    /// reopening): the one in front comes, out of the Dock if it is there.
    /// AppKit takes one out of the Dock itself only when nothing of the app
    /// is shown; a window left invisible without being minimised still needs
    /// to be ordered in (#2003).
    static func reopen(anyShown: Bool) {
        let browser = ensureWindow()
        guard !browser.isPopup, let window = browser.window else {
            return
        }
        guard anyShown || (!window.isVisible && !window.isMiniaturized) else {
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// Whether a browser window has already been shown and made key since
    /// launch, so launch recovery never pulls a window back that the user
    /// already saw and moved away from.
    private(set) static var everShown = false

    /// What launch recovery should do when startup finishes with no visible
    /// browser window on screen (#2003).
    enum LaunchRecovery: Equatable {
        case none
        case summon
        case front
    }

    /// Decides whether startup still needs to create or front a browser
    /// window: a non-default launch (such as `open -j`) summons a missing
    /// window without unhiding; a normal cold launch where macOS state
    /// restoration after quitting from native Full Screen left no visible
    /// browser window summons or fronts one (#2003).
    nonisolated static func launchRecovery(
        plain: Bool,
        keptAway: Bool,
        hidden: Bool,
        testing: Bool,
        hasLittle: Bool,
        hasBrowserWindow: Bool,
        hasShownBrowserWindow: Bool,
        everShown: Bool
    ) -> LaunchRecovery {
        guard !keptAway, !hasLittle else {
            return .none
        }
        if !hasBrowserWindow {
            if !plain {
                return .summon
            }
            return (!hidden && !testing && !everShown) ? .summon : .none
        }
        guard !hasShownBrowserWindow, !everShown, !hidden, !testing else {
            return .none
        }
        return .front
    }

    /// Non-popup, non-tucked browser windows currently in `windows`, ignoring
    /// panels, small windows, and internal AppKit windows such as
    /// `_NSGlassEffectWindow`.
    static func browserWindows(in windows: [NSWindow]) -> [NSWindow] {
        windows.filter { isBrowserWindow($0) }
    }

    /// True if any browser window in `windows` is currently visible on screen
    /// or intentionally miniaturised in the Dock.
    static func hasShownBrowserWindow(in windows: [NSWindow]) -> Bool {
        browserWindows(in: windows).contains { window in
            window.isMiniaturized || (window.isVisible && window.occlusionState.contains(.visible))
        }
    }

    /// Brings an existing unshown browser window key and front at launch.
    @discardableResult
    static func frontLaunchWindow() -> Bool {
        let candidate = [front, primary]
            .compactMap { browser -> NSWindow? in
                guard let browser,
                      !browser.isPopup,
                      !browser.tucked,
                      let window = browser.window,
                      !isAway(window),
                      !window.isMiniaturized else {
                    return nil
                }
                return window
            }
            .first
            ?? browserWindows(in: NSApp.windows).first { !isAway($0) && !$0.isMiniaturized }
        guard let window = candidate else {
            return false
        }
        Bench.keepOff(window)
        window.makeKeyAndOrderFront(nil)
        comeForward()
        return true
    }

    /// A window showing the space `id`, found from the one ensureWindow
    /// gives (see SpaceRoutes.window). Nil when the space is gone, and
    /// while spaces are off, even for a space a window shows.
    static func window(showing id: UUID) -> Browser? {
        // Before ensureWindow, which brings the windows kept away back:
        // for a choice that opens nowhere, they stay away.
        guard Shared.prefs.usesSpaces, let space = Spaces.known[id] else {
            return nil
        }
        return SpaceRoutes.window(for: space, from: ensureWindow())
    }

    /// A browser of `profile` for a small window's page, so that its visits
    /// and bookmarks are that profile's, with the window in front left in
    /// its own profile: one already there, or one made out of sight, as a
    /// merged window's tucked ones are, until a space of the profile is
    /// chosen (see open(profile:)). Not by keepAway, which takes every
    /// browser window off screen.
    static func outOfSight(profile id: UUID) -> Browser {
        if let there = all.last(where: { $0.profileID == id && $0.regularWindow }) {
            return there
        }
        let space = lastSpace(profile: id)
        // With profiles in one window, tucked behind the one in front, where
        // choosing that profile's space looks for it.
        if OneWindow.on {
            return sibling(of: frontBrowser, in: id, at: space)
        }
        let made = Browser(record: WindowRecord(space: space))
        made.tucked = true
        open(made, frame: nil)
        return made
    }

    /// What a window made here holds for `browser`: a slot showing its
    /// ContentView, or a popup's own view, no smaller than it can be laid
    /// out in.
    static func host(for browser: Browser) -> NSView {
        if browser.isPopup {
            let view = NSHostingView(rootView: PopupWindowView(browser: browser).frame(minWidth: 200, minHeight: 150))
            view.sizingOptions = [.minSize]
            return view
        }
        return WindowSlot(browser)
    }

    /// The slot of a browser window: one `open` made, or SwiftUI's.
    static func slot(of window: NSWindow) -> WindowSlot? {
        if let slot = window.contentView as? WindowSlot {
            return slot
        }
        return window === SceneSlot.shared.browser.window ? SceneSlot.shared : nil
    }

    /// `next` and `current` trade windows, each window staying where it is,
    /// as it is: how one profile's window takes another's place in full
    /// screen, where ordering one in and the other out would leave a
    /// full-screen space behind (idea 670). Tucked, merged and folded are
    /// the browsers' own, and bring's to set; the Window menu, the window's.
    /// The caller swaps tucked in the same turn: a moved view's dress
    /// orders a tucked browser's window out, and the one on screen must not be.
    /// Reached only through bring (discard's included).
    ///
    /// Each browser's own view moves, never made again (BrowserView). The
    /// window on screen shows the coming one at once, as the swap out of
    /// full screen does: anything slower shows the leaving profile's tabs
    /// over the coming one's rows as they slide in. The leaving view is
    /// hidden in the same turn and goes to the window out of sight on the
    /// next, once the frame is drawn: the move, measured once at about
    /// 55–114 ms of main-thread work, never holds the switch up. A move
    /// still to come is done at once first.
    static func rehost(_ next: Browser, over current: Browser) {
        guard next !== current else {
            return
        }
        guard let there = current.window,
              let here = next.window,
              let onScreen = slot(of: there),
              let behind = slot(of: here)
        else {
            assertionFailure("rehost needs both browsers in windows")
            return
        }
        onScreen.endMove()
        behind.endMove()
        let scene = SceneSlot.shared.browser.window
        // Each one's key monitor compares events to the window its view was
        // in, which now holds the other browser: gone, and watched again as
        // each moved view sets itself up in its new window (ContentView.setUp).
        ContentView.forget(next)
        ContentView.forget(current)
        for (browser, window) in [(next, there), (current, here)] {
            // Now, not a turn later as WindowSetup would: bring and
            // becameKey look for each browser in its new window at once.
            browser.window = window
            // Nothing offered from the other profile's page: the moved view's
            // Handoff offers again only if this browser has a tab in front.
            Handoff.offer(nil, in: window)
            // SwiftUI's window is SwiftUI's to keep, never one of `frames`.
            frames[ObjectIdentifier(browser)] = window === scene ? nil : window
        }
        // The window out of sight at the size of the one on screen first:
        // each view goes on at the size it had, never laid out again. The
        // one coming laid out for full screen too, before it is put in: laid
        // out as a window, it changed size once dressed there, after the
        // switch. The one leaving keeps its own (dress leaves a tucked one's).
        OneWindow.fit(here, to: there)
        next.fullScreen = there.styleMask.contains(.fullScreen)
        let coming = behind.give(next)
        behind.take(current)
        onScreen.take(next)
        // The one leaving stays where it is, hidden, until its move: taken
        // out and put back, a hosting view appears again, and current's
        // view took the keyboard and its key monitor back in a window that
        // is next's by now.
        guard let leaving = onScreen.shown.first(where: { $0.browser === current }) else {
            // Nothing of current's on screen to hide (its view not made
            // there yet): both at once.
            let leaving = onScreen.give(current)
            onScreen.put(coming)
            behind.put(leaving)
            return
        }
        // Under the one leaving, laid out now at its size, never shown
        // blank or at another size; the one leaving hidden over it, so the
        // next frame shows the coming one alone.
        onScreen.put(coming, below: leaving)
        coming.layoutSubtreeIfNeeded()
        // Rows on their way in (SpaceSwipe.ready): the one leaving stays over
        // the coming one until the coming one's first frame is drawn, and
        // their glide sets off only then (SpaceSwipe.arrive). That frame
        // took 30 to 180 ms of the main thread, and a glide already under
        // way stood still through it, then went on in steps.
        if next.spaceSwipe != 0 {
            // Its rows stay out until it is hidden (SpaceSwipe.leave): back in
            // place while it shows, they came in again for a frame or two.
            onScreen.reveal = {
                leaving.isHidden = true
                current.spaceSwipe = 0
            }
        } else {
            leaving.isHidden = true
            // On screen now: from an event, the next turn's move came before the commit.
            CATransaction.flush()
        }
        var over = false
        let end = {
            guard !over else {
                return
            }
            over = true
            // Moved before it was hidden: its rows back in place as it goes.
            if onScreen.reveal != nil {
                current.spaceSwipe = 0
            }
            onScreen.reveal = nil
            onScreen.move = nil
            behind.move = nil
            leaving.removeFromSuperview()
            // Never left hidden: the tucked window would show blank on the next switch.
            leaving.isHidden = false
            // Closed meanwhile (a deleted profile's): its view goes nowhere.
            if all.contains(where: { $0 === current }) {
                behind.put(leaving)
            }
        }
        onScreen.move = end
        behind.move = end
        // Rows on their way in (SpaceSwipe.ready): the move waits until they
        // stand still (SpaceSwipe.arrive), a second at most. Its main-thread
        // work, done a turn later, stalled their glide at its start, and they
        // went the rest of the way in steps.
        guard next.spaceSwipe == 0 else {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 1) { end() }
        }
        DispatchQueue.main.async { end() }
    }

    /// A window around `browser`, made here rather than by SwiftUI.
    static func open(_ browser: Browser, frame: NSRect?, foreground: Bool = true) {
        let popup = browser.isPopup
        let host = Self.host(for: browser)
        // A new window from one in full screen: in full screen of its own,
        // in a Space of its own, as Safari and Chrome do — sized as a window
        // for when it leaves full screen, not as the screen.
        let fullScreen = !popup && frame == nil && front?.window?.styleMask.contains(.fullScreen) == true
        let size = popup ? NSSize(width: 480, height: 600)
            : fullScreen ? NSSize(width: 1180, height: 780)
            : front?.window?.frame.size ?? NSSize(width: 1180, height: 780)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // A popup has no ContentView.dress() to tie the browser to its window;
        // tied here, before extensions hear of it (#408, lulkebit).
        browser.window = window
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = host
        // No smaller than a browser can be laid out in: its slot fills the
        // window whatever its size (SceneRoot sets the scene's).
        if !popup {
            window.contentMinSize = NSSize(width: 640, height: 420)
        }
        if popup {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.minSize = NSSize(width: 200, height: 150)
        }
        if let frame {
            window.setFrame(frame, display: false)
        } else if popup || fullScreen {
            window.center()
        } else if let beside = front?.window {
            // Down and to the right of the window in front, as new windows go.
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(
                x: beside.frame.minX,
                y: beside.frame.maxY
            )))
        } else {
            window.center()
        }
        frames[ObjectIdentifier(browser)] = window
        // Extensions hear of the window only now, with its real frame there
        // to report: told first, a popup's windows.update and getCurrent met
        // a window with no frame and no NSWindow behind it (#408, lulkebit).
        register(browser)
        Bench.keepOff(window)
        // One of a merged window: never animated in or out, and one tucked
        // behind another profile's stays out of sight (see OneWindow.swift).
        if browser.mergeID != nil {
            window.animationBehavior = .none
        }
        if browser.tucked {
            window.isExcludedFromWindowsMenu = true
            return
        }
        // A window brought back from last time while a link's small window
        // keeps them away: off screen with the rest (see keepAway).
        if keptAway, !popup {
            away.append(window)
            return
        }
        if !foreground {
            window.orderBack(nil)
            return
        }
        window.makeKeyAndOrderFront(nil)
        // The window just opened is the one in front from now on. Its own
        // didBecomeKey goes by before its view knows its window (WindowSetup
        // waits a turn), so the menus, Bookmarks among them, went on acting
        // on the window behind until you clicked away and back (#1146).
        becameKey(browser)
        // Never in a test run: full screen would put a probe's window on a screen.
        if fullScreen, !Store.testing {
            window.toggleFullScreen(nil)
        }
        comeForward()
    }

    /// A website controls the requested size, never the bounds of the display.
    static func popupFrame(width: Double?, height: Double?, on screen: NSRect) -> NSRect {
        let width = min(max(width.flatMap { $0.isFinite ? $0 : nil } ?? 480, 200), screen.width)
        let height = min(max(height.flatMap { $0.isFinite ? $0 : nil } ?? 600, 150), screen.height)
        return NSRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)
    }

    // MARK: - kept away

    /// A launch made for a link's small window keeps every browser window
    /// off screen until one is wanted: Open in Search, another link, the
    /// Dock icon or ⌘N (see Links.little). So does one made for the panel
    /// that asks which space a link opens in: a tab chosen there brings
    /// them back. Put away, never closed: a window closed while another is
    /// open is retired (see closing), its tabs out of the session and
    /// windows.json, and a launch with several windows came back with one.
    private(set) static var keptAway = false
    private static var away: [NSWindow] = []

    static func keepAway() {
        keptAway = true
        // Each time the app is shown again after ⌘H, it brings back every
        // window it had when it was hidden: the browser's came up beside
        // the small window or the panel. They go again.
        guard unhiding == nil else {
            return
        }
        unhiding = NotificationCenter.default.addObserver(
            forName: NSApplication.didUnhideNotification,
            object: nil,
            queue: .main
        ) { _ in MainActor.assumeIsolated { putAway() } }
    }
    private static var unhiding: Any?

    /// Whether a window is one kept off screen — for the bench.
    static func isAway(_ window: NSWindow?) -> Bool {
        away.contains { $0 === window }
    }

    /// Every browser window there is now goes off screen, kept as it is.
    /// Asked as the app finishes launching and as each window is dressed,
    /// so SwiftUI's window, which it opens at every launch and asks nobody
    /// about, goes before it is drawn; and whenever one of them is back on
    /// screen while they are kept away — the app shown again after ⌘H, or
    /// SwiftUI bringing its window forward after all — since only
    /// bringBack is meant to bring them. One in the Dock stays there.
    static func putAway() {
        guard keptAway else {
            return
        }
        for window in NSApp.windows where isBrowserWindow(window) && !window.isMiniaturized
            && (!isAway(window) || window.isVisible) {
            window.orderOut(nil)
            if !isAway(window) {
                away.append(window)
            }
        }
    }

    /// A browser's window, or SwiftUI's own before ContentView has tied it to
    /// its browser: known then by the name its frame is kept under.
    static func isBrowserWindow(_ window: NSWindow) -> Bool {
        guard window.contentView != nil, !(window is NSPanel), LittleWindow.owning(window) == nil else {
            return false
        }
        if let browser = browser(for: window) {
            return !browser.isPopup && !browser.tucked
        }
        return window.frameAutosaveName == sceneID
    }

    /// The windows kept away, back on screen all together, with any of last
    /// time's not brought back yet, the one in front key. True if there were
    /// any to bring.
    @discardableResult
    static func bringBack() -> Bool {
        guard keptAway else {
            return false
        }
        keptAway = false
        let windows = away
        away = []
        for window in windows {
            Bench.keepOff(window)
            window.orderFront(nil)
        }
        restoreOnce()
        (front?.window ?? windows.first)?.makeKeyAndOrderFront(nil)
        comeForward()
        return true
    }

    /// Hidden again (⌘H), as the app was when a link came that opened
    /// nothing: the windows kept away go back behind every other app's
    /// first, never in front, or ⌘Tab would bring the app back with none.
    /// Never while it is hidden: a window ordered in shows it, a hidden
    /// probe's too.
    static func hideAgain() {
        keptAway = false
        for window in away {
            window.orderBack(nil)
        }
        away = []
        NSApp.hide(nil)
    }

    /// An extension unloaded, turned off or removed: the popup windows it
    /// opened go with it.
    static func closePopups(of id: String, in browsers: [Browser]) {
        for browser in browsers where browser.extensionPopup == id {
            browser.window?.close()
        }
    }

    private static func comeForward() {
        // Never a test run's: a probe started hidden stays off every screen.
        guard !Store.testing else {
            return
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - closing

    /// A window is closing. The last one on screen stays, its browser kept,
    /// as the one window always was: opened again, it has its tabs, their
    /// pages asleep meanwhile but for what can't be (see sleepShut). One
    /// closed while others stay open goes, tabs and all, and ⇧⌘T can bring
    /// it back.
    /// The app is quitting: windows closing are not windows closed.
    static var quitting = false

    static func closing(_ window: NSWindow) {
        guard !quitting, let browser = browser(for: window) else {
            return
        }
        browser.cancelFileImport()
        browser.cancelDisplay()
        // A popup goes, and isn't one ⇧⌘T brings back.
        if !browser.regularWindow {
            retire(browser, remembered: false)
            return
        }
        // A tucked window closed by something other than you (a script, an
        // extension): it goes alone.
        if browser.tucked {
            retire(browser)
            return
        }
        let others = all.filter { $0 !== browser && $0.isOpen && $0.regularWindow }
        guard !others.isEmpty else {
            // Its tucked windows stay with it, kept as they are: the merged
            // window comes back whole.
            // The last one: kept, tabs and all, and written down now. Its
            // pages sleep, as Safari and Chrome close theirs: the tabs are
            // there when it comes back, the one in front woken.
            browser.shut = true
            slot(of: window).map(ColumnCarry.cancel(in:))
            browser.flushSession()
            save(now: true)
            // Its sound stops with it (#1825); a moment on, once WebKit
            // says the paused pages are quiet, they can sleep too.
            let hushed = browser.hushShut()
            browser.sleepShut()
            if !hushed.isEmpty {
                DispatchQueue.main
                    .asyncAfter(deadline: .now() + 2) { [weak browser] in browser?.sleepShut(again: false) }
            }
            return
        }
        // A merged window closes whole: the windows tucked behind this one go
        // with it, written down first so ⇧⌘T brings them back together.
        for sibling in OneWindow.siblings(of: browser) {
            let window = sibling.window
            retire(sibling)
            window?.close()
        }
        retire(browser)
    }

    private static func retire(_ browser: Browser, remembered: Bool = true) {
        let wasPrimary = browser === primary
        // Its profile's session files: to another window of the profile, or
        // kept as they are for the next one (see Profiles.swift).
        let owned = browser.usesFiles && !browser.isPopup
        if owned {
            browser.leaveFiles()
        }
        if remembered {
            let record = record(of: browser, rows: true, keeping: true)
            closed.append((record, Date()))
            if closed.count > 10 {
                closed.removeFirst(closed.count - 10)
            }
            // Past this run too, so History can bring it back later (see
            // ClosedWindows): not a popup, since `remembered` is false there.
            ClosedWindows.remember(record, profileID: browser.profileID)
        }
        all.removeAll { $0 === browser }
        // Its window's own frame, kept while fitted, goes with it.
        browser.window.map(OneWindow.dropOwnFrame)
        // A trade's move still to come through its window is done now: with
        // the browser out of `all`, a view of its leaving goes nowhere.
        browser.window.flatMap(slot(of:))?.endMove()
        browser.window.flatMap(slot(of:)).map(ColumnCarry.cancel(in:))
        // Its tabs in small windows (Open in Small Window) stay open: another
        // window of the profile keeps them, and writes them down now.
        if let heir = all.first(where: { $0.isOpen && $0.regularWindow && $0.profileID == browser.profileID }) {
            LittleWindow.rehome(from: browser, to: heir)
            heir.writeSession(now: true)
        }
        if #available(macOS 15.4, *) {
            Extensions.of(browser.profileID).detach(browser)
        }
        browser.closeAll()
        ContentView.forget(browser)
        frames[ObjectIdentifier(browser)] = nil
        if Front.shared.browser === browser {
            // A regular window, never a private one or a popup: what comes
            // to the front next takes new pages and links from other apps.
            Front.shared.set(Browsers.nextFront(in: all))
        }
        if browser.inScene {
            SceneSlot.shared.refresh()
        }
        if owned,
           let heir = all.first(where: { $0.profileID == browser.profileID && $0.regularWindow }) {
            heir.takeFiles()
        }
        if wasPrimary, let next = primary {
            next.becomePrimary()
        }
        save(now: true)
    }

    /// A window gone with its profile (see Profiles.delete): closed, its
    /// tabs not kept for ⇧⌘T.
    static func discard(_ browser: Browser) {
        // The one on screen of a merged window: another of it takes its place.
        if !browser.tucked, let heir = OneWindow.siblings(of: browser).first(where: \.tucked) {
            bring(heir, over: browser)
            // Traded in full screen (rehost): the move done now, nothing
            // pending of a browser whose tabs are about to go.
            heir.window.flatMap(slot(of:))?.endMove()
            heir.window.flatMap(slot(of:)).map(ColumnCarry.cancel(in:))
        }
        let window = browser.window
        retire(browser, remembered: false)
        window?.close()
    }

    /// ⇧⌘T, when the last thing closed was a window rather than a tab: the
    /// window comes back where it was, with its tabs, asleep until looked at.
    static func reopenWindow() -> Bool {
        guard let last = closed.popLast() else {
            return false
        }
        ClosedWindows.take(last.record.id)
        let browser = Browser(record: last.record)
        open(browser, frame: last.record.rect)
        // The windows that were tucked behind it, back behind it.
        if OneWindow.on, let merge = last.record.merge {
            browser.mergeID = merge
            while let sibling = closed.last, sibling.record.merge == merge {
                closed.removeLast()
                ClosedWindows.take(sibling.record.id)
                let tucked = Browser(record: sibling.record)
                tucked.mergeID = merge
                tucked.tucked = true
                open(tucked, frame: browser.window?.frame ?? sibling.record.rect)
            }
            OneWindow.tidy()
        }
        save()
        return true
    }

    /// Closed windows of `spaces` closed since `cutoff` (nil: all of them),
    /// gone with the history: ⇧⌘T no longer brings back a window whose pages
    /// were cleared (#749).
    static func forgetClosed(spaces: Set<UUID>, since cutoff: Date?) {
        closed.removeAll { window in
            spaces.contains(window.record.space) && (cutoff.map { window.at >= $0 } ?? true)
        }
    }

    /// When the newest closed window was closed, to weigh against the newest
    /// closed tab.
    static var lastClosedAt: Date? {
        closed.last?.at
    }

    // MARK: - saving

    /// A window's state as a record: frame, space, and — for any but the
    /// oldest, or when it is going away — its rows.
    static func record(of browser: Browser, rows: Bool, keeping: Bool = false) -> WindowRecord {
        var record = browser.record
        record.sharedPinOwner = browser.prefs.reusesSharedPins
            ? browser.sharedPinOwner : nil
        record.space = browser.spaceID
        // Its own frame, never the full-screen size a fit gave it meanwhile.
        if let window = browser.window {
            record.frame = NSStringFromRect(OneWindow.ownFrame(of: window))
        }
        if rows {
            record.rows = browser.allRows(keeping: keeping)
        }
        record.merge = browser.mergeID
        record.tucked = browser.tucked ? true : nil
        record.folded = browser.folded ? true : nil
        record.pinless = browser.pinless ? true : nil
        return record
    }

    private static var file: URL {
        Store.file("windows.json")
    }

    /// The windows that are written down, oldest first: popups never come back.
    static var saved: [Browser] {
        all.filter { $0.regularWindow }
    }

    /// windows.json: the oldest window's frame and space first, then every
    /// other window whole.
    static func save(now: Bool = false) {
        guard let primary else {
            return
        }
        var records = [record(of: primary, rows: false)]
        records[0].rows = [:]
        for browser in saved.dropFirst() {
            records.append(record(of: browser, rows: true))
        }
        // Last time's other windows, while they haven't been brought back:
        // as they were written, not dropped. They come back once the first
        // window is on screen, and a launch for a small window can end
        // before one ever is.
        if !restored {
            records = carried(records, over: read())
        }
        // Frozen before it goes to the Disk queue.
        let snapshot = records
        Disk.write(file, now: now) { try? JSONEncoder().encode(snapshot) }
    }

    /// The windows open, then last time's that aren't among them: each
    /// window once, an open one as it is now. Appending the file whole wrote
    /// a window brought up before the others twice, and the file doubled up
    /// from save to save until they were brought back.
    static func carried(_ open: [WindowRecord], over stored: [WindowRecord]) -> [WindowRecord] {
        var seen = Set(open.map(\.id))
        return open + stored.dropFirst().filter { seen.insert($0.id).inserted }
    }

    /// Soon, not now: a window being dragged moves many times a second.
    static func saveSoon() {
        guard !saving else {
            return
        }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            saving = false
            save()
        }
    }
    private static var saving = false

    static func read() -> [WindowRecord] {
        guard let data = try? Data(contentsOf: file) else {
            return []
        }
        if let records = try? JSONDecoder().decode([WindowRecord].self, from: data) {
            return records
        }
        // Every other window's tabs are in this file: set aside and the
        // newest copy that reads brought back (idea 1458), never written
        // over with none.
        let kept = Store.recover(file) { (try? JSONDecoder().decode([WindowRecord].self, from: $0)) != nil }
        return kept.flatMap { try? JSONDecoder().decode([WindowRecord].self, from: $0) } ?? []
    }

    /// Filter both stores before any window opens (see Session.startFresh).
    /// The oldest window of each profile owns its session files; its rows
    /// in windows.json only fill in missing files, never overwrite them.
    static func startFresh(spaces: [Space]) {
        let settings = Store.settings
        let sessions = Session.startFresh(spaces: spaces.map(\.id), mirroring: settings.bool(forKey: "tabs.mirror"))
        let records = read()
        guard records.count > 1, let first = records.first else {
            return
        }
        let profiles = Dictionary(spaces.map { ($0.id, $0.profileID) }, uniquingKeysWith: { first, _ in first })
        let profilesWithKeptTabs = Set(spaces.filter { sessions[$0.id]?.hasUnpinnedTabs == true }.map(\.profileID))
        let firstProfile = profiles[first.space] ?? Profile.personalID
        var owners: [UUID: UUID] = [firstProfile: first.id]
        var kept: Set<UUID> = profilesWithKeptTabs.contains(firstProfile) ? [first.id] : []
        var filtered = [first]
        for var record in records.dropFirst() {
            let profile = profiles[record.space] ?? Profile.personalID
            let ownsFiles = owners[profile] == nil
            if ownsFiles {
                owners[profile] = record.id
            }
            var rows: [String: Session.Shape] = [:]
            for (key, row) in record.rows {
                let file = UUID(uuidString: key).flatMap { sessions[$0] }
                if ownsFiles, file != nil {
                    continue
                }
                rows[key] = Session.fresh(row, discardingTwins: file?.discardedTwins ?? [])
            }
            record.rows = rows
            if (ownsFiles && profilesWithKeptTabs.contains(profile))
                || rows.values.contains(where: { $0.tabs.contains { $0.pin == nil } }) {
                kept.insert(record.id)
            }
            filtered.append(record)
        }
        let merging = settings.bool(forKey: "profiles.oneWindow")
        var previousCount = 0
        while kept.count > previousCount {
            previousCount = kept.count
            let retained = filtered.filter { kept.contains($0.id) }
            // Keep the original file owner so a later window cannot take
            // over its session. That owner can be tucked inside a different
            // merged window, which needs to keep its visible profile too.
            for record in retained {
                let profile = profiles[record.space] ?? Profile.personalID
                if let owner = owners[profile] {
                    kept.insert(owner)
                }
            }
            if merging {
                let merges = Set(retained.compactMap(\.merge))
                for record in filtered where record.merge.map(merges.contains) == true {
                    kept.insert(record.id)
                }
            }
        }
        kept.insert(first.id)
        let snapshot = filtered.filter { kept.contains($0.id) }
        Disk.write(file, now: true) { try? JSONEncoder().encode(snapshot) }
    }

    /// At launch, once the first window is up.
    static func restoreOnce() {
        guard !restored else {
            return
        }
        restored = true
        restore()
    }
    private static var restored = false

    /// At launch: the other windows there were, each as it was left.
    static func restore() {
        let records = read()
        guard records.count > 1 else {
            return
        }
        // Merged windows come back merged (see OneWindow.swift): the one
        // you were in on screen, the others tucked behind it.
        let merging = OneWindow.on
        if merging, let primary {
            primary.mergeID = records[0].merge
        }
        for record in records.dropFirst() {
            let browser = Browser(record: record)
            if merging, let merge = record.merge {
                browser.mergeID = merge
                browser.tucked = record.tucked == true
            } else if record.merge == nil {
                // Out of sight on its own (see outOfSight), it stays so
                // until a space of its profile is chosen.
                browser.tucked = record.tucked == true
            }
            open(browser, frame: record.rect)
        }
        if merging,
           let primary,
           records[0].tucked == true,
           let head = OneWindow.siblings(of: primary).first(where: { !$0.tucked }) {
            bring(head, over: primary)
        }
        if merging {
            OneWindow.tidy()
        }
        // The first window in front, as the app opens; not while they are
        // kept away. Of a merged window, the one on screen.
        DispatchQueue.main.async {
            guard !keptAway, let primary else {
                return
            }
            (OneWindow.head(of: primary) ?? primary).window?.makeKeyAndOrderFront(nil)
        }
    }

    /// Quitting: every window written, now.
    static func flush() {
        for browser in all {
            browser.flushSession()
        }
        save(now: true)
        // A visit or an icon from the last second or so, still waiting to be
        // written.
        Profiles.flushHistories()
        Spaces.flushHistories()
        Favicons.shared.flush()
    }

    /// The window has moved or changed size.
    static func watchFrames() {
        guard watching.isEmpty else {
            return
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    let window = note.object as? NSWindow
                    guard let browser = browser(for: window) else {
                        return
                    }
                    saveSoon()
                    // A live resize (a split's divider dragged) fits once it ends.
                    // Animated zoom/Fill emits rapid didResize notifications; coalesce fitTucked.
                    if name == NSWindow.didResizeNotification, window?.inLiveResize == false {
                        fitTuckedTicket += 1
                        let ticket = fitTuckedTicket
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak browser] in
                            guard ticket == fitTuckedTicket,
                                  let browser,
                                  browser.window?.inLiveResize == false else {
                                return
                            }
                            OneWindow.fitTucked(around: browser)
                        }
                    }
                }
            })
        }
        // Once in full screen, the tucked windows at its size (OneWindow.fit),
        // and again once a live resize of it ends; once out of it, back at
        // their own.
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didEndLiveResizeNotification] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    fitTuckedTicket += 1
                    guard let browser = browser(for: note.object as? NSWindow) else {
                        return
                    }
                    OneWindow.fitTucked(around: browser)
                }
            })
        }
        watching.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: nil,
            queue: .main
        ) { note in
            MainActor.assumeIsolated {
                fitTuckedTicket += 1
                guard let browser = browser(for: note.object as? NSWindow) else {
                    return
                }
                OneWindow.unfitTucked(around: browser)
            }
        })
        watching.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow else {
                    return
                }
                closing(window)
            }
        })
    }
    private nonisolated(unsafe) static var watching: [Any] = []
    @MainActor private static var fitTuckedTicket = 0
}

extension Browser {
    /// How a menu names this window: the page in front, as the Window menu
    /// does, and the space when there are spaces.
    var windowName: String {
        let page = active.map { $0.isBlank ? "New Tab" : $0.label } ?? "Window"
        var name = privateWindow ? "\(page) — Private" : prefs.usesSpaces ? "\(page) — \(space.name)" : page
        if Profiles.shared.several {
            name += " (\(Profiles.shared.profile(profileID).name))"
        }
        return name
    }
}
