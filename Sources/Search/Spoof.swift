import AppKit
import WebKit

/// Spoof Mode, per website (ported from oasis). The websites it applies to
/// and the features it turns on, kept in Settings › Spoof Mode and in the
/// site card. A selected website includes its embedded frames; turning it on
/// or off for a site reloads that site's tabs once the change is in place,
/// so each page starts over in the new mode. A change to the features
/// applies at once to every page already spoofed.
@MainActor
final class SpoofStore: ObservableObject {
    static let shared = SpoofStore()

    @Published private(set) var sites: [SpoofSite]
    @Published var settings: SpoofSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            identityChanged = settings.identity != oldValue.identity
            refreshOpenPages()
        }
    }
    /// Whether the last settings change moved the reported identity, which a
    /// page's network requests only carry from its next load.
    private var identityChanged = false

    private init() {
        sites = SpoofSite.load()
        settings = SpoofSettings.load()
        SpoofPresence.start()
    }

    // MARK: - which websites

    func site(for url: URL?) -> SpoofSite? {
        guard let host = SpoofSite.host(of: url) else { return nil }
        return sites.first { $0.matches(host: host) }
    }

    func applies(to url: URL?) -> Bool { site(for: url) != nil }

    /// The script for a new document, when Spoof Mode applies there.
    func script(for url: URL?, sharedDisplay: SpoofLock.Display?) -> String? {
        guard applies(to: url) else { return nil }
        let display = settings.fullscreen ? sharedDisplay : nil
        let nudgeEvery = SpoofPresence.scriptEvery
        if let cached, cached.settings == settings, cached.display == display,
           cached.nudgeEvery == nudgeEvery { return cached.source }
        let source = SpoofMode.source(settings, display: display)
        cached = (settings, display, nudgeEvery, source)
        return source
    }
    private var cached: (settings: SpoofSettings, display: SpoofLock.Display?, nudgeEvery: Int, source: String)?

    /// The fixed layout to use while this tab shares, when the lock is on.
    func lockedDisplay(for tab: Tab) -> SpoofLock.Display? {
        guard settings.fullscreen, applies(to: tab.built?.url ?? tab.pageAddress) else { return nil }
        return tab.spoof.sharing.lockedDisplay
    }

    /// The toolbar's switch: on or off for exactly this website.
    func toggle(_ url: URL?) {
        guard let host = SpoofSite.host(of: url) else { return }
        if let existing = site(for: url) {
            // A rule that covers subdomains is the user's to remove from
            // Settings; the switch turns off the rule that named this host,
            // or the covering one when it is all there is.
            let exact = sites.first { $0.host == host }
            remove(exact ?? existing)
        } else {
            add(SpoofSite(host: host))
        }
    }

    func set(_ on: Bool, for url: URL?) {
        if on != applies(to: url) { toggle(url) }
    }

    func add(_ site: SpoofSite) {
        guard !sites.contains(where: { $0.host == site.host }) else { return }
        let before = sites
        sites.append(site)
        sites.sort { $0.host < $1.host }
        sitesChanged(from: before)
    }

    func remove(_ site: SpoofSite) {
        let before = sites
        sites.removeAll { $0.host == site.host }
        sitesChanged(from: before)
    }

    func setIncludesSubdomains(_ on: Bool, for site: SpoofSite) {
        guard let index = sites.firstIndex(where: { $0.host == site.host }), sites[index].includeSubdomains != on else { return }
        let before = sites
        sites[index].includeSubdomains = on
        sitesChanged(from: before)
    }

    private func sitesChanged(from before: [SpoofSite]) {
        SpoofSite.save(sites)
        // Every tab whose answer changed reloads, after its next document's
        // scripts and identity are in place.
        for tab in Self.openTabs() {
            guard let url = tab.pageAddress, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            let host = SpoofSite.host(of: url) ?? ""
            let was = before.contains { $0.matches(host: host) }
            guard was != applies(to: url) else { continue }
            tab.rearm()
            if let web = tab.built {
                if !applies(to: url) { tab.spoof.restore() }
                tab.spoof.refreshScheduling()
                web.spoofDisplay = nil
                tab.reload()
            }
        }
    }

    /// Feature switches apply at once: the next documents' scripts, and the
    /// documents already up in every frame.
    private func refreshOpenPages() {
        for tab in Self.openTabs() where applies(to: tab.pageAddress) {
            tab.rearm()
            tab.built?.spoofDisplay = lockedDisplay(for: tab)
            tab.spoof.apply(settings)
        }
        if identityChanged { identityChanged = false }
    }

    /// Every tab with a page, including spaces that are out of sight.
    static func openTabs() -> [Tab] {
        Browsers.all.flatMap { $0.tabs + $0.parkedTabs }
    }
}

/// The User-Agent a spoofed page's requests carry, set on the page's own
/// preferences as each navigation is decided (Safari's per-site User-Agent
/// takes the same road). The names are outside the public framework, so
/// they are asked for first; without them the view's own customUserAgent
/// is used instead.
enum SpoofAgent {
    @MainActor static func apply(to preferences: WKWebpagePreferences, in webView: WKWebView, for url: URL) {
        // A page about to load is never locked: a share ends as its page
        // goes (SpoofSharing), and the lock only lasts while one is on.
        (webView as? PageView)?.spoofDisplay = nil
        let identity = SpoofStore.shared.applies(to: url) ? SpoofStore.shared.settings.identity : nil
        let setAgent = NSSelectorFromString("_setCustomUserAgent:")
        let setPlatform = NSSelectorFromString("_setCustomNavigatorPlatform:")
        if preferences.responds(to: setAgent) {
            if let identity {
                preferences.perform(setAgent, with: identity.userAgent as NSString)
                if preferences.responds(to: setPlatform) {
                    preferences.perform(setPlatform, with: identity.platform.navigatorPlatform as NSString)
                }
            }
            // A page leaving a spoofed site gets fresh preferences, without one.
            if webView.customUserAgent != nil, webView.customUserAgent == spoofedAgent(webView) {
                webView.customUserAgent = nil
            }
            return
        }
        let wanted = identity?.userAgent
        if webView.customUserAgent != wanted { webView.customUserAgent = wanted }
    }

    private static func spoofedAgent(_ webView: WKWebView) -> String? {
        let agents = SpoofBrowser.allCases.flatMap { browser in
            SpoofPlatform.allCases.map { SpoofIdentity(browser: browser, platform: $0).userAgent }
        }
        return agents.contains(webView.customUserAgent ?? "") ? webView.customUserAgent : nil
    }
}

/// One tab's Spoof Mode: the frames its page has (for settings applied to a
/// page already up, and for pages coming back from the back/forward cache)
/// and its screen sharing.
@MainActor
final class SpoofTab: NSObject {
    weak var tab: Tab?
    /// The frames of the page up now, by the token each one's tracker made.
    private var frames: [String: WKFrameInfo] = [:]
    private var scheduling: InactiveSchedulingActivity?
    let sharing = SpoofSharing()

    static let framesName = "oasisFrames"
    static let world = WKContentWorld.world(name: "Oasis frame coverage")

    /// Reports each frame of a spoofed page as it starts, as it comes back
    /// from the back/forward cache, and as it goes.
    static let tracker = """
        (() => {
          const token = Date.now().toString(36) + Math.random().toString(36);
          const send = body => { try { window.webkit?.messageHandlers?.oasisFrames?.postMessage({token, ...body}); } catch (_) {} };
          addEventListener('pagehide', () => send({alive: false}), true);
          send({alive: true, cached: false});
          addEventListener('pageshow', event => {
            if (event.persisted) send({alive: true, cached: true});
          }, true);
        })();
        """

    init(tab: Tab) {
        self.tab = tab
        super.init()
        sharing.owner = self
    }

    /// The handlers a page needs; its controller has just been cleared of
    /// them (Web.release).
    func install(on controller: WKUserContentController) {
        controller.add(self, contentWorld: Self.world, name: Self.framesName)
        controller.addScriptMessageHandler(sharing, contentWorld: .page, name: SpoofSharing.name)
    }

    static func release(_ controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: framesName, contentWorld: world)
        controller.removeScriptMessageHandler(forName: SpoofSharing.name, contentWorld: .page)
    }

    private var lockedDisplay: SpoofLock.Display? {
        tab.flatMap { SpoofStore.shared.lockedDisplay(for: $0) }
    }

    /// The lock on or off as a share starts or ends: the page's script
    /// first, in every frame, then the page laid out anew, and the next
    /// documents' script as it now is.
    func shareChanged() {
        guard let tab else { return }
        let store = SpoofStore.shared
        guard store.applies(to: tab.built?.url ?? tab.pageAddress) else { return }
        apply(store.settings)
        tab.rearm()
        tab.built?.spoofDisplay = lockedDisplay
    }

    /// Switching tabs detaches the old view. Keep spoofed pages runnable
    /// while their site is selected in Spoof Mode.
    func refreshScheduling() {
        guard let web = tab?.built else { return }
        if SpoofStore.shared.applies(to: web.url) {
            if scheduling == nil { scheduling = InactiveSchedulingActivity(preferences: web.configuration.preferences) }
        } else {
            scheduling?.end()
            scheduling = nil
        }
    }

    /// WebKit's popup configuration shares preferences with its opener.
    func isolatePopupScheduling(in configuration: WKWebViewConfiguration) {
        let preferences = configuration.preferences
        guard preferences.responds(to: NSSelectorFromString("copyWithZone:")),
              let copy = preferences.copy() as? WKPreferences else { return }
        copy.inactiveSchedulingPolicy = InactiveSchedulingActivity.originalPolicy(for: preferences)
        configuration.preferences = copy
    }

    /// New settings, into every frame of the page already up.
    func apply(_ settings: SpoofSettings) {
        let source = SpoofMode.frameSource(settings, display: lockedDisplay)
        for (token, frame) in frames {
            run(source, in: frame, token: token, retryPresenceStop: !settings.stayActive && frame.isMainFrame)
        }
        if !settings.screenshare { sharing.stop() }
    }

    /// Spoof Mode turned off for the site: every frame's patches come off
    /// before the reload, and any share ends.
    func restore() {
        sharing.stop()
        for (token, frame) in frames { run(SpoofMode.frameRestoreSource, in: frame, token: token) }
        frames.removeAll()
    }

    /// The page is going: its frames go with it.
    func leaving() { frames.removeAll() }

    func close() {
        sharing.close()
        frames.removeAll()
        scheduling?.end()
        scheduling = nil
    }

    private func run(_ source: String, in frame: WKFrameInfo, token: String, retryPresenceStop: Bool = false) {
        guard let web = tab?.built else { return }
        web.evaluateJavaScript(source, in: frame, in: .page) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, self.frames[token] === frame else { return }
                // Only a frame that is really gone is forgotten.
                if case .failure(let error) = result, Self.frameGone(error) {
                    self.frames.removeValue(forKey: token)
                    return
                }
                guard retryPresenceStop else { return }
                if case .success(let value) = result, value as? Bool == true { return }
                // Use the current setting after a transient evaluation failure.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    let store = SpoofStore.shared
                    guard let self, self.frames[token] === frame, !store.settings.stayActive,
                          let tab = self.tab, store.applies(to: tab.built?.url ?? tab.pageAddress) else { return }
                    self.run(SpoofMode.frameSource(store.settings, display: self.lockedDisplay), in: frame, token: token)
                }
            }
        }
    }

    private static func frameGone(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == WKError.errorDomain && error.code == WKError.Code.javaScriptInvalidFrameTarget.rawValue
    }
}

extension SpoofTab: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let token = body["token"] as? String,
              let tab, message.webView === tab.built else { return }
        if body["alive"] as? Bool == false { frames.removeValue(forKey: token); return }
        let isNew = frames[token] == nil
        frames[token] = message.frameInfo
        let store = SpoofStore.shared
        let pageURL = tab.built?.url ?? tab.pageAddress
        // A document back from the cache missed document-start injection and
        // carries whatever was set when it left: brought up to date.
        if body["cached"] as? Bool == true {
            let applies = store.applies(to: pageURL)
            run(applies ? SpoofMode.frameSource(store.settings, display: lockedDisplay) : SpoofMode.frameRestoreSource,
                in: message.frameInfo, token: token,
                retryPresenceStop: applies && !store.settings.stayActive && message.frameInfo.isMainFrame)
        } else if isNew, store.applies(to: pageURL) {
            // Every frame normally has it from the start; one that doesn't
            // or started with an outdated presence setting is brought up to date.
            let state = "window['\(SpoofMode.stateKey)']"
            let matches = "\(state)?.version === \(SpoofMode.version) && \(state).stayActive === \(store.settings.stayActive)"
            tab.built?.evaluateJavaScript(matches, in: message.frameInfo, in: .page) { [weak self] result in
                MainActor.assumeIsolated {
                    guard let self, self.frames[token] === message.frameInfo, store.applies(to: pageURL) else { return }
                    if case .success(let value) = result, value as? Bool == true { return }
                    self.run(SpoofMode.frameSource(store.settings, display: self.lockedDisplay), in: message.frameInfo, token: token,
                             retryPresenceStop: !store.settings.stayActive && message.frameInfo.isMainFrame)
                }
            }
        }
    }
}

// MARK: - the browser's side

extension Tab {
    var supportsSpoofMode: Bool { !isBlank && SpoofSite.host(of: pageAddress) != nil }
}

extension Browser {
    /// Whether Spoof Mode is on for the page in front.
    var spoofed: Bool { SpoofStore.shared.applies(to: active?.pageAddress) }

    /// Whether the page in front is a website Spoof Mode can be turned on for.
    var canSpoof: Bool { active?.supportsSpoofMode == true }

    /// Toggle the mode for the tab the site controls describe, or the front
    /// tab when invoked from the View menu.
    func toggleSpoof(for target: Tab? = nil) {
        guard let tab = target ?? active, tab.supportsSpoofMode else { return }
        if ClipboardTyping.shared.isTyping { ClipboardTyping.shared.stop() }
        SpoofStore.shared.toggle(tab.pageAddress)
    }

    /// Settings › Spoof Mode.
    func showSpoofSettings() {
        show(InternalPage(.settings, SettingsPanel.Page.spoof.rawValue))
    }

    /// Edit › Type Clipboard: only on a page Spoof Mode is on for.
    func typeClipboard() {
        ClipboardTyping.shared.toggle(spoofModeEnabled: spoofed)
    }
}

/// The fullscreen lock's geometry: the display a page is on, and the page
/// laid out at that display's size and scaled to fit the room it has (the
/// rest left as bars), as a full-screen browser on that display would be.
@MainActor
enum SpoofLock {
    struct Display: Equatable {
        var size: CGSize
        var scale: CGFloat
    }

    /// The screen under `window`, in points (CSS pixels), and its pixel ratio.
    static func display(for window: NSWindow?) -> Display {
        let screen = window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen, screen.frame.width >= 2, screen.frame.height >= 2 else {
            return Display(size: CGSize(width: 1920, height: 1080), scale: 2)
        }
        return Display(size: CGSize(width: screen.frame.width.rounded(), height: screen.frame.height.rounded()),
                       scale: screen.backingScaleFactor)
    }

    /// The largest rectangle of `resolution`'s shape inside `bounds`,
    /// centred, and the zoom that lays the page out at `resolution` in it.
    static func fit(_ resolution: CGSize, in bounds: CGRect) -> (frame: CGRect, scale: CGFloat) {
        guard resolution.width > 0, resolution.height > 0, bounds.width > 0, bounds.height > 0 else { return (bounds, 1) }
        let fit = min(bounds.width / resolution.width, bounds.height / resolution.height)
        // The width on whole points; the zoom from it; and the height that
        // zoom gives exactly, unrounded — rounded, the page's height came
        // out a pixel off at some sizes, and changed as the window did.
        let width = max(1, (resolution.width * fit).rounded(.down))
        let scale = width / resolution.width
        let height = resolution.height * scale
        let frame = CGRect(x: bounds.minX + ((bounds.width - width) / 2).rounded(),
                           y: bounds.minY + ((bounds.height - height) / 2).rounded(),
                           width: width, height: height)
        return (frame, scale)
    }
}
