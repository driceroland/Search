import Combine
import ImageIO
import SwiftUI
import WebKit

// One web view per tab, kept alive for as long as the tab is. Switching tabs
// takes the old view out of the window and puts the new one in — the page does
// not reload, does not lose its scroll position, and does not forget what you
// typed into it. That is the whole trick behind switching feeling instant.
//
// Kept alive, that is, while it is worth what it costs. A tab nobody has
// looked at for half an hour gives its view back (see `sleep(picture:)`) and
// keeps what it takes to come back exactly where it was.

enum Web {
    /// Where Search's own page scripts run, and where their messages come
    /// from: a world of their own beside the page's. They see the same page,
    /// and the page sees none of them — no variable of theirs, and no
    /// `window.webkit`, which Safari never shows a page and which sites read
    /// as an app's embedded web view rather than a browser. Google answered
    /// that with a CAPTCHA every few searches, and refused sign-ins as "not
    /// secure" (24 Sep 2026). Only Search's passkey patch has to stand in
    /// the page's own world, and nothing there leads back to it.
    @MainActor static let world = WKContentWorld.world(name: "Search")

    /// Every handler of Search's taken off a controller: in its own world,
    /// and in the page's, where they all were before 24 Sep 2026 — a tab
    /// opened by a link inherits its opener's configuration, handlers
    /// included, and registering a name twice is a hard crash.
    @MainActor static func release(_ controller: WKUserContentController) {
        for name in [
            ScrollRelay.name,
            VeilRelay.name,
            FormRelay.name,
            ImageRelay.name,
            MediaKeys.name,
            StoreRelay.name,
            PasskeyRelay.name,
            MiddleRelay.name,
            IconRelay.name,
            PopupGestureRelay.name,
            DuskRelay.name,
            TranslateRelay.name,
            PageDrafts.name,
            MeetPiPRelay.name,
            SelectionRelay.name,
            YouTubeAmbient.name,
            CardRelay.name,
        ] {
            controller.removeScriptMessageHandler(forName: name, contentWorld: world)
            controller.removeScriptMessageHandler(forName: name, contentWorld: .page)
        }
        controller.removeScriptMessageHandler(forName: HoveredLink.name, contentWorld: .defaultClient)
    }

    /// What every view says it is after "AppleWebKit … (KHTML, like Gecko)"
    /// — web tabs and extension views alike (see Extensions.init).
    ///
    /// The version is the Safari this Mac has, since its WebKit is the one
    /// every tab runs on. A fixed number went out of date with every macOS:
    /// a page told "Safari 26" by an engine that is Safari 18 sends what the
    /// engine can't run.
    static let userAgentName = "Version/\(safariVersion) Safari/605.1.15"

    private static var safariVersion: String {
        for path in ["/System/Cryptexes/App/System/Applications/Safari.app", "/Applications/Safari.app"] {
            if let version = Bundle(path: path)?.infoDictionary?["CFBundleShortVersionString"] as? String {
                return version
            }
        }
        // Safari can't be read: say the Safari this macOS shipped with, the
        // oldest its WebKit can be. Under-claiming gets a page older code
        // that still runs; over-claiming is what this avoids.
        //
        // This hardly ever runs. Safari can't be removed from modern macOS,
        // so reading the installed Safari above should always work. The
        // formula only matters if that read fails.
        //
        // From macOS 26 Safari shares its number; before, it was 3 ahead (14 -> 17, 15 -> 18).
        let os = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return os >= 26 ? "\(os).0" : "\(os + 3).0"
    }

    /// One pool for every tab. The property is deprecated and said to do
    /// nothing now, but a configuration without it gets a pool of its own
    /// when its view is made — so every new tab started a web process from
    /// cold, fonts registered and all, on the main thread, before its page
    /// could begin: 41 to 59 ms from a bookmark or Return to the load
    /// starting, the window stuck meanwhile. Sharing one lets WebKit have
    /// the next process ready: 9 to 10 ms, for the same memory and the same
    /// number of processes (measured with ./bench bookmark URL new, 24 Sep 2026).
    /// It also carries Search's geolocation provider (see SiteLocation),
    /// which asks macOS nothing until a page you allowed wants a position.
    static let pool: WKProcessPool = {
        let pool = WKProcessPool()
        SiteLocation.provide(pool)
        return pool
    }()

    /// `space`: the space the tab belongs to, when it is not the one on
    /// screen — a parked row made ahead of time (see Spaces.swift).
    /// `store`: a shy tab's own, for one opened from it — a link followed
    /// out of a private page is still signed in to whatever that page was.
    static func configuration(
        shy: Bool = false,
        space: UUID? = nil,
        store: WKWebsiteDataStore? = nil
    ) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        // The real store, not the ephemeral one: staying signed in between
        // launches is the difference between a browser and a preview pane. A
        // shy tab gets its own store, which exists only while it does — its own
        // cookies, its own sign-ins, and nothing left behind when it closes.
        // With spaces on, each space's tabs share a store of that space's.
        config
            .websiteDataStore = store ??
            (shy ? .nonPersistent() : MainActor.assumeIsolated { Spaces.store(for: space ?? Spaces.current) })
        // A private tab's store is made right here and is in no list, so the
        // proxy is put on it here too, or a private tab alone would go direct.
        if shy {
            let own = config.websiteDataStore
            MainActor.assumeIsolated {
                BrowserProxy.shared.attach(
                    own,
                    profile: Spaces.profile(of: space ?? Spaces.current),
                    private: true
                )
            }
        }
        // Web notifications go through the store (see Notifications.swift);
        // a private tab's is left without, and a page there is refused.
        if !shy {
            let kept = config.websiteDataStore
            MainActor.assumeIsolated { SiteNotifications.shared.attach(kept) }
        }
        config.processPool = Web.pool
        // A test run's pretend camera and microphone (see ExtensionCapture).
        if #available(macOS 15.4, *), Store.testing {
            ExtensionCapture.mockDevices(config.preferences)
        }
        // Chrome extensions see every page but a private one, unless Settings
        // › Extensions lets one in, and WebKit then lets in only that one.
        // The controller has to be there when the view is made; it can't be
        // added after.
        if #available(macOS 15.4, *) {
            MainActor.assumeIsolated {
                let id = space.map(Spaces.profile(of:))
                    ?? store.flatMap(Profiles.profile(of:))
                    ?? store?.identifier.map(Spaces.profile(of:))
                    ?? Spaces.profile(of: Spaces.current)
                let owner = Extensions.of(id)
                if !shy || owner.contexts.values.contains(where: \.hasAccessToPrivateData) {
                    owner.attach(config)
                }
            }
        }
        // Left alone, WKWebView says only "AppleWebKit … (KHTML, like Gecko)" —
        // no browser, no version. Google reads that as something it doesn't
        // recognise and serves the stripped-back page from a decade ago:
        // no side panel, no dark mode, none of the modern tabs. Naming a
        // version turns it into the same string Safari sends, and the modern
        // page comes back.
        config.applicationNameForUserAgent = Web.userAgentName
        config.allowsAirPlayForMediaPlayback = true
        // Off by default on macOS, which is why a full-screen button on a video
        // did nothing at all: the page asks, and WebKit refuses without a word.
        config.preferences.isElementFullscreenEnabled = true
        // WebKit's synchronous popup check rejects async POST sign-ins.
        // The UI delegate instead consumes a recent trusted interaction
        // recorded in Search's isolated world (see PopupGesture.swift).
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        // Sound waits for a click, as everywhere; video too when Settings
        // says videos wait (Never Auto-Play, in Safari's words).
        config.mediaTypesRequiringUserActionForPlayback = Web.playback
        MainActor.assumeIsolated {
            PrivacySignal.apply(to: config, shy: shy)
            ClickIDs.apply(to: config.preferences, shy: shy)
        }
        HTTPSFirst.apply(to: config)
        // Answers nothing but a site let reach this Mac's servers; it can't
        // be added once the view is made.
        MainActor.assumeIsolated { config.setURLSchemeHandler(LocalServers.shared, forURLScheme: LocalServers.scheme) }
        if Store.testing, !Store.measuring {
            config.preferences.inactiveSchedulingPolicy = .none
        }
        systemAndWebFonts(config.preferences)
        inspector(config.preferences)
        backspaceStays(config.preferences)
        tabLinks(config.preferences)
        NativePiP.allow(config.preferences)
        return config
    }

    /// What a page may not play until it is clicked or a key pressed, as
    /// Settings › Auto-play says: sound (Stop Media with Sound), video as
    /// well (Never Auto-Play), or nothing (Allow All Auto-Play).
    static var playback: WKAudiovisualMediaTypes {
        if Store.settings.bool(forKey: Preferences.waitsKey) {
            return .all
        }
        return Store.settings.bool(forKey: Preferences.soundKey) ? [] : .audio
    }

    /// Every live page view, for preferences that apply across windows and for the bench.
    @MainActor static let pages = NSHashTable<PageView>.weakObjects()

    /// Closes a view's page now, as freeing the view would. The name is
    /// outside the public framework, so it is asked first.
    @MainActor static func close(_ web: WKWebView) {
        let close = NSSelectorFromString("_close")
        if web.responds(to: close) {
            web.perform(close)
        }
    }

    /// How long a view a tab let go of may stay in memory before its page
    /// is closed by hand (#1806): time for WebKit's own answers to the
    /// view's last calls, which hold it, to come back.
    static let heldGrace: TimeInterval = 2

    /// Closes the page of a view nobody should be using any more, if
    /// something still holds the view after `delay` (#1806). The view is
    /// never shown again: a tab builds a new one when it wakes.
    @MainActor static func close(_ web: WKWebView, ifHeldFor delay: TimeInterval) {
        weak let held = web
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated {
                if let held {
                    close(held)
                }
            }
        }
    }

    /// Ends `web`'s page process if WebKit says it has stopped answering
    /// (its own responsiveness timer, the one behind Safari's "This webpage
    /// is not responding"). True if it was ended. Pages of the same site
    /// sharing that process were stuck with it, and come back as theirs is
    /// next shown (Browser.pageProcessEnded). `responsive` is for tests.
    @MainActor static var responsiveInTest: ((WKWebView) -> Bool)?
    @MainActor static func endIfHung(_ web: WKWebView, responsive: ((WKWebView) -> Bool)? = nil) -> Bool {
        let ask = "_webProcessIsResponsive", end = NSSelectorFromString("_killWebContentProcessAndResetState")
        guard web.responds(to: end), !closed(web) else {
            return false
        }
        let answering: Bool
        if let responsive {
            answering = responsive(web)
        } else {
            guard web.responds(to: NSSelectorFromString(ask)) else {
                return false
            }
            answering = web.value(forKey: ask) as? Bool ?? true
        }
        guard !answering else {
            return false
        }
        // Not _killWebContentProcess, which on macOS 27 leaves the process
        // running.
        web.perform(end)
        return true
    }

    /// Whether a view's page has been closed: it has no process any more.
    /// For the bench (Tests/closed_process.py).
    @MainActor static func closed(_ web: WKWebView) -> Bool {
        let key = "_webProcessIdentifier"
        guard web.responds(to: NSSelectorFromString(key)) else {
            return false
        }
        return (web.value(forKey: key) as? Int ?? 0) <= 0
    }

    /// WebKit's "developer extras": Inspect Element in a page's right-click
    /// menu, and the Web Inspector the View menu opens (see Inspector.swift).
    /// isInspectable alone only lets Safari's Develop menu reach the page.
    /// The name is outside the public framework, so it is asked first.
    /// A page the Web Inspector reaches, as every tab's is: Safari's Develop
    /// menu and Inspect Element both. The side panel's website follows the
    /// same rule through this.
    @MainActor static func inspectable(_ web: WKWebView) {
        if #available(macOS 13.3, *) {
            web.isInspectable = true
        }
        inspector(web.configuration.preferences)
    }

    /// Keep sites from seeing user-installed fonts. This also avoids
    /// missing canvas glyphs in WebKit's local font fallback (#2497).
    static func systemAndWebFonts(_ preferences: WKPreferences) {
        let set = NSSelectorFromString("_setShouldAllowUserInstalledFonts:")
        guard preferences.responds(to: set), let method = preferences.method(for: set) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method, to: Setter.self)(preferences, set, false)
    }

    static func inspector(_ preferences: WKPreferences, on: Bool = true) {
        let set = NSSelectorFromString("_setDeveloperExtrasEnabled:")
        guard preferences.responds(to: set) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, on)
    }

    /// WebKit's ⌫ as Back and ⇧⌫ as Forward, off as in Safari (#1161).
    /// Back is ⌘[, or what Settings gives it. Settings › Keyboard & Mouse ›
    /// Backspace goes back turns it on (idea 1120): WebKit then goes back
    /// only for a ⌫ nothing in the page took — not in a field or editable
    /// text, not one the page stopped — with no ⌘, ⌥ or ⌃ held.
    static func backspaceStays(_ preferences: WKPreferences) {
        backspace(preferences, goesBack: Store.settings.bool(forKey: Preferences.backspaceKey))
    }

    static func backspace(_ preferences: WKPreferences, goesBack: Bool) {
        let set = NSSelectorFromString("_setBackspaceKeyNavigationEnabled:")
        guard preferences.responds(to: set) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, goesBack)
    }

    /// The switch turned: every page open now follows it, without a reload.
    /// A page's preferences are its configuration's, shared, and WebKit
    /// hands a change on to the page.
    @MainActor static func backspaceEverywhere() {
        for page in pages.allObjects {
            backspaceStays(page.configuration.preferences)
        }
    }

    /// Tab goes to every link on a page too, not only to fields and
    /// buttons: Safari's "Press Tab to highlight each item on a webpage",
    /// off there as here (#2107). ⌥Tab does the other one either way, which
    /// WebKit decides. Buttons and other controls also follow the Mac's own
    /// System Settings › Keyboard › Keyboard navigation, as in Safari.
    static func tabLinks(_ preferences: WKPreferences) {
        preferences.tabFocusesLinks = Store.settings.bool(forKey: Preferences.tabLinksKey)
    }

    /// The switch turned: every page open now follows it, without a reload.
    @MainActor static func tabLinksEverywhere() {
        for page in pages.allObjects {
            tabLinks(page.configuration.preferences)
        }
    }
}

/// WKWebView can pause a page's media, but not mute it and let it keep
/// playing, the one thing a tab's own speaker does everywhere else. WebKit
/// has that mute one call down from the public framework: the one Safari's
/// own tabs use, the page's JavaScript none the wiser. The names are asked
/// for first, the way `inspector(_:on:)` above asks, and a WebKit without
/// them leaves the tab heard rather than falling over.
enum Muter {
    /// `_mediaMutedState` is a bitmask. Its low bit is the page's own
    /// sound, the only one a tab's speaker should touch: the others are the
    /// camera and the microphone, someone else's to turn off.
    static func set(_ muted: Bool, on web: WKWebView) {
        let get = NSSelectorFromString("_mediaMutedState")
        let set = NSSelectorFromString("_setPageMuted:")
        guard web.responds(to: get), web.responds(to: set) else {
            return
        }
        typealias Read = @convention(c) (AnyObject, Selector) -> UInt
        typealias Write = @convention(c) (AnyObject, Selector, UInt) -> Void
        let state = unsafeBitCast(web.method(for: get), to: Read.self)(web, get)
        unsafeBitCast(web.method(for: set), to: Write.self)(web, set, muted ? state | 1 : state & ~UInt(1))
    }
}

/// Sites you let play sound by themselves, from the site card: Safari's
/// per-site Allow All Auto-Play (#223). Every other site follows Settings ›
/// Auto-play: Stop Media with Sound, the default, keeps sound waiting for a
/// click; Allow All Auto-Play lets every site play with its sound; Never
/// Auto-Play lets no site play by itself, whatever its card says. A site's
/// switch is remembered, as its zoom is, and never from a private tab.
///
/// WebKit takes it for each page as it loads, through the page's own
/// preferences, under a name outside the public framework — asked for
/// first, as `Muter` asks, so a WebKit without it only leaves the site
/// waiting for a click. Its values, checked on macOS 26: 0 the default,
/// 1 allow, 2 allow without sound, 3 deny.
enum Autoplay {
    private static func key(_ host: String) -> String {
        "autoplay." + host
    }

    static func allowed(_ host: String) -> Bool {
        Store.settings.bool(forKey: key(host))
    }

    /// Off keeps nothing, as a site at the usual zoom keeps nothing.
    static func set(_ on: Bool, for host: String) {
        if on {
            Store.settings.set(true, forKey: key(host))
        } else {
            Store.settings.removeObject(forKey: key(host))
        }
    }

    /// For a page about to load at `url`, in a view made with `made`:
    /// allowed to play, held to what Settings › Auto-play says now, or left
    /// alone. WebKit fixes `made` when the view is made, so a tab open
    /// before the choice moved — and a link opened from it, with a copy of
    /// its configuration — kept the old answer until it slept. The page's
    /// own policy says what the choice says instead, from its next load.
    static func apply(
        to preferences: WKWebpagePreferences,
        for url: URL,
        shy: Bool,
        made: WKAudiovisualMediaTypes
    ) {
        let waits = Store.settings.bool(forKey: Preferences.waitsKey)
        let all = !waits && Store.settings.bool(forKey: Preferences.soundKey)
        let policy: Int
        if all || (!waits && !shy && url.host().map(allowed) == true) {
            policy = 1
        } else if waits, !made.contains(.video) {
            policy = 3
        } else if !waits, made != .audio {
            // Made under Never or Allow All: sound waits again.
            policy = 2
        } else {
            return
        }
        let set = NSSelectorFromString("_setAutoplayPolicy:")
        guard preferences.responds(to: set) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, policy)
    }
}

/// How far down its page a tab is. Its own object, watched by the fill in
/// the tab's pill alone: as part of the tab, every percent scrolled re-ran
/// everything that watches the tab — the page's stage, the buttons, the
/// row — two to four milliseconds of the window's time each, while WebKit
/// needed that thread to put the scrolled page on screen.
@MainActor
final class Reading: ObservableObject {
    @Published var value: Double = 0
}

/// Kept off `Tab`, so a load redraws only the views that show it.
@MainActor
final class Navigation: ObservableObject {
    @Published fileprivate(set) var loading = false
    @Published fileprivate(set) var canGoBack = false
    @Published fileprivate(set) var canGoForward = false
}

/// A tab's sideways swipe, for its disc alone (see `Tab.pulling`).
final class Pulling: ObservableObject {
    @Published var pull: Pull?
}

/// The fill itself: the grey that grows from the left of the tab you are on
/// as you read down its page, in a width it is given.
struct ReadingFill: View {
    @ObservedObject var meter: Reading
    let width: CGFloat

    var body: some View {
        Rectangle()
            .fill(Palette.ink.opacity(0.055))
            .frame(width: width * meter.value)
            .animation(Motion.timed(.easeOut(duration: 0.15)), value: meter.value)
    }
}

@MainActor
final class Tab: ObservableObject, Identifiable, HandsKeysBack {
    let id = UUID()

    /// The page. Built the first time anyone asks for it, not when the tab
    /// is — a session of twenty tabs coming back is twenty objects, not
    /// twenty web views and their processes fighting the first frame.
    var web: PageView {
        if let built {
            return built
        }
        let view = build()
        built = view
        return view
    }
    /// The web view if there is one yet, for the callers that must not be
    /// the reason there is.
    private(set) var built: PageView? {
        didSet { contentController = built?.configuration.userContentController }
    }
    /// The page's scripts and rules, kept from when it was built: a web
    /// view's `configuration` is a copy made afresh at every reading, which
    /// cost more than everything else done at a link followed.
    private(set) var contentController: WKUserContentController?
    /// How its page is to be made. A tab brought back from the last
    /// session has none until it is built: each configuration is a few
    /// WebKit objects (preferences, a content controller, the page's own
    /// preferences), and with hundreds of tabs that sleep all day they were
    /// most of what a tab cost. Only the store is decided at once, because
    /// it says where the tab's sign-ins are (see `store`).
    private var made: WKWebViewConfiguration?
    private var configuration: WKWebViewConfiguration {
        get {
            if let made {
                return made
            }
            let config = Web.configuration(shy: shy, store: store)
            made = config
            return config
        }
        set {
            made = newValue
            store = newValue.websiteDataStore
        }
    }
    let extensionReturn = ExtensionReturnNavigation()

    /// A typed address may go into history alongside the page it redirects
    /// to, but only if it was this navigation that reached that page.
    var typedAddress: (url: URL, at: Date, navigation: WKNavigation?)?
    /// An address typed with no scheme that the field sent to https://
    /// (Address.url): tried over http:// once if https:// can't connect
    /// (HTTPSGuess, #2618). Cleared once used or replaced.
    var httpsGuess: URL?

    func finishTypedAddress(_ navigation: WKNavigation?) -> URL? {
        guard let navigation, let typedAddress, typedAddress.navigation === navigation else {
            return nil
        }
        self.typedAddress = nil
        return Date().timeIntervalSince(typedAddress.at) < 30 ? typedAddress.url : nil
    }

    /// Whether its page was made with the extension controller in it — every
    /// ordinary tab, and a private one only when extensions were allowed
    /// there as it was made (a controller can't be added to a page later).
    @available(macOS 15.4, *)
    @MainActor var extensionOwner: Extensions {
        if let owner = made?.webExtensionController?.delegate as? Extensions {
            return owner
        }
        let id = (delegate as? Browser)?.profileID ?? Profiles.profile(of: store)
            ?? store.identifier.map(Spaces.profile(of:)) ?? Profile.personalID
        return Extensions.of(id)
    }
    @available(macOS 15.4, *)
    var carriesExtensions: Bool {
        configuration.webExtensionController != nil
    }
    /// Where its cookies and sign-ins are kept.
    private(set) var store: WKWebsiteDataStore
    /// Whoever handles navigation and windows for this page; applied when
    /// the page is built, whenever that is.
    weak var delegate: (WKNavigationDelegate & WKUIDelegate)? {
        didSet {
            built?.navigationDelegate = delegate
            built?.uiDelegate = uiDelegate(delegate)
        }
    }
    /// An extension's page answers WebKit's question about recording the
    /// screen itself (see ExtensionCapture); held here, as WebKit doesn't.
    private var pageDelegate: NSObject?

    private func uiDelegate(_ delegate: (WKNavigationDelegate & WKUIDelegate)?) -> WKUIDelegate? {
        guard #available(macOS 15.4, *),
              let config = made,
              MainActor.assumeIsolated({ Extensions.ownsPages(config.userContentController) }) else {
            return delegate
        }
        let made = pageDelegate as? ExtensionPageDelegate ?? ExtensionPageDelegate()
        made.next = delegate
        pageDelegate = made
        return made
    }
    /// The stylesheet a page not yet built is to be armed with.
    private var veils = ""
    /// Private picks belong to this document, including when its tab moves windows.
    var passingVeils: [Veil] = []
    var passingCSS: String {
        passingVeils.map { "\n" + $0.rule }.joined()
    }

    @Published private(set) var title = "" {
        didSet {
            if title != oldValue {
                TidyTitles.saw(self)
            }
        }
    }
    @Published private(set) var address: URL? {
        didSet {
            if address != oldValue {
                clearPullRequestStatus()
            }
        }
    }
    @Published private(set) var pullRequestStatus: PullRequestStatus?
    private var pullRequestRead: UUID?
    private var pullRequestPreference: AnyCancellable?

    func clearPullRequestStatus() {
        if pullRequestRead != nil {
            pullRequestRead = nil
            built?.evaluateInSearch("window.__searchCancelPRRead?.()")
        }
        if pullRequestStatus != nil {
            pullRequestStatus = nil
        }
    }

    func readPullRequestStatus(enabled: Bool) {
        guard enabled,
              failure == nil,
              let view = built,
              let url = view.url,
              address == url,
              committed == url,
              let path = PullRequestStatus.path(for: url) else {
            return
        }
        clearPullRequestStatus()
        let read = UUID()
        pullRequestRead = read
        view.callInSearch(PullRequestStatus.inspect, arguments: [
            "address": url.absoluteString,
            "path": path,
        ]) { [weak self, weak view] value in
            // The URL alone isn't enough: Back, reload or off/on can bring
            // the very same address back while a result is on its way.
            guard let self, pullRequestRead == read else {
                return
            }
            pullRequestRead = nil
            guard let view,
                  built === view,
                  view.url == url,
                  address == url,
                  failure == nil,
                  let name = value as? String,
                  let state = PullRequestStatus(rawValue: name) else {
                return
            }
            pullRequestStatus = state
        }
    }
    /// The address of the page that is actually on screen. `address` moves
    /// to where the tab is going as soon as a load starts, while the page
    /// and its certificate are still the old one's: what is said about the
    /// connection, and which passwords a sign-in box is offered, go by this
    /// one, set when the new page has arrived.
    @Published private(set) var committed: URL?
    var printCancellations: PrintSheet.Cancellations?
    /// The view has drawn its first frame; until then the peek shows its
    /// skeleton (see PeekSkeleton). True from the start on a WebKit that
    /// doesn't say when.
    @Published private(set) var painted = false
    var pageAddress: URL? {
        committed ?? address
    }
    /// What the tab says at rest about where its page is (AtRest.swift):
    /// the document that arrived, never one only on its way. A page that
    /// opened this tab can write into it while the address it asked for is
    /// still loading, and that address must not vouch for what it wrote.
    /// A tab with no view (asleep, restored) has only its address to say.
    var restAddress: URL? {
        if failure != nil, let failedAt {
            return failedAt
        }
        return built == nil ? address : committed
    }

    /// Where the last load was going when it failed before arriving — a
    /// refused connection, a host that isn't there, a broken certificate —
    /// as WebKit's error names it (NSURLErrorFailingURLErrorKey), never as
    /// the page says it. WebKit puts its own address back to the page still
    /// underneath; the tab says, copies and reloads this one instead, as
    /// Safari and Chrome do (idea 1080): an OAuth code sent to a localhost
    /// port nothing listens on can be copied out. Only while the failure is
    /// up over the page: anything else that moves the tab lets it go.
    private(set) var failedAt: URL? {
        didSet { steps() }
    }

    /// The failure that `Browser.fail` has just put up was a load to `url`.
    func failed(at url: URL?) {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return
        }
        failedAt = url
        address = url
    }

    private(set) var documentGeneration: UInt64 = 0

    func didCommit() {
        documentGeneration &+= 1
        needsTopColor = true
        if pageColor != nil {
            pageColor = nil
        }
        passingVeils = []
        codeFieldID = nil
        built?.clearMessageCodeHint()
        built?.stopSmartZoom()
        clearPullRequestStatus()
        if let page = built, page.navigationRevision != 0 {
            page.navigationMode = nil
        }
        lastHeard = nil
        built?.draftFrames.removeAll()
        popupGesture.clear()
        // A woken page has its sessionStorage and its place back; later
        // ones don't get them.
        let session = KeptSession.committed(self), place = KeptPlace.committed(self)
        if session || place {
            arm(hiding: veils)
        }
        // What the old page was refused went with it.
        if !blockedPopups.isEmpty {
            blockedPopups = []
        }
        // A translated page is gone; its frames with it.
        if translator != nil || translation != nil || !translateFrames.isEmpty {
            translationGone(sleeping: false)
        }
        // A new document: whatever the old one waited for under its field
        // went with it.
        if let built {
            Passkeys.shared.forget(built)
        }
        // What was paused from the tab went with the old page's tracks, and
        // what it waited for with the old page.
        dropWaiting()
        cameraPaused = false
        microphonePaused = false
        // Its videos too: the new one says when one of its own plays.
        playingVideo = false
        // about:blank too: a document another page wrote into (an opener
        // sending its window there, then writing) is that page's, not the
        // one before it, and is offered nothing that belonged to it.
        if let built {
            if let url = built.url {
                committed = url
            }
            PrintSheet.didCommit(self)
            DevToolsPackages.documentChanged(built)
        }
        // A link followed out of an article is a page, not an article: ⇧⌘R
        // reads it rather than reloading it, and the article's corner goes.
        reader = false
        // Whatever failed before it, this page is the one on screen now.
        if failedAt != nil {
            failedAt = nil
            if let url = built?.url, url.absoluteString != "about:blank" {
                address = url
            }
        }
        // A page arrived after all: the address is its own again.
        if held != nil, let url = built?.url, url.absoluteString != "about:blank" {
            held = nil
            address = url
        }
    }

    /// An address the tab shows, and reports to extensions, without loading
    /// it (see ExtensionAuth.handOver). The page on screen stays. WebKit
    /// going back to that page's address as the cancelled load unwinds is not
    /// a move, so the observer below lets it pass. The page is WebKit's own
    /// current item, not `committed`, which a same-site load in progress has
    /// already moved on.
    private(set) var held: URL?
    private var heldOver: URL?

    func hold(_ url: URL) {
        held = url
        heldOver = built?.backForwardList.currentItem?.url
        address = url
        failure = nil
    }
    /// Views read these from `nav`: read through the tab, a view isn't redrawn when they change.
    let nav = Navigation()
    private(set) var loading: Bool {
        get { nav.loading }
        set {
            if nav.loading != newValue {
                nav.loading = newValue
            }
        }
    }
    private(set) var canGoBack: Bool {
        get { nav.canGoBack }
        set {
            if nav.canGoBack != newValue {
                nav.canGoBack = newValue
            }
        }
    }
    private(set) var canGoForward: Bool {
        get { nav.canGoForward }
        set {
            if nav.canGoForward != newValue {
                nav.canGoForward = newValue
            }
        }
    }
    /// Set when the page never arrived — no host, no network, a refused
    /// connection, a process that kept dying. Shown in place of the page
    /// rather than in a dialog.
    @Published var failure: String? {
        didSet {
            if failure == nil {
                dead = false
                if failedAt != nil {
                    failedAt = nil
                }
                // A page came, or the tab went elsewhere: no more tries.
                if dnsRetryMade {
                    dnsRetry.stop()
                }
            } else {
                clearPullRequestStatus()
            }
        }
    }
    /// Tries at a page that failed on its lookup (DNSRetry.swift).
    private(set) lazy var dnsRetry: DNSRetry = {
        dnsRetryMade = true
        return DNSRetry(tab: self)
    }()
    private var dnsRetryMade = false
    /// How far down the page you are, nought to one. The tab's own pill fills
    /// with it. Kept apart from the rest of the tab (see Reading): it changes
    /// all the way down a page, and only the fill has any use for it.
    let meter = Reading()
    /// How long the page is, in screens of it: one for a page that doesn't
    /// scroll. Read with the meter, from the same report; nothing is drawn
    /// from it as it changes (see TabSwitcher's moons). None before the page
    /// has said.
    private(set) var screens: Double?
    var reading: Double {
        get { meter.value }
        set {
            if meter.value != newValue {
                meter.value = newValue
            }
        }
    }

    /// True while the page has been stripped back to its article.
    @Published private(set) var reader = false

    /// Asking the site for its markdown, which can take a moment; a second
    /// ⇧⌘R meanwhile is the same request, not another.
    private var seekingTwin = false

    /// Leaving reading mode reloads rather than putting the old markup back:
    /// restoring the HTML gives you a page that looks right and does nothing,
    /// because every listener the page had was thrown away with it.
    func toggleReader(_ done: @escaping (Bool) -> Void) {
        guard isWeb else {
            done(false)
            return
        }
        guard !reader else {
            reader = false
            web.reload()
            done(true)
            return
        }
        guard !seekingTwin else {
            return
        }
        guard Shared.prefs.readsTwins else {
            guess(done)
            return
        }
        seekingTwin = true
        let view = web
        let token = loadGeneration
        let page = view.url
        view.callAsyncJavaScript(Reader.twin, arguments: [:], in: nil, in: Web.world) { [weak self, weak view] result in
            guard let self,
                  let view,
                  self.loadGeneration == token,
                  self.built === view,
                  self.seekingTwin else {
                return
            }
            self.seekingTwin = false
            // Gone somewhere else while the twin was on its way: it belongs
            // to a page that isn't there any more, and so does the guess.
            guard view.url == page else {
                return
            }
            guard let found = try? result.get() as? [String: Any],
                  let text = found["text"] as? String,
                  let address = (found["url"] as? String).flatMap(URL.init(string:))
            else {
                self.guess(done)
                return
            }
            let twin = Markdown.page(text, base: address)
            guard !twin.html.isEmpty else {
                self.guess(done)
                return
            }
            let from = (found["from"] as? String).map { $0.isEmpty ? "markdown" : "\($0) · markdown" } ?? "markdown"
            let arguments: [String: Any] = [
                "html": twin.html,
                "title": twin.title ?? found["title"] as? String ?? "",
                "from": from,
                "sheet": Reader.sheet,
                "readerLook": Reader.look.rawValue,
            ]
            view.callAsyncJavaScript(Reader.show, arguments: arguments, in: nil, in: Web.world) { [weak self] result in
                let worked = (try? result.get()) as? String == "read"
                if worked {
                    self?.reader = true
                }
                done(worked)
            }
        }
    }

    /// The page's own article, worked out from the page (see Reader.script).
    private func guess(_ done: @escaping (Bool) -> Void) {
        let arguments: [String: Any] = ["sheet": Reader.sheet, "readerLook": Reader.look.rawValue]
        web.callAsyncJavaScript(Reader.script, arguments: arguments, in: nil, in: .page) { [weak self] result in
            let worked = (try? result.get()) as? String == "read"
            if worked {
                self?.reader = true
            }
            done(worked)
        }
    }

    /// The site's icon, for tabs set to wear one. From the cache the moment
    /// the tab has an address, and from the page a moment after it loads.
    @Published var icon: NSImage?
    /// The page's own colour: its background, else its theme-color. The
    /// address row takes it with Show only the site, as Arc's does
    /// (PageTint, Toolbar.swift).
    @Published private(set) var pageColor: NSColor?

    /// The letter a pinned tab is reduced to, and what a tab shows in place of
    /// an icon it doesn't have yet.
    var monogram: String {
        if let page {
            return String(page.title.prefix(1))
        }
        // A file on this Mac has no host: its name's first letter.
        if let address, address.isFileURL {
            let name = address.lastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: "/."))
            return name.first.map { String($0).uppercased() } ?? "•"
        }
        let host = address?.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
        return host.first.map { String($0).uppercased() } ?? "•"
    }

    func adoptIcon() {
        // Its own page's, while it is on that page: not the one another tab
        // of the site just drew.
        if page == nil, keepsLiveIcon() {
            return
        }
        // Set only when it is another picture: each setting draws this tab's
        // row again, and an icon arriving for a site sets it on every tab of
        // that site in every window.
        let new = page.map(\.glyph) ?? Favicons.shared.cached(for: address, shy: shy)
        if icon !== new {
            icon = new
        }
    }

    /// The icon this tab's own page changed to after loading, and the site
    /// and page it was drawn on. Gmail draws its unread count into its icon,
    /// and every profile's Gmail is the same address: the count is this
    /// tab's account's, not the site's, and kept for the site it went on
    /// every profile's pin (#2211); a tab's number drawn by an extension
    /// went on its neighbours' the same way (#1533).
    var liveIcon: (site: String, page: String, image: NSImage)?

    /// Whether the tab is still on the page its live icon was drawn on, and
    /// so wears it; one gone to another page lets it go.
    @discardableResult
    func keepsLiveIcon() -> Bool {
        guard let live = liveIcon,
              let address,
              Favicons.site(address) == live.site,
              Favicons.page(address) == live.page
        else {
            liveIcon = nil
            return false
        }
        if icon !== live.image {
            icon = live.image
        }
        return true
    }

    /// True while the caret is in something on the page that takes typing.
    @Published var typing = false
    /// True while the page has taken over the screen: from the moment
    /// WebKit has the page in its own full-screen window until it starts
    /// giving it back (see the fullscreenState watch in `build`), so the
    /// window's chrome steps aside and comes back while that window covers
    /// ours, and the page comes home once, at its own size.
    @Published var immersed = false {
        didSet {
            if immersed != oldValue {
                immersion.send(immersed)
            }
        }
    }
    /// `immersed`, once it has changed: $immersed speaks before the value
    /// is set, and what the window works out from it has to see the new one.
    let immersion = PassthroughSubject<Bool, Never>()

    /// True while this tab's page is out in the little window.
    @Published var floating = false {
        // Back in its tab, paused: the media keys go back as after any pause.
        didSet {
            if oldValue, !floating {
                rearmQuiet()
            }
        }
    }
    /// True while WebKit reports a video of this tab is out in macOS's native
    /// picture in picture (`_webView:hasVideoInPictureInPictureDidChange:`).
    @Published private(set) var inPictureInPicture = false
    /// Grace timer while `webkitSetPresentationMode('picture-in-picture')`
    /// settles asynchronously into WebKit's delegate callback.
    private var pictureInPictureGrace: DispatchWorkItem?
    /// True while window occlusion detection was turned off by us (see
    /// settleAwake), so it is restored only when we changed it.
    private var pausedOcclusion = false
    /// Whether the page is using the camera, the microphone or the screen
    /// (StageView.onCall), kept current by `callWatch`.
    @Published private(set) var onCall = false
    /// The camera and the microphone the page holds, each live, paused or
    /// not in use: what the tab's marks show (CaptureSign), kept current by
    /// `callWatch` with `onCall`.
    @Published private(set) var capture = Capture()
    private var callWatch: CallWatch?

    struct Capture: Equatable {
        var camera: WKMediaCaptureState = .none
        var microphone: WKMediaCaptureState = .none
        var any: Bool {
            camera != .none || microphone != .none
        }
    }

    /// The camera paused, or live again: the page keeps it, its picture
    /// black meanwhile, as a call's own camera button does. Only a camera
    /// the tab shows.
    ///
    /// A pause holds until it is undone from the tab: the page asking for
    /// the camera or the microphone again waits meanwhile (holdWhilePaused),
    /// and never has a live frame or sound. It goes with the document, as
    /// the page's tracks do.
    func pauseCamera(_ paused: Bool) {
        guard let built, built.cameraCaptureState != .none || capture.camera != .none else {
            return
        }
        cameraPaused = paused
        if built.cameraCaptureState != .none {
            built.setCameraCaptureState(paused ? .muted : .active) {}
        }
        if !paused {
            resumed()
        }
    }

    /// The microphone paused, or live again, the same way.
    func pauseMicrophone(_ paused: Bool) {
        guard let built, built.microphoneCaptureState != .none || capture.microphone != .none else {
            return
        }
        microphonePaused = paused
        if built.microphoneCaptureState != .none {
            built.setMicrophoneCaptureState(paused ? .muted : .active) {}
        }
        if !paused {
            resumed()
        }
    }

    /// Paused from the tab, and not resumed there yet.
    private var cameraPaused = false
    private var microphonePaused = false
    /// What the page asked for meanwhile: asked again once nothing is
    /// paused, or refused when the page goes.
    private var waiting: [(again: () -> Void, drop: () -> Void)] = []

    /// The page asking for the camera or the microphone (the same again, or
    /// either after stopping what it had) while either is paused from the
    /// tab: held until both are resumed there. WebKit's yes makes every
    /// device of the page live again at once, the paused ones included, so
    /// muting them after would let the page have them live meanwhile.
    func holdWhilePaused(again: @escaping () -> Void, drop: @escaping () -> Void) -> Bool {
        guard cameraPaused || microphonePaused else {
            return false
        }
        waiting.append((again, drop))
        showCapture()
        return true
    }

    private func resumed() {
        if !cameraPaused, !microphonePaused, !waiting.isEmpty {
            let asked = waiting
            waiting = []
            asked.forEach { $0.again() }
        }
        showCapture()
    }

    private func dropWaiting() {
        let asked = waiting
        waiting = []
        asked.forEach { $0.drop() }
    }

    private func showCapture() {
        guard let built else {
            return
        }
        let held = keepPaused(built)
        if capture != held {
            capture = held
        }
    }

    /// The marks: WebKit's states, with what is paused from the tab kept
    /// paused. A paused device live again by some other way is muted again
    /// at once; one the page waits for shows paused, to be resumed.
    private func keepPaused(_ web: WKWebView) -> Capture {
        var held = Capture(camera: web.cameraCaptureState, microphone: web.microphoneCaptureState)
        if cameraPaused, held.camera == .active {
            web.setCameraCaptureState(.muted) {}
            held.camera = .muted
        }
        if microphonePaused, held.microphone == .active {
            web.setMicrophoneCaptureState(.muted) {}
            held.microphone = .muted
        }
        if !waiting.isEmpty {
            if cameraPaused, held.camera == .none {
                held.camera = .muted
            }
            if microphonePaused, held.microphone == .none {
                held.microphone = .muted
            }
        }
        return held
    }

    /// A sideways swipe in progress, for the disc that shows it. Kept apart
    /// from the rest of the tab, as the meter is: it changes with every event
    /// of the swipe, and only the disc has any use for it.
    let pulling = Pulling()
    var pull: Pull? {
        get { pulling.pull }
        set { pulling.pull = newValue }
    }

    /// What going back from the first page does, for a tab where it does
    /// anything (see PageView.leave).
    var leave: (() -> Void)? {
        didSet { built?.leave = leave }
    }

    /// What a site opens at until you zoom it yourself: Settings › General ›
    /// Page zoom. Read from the file, not from the one object the window holds.
    static var defaultZoom: CGFloat {
        CGFloat(Store.settings.object(forKey: "pageZoom") as? Double ?? 1)
    }

    /// Remembered for the site, not for the tab: setting a paper's type to
    /// 125% once should be the last time you think about it. A site at the
    /// size every site starts at keeps nothing, and follows that size.
    func rememberZoom() {
        guard let host = address?.host(), !shy else {
            return
        }
        if abs(zoom - Tab.defaultZoom) < 0.01 {
            Store.settings.removeObject(forKey: "zoom." + host)
        } else {
            Store.settings.set(Double(zoom), forKey: "zoom." + host)
        }
    }

    func applyRememberedZoom() {
        guard let host = address?.host() else {
            return
        }
        let kept = (Store.settings.object(forKey: "zoom." + host) as? Double).map { CGFloat($0) }
            ?? Tab.defaultZoom
        guard abs(kept - web.pageZoom) > 0.004 else {
            return
        }
        web.pageZoom = kept
        zoom = kept
    }

    /// How much bigger the page is being drawn. Not a magnifying glass over
    /// the rendered page — the page is laid out again at this size, so text
    /// stays as sharp at 200% as it was at 100%.
    @Published private(set) var zoom: CGFloat = 1

    var onZoom: ((Tab, CGFloat) -> Void)?
    /// The resolved address under the pointer, or nil when it leaves a link.
    var onLink: ((Tab, String?) -> Void)?
    /// The page took the keys (see PageView.onKeys).
    var onKeys: ((Tab) -> Void)?

    /// True while something on the page is making noise, so the row can say
    /// which tab it is coming from.
    @Published var noisy = false
    /// When this page's sound last stopped, or last started: a player left
    /// paused in the middle of a track waits longer to sleep (#1906, see
    /// Browser.leftLongEnough). Dropped with the document.
    var lastHeard: Date?
    /// A video of the page's own document is playing, as the page last
    /// said (see MediaKeys.watch). Sound or none: a muted one counts.
    var playingVideo = false
    /// Paused from the player at the foot of the sidebar, to be played again
    /// from there (see Player.swift).
    @Published var stilled = false
    /// WebKit's media suspension, put on by the player's pause for what a
    /// script can't reach, and lifted by its play or `handPause` (Player.swift).
    private var suspended = false
    /// Darkened by Search, as its page last said (see Dusk.swift).
    @Published var dusked = false
    /// What the page measured: true, dark by itself; nil, not yet measured.
    var duskNative: Bool?
    /// The page's frames that asked whether it is darkened, to be told
    /// when that changes. Let go of with the page (see Browser's
    /// decidePolicyFor).
    var duskFrames: [WKFrameInfo] = []
    /// Silenced by hand from its speaker or its menu: the page plays on and
    /// is not heard. WebKit keeps the mute on the view from one page to the
    /// next, so it is set on a view built new before that view begins loading
    /// the tab's page (see build()).
    @Published var muted = false
    /// An extension is recording from this tab's page (see RecordingIndicator).
    @Published var recording = false
    /// A coding agent is working in this tab now (AgentControl): a dot on
    /// its icon's corner, gone once it moves on, goes idle or disconnects.
    @Published var agentWorking = false

    /// Not `web`: a tab asleep is muted without being woken, and hears of
    /// it when its page is built again.
    func toggleMute() {
        muted.toggle()
        if let built {
            Muter.set(muted, on: built)
        }
    }

    /// What the page hands back when you point at something and click it.
    var onPick: ((Tab, Veil) -> Void)?
    /// What the page hands back when you drag it instead: moved or resized.
    var onShape: ((Tab, Veil) -> Void)?
    /// The page has a sign-in on it; the page has just sent one.
    var onSignIn: ((Tab) -> Void)?
    /// The caret has entered or left one of the sign-in boxes; where the box
    /// is, in the web view's points, or nil when it has left. Then whether
    /// it goes with a password, and whether it is a first step's name box,
    /// which takes the name alone.
    /// Then whether it is a box for a verification code.
    /// Last, what else the box takes that Search can fill (Fill), if not a
    /// sign-in.
    var onField: ((Tab, CGRect?, Bool, Bool, Bool, Bool, Fill?) -> Void)?
    /// What is typed in the sign-in name box the caret is in, as the page
    /// last said: the list under it keeps the accounts whose name starts
    /// with it. Empty in any other box. In memory only.
    private(set) var fieldTyped = ""
    var codeFieldID: String?
    var onCodeFocus: ((Tab, WKFrameInfo, String?) -> Void)?
    /// A box that takes something other than a sign-in.
    enum Fill: Equatable {
        case generate(String, needsAccount: Bool)
        /// A detail on your own card in Contacts (MeCard): its kind, as
        /// autocomplete names it ("email", "postal-code"…), and the page's
        /// number for the box, which a pick has to find the caret still in.
        case contact(String, box: Int)
        /// A payment card's box (CardRelay.core): its kind ("cc-number",
        /// "cc-exp"…) and the page's number for it.
        case card(String, box: Int)
    }
    /// The login and its HTTPS origin for Apple Passwords, taken before the
    /// form can take the tab to a different page.
    /// Then whether it may only update an account, and whether Apple
    /// Passwords should ask for the name rather than use the login's.
    var onCredentials: ((Tab, Login, String?, Bool, Bool) -> Void)?
    var onPickEnd: ((Tab) -> Void)?
    var onPickTrouble: ((Tab, String) -> Void)?
    /// Right-click landed on an image. WebKit's own menu offers to copy or
    /// download it and then, on at least some sites, does neither — see
    /// ImageMenu.swift for why this is built rather than patched.
    var onImageMenu: ((Tab, URL) -> Void)?
    /// WebKit's Copy Image (true) or Download Image (false) chosen over a
    /// picture that is also a link, done as the image menu does them.
    var onImageItem: ((Tab, URL, Bool) -> Void)?
    /// The picture menu's items, in place of WebKit's menu over a picture
    /// that is no link (PictureMenu).
    var onPictureItems: ((Tab, URL) -> [NSMenuItem])?
    /// Where the last image right-clicked came from (see ImageMenu.swift).
    var imageFrame: WKFrameInfo? {
        images.frame
    }
    var searchName: (() -> String?)?
    var onSearch: ((Tab, String) -> Void)?
    /// Go to a selected address, from the page's right-click menu.
    var onGoTo: ((Tab, URL) -> Void)?
    /// ⌘+two-finger swipe on the page: opens the previous/next history page
    /// in a new tab without leaving this one (#1924).
    var onOpenHistory: ((Tab, URL, Bool) -> Void)?
    /// Bookmark This Page in the page's right-click menu (Browser.bookmark),
    /// and whether the page is kept already, for its title.
    var onBookmark: ((Tab) -> Void)?
    var groundTitle: ((Tab) -> String?)?
    var onGround: ((Tab) -> Void)?
    var isKept: ((Tab) -> Bool)?
    /// "Add to Search" was pressed on the Chrome Web Store page this tab shows.
    var onStoreAdd: ((Tab) -> Void)?
    /// Only ⌘-click can start a group, though the middle button opens a
    /// tab behind the page too (see MiddleRelay).
    enum LinkClick { case middle, command, shiftCommand }
    var onLinkClick: ((Tab, URL, LinkClick) -> Void)?
    /// A page on this Mac's link to another file, clicked: here, or in a
    /// tab of its own for target="_blank" (see MiddleRelay).
    var onFileLink: ((Tab, URL, Bool) -> Void)?
    /// Sent where this tab's view can't go: from an extension's page to the
    /// web or another extension, or from the web to an extension's page.
    /// WebKit keeps each kind of view to its own pages, so the tab has to be
    /// swapped for one built for the address (see Browser.replace).
    var onCross: ((Tab, URL) -> Void)?
    /// The extension whose store page has its own "Add to Search" button in
    /// place — so the bar at the bottom of the window doesn't offer it twice.
    @Published var storePlaced: String?

    private let relay = ScrollRelay()
    private let veils_ = VeilRelay()
    private let forms = FormRelay()
    private let cardRelay = CardRelay()
    private let images = ImageRelay()
    private let selections = SelectionRelay()
    private let media = MediaKeys()
    var mediaFrames: [WKFrameInfo] {
        media.frames
    }
    /// Counting down once the page's sound stops, to give the media keys
    /// back (see MediaKeys.swift). One at most.
    private var quiet: Timer?
    /// For the bench.
    var hushing: Bool {
        quiet != nil
    }
    private let shop = StoreRelay()
    private let iconChanges = IconRelay()
    private let middles = MiddleRelay()
    private let dusk = DuskRelay()
    private let meetPiP = MeetPiPRelay()
    /// Google Meet's own little window (MeetPiP.swift): the page gave
    /// mediaSession the handler Chrome calls on a tab switch; it asked for
    /// its window just now; and when Search's tab switch asked for one.
    var meetPiPArmed = false
    var meetPiPAsk: (at: TimeInterval, width: Double, height: Double)?
    var meetPiPAuto: TimeInterval?
    var popupGesture = PopupGesture()
    /// Windows this page asked for and was refused, newest last, a few at
    /// most: the quiet sign beside its title offers them (BlockedPopups.swift).
    /// Gone with the page.
    @Published var blockedPopups: [BlockedPopup] = []
    /// A private tab's own Always Allow: only for as long as the tab, never
    /// written anywhere, as its Keep This Site Awake.
    var popupSites: Set<String> = []
    /// A private tab's own Always allow to open an app (AppSites.swift):
    /// only for as long as the tab, never written anywhere.
    var appSites: [String: Set<String>] = [:]
    /// Translate Page (Translate.swift): what the sign beside the title
    /// shows, the run while there is one, the frames that said they're
    /// there, a private tab's own Always Translate, and the page a tab put
    /// to sleep translated was on. All in memory, gone with the tab.
    @Published var translation: TranslationMark?
    var translator: PageTranslator?
    var translateFrames: [WKFrameInfo] = []
    var translateLanguages: Set<String> = []
    var translateOnWake: (url: URL, to: String)?
    private let translateRelay = TranslateRelay()
    private let passkeyRelay = PasskeyRelay()
    private let hovered = HoveredLink()
    private let ears = AudioWatch()
    /// Its hidden page's timers kept at full pace while it plays (fullPace).
    private(set) var pacing = false

    // Private exceptions belong only to this tab, never its session record.
    @Published var awakeSites: Set<String> = []

    var awakeHost: String? {
        guard let address, ["http", "https"].contains(address.scheme?.lowercased()) else {
            return nil
        }
        return address.host()?.lowercased()
    }

    /// A tab that keeps nothing: its own cookies, no history, no place in the
    /// session. Signed in as nobody, and forgotten when it goes.
    let shy: Bool

    /// The account last filled here from Apple's Passwords app, so sending
    /// it isn't offered a second place in Search's keychain. A keyed hash of
    /// the password, never the password.
    var appleFill: AppleFill?

    /// A tab a script opened through the bench, beside yours. Signed in as
    /// you, so it sees what you see — but never selected for you, never in
    /// the session or the history, and gone when the script is done.
    let bench: Bool

    /// A bench tab a coding agent opened (AgentControl): marked as its own
    /// in the row, and kept to the web.
    var agent = false

    /// The tab whose page opened this one, when a script did. Sign-in flows
    /// hand you back to it when they are done.
    var opener: Tab.ID?

    /// A window a page opened at a size of its own, or without a toolbar:
    /// a pop-up, not a link. It is named by its site, never by its title — a
    /// page that opens one can call it anything, "Sign in with Google" over
    /// somebody else's address included.
    var popup = false

    /// One letter, when the tab has been pinned. A pinned tab keeps its place
    /// at the head of the row and gives up its title for that letter — which
    /// is all you need for the five or six pages you keep open all day.
    @Published var pin: String? {
        didSet {
            if pin == nil, oldValue != nil {
                letGo = Date()
            }
            if (pin == nil) != (oldValue == nil) {
                Tab.membership &+= 1
            }
        }
    }
    /// Pinned by an extension (chrome.tabs.create or tabs.update with
    /// pinned: true), not by you: Coupert opens its affiliate redirect that
    /// way on every checkout page, and each one became a pin, written to
    /// pins.json, synced and back at every launch (idea 1462). It is an
    /// ordinary tab at the top of the row instead, which reads back pinned
    /// to extensions (ExtensionTab.isPinned) for as long as it is open. Kept
    /// in memory only: the session doesn't write it.
    @Published var extensionPinned = false
    /// Counts every change of any tab's group or of whether it is a pin:
    /// what the row worked out by group stays good until it moves
    /// (Browser.grouped).
    static var membership: UInt64 = 0
    /// For a pin, the page it was pinned at: a double-click on it goes back
    /// there (Browser.goHome). Said when it moves, and only then: a pinned
    /// row draws itself by it (PinIconHome), and Replace Pinned Page with
    /// Current URL, in this window or another, changes nothing else the
    /// row watches.
    var home: URL? {
        willSet {
            if newValue != home {
                objectWillChange.send()
            }
        }
    }
    /// For a pin, which of the pins it is, in every window (see Pins.swift).
    var pinID: UUID?
    /// For a pin, the title it is kept with in pins.json (PinDef.title), and
    /// what its row says at rest on its pinned page: the page's title when
    /// it was pinned, or the name a pin renamed in Arc or Zen was brought in
    /// with. Never the title of wherever the pin wandered since: written
    /// from that, a name brought in was lost the first time the pin was
    /// browsed in, and ⌘W with Pins go back home left the host in its
    /// place, the row saying 127.0.0.1 or mail.google.com (idea 937).
    var pinTitle: String?
    /// For a pin, one every space shows (see Pins.shared). Set when the row
    /// is built; pins.json, not the session, says which pins these are.
    var everywhere = false
    /// For a pin, the site a link from it was just peeked at, and when: the
    /// page's own script sending the pin there after all is turned away
    /// (see Browser.peek).
    var peeked: (site: String, at: Date)?
    /// For a pin, kept as a row under the squares rather than as a square:
    /// Arc's pinned list, below its favourites. Still a pin in every other
    /// way: put down by ⌘W, the same in every window, never in a group.
    /// Drawn as a square while Settings › Tabs › Pinned rows is off, or
    /// with the tabs across the top.
    @Published var listed = false
    /// For a pinned row, the folder among the rows that holds it (see
    /// PinFolders.swift). Set when the row is built, from pins.json.
    var pinFolder: UUID?

    /// For an open tab that isn't a pin, which of the open tabs it is, in
    /// every window, while Settings › Tabs › Same tabs in every window is on
    /// (see Twins.swift). Each window holds its own tab for it, as for a pin.
    var twinID: UUID?

    /// The group that holds this ordinary tab in the sidebar.
    @Published var groupID: UUID? {
        didSet {
            if groupID == nil, oldValue != nil {
                letGo = Date()
            }
            if groupID != oldValue {
                Tab.membership &+= 1
            }
        }
    }

    /// A name you gave it, in place of whatever the page calls itself. It
    /// stays through navigation: a tab you named is a tab you are keeping for
    /// a job, not for a page.
    ///
    /// Pinned, grouped and named are the three ways of keeping a tab when
    /// tabs close themselves (see Closing.swift). A tab let go from any of
    /// them starts its time from then (letGo), not from whenever it was
    /// last left.
    @Published var name: String? {
        didSet {
            guard name == nil, oldValue != nil else {
                return
            }
            letGo = Date()
            TidyTitles.saw(self)
        }
    }

    struct Tidied: Equatable {
        let of: String
        let text: String
        let quiet: Bool
    }
    @Published var tidy: Tidied?

    var worn: String? {
        guard let tidy, Shared.prefs.tidiesTitles, tidy.of == TidyTitles.plain(title) else {
            return nil
        }
        return tidy.text
    }

    var glint: String? {
        tidy?.quiet == true ? nil : worn
    }

    /// When you last looked at it. The summon lists pages by this, because
    /// what you were just reading is what you are most likely to want back.
    /// Written into the session, so a tab's time away counts across quits.
    private(set) var touched = Date()
    /// What the window it is in listens to in it (Browser.prepare): it goes
    /// with the tab.
    var subscriptions = Set<AnyCancellable>()
    /// Whether `touched` says a look at all: a tab made this run and never
    /// looked at has only the time it was made there (see FolderPeek).
    private(set) var looked = false
    /// When it was last let go of: unpinned, taken out of its group, its
    /// name taken away. Kept apart from `touched`, which says when you last
    /// looked, for ⌃Tab and for where ⌘W on a pin lands; letting go of a
    /// tab isn't looking at it. In the session too (see Closing.swift).
    var letGo: Date?
    /// Since when a tab that closes itself counts as left: the later of the
    /// last look and the last letting go.
    var leftSince: Date {
        max(touched, letGo ?? .distantPast)
    }

    /// What was typed into this blank tab's field and not sent, kept while
    /// another tab is in front: the field is one for every tab. Only ever in
    /// memory, and gone once the tab goes somewhere or closes.
    var draft = ""

    /// The field left by closing the last page needs a tab to take the
    /// address, but in floating mode it has no tile of its own (#2625).
    var leftByLastClose = false

    var isFloatingPlaceholder: Bool {
        leftByLastClose && Shared.prefs.floatingNewTab && isBlank && pending == nil
            && draft.isEmpty && pin == nil && groupID == nil && name == nil && !shy && !bench
    }

    /// Set on a tab brought back from the last session and not yet opened. It
    /// has a name and an address in the row, and costs nothing until you go to
    /// it — which is the difference between a browser that starts in half a
    /// second with twenty tabs and one that doesn't.
    private(set) var pending: URL? {
        didSet {
            if pending == nil, oldValue != nil {
                TidyTitles.saw(self)
            }
            if pending == nil {
                restored = false
                tucked = false
            }
            if pending == nil, oldValue != nil {
                keptInViewChanged()
            }
            if pending == nil, sleepConfirmation != nil {
                sleepConfirmation = nil
            }
        }
    }

    /// Holding no page only because it hasn't been opened since it came
    /// back (from the last session, or reopened): not let go of, as a tab
    /// put down with ⌘W or put to sleep is.
    private(set) var restored = false

    /// Put down with ⌘W (`rest`) and not opened since: told apart from a
    /// tab the browser put to sleep, which `sleep(picture:)` leaves asleep
    /// just the same. In memory only, as `restored` is (#1603). Mostly
    /// asleep too; on one of Search's own pages, which has no page to let
    /// go of, it is the only sign of the ⌘W.
    private(set) var tucked = false

    /// Kept in view under its folded folder, with Settings › Spaces & Pins ›
    /// Open pins stay under a folded folder on (Browser.pinRowLines): open,
    /// or put to sleep by the browser, by the clock or by hand. Not one
    /// waiting since launch, nor one closed with ⌘W: only that tucks it
    /// back in (#1603).
    var keptInView: Bool {
        Tab.keptInView(asleep: asleep, restored: restored, tucked: tucked)
    }

    nonisolated static func keptInView(asleep: Bool, restored: Bool, tucked: Bool) -> Bool {
        !tucked && !(asleep && restored)
    }

    /// The column works a folded folder's lines out from the browser: a
    /// pin woken, or closed with ⌘W, says so, and only while that switch
    /// is on.
    private func keptInViewChanged() {
        guard pin != nil, Shared.prefs.folderKeepsOpen else {
            return
        }
        (delegate as? Browser)?.objectWillChange.send()
    }

    /// Shown faded, as a tab holding no page is: not a pin that is only
    /// waiting to be opened since launch. Pins stay awake, and one that was
    /// never let go looked asleep (faded with Dim sleeping tabs on, and its
    /// square too) until first opened; a pin put down with ⌘W, put to sleep
    /// by hand, or let go in another space or with every window closed still
    /// looks it.
    /// Settings › Tabs › Dim pins not opened since launch, off unless
    /// chosen, has those look it too (#2140).
    var looksAsleep: Bool {
        Tab.looksAsleep(
            asleep: asleep,
            pinned: pin != nil,
            restored: restored,
            dimsWaitingPins: Shared.prefs.dimsWaitingPins
        )
    }

    nonisolated static func looksAsleep(asleep: Bool, pinned: Bool, restored: Bool, dimsWaitingPins: Bool) -> Bool {
        asleep && (dimsWaitingPins || !(pinned && restored))
    }

    /// For a tab put to sleep for not being looked at: the page's own history
    /// — the back list, the page, where it was scrolled to — handed to the
    /// view built to wake it, so it opens exactly where this one was left.
    private var memory: Any?

    /// The same, for a tab about to close: what ⇧⌘T hands back, so the tab
    /// comes back with Back and Forward and its place on the page, not as
    /// its address typed in again (see Browser.Ghost). Nothing while a page
    /// is still arriving, as `rehome` has it: the state then still holds the
    /// page being left, and the tab would come back there.
    var keepsake: Any? {
        guard let built else {
            return memory
        }
        return built.isLoading ? nil : built.interactionState
    }
    /// The last picture of that page, compressed, for the moment it wakes:
    /// kept in a file, so the hundreds a long run leaves cost the app none of
    /// its memory (see KeptPicture).
    private var picture: KeptPicture?
    /// The waking page needs these even if a different window puts its tabs to sleep.
    var sleepingSession: String?
    var sleepingPlace: String?
    /// The switcher can check a cached thumbnail without reading the
    /// full-size picture from disk on the main thread.
    var hasKeptPicture: Bool {
        picture != nil
    }
    /// For the bench.
    var keptPicture: Data? {
        picture?.bytes
    }
    /// That picture, over the stage while the page is rebuilt underneath it:
    /// coming back to a tab that slept starts from what you left, not white.
    @Published private(set) var cover: NSImage?
    /// Its page went to another window, picked there (Twins.takeLivePage):
    /// the stage says so over the picture of it, until it has a page again.
    @Published var away = false

    private var watch: [NSKeyValueObservation] = []

    /// The toolbar meets the header, which can be a different colour from
    /// the page. Sample only when that toolbar is in use (#2250).
    private var needsTopColor = true
    private var colorRequest = 0

    private func takeColor() {
        needsTopColor = true
        refreshPageColor()
    }

    /// A background load may finish with no window to sample. Try again
    /// when the page or the site-only toolbar comes back into view.
    func refreshPageColor() {
        // WebKit can report white before it presents even a dark page.
        guard needsTopColor, let web = built, !web.unpainted, !web.isLoading, web.url != nil else {
            return
        }
        guard Shared.prefs.siteOnlyAddress, Shared.prefs.toolbar else {
            // A little window also uses the page background under its line.
            let color: NSColor? = web.underPageBackgroundColor ?? web.themeColor
            if color != pageColor {
                pageColor = color
            }
            return
        }
        guard web.bounds.width > 8, web.window != nil else {
            return
        }
        needsTopColor = false
        colorRequest &+= 1
        let request = colorRequest, document = documentGeneration
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: web.isFlipped ? 0 : web.bounds.height - 2, width: web.bounds.width, height: 2)
        config.snapshotWidth = 96
        web.takeSnapshot(with: config) { [weak self, weak web] image, _ in
            MainActor.assumeIsolated {
                guard let self,
                      let web,
                      self.built === web,
                      self.documentGeneration == document,
                      self.colorRequest == request else {
                    return
                }
                guard web.window != nil, let image, let color = Tab.commonColor(in: image) else {
                    self.needsTopColor = true
                    return
                }
                if color != self.pageColor {
                    self.pageColor = color
                }
            }
        }
    }

    /// The colour most of a strip is, its logos and links aside.
    nonisolated static func commonColor(in image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        else {
            return nil
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else {
            return nil
        }
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var counts: [UInt32: Int] = [:]
        for i in 0..<(w * h) where px[i * 4 + 3] > 250 {
            let key = UInt32(px[i * 4]) << 16 | UInt32(px[i * 4 + 1]) << 8 | UInt32(px[i * 4 + 2])
            counts[key, default: 0] += 1
        }
        guard let (key, n) = counts.max(by: { $0.value < $1.value }), n * 3 >= w * h else {
            return nil
        }
        return NSColor(
            srgbRed: CGFloat(key >> 16 & 255) / 255,
            green: CGFloat(key >> 8 & 255) / 255,
            blue: CGFloat(key & 255) / 255,
            alpha: 1
        )
    }

    /// A tab that has never been anywhere shows the address field instead of a
    /// page. It still owns a web view — built now, warm by the time it's needed.
    var isBlank: Bool {
        address == nil && page == nil
    }
    /// A tab with a web page — loaded, on its way or asleep — as opposed to
    /// an empty one or one of Search's own pages.
    var isWeb: Bool {
        address != nil && !showsMarkdown
    }

    @Published private(set) var markdown: MarkdownDocument?
    var remoteMarkdownResponse: HTTPURLResponse?
    private(set) var showsMarkdown = false
    // Retain native selection and undo when SwiftUI takes the editor off stage.
    var markdownEditor: MarkdownEditor?
    // Entries beyond the live WebKit list, when a native document splits it.
    // Keep URLs rather than the old web view or a local file's read access.
    private var markdownBack: [URL] = []
    private var markdownForward: [URL] = []

    private func clearMarkdownHistory() {
        guard !markdownBack.isEmpty || !markdownForward.isEmpty else {
            return
        }
        markdownBack = []
        markdownForward = []
        steps()
    }

    private func historyEndingHere(back: Bool) -> [URL] {
        let list = built?.backForwardList
        let items = back ? (list?.backList ?? []) : Array((list?.forwardList ?? []).reversed())
        // Between two quick steps the destination may not have committed yet.
        let urls = items.map(\.url) + [list?.currentItem?.url ?? address].compactMap { $0 }
        return urls.filter { ["file", "http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }

    func canOpenMarkdown(_ url: URL) -> Bool {
        guard url.isFileURL,
              !agent,
              let browser = delegate as? Browser,
              LocalMarkdown.accepts(url, enabled: browser.prefs.localMarkdown) else {
            return false
        }
        return browser.tabs.contains(where: { $0 === self })
    }

    /// A document owns its surface, never the web view configured for sites.
    private func openMarkdown(_ url: URL) -> Bool {
        guard canOpenMarkdown(url) else {
            return false
        }
        if built != nil {
            var visited = historyEndingHere(back: true)
            if visited.last == url {
                // Reloading a raw file with the setting just enabled.
                visited.removeLast()
                markdownForward += historyEndingHere(back: false).dropLast()
            }
            markdownBack += visited
        }
        discard()
        committed = nil
        showsMarkdown = true
        loading = true
        title = url.lastPathComponent
        steps()
        let token = loadGeneration
        let read = Task.detached(priority: .userInitiated) {
            Result { try MarkdownDocument.preload(url: url) }
        }
        Task { [weak self] in
            let result = await read.value
            guard let self, loadGeneration == token, showsMarkdown else {
                return
            }
            loading = false
            switch result {
            case .success(let loaded):
                markdown = MarkdownDocument(loaded: loaded)
            case .failure(let error):
                failure = error.localizedDescription
            }
            (delegate as? Browser)?.objectWillChange.send()
        }
        return true
    }

    func saveMarkdownCopy(_ document: MarkdownDocument, to destination: URL) throws {
        try document.saveAs(to: destination)
        // The panel belongs to the document that opened it.
        if markdown === document {
            address = document.url
            title = document.url.lastPathComponent
        }
    }

    func takeMarkdown(_ document: MarkdownDocument, editor: MarkdownEditor?) {
        showsMarkdown = true
        markdown = document
        markdownEditor = editor
        address = document.url
        title = document.url.lastPathComponent
    }

    func leaveMarkdown() -> Bool {
        guard showsMarkdown else {
            return true
        }
        guard reviewMarkdownChanges() else {
            return false
        }
        markdownEditor = nil
        markdown = nil
        showsMarkdown = false
        loading = false
        (delegate as? Browser)?.objectWillChange.send()
        return true
    }

    // MARK: - Search's own pages (see InternalPages.swift)

    /// Settings, History and the rest, shown in this tab in place of a web
    /// page. Never with a web view behind it.
    @Published private(set) var page: InternalPage?
    /// The pages Back and Forward go to, between Search's own pages.
    private var trail: [InternalPage] = []
    private var ahead: [InternalPage] = []
    /// The page this tab left for the web: Back from the first web page
    /// comes back to it, as Back from a link in chrome://history does.
    private var behind: InternalPage?

    /// What the field shows for this tab, and what is copied.
    var shownURL: URL? {
        page?.url ?? address
    }

    /// Go to one of Search's own pages. `stepping`: whether the page it
    /// leaves is one Back comes back to — not for another section of the
    /// same page, which only moves the address.
    func show(_ next: InternalPage, stepping: Bool = true) {
        guard leaveMarkdown() else {
            return
        }
        clearMarkdownHistory()
        if let page, page != next, stepping, page.kind != next.kind {
            trail.append(page)
            ahead = []
        }
        // A web page in this tab is let go of: these pages have no web view
        // behind them, and a tab with both would have two things to go back to.
        if address != nil || built != nil {
            discard()
            address = nil
            committed = nil
            held = nil
            pending = nil
            memory = nil
            picture = nil
            cover = nil
            failure = nil
            loading = false
            reader = false
            behind = nil
            trail = []
            ahead = []
        }
        draft = ""
        page = next
        title = next.title
        adoptIcon()
        steps()
    }

    /// Back and Forward as this tab has them now.
    private func steps() {
        let webBack = built?.canGoBack == true || !markdownBack.isEmpty
        let back = page != nil ? !trail.isEmpty : webBack || behind != nil || (failedAt != nil && committed != nil)
        let forward = page != nil ? !ahead.isEmpty : (built?.canGoForward ?? false) || !markdownForward.isEmpty
        if canGoBack != back {
            canGoBack = back
        }
        if canGoForward != forward {
            canGoForward = forward
        }
    }

    /// The title if the page has offered one, the address until it does. A tab
    /// that says nothing at all for the first second of every load is a tab you
    /// can't find your way back to.
    var label: String {
        if let name, !name.isEmpty {
            return name
        }
        if let page {
            return page.title
        }
        if atPinnedPage, let pinTitle, !pinTitle.isEmpty {
            return pinTitle
        }
        if popup, let host = address?.host(), !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        if let worn {
            return worn
        }
        if !title.isEmpty {
            return title
        }
        if let address {
            return Address.pretty(address)
        }
        return "New Tab"
    }

    init(shy: Bool = false, bench: Bool = false, configuration: WKWebViewConfiguration? = nil) {
        self.shy = shy
        self.bench = bench
        let configuration = configuration ?? Web.configuration(shy: shy)
        made = configuration
        store = configuration.websiteDataStore
        if Store.testing {
            Tab.live.add(self)
        }
    }

    /// A tab of space `space` whose configuration is made only when its
    /// page is: one brought back from the last session, most of which are
    /// never opened before the next quit.
    init(space: UUID) {
        shy = false
        bench = false
        store = Spaces.store(for: space)
        if Store.testing {
            Tab.live.add(self)
        }
    }

    /// A tab only drawn, never loaded: another profile's, read from its
    /// files for a swipe to show (PeekBeyond). It doesn't open or wake that
    /// profile's store, with its cookies, for a picture: it has an empty
    /// one of no profile's, so that even a load by mistake would carry
    /// nothing of either profile.
    init(drawing: Void) {
        shy = false
        bench = false
        store = Tab.drawingStore
        if Store.testing {
            Tab.live.add(self)
        }
    }

    /// The store of every tab only drawn (init(drawing:)): kept in memory
    /// alone, and shared by them all.
    static let drawingStore = WKWebsiteDataStore.nonPersistent()

    /// Every tab still in memory, on a test run, for the bench's `alive`
    /// (Tests/memory_close.py): a tab closed and still counted here is
    /// held by something, and so may be its page.
    static let live = NSHashTable<Tab>.weakObjects()

    private func build() -> PageView {
        // Here rather than in Web.configuration: a tab's configuration is
        // made with the tab, often long before its page, and a site or an
        // extension can hand over one of its own.
        Web.systemAndWebFonts(configuration.preferences)
        FrameRate.apply(to: configuration.preferences)
        ClickIDs.apply(to: configuration.preferences, shy: shy)
        // Born at the size pages last had in a window, not at none: WebKit's
        // PDF viewer fits the pages to the width it has as it first lays
        // them out and keeps that scale through every resize, so a PDF
        // opened in a tab behind (a link's Open in New Tab) fitted a
        // zero-wide view and stayed a thin strip that zoom couldn't bring
        // to a readable size (#2488). An HTML page lays out again anyway.
        let web = PageView(frame: NSRect(origin: .zero, size: PageView.lastSize), configuration: configuration)
        if ClearPages.on {
            ClearPages.apply(web)
        }
        // The trackpad pinch is WebKit's own: it magnifies what is on screen
        // and lets you move around inside it, the way pinching does everywhere
        // else on a Mac. ⌘+ and ⌘- are the other thing — they lay the page out
        // again at a bigger size — and both are worth having.
        web.allowsMagnification = true
        // WebKit's own two-finger swipe stays off. It drags the page across
        // the window with a picture of the last one behind it; ours is in
        // PageView, and it moves nothing but a disc.
        web.allowsBackForwardNavigationGestures = false
        Swipe.calm(web)
        web.onPull = { [weak self] pull in self?.pull = pull }
        web.leave = leave
        web.onTouch = { [weak self] in self?.uncover() }
        web.onWheelZoom = { [weak self] factor in self?.magnify(by: factor) }
        web.onMenuClosed = { [weak self] in self?.popupGesture.menuClosed() }
        web.onKeys = {
            [weak self] in
            if let self {
                self.onKeys?(self)
            }
        }
        web.searchName = { [weak self] in self?.searchName?() }
        web.bookmarked = { [weak self] in self.flatMap { $0.isKept?($0) } ?? false }
        web.onBookmark = {
            [weak self] in
            if let self {
                self.onBookmark?(self)
            }
        }
        web.groundTitle = { [weak self] in self.flatMap { $0.groundTitle?($0) } }
        web.onGround = {
            [weak self] in
            if let self {
                self.onGround?(self)
            }
        }
        web
            .translating = { [weak self] in
                self.map { $0.translator != nil && $0.translation?.failed != true } ?? false
            }
        web.onTranslate = { [weak self] in self?.toggleTranslation() }
        web.onImage = { [weak self] url, copy in
            guard let self else {
                return
            }
            self.onImageItem?(self, url, copy)
        }
        web.pictureItems = { [weak self] url in
            guard let self else {
                return []
            }
            return self.onPictureItems?(self, url) ?? []
        }
        web.onSearch = { [weak self] text in
            guard let self else {
                return
            }
            self.onSearch?(self, text)
        }
        web.onGoTo = { [weak self] url in
            guard let self else {
                return
            }
            self.onGoTo?(self, url)
        }
        web.onOpenStep = { [weak self] url, foreground in
            guard let self else {
                return
            }
            self.onOpenHistory?(self, url, foreground)
        }
        web.onAttached = { [weak self] in self?.refreshPageColor() }
        web.onFirstFrame = { [weak self] in
            self?.painted = true
            self?.takeColor()
            // A tab waking from sleep: this view is the page coming back.
            // WebKit puts a page back where it was scrolled to as it first
            // lays it out, which is ahead of this, so nothing moves under the
            // picture of the old page once it goes. It goes when the page has
            // faded in under it, not as that starts: both would be part
            // see-through, and the window's ground would show between them.
            // The half second after the commit (see Browser.didCommit) is
            // for a page that never says.
            self?.uncover(after: Motion.seconds(PageView.fadeIn))
        }
        web.holdForFirstFrame()
        painted = !web.unpainted
        // Pages follow the appearance of the window they are drawn in, and the
        // window follows Settings › Appearance — so a site that honours
        // prefers-color-scheme goes dark with the frame, and not otherwise.
        // Safari's Develop menu can reach it, and so can the page's own
        // Inspect Element — a configuration handed over by an opener included.
        Web.inspectable(web)
        Web.pages.add(web)
        InWindowFullScreen.update(web)
        NativePiP.allow(web.configuration.preferences)
        web.navigationDelegate = delegate
        web.uiDelegate = uiDelegate(delegate)
        if #available(macOS 15.4, *) {
            ExtensionCapture.shared.watchScreen(web)
        }
        callWatch?.stop()
        callWatch = CallWatch(web) { [weak self, weak web] in
            guard let self, let web, web === self.built else {
                return
            }
            let now = StageView.onCall(web)
            if self.onCall != now {
                self.onCall = now
            }
            let held = self.keepPaused(web)
            if self.capture != held {
                self.capture = held
            }
            self.settleAwake()
        }
        if !shy {
            PageNotifications.provide(web)
        }

        // Each name is cleared before being claimed — registering one twice is
        // a hard crash rather than an error. A tab opened by a link gets a
        // controller of its own (Browser's createWebViewWith), never its
        // opener's.
        let controller = web.configuration.userContentController
        Web.release(controller)
        controller.add(relay, contentWorld: Web.world, name: ScrollRelay.name)
        controller.add(veils_, contentWorld: Web.world, name: VeilRelay.name)
        controller.add(images, contentWorld: Web.world, name: ImageRelay.name)
        controller.add(selections, contentWorld: Web.world, name: SelectionRelay.name)
        controller.add(media, contentWorld: Web.world, name: MediaKeys.name)
        controller.add(shop, contentWorld: Web.world, name: StoreRelay.name)
        controller.add(iconChanges, contentWorld: Web.world, name: IconRelay.name)
        controller.add(forms, contentWorld: Web.world, name: FormRelay.name)
        controller.add(cardRelay, contentWorld: Web.world, name: CardRelay.name)
        controller.add(PageDrafts.shared, contentWorld: Web.world, name: PageDrafts.name)
        controller.add(YouTubeAmbient.shared, contentWorld: Web.world, name: YouTubeAmbient.name)
        controller.addScriptMessageHandler(passkeyRelay, contentWorld: Web.world, name: PasskeyRelay.name)
        hovered.tab = self
        controller.add(hovered, contentWorld: .defaultClient, name: HoveredLink.name)
        controller.add(middles, contentWorld: Web.world, name: MiddleRelay.name)
        controller.add(dusk, contentWorld: Web.world, name: DuskRelay.name)
        controller.add(translateRelay, contentWorld: Web.world, name: TranslateRelay.name)
        meetPiP.tab = self
        controller.add(meetPiP, contentWorld: Web.world, name: MeetPiPRelay.name)
        PopupGestureRelay.install(on: controller)
        Shield.shared.protect(controller)
        built = web
        pullRequestPreference = Shared.prefs.$showsPullRequestStatus.dropFirst().sink { [weak self] on in
            if on {
                self?.readPullRequestStatus(enabled: true)
            } else {
                self?.clearPullRequestStatus()
            }
        }
        // Set before loadAndVerify gives this view a page: a tab restored or
        // woken muted must not make its first sound while that page boots.
        if muted {
            Muter.set(true, on: web)
        }
        arm(hiding: veils)

        watch = [
            web.observe(\.title, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.title = self?.built?.title ?? ""
                    // Its full-screen window keeps its name (FullScreenTitle.swift).
                    if let page = self?.built, page.fullscreenState == .inFullscreen {
                        FullScreenTitle.follow(page)
                    }
                }
            },
            web.observe(\.url, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    guard let self, let fresh = self.built?.url else {
                        return
                    }
                    // about:blank is never a destination. Putting a pinned tab
                    // to sleep loads it deliberately to make WebKit give the
                    // page back — and letting that overwrite the address is how
                    // a pinned tab lost the only thing that could bring it
                    // back, and vanished from the session altogether.
                    guard fresh.absoluteString != "about:blank" else {
                        return
                    }
                    if self.held != nil {
                        if fresh == self.heldOver {
                            return
                        }
                        self.held = nil
                    }
                    // WebKit going back to the page underneath a failed load
                    // is not a move: the tab keeps saying where it failed.
                    // Anything else — a new load, the page's own pushState —
                    // is, and the failed address goes.
                    if self.failedAt != nil {
                        if fresh == self.committed {
                            return
                        }
                        self.failedAt = nil
                    }
                    // By site, port included: localhost:3000 to localhost:5173
                    // is another project, with another icon. Another path on
                    // the same host may be another app, with one of its own.
                    let moved = Favicons.site(fresh) != self.address.flatMap(Favicons.site)
                        || fresh.path() != self.address?.path()
                    self.address = fresh
                    // Within the same origin — history.pushState, a fragment —
                    // the page on screen is the one at the new address.
                    if let now = self.committed,
                       now.scheme == fresh.scheme,
                       now.host() == fresh.host(),
                       now.port == fresh.port {
                        self.committed = fresh
                    }
                    if moved {
                        self.adoptIcon()
                    }
                    if Shared.prefs.showsPullRequestStatus, self.built?.isLoading == false {
                        self.readPullRequestStatus(enabled: true)
                    }
                    // A darkened page that moved to another address of its
                    // own is watched again for a while (see Dusk.swift).
                    if self.dusked,
                       !moved {
                        self.built?.evaluateInSearch("window.__officeDusk && window.__officeDusk.again()")
                    }
                }
            },
            web.observe(\.underPageBackgroundColor, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.takeColor() }
            },
            web.observe(\.themeColor, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.takeColor() }
            },
            web.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    self?.loading = self?.built?.isLoading ?? false
                    // Drawn: the colour along its top (takeColor).
                    if self?.loading == false {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.takeColor() }
                    }
                }
            },
            web.observe(\.canGoBack, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    // Returning from Markdown starts this web view at one page.
                    // Following a different link replaces the old forward path.
                    if web.canGoBack {
                        self?.markdownForward.removeAll()
                    }
                    self?.steps()
                }
            },
            web.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.steps() }
            },
            // A page's full screen, as WebKit has it. In once its own window
            // has the page (a placeholder is left in ours, so the chrome going
            // away resizes nothing the page sees); back as soon as it starts
            // to give it back, while that window still covers ours: the
            // chrome is then in place before the page returns, and the page
            // is laid out once, at the size it had, where WebKit's animation
            // lands it. The page's own fullscreenchange (Forms.swift) comes
            // after each and changes nothing.
            web.observe(\.fullscreenState, options: [.new]) { [weak self, weak web] _, _ in
                MainActor.assumeIsolated {
                    guard let self, let page = web, self.built === page else {
                        return
                    }
                    let state = page.fullscreenState
                    let on = state == .inFullscreen
                    if self.immersed != on {
                        self.immersed = on
                    }
                    if state == .inFullscreen {
                        if page.leavesInWindowFullScreenOnEntry {
                            page.leavesInWindowFullScreenOnEntry = false
                            InWindowFullScreen.leave(page)
                        } else if page.usesInWindowFullScreen {
                            InWindowFullScreen.syncSession(page)
                        } else {
                            FullScreenTitle.follow(page)
                        }
                    }
                    // Home behind another tab: its stage puts it away.
                    if state == .notInFullscreen {
                        page.leavesInWindowFullScreenOnEntry = false
                        InWindowFullScreen.ended(page)
                        page.superview?.needsLayout = true
                        if page.usesInWindowFullScreen != Store.settings.bool(forKey: InWindowFullScreen.key) {
                            DispatchQueue.main.async { [weak page] in
                                if let page {
                                    InWindowFullScreen.update(page)
                                }
                            }
                        }
                    }
                }
            },
        ]

        relay.tab = self
        veils_.tab = self
        forms.tab = self
        cardRelay.tab = self
        images.tab = self
        selections.tab = self
        media.tab = self
        shop.tab = self
        iconChanges.tab = self
        middles.tab = self
        dusk.tab = self
        translateRelay.tab = self
        ears.watch(web) { [weak self] on in self?.heard(on) }
        return web
    }

    /// Between two fifths and three times, which is as far as a page is worth
    /// pushing in either direction. A PDF goes as far as WebKit's own bar
    /// over it does, a fifth to six times: there the zoom is the PDF's scale,
    /// where 1 is the paper's actual size, and on a wide window three times
    /// that left the page not much wider than the window (idea 749).
    func magnify(to value: CGFloat) {
        if page != nil {
            magnifyOwn(to: value)
            return
        }
        let pdf = showsPDF
        let wanted = pdf ? min(Tab.pdfZooms.upperBound, max(Tab.pdfZooms.lowerBound, value)) : min(3, max(0.4, value))
        guard abs(wanted - web.pageZoom) > 0.004 else {
            return
        }
        web.stopSmartZoom()
        web.pageZoom = wanted
        zoom = wanted
        // A PDF's scale says nothing about the size its site's pages are
        // read at: kept for the site, 400% of a paper would open its
        // pages at 300%.
        if !pdf {
            rememberZoom()
        }
        onZoom?(self, wanted)
    }

    /// WebKit's own limits for a PDF's scale (UnifiedPDFPlugin's minimum and
    /// maximum zoom), which its bar's − and + stop at.
    static let pdfZooms: ClosedRange<CGFloat> = 0.2...6

    /// Whether the page is a PDF that WebKit draws itself, its bar over it.
    var showsPDF: Bool {
        guard let web = built, web.responds(to: NSSelectorFromString("_isDisplayingPDF")) else {
            return false
        }
        return (web.value(forKey: "_isDisplayingPDF") as? Bool) == true
    }

    func magnify(by factor: CGFloat) {
        if page != nil {
            magnifyOwn(to: zoom * factor)
            return
        }
        magnify(to: web.pageZoom * factor)
    }

    /// ⌘0 undoes both kinds of zoom at once — whichever one you reached for —
    /// back to the size every site starts at.
    func resetZoom() {
        if page != nil {
            magnifyOwn(to: 1)
            return
        }
        web.stopSmartZoom()
        // A PDF back to its actual size, as the PDF's own Actual Size does.
        magnify(to: showsPDF ? 1 : Tab.defaultZoom)
        guard web.magnification != 1 else {
            return
        }
        web.magnification = 1
        onZoom?(self, 1)
    }

    private func magnifyOwn(to value: CGFloat) {
        let wanted = min(3, max(0.4, value))
        guard abs(wanted - zoom) > 0.004 else {
            return
        }
        zoom = wanted
        onZoom?(self, wanted)
    }

    // MARK: - taking things off the page

    /// What gets injected into the *next* document: the scroll reporter, the
    /// pointing mode, and this site's stylesheet of things you have hidden. The
    /// stylesheet goes in before the document has a body, so nothing is ever
    /// seen arriving and then leaving again.
    /// `to`: where the next document comes from, when that isn't the page up
    /// now (a navigation just decided). Dark pages hand that one site's
    /// answer over, and nothing at all to a page that isn't to be darkened.
    func arm(hiding css: String, to url: URL? = nil) {
        veils = css
        guard let controller = contentController else {
            return
        }
        var scripts: [WKUserScript] = []
        func add(
            _ source: String,
            _ time: WKUserScriptInjectionTime,
            mainFrameOnly: Bool,
            in world: WKContentWorld,
            line: UInt = #line
        ) {
            scripts.append(Armed.script(source, time, mainFrameOnly: mainFrameOnly, in: world, line: line))
        }
        add(PopupGestureRelay.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        add(ScrollRelay.script, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        // At the start, so its pageshow runs ahead of the page's own
        // (see KeptScroll.swift).
        add(KeptScroll.script, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        add(Veiling.picker, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        add(PageDrafts.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame: one that loaded while hidden takes the page's zoom
        // once shown (see FrameZoom.swift).
        add(FrameZoom.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame: the Return that picks a composed word (Chinese,
        // Japanese input) isn't a page's "send" (CompositionReturn.swift).
        add(CompositionReturn.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        add(ModernKeys.pageScript, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        // Every frame: one of the page's own origin offers its sign-in's
        // boxes the page's accounts; any other returns at once (see the
        // script's first lines).
        add(FormRelay.script, .atDocumentEnd, mainFrameOnly: false, in: Web.world)
        // The form script looks at boxes for your card only with Fill in
        // your contact details on.
        if FormRelay.contacts || FormRelay.cards {
            add(FormRelay.contactsOn, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        }
        // Cards and addresses saved in Search: the form script looks at
        // boxes for a card, and a payment frame of another origin runs its
        // own small script (CardRelay). Nothing of it with that off.
        if FormRelay.cards {
            add(CardRelay.cardsOn, .atDocumentStart, mainFrameOnly: false, in: Web.world)
            add(CardRelay.frameScript, .atDocumentEnd, mainFrameOnly: false, in: Web.world)
        }
        add(IconRelay.script, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        if AutoScroll.on {
            add(AutoScroll.script, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        }
        // Every frame: an embedded video takes its keys in its own document.
        if VideoKeys.on {
            add(VideoKeys.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        }
        // Every frame: a swipe over an embedded map is the map's, and only the
        // map's own document can say so.
        add(Swipe.watch, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        if #available(macOS 15.4, *),
           extensionOwner.contexts.values.contains(where: { $0.hasPermission(.contextMenus) }) {
            add(ImageRelay.keepMenu, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        }
        add(ImageRelay.watch, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame: Go to a selected address needs the selection as the
        // menu opens, not as its item is chosen (GoToSelection.swift).
        add(SelectionRelay.watch, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame, in Search's world: a paused video gives the media keys
        // back (see MediaKeys.swift).
        add(MediaKeys.watch, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame, so a video WebKit paused as the page went out of sight
        // still floats, including embedded players (see Isolate.watch).
        add(Isolate.watch, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // The store's "Add to Search" only where Search can add extensions.
        // Before macOS 15.4 it was drawn all the same, and pressing it did
        // nothing at all; Settings › Extensions says what they need instead.
        if #available(macOS 15.4, *) {
            add(StoreRelay.script, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        }
        // Only while Settings says so: off, pages get nothing at all.
        if HoveredLink.on {
            add(HoveredLink.script, .atDocumentStart, mainFrameOnly: false, in: .defaultClient)
        }
        // The main frame only: a middle-click on a link inside an ad iframe is
        // that frame's own business, and its link is not this tab's to open.
        add(MiddleRelay.watch, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        // Every frame, in the page's own world and ahead of its scripts: a
        // live player's speed nudges go through it (see LiveRate.swift).
        add(LiveRate.script, .atDocumentStart, mainFrameOnly: false, in: .page)
        // Only on Meet, with Settings › Videos › Google Meet's own mini
        // window on: Chrome's little window for a call (see MeetPiP.swift).
        if MeetPiP.applies(url ?? pageAddress) {
            add(MeetPiP.page, .atDocumentStart, mainFrameOnly: true, in: .page)
            add(MeetPiP.bridge, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        }
        // Only a site let reach servers on this Mac (see LocalServers.swift).
        if let local = LocalServers.script(for: url ?? pageAddress, shy: shy) {
            add(local, .atDocumentStart, mainFrameOnly: true, in: .page)
        }
        // Every frame, in the page's own world: a page an extension lists
        // reaches it as chrome.runtime (see ExtensionExternal.swift).
        if #available(macOS 15.4, *), let external = ExtensionExternal.script(for: extensionOwner) {
            add(external, .atDocumentStart, mainFrameOnly: false, in: .page)
        }
        // Every frame, in the page's own world: an extension's script there
        // reads its own address as in Chrome, not masked (see
        // ExtensionPageScript.unmask). Only with an extension that makes a
        // file web-accessible.
        if #available(macOS 15.4, *), let unmask = ExtensionPageScript.unmask(for: extensionOwner) {
            add(unmask, .atDocumentStart, mainFrameOnly: false, in: .page)
        }
        // Passkeys stand in the page's own world — they replace the page's
        // functions — and reach Search through a bridge in Search's, off or on:
        // an extension's page script can carry the patch either way (see
        // Passkeys.swift and ExtensionShims.passkeys).
        if !FormRelay.passkeysOffered {
            // A security key still works with passkeys off: Search's handling
            // goes first, and the off patch hands it only what a key answers.
            if Passkeys.securityKeysPossible {
                add(PasskeyRelay.keysOnly, .atDocumentStart, mainFrameOnly: false, in: .page)
            }
            add(FormRelay.withoutPasskeys, .atDocumentStart, mainFrameOnly: false, in: .page)
        } else {
            add(PasskeyRelay.page, .atDocumentStart, mainFrameOnly: false, in: .page)
        }
        add(PasskeyRelay.bridge, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Every frame but the top, only while Translate Page is switched on:
        // a frame of another site says it's there, to be translated too.
        if PageTranslator.enabled {
            add(PageTranslator.announce, .atDocumentEnd, mainFrameOnly: false, in: Web.world)
        }
        // Only while it is on and not paused: otherwise pages get nothing
        // (see Dusk.swift). Before the document, so a site known to be light
        // is never seen white. Every frame: a frame darkens its own document,
        // led by its page.
        if let dusk = Dusk.shared.script(for: Dusk.host(of: url ?? pageAddress)) {
            add(dusk, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        }
        // A picture opened on its own sits on grey, not white (ImageBackdrop.swift).
        add(ImageBackdrop.script, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        // An XML file or a feed drawn as a tree, and JSON set out (DataPages.swift).
        add(DataPages.script, .atDocumentEnd, mainFrameOnly: true, in: Web.world)
        // YouTube's ads, while Shield is on for the site this tab is on
        // (see YouTubeAds.swift). Every frame; each script does nothing in a
        // frame that isn't YouTube's.
        scripts += YouTubeAds.scripts(for: Dusk.host(of: url ?? pageAddress))
        // YouTube's settings menu stops at its end instead of scrolling the
        // page on (YouTubeMenus, idea 1492). Shield on or off; every frame,
        // for players embedded elsewhere; nothing in a frame not YouTube's.
        add(YouTubeMenus.script, .atDocumentStart, mainFrameOnly: false, in: Web.world)
        // Shorts use the Ambient mode choice from regular videos when they
        // have none of their own (YouTubeAmbient). Shield on or off. The
        // cookie is site-wide, so only the main frame asks for it.
        add(YouTubeAmbient.script, .atDocumentStart, mainFrameOnly: true, in: Web.world)
        if let built, let script = Shield.shared.responseScript(for: url ?? pageAddress, in: built) {
            scripts.append(script)
        }
        // The few sites whose ad-blocker test Shield answers (AdWalls.swift).
        scripts += AdWalls.scripts(for: Dusk.host(of: url ?? pageAddress))
        if !css.isEmpty {
            add(Veiling.style(css), .atDocumentStart, mainFrameOnly: true, in: Web.world)
        }
        // Your own style for this site, the same way and in the same place:
        // only with the setting on, and only a site you wrote one for (see
        // SiteStyles.swift).
        if let style = SiteStyles.shared.css(on: SiteStyles.host(of: url ?? pageAddress)) {
            add(SiteStyles.script(style), .atDocumentStart, mainFrameOnly: true, in: Web.world)
        }
        // Your own page scripts from Store.folder/Scripts (UserScripts.swift):
        // off by default, never in private tabs or an agent's tab, isolated
        // from Web.world.
        if !agent {
            scripts += UserScripts.shared.scripts(for: url ?? pageAddress, shy: shy)
        }
        // A woken page's sessionStorage, back before its scripts (KeptSession).
        // Made here rather than through Armed, whose cache held the
        // page's storage (up to 512 KB) after the page committed and its tab
        // closed. It saved only a resend of the scripts between a
        // wake and its commit, when arm runs again for a redirect.
        if let kept = KeptSession.script(for: self) {
            scripts.append(WKUserScript(
                source: kept,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: Web.world
            ))
        }
        // Its place in a part of the page that scrolls by itself (KeptPlace).
        if let place = KeptPlace.script(for: self) {
            scripts.append(WKUserScript(
                source: place,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: Web.world
            ))
        }
        // Only while a developer tools package has a tool open on this tab
        // (DevToolsPackages.swift).
        scripts += DevToolsPackages.scripts(for: self)
        // The same scripts as the document before's, the usual case, are
        // left where they are: taken out and put back, every one was sent to
        // the page's process again on every link followed.
        guard !controller.userScripts.elementsEqual(scripts, by: ===) else {
            return
        }
        controller.removeAllUserScripts()
        scripts.forEach(controller.addUserScript)
    }

    /// The next document's scripts again, as they now stand.
    func rearm() {
        arm(hiding: veils)
    }

    /// The same stylesheet, for the page that is already up.
    func applyVeils(_ css: String) {
        built?.evaluateInSearch(Veiling.style(css))
    }

    /// Whether what `selector` names is still on screen once the stylesheet
    /// is worn: the page can keep a thing there with its own
    /// `style="… !important"`, and "Hidden" was said of it all the same
    /// (#1270). Asked after `applyVeils`, which the page runs first. Nothing
    /// matching is not "still there".
    func stillShows(_ selector: String, then: @escaping (Bool) -> Void) {
        guard let built else {
            return then(false)
        }
        built.callInSearch("""
        try {
          var el = document.querySelector(selector);
          return !!el && getComputedStyle(el).display !== 'none';
        } catch (e) { return false; }
        """, arguments: ["selector": selector]) { shows in then(shows as? Bool ?? false) }
    }

    /// `shaping`: a drag moves or resizes what is outlined, a click still
    /// hides it (Settings › Browsing › Pages).
    func startPicking(shaping: Bool = false) {
        web.evaluateInSearch("window.__officeVeil && window.__officeVeil.on(\(shaping))")
    }
    func stopPicking() {
        web.evaluateInSearch("window.__officeVeil && window.__officeVeil.off()")
    }

    func foundSignIn() {
        onSignIn?(self)
    }

    /// From the page, in CSS pixels; passed on in points. Page zoom is the
    /// only scale between the two that matters here.
    /// `passwords`: a box of a sign-in with a password, not one only for
    /// passkeys. `name`: the name box of a sign-in that asks for the
    /// password on the next page.
    /// The host of the frame the sign-in box with the caret is in, when it
    /// isn't the page itself: an offer is only made from the page's own site
    /// (ApplePasswordsOffer). Set before `fieldFocused` by FormRelay.
    var fieldFrameHost: String?

    // MARK: cards (Cards.swift)

    /// The frame the card box with the caret is in: the page's own (nil
    /// frame info means the page) or a payment frame CardRelay let through.
    /// A pick fills that frame and no other.
    var fieldFrame: WKFrameInfo?
    /// A payment frame of another origin has the caret in a card box: the
    /// page's own "no box here", about the frame's element, isn't heard.
    private(set) var cardFrameFocused = false
    /// Payment frames that had the caret in a card box, newest last: asked
    /// for the card typed in when the page sends its form (cardSent).
    private var cardFrames: [WKFrameInfo] = []
    /// A card typed into the page (or a payment frame) and sent: the site,
    /// then the card's details by kind. Browser offers to save it.
    var onCardSent: ((Tab, String, [String: String]) -> Void)?

    func cardFrameLeft() {
        cardFrameFocused = false
    }

    // MARK: same-site sign-in frames (#2320)

    /// A cross-origin same-site sign-in frame (such as idmsa.apple.com inside
    /// appstoreconnect.apple.com) has the caret in a sign-in or code box.
    private(set) var signInFrameFocused = false
    private var signInFrameToken = 0
    private var signInFrameState: (
        frame: WKFrameInfo,
        rect: CGRect,
        passwords: Bool,
        name: Bool,
        wide: Bool,
        code: Bool,
        typed: String
    )?

    func signInFrameLeft() {
        signInFrameFocused = false
        signInFrameState = nil
    }

    func signInFrameMoved(_ offset: CGPoint) {
        guard signInFrameFocused, let state = signInFrameState else {
            return
        }
        let origin = state.frame.securityOrigin
        guard FormRelay.sameSiteFrame(scheme: origin.protocol, host: origin.host, as: pageAddress) else {
            signInFrameLeft()
            fieldFrame = nil
            fieldFrameHost = nil
            fieldFocused(nil)
            return
        }
        fieldFrameHost = origin.host
        fieldFrame = state.frame
        fieldFocused(
            state.rect.offsetBy(dx: offset.x, dy: offset.y),
            passwords: state.passwords,
            name: state.name,
            wide: state.wide,
            code: state.code,
            typed: state.typed
        )
    }

    func signInFrameFocus(_ frame: WKFrameInfo, body: [String: Any]) {
        let origin = frame.securityOrigin
        guard FormRelay.sameSiteFrame(
            scheme: origin.protocol,
            host: origin.host,
            as: pageAddress,
            ancestors: body["ancestors"] as? [String]
        ) else {
            return
        }
        let typing = body["typing"] as? Bool ?? false
        if self.typing != typing {
            self.typing = typing
        }
        guard let inner = body["rect"] as? [String: Double],
              let x = inner["x"],
              let y = inner["y"],
              let w = inner["w"],
              let h = inner["h"]
        else {
            guard signInFrameFocused else {
                return
            }
            signInFrameLeft()
            fieldFrame = nil
            fieldFrameHost = nil
            fieldFocused(nil)
            return
        }
        cardFrameLeft()
        signInFrameFocused = true
        let rect = CGRect(x: x, y: y, width: w, height: h)
        let passwords = body["passwords"] as? Bool ?? true
        let name = body["name"] as? Bool ?? false
        let wide = body["wide"] as? Bool ?? true
        let code = body["code"] as? Bool ?? false
        let typed = body["typed"] as? String ?? ""
        signInFrameState = (frame, rect, passwords, name, wide, code, typed)
        signInFrameToken += 1
        let token = signInFrameToken
        built?.evaluateInSearch("window.__officeForms && window.__officeForms.frameBox()") { [weak self] at in
            MainActor.assumeIsolated {
                guard let self,
                      self.signInFrameFocused,
                      self.signInFrameToken == token,
                      FormRelay.sameSiteFrame(scheme: origin.protocol, host: origin.host, as: self.pageAddress)
                else {
                    return
                }
                let place = at as? [String: Double]
                self.fieldFrameHost = origin.host
                self.fieldFrame = frame
                self.fieldFocused(
                    CGRect(x: x + (place?["x"] ?? 0), y: y + (place?["y"] ?? 0), width: w, height: h),
                    passwords: passwords,
                    name: name,
                    wide: wide,
                    code: code,
                    typed: typed
                )
            }
        }
    }

    /// A payment frame's word about its card box (CardRelay): where it is in
    /// the frame, or nil once the caret has left it.
    func cardFrameFocus(_ frame: WKFrameInfo, body: [String: Any]) {
        let origin = frame.securityOrigin
        let gate = CardGate.Frame(scheme: origin.protocol, host: origin.host, port: origin.port)
        guard FormRelay.cards,
              CardGate.offers(
                  page: pageAddress,
                  privateTab: shy,
                  agent: agent,
                  frame: gate,
                  extra: Store.testing ? CardGate.testPaymentOrigins : [],
                  site: Vault.registrable
              )
        else {
            return
        }
        guard let inner = body["rect"] as? [String: Double],
              let kind = body["card"] as? String,
              let x = inner["x"],
              let y = inner["y"],
              let w = inner["w"],
              let h = inner["h"]
        else {
            guard cardFrameFocused else {
                return
            }
            cardFrameFocused = false
            fieldFrame = nil
            fieldFocused(nil)
            return
        }
        cardFrameFocused = true
        // The same frame, told by its origin and address (a message brings a
        // new WKFrameInfo each time).
        let same: (WKFrameInfo)
            -> Bool = {
                $0.securityOrigin.host == origin.host && $0.securityOrigin.port == origin.port
                    && $0.securityOrigin.protocol == origin.protocol && $0.request.url == frame.request.url
            }
        cardFrames = Array((cardFrames.filter { !same($0) } + [frame]).suffix(4))
        let box = body["box"] as? Int ?? 0
        // Where the frame sits on the page, asked of the page: a frame of
        // another origin can't see it.
        built?.evaluateInSearch("window.__officeForms && window.__officeForms.frameBox()") { [weak self] at in
            MainActor.assumeIsolated {
                guard let self, self.cardFrameFocused else {
                    return
                }
                let place = at as? [String: Double]
                self.fieldFrameHost = origin.host
                self.fieldFrame = frame
                self.fieldFocused(
                    CGRect(x: x + (place?["x"] ?? 0), y: y + (place?["y"] ?? 0), width: w, height: h),
                    passwords: false,
                    wide: false,
                    fill: .card(kind, box: box)
                )
            }
        }
    }

    /// A form went out. `card`: what the page's own boxes held, or nil, and
    /// then the payment frames that had a card box are asked (in their own
    /// frame, Search's world) for theirs. Each answer is the frame's alone:
    /// a number from one frame of one origin goes with an expiry from
    /// another frame of that same origin only.
    func cardSent(_ card: [String: Any]?) {
        guard FormRelay.cards,
              !shy,
              !agent,
              let page = pageAddress,
              let host = page.host()?.lowercased() else {
            return
        }
        func strings(_ any: [String: Any]?) -> [String: String] {
            (any ?? [:]).compactMapValues { $0 as? String }.filter { $0.key == "number" || $0.key.hasPrefix("cc-") }
        }
        let own = strings(card)
        if own["number"] != nil {
            onCardSent?(self, host, own)
            return
        }
        guard let built else {
            return
        }
        let frames = cardFrames
        var found: [String: [String: String]] = [:]
        var waiting = frames.count
        guard waiting > 0 else {
            return
        }
        for frame in frames {
            let origin = frame.securityOrigin
            let key = CardGate.origin(scheme: origin.protocol, host: origin.host, port: origin.port)
            built.callAsyncJavaScript("""
            if (location.origin !== origin) return null;
            var c = window.__searchCards;
            return c && c.found ? c.found() : null;
            """, arguments: ["origin": key], in: frame, in: Web.world) { [weak self] result in
                MainActor.assumeIsolated {
                    guard let self else {
                        return
                    }
                    if let got = try? result.get() as? [String: Any] {
                        found[key, default: [:]].merge(strings(got)) { mine, _ in mine }
                    }
                    waiting -= 1
                    guard waiting == 0,
                          self.pageAddress.flatMap(Tab.origin(of:)) == Tab.origin(of: page) else {
                        return
                    }
                    if let whole = found.values.first(where: { $0["number"] != nil }) {
                        self.onCardSent?(self, host, whole)
                    }
                }
            }
        }
    }

    /// The kinds of card box the form of the box the list hung from has,
    /// asked of `frame` (nil: the page) still on `origin`.
    func cardKinds(box: Int?, frame: WKFrameInfo?, origin: String, done: @escaping ([String]) -> Void) {
        guard let built else {
            done([])
            return
        }
        built.callAsyncJavaScript("""
        if (location.origin !== origin) return [];
        var c = window.__searchCards;
        return c ? c.kinds(box) : [];
        """, arguments: ["origin": origin, "box": box.map { $0 as Any } ?? NSNull()], in: frame, in: Web.world) { result in
            done(((try? result.get()) as? [String]) ?? [])
        }
    }

    /// A card's details into the form of the box the list hung from, in
    /// `frame` (nil: the page), only if it is still on `origin`. `done`
    /// hears how many boxes took one (0 or less: none).
    func fillCard(
        _ values: [String: String],
        box: Int?,
        frame: WKFrameInfo?,
        origin: String,
        flash: Bool,
        done: @escaping (Int) -> Void
    ) {
        guard let built else {
            done(-1)
            return
        }
        let tint: Any = flash ? MeCard.tint : NSNull()
        built.callAsyncJavaScript(
            """
            if (location.origin !== origin) return -1;
            var c = window.__searchCards;
            return c ? c.fill(values, box, tint) : -1;
            """,
            arguments: [
                "origin": origin,
                "values": values,
                "box": box.map { $0 as Any } ?? NSNull(),
                "tint": tint,
            ],
            in: frame,
            in: Web.world
        ) { result in
            done(((try? result.get()) as? Int) ?? -1)
        }
    }

    /// `wide`: clearly a sign-in's box, so accounts kept for the site's
    /// other hosts (its registrable domain) may come; otherwise only this
    /// host's own.
    /// `code`: a box for a verification code, which takes nothing of a
    /// sign-in's.
    /// `typed`: what is in a sign-in's name box so far (never a password
    /// box's), which narrows the accounts under it (`fieldTyped`).
    func fieldFocused(
        _ rect: CGRect?,
        passwords: Bool = true,
        name: Bool = false,
        wide: Bool = true,
        code: Bool = false,
        typed: String = "",
        fill: Fill? = nil
    ) {
        fieldTyped = rect == nil ? "" : String(typed.prefix(256))
        guard let rect else {
            onField?(self, nil, false, false, false, false, nil)
            return
        }
        let zoom = built?.pageZoom ?? 1
        onField?(self, CGRect(
            x: rect.minX * zoom,
            y: rect.minY * zoom,
            width: rect.width * zoom,
            height: rect.height * zoom
        ), passwords, name, wide, code, fill)
    }

    /// The name a sign-in that asks for it first was just sent, for the
    /// page after it: that one asks for the password alone, with no box
    /// for the name, and a password saved without its name is half a
    /// login. In memory only — never written down — for this tab alone,
    /// a few minutes, and only for the same site: a private tab's name
    /// never reaches another tab, and another site never sees it.
    private struct SignInName {
        let site: String
        let user: String
        let origin: String?
        let receivedAt = Date()
    }
    private var named: SignInName?

    func gaveName(_ user: String) {
        guard !user.isEmpty,
              user.count <= 256,
              let host = pageAddress?.host()?.lowercased()
        else {
            return
        }
        named = SignInName(site: Vault.registrable(host), user: user, origin: Self.origin(of: pageAddress))
    }

    /// The name sent on the step before, if it was this site's and recent.
    func givenName() -> String? {
        guard let named,
              Date().timeIntervalSince(named.receivedAt) < 300,
              let host = pageAddress?.host()?.lowercased(),
              Vault.registrable(host) == named.site
        else {
            return nil
        }
        return named.user
    }

    /// A name and password the page has just sent — held, not yet offered.
    /// Whether the sign-in worked is only known afterwards: a page that
    /// comes back without a password box took it, one that still has the
    /// box refused it, and only the first is worth remembering.
    private struct SentSignIn {
        let login: Login
        let appleOrigin: String?
        let updateOnly: Bool
        /// A new password with no name in its form: Apple Passwords asks
        /// for the name rather than taking the step before's.
        var asksName = false
        let submittedAt = Date()
    }
    private var sent: SentSignIn?

    func sentSignIn(user: String, password: String, updateOnly: Bool = false, newPassword: Bool = false) {
        // The host now, while the page is still the sign-in page: a moment
        // later it may be somewhere else entirely, and that is not where
        // the password belongs.
        guard let host = pageAddress?.host()?.lowercased() else {
            return
        }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        // A password page with no name on it: the name is the one the step
        // before was sent with.
        let origin = ApplePasswords.saveOrigin(for: pageAddress)
        // A name from a different origin can help with local, site-wide
        // matching, but can't choose which account to write in Apple Passwords.
        // A change with no username belongs to the current form only.
        // A previous sign-in step cannot identify the account to replace.
        // Search's own passwords keep the name the step before was sent
        // with, as before: only Apple Passwords asks for it instead.
        let requestName = newPassword && user.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let name = user.isEmpty && !updateOnly ? givenName() ?? "" : user
        let appleOrigin = updateOnly || requestName || !user.isEmpty || (!name.isEmpty && named?.origin == origin)
            ? origin : nil
        let login = Login(
            host: bare,
            user: name,
            password: password,
            used: nil,
            clear: pageAddress?.scheme?.lowercased() == "http"
        )
        sent = SentSignIn(login: login, appleOrigin: appleOrigin, updateOnly: updateOnly, asksName: requestName)
    }

    /// A form of this page's on its way out, as the browser is asked
    /// whether it may go. The page still has its boxes filled in, so what
    /// is in them is read now (see `sent` in Forms.swift) and held like
    /// any other sign-in, to be offered only if the next page takes it.
    func formSent() {
        built?.evaluateInSearch("window.__officeForms && window.__officeForms.sent && window.__officeForms.sent()")
    }

    /// The page has moved on — a new document has loaded, or the sign-in
    /// fields have gone. If a password went out recently and there is no
    /// longer a box for it, that is a sign-in that took.
    ///
    /// A new document is judged at once. Fields that a page removed by
    /// itself are given a moment first: a sign-in built into the page closes
    /// its form the instant you press the button and puts it back if the
    /// server says no — and offering in between is offering a password that
    /// may be wrong.
    func settleSignIn(navigated: Bool = true) {
        guard let sent else {
            return
        }
        guard Date().timeIntervalSince(sent.submittedAt) < 45 else {
            self.sent = nil
            return
        }
        guard navigated else {
            let stamp = sent.submittedAt
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                // Only if nothing newer went out in the meantime.
                guard let self, self.sent?.submittedAt == stamp else {
                    return
                }
                self.settleSignIn(navigated: true)
            }
            return
        }
        guard let built else {
            return
        }
        built.evaluateInSearch("!!(window.__officeForms && window.__officeForms.hasPassword())") { [weak self] still in
            MainActor.assumeIsolated {
                guard let self, self.sent?.submittedAt == sent.submittedAt else {
                    return
                }
                // The box is still there: a refused sign-in, or the second
                // step of one. Kept for a moment longer, in case the page is
                // still on its way.
                if (still as? Bool) == true {
                    return
                }
                self.sent = nil
                self.named = nil
                let origin = (still as? Bool) == false ? sent.appleOrigin : nil
                self.onCredentials?(self, sent.login, origin, sent.updateOnly, sent.asksName)
            }
        }
    }

    /// Puts a remembered name and password where a person would have typed
    /// them. Nothing is echoed back and nothing is written down here.
    /// `done`, when given, hears back `false` for the one case worth saying
    /// something about: the sign-in fields that were there a moment ago,
    /// when this was offered, are gone by the time it actually runs.
    /// With `onlyOn`, the page checks for itself, when the script runs, that
    /// it is still that origin, port and all: a document that changed after the
    /// last check on this side gets nothing.
    func fill(
        user: String,
        password: String,
        apple: Bool = false,
        onlyOn page: URL? = nil,
        in frame: WKFrameInfo? = nil,
        done: ((Bool) -> Void)? = nil
    ) {
        callForms(
            "fill(user, password, apple)",
            ["user": user, "password": password, "apple": apple],
            in: frame,
            onlyOn: page,
            done: done
        )
    }

    func fillGeneratedPassword(_ password: String, field: String, onlyOn page: URL, done: @escaping (Bool) -> Void) {
        callForms("generate(field, password)", ["field": field, "password": password], onlyOn: page, done: done)
    }

    /// A verification code, into the box it was offered under, on that page
    /// alone (see `fill`).
    func fillCode(_ code: String, onlyOn page: URL, in frame: WKFrameInfo? = nil, done: ((Bool) -> Void)? = nil) {
        callForms("code(code)", ["code": code], in: frame, onlyOn: page, done: done)
    }

    /// A first step's name alone, picked from the accounts under its box.
    func fillName(_ user: String, in frame: WKFrameInfo? = nil, done: ((Bool) -> Void)? = nil) {
        callForms("name(user)", ["user": user], in: frame, onlyOn: nil, done: done)
    }

    /// One of the page script's calls, its values handed over as arguments,
    /// never written into the source. With a page or child frame, the script
    /// first checks it is still that origin — scheme, host and port, as
    /// `fillContact` does; a page or frame that can't be checked gets nothing.
    private func callForms(
        _ call: String,
        _ values: [String: Any],
        in frame: WKFrameInfo? = nil,
        onlyOn page: URL?,
        done: ((Bool) -> Void)?
    ) {
        var origin = ""
        if let frame, !frame.isMainFrame {
            let frameOrigin = frame.securityOrigin
            guard !frameOrigin.host.isEmpty else {
                done?(false)
                return
            }
            origin = CardGate.origin(scheme: frameOrigin.protocol, host: frameOrigin.host, port: frameOrigin.port)
        } else if let page {
            guard let known = Self.origin(of: page) else {
                done?(false)
                return
            }
            origin = known
        }
        let arguments = values.merging(["origin": origin]) { own, _ in own }
        web.callInSearch("""
        if (origin && location.origin !== origin) return false;
        return !!(window.__officeForms && window.__officeForms.\(call));
        """, arguments: arguments, in: frame) { done?(($0 as? Bool) ?? false) }
    }

    /// Your card's details, picked from under a box for one, into the
    /// boxes of its form: `fields` by kind, as autocomplete names them.
    /// `done` hears whether any box took one. `alone`: the box with the
    /// caret only, not the rest of its form. `box`: the page's number for
    /// the box the list hung from. `onlyOn`: the page the list was made
    /// for, whose origin, port and all, the page has to still be. `flash`:
    /// the boxes it fills flash in the accent colour (MeCard.tint).
    func fillContact(
        _ fields: [String: String],
        alone: Bool = false,
        box: Int? = nil,
        onlyOn page: URL? = nil,
        flash: Bool = false,
        done: ((Bool) -> Void)? = nil
    ) {
        var origin = ""
        if let page {
            guard let known = Self.origin(of: page) else {
                done?(false)
                return
            }
            origin = known
        }
        let tint: Any = flash ? MeCard.tint : NSNull()
        web.callInSearch("""
        if (origin && location.origin !== origin) return false;
        return !!(window.__officeForms && window.__officeForms.contact(card, alone, box, tint) > 0);
        """, arguments: [
            "origin": origin,
            "card": fields,
            "alone": alone,
            "box": box.map { $0 as Any } ?? NSNull(),
            "tint": tint,
        ]) {
            done?(($0 as? Bool) ?? false)
        }
    }

    /// A page's origin as the page itself gives it (location.origin):
    /// scheme and host, and the port only when it isn't the scheme's own.
    nonisolated static func origin(of url: URL?) -> String? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              let host = url.host(percentEncoded: true)?.lowercased(),
              !host.isEmpty
        else {
            return nil
        }
        let bracketed = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let port = url.port.flatMap { (scheme == "https" && $0 == 443) || (scheme == "http" && $0 == 80) ? nil : $0 }
        return "\(scheme)://\(bracketed)" + (port.map { ":\($0)" } ?? "")
    }

    func picked(_ veil: Veil) {
        onPick?(self, veil)
    }

    func shaped(_ veil: Veil) {
        onShape?(self, veil)
    }

    /// Show one hidden thing while the pointer rests on its row in the list.
    func peek(_ selector: String, keeping css: String) {
        web.evaluateInSearch(
            "window.__officeVeil && window.__officeVeil.peek(`\(escape(css))`, `\(escape(selector))`)"
        )
    }

    func unpeek(_ css: String) {
        web.evaluateInSearch("window.__officeVeil && window.__officeVeil.unpeek(`\(escape(css))`)")
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")
    }
    func pickingEnded() {
        onPickEnd?(self)
    }
    func pickingFailed(_ reason: String) {
        onPickTrouble?(self, reason)
    }

    /// Called from the page at most ten times a second during scrolling.
    func scrolled(to y: Double, of ceiling: Double, screens: Double? = nil) {
        if let screens {
            measured(screens: screens)
        }
        // In hundredths, and only when that changes, so a small movement
        // doesn't redraw the fill.
        let fraction = ceiling > 0 ? (min(1, max(0, y / ceiling)) * 100).rounded() / 100 : 0
        if fraction != reading {
            reading = fraction
        }
    }

    /// How many screens tall the page is, for the tab switcher.
    func measured(screens: Double) {
        self.screens = (max(1, screens) * 10).rounded() / 10
    }

    func go(to url: URL) {
        navigate(to: url, recording: true)
    }

    private func navigate(to url: URL, recording: Bool) {
        let previous = showsMarkdown ? address : nil
        guard leaveMarkdown() else {
            return
        }
        if recording {
            markdownForward = []
            if let previous, previous != url {
                markdownBack.append(previous)
            }
        }
        // You going somewhere: a certificate cancelled on the page before
        // may be asked for again (ClientCertificates.swift). Not the page
        // going somewhere by itself, which could ask on and on.
        (delegate as? Browser)?.certificateDeclined.remove(id)
        if let own = InternalPage(url: url) {
            show(own)
            return
        }
        // Out of one of Search's own pages, onto the web: Back comes back.
        if let page {
            behind = page
            self.page = nil
            trail = []
            ahead = []
            icon = nil
        }
        // Judged by the page it shows, not by how it was made: a tab an
        // extension's page opened with window.open is built from that
        // extension's configuration too. A tab with no page yet was just
        // built for where it is going, so it goes there.
        if let onCross,
           let here = built?.url ?? address,
           Browser.extensionHost(of: here) != Browser.extensionHost(of: url) {
            onCross(self, url)
            return
        }
        // A sleeping tab sent to a new address gets its web view here, not in
        // wake(), so it needs the same check. An extension does this when it
        // moves its sleeping pin to another of its own pages.
        if asleep {
            useExtensionConfiguration(for: url)
        }
        // Set straight away rather than waiting for the observer: the tab has to
        // stop being blank in the same frame the field disappears, or the empty
        // state flashes back for an instant on its way out.
        address = url
        held = nil
        title = ""
        failure = nil
        reading = 0
        reader = false
        typing = false
        immersed = false
        draft = ""
        // Sent somewhere new, a sleeping tab is simply awake again — with
        // nothing of where it was before to bring back.
        pending = nil
        memory = nil
        picture = nil
        cover = nil
        adoptIcon()
        loadGeneration &+= 1
        if openMarkdown(url) {
            return
        }
        // Not before Shield's list is ready, at launch (see Shield.whenReady).
        let token = loadGeneration
        whenExternalReady(for: url, token: token) { tab in
            // After the session cookies of the last run, while they are
            // still being set back at launch (#1953), and Shield's list:
            // both waited for at once, the load after the later of them.
            var left = 2
            let ready: @MainActor () -> Void = { [weak tab] in
                left -= 1
                guard left == 0 else {
                    return
                }
                guard let tab, tab.loadGeneration == token else {
                    return
                }
                // Out of sight, in its turn (LoadTurns).
                let view = tab.web
                view.inTurn { [weak tab, weak view] in
                    guard let tab, let view, tab.loadGeneration == token, tab.built === view else {
                        return false
                    }
                    view.open(url)
                    // Back, from a page that came out of one of Search's own, goes there.
                    tab.steps()
                    return true
                }
            }
            SharedSignIns.beforeLoad(in: tab.store) { ready() }
            Shield.shared.whenReady { ready() }
        }
    }

    private var waitingForExternal: UInt64?

    /// At launch a page may need an extension's bridge from its first script.
    private func whenExternalReady(for url: URL, token: UInt64, _ load: @escaping (Tab) -> Void) {
        guard #available(macOS 15.4, *), !shy || carriesExtensions else {
            return load(self)
        }
        let extensions = extensionOwner
        let ids = extensions.pendingExternalIDs(for: url)
        guard !ids.isEmpty else {
            return load(self)
        }
        waitingForExternal = token
        extensions.whenLoaded(ids: ids, within: Extensions.externalStartupLimit) { [weak self] in
            guard let self, self.loadGeneration == token else {
                return
            }
            self.waitingForExternal = nil
            // The stage may already have made the view. Give its first
            // document the listings now, including when restoring its history.
            self.arm(hiding: self.veils, to: url)
            load(self)
        }
    }

    /// Brought back from the last session: everything the row needs to draw it,
    /// and nothing fetched.
    /// Given `state`, a closed tab's keepsake, the view built to wake it
    /// opens with that history, as a tab that slept does.
    func restore(url: URL, title: String, name: String? = nil, state: Any? = nil) {
        // Mirroring another window can restore a tab whose WebKit view is
        // nil. A native draft is still a live document.
        guard markdown?.isDirty != true else {
            return
        }
        clearMarkdownHistory()
        if showsMarkdown {
            _ = leaveMarkdown()
            loadGeneration &+= 1
        }
        if let own = InternalPage(url: url) {
            self.name = name
            show(own)
            return
        }
        address = url
        self.title = title
        self.name = name
        pending = url
        restored = true
        memory = state
        adoptIcon()
    }

    /// A pin at rest on the page it was pinned at: closed with ⌘W, not yet
    /// opened since launch, or put to sleep there. Its row says the pin's
    /// own title (pinTitle), and the page's while it shows the page.
    var atPinnedPage: Bool {
        guard pin != nil, asleep, let home, let address else {
            return false
        }
        return Browser.samePage(home, address)
    }

    /// True for a tab that has a place and an address but is holding no page —
    /// brought back from the last session, or put down with ⌘W while pinned.
    var asleep: Bool {
        pending != nil
    }

    /// Where a grouped tab was when its page was put away (Browser.putAway):
    /// gone back to and still there, Close Tab closes it for real.
    var putAwayAt: URL?

    /// The brief moon after a successful manual sleep.
    @Published private var sleepConfirmation: UUID?
    var showsSleepMoon: Bool {
        sleepConfirmation != nil
    }

    /// ⌘W on a pinned tab. The letter keeps its place in the row and the
    /// address is remembered; everything the page was holding is let go, so a
    /// pin you are not reading costs a line in a file and nothing else.
    /// Given `home`, it is put down there instead of where it was: Arc's pin
    /// that goes back to its pinned page once closed (see Preferences.pinsGoHome).
    ///
    /// Given `websiteConfiguration`, the tab uses it for its next web view.
    /// Browser.close passes it when the tab was on an extension's page and
    /// `home` is a website (see there).
    func rest(at home: URL? = nil, websiteConfiguration: WKWebViewConfiguration? = nil) {
        guard let url = home ?? address else {
            // On one of Search's own pages there is no page to let go of,
            // but the pin is still put away in its folded folder (#1603).
            if page != nil {
                tucked = true
                keptInViewChanged()
            }
            return
        }
        guard leaveMarkdown() else {
            return
        }
        clearMarkdownHistory()
        // The title was the page it is leaving; the host stands in until the
        // pinned page is woken and names itself.
        if let home, address != home {
            address = home
            title = home.host ?? ""
        }
        pending = url
        restored = false
        tucked = true
        keptInViewChanged()
        memory = nil
        picture = nil
        reading = 0
        stale = false
        pull = nil
        // Loading about:blank here looked like letting the page go, and
        // wasn't: WebKit keeps the document it just left in the back-forward
        // cache — alive, suspended, and still counted by its own origin as an
        // open tab. Coming back then started a second x.com beside a first
        // that would never answer, and the second waited for it until you
        // gave up and reloaded by hand. Only tearing the view down ends the
        // page; the next wake() builds a fresh one, and a fresh one boots.
        discard(closing: true)
        if let websiteConfiguration {
            configuration = websiteConfiguration
        }
    }

    /// Nobody has looked at this page for a while. Its view goes, as with a
    /// pin put down by hand, but its history and a picture of it stay: the
    /// view built to wake it opens the same page, at the same place, with
    /// Back still going back. What was typed and not sent is the one thing
    /// that can't come back, which is why the browser asks `unsaved` first.
    func sleep(picture: Data?, showingConfirmation: Bool = false) {
        guard markdown == nil else {
            return
        }
        guard let url = address, let built else {
            return
        }
        memory = built.interactionState
        // A private tab's stays in memory: nothing of one is written down.
        self.picture = picture.map { KeptPicture($0, inMemory: shy) }
        pending = url
        restored = false
        stale = false
        pull = nil
        discard()
        if showingConfirmation {
            let confirmation = UUID()
            sleepConfirmation = confirmation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, self.sleepConfirmation == confirmation else {
                    return
                }
                self.sleepConfirmation = nil
            }
        }
    }

    /// A page moved to another space must use that space's cookies. WebKit
    /// binds the store when the view is made, so keep its restorable state
    /// and build the view again with the destination's store. `includingBench`:
    /// a page a test or agent opened follows too, for a space's sign-ins
    /// changing; every other move leaves it where it is.
    func rehome(in space: UUID, includingBench: Bool = false) {
        guard !shy, includingBench || !bench, store !== Spaces.store(for: space) else {
            return
        }
        // Pictures of the page under the sign-ins it leaves, and a word that
        // its page is in another window (Twins.takeLivePage): neither is so
        // here, whether it had a view or was asleep.
        picture = nil
        cover = nil
        away = false
        // Nor the session storage and inner scroll kept as it fell asleep:
        // they are the old space's, and its sign-ins can live in them.
        sleepingSession = nil
        sleepingPlace = nil
        if let built {
            memory = built.isLoading ? nil : built.interactionState
            pending = address ?? built.url
            discard()
        }
        configuration = Web.configuration(space: space)
    }

    /// Settings › Videos wait for a click, changed: the page's next view
    /// is made the new way. One already made keeps what it was made with —
    /// WebKit fixes it then — and its next page follows through its own
    /// autoplay policy (see Autoplay.apply).
    func playbackChanged() {
        // One not made yet is made with what Settings says then.
        made?.mediaTypesRequiringUserActionForPlayback = Web.playback
    }

    /// A document without hand-edited fields (including a PDF or image) has nothing to ask.
    func unsaved(_ done: @escaping (Bool) -> Void) {
        if let markdown {
            done(markdown.isDirty)
        } else {
            PageDrafts.unsaved(in: built, done)
        }
    }

    /// The page as it looks right now, compressed. Drawn by the page's own
    /// process, so a view that is off screen — every tab but the one you are
    /// on — can still be pictured. Nil when there is nothing to draw.
    ///
    /// Kept at the screen's pixels, and saying so: two to a point on a
    /// Retina screen. A JPEG that didn't was read back as twice the page in
    /// points, and a layout that asked the picture for its own size drew it
    /// at twice the page, cropped to its top left, while the tab woke (#781).
    func snapshot(_ done: @escaping (Data?) -> Void) {
        guard let built else {
            return done(nil)
        }
        built.takeSnapshot(with: nil) { image, _ in
            guard let image,
                  image.size.width > 0,
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else {
                return done(nil)
            }
            let scale = CGFloat(cg.width) / image.size.width
            DispatchQueue.global(qos: .utility).async {
                let data = Tab.jpeg(cg, scale: scale)
                DispatchQueue.main.async { done(data) }
            }
        }
    }

    /// A small picture of the page for the tab switcher. A sleeping tab's
    /// comes from the picture kept for waking it; a tab brought back from
    /// last time and not opened yet has none, rather than a page built for it.
    func preview(width: CGFloat, _ done: @escaping (NSImage?) -> Void) {
        if let picture {
            DispatchQueue.global(qos: .userInitiated).async {
                let source = picture.bytes.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
                let options = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: Int(width * 2),
                ] as CFDictionary
                let thumbnail = source.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
                DispatchQueue.main.async {
                    let image = thumbnail.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                    done(image)
                }
            }
            return
        }
        guard let built else {
            return done(nil)
        }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(width))
        built.takeSnapshot(with: configuration) { image, _ in done(image) }
    }

    /// `scale`: pixels to a point, written as the picture's density (72 a
    /// point), which is what NSImage reads its size from.
    private nonisolated static func jpeg(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let dpi = 72 * (scale > 0 ? scale : 1)
        CGImageDestinationAddImage(out, image, [
            kCGImageDestinationLossyCompressionQuality: 0.55,
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ] as CFDictionary)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }

    /// What the store page's own button should say: added, on its way, or
    /// free to add.
    func tellStore(installed: [String], busy: [String]) {
        guard let built,
              let data = try? JSONSerialization.data(withJSONObject: ["installed": installed, "busy": busy]),
              let json = String(data: data, encoding: .utf8)
        else {
            return
        }
        built.evaluateInSearch("window.__officeStore && window.__officeStore.state(\(json))")
    }

    /// The picture comes off the moment there is something better under it
    /// — the page, painted — or you reach for the page yourself.
    func uncover(after delay: TimeInterval = 0) {
        guard let shown = cover else {
            return
        }
        guard delay > 0 else {
            cover = nil
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.cover === shown else {
                return
            }
            self.cover = nil
        }
    }

    /// The page as it was when its video went out to the floating window,
    /// over it while it lands (see Browser.land).
    func cover(with picture: NSImage) {
        cover = picture
    }

    /// That picture off, if it is still the one up.
    func uncover(_ picture: NSImage) {
        guard cover === picture else {
            return
        }
        cover = nil
    }

    /// Set when WebKit said the page's process went away while nobody was
    /// looking at the tab. Coming back to it loads the page again rather
    /// than showing the white that is left.
    var stale = false

    /// How often this page's process has died lately (see CrashCount).
    private var crashes = CrashCount()

    /// Set while the failure up is the one recoverFromCrash gave up with:
    /// there is no process behind the page, so Try again asks for the
    /// address back rather than reloading what isn't there (see reload).
    private var dead = false

    /// The process behind this page just died while it was the one on
    /// screen. `reload()`/`reloadFromOrigin()` lean on state the dead
    /// process was keeping — asking for the address back instead is the
    /// same trick `revive()` and the hollow branch of `reload()` already
    /// use, and the one that doesn't depend on anything the crash took with
    /// it. Tried twice: right after a process dies, WebKit doesn't always
    /// accept the very next load, which is what a reload that looks like it
    /// did nothing actually was.
    ///
    /// Not for ever, though. A page that takes its process down as it loads
    /// — too much memory, a WebKit crash, a call WebKit ends the process for
    /// (see ExtensionShims' `__searchCall`) — came straight back to die
    /// again, and the tab reloaded itself until Search was quit. Past the
    /// side panel's rule, the page says so and waits for Try again.
    /// Answers whether the page was asked for again.
    @discardableResult
    func recoverFromCrash(_ end: PageEnd = .unknown, at now: Date = Date()) -> Bool {
        guard let address else {
            return false
        }
        guard crashes.another(at: now) else {
            failure = end.message
            dead = true
            return false
        }
        failure = nil
        loadAndVerify(address)
        return true
    }

    private var loadGeneration: UInt64 = 0

    /// `web.load`, checked a moment later rather than trusted outright: a
    /// load handed to WebKit right after a process just died, or as the
    /// very first thing a freshly-built view is asked to do, doesn't always
    /// take — no error, no navigation, just a view that goes on sitting on
    /// about:blank with nothing left to say so. Still there, or still
    /// answering for a process that's already gone, is asked once more.
    private func loadAndVerify(_ url: URL, state: Any? = nil, waking: Bool = false) {
        loadGeneration &+= 1
        let token = loadGeneration
        let view = web
        let load: (Tab) -> Void = { [weak view] tab in
            // Not before Shield's list is ready, at launch (see Shield.whenReady).
            Shield.shared.whenReady { [weak tab] in
                guard let view else {
                    return
                }
                tab?.continueLoadAndVerify(url, state: state, view: view, token: token, waited: false)
            }
        }
        // Waking, its sign-ins first: session cookies lost with a network
        // process that ended while it slept come back (idea 1518). Any
        // load also waits, a second at most, while those of the last run
        // are still being set back at launch (#1953); at once otherwise.
        let store = view.configuration.websiteDataStore
        if waking {
            whenExternalReady(for: url, token: token) { tab in
                SharedSignIns.beforeLoad(in: store) { [weak tab] in tab.map(load) }
            }
        } else {
            SharedSignIns.beforeLoad(in: store) { [weak self] in self.map(load) }
        }
    }

    private func continueLoadAndVerify(_ url: URL, state: Any?, view: PageView, token: UInt64, waited: Bool) {
        guard loadGeneration == token, built === view else {
            return
        }
        // Wait for the stage to take the view back before loading into it. A
        // page loaded while its view is off any window boots as a hidden tab,
        // and a site that holds everything until it is shown — x.com does,
        // right down to making no request at all — can then miss being shown a
        // moment later and sit on its placeholder for good. Coming back to a
        // pinned tab after ⌘W is exactly that: select() asks for the view back
        // and wakes the page in the same breath, one synchronous step ahead of
        // SwiftUI actually putting the view on screen. Bounded at about a
        // second, so a wake with no stage waiting for it still loads rather
        // than hanging on one that will never come.
        //
        // The view says when it has a window (see PageView.whenInWindow)
        // rather than being asked every 20 ms: asked, a tab woken by ⌘1–⌘9
        // started loading up to a timer's tick after the stage was ready for
        // it, and a tick that a busy main thread put off made it later.
        if view.window == nil, !waited {
            view.whenInWindow(within: 1) { [weak self, weak view] in
                guard let self, let view else {
                    return
                }
                self.continueLoadAndVerify(url, state: state, view: view, token: token, waited: true)
            }
            return
        }
        // Out of sight, in its turn (LoadTurns): the check after it too,
        // timed from when it was asked for.
        view.inTurn { [weak self, weak view] in
            guard let self, let view, self.loadGeneration == token, self.built === view else {
                return false
            }
            // A tab that slept has its own history to go back to — the page, its
            // back list and its scroll position, in one. Anything else starts
            // from the address. A file does too: its history comes back without
            // the folder it may read, and showed nothing.
            if let state, !url.isFileURL {
                view.interactionState = state
            } else {
                view.open(url)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak view] in
                // A page that has said why it isn't there (recoverFromCrash gave
                // up, or it never arrived) isn't asked for again behind that.
                guard let self,
                      let view,
                      self.loadGeneration == token,
                      self.built === view,
                      self.failure == nil else {
                    return
                }
                guard self.built?.url?.absoluteString != "about:blank" else {
                    view.open(url)
                    return
                }
                view.evaluateJavaScript("document.readyState") { [weak self, weak view] _, error in
                    MainActor.assumeIsolated {
                        guard let self,
                              let view,
                              self.loadGeneration == token,
                              self.built === view,
                              self.failure == nil,
                              let error = error as NSError? else {
                            return
                        }
                        guard error.domain == WKErrorDomain,
                              error.code == WKError.webContentProcessTerminated.rawValue
                        else {
                            return
                        }
                        view.open(url)
                    }
                }
            }
            return true
        }
    }

    /// Coming back to a tab. A page whose process was taken away out of sight
    /// — memory pressure, a long sleep — comes back as a white rectangle, and
    /// WebKit does not always say so for a view that was out of its window.
    /// Asked anything at all, the page answers with one particular error, and
    /// the answer to that is to load it again.
    func revive() {
        guard !showsMarkdown else {
            return
        }
        guard waitingForExternal != loadGeneration else {
            return
        }
        if stale {
            stale = false
            recoverFromCrash()
            return
        }
        guard isWeb, pending == nil, !loading, failure == nil else {
            return
        }
        // A view with no document behind an address: whatever emptied it, the
        // address is what to show, and reload alone would have nothing to do.
        if hollow, let address {
            loadGeneration &+= 1
            let token = loadGeneration, view = web
            view.inTurn { [weak self, weak view] in
                guard let self, let view, self.loadGeneration == token, self.built === view else {
                    return false
                }
                view.open(address)
                return true
            }
            return
        }
        guard let built else {
            return
        }
        let view = built
        let token = loadGeneration
        view.evaluateJavaScript("document.readyState") { [weak self, weak view] _, error in
            MainActor.assumeIsolated {
                guard let self,
                      let view,
                      self.loadGeneration == token,
                      self.built === view,
                      let error = error as NSError? else {
                    return
                }
                guard error.domain == WKErrorDomain,
                      error.code == WKError.webContentProcessTerminated.rawValue
                else {
                    return
                }
                self.recoverFromCrash()
            }
        }
    }

    /// WebKit only loads an extension's page (chrome-extension://…) in a web
    /// view created with that extension's configuration. In any other web
    /// view the page stays blank.
    ///
    /// A sleeping pin can have the wrong configuration for its address:
    /// - After a restart, the pin is created before the extensions have
    ///   loaded, so it gets the normal website configuration.
    /// - A pin that was on a website has the website configuration. ⌘W sends
    ///   it back to its pinned address, which can be an extension's page.
    ///
    /// So before a sleeping tab gets its web view, switch to the extension's
    /// configuration if `url` is an extension's page. Only call this for a
    /// sleeping tab: a popup must keep the configuration WebKit gave it.
    ///
    /// The opposite case, an extension's configuration on a tab that goes to
    /// sleep at a website, is handled in Browser.close.
    private func useExtensionConfiguration(for url: URL) {
        if built == nil, #available(macOS 15.4, *), let extensionConfiguration = Browser.extensionConfiguration(
            for: url,
            profileID: extensionOwner.profile
        ) {
            configuration = extensionConfiguration
        }
    }

    /// Opened for the first time since the app started, or coming back from
    /// ⌘W while pinned. Answers whether there was anything to wake — the
    /// caller's own `revive()`, right after this, is for a tab that went
    /// quiet a different way, and firing it too here raced this very load
    /// with a second one of its own for the same address.
    @discardableResult
    func wake() -> Bool {
        // One of Search's own pages, put away with ⌘W, had nothing to wake:
        // opened again, it is out of its folded folder all the same.
        if tucked, pending == nil {
            tucked = false
            keptInViewChanged()
        }
        guard let url = pending else {
            return false
        }
        if markdown != nil {
            pending = nil
            return true
        }
        useExtensionConfiguration(for: url)
        pending = nil
        away = false
        failure = nil
        reading = 0
        reader = false
        typing = false
        immersed = false
        let state = memory
        memory = nil
        if let data = picture?.bytes, let image = NSImage(data: data) {
            cover = image
            // Whatever happens to the page, the picture doesn't outstay it.
            uncover(after: 4)
        }
        picture = nil
        if openMarkdown(url) {
            return true
        }
        loadAndVerify(url, state: state, waking: true)
        return true
    }

    /// A tab opened by a link is not blank, even though WebKit hasn't started
    /// loading it yet. Saying so now keeps the empty state from flashing up in
    /// the frame between the tab appearing and the page committing.
    func setAddressOptimistically(_ url: URL) {
        address = url
        failure = nil
        adoptIcon()
    }

    /// A new tab again: where it was going turned out to be a file, not a
    /// page, and an address kept for it downloads the file once more
    /// whenever the tab is opened (see Browser.dropEmpty).
    func forget() {
        address = nil
        icon = nil
    }

    /// `looked`: false for a time that was no look, as a session keeps for
    /// a pin never looked at.
    func touch(at when: Date = Date(), looked: Bool = true) {
        touched = when
        if looked {
            self.looked = true
        }
    }

    /// True when the web view holds nothing — never loaded, or emptied —
    /// while the tab still names a page. The white page, in other words.
    var hollow: Bool {
        if showsMarkdown {
            return false
        }
        guard let built else {
            return address != nil
        }
        guard let there = built.url else {
            return address != nil
        }
        return there.absoluteString == "about:blank" && pending == nil && address != nil
    }

    /// A view that has lost its document is given the address back instead:
    /// there is nothing else for it to reload.
    func reload(fromOrigin: Bool = false) {
        if let address, showsMarkdown || canOpenMarkdown(address) {
            navigate(to: address, recording: false)
            return
        }
        // Developer Mode's cache turned off for the site (DevMode.swift).
        let fromOrigin = fromOrigin || DevMode.shared.skipsCache(pageAddress)
        (delegate as? Browser)?.certificateDeclined.remove(id)
        // Search's own pages are drawn from what is there now, always.
        guard page == nil else {
            return
        }
        // A pin put down with ⌘W has no view left to reload; waking it is
        // the reload.
        guard !wake(), waitingForExternal != loadGeneration else {
            return
        }
        reader = false
        // A page whose process has stopped answering: a reload is one more
        // message it never reads, and only quitting Search brought YouTube
        // back (#2419). Its process is ended, as Safari's Reload does on a
        // page that isn't responding, and the page loads in a new one.
        if let built, let again = address ?? built.url, Web.endIfHung(built, responsive: Web.responsiveInTest) {
            failure = nil
            loadAndVerify(again)
            return
        }
        // Try again where it failed, not the page underneath (idea 1080).
        // The failure stays up until that load arrives or fails again.
        if let failedAt, failure != nil, built != nil {
            loadGeneration &+= 1
            web.open(failedAt)
            return
        }
        // Try again on a page that kept crashing: its process is gone, so
        // the address, checked as recoverFromCrash checks it.
        if dead, let address {
            failure = nil
            loadAndVerify(address)
            return
        }
        // A file is read again with the folder it may read (see open).
        // Out of sight, in its turn (LoadTurns).
        loadGeneration &+= 1
        let token = loadGeneration, view = web, again = address.flatMap { hollow || $0.isFileURL ? $0 : nil }
        view.inTurn { [weak self, weak view] in
            guard let self, let view, self.loadGeneration == token, self.built === view else {
                return false
            }
            if let again {
                view.open(again)
            } else if fromOrigin {
                view.reloadFromOrigin()
            } else {
                view.reload()
            }
            return true
        }
    }
    var siteDataReloadAddress: URL? {
        guard page == nil,
              pending == nil,
              built != nil,
              let shown = restAddress,
              failure != nil || address == shown else {
            return nil
        }
        return shown
    }

    func clearSiteAndReload() {
        guard let address = siteDataReloadAddress,
              let site = SiteDataReload.site(at: address),
              let web = built else {
            return
        }
        let token = loadGeneration
        let store = web.configuration.websiteDataStore
        SiteDataReload.run(site: site, in: store, over: web, stillThere: { [weak self, weak web] in
            guard let self, let web else {
                return false
            }
            return self.built === web && self.loadGeneration == token && self.siteDataReloadAddress == address
        }, reload: { [weak self] in
            self?.reload(fromOrigin: true)
        })
    }

    func stop() {
        loadGeneration &+= 1
        if showsMarkdown {
            if loading {
                loading = false
                failure = "Opening the document was cancelled."
            }
            return
        }
        web.stopLoading()
    }

    /// WebKit has no entry on this side. Reopen the page across a native
    /// boundary, keeping the other direction available only after a confirmed move.
    private func stepMarkdownHistory(back: Bool) -> Bool {
        guard let next = back ? markdownBack.last : markdownForward.last else {
            return false
        }
        let visited = historyEndingHere(back: !back)
        guard leaveMarkdown() else {
            return true
        }
        if back {
            markdownBack.removeLast()
            markdownForward += visited
        } else {
            markdownForward.removeLast()
            markdownBack += visited
        }
        discard()
        committed = nil
        navigate(to: next, recording: false)
        steps()
        return true
    }
    /// Straight through, every time. A page that has to be fetched again is
    /// fetched again — nothing is kept behind to make that look otherwise.
    func back() {
        if let page {
            guard let last = trail.popLast() else {
                return
            }
            ahead.append(page)
            self.page = last
            title = last.title
            adoptIcon()
            steps()
            return
        }
        // Back from a load that failed: the page it left, still underneath,
        // with its own address — as Safari's error page steps back to it.
        if failedAt != nil, failure != nil, let there = committed {
            failure = nil
            address = there
            return
        }
        if built?.canGoBack != true, stepMarkdownHistory(back: true) {
            return
        }
        // At the first web page after one of Search's own: back to it.
        if let behind, built?.canGoBack != true {
            show(behind, stepping: false)
            return
        }
        guard !showsMarkdown else {
            return
        }
        loadGeneration &+= 1
        web.goBack()
    }
    func forward() {
        if built?.canGoForward != true, stepMarkdownHistory(back: false) {
            return
        }
        guard !showsMarkdown else {
            return
        }
        if let page {
            guard let next = ahead.popLast() else {
                return
            }
            trail.append(page)
            self.page = next
            title = next.title
            adoptIcon()
            steps()
            return
        }
        loadGeneration &+= 1
        web.goForward()
    }
    /// Every page that way, nearest first, for the list a held Back or
    /// Forward shows: the web pages WebKit keeps. Nothing for a tab whose
    /// page was never built, or one showing a page of Search's own, whose
    /// steps are kept apart (`trail`, `ahead`).
    func pages(back: Bool) -> [WKBackForwardListItem] {
        guard let built, page == nil else {
            return []
        }
        return back ? built.backForwardList.backList.reversed() : built.backForwardList.forwardList
    }
    /// The URL one step back or forward would reach, for opening that page in
    /// a new tab instead of navigating this one (#1924).
    func stepURL(back: Bool) -> URL? {
        guard page == nil else {
            return nil
        }
        if back, failedAt != nil, failure != nil, let committed {
            return committed
        }
        return back ? built?.backForwardList.backItem?.url ?? markdownBack.last
            : built?.backForwardList.forwardItem?.url ?? markdownForward.last
    }
    /// Straight to a page several steps away, as one step.
    func go(to item: WKBackForwardListItem) {
        (delegate as? Browser)?.certificateDeclined.remove(id)
        loadGeneration &+= 1
        web.go(to: item)
    }

    /// Called when the tab is thrown away. Without it the view keeps running
    /// whatever the page left behind — timers, video, sockets.
    func close() {
        (delegate as? Browser)?.tabSwitcher.forget(id)
        sleepingSession = nil
        sleepingPlace = nil
        printCancellations = nil
        // Background operations (removing a space, retiring a window) can
        // reach teardown without going through Close Tab or windowShouldClose.
        // Move the actual draft, even if its file no longer exists.
        if let markdown, markdown.isDirty, let owner = delegate as? Browser {
            let editor = markdownEditor, wasPrivate = shy
            DispatchQueue.main.async {
                let browser = owner.retired ? Browsers.regularWindow(profile: owner.profileID, foreground: true) : owner
                browser.keepMarkdown(markdown, editor: editor, shy: wasPrivate)
            }
        }
        if showsMarkdown {
            showsMarkdown = false
            markdown = nil
            markdownEditor = nil
        }
        clearMarkdownHistory()
        (delegate as? Browser)?.forgetSettings(for: id)
        (delegate as? Browser)?.rowKeys[id] = nil
        TidyTitles.closed(self)
        onZoom = nil
        onLink = nil
        onPick = nil
        onShape = nil
        onPickEnd = nil
        onSignIn = nil
        onField = nil
        onCredentials = nil
        // A peek or a small window put away: gone for the extensions too.
        if #available(macOS 15.4, *) {
            extensionOwner.closedAside(self)
        }
        discard(closing: true)
        // The last private tab gone, in every window: what its pages wore
        // goes with it.
        guard shy else {
            return
        }
        let others = Browsers.all.flatMap { $0.tabs + $0.parkedTabs }
        if !others.contains(where: { $0.shy && $0 !== self }) {
            Favicons.shared.forgetShy()
        }
    }

    /// The page's sound started or stopped. Stopped, after it had played,
    /// one timer counts down; started again, or the page gone, it is dropped.
    private func heard(_ on: Bool) {
        let was = noisy
        noisy = on
        if on || was {
            lastHeard = Date()
        }
        // Playing again, from the player or from the page: nothing paused,
        // and nothing left suspended.
        if on {
            stilled = false
            if suspended {
                suspended = false
                built?.setAllMediaPlaybackSuspended(false) {}
            }
        }
        quiet?.invalidate()
        quiet = nil
        if on {
            MediaKeysKeeper.shared.played(self)
            fullPace(true)
        }
        guard was, !on else {
            return
        }
        // The tab that kept the keys while Search was in front gives them
        // up: this one is paused last now (see MediaKeys.swift).
        MediaKeysKeeper.shared.paused(self)?.handBack()
        quiet = Timer.scheduledTimer(withTimeInterval: MediaKeys.wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hush() }
        }
    }

    /// The page is going: its count and its frames with it, and what the
    /// player paused on it.
    func leaving() {
        quiet?.invalidate()
        quiet = nil
        media.forget()
        handPause()
    }

    /// The player's pause (Player.swift): what plays is paused and
    /// remembered, in each frame that played and then in the page, and once
    /// the page has done that, WebKit suspends what a script can't reach — a
    /// player in a shadow root, one never put in the page — to be resumed by
    /// the player's play.
    func still() {
        guard noisy, let built else {
            return
        }
        stilled = true
        Store.interacted(with: built)
        for frame in media.frames {
            built.evaluateJavaScript(Player.still, in: frame, in: Web.world) { _ in }
        }
        built.evaluateJavaScript(Player.still, in: nil, in: Web.world) { [weak self] _ in
            // Played again or gone in the meantime: nothing to suspend.
            guard let self, self.built === built, self.stilled, !self.suspended else {
                return
            }
            self.suspended = true
            built.setAllMediaPlaybackSuspended(true) {}
        }
    }

    /// The player's play: what its pause stopped, playing again — WebKit's
    /// suspension lifted first, which resumes only what was still playing
    /// when it began, then what the script paused.
    func playAgain() {
        guard stilled, let built else {
            return
        }
        Store.interacted(with: built)
        if suspended {
            suspended = false
            built.setAllMediaPlaybackSuspended(false) {}
        }
        for frame in media.frames {
            built.evaluateJavaScript(Player.again, in: frame, in: Web.world) { _ in }
        }
        built.evaluateJavaScript(Player.again, in: nil, in: Web.world) { _ in }
    }

    /// The player's pause given up — put away with its cross, the tab gone
    /// to, its page leaving: what WebKit suspended is paused as by the
    /// page's own button, and the suspension lifted, so the page plays and
    /// pauses as it would and the next page starts with nothing held.
    func handPause() {
        stilled = false
        guard suspended else {
            return
        }
        suspended = false
        guard let built else {
            return
        }
        // Paused while suspended, a player stays paused once it is lifted.
        // Sent one after the other, they reach the page in that order.
        built.pauseAllMediaPlayback {}
        built.setAllMediaPlaybackSuspended(false) {}
    }

    /// A page in picture in picture or on a call stays awake with its window
    /// covered: out of App Nap, and with WebKit's occlusion detection off.
    /// Covered by another app, the window made the page one nobody sees, and
    /// a call site's own camera loop stalled as it did with the page out of
    /// the window (see StageView.calls); Google Meet's mini window, drawn
    /// from that page, froze with it.
    func settleAwake() {
        let needed = inPictureInPicture || onCall
        NativePiP.keepAwake(for: self, active: needed)
        guard let web = built else {
            return
        }
        if needed {
            if !pausedOcclusion, NativePiP.occlusionDetectionEnabled(web) {
                NativePiP.setOcclusionDetection(web, enabled: false)
                pausedOcclusion = true
            }
        } else if pausedOcclusion {
            pausedOcclusion = false
            NativePiP.setOcclusionDetection(web, enabled: true)
        }
    }

    /// WebKit's report that this tab's page entered or left macOS's picture
    /// in picture. Keeps the page alive in its stage and out of App Nap while
    /// PiP is up, and releases both the moment PiP closes.
    func setPictureInPicture(_ on: Bool) {
        pictureInPictureGrace?.cancel()
        pictureInPictureGrace = nil
        if inPictureInPicture != on {
            inPictureInPicture = on
        }
        built?.inPictureInPicture = on
        settleAwake()
        if on {
            quiet?.invalidate()
            quiet = nil
            if suspended {
                stilled = false
                suspended = false
                built?.setAllMediaPlaybackSuspended(false) {}
            }
        } else {
            (built?.superview as? StageView)?.updateHeld()
            // Paused in picture in picture, its timer was dropped on the way
            // in: without another, the media keys stayed Search's for good.
            rearmQuiet()
        }
    }

    /// The countdown to `hush` again, for a page paused while its video was
    /// out, where `hush` would not act and nothing else restarts it.
    private func rearmQuiet() {
        guard !noisy, !floating, !inPictureInPicture, built != nil, quiet == nil else {
            return
        }
        quiet = Timer.scheduledTimer(withTimeInterval: MediaKeys.wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hush() }
        }
    }

    /// Hold this tab's view in its stage briefly after asking WebKit to enter
    /// macOS picture in picture, bridging the async gap until WebKit fires
    /// `_webView:hasVideoInPictureInPictureDidChange:`.
    func expectPictureInPicture() {
        guard !inPictureInPicture, let web = built else {
            return
        }
        web.inPictureInPicture = true
        pictureInPictureGrace?.cancel()
        let clear = DispatchWorkItem { [weak self, weak web] in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                self.pictureInPictureGrace = nil
                guard !self.inPictureInPicture else {
                    return
                }
                web?.inPictureInPicture = false
                (web?.superview as? StageView)?.updateHeld()
            }
        }
        pictureInPictureGrace = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: clear)
    }

    /// Quiet long enough: the paused media muted, in the page and in each
    /// frame that played, so the Mac hands the media keys back. Never while
    /// the video is out in the floating window or macOS picture in picture.
    private func hush() {
        quiet = nil
        if !noisy {
            fullPace(false)
        }
        guard !noisy, !floating, !inPictureInPicture, built != nil else {
            return
        }
        // Paused last, with Search in front: it keeps the keys (idea 1350).
        guard MediaKeysKeeper.shared.handsBack(self) else {
            return
        }
        handBack()
    }

    /// A page that plays sound keeps its timers at full pace while it is out
    /// of sight, as Chrome keeps an audible tab's, and for the ten seconds
    /// after its sound stops (hush), long enough for a player to move on to
    /// the next track. WebKit otherwise slows a hidden page's timers to one a
    /// second even while it plays, and a player that takes a few dozen timer
    /// hops between tracks — Spotify's, pinned behind another tab — sat
    /// silent between songs (idea 997). Nothing else changes: a hidden page
    /// still draws no frames.
    private func fullPace(_ on: Bool) {
        guard let built, pacing != on else {
            return
        }
        pacing = on
        let preferences = built.configuration.preferences
        let selector = NSSelectorFromString("_setHiddenPageDOMTimerThrottlingEnabled:")
        guard preferences.responds(to: selector),
              let method = class_getMethodImplementation(type(of: preferences), selector) else {
            return
        }
        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method, to: Set.self)(preferences, selector, !on)
    }

    /// The media keys given back now: what played here, paused, is muted
    /// (MediaKeys.watch). Never while the video is out in the floating window
    /// or macOS picture in picture.
    func handBack() {
        guard !noisy, !floating, !inPictureInPicture, let built else {
            return
        }
        built.evaluateJavaScript(MediaKeys.hush, in: nil, in: Web.world) { _ in }
        for frame in media.frames {
            built.evaluateJavaScript(MediaKeys.hush, in: frame, in: Web.world) { _ in }
        }
    }

    /// The view and everything listening to it, gone — timers, video,
    /// sockets, and the document WebKit would otherwise keep in its
    /// back-forward cache. The tab keeps its address; `web` builds again the
    /// next time anyone asks for it.
    /// `closing`: the tab is closed or put down for good, nothing of its
    /// page wanted any more, and the page is closed at once (see the end).
    private func discard(closing: Bool = false) {
        passingVeils = []
        clearPullRequestStatus()
        pullRequestPreference = nil
        loadGeneration &+= 1
        typedAddress = nil
        seekingTwin = false
        sent = nil
        popupGesture.clear()
        if !blockedPopups.isEmpty {
            blockedPopups = []
        }
        translationGone(sleeping: true)
        watch = []
        // The page still loading goes with its view, and what said so goes
        // first: its stopLoading below is heard by no one. Left set, a pin
        // put down mid-load spun on its row for good.
        if loading {
            loading = false
        }
        pacing = false
        ears.stop()
        noisy = false
        quiet?.invalidate()
        quiet = nil
        media.forget()
        // What the player paused went with the page: nothing to play again,
        // and the suspension with the view.
        stilled = false
        suspended = false
        pictureInPictureGrace?.cancel()
        pictureInPictureGrace = nil
        if inPictureInPicture {
            inPictureInPicture = false
        }
        callWatch?.stop()
        callWatch = nil
        if onCall {
            onCall = false
        }
        if capture.any {
            capture = Capture()
        }
        dropWaiting()
        cameraPaused = false
        microphonePaused = false
        NativePiP.keepAwake(for: self, active: false)
        guard let web = built else {
            pausedOcclusion = false
            return
        }
        InWindowFullScreen.ended(web)
        web.inPictureInPicture = false
        if pausedOcclusion {
            pausedOcclusion = false
            NativePiP.setOcclusionDetection(web, enabled: true)
        }
        DevToolsPackages.unload(web)
        (delegate as? Browser)?.cancelDisplay(for: web)
        built = nil
        // A process too busy to hear the view go would outlive it (#1264).
        Stuck.watch(web)
        // Back and Forward said what the view let go of could do. The next
        // view starts with nothing to go back to, and its observers only hear
        // a change: left as it was, a pin put down showed Back lit, and Back
        // did nothing. A tab that slept says it again as its history returns.
        steps()
        Passkeys.shared.forget(web)
        let controller = web.configuration.userContentController
        Web.release(controller)
        controller.removeAllUserScripts()
        web.draftFrames.removeAll()
        // Other extension tabs still use this controller. Their existing
        // listeners need the relay, and their next documents need its script.
        if #available(macOS 15.4, *), Extensions.ownsPages(controller) {
            PopupGestureRelay.install(on: controller)
            controller.addUserScript(PopupGestureRelay.userScript)
            controller.add(PageDrafts.shared, contentWorld: Web.world, name: PageDrafts.name)
            controller.addUserScript(Armed.script(
                PageDrafts.script,
                .atDocumentStart,
                mainFrameOnly: false,
                in: Web.world
            ))
        }
        web.onMenuClosed = nil
        web.onPull = nil
        web.leave = nil
        web.onTouch = nil
        web.onWheelZoom = nil
        web.onKeys = nil
        web.searchName = nil
        web.bookmarked = nil
        web.onBookmark = nil
        web.groundTitle = nil
        web.onGround = nil
        web.translating = nil
        web.onTranslate = nil
        web.onImage = nil
        web.pictureItems = nil
        web.onSearch = nil
        web.onGoTo = nil
        web.onOpenStep = nil
        web.stopLoading()
        // Every handler below is an empty closure rather than nil: some WebKit
        // builds (seen on macOS 14 and 15) call the handler without checking it,
        // so closing a tab crashed inside closeAllMediaPresentations (#1031).
        web.setAllMediaPlaybackSuspended(true) {}
        web.closeAllMediaPresentations {}
        // Detaching a view doesn't end capture or playback while something still holds it.
        web.setCameraCaptureState(.none) {}
        web.setMicrophoneCaptureState(.none) {}
        web.navigationDelegate = nil
        web.uiDelegate = nil
        SecureInput.resign(web)
        web.removeFromSuperview()
        SecureInput.scheduleRelease()
        // WebKit closes a page only when its view is freed, and a view let
        // go here can still be held a long while: by a call into the page
        // still waiting for its answer (going to sleep asks the page three
        // things, and each answer's closure holds the view), a picture being
        // taken, anything else that kept it. A page that doesn't answer — one
        // blocked or stuck — then never let go of its view, nor its view of
        // its process: closed and slept tabs left page processes of hundreds
        // of megabytes running for good (#1806). A view still there a moment
        // on has its page closed by hand: its process, with no page left,
        // ends (one too stuck to hear is ended by WebKit ten seconds later),
        // and whatever still waits on the page hears it is gone and lets the
        // view go. One freed by then went the usual way, untouched.
        //
        // A tab closed has nothing to wait for, and its page is closed now,
        // as Safari closes a tab's. Left to whatever let go of the view
        // last, that could be WebKit itself, in the middle of drawing: a
        // page still loading has asked to hear of its next frame (the first
        // frame's fade-in, a picture being taken), and WebKit holds the view
        // until that frame comes in. Freed there, the page went from under
        // the frame being drawn, and Search crashed in WebKit's display link
        // (#1863: ⌘W over tabs still loading). Closed here, the page stops
        // drawing first, and the view goes later with nothing left to draw.
        if closing {
            Web.close(web)
        } else {
            Web.close(web, ifHeldFor: Web.heldGrace)
        }
    }
}

/// Whether the page is making noise.
///
/// WebKit knows, but only says so through a name that isn't part of the public
/// framework — so it is asked whether it answers to that name at all before
/// anyone listens, and the tab simply goes without the indicator if it doesn't.
final class AudioWatch: NSObject {
    private static let key = "_isPlayingAudio"

    private weak var web: WKWebView?
    private var tell: ((Bool) -> Void)?

    func watch(_ web: WKWebView, _ tell: @escaping (Bool) -> Void) {
        guard web.responds(to: NSSelectorFromString(AudioWatch.key)) else {
            return
        }
        self.web = web
        self.tell = tell
        web.addObserver(self, forKeyPath: AudioWatch.key, options: [.new], context: nil)
    }

    func stop() {
        guard let web, tell != nil else {
            return
        }
        web.removeObserver(self, forKeyPath: AudioWatch.key)
        tell = nil
        self.web = nil
    }

    override func observeValue(
        forKeyPath path: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard path == AudioWatch.key else {
            return
        }
        let on = (change?[.newKey] as? Bool) ?? false
        DispatchQueue.main.async { self.tell?(on) }
    }

    deinit { stop() }
}

/// The middle button on a link, as the page reports it.
///
/// A middle-click on a link opens it beside the tab you are on, in every
/// other browser, and WebKit leaves that to the browser: it tells the page
/// about the click and hands this app no navigation action for it at all, the
/// way it does for ⌘-click (and where it does report a button, it answers
/// with a mask — 1 left, 2 right, 4 middle — so a check for the middle button
/// as 2 would catch the right one). The page can see the click, though, so
/// the page is asked: its own `auxclick` for the middle button names the link
/// under the pointer, and from there it is an ordinary address to open.
///
/// Only the main frame, only a real link to somewhere this browser
/// would go, and only the middle button. A page's own handler runs as it
/// always did — this says where to, and changes nothing about the click.
///
/// Two things are checked before anything is opened. The event has to carry a
/// real click: a synthesized `auxclick` is not one, so a page that dispatches
/// its own does not get a tab per dispatch. And it has to be unclaimed — a
/// click a page has called `preventDefault` on is a click it has dealt with,
/// which is why this listens as the event comes back up rather than on the
/// way down, where nothing has answered yet.
final class MiddleRelay: NSObject, WKScriptMessageHandler {
    static let name = "officeMiddle"

    weak var tab: Tab?

    static let watch = """
    (function () {
      if (window.__officeMiddle) return;
      window.__officeMiddle = true;
      // Heard on the way down, before the page's own handlers, since some
      // stop the event there — YouTube's links did, and a middle-click on
      // them opened nothing, only some of the time. Whether the page wanted
      // the click for itself is asked once they have all run: a page that
      // prevented it keeps it, as in Chrome.
      // The link is found now: once the event is over its path is empty.
      window.addEventListener('auxclick', function (e) {
        if (e.button !== 1 || !e.isTrusted) return;
        var href = link(e);
        if (!href) return;
        setTimeout(function () {
          if (!e.defaultPrevented) window.webkit.messageHandlers.officeMiddle.postMessage({ href: href });
        }, 0);
      }, true);
      // ⌘-click on a link: a tab of its own, whatever the page does with
      // the click. Some shops (Zara Home's grid, for one) take every click
      // on a product for their own router and never look at ⌘, so the page
      // went where you were. Taken here, on the way down, before them —
      // only a link to the web that leaves this page: a link to "#" is a
      // button in disguise, and keeps doing what the page makes it do.
      // ⇧ as well brings the new tab to the front, as in every browser.
      window.addEventListener('click', function (e) {
        if (e.button !== 0 || !e.isTrusted || !e.metaKey || e.ctrlKey || e.altKey) return;
        var a = anchor(e);
        if (!a || a.hasAttribute('download')) return;
        var href = link(e);
        if (!/^https?:/i.test(href)) return;
        if (href.split('#')[0] === location.href.split('#')[0]) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        window.webkit.messageHandlers.officeMiddle.postMessage({ href: href, front: e.shiftKey });
      }, true);
      // A page on this Mac linking to another file. WebKit lets a file page
      // read only its own folder, and drops a click on a link out of it
      // before Search is asked: the page stayed where it was, and only the
      // address typed in opened it. Search opens it the way it opens a typed
      // one. A plain click the page hasn't claimed, to a file, not a jump
      // within the page and not a download.
      if (location.protocol === 'file:') window.addEventListener('click', function (e) {
        if (e.button !== 0 || !e.isTrusted || e.defaultPrevented) return;
        if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
        var a = anchor(e);
        if (!a || a.hasAttribute('download')) return;
        var target = (a.getAttribute('target') || '').toLowerCase();
        if (['', '_self', '_top', '_parent', '_blank'].indexOf(target) < 0) return;
        var href = a.href;
        if (typeof href !== 'string' || href.indexOf('file:') !== 0) return;
        if (href.split('#')[0] === location.href.split('#')[0]) return;
        e.preventDefault();
        window.webkit.messageHandlers.officeMiddle.postMessage({ file: href, blank: target === '_blank' });
      }, false);
      function anchor(e) {
        var path = e.composedPath();
        for (var i = 0; i < path.length; i++) {
          var tag = path[i].tagName ? path[i].tagName.toLowerCase() : '';
          if (tag === 'a' || tag === 'area') return path[i];
        }
        return null;
      }
      function link(e) {
        // The path, not the parents: a link inside an open shadow root is
        // on it too. An <area> of an image map is a link, and so is an SVG
        // <a>, whose href is an object that holds the address as written.
        var path = e.composedPath();
        for (var i = 0; i < path.length; i++) {
          var el = path[i];
          var tag = el.tagName ? el.tagName.toLowerCase() : '';
          if (tag !== 'a' && tag !== 'area') continue;
          var href = el.href;
          if (href && typeof href === 'object') {
            try { href = href.baseVal ? new URL(href.baseVal, el.baseURI).href : ''; } catch (_) { href = ''; }
          }
          if (!href) continue;
          return href;
        }
        return '';
      }
    })();
    """

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        // A file page's link to another file (see watch): only from a file
        // page's main frame, only to a file, which then gets the folder it
        // would have had typed in, and no more (WKWebView.open).
        if let body = message.body as? [String: Any], let file = body["file"] as? String {
            guard message.frameInfo.isMainFrame,
                  message.frameInfo.securityOrigin.protocol == "file",
                  let url = URL(string: file),
                  url.isFileURL
            else {
                return
            }
            let blank = body["blank"] as? Bool ?? false
            MainActor.assumeIsolated { [weak self] in
                guard let self, let tab, tab.address?.isFileURL == true else {
                    return
                }
                tab.onFileLink?(tab, url, blank)
            }
            return
        }
        guard let body = message.body as? [String: Any],
              message.frameInfo.isMainFrame,
              let href = body["href"] as? String,
              let url = URL(string: href),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return
        }
        // Only a ⌘-click carries the Shift key's state, even when false.
        let click: Tab.LinkClick = (body["front"] as? Bool).map { $0 ? .shiftCommand : .command } ?? .middle
        MainActor.assumeIsolated { [weak self] in
            guard let self, let tab else {
                return
            }
            tab.onLinkClick?(tab, url, click)
        }
    }
}

/// A web view that reads the two-finger swipe for itself.
final class PageView: WKWebView, NSTextContent {
    // WKWebView is itself the AppKit text-input client while a DOM input is
    // focused. Annotate that responder; never move the caret to a second field.
    private var requestedContentType: NSTextContentType?
    private var currentCodeFocus: (() -> Bool)?
    private var codeTarget: MessageCodeTarget?
    private var codeFrame: WKFrameInfo?
    private var codeCheck: Task<Void, Never>?

    @objc dynamic var contentType: NSTextContentType? {
        get {
            guard requestedContentType == .oneTimeCode else {
                return requestedContentType
            }
            return hasCodeFocus ? .oneTimeCode : nil
        }
        set { requestedContentType = newValue }
    }

    private var hasCodeFocus: Bool {
        guard let window,
              window.isKeyWindow,
              window.firstResponder === self,
              window.attachedSheet == nil else {
            return false
        }
        return currentCodeFocus?() == true
    }

    func clearMessageCodeHint(untilRefocus: Bool = false) {
        guard let previous = codeTarget else {
            return
        }
        codeCheck?.cancel()
        codeCheck = nil
        contentType = nil
        currentCodeFocus = nil
        callAsyncJavaScript(
            "window.__officeForms?.disarmCode(field);",
            arguments: ["field": previous.field],
            in: codeFrame,
            in: Web.world
        ) { _ in }
        // A scroll or mouse-up reports the same field again. After Escape it
        // stays dismissed; a fresh focus gets a new field token.
        if !untilRefocus {
            codeTarget = nil
            codeFrame = nil
        }
        inputContext?.invalidateCharacterCoordinates()
    }

    /// Give the original key to WebKit once, as in a normal text field.
    /// Calling inputContext.handleEvent directly consumes even an ordinary
    /// Escape with no menu, bypassing the site's keydown handler.
    func handleMessageCodeEscape(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.keyCode == 53,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              event.window === window,
              hasCodeFocus else {
            return false
        }
        let composing = inputContext?.client.hasMarkedText() == true
        keyDown(with: event)
        if !composing {
            clearMessageCodeHint(untilRefocus: true)
        }
        return true
    }

    func updateMessageCodeHint(
        _ target: MessageCodeTarget?,
        frame: WKFrameInfo,
        checkTrust: @escaping (PageView, URL) async -> Bool = { web, page in
            guard let host = page.host(), let trust = web.serverTrust else {
                return false
            }
            return await MessageCodeTarget.trusts(trust, host: host)
        },
        current: @escaping () -> Bool
    ) {
        guard target != codeTarget else {
            return
        }
        clearMessageCodeHint()
        guard let target else {
            return
        }
        codeTarget = target
        codeFrame = frame
        currentCodeFocus = current
        codeCheck = Task { [weak self] in
            guard let self else {
                return
            }
            let trusted = await checkTrust(self, target.page)
            guard !Task.isCancelled else {
                return
            }
            guard trusted, current() else {
                clearMessageCodeHint()
                return
            }
            let armed = await withCheckedContinuation { continuation in
                self.callAsyncJavaScript(
                    "return !!window.__officeForms?.armCode(field);",
                    arguments: ["field": target.field],
                    in: frame,
                    in: Web.world
                ) { result in
                    continuation.resume(returning: (try? result.get()) as? Bool == true)
                }
            }
            guard !Task.isCancelled else {
                return
            }
            guard current(), armed else {
                clearMessageCodeHint()
                return
            }
            contentType = .oneTimeCode
            inputContext?.invalidateCharacterCoordinates()
        }
    }

    /// Before WebKit can load anything into its store (Store.network).
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        Store.network()
        super.init(frame: frame, configuration: configuration)
    }

    required init?(coder: NSCoder) {
        nil
    }

    var draftFrames: [WKFrameInfo] = []

    /// The page's document is in, WebKit's DOMContentLoaded: from here on
    /// the page is there to read, and what it still loads is its images,
    /// scripts and trackers. The loading line ends here, rather than waiting
    /// on them a third of the way along (LoadingLine). Set by the navigation
    /// delegate; watched, so `dynamic`.
    @objc dynamic var documentIn = false

    /// In the room off every screen (PageRoom), and seen there.
    private var inRoom = false

    /// True while a video in this view is out in macOS's picture in picture
    /// (or entering it), so StageView keeps the view in its window unseen.
    var inPictureInPicture = false

    var onMenuClosed: (() -> Void)?

    /// Two fingers spread on a peek open it as a tab, as zooming into it
    /// would make it bigger: the panel grows a little with the fingers, the
    /// trackpad taps once when letting go would open it, and lighter when
    /// the fingers come back under that. Only while the page isn't zoomed
    /// in: a page already zoomed takes its pinch as it always did.
    private var peekSpread: CGFloat = 0
    private var peekArmed = false
    static let peekOpens: CGFloat = 0.3

    override func magnify(with event: NSEvent) {
        stopSmartZoom()
        if !peekPinch(event.phase, by: event.magnification) {
            super.magnify(with: event)
        }
    }

    /// One step of a pinch on this page: false when it isn't a peek's to
    /// take, and the page zooms as usual. Also how a test pinches.
    @discardableResult
    func peekPinch(_ phase: NSEvent.Phase, by amount: CGFloat) -> Bool {
        guard let browser = Browsers.all.first(where: { $0.peekTab?.web === self }),
              magnification <= 1.001 || peekSpread != 0 else {
            return false
        }
        switch phase {
        case .began:
            peekSpread = 0
            peekArmed = false
        case .changed:
            peekSpread += amount
            let armed = peekSpread >= PageView.peekOpens
            if armed != peekArmed {
                NSHapticFeedbackManager.defaultPerformer.perform(
                    armed ? .levelChange : .alignment,
                    performanceTime: .now
                )
                peekArmed = armed
            }
            browser.peekPinch = max(0, min(1, peekSpread / PageView.peekOpens))
        case .ended, .cancelled:
            let open = peekArmed && phase == .ended
            peekSpread = 0
            peekArmed = false
            if open {
                browser.openPeekGrown()
            } else {
                withAnimation(Motion.quick) { browser.peekPinch = 0 }
            }
        default:
            break
        }
        return true
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        super.didCloseMenu(menu, with: event)
        onMenuClosed?()
    }

    /// The page's own right-click menu. WebKit puts extensions' items for the
    /// page in it itself; Search adding them again showed each one twice.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let link = menuLink
        menuLink = nil
        // Over a picture (ImageRelay, told just before this menu, for this
        // menu only): one that is no link gets this app's picture menu; one
        // that is keeps this one, its Copy Image and Download Image, which
        // on some sites do nothing, done by this app's own (PictureMenu).
        if let kept = picture, Date().timeIntervalSince(kept.at) < PictureMenu.fresh {
            picture = nil
            let replaced = PictureMenu.shape(menu, picture: kept.url, keep: kept.keep, items: { [weak self] in
                self?.pictureItems?($0) ?? []
            }, retarget: { [weak self] item in
                guard let self else {
                    return
                }
                item.target = self
                item.action = item.identifier?
                    .rawValue == "WKMenuItemIdentifierCopyImage" ? #selector(copyImage(_:)) :
                    #selector(downloadImage(_:))
                item.representedObject = kept.url
            })
            if replaced {
                return
            }
        }
        picture = nil
        // WebKit's Open Link, first in the menu, does just what a click on
        // the link does, a new tab for a target=_blank link and a peek from
        // a pin included. In the top place it was what a hand used to
        // Chrome, Firefox or Arc chose for Open Link in New Tab, and the
        // page it was on went. None of those has it for a link.
        if let index = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLink" }) {
            menu.removeItem(at: index)
        }
        // WebKit names it for a window, but a new window's page arrives here
        // as a new tab (Browser's createWebViewWith), so it says so. The tab
        // stays behind this one, as in Safari and Chrome, and as a ⌘-click's
        // does; with ⌥ held the item becomes one that goes to it, WebKit's
        // own, as it always was. Without a mouse's middle button, this is
        // the way to a tab in the background that needs no key held.
        if let index = menu.items
            .firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow" }) {
            let item = menu.items[index]
            if let front = item.copy() as? NSMenuItem {
                front.title = "Open Link in New Tab and Go to It"
                front.keyEquivalentModifierMask = .option
                front.isAlternate = true
                menu.insertItem(front, at: index + 1)
            }
            // Keep the new-tab item and its Option alternate together.
            var at = index + 1
            while at < menu.items.count, menu.items[at].isAlternate {
                at += 1
            }
            // With Split View on, the link beside this page instead, the two
            // as a pair. A copy of WebKit's item, for what WebKit reads off
            // it when the action reaches it.
            if Shared.prefs.splitView, let beside = item.copy() as? NSMenuItem {
                beside.title = "Open Link in Split View"
                beside.identifier = NSUserInterfaceItemIdentifier("SearchOpenLinkInSplitView")
                beside.keyEquivalentModifierMask = []
                beside.isAlternate = false
                beside.target = self
                beside.action = #selector(openLinkBeside(_:))
                menu.insertItem(beside, at: at)
                at += 1
            }
            // Open Link in Private Tab (#902), as the bookmarks bar has it:
            // after the items above, in a tab that keeps nothing. Not on a
            // private page, where Open Link in New Tab is private already.
            if configuration.websiteDataStore.isPersistent, let shy = item.copy() as? NSMenuItem {
                shy.title = "Open Link in Private Tab"
                shy.identifier = NSUserInterfaceItemIdentifier("SearchOpenLinkInPrivateTab")
                shy.keyEquivalentModifierMask = []
                shy.isAlternate = false
                shy.target = self
                shy.action = #selector(openLinkPrivate(_:))
                menu.insertItem(shy, at: at)
                at += 1
            }
            if let link,
               Date().timeIntervalSince(link.at) < 1,
               let browsers = OtherBrowsers(
                   link.url,
                   from: PopupGestureRelay.tab(for: self),
                   enabled: Shared.prefs.offersOtherBrowsers
               ) {
                menu.insertItem(browsers.linkItem, at: at)
            }
            openLink = (item.target, item.action)
            item.title = "Open Link in New Tab"
            item.keyEquivalentModifierMask = []
            item.target = self
            item.action = #selector(openLinkBehind(_:))
        }
        // Copy Clean Link (#594): under WebKit's Copy Link, the same link
        // without its tracking parameters. On the page itself, under Reload,
        // only when the page's own address has some, as Safari does.
        if let index = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierCopyLink" }) {
            let item = menu.items[index]
            if let clean = item.copy() as? NSMenuItem {
                copyLink = (item.target, item.action)
                clean.title = "Copy Clean Link"
                clean.identifier = NSUserInterfaceItemIdentifier("SearchCopyCleanLink")
                clean.target = self
                clean.action = #selector(copyCleanLink(_:))
                menu.insertItem(clean, at: index + 1)
            }
        } else if let url,
                  CleanLink.clean(url) != url,
                  let index = menu.items
                      .firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierReload" }) {
            let clean = NSMenuItem(title: "Copy Clean Link", action: #selector(copyCleanPage(_:)), keyEquivalent: "")
            clean.identifier = NSUserInterfaceItemIdentifier("SearchCopyCleanLink")
            clean.target = self
            clean.representedObject = url
            menu.insertItem(clean, at: index + 1)
        }
        // Bookmark This Page (Settings › Bookmarks from the right-click
        // menu): on the page itself, where Reload is, after Copy Clean Link
        // if that is there. Not over a link or a picture, whose menus are
        // theirs; a private page can be bookmarked from the Bookmarks menu
        // too, so it is here as well.
        if Shared.prefs.bookmarksFromMenu,
           onBookmark != nil,
           let reload = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierReload" }) {
            var at = reload + 1
            if at < menu.items.count, menu.items[at].identifier?.rawValue == "SearchCopyCleanLink" {
                at += 1
            }
            let item = NSMenuItem(
                title: bookmarked?() == true ? "Edit Bookmark\u{2026}" : "Bookmark This Page",
                action: #selector(bookmarkPage(_:)),
                keyEquivalent: ""
            )
            item.identifier = NSUserInterfaceItemIdentifier("SearchBookmarkPage")
            item.target = self
            menu.insertItem(item, at: at)
        }
        // Disable Picture in Picture on This Site (Grounded): on the page
        // itself, under the items above, or last on a video, whose menu has
        // no Reload. Not over a link or a picture, whose menus are theirs.
        if let title = groundTitle?() {
            let names = menu.items.map { $0.identifier?.rawValue ?? "" }
            let item = NSMenuItem(title: title, action: #selector(groundSite(_:)), keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier("SearchGroundSite")
            item.target = self
            if let last = names.lastIndex(where: {
                ["WKMenuItemIdentifierReload", "SearchCopyCleanLink", "SearchBookmarkPage"].contains($0)
            }), names.contains("WKMenuItemIdentifierReload") {
                menu.insertItem(item, at: last + 1)
            } else if names.contains("WKMenuItemIdentifierShowHideMediaControls") || names
                .contains("WKMenuItemIdentifierCopyMediaLink") {
                menu.addItem(.separator())
                menu.addItem(item)
            }
        }
        // Go to example.com (GoToSelection.swift): above Search with, or
        // after Copy Link on a link (#2532), when
        // the words selected where the right-click was are an address, or
        // have one in them. Told by the page just before this menu.
        if Shared.prefs.goToSelection,
           onGoTo != nil,
           let kept = selected,
           Date().timeIntervalSince(kept.at) < SelectedAddress.fresh,
           let target = SelectedAddress.url(in: kept.text),
           let at = SelectedAddress.place(in: menu.items.map { $0.identifier?.rawValue ?? "" }) {
            let item = NSMenuItem(
                title: SelectedAddress.title(for: target),
                action: #selector(goToSelection(_:)),
                keyEquivalent: ""
            )
            item.identifier = NSUserInterfaceItemIdentifier("SearchGoToSelection")
            item.target = self
            item.representedObject = target
            menu.insertItem(item, at: at)
        }
        selected = nil
        // The bench's linkmenu: the item it names is chosen as the menu
        // comes up, the way a hand would choose it, and the menu goes.
        if Store.testing, let title = PageView.picking {
            PageView.picking = nil
            PageView.lastMenu = menu.items.filter { !$0.isSeparatorItem }.map { item in
                item.submenu
                    .map { sub in
                        item.title + " › " + sub.items.filter { !$0.isSeparatorItem }.map(\.title)
                            .joined(separator: " | ")
                    } ?? item.title
            }
            RunLoop.main.perform(inModes: [.eventTracking, .default]) {
                if let index = menu.items
                    .firstIndex(where: { $0.title == title }) {
                    menu.performActionForItem(at: index)
                }
                menu.cancelTracking()
            }
        }
        // Translate Page, off unless switched on in Settings (Translate.swift).
        if let item = translateItem() {
            menu.addItem(.separator())
            menu.addItem(item)
        }
        if let item = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierSearchWeb" }),
           let name = searchName?() {
            webSearch = (item.target, item.action)
            selection = nil
            evaluateJavaScript(PageView.selected, in: nil, in: .defaultClient) { [weak self] result in
                self?.selection = (try? result.get()) as? String ?? ""
            }
            item.title = "Search with \(name)"
            item.target = self
            item.action = #selector(searchSelection(_:))
        }
        // Inspect Element is WebKit's own, from this menu rather than the
        // View menu. Handed on, and then the coat, if one was asked for.
        if let item = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierInspectElement" }) {
            inspectItem = (item.target, item.action)
            inspectPoint = convert(event.locationInWindow, from: nil)
            item.target = self
            item.action = #selector(inspectFromPage(_:))
        }
    }

    /// Translate Page to <your language>, or Show Original once it is:
    /// nothing while the switch is off.
    func translateItem() -> NSMenuItem? {
        guard PageTranslator.enabled, let on = translating?() else {
            return nil
        }
        let language = PageTranslator.name(PageTranslator.code(PageTranslator.preferredTarget))
        let item = NSMenuItem(
            title: on ? "Show Original" : "Translate Page to \(language)",
            action: #selector(translatePage(_:)),
            keyEquivalent: ""
        )
        item.target = self
        return item
    }

    @objc private func translatePage(_ item: NSMenuItem) {
        onTranslate?()
    }
    /// Whether the page is translated, and Translate Page / Show Original.
    var translating: (() -> Bool)?
    var onTranslate: (() -> Void)?

    /// The item the bench's linkmenu will choose in the next menu.
    static var picking: String?
    /// The titles of the last menu the bench's linkmenu opened.
    static var lastMenu: [String] = []
    var searchName: (() -> String?)?
    var onSearch: ((String) -> Void)?
    private var selection: String?
    /// Go to a selected address: the selection the page told of as the
    /// right-click came (SelectionRelay), and when.
    var onGoTo: ((URL) -> Void)?
    private var selected: (text: String, at: Date)?
    func keepSelection(_ text: String) {
        selected = (text, Date())
    }
    @objc private func goToSelection(_ item: NSMenuItem) {
        if let url = item.representedObject as? URL {
            onGoTo?(url)
        }
    }
    /// Bookmark This Page, or Edit Bookmark… once it is kept: with
    /// Settings › Bookmarks from the right-click menu on.
    var bookmarked: (() -> Bool)?
    var onBookmark: (() -> Void)?
    @objc private func bookmarkPage(_ item: NSMenuItem) {
        onBookmark?()
    }
    /// Disable or Enable Picture in Picture on This Site (Browser.groundTitle).
    var groundTitle: (() -> String?)?
    var onGround: (() -> Void)?
    @objc private func groundSite(_ item: NSMenuItem) {
        onGround?()
    }

    /// The words selected where the right-click was, read when the menu
    /// opens. The selection of a text field is its own, not the page's, so a
    /// field with the caret in it is asked first; a frame with the caret in it
    /// is looked into when it is of the same site. One of another site can't
    /// be, and gives nothing, so WebKit's own action takes the click, as it
    /// always did. A password field gives nothing either.
    static let selected = """
    (function read(doc) {
      var el = doc.activeElement;
      if (el && /^(IFRAME|FRAME)$/.test(el.tagName)) {
        try { return el.contentDocument ? read(el.contentDocument) : ''; } catch (e) { return ''; }
      }
      if (el && (el.tagName === 'TEXTAREA' || (el.tagName === 'INPUT' && el.type !== 'password'))) {
        try {
          var from = el.selectionStart, to = el.selectionEnd;
          if (typeof from === 'number' && typeof to === 'number' && to > from) return el.value.slice(from, to);
        } catch (e) {}
      }
      if (el && el.tagName === 'INPUT' && el.type === 'password') return '';
      var s = doc.getSelection();
      return s ? s.toString() : '';
    })(document)
    """
    private var webSearch: (target: AnyObject?, action: Selector?) = (nil, nil)

    /// WebKit's Inspect Element, handed on so the inspector's coat follows.
    private var inspectItem: (target: AnyObject?, action: Selector?) = (nil, nil)
    /// Where the menu was opened, for a developer tools package that
    /// inspects (DevToolsPackages.inspect).
    private var inspectPoint: NSPoint?

    @objc private func inspectFromPage(_ item: NSMenuItem) {
        if let point = inspectPoint,
           let browser,
           DevToolsPackages.inspect(at: point, in: self, browser: browser) {
            return
        }
        let target = inspectItem.target, action = inspectItem.action
        DevToolsPackages.yieldInspector(self) { [weak self] in
            guard let self, let action else {
                return
            }
            NSApp.sendAction(action, to: target, from: item)
            self.browser?.dressInspector(of: self)
        }
    }

    /// WebKit's Open Link in New Window, handed on once the tab it makes is
    /// marked to stay behind. WebKit asks for that tab a moment later, from
    /// the page's process (Browser's createWebViewWith), so the mark lasts a
    /// second and is used up by the first tab asked for.
    private var openLink: (target: AnyObject?, action: Selector?) = (nil, nil)
    /// The link under this right-click only, told by PopupGestureRelay.
    var menuLink: (url: URL, at: Date)?
    private var behindSince: Date?

    @objc private func openLinkBehind(_ item: NSMenuItem) {
        guard let action = openLink.action else {
            return
        }
        behindSince = Date()
        NSApp.sendAction(action, to: openLink.target, from: item)
    }

    /// Whether the tab being made now is the menu's, to stay behind.
    func takeBehind() -> Bool {
        defer { behindSince = nil }
        return behindSince.map { Date().timeIntervalSince($0) < 1 } ?? false
    }

    /// WebKit's Copy Link, for Copy Clean Link to clean what it copies.
    private var copyLink: (target: AnyObject?, action: Selector?) = (nil, nil)

    @objc private func copyCleanLink(_ item: NSMenuItem) {
        guard let action = copyLink.action else {
            return
        }
        let count = NSPasteboard.general.changeCount
        NSApp.sendAction(action, to: copyLink.target, from: item)
        CleanLink.rewrite(since: count)
    }

    @objc private func copyCleanPage(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else {
            return
        }
        CleanLink.copy(url)
    }

    /// The picture under the right-click, told as WebKit's menu over it
    /// comes up (see ImageRelay): its address, or nil for none this app can
    /// act on, whether the menu stays WebKit's, and when.
    private(set) var picture: (url: URL?, keep: Bool, at: Date)?

    func keepPicture(_ url: URL?, keep: Bool) {
        picture = url == nil && !keep ? nil : (url, keep, Date())
    }

    /// The picture menu's items for a picture (Browser.pictureItems).
    var pictureItems: ((URL) -> [NSMenuItem])?
    /// Copy Image (true) or Download Image (false), this app's own.
    var onImage: ((URL, Bool) -> Void)?

    @objc private func copyImage(_ item: NSMenuItem) {
        if let url = item.representedObject as? URL {
            onImage?(url, true)
        }
    }

    @objc private func downloadImage(_ item: NSMenuItem) {
        if let url = item.representedObject as? URL {
            onImage?(url, false)
        }
    }

    /// Open Link in Split View: the same action, the tab it makes marked to
    /// go beside this page, for a second, as the one behind is.
    private var besideSince: Date?

    @objc private func openLinkBeside(_ item: NSMenuItem) {
        guard let action = openLink.action else {
            return
        }
        besideSince = Date()
        NSApp.sendAction(action, to: openLink.target, from: item)
    }

    /// Whether the tab being made now is the menu's, to go beside this page.
    func takeBeside() -> Bool {
        defer { besideSince = nil }
        return besideSince.map { Date().timeIntervalSince($0) < 1 } ?? false
    }

    /// Open Link in Private Tab: the same action, the tab it would make
    /// marked, for a second, to be a private one instead (Browser's
    /// createWebViewWith opens it with nothing of this page's).
    private var privateSince: Date?

    @objc private func openLinkPrivate(_ item: NSMenuItem) {
        guard let action = openLink.action else {
            return
        }
        privateSince = Date()
        NSApp.sendAction(action, to: openLink.target, from: item)
    }

    /// Whether the tab being made now is the menu's, to be private.
    func takePrivate() -> Bool {
        defer { privateSince = nil }
        return privateSince.map { Date().timeIntervalSince($0) < 1 } ?? false
    }

    @objc private func searchSelection(_ item: NSMenuItem) {
        defer { selection = nil }
        guard let selection, !selection.isEmpty else {
            if let action = webSearch.action {
                NSApp.sendAction(action, to: webSearch.target, from: item)
            }
            return
        }
        let words = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            onSearch?(words)
        }
    }

    /// Told where a sideways swipe has got to, and nil when there is none.
    var onPull: ((Pull?) -> Void)?
    /// ⌘ held during a sideways swipe: opens the previous/next (or picked)
    /// history URL in a new tab instead of navigating this page (#1924).
    var onOpenStep: ((URL, Bool) -> Void)?
    /// What a swipe back means with nothing to go back to, where it means
    /// anything: a small window's first page was, a step back, no window at
    /// all (see Little.swift). Nil everywhere else, where back there does
    /// nothing. Only the swipe: it shows the disc and can be drawn back
    /// before letting go, and a mouse's back button can't, so a stray press
    /// would lose the page with no way to reopen it.
    var leave: (() -> Void)?
    /// Told the moment the page is reached for — a click, a scroll — so the
    /// picture of a tab waking up never stands between you and the page.
    var onTouch: (() -> Void)?
    /// Zooms its tab's page by a factor: ⌘ and a mouse wheel's notch, with
    /// Settings asking (WheelZoom).
    var onWheelZoom: ((CGFloat) -> Void)?
    /// Called after the stage has had a turn to size a newly attached view.
    var onAttached: (() -> Void)?
    /// The page's first frame is on screen (see showFirstFrame).
    var onFirstFrame: (() -> Void)?
    /// Told when the keys come to this page, however they got here — a
    /// click, or Tab walked past the other page's last field. With two
    /// pages up it makes this one the focused page (Browser.prepare), which
    /// is safe only because a page can't ask for the keys itself: Search
    /// doesn't implement WebKit's focus request, so element.focus() and
    /// window.focus() never make this view first responder. If that is ever
    /// added, it must not do so for the page that isn't focused.
    var onKeys: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        // WebKit asks for the keys itself as a page it loads arrives
        // (WebPageProxy::makeFirstResponder), and AppKit has already taken
        // them from whoever had them when it asks here. With the address
        // field up over the page, raised by ⌘T or ⌘L while the page was
        // still on its way, what was typed next went into the page's search
        // box instead (idea 495). The page says no and the field has them
        // back, where they were; a click on the page still takes them.
        if !Self.clicked, let browser, browser.fieldShowing, let window, AddressField.keepsKeys(
            for: browser,
            in: window
        ) {
            return false
        }
        let took = super.becomeFirstResponder()
        if took {
            onKeys?()
        }
        return took
    }

    override func resignFirstResponder() -> Bool {
        // The page keeps its selection when the keys go elsewhere in the
        // window, as a page in a window that isn't in front keeps it in
        // Safari (idea 1176). WebKit's default clears it, and when the keys
        // come back it puts the caret at the very start of the box being
        // written in: a Google Doc beside another page jumped up, or to its
        // top, when clicked again after copying from the other one, and a
        // caret left for the address field came back at the start. WebKit
        // forgets the setting on a new page, so it is said each time.
        if let keep = Self.keepSelection, let page = Self.pageRef(of: self) {
            keep(page, true)
        }
        return super.resignFirstResponder()
    }

    private typealias PageRef = @convention(c) (AnyObject, Selector) -> UnsafeRawPointer?

    /// WKPageSetMaintainsInactiveSelection, WebKit's C call for it; nil if
    /// it's gone, and pages clear their selection as before.
    private static let keepSelection: (@convention(c) (UnsafeRawPointer, Bool) -> Void)? = {
        let webkit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW)
        return dlsym(webkit, "WKPageSetMaintainsInactiveSelection").map {
            unsafeBitCast(
                $0,
                to: (@convention(c) (UnsafeRawPointer, Bool) -> Void).self
            )
        }
    }()

    static func pageRef(of web: WKWebView) -> UnsafeRawPointer? {
        let selector = NSSelectorFromString("_pageRefForTransitionToWKWebView")
        guard web.responds(to: selector),
              let method = class_getMethodImplementation(type(of: web), selector) else {
            return nil
        }
        return unsafeBitCast(method, to: PageRef.self)(web, selector)
    }

    var usesInWindowFullScreen = false
    var leavesInWindowFullScreenOnEntry = false

    /// The keys handed to a page as a click on it would leave them: the
    /// bench's `key`, in a probe that has no mouse.
    static var handedAsClick = false

    /// The event in hand is a press of the mouse: the keys go where it was.
    private static var clicked: Bool {
        if handedAsClick {
            return true
        }
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return true
        default:
            return false
        }
    }

    override func mouseDown(with event: NSEvent) {
        stopSmartZoom()
        // A press that reaches the page under a peek is a press beside the
        // panel, which puts the peek away (see Peek.swift); under the column
        // it is nobody's.
        if underCover(event, press: true) {
            if let browser, browser.peekInFront {
                browser.dismissPeek()
            }
            return
        }
        onTouch?()
        super.mouseDown(with: event)
    }

    // MARK: - a paused video filling the screen

    /// A video filling the screen and paused gets VisionKit's view laid over
    /// the whole page, a moment later: WebKit has looked into the frame on
    /// screen for text and a subject to lift (VKCImageAnalysisOverlayView).
    /// It has click recognizers of its own, and the one for a single click
    /// took every click, text under it or not: AppKit held the press back
    /// while it decided, the recognizer said yes, and the press never reached
    /// the page. The click that paused a YouTube video was the last the page
    /// heard: neither the video nor its play button played it again, only
    /// the space bar did. Hidden, it is out of the way of the clicks, and
    /// WebKit takes it away itself once the video plays. WebKit's switch
    /// for it (TextRecognitionInVideosEnabled) can't be turned off instead:
    /// the page's process asks all the same, and WebKit ends a process that
    /// asks for what is switched off, so the video's page crashed.
    private weak var hiddenAnalysis: NSView?

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        guard NSStringFromClass(type(of: subview)).hasPrefix("VKCImageAnalysisOverlayView") else {
            return
        }
        if fullscreenState != .notInFullscreen {
            subview.isHidden = true
            hiddenAnalysis = subview
        } else if subview === hiddenAnalysis {
            // The same view, back over a picture in the page: as WebKit has it.
            subview.isHidden = false
            hiddenAnalysis = nil
        }
    }

    // MARK: - under the column or a peek

    /// The pointer is over the page, but under something of the window's
    /// lying on it: the column out over the page while it is folded, or a
    /// peek and the dimming round it (Browser.covers). The window gives a
    /// click there to what is on top, but the page's own tracking area hears
    /// every move under it all the same — AppKit tracks by rectangle, not by
    /// what is in front — so WebKit went on lighting up links, opening menus
    /// that open on hover, showing their tooltips and turning the pointer
    /// into a hand or a caret over the column and the dimmed page (idea 418).
    /// Under cover the page is told once that the pointer has gone, and
    /// hears nothing more of it until it is back.
    private(set) var covered = false

    /// The browser of the window the page is in.
    private var browser: Browser? {
        guard let window else {
            return nil
        }
        return Browsers.all.first { $0.window === window }
    }

    /// Whether the event is under cover, and if so, the page told so. A
    /// `press` is under cover only where something lies on the page: the
    /// column's edge while it is away, and the column sliding back in,
    /// hold back the pointer's moves alone (Browser.covers).
    private func underCover(_ event: NSEvent, press: Bool = false) -> Bool {
        guard let window,
              event.window == nil || event.window === window,
              let cover = browser?.cover(self, at: event.locationInWindow, press: press)
        else {
            covered = false
            return false
        }
        guard !covered else {
            return true
        }
        covered = true
        // Under the column the page keeps the pointer where it last heard
        // it, as Arc's does (Browser.Cover.column, idea 1703).
        guard PageView.toldGone(by: cover) else {
            NSCursor.arrow.set()
            return true
        }
        // WebKit reads a pointer leaving as one more move, where it left:
        // told it left from far outside the page, nothing in the page is
        // under it any more, and the pointer goes back to an arrow.
        if let gone = NSEvent.enterExitEvent(
            with: .mouseExited,
            location: NSPoint(x: -10_000, y: -10_000),
            modifierFlags: [],
            timestamp: event.timestamp,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            trackingNumber: 0,
            userData: nil
        ) {
            super.mouseExited(with: gone)
        }
        NSCursor.arrow.set()
        return true
    }

    /// Whether the page is told the pointer has gone as `cover` comes over
    /// it: under a peek, a field or a panel, so nothing stays lit up; not
    /// under the column, so a hover menu the pointer was on as it went for
    /// the edge (Gmail's rail) opens under it, as in Arc (idea 1703).
    static func toldGone(by cover: Browser.Cover) -> Bool {
        cover == .over
    }

    /// Whether a move, an entry or a cursor update for the page is to go
    /// through: not under cover (see PointerGate).
    func hears(_ event: NSEvent) -> Bool {
        !underCover(event)
    }

    /// WebKit's tracking areas aren't the view's: their owner is an object of
    /// WebKit's own (WKMouseTrackingObserver) that hands each move straight
    /// to the page, past this view's mouseMoved. Each goes behind a gate of
    /// ours with the same rectangle and options, which asks the page first.
    private var gates: [PointerGate] = []

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        gateTrackingAreas()
    }

    /// `load` now, or in its turn while the page is out of sight (LoadTurns).
    func inTurn(_ load: @escaping LoadTurns.Load) {
        LoadTurns.shared.start(self, load)
    }

    /// WebKit draws the page in a view of its own, sized with this one, and
    /// AppKit rounds a view it sizes to the screen's pixels as it is seen at
    /// that moment. A peek is sized as it grows in, seen at 98%, so that view
    /// stayed a fraction of a pixel off once the peek was full size, and the
    /// page's text was soft until the window next changed size. Sized while
    /// seen scaled, a view meant to fill this one, off by no more than that
    /// rounding, is given this one's bounds, as at full size. Seen at its
    /// own size, AppKit's rounding is kept: it puts a side of a split half a
    /// point wide on whole pixels.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let window,
           window !== PageRoom.shared.window,
           !seenScaled,
           newSize.width >= 320,
           newSize.height >= 240 {
            PageView.lastSize = newSize
        }
        for view in subviews where view.autoresizingMask.contains([.width, .height]) && view.frame != bounds {
            let off = [
                view.frame.minX - bounds.minX,
                view.frame.minY - bounds.minY,
                view.frame.maxX - bounds.maxX,
                view.frame.maxY - bounds.maxY,
            ]
            if off.allSatisfy({ abs($0) < 1.5 }), seenScaled {
                view.frame = bounds
            }
        }
    }

    /// The size the last page seen in a window was given, which a tab's new
    /// page starts at (Tab.build, #2488) until its stage sizes it.
    static var lastSize = NSSize(width: 1200, height: 800)

    /// Seen at another size than its own, as in a peek growing into place.
    private var seenScaled: Bool {
        let seen = convert(bounds, to: nil).size
        return abs(seen.width - bounds.width) > 0.01 || abs(seen.height - bounds.height) > 0.01
    }

    override func viewDidMoveToWindow() {
        stopSmartZoom()
        super.viewDidMoveToWindow()
        gateTrackingAreas()
        // In the room off every screen (PageRoom), an agent's or a script's
        // page counts as seen: WebKit took that window for covered, so the
        // page said `hidden`, stopped its animation frames and left a UI
        // that fades in invisible to read and outline (#1910). Out of it,
        // as any page again.
        let roomed = window != nil && window === PageRoom.shared.window
        if roomed != inRoom {
            inRoom = roomed
            PageRoom.seen(self, always: roomed)
        }
        // In sight now: a load waiting its turn starts (LoadTurns), and so
        // does a try at a site that couldn't be found (DNSRetry).
        if LoadTurns.inSight(self) {
            LoadTurns.shared.shown(self)
            DNSRetry.shown(self)
        }
        guard window != nil, onWindow != nil || onAttached != nil else {
            return
        }
        // Not in this very step: the stage puts the view in its window and
        // only then gives it its size, and a page asked to load before that
        // starts out laid out at no size.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else {
                return
            }
            self.arrived()
            self.onAttached?()
        }
    }

    /// What is to be done once the view is in a window, and which wait that
    /// is: a timer left over from an earlier wait is no bound for this one.
    private var onWindow: (() -> Void)?
    private var waits: UInt64 = 0

    /// `then`, once this view is in a window, or after `limit` seconds with
    /// none — a view nobody is going to show still has to load.
    func whenInWindow(within limit: TimeInterval, _ then: @escaping () -> Void) {
        waits &+= 1
        let wait = waits
        onWindow = then
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in
            guard let self, self.waits == wait else {
                return
            }
            self.arrived()
        }
    }

    private func arrived() {
        guard let then = onWindow else {
            return
        }
        onWindow = nil
        then()
    }

    func gateTrackingAreas() {
        for area in trackingAreas {
            guard let owner = area.owner, owner !== self, !(owner is PointerGate) else {
                continue
            }
            let gate = PointerGate(page: self, target: owner as AnyObject)
            removeTrackingArea(area)
            // One WebKit has made again replaces our gate for the old one.
            for old in trackingAreas
                where old.options == area.options && (old.owner as? PointerGate)?.target === owner {
                removeTrackingArea(old)
            }
            addTrackingArea(NSTrackingArea(
                rect: area.rect,
                options: area.options,
                owner: gate,
                userInfo: area.userInfo
            ))
            gates.append(gate)
        }
        // Gates whose area WebKit has since taken away go too.
        let live = Set(trackingAreas.compactMap { $0.owner as? PointerGate }.map(ObjectIdentifier.init))
        gates.removeAll { !live.contains(ObjectIdentifier($0)) }
    }

    override func mouseMoved(with event: NSEvent) {
        if underCover(event) {
            return
        }
        super.mouseMoved(with: event)
    }

    override func mouseEntered(with event: NSEvent) {
        if underCover(event) {
            return
        }
        super.mouseEntered(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if underCover(event, press: true) {
            return
        }
        super.rightMouseDown(with: event)
    }

    /// The side buttons a mouse has for back and forward — button 3 and 4.
    /// No standard hands out that numbering; it's the X11 button order
    /// (0 left, 1 right, 2 middle, 3 back, 4 forward) that most mouse
    /// drivers settled on regardless, so it's what a mouse's own firmware
    /// is tuned to send.
    override func otherMouseDown(with event: NSEvent) {
        if underCover(event, press: true) {
            return
        }
        switch event.buttonNumber {
        case 3 where canGoBack:
            goBack()
        case 4 where canGoForward:
            goForward()
        default:
            super.otherMouseDown(with: event)
        }
    }

    /// Logi Options+ sends its Back/Forward buttons as a swipe, not buttons
    /// 3 and 4 — deltaX 1 for back, -1 for forward, as Safari reads it.
    override func swipe(with event: NSEvent) {
        if event.deltaX > 0, canGoBack {
            goBack()
        } else if event.deltaX < 0, canGoForward {
            goForward()
        } else {
            super.swipe(with: event)
        }
    }

    // MARK: - keys the page didn't use

    /// nil after a navigation that could restore an older document with its own enabled keys.
    fileprivate var navigationMode: ModernKeys.Mode? = .off {
        didSet { navigationRevision &+= 1 }
    }
    private(set) var navigationRevision = 0

    /// The keys lately handed to the page. WebKit sends a key the page didn't
    /// use back up the responder chain — the same event, a second time —
    /// where nothing takes it and macOS plays its "can't do that" sound.
    /// Editors that put the text in themselves (X's reply box, anything built
    /// on Draft.js) leave WebKit thinking their keys unused, and so does a
    /// game that moves on the arrows without saying so (#402). Safari keeps
    /// those quiet, and so does this view.
    ///
    /// Several, not the last one: WebKit answers a moment later, and keys
    /// pressed quickly — or held, repeating — arrive before the answer for
    /// the one before. Remembering only the last, every earlier key beeped.
    private var handed: [NSEvent] = []
    /// How many came back unused and were kept quiet, for the bench.
    static var quieted = 0

    override func keyDown(with event: NSEvent) {
        if let index = handed.firstIndex(where: { PageView.same($0, event) }) {
            handed.remove(at: index)
            PageView.quieted += 1
            return
        }
        handed.append(event)
        // A key the page did use never comes back: only the latest few are
        // kept, and none older than a couple of seconds.
        let now = event.timestamp
        handed.removeAll { now - $0.timestamp > 2 }
        if handed.count > 32 {
            handed.removeFirst(handed.count - 32)
        }
        let mode: ModernKeys.Mode = Shared.prefs.singleKeyNavigation
            ? ModernKeys.browser(for: self).map(ModernKeys.Mode.init) ?? .off : .off
        if mode != navigationMode {
            navigationMode = mode
            callInSearch(
                "globalThis.__searchModernKeys = {keys: new Set(keys), revision}",
                arguments: ["keys": mode.keys, "revision": navigationRevision]
            )
        }
        super.keyDown(with: event)
    }

    /// The same key press: the event WebKit sends back is the one it was
    /// given, and no two presses share a timestamp.
    static func same(_ one: NSEvent, _ other: NSEvent) -> Bool {
        one === other || (one.timestamp == other.timestamp && one.keyCode == other.keyCode && one.type == other.type)
    }

    // MARK: - the first frame

    /// A web view that has never drawn is opaque white. In a dark window that
    /// is a flash of it between a link that opens a tab and the page arriving,
    /// so a fresh view starts unseen, over the window's own ground, and comes
    /// in once WebKit says there is something on it worth seeing.
    var unpainted: Bool {
        firstFrame != .shown
    }

    private enum FirstFrame { case shown, held, looking, presenting }
    private var firstFrame = FirstFrame.shown

    /// WebKit says when the first frame is only through names outside the
    /// public framework, so it is asked whether it answers to them first. One
    /// that doesn't gets a view shown straight away, as before.
    func holdForFirstFrame() {
        let observe = NSSelectorFromString("_setObservedRenderingProgressEvents:")
        guard responds(to: observe) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(method(for: observe), to: Setter.self)(self, observe, PageView.firstFrame)
        firstFrame = .held
        alphaValue = 0
    }

    /// The first frame, shown once `look` has had it: dark pages (Dusk.swift)
    /// look at a page on a site not measured yet before it comes in, so a
    /// light one comes in already dark rather than white and then turned.
    /// Never more than a moment: a page isn't kept from you for a measure.
    /// A view not held still has `look` run, for what it does besides.
    func showFirstFrame(after look: (@escaping () -> Void) -> Void) {
        guard firstFrame == .held else {
            return look {}
        }
        firstFrame = .looking
        var done = false
        let show = { [weak self] in
            guard !done, let self, self.firstFrame == .looking else {
                return
            }
            done = true
            self.present()
        }
        look(show)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: show)
    }

    /// In, quickly: the page is there, and the fade only covers the frame
    /// between WebKit laying it out and putting it on screen.
    ///
    /// It waits until that frame has reached the window. WebKit reports it a
    /// few frames earlier, and fading in then showed the view's blank white.
    /// A view still being looked at (above) waits for that instead.
    func showFirstFrame() {
        guard firstFrame == .held else {
            return
        }
        present()
    }

    private func present() {
        firstFrame = .presenting
        afterNextPresentation { [weak self] in
            guard let self else {
                return
            }
            self.firstFrame = .shown
            self.onFirstFrame?()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.seconds(PageView.fadeIn)
                self.animator().alphaValue = 1
            }
        }
    }

    /// A web process that dies before it presents never answers, so the
    /// page comes in after a second regardless, rather than staying unseen.
    private func afterNextPresentation(_ then: @escaping () -> Void) {
        let presented = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        guard responds(to: presented) else {
            return then()
        }
        var done = false
        let once = {
            if !done {
                done = true
                then()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { once() }
        typealias After = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
        unsafeBitCast(method(for: presented), to: After.self)(self, presented) { DispatchQueue.main.async { once() } }
    }

    /// How long the page takes to fade in, and so how long a picture over it
    /// waits before it goes (see Tab.build).
    static let fadeIn: TimeInterval = 0.12

    /// _WKRenderingProgressEventFirstVisuallyNonEmptyLayout — the moment
    /// Safari takes down the picture it shows while a page comes back.
    static let firstFrame: UInt = 1 << 1

    // MARK: - two fingers sideways

    private enum Axis { case across, down }

    private var sideways: CGFloat = 0
    private var gatheredX: CGFloat = 0
    private var gatheredY: CGFloat = 0
    private var axis: Axis?
    /// Which way the gesture set off, decided once and kept. Turning round
    /// mid-swipe pulls the disc back; it never becomes the other disc.
    private var back = true
    /// The page's word on whether this swipe is its own. Nil until it says.
    private var free: Bool?
    /// Whether the page itself replied during this gesture, rather than free
    /// coming only from the 0.18 s fallback in tell().
    private var answered = false
    /// Pointer position of this gesture in CSS viewport points, for heard().
    private var swipePoint: CGPoint?
    private var asked: Date?
    /// Already went somewhere, or was refused: nothing more this gesture.
    private var spent = false
    /// The page said this gesture is its own, at any point — even after the
    /// fingers lifted, which is when a busy page's word can arrive.
    private var refused = false
    /// When the page last said a sideways scroll was its own. A gesture
    /// begun within a moment of that is the same scrolling going on (the
    /// page repeats itself at most ten times a second, see Swipe.watch).
    private var lastTaken: Date?
    /// When the page last scrolled up or down under the fingers or in the
    /// glide after them. A gesture begun within a moment of that is the same
    /// scrolling going on: a fast flick down that drifts sideways at its
    /// start went back a page (#1389). Safari reads it as scrolling too.
    private var scrolledDown: Date?
    /// This gesture began while the page was still scrolling (scrolledDown):
    /// only a plainly sideways one is a swipe, and never a mere flick.
    private var afterScroll = false
    /// The furthest the fingers have been this gesture. Letting go counts
    /// only near it: drawn back `giveBack` from there, the swipe is off, so
    /// taking it back is a shorter move than making it (#1389).
    private var peak: CGFloat = 0
    private var armedNow = false
    /// The page was told to listen to the wheel for this gesture (armSwipe).
    private var listening = false
    private var showing = false
    private var going = false
    /// ⌘ held during an active two-finger swipe: releasing opens the destination
    /// page in a new tab instead of replacing this one (#1924).
    private var swipeNewTab = false
    /// This gesture went back or forward. The glide that follows the fingers
    /// lifting arrives after the page has gone, and WebKit hands it to the
    /// page coming back: it pulled that page sideways past its edge, where it
    /// stayed, and scrolled it away from where it was being put back (a
    /// GitHub list came back 181 points to the side and 961 short of where it
    /// was left). So the glide goes to no page at all.
    private var went = false
    // Until commit, WebKit's current item is still the page on screen.
    // goBack() would skip it, and on the first page there is no back item.
    var startsNewPage = false
    var pendingPage: WKNavigation?
    private var canStopForBack: Bool {
        pendingPage != nil && isLoading && backForwardList.currentItem != nil
    }
    private var canSwipeBack: Bool {
        canGoBack || leave != nil || canStopForBack
    }

    private var pulls = 0
    /// Armed and held there: in a moment the disc becomes the list of pages
    /// that way, and moving the fingers up or down picks one (as in Dia).
    private var holding: DispatchWorkItem?
    private var stops: [Stop]?
    private var items: [WKBackForwardListItem] = []
    private var picked = 0
    /// How far the fingers have gone up (or down, below nought) since the
    /// last step through the list.
    private var climbed: CGFloat = 0
    /// Settings › General › Hold a swipe to pick from history. Off unless
    /// asked for; off, a held swipe is a swipe like any other.
    static var holdsHistory = false
    /// Settings › Mouse and key habits › Trackpad taps on back and forward
    /// swipes. On unless turned off; off, a swipe arms, steps back and walks
    /// the list without a tap from the trackpad.
    static var swipeTaps = true
    /// How long armed before the list, and how far up or down a step is.
    private static let hold: TimeInterval = 0.45
    private static let step: CGFloat = 22

    /// How far the fingers travel before letting go means it. It was 110,
    /// and going back took a long reach across the trackpad — "too far",
    /// people said; Safari goes on less.
    private static let arm: CGFloat = 70
    /// A quick flick goes too, short of that, as it does in Safari: at least
    /// this far, within `flickTime` of setting off.
    private static let flick: CGFloat = 30
    private static let flickTime: TimeInterval = 0.25
    /// Drawn back this far from the furthest point, letting go goes nowhere.
    private static let giveBack: CGFloat = 20
    /// How long after the page last scrolled up or down a new gesture still
    /// counts as that scrolling, and how much more sideways than up or down
    /// it then has to set off to be a swipe.
    private static let scrollingOn: TimeInterval = 0.4
    private static let plainlySideways: CGFloat = 3
    /// Less than this and there is nothing to show yet — or nothing left to.
    private static let show: CGFloat = 6

    // MARK: - two fingers together

    // The pinch itself is WebKit's own: during the gesture it scales the
    // rendered layers on the GPU around the fingers and only lays the page
    // out again once they lift. Doing the same from here — a real change of
    // scale on every event — was measured at a few frames a second, and the
    // public `setMagnification(_:centeredAt:)` ignores its point and resets
    // the scroll besides, so the pinch stays with WebKit. What is handled
    // here is the one-shot gesture WebKit does not do well on its own.

    /// Two fingers, tapped twice: the block under them fills the width, the
    /// way Safari's smart zoom does; tapped again, the page is back at its
    /// own size with the same spot still under the fingers. The page picks
    /// the block — it is the only one that knows where a column ends.
    override func smartMagnify(with event: NSEvent) {
        guard allowsMagnification else {
            super.smartMagnify(with: event)
            return
        }
        smartZoom(at: convert(event.locationInWindow, from: nil))
    }

    private var zoomTask: Task<Void, Never>?
    private weak var zoomPicture: CALayer?

    func stopSmartZoom() {
        guard zoomTask != nil else {
            return
        }
        zoomTask?.cancel()
        zoomTask = nil
        zoomPicture?.removeFromSuperlayer()
        zoomPicture = nil
    }

    func smartZoom(at point: CGPoint) {
        stopSmartZoom()
        zoomTask = Task { [weak self] in
            guard let self, !Task.isCancelled else {
                return
            }
            defer {
                if !Task.isCancelled {
                    self.stopSmartZoom()
                }
            }
            await self.zoomBlock(at: point)
        }
    }

    private func zoomBlock(at point: CGPoint) async {
        let size = bounds.size, scale = magnification, zoom = pageZoom
        let js = PageView.smart(x: point.x / zoom, y: point.y / zoom, scale: scale, width: size.width / zoom)
        guard let text = try? await evaluateJavaScript(js, contentWorld: Web.world) as? String,
              let target = try? JSONDecoder().decode(SmartZoom.self, from: Data(text.utf8)),
              !Task.isCancelled else {
            return
        }

        // Change WebKit's scale just once. A picture holds the old view over
        // the jump to the corner and the scroll that follows it.
        let shot = WKSnapshotConfiguration()
        shot.afterScreenUpdates = false
        let before = Motion.reduced ? nil : try? await takeSnapshot(configuration: shot)
        guard !Task.isCancelled,
              allowsMagnification,
              bounds.size == size,
              magnification == scale,
              pageZoom == zoom else {
            return
        }
        if let image = before?.cgImage(forProposedRect: nil, context: nil, hints: nil), let layer {
            let picture = CALayer()
            picture.frame = layer.bounds
            picture.contents = image
            picture.zPosition = 1
            layer.addSublayer(picture)
            zoomPicture = picture
            // Never leave a frozen page over a web process that stops answering.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak picture] in
                picture?.removeFromSuperlayer()
            }
        }

        setMagnification(target.scale, centeredAt: point)
        let scroll = "window.scrollTo({left:\(target.x), top:\(target.y), behavior:'instant'}); [scrollX, scrollY]"
        guard let origin = try? await evaluateJavaScript(scroll, contentWorld: Web.world) as? [Double],
              origin.count == 2,
              !Task.isCancelled,
              let picture = zoomPicture else {
            return
        }

        // Animate a crop of the wider view in either direction. On the way
        // out only the new view includes the margins coming back into sight.
        // Read the actual scroll above: the page can stop short at an edge.
        let inward = target.scale > scale
        let after = inward ? nil : try? await takeSnapshot(configuration: nil)
        guard !Task.isCancelled, picture.superlayer != nil, bounds.size == size else {
            return
        }
        let image = after?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard inward || image != nil else {
            return
        }
        let ratio = min(scale, target.scale) / max(scale, target.scale)
        let unit = (inward ? scale : -target.scale) * zoom
        let crop = CGRect(
            x: (origin[0] - target.ox) * unit / size.width,
            y: (origin[1] - target.oy) * unit / size.height,
            width: ratio,
            height: ratio
        )
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let move = CABasicAnimation(keyPath: "contentsRect")
        move.fromValue = inward ? full : crop
        move.toValue = inward ? crop : full
        move.duration = Motion.light ? 0.16 : 0.24
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image {
            picture.contents = image
        }
        picture.contentsRect = inward ? crop : full
        picture.add(move, forKey: "smartZoom")
        CATransaction.commit()
        try? await Task.sleep(for: .seconds(move.duration))
    }

    private struct SmartZoom: Decodable {
        var ox: CGFloat
        var oy: CGFloat
        var scale: CGFloat
        var x: CGFloat
        var y: CGFloat
    }

    /// Where a smart zoom should land: the scale that fits the block under
    /// the fingers to the width, and the scroll that puts it there with the
    /// tapped spot at the same height. Zoomed in already, it is the way back.
    /// Scroll positions are CSS pixels of the whole page — `window.scrollTo`
    /// moves the magnified view here even on a page whose own overflow is
    /// hidden — and they are read before the scale changes, since the
    /// change itself sends the scroll to the corner.
    static func smart(x: CGFloat, y: CGFloat, scale: CGFloat, width: CGFloat) -> String {
        """
        (function (x, y, s, W) {
          var ox = window.scrollX, oy = window.scrollY;
          var cx = x / s, cy = y / s;
          if (s > 1.05) {
            return JSON.stringify({ ox, oy, scale: 1, x: Math.max(0, ox + cx - x), y: Math.max(0, oy + cy - y) });
          }
          var el = document.elementFromPoint(cx, cy);
          if (!el) return null;
          // The innermost block wide enough to be a column of something — a
          // paragraph's column, a card, a feed — rather than the whole page's
          // layout, which is what walking up to a wide ancestor finds.
          var vw = W / s, best = null, enough = Math.max(240, vw * 0.2);
          for (var e = el; e && e !== document.documentElement; e = e.parentElement) {
            var r = e.getBoundingClientRect();
            if (r.width < 80 || r.height < 16) continue;
            var d = getComputedStyle(e).display;
            if (d === 'inline' || d === 'contents') continue;
            if (!best) best = r;
            if (r.width >= enough) { best = r; break; }
          }
          if (!best) best = el.getBoundingClientRect();
          var pad = 12;
          var target = Math.max(1, Math.min(3, W / (best.width + 2 * pad)));
          if (target < 1.15) target = Math.min(3, s * 2);
          return JSON.stringify({
            ox, oy, scale: target,
            x: Math.max(0, ox + best.left - pad),
            y: Math.max(0, oy + cy - y / target)
          });
        })(\(x), \(y), \(scale), \(width))
        """
    }

    /// A mouse wheel's notches eased over a few frames (WheelGlide.swift).
    private(set) lazy var glider = WheelGlide(self) { [weak self] in self?.glide($0) }

    /// A step of a glided notch, straight to WebKit: it is no swipe.
    func glide(_ event: NSEvent) {
        super.scrollWheel(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        stopSmartZoom()
        onTouch?()
        if let zoom = onWheelZoom, let factor = WheelZoom.factor(event.wheel, on: Shared.prefs.wheelZoom) {
            zoom(factor)
            return
        }
        if WheelGlide.on, stops == nil, glider.take(event) {
            return
        }
        if event.phase == .mayBegin || event.phase == .began {
            went = false
            Swipe.calm(self)
        }
        if went, event.momentumPhase != [] {
            return
        }
        // Up or down, by hand or in the glide after it (see scrolledDown).
        if event.phase == .changed || event.phase == .ended || event.momentumPhase != [] {
            if axis == .down || (event.momentumPhase != [] && abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)) {
                scrolledDown = Date()
            }
        }
        // Arm before handing the event to WebKit so the page's wheel listener
        // is queued ahead of the first sideways-leaning move, never behind it;
        // a gesture that starts up or down still never arms it (armSwipe).
        var preArmed = false
        if event.momentumPhase == [],
           Swipe.followsTheMac,
           canSwipeBack || canGoForward,
           abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
           event.phase == .began || (event.phase == .changed && !spent && axis == nil && !listening) {
            armSwipe(keep: 2)
            preArmed = true
        }
        // The page gets every event first and scrolls as it always did. The
        // swipe is only read, never taken — except while its list is open,
        // when up and down are picking a page, not scrolling this one. The
        // gesture's end still reaches the page, which saw it begin.
        if stops == nil || event.phase == .ended || event.phase == .cancelled {
            super.scrollWheel(with: event)
        }
        // Only a live trackpad gesture — not its glide afterwards, and not a
        // mouse wheel, which has no beginning or end to speak of.
        guard event.momentumPhase == [] else {
            return
        }
        // And only while the Mac says a swipe may go between pages.
        guard Swipe.followsTheMac else {
            return
        }

        switch event.phase {
        case .mayBegin, .began:
            sideways = 0
            gatheredX = 0
            gatheredY = 0
            axis = nil
            free = nil
            answered = false
            swipePoint = nil
            asked = nil
            spent = false
            refused = lastTaken.map { Date().timeIntervalSince($0) < 0.15 } ?? false
            afterScroll = scrolledDown.map { Date().timeIntervalSince($0) < PageView.scrollingOn } ?? false
            peak = 0
            armedNow = false
            listening = preArmed
            showing = false
            swipeNewTab = event.modifierFlags.contains(.command)
            holding?.cancel()
            holding = nil
            stops = nil
            items = []
            // A disc still on its way out belongs to the last gesture. It is
            // already invisible; it is only taken off the stage so the next
            // one arrives fresh rather than fading back in.
            pulls += 1
            if going {
                going = false
                onPull?(nil)
            }
            if event.phase == .began, event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 {
                track(event)
            }
        case .changed:
            if preArmed {
                listening = true
            }
            track(event)
        case .ended:
            listening = false
            swipeNewTab = event.modifierFlags.contains(.command)
            release(modifiers: event.modifierFlags)
        case .cancelled:
            listening = false
            swipeNewTab = false
            spent = true
            settle(nil)
        default:
            break
        }
    }

    private var axisRatio: CGFloat {
        afterScroll ? PageView.plainlySideways : 1.3
    }

    private func track(_ event: NSEvent) {
        guard !spent else {
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        if bounds.contains(local) {
            let zoom = pageZoom > 0 ? pageZoom : 1
            let cssY = isFlipped ? local.y : bounds.height - local.y
            swipePoint = CGPoint(x: local.x / zoom, y: cssY / zoom)
        }
        if axis == nil {
            // The page listens from the first move that leans sideways,
            // before the gesture has said which way it means to go, so a
            // box or a grid that takes the start of a sideways gesture is
            // heard taking it (#1219); never for one that starts up or
            // down, the scrolling it would cost (armSwipe).
            if !listening,
               abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
               canSwipeBack || canGoForward {
                listening = true
                armSwipe(keep: 2)
            }
            // A few points in, the gesture has shown which way it means
            // to go. Only a clearly sideways one is read further.
            gatheredX += abs(event.scrollingDeltaX)
            gatheredY += abs(event.scrollingDeltaY)
            sideways += event.scrollingDeltaX
            guard gatheredX + gatheredY > 6 else {
                return
            }
            axis = gatheredX > gatheredY * axisRatio ? .across : .down
            if axis == .down {
                scrolledDown = Date()
                spent = true
                return
            }
            back = sideways > 0
            // Nowhere to go that way, or the page was scrolling sideways
            // a moment ago: nothing to show, and nothing more to read
            // from this gesture.
            if refused || (back ? !canSwipeBack : !canGoForward) {
                spent = true
                return
            }
            asked = Date()
            if !listening {
                listening = true
                armSwipe(keep: 2)
            }
            tell()
            return
        }
        sideways += event.scrollingDeltaX
        swipeNewTab = event.modifierFlags.contains(.command)
        if stops != nil {
            climb(event)
        } else {
            gatheredX += abs(event.scrollingDeltaX)
            gatheredY += abs(event.scrollingDeltaY)
            // A vertical scroll that wobbled sideways for its first few
            // points — common when scrolling a grid on a trackpad — turns
            // vertical right after. Let it go back to scrolling rather than
            // keeping the early sideways lock.
            if gatheredX <= gatheredY * axisRatio {
                axis = .down
                scrolledDown = Date()
                spent = true
                settle(nil)
                return
            }
        }
        tell()
    }

    /// The page has said whether the swipe would scroll something.
    func answer(free yes: Bool) {
        guard axis != .down else {
            return
        }
        if !yes {
            lastTaken = Date()
            refused = true
        }
        guard !spent else {
            return
        }
        answered = true
        guard yes else {
            free = false
            spent = true
            settle(nil)
            return
        }
        guard free == nil else {
            return
        }
        free = true
        tell()
    }

    /// Back from the first page, where that means leaving.
    private var leaves: Bool {
        back && !canGoBack && leave != nil && !canStopForBack
    }

    /// Not from inside the event: leaving closes the window this view is in,
    /// and the page with it.
    private func leaveSoon() {
        DispatchQueue.main.async { [weak self] in self?.leave?() }
    }

    /// Only the distance in the direction it set off in. Past the origin the
    /// other way is just nought.
    private var travel: CGFloat {
        max(0, back ? sideways : -sideways)
    }

    private func tell() {
        let travel = travel
        peak = max(peak, travel)
        if free == nil, let asked, Date().timeIntervalSince(asked) > 0.18 {
            // A page that never answers — a PDF, a page that failed to load —
            // still has to be leavable by hand.
            free = true
        }
        guard free == true else {
            return
        }

        // Drawn all the way back, the disc goes; drawn out again, it returns.
        // Nothing is decided until the fingers lift.
        guard travel >= PageView.show else {
            if showing {
                settle(nil)
            }
            return
        }

        // Armed only near the furthest the fingers went: drawn back a little
        // from there, it lets go of the page (the lighter tap says so).
        let armed = travel >= PageView.arm && travel > peak - PageView.giveBack
        if PageView.holdsHistory, stops == nil, armed != armedNow {
            holding?.cancel()
            holding = nil
            if armed {
                let hold = DispatchWorkItem { [weak self] in self?.openList() }
                holding = hold
                DispatchQueue.main.asyncAfter(deadline: .now() + PageView.hold, execute: hold)
            }
        }
        if armed != armedNow, stops == nil, PageView.swipeTaps {
            // Two different taps: one for reaching it, a lighter one for
            // stepping back from it, so you know without looking that
            // letting go now is safe.
            NSHapticFeedbackManager.defaultPerformer.perform(
                armed ? .levelChange : .alignment,
                performanceTime: .now
            )
        }
        armedNow = armed
        settle(Pull(
            back: back,
            travel: travel,
            armed: armed,
            going: false,
            stops: stops,
            picked: picked,
            leaves: leaves,
            newTab: swipeNewTab && !leaves
        ))
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard showing, !going else {
            return
        }
        let held = event.modifierFlags.contains(.command)
        guard held != swipeNewTab else {
            return
        }
        swipeNewTab = held
        tell()
    }

    /// Held long enough: the pages that way, nearest to the fingers — at the
    /// bottom going back, at the top going forward — and that one picked.
    private func openList() {
        holding = nil
        guard !spent, armedNow, stops == nil else {
            return
        }
        let list = back ? Array(backForwardList.backList.suffix(8)) : Array(backForwardList.forwardList.prefix(8))
        guard list.count >= 2 else {
            return
        }
        items = list
        stops = list.map { Stop(title: $0.title ?? "", url: $0.url) }
        picked = back ? list.count - 1 : 0
        climbed = 0
        if PageView.swipeTaps {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        tell()
    }

    /// Through the list a step at a time, the list sliding with the fingers
    /// under a light that stays put, as in Dia: down brings the row above
    /// under it — further back, or nearer going forward — and up the row
    /// below. With natural scrolling the deltas run with the fingers,
    /// without it against them.
    private func climb(_ event: NSEvent) {
        guard let stops else {
            return
        }
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        climbed += -sign * event.scrollingDeltaY
        var moved = false
        while climbed >= PageView.step, picked < stops.count - 1 {
            picked += 1
            climbed -= PageView.step
            moved = true
        }
        while climbed <= -PageView.step, picked > 0 {
            picked -= 1
            climbed += PageView.step
            moved = true
        }
        // At either end, the fingers going on further count for nothing.
        climbed = max(-PageView.step, min(PageView.step, climbed))
        if moved, PageView.swipeTaps {
            NSHapticFeedbackManager.defaultPerformer.perform(
                .alignment,
                performanceTime: .now
            )
        }
    }

    private func release(modifiers: NSEvent.ModifierFlags) {
        defer { spent = true }
        // Let go before the list came: it doesn't come now.
        holding?.cancel()
        holding = nil
        let reached = travel >= PageView.arm && travel > peak - PageView.giveBack
        let flicked = !afterScroll && travel >= PageView.flick && travel > peak - PageView.giveBack
            && (asked.map { Date().timeIntervalSince($0) <= PageView.flickTime } ?? false)
        // A quick flick can finish before the page's 50 ms wheel check replies
        // (free is still nil, not false). Wait for heard() to settle that word
        // rather than dropping the flick; if the page is busy and times out
        // while free is still nil, heard() refuses it.
        guard !spent, !refused, axis == .across, free != false, armedNow || reached || flicked || stops != nil else {
            settle(nil)
            return
        }
        // The glide is not the page's either way (see `went`).
        went = true
        let gesture = pulls
        let pending = pendingPage
        let current = pending == nil ? nil : backForwardList.currentItem
        // The page has the last word. WebKit scrolls a sideways box before
        // the page hears of the wheel event, and a page busy with each one —
        // a large Google Sheet — answers long after the fingers have lifted:
        // it was taken for a page with nothing to say, and the swipe went
        // back instead of scrolling the grid (#1219, #1184). Asked once
        // more, it answers after every wheel event it was sent, and says
        // which were its own.
        let zoom = pageZoom > 0 ? pageZoom : 1
        let fallback = CGPoint(x: bounds.midX / zoom, y: bounds.midY / zoom)
        let checkPoint = answered ? nil : (swipePoint ?? fallback)
        heard(check: checkPoint, deltaX: back ? -1 : 1, refuseOnTimeout: free == nil) { [weak self] taken in
            guard let self, pulls == gesture else {
                return
            }
            // The load can finish while the page answers. Once committed,
            // use ordinary Back. Never stop a replacement or step past a
            // page whose pending load was cancelled elsewhere.
            let committed = pending != nil && pendingPage == nil && backForwardList.currentItem !== current
            guard !refused, !taken, pendingPage === pending || committed else {
                // Its own after all: the rest of the glide is the page's.
                went = false
                settle(nil)
                return
            }
            go(modifiers: modifiers)
        }
    }

    /// Resolves the URL the current swipe gesture would open, if any.
    func swipeTargetURL(back overrideBack: Bool? = nil) -> URL? {
        if stops != nil, items.indices.contains(picked) {
            return items[picked].url
        }
        let goingBack = overrideBack ?? back
        return goingBack ? backForwardList.backItem?.url : backForwardList.forwardItem?.url
    }

    /// Commits a swipe step in the given direction with `modifiers`: ⌘ opens
    /// the destination page in a new tab (in front with ⇧⌘), leaving this tab
    /// untouched (#1924). Returns true when handled as a new-tab open.
    @discardableResult
    func commitSwipeInNewTab(back overrideBack: Bool? = nil, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard modifiers.contains(.command), let url = swipeTargetURL(back: overrideBack) else {
            return false
        }
        onOpenStep?(url, modifiers.contains(.shift))
        return true
    }

    private func go(modifiers: NSEvent.ModifierFlags) {
        let inNewTab = modifiers.contains(.command)
        going = true
        settle(Pull(
            back: back,
            travel: travel,
            armed: true,
            going: true,
            stops: stops,
            picked: picked,
            leaves: leaves,
            newTab: inNewTab && !leaves
        ))
        if commitSwipeInNewTab(modifiers: modifiers) {
            // Opened in a new tab; keep this tab where it is.
        } else if stops != nil, items.indices.contains(picked) {
            let item = items[picked]
            afterTheBounce { [weak self] in self?.go(to: item) }
        } else if back && canStopForBack {
            if !inNewTab {
                stopLoading()
            }
        } else if leaves {
            if !inNewTab {
                leaveSoon()
            }
        } else if back {
            afterTheBounce { [weak self] in self?.goBack() }
        } else {
            afterTheBounce { [weak self] in self?.goForward() }
        }
        pulls += 1
        let mine = pulls
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, pulls == mine else {
                return
            }
            going = false
            swipeNewTab = false
            settle(nil)
        }
    }

    /// The page's every frame told to listen to the wheel for `keep`
    /// seconds, or to stop now (Swipe.watch): only a gesture that may be a
    /// swipe needs the page's word, and a page listening to the wheel all
    /// the time costs every scroll.
    private func armSwipe(keep: Double) {
        let arm = "window.__officeSwipeArm && window.__officeSwipeArm(\(Int(keep * 1000))); true"
        // The main frame at once; the others once WebKit has said which
        // they are.
        evaluateJavaScript(arm, in: nil, in: Web.world) { _ in }
        let pick = NSSelectorFromString("_frames:")
        guard responds(to: pick) else {
            return
        }
        typealias Frames = @convention(c) (AnyObject, Selector, @escaping @convention(block) (AnyObject?) -> Void)
            -> Void
        let frames = unsafeBitCast(method(for: pick), to: Frames.self)
        frames(self, pick) { [weak self] root in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                var nodes: [AnyObject] = root.map { [$0] } ?? []
                var seen = 0
                while let node = nodes.popLast(), seen < 200 {
                    seen += 1
                    if let info = node.value(forKey: "info") as? WKFrameInfo, !info.isMainFrame {
                        self.evaluateJavaScript(arm, in: info, in: Web.world) { _ in }
                    }
                    nodes += (node.value(forKey: "childFrames") as? [AnyObject]) ?? []
                }
            }
        }
    }

    /// Once the page has said all it has to about the wheel events it was
    /// sent: its answers come back in order, ahead of this one. A page that
    /// can't answer — a PDF, a page that failed — or that is stuck for a
    /// second is not waited on longer.
    private func heard(check point: CGPoint?, deltaX: Double, refuseOnTimeout: Bool, _ then: @escaping (Bool) -> Void) {
        final class Once { var done = false }
        let once = Once()
        let finish = { (taken: Bool) in
            guard !once.done else {
                return
            }
            once.done = true
            then(taken)
        }
        // A commit destroys the outgoing document's timers. While a new
        // page is pending, ask the visible page now and give its wheel
        // replies the same 80 ms here, where the wait survives the commit.
        let waitInApp = pendingPage != nil
        let args: [String: Any] = [
            "waitInApp": waitInApp,
            "check": point != nil,
            "x": Double(point?.x ?? 0),
            "y": Double(point?.y ?? 0),
            "dx": deltaX,
        ]
        callAsyncJavaScript(Swipe.heard, arguments: args, in: nil, in: Web.world) { result in
            let taken = (try? result.get()) as? Bool ?? false
            MainActor.assumeIsolated {
                if waitInApp {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { finish(taken) }
                } else {
                    finish(taken)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(refuseOnTimeout) }
    }

    /// Pinched in, the sides still bounce (Swipe.calm), and a swipe back
    /// from the left edge is a pull past it. A step within the same page —
    /// a #footnote, a #section, an address the page changed — taken while
    /// that stretch is still out, or on its way back, has WebKit drop the
    /// scroll position it would restore and leave the stretch where it was:
    /// the page sat 50 to 60 points past its edge, with a blank strip down
    /// that side, and at the footnote rather than where you were (#842). So
    /// the step waits until the page is back inside its edges, which a
    /// stretch let go of takes about a quarter of a second, and a beat
    /// more; never longer than a second. At its own size nothing bounces,
    /// and it goes at once.
    private func afterTheBounce(_ step: @escaping () -> Void, waited: Int = 0, inside: Bool = false) {
        guard magnification > 1, waited < 20 else {
            step()
            return
        }
        evaluateJavaScript(PageView.inside, in: nil, in: .defaultClient) { [weak self] result in
            guard let self else {
                return
            }
            // A page that can't answer is not held up.
            let now = (try? result.get()) as? Bool ?? true
            if now, inside {
                step()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.afterTheBounce(step, waited: waited + 1, inside: now)
            }
        }
    }

    /// Whether what is on screen is inside the page's edges, sideways.
    private static let inside = """
    (function () {
      var v = window.visualViewport, d = document.documentElement;
      if (!v || !d) return true;
      var wide = Math.max(d.scrollWidth, d.clientWidth);
      return v.pageLeft > -0.5 && v.pageLeft + v.width < wide + 0.5;
    })()
    """

    private func settle(_ pull: Pull?) {
        if pull == nil {
            holding?.cancel()
            holding = nil
            stops = nil
            items = []
        }
        showing = pull != nil
        onPull?(pull)
    }
}

/// The owner of one of a page's tracking areas in place of WebKit's own:
/// it hands WebKit's object each move, entry and cursor update the page
/// hears, and keeps back those under a peek or the column (idea 418).
/// Leaving always goes through, so nothing stays lit up.
final class PointerGate: NSResponder {
    private weak var page: PageView?
    private(set) weak var target: AnyObject?

    init(page: PageView, target: AnyObject) {
        self.page = page
        self.target = target
        super.init()
    }

    required init?(coder: NSCoder) {
        nil
    }

    private func pass(_ selector: Selector, _ event: NSEvent, always: Bool = false) {
        guard let target, target.responds(to: selector) else {
            return
        }
        if !always, let page, !page.hears(event) {
            return
        }
        _ = target.perform(selector, with: event)
    }

    /// The page in the window's title bar keeps the window still while the
    /// pointer is over it there (DragStrip.Strip.holdForPage, idea 935).
    private func aim(_ event: NSEvent) {
        guard let page, event.window == nil || event.window === page.window else {
            return
        }
        DragStrip.Strip.holdForPage(page, at: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        aim(event)
        pass(#selector(NSResponder.mouseMoved(with:)), event)
    }
    override func mouseEntered(with event: NSEvent) {
        aim(event)
        pass(#selector(NSResponder.mouseEntered(with:)), event)
    }
    override func cursorUpdate(with event: NSEvent) {
        pass(#selector(NSResponder.cursorUpdate(with:)), event)
    }
    override func mouseExited(with event: NSEvent) {
        DragStrip.Strip.releaseForPage(page?.window)
        pass(#selector(NSResponder.mouseExited(with:)), event, always: true)
    }
}

/// Carries the page's scroll position back to its tab.
///
/// A content controller holds its handlers strongly, so this stands between the
/// two rather than the tab registering itself — otherwise a closed tab is kept
/// alive by the very page it was told to stop showing.
final class ScrollRelay: NSObject, WKScriptMessageHandler {
    static let name = "officeScroll"

    // Installed when the first page reports. Little windows and peeks
    // have their own views, so follow the shared setting across all pages.
    @MainActor private static let readingChanges = Shared.prefs.$showsReading
        .removeDuplicates()
        .dropFirst()
        .sink { on in
            for page in Web.pages.allObjects {
                page.evaluateInSearch(setReading(on))
            }
        }

    weak var tab: Tab?

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any] else {
            return
        }
        if let side = body["side"] as? String {
            MainActor.assumeIsolated { tab?.built?.answer(free: side == "free") }
            return
        }
        MainActor.assumeIsolated {
            _ = ScrollRelay.readingChanges
            let reading = Shared.prefs.showsReading
            let screens = body["screens"] as? Double
            if reading, let y = body["y"] as? Double, let ceiling = body["max"] as? Double {
                tab?.scrolled(to: y, of: ceiling, screens: screens)
            } else if let screens {
                tab?.measured(screens: screens)
            }
            // A page restored from WebKit's back/forward cache can have missed
            // a change to the setting while it was away.
            if body["ready"] as? Bool == true, reading {
                message.webView?.evaluateInSearch(ScrollRelay.setReading(true))
            }
        }
    }

    private static func setReading(_ on: Bool) -> String {
        "window.__officeScrollReading?.(\(on));"
    }

    /// Page height is useful to the switcher even with the reading fill off.
    /// Only the fill needs a scroll listener. Its reports can force layout
    /// and wake the app's main thread, so keep them at ten per second at
    /// most and always report the last place once scrolling stops.
    static let script = """
    (function () {
      var listening = false, timer = null, frame = null, last = 0, lastSize = -1;
      var relay = window.webkit.messageHandlers.\(name);
      function height() { return document.documentElement.scrollHeight || 0; }
      function screens(height) { return height / Math.max(1, window.innerHeight); }
      function measure(ready) {
        var size = screens(height());
        var rounded = Math.round(Math.max(1, size) * 10);
        if (!ready && rounded === lastSize) return;
        lastSize = rounded;
        relay.postMessage({ screens: size, ready: ready });
      }
      function tell() {
        var tall = height();
        var y = window.scrollY || document.documentElement.scrollTop || 0;
        relay.postMessage({ y: y, max: Math.max(1, tall - window.innerHeight), screens: screens(tall) });
      }
      function onScroll() {
        if (timer !== null || frame !== null) return;
        var wait = Math.max(0, 100 - (Date.now() - last));
        timer = setTimeout(function () {
          timer = null;
          frame = requestAnimationFrame(function () {
            frame = null;
            last = Date.now();
            tell();
          });
        }, wait);
      }
      function setReading(on) {
        if (on === listening) return;
        listening = on;
        if (on) {
          window.addEventListener('scroll', onScroll, { passive: true });
          last = Date.now();
          tell();
        } else {
          window.removeEventListener('scroll', onScroll);
          if (timer !== null) clearTimeout(timer);
          if (frame !== null) cancelAnimationFrame(frame);
          timer = frame = null;
        }
      }
      window.__officeScrollReading = setReading;
      window.addEventListener('resize', function () { measure(false); }, { passive: true });
      // Lazy content can grow the page without a resize of the window.
      var sizes = new ResizeObserver(function () { measure(false); });
      sizes.observe(document.documentElement);
      if (document.body) sizes.observe(document.body);
      window.addEventListener('pageshow', function (event) {
        if (event.persisted) { setReading(false); measure(true); }
      });
      measure(true);
    })();
    """
}

extension WKWebView {
    /// An address, or a file on this Mac. WebKit reads a file only when told
    /// which folder the page may read from, and loads nothing at all
    /// otherwise: an .html double-clicked in the Finder, once Search is the
    /// Mac's browser, opened a tab that stayed empty.
    func open(_ url: URL) {
        if url.isFileURL {
            // Its folder, for the pictures and styles beside it — unless the
            // folder is the home folder, the disk or a volume, where the
            // file alone is what was opened.
            let folder = url.deletingLastPathComponent().standardizedFileURL
            let page = WKWebView.spelledLike(folder, url)
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
            let tooWide = folder == home || ["/", "/Users", "/Volumes"].contains(folder.path)
                || folder.deletingLastPathComponent().path == "/Volumes"
                || WKWebView.sameItem(folder, home) || WKWebView.sameItem(folder, URL(fileURLWithPath: "/Users"))
                || WKWebView.isVolume(folder)
            loadFileURL(page, allowingReadAccessTo: tooWide ? page : WKWebView.readRoot(folder, home: home))
        } else {
            load(URLRequest(url: url))
        }
    }

    /// The page asked for in the same spelling as the folder it may read.
    /// Standardizing an existing path writes /private/tmp as /tmp (and
    /// /private/var as /var), and WebKit compares the two as text: a page at
    /// /private/tmp/… with read access to /tmp/… loaded nothing at all.
    /// The query and fragment stay as they were.
    static func spelledLike(_ folder: URL, _ page: URL) -> URL {
        guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: false) else {
            return page
        }
        parts.path = folder.appendingPathComponent(page.lastPathComponent).path
        return parts.url ?? page
    }

    /// A static site's pages in a folder of their own reach for their
    /// styles and pictures one or two folders up (lessons/one.html and
    /// ../assets/style.css), as Safari and Chrome show them (#1342): the
    /// page may read up to two folders above its own, never as far as the
    /// home folder, a folder directly in it (Documents, Desktop, Downloads,
    /// Library…), the disk, a volume or a folder at the disk's top.
    ///
    /// The folders are told apart by what they are on disk, not by how the
    /// address spells them: /System/Volumes/Data/Users/you, /users/you or a
    /// link to the home folder is the home folder too.
    static func readRoot(_ folder: URL, home: URL) -> URL {
        func spelledBroad(_ candidate: URL) -> Bool {
            let parent = candidate.deletingLastPathComponent()
            return candidate.path == home.path || parent.path == home.path || candidate.pathComponents.count <= 3
                || parent.path == "/Volumes"
        }
        func broad(_ candidate: URL) -> Bool {
            let parent = candidate.deletingLastPathComponent()
            return spelledBroad(candidate) || spelledBroad(candidate.resolvingSymlinksInPath())
                || sameItem(candidate, home) || sameItem(parent, home)
                || isVolume(candidate) || isVolume(parent)
        }
        var root = folder
        for _ in 0..<2 {
            let up = root.deletingLastPathComponent().standardizedFileURL
            guard up.path != root.path, !broad(up) else {
                break
            }
            root = up
        }
        return root
    }

    /// The same folder on disk, however each is spelled (links followed,
    /// case, the data volume's own path). False when either can't be read.
    static func sameItem(_ a: URL, _ b: URL) -> Bool {
        func id(_ url: URL) -> NSObject? {
            (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileResourceIdentifierKey]))?
                .fileResourceIdentifier as? NSObject
        }
        guard let first = id(a), let second = id(b) else {
            return false
        }
        return first.isEqual(second)
    }

    /// A disk or a volume itself, the data volume's /System/Volumes/Data too.
    static func isVolume(_ url: URL) -> Bool {
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true
    }

    /// JavaScript run in Search's own world (see Web.world), where its page
    /// scripts are, answered the way `evaluateJavaScript` answers: the value,
    /// or nil for none or an error.
    func evaluateInSearch(_ js: String, in frame: WKFrameInfo? = nil, then: ((Any?) -> Void)? = nil) {
        evaluateJavaScript(js, in: frame, in: Web.world) { result in
            then?(try? result.get())
        }
    }

    /// As `evaluateInSearch`, for a function body: `arguments` arrive as
    /// its named parameters, so what they hold is never part of the source.
    func callInSearch(
        _ body: String,
        arguments: [String: Any],
        in frame: WKFrameInfo? = nil,
        then: ((Any?) -> Void)? = nil
    ) {
        callAsyncJavaScript(body, arguments: arguments, in: frame, in: Web.world) { result in
            then?(try? result.get())
        }
    }
}

/// A page's process dying again and again: made again twice a minute at
/// most, then left as it is. Without a limit, a page that takes its process
/// down as it loads reloads for ever. Tabs and the side panel's website go
/// by the same rule.
struct CrashCount {
    private var times: [Date] = []

    /// One more death. Answers whether making the page again is still worth it.
    mutating func another(at now: Date = Date()) -> Bool {
        times = times.filter { now.timeIntervalSince($0) < 60 } + [now]
        return times.count <= 2
    }

    var gaveUp: Bool {
        times.count > 2
    }
}

/// Why WebKit says a page's process went away: its private
/// `_WKProcessTerminationReason`, given to
/// `_webView:webContentProcessDidTerminateWithReason:` (see Dialogs.swift).
/// `unknown` is a WebKit that gives no reason, through the public callback.
enum PageEnd: Int {
    case unknown = -1
    case memory = 0
    case processor = 1
    case asked = 2
    case crash = 3

    init(webKit reason: Int) {
        self = PageEnd(rawValue: reason) ?? .crash
    }

    /// For the log: what to look for there the next time a page gives up.
    var name: String {
        switch self {
        case .unknown:
            return "no reason given"
        case .memory:
            return "memory limit"
        case .processor:
            return "CPU limit"
        case .asked:
            return "on request"
        case .crash:
            return "crash"
        }
    }

    /// Over the page, once it has stopped being made again.
    var message: String {
        switch self {
        case .memory:
            return "This page kept running out of memory."
        default:
            return "This page kept crashing."
        }
    }
}

/// The scripts `Tab.arm` puts in a page, made once for each source and kept:
/// a page's next document usually gets exactly the ones its last one did,
/// and the same objects are what let `arm` see that and leave them be. Kept
/// by the line that asks for them, with the source alongside: hashing every
/// source to look it up cost as much as making the scripts again.
@MainActor
enum Armed {
    private struct Place: Hashable {
        let file: UInt
        let line: UInt
        let start: Bool
        let mainFrameOnly: Bool
        let world: ObjectIdentifier
    }
    private static var made: [Place: (source: String, script: WKUserScript)] = [:]

    static func script(
        _ source: String,
        _ time: WKUserScriptInjectionTime,
        mainFrameOnly: Bool,
        in world: WKContentWorld,
        file: StaticString = #fileID,
        line: UInt = #line
    ) -> WKUserScript {
        let place = Place(
            file: UInt(bitPattern: file.utf8Start),
            line: line,
            start: time == .atDocumentStart,
            mainFrameOnly: mainFrameOnly,
            world: ObjectIdentifier(world)
        )
        if let kept = made[place], kept.source == source {
            return kept.script
        }
        let script = WKUserScript(source: source, injectionTime: time, forMainFrameOnly: mainFrameOnly, in: world)
        made[place] = (source, script)
        return script
    }
}
