import SwiftUI
import WebKit
import Combine

// The side panel: beside the page on the side away from the column (on the
// right with the tabs across the top), closed until something asks for it,
// as wide as you last left it. With the page as a card it is a card of its
// own; edge to edge, it meets the page at a hairline. If it can't be made,
// the extension's panel opens as a tab of its own, as before there was one.
//
// What lives in it is an extension's panel (chrome.sidePanel): ChatGPT's,
// Claude's, Sider, Merlin — their page, made from the extension's own
// configuration so it is one of its pages in every way (runtime messages,
// storage), shown here rather than in a tab. From Office Search Community's
// work in progress (o5-panel).
//
// Or a website (idea 365), for whoever turns on Settings › General ›
// Websites in the side panel: Claude or ChatGPT kept beside the page
// without an extension. It is an ordinary page of the window's space, signed
// in where that space's tabs are, never a private tab's; its address is on
// the panel's own line, since it stays beside every tab. Links it opens in
// a new window go to a tab.
//
// Where the card goes, its gap, corners and the handle that resizes it are
// the window's layout (ContentView); what is in it is here.

enum SidePanelContent: Equatable {
    /// An extension's panel page. `tab`: the tab it was opened for, when the
    /// extension named one (setOptions with a tabId) — it goes with that tab,
    /// hidden on the others and back on it, as in Chrome. Nil: the window's.
    case page(extensionID: String, url: URL, tab: Tab.ID?)
    /// A website, in the space the window was in when it opened.
    case site(url: URL, space: UUID)
    /// Downloads, for whoever chose it in Settings › Downloads › Open
    /// Downloads: the same list as its tab, beside every page.
    case downloads
}

/// The sites offered in View › Side Panel, as they are typed: a short list,
/// plus whatever page you are on.
enum PanelSites {
    static let offered: [(name: String, url: URL)] = [
        ("Claude", URL(string: "https://claude.ai/new")!),
        ("ChatGPT", URL(string: "https://chatgpt.com/")!),
        ("Gemini", URL(string: "https://gemini.google.com/app")!),
        ("Perplexity", URL(string: "https://www.perplexity.ai/")!),
    ]

    /// Only the web: never a file, a script or an extension's page.
    static func allowed(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    /// Your own sites in View › Side Panel, under the offered ones (#2681):
    /// kept from the menu with the page you're on, none until you keep one.
    struct Own: Equatable {
        var name: String
        var url: URL

        var plist: [String: String] { ["name": name, "url": url.absoluteString] }

        init(name: String, url: URL) {
            self.name = name
            self.url = url
        }

        init?(plist: Any) {
            guard let fields = plist as? [String: String], let name = fields["name"], !name.isEmpty,
                  let url = fields["url"].flatMap(URL.init(string:)), PanelSites.allowed(url) else { return nil }
            self.init(name: name, url: url)
        }
    }

    nonisolated static let ownKey = "panel.ownSites"

    /// One site, as the panel tells them apart (Browser.showSiteInPanel):
    /// by host, www. or not.
    private static func site(_ url: URL?) -> String? {
        guard let host = url?.host()?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether two addresses are one site: host, www. or not, and port.
    /// A page on plain http never stands in for the https one asked for.
    static func same(_ page: URL?, as asked: URL?) -> Bool {
        guard let page, let asked, let site = site(page), site == Self.site(asked), page.port == asked.port else { return false }
        return page.scheme?.lowercased() == "https" || asked.scheme?.lowercased() == "http"
    }

    /// Whether a page's site is already in the menu, offered or yours.
    static func listed(_ url: URL?, own: [Own]) -> Bool {
        guard let site = site(url) else { return false }
        return (offered.map(\.url) + own.map(\.url)).contains { Self.site($0) == site }
    }

    /// The menu's name for a page: its title, else its site; short enough
    /// for a menu.
    static func name(for url: URL, title: String) -> String {
        // A page names itself: no line breaks, control or direction
        // characters in a menu item, which could make it read as another.
        let plain = String(String.UnicodeScalarView(title.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) ? " " : scalar
        }.filter { !(0x200E...0x200F).contains($0.value) && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) }))
        let trimmed = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = trimmed.isEmpty ? site(url) ?? url.absoluteString : trimmed
        return name.count > 40 ? String(name.prefix(39)) + "…" : name
    }

    /// The list with a page kept at its end: only the web, and once per
    /// site, offered ones included.
    static func keeping(_ url: URL, title: String, in own: [Own]) -> [Own] {
        guard allowed(url), !listed(url, own: own) else { return own }
        // Kept without a name and password in the address, if it had one.
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.user = nil
        parts?.password = nil
        return own + [Own(name: name(for: url, title: title), url: parts?.url ?? url)]
    }

    /// Yours, of the site a page is on: the one Remove takes out.
    static func own(_ url: URL?, in own: [Own]) -> Own? {
        guard let site = site(url) else { return nil }
        return own.first { Self.site($0.url) == site }
    }
}

extension Preferences {
    /// The side panel's width, as you last left it, within reason.
    static let sidePanelWidths: ClosedRange<CGFloat> = 300...640
    static let sidePanelStart: CGFloat = 380
}

/// What came of asking for the panel. `taken`: the panel dealt with it, up
/// or put away again. `noPanel`: none can be made in this window (a popup
/// window, a page that didn't load), and the caller opens the extension's
/// page as a tab instead, as it did before there was a panel. `notHere`:
/// the tab in front is private and the extension hasn't been let into
/// private tabs, so nothing opens at all, a tab least of all.
enum SidePanelAnswer: Equatable {
    case taken
    case noPanel
    case notHere
}

// MARK: - opening and closing

extension Browser {
    /// An extension's panel page in this window's side panel.
    @available(macOS 15.4, *)
    @discardableResult
    func showSidePanel(_ context: WKWebExtensionContext, url: URL, for tab: Tab.ID? = nil) -> SidePanelAnswer {
        guard !isPopup else { return .noPanel }
        // An extension not let into private tabs is given nothing of one
        // (Extensions' `hidden`): no address, no title, no view to run a
        // script in. A panel of its own beside that page would be a panel
        // about a page it cannot see, so it doesn't open there.
        guard !holdsPanel(of: context, for: tab) else { return .notHere }
        let content = SidePanelContent.page(extensionID: context.uniqueIdentifier, url: url, tab: tab)
        guard SidePanelPages.shared.load(url, from: context, in: self, for: tab) else { return .noPanel }
        if let tab { SidePanelPages.shared.bind(content, to: tab, in: self) }
        sidePanel = content
        sidePanelShown = true
        return .taken
    }

    /// The extension's button again, with its panel up: it goes, as a
    /// second press on a popup's button does.
    @available(macOS 15.4, *)
    func toggleSidePanel(_ context: WKWebExtensionContext, url: URL, for tab: Tab.ID? = nil) -> SidePanelAnswer {
        if sidePanelShown, case .page(let id, _, _) = sidePanel, id == context.uniqueIdentifier {
            closeSidePanel()
            return .taken
        }
        return showSidePanel(context, url: url, for: tab)
    }

    /// The panel's page didn't load: it goes, and the page opens as a tab
    /// of its own instead, as before there was a panel.
    func sidePanelFailed(_ url: URL) {
        guard case .page(_, let shown, _) = sidePanel, shown == url else { return }
        closeSidePanel()
        guard #available(macOS 15.4, *), (try? Extensions.mayOpen(url)) != nil else { return }
        open(url, foreground: true)
    }

    /// A website in this window's side panel, signed in as this space's tabs
    /// are (Settings › General › Websites in the side panel). The same site
    /// again closes it, as a second press on an extension's button does.
    /// `resuming`: the site's page kept since it was closed will do, wherever
    /// it was left. `last`: where to open it when there is none.
    @discardableResult
    func showSiteInPanel(_ url: URL, resuming: Bool = false, at last: URL? = nil) -> Bool {
        guard prefs.sitesInPanel, PanelSites.allowed(url), !isPopup else { return false }
        if sidePanelShown, case .site = sidePanel, SidePanelPages.shared.siteArrived(in: self)?.host() == url.host() {
            closeSidePanel()
            return true
        }
        if case .page(_, _, let tab?) = sidePanel { SidePanelPages.shared.unbind(tab, in: self) }
        if !resuming || !resumeSitePanel(on: url) {
            let start = last ?? url
            SidePanelPages.shared.loadSite(start, space: spaceID, in: self)
            sidePanel = .site(url: start, space: spaceID)
            sidePanelShown = true
        }
        prefs.panelSite = url.absoluteString
        return true
    }

    /// The website kept since the panel closed, back as it was left. False
    /// with none for these sign-ins, or one on another site than `url`.
    private func resumeSitePanel(on url: URL? = nil) -> Bool {
        guard let arrived = SidePanelPages.shared.resumeSite(on: url, in: self) else { return false }
        sidePanel = .site(url: arrived, space: spaceID)
        sidePanelShown = true
        return true
    }

    /// Whose sign-ins the panel's last address belongs to: it only opens
    /// again in the same profile and space.
    private var panelPlace: String { "\(profileID.uuidString)/\(spaceID.uuidString)" }

    /// View › Side Panel › Keep This Page in Side Panel (#2681): the page in
    /// front, under the offered sites from then on. Never a private tab's.
    var canKeepInPanel: Bool {
        guard let tab = active, tab.isWeb, !tab.shy, let url = tab.address else { return false }
        return PanelSites.allowed(url) && !PanelSites.listed(url, own: prefs.panelOwnSites)
    }

    func keepInPanel() {
        guard canKeepInPanel, let tab = active, let url = tab.address else { return }
        prefs.panelOwnSites = PanelSites.keeping(url, title: tab.title, in: prefs.panelOwnSites)
        announce("In View › Side Panel")
    }

    /// Yours, of the site in the panel now: what Remove offers to take out.
    var panelOwnSite: PanelSites.Own? {
        guard sidePanelShown, case .site(let url, _) = sidePanel else { return nil }
        return PanelSites.own(SidePanelPages.shared.siteArrived(in: self) ?? url, in: prefs.panelOwnSites)
            ?? PanelSites.own(url, in: prefs.panelOwnSites)
    }

    func removeFromPanel(_ site: PanelSites.Own) {
        prefs.panelOwnSites.removeAll { $0 == site }
    }

    /// View › Side Panel › Show Side Panel: the site last there, or Claude,
    /// and closing whatever is there.
    func toggleSitePanel() {
        guard prefs.sitesInPanel else { return }
        if sidePanelShown { return closeSidePanel() }
        if !isPopup, resumeSitePanel() { return }
        let site = URL(string: prefs.panelSite).flatMap { PanelSites.allowed($0) ? $0 : nil } ?? PanelSites.offered[0].url
        // Where it was left, unless it had wandered off to another site; and
        // never in the private window, told nothing of the others'.
        let last = !privateWindow && prefs.panelLast["place"] == panelPlace ? prefs.panelLast["url"].flatMap(URL.init(string:)) : nil
        showSiteInPanel(site, at: PanelSites.same(last, as: site) ? last : nil)
    }

    /// The store this window's tabs use in `space`: that space's, inside the
    /// window's profile (Spaces.store), or the profile's own for a space it
    /// doesn't list. Never another profile's, whatever Spaces.current is.
    func panelStore(_ space: UUID) -> WKWebsiteDataStore {
        spaces.contains(where: { $0.id == space }) ? Spaces.store(for: space) : Profiles.store(profileID)
    }

    /// Downloads in the side panel; again, and it goes. Whatever page was
    /// there is let go, as another site replacing it would be. A popup
    /// window has no panel, so there it opens as a tab.
    func toggleDownloadsPanel(closes: Bool = true) {
        if sidePanelShown, sidePanel == .downloads {
            if closes { closeSidePanel() }
            return
        }
        guard !isPopup else { hoarding = true; return }
        if case .page(_, _, let tab?) = sidePanel { SidePanelPages.shared.unbind(tab, in: self) }
        SidePanelPages.shared.drop(in: self)
        sidePanel = .downloads
        sidePanelShown = true
    }

    /// The tab's page into the side panel, from the tab's menu. Not a
    /// private tab's: the panel is signed in as the space is.
    func openInSidePanel(_ tab: Tab) {
        guard !tab.shy, let url = tab.address else { return }
        showSiteInPanel(url)
    }

    /// The site in the panel, as a tab of its own, and the panel closed.
    func sitePanelToTab() {
        guard case .site(let first, _) = sidePanel else { return }
        let url = SidePanelPages.shared.siteArrived(in: self) ?? first
        closeSidePanel(keeping: false)
        open(url, foreground: true)
    }

    /// The window went to another space: the site comes again, signed in as
    /// that space is.
    func sitePanelFollowsSpace() {
        guard case .site(let first, let space) = sidePanel, space != spaceID else { return }
        let url = SidePanelPages.shared.siteArrived(in: self) ?? first
        SidePanelPages.shared.loadSite(url, space: spaceID, in: self)
        sidePanel = .site(url: url, space: spaceID)
    }

    /// The space's sign-ins changed: the site in the panel loads again in
    /// its other store, as its tabs do (Browser.setSpaceSignIns).
    func reloadSitePanel() {
        guard case .site(let first, let space) = sidePanel, space == spaceID else { return }
        let url = SidePanelPages.shared.siteArrived(in: self) ?? first
        SidePanelPages.shared.loadSite(url, space: spaceID, in: self)
        sidePanel = .site(url: url, space: spaceID)
    }

    /// Closed: an extension's page is let go, as Chrome does. A website's is
    /// kept for next time if Settings says so (SidePanelPages.keepSite),
    /// unless not `keeping`, and never in the private window: nothing of
    /// it is written down.
    func closeSidePanel(keeping: Bool = true) {
        if case .page(_, _, let tab?) = sidePanel { SidePanelPages.shared.unbind(tab, in: self) }
        if case .site = sidePanel, keeping, !privateWindow, prefs.keepsPanelSite, let url = SidePanelPages.shared.keepSite(in: self) {
            // For once the page is gone. Never a password in an address.
            prefs.panelLast = url.user == nil ? ["place": panelPlace, "url": url.absoluteString] : [:]
        }
        SidePanelPages.shared.drop(in: self)
        sidePanelShown = false
        sidePanel = nil
    }

    /// Another tab in front: a panel opened for the tab just left goes
    /// with it, and one opened for this tab comes back. A panel whose
    /// extension may not see the tab arriving is neither of those: it is
    /// held back where it stands, which the window works out as it draws
    /// (`sidePanelHeld`).
    func sidePanelFollows(_ tab: Tab) {
        if case .page(_, _, let bound?) = sidePanel, bound != tab.id {
            SidePanelPages.shared.park(bound, in: self)
            sidePanelShown = false
            sidePanel = nil
        }
        sidePanelReturns(to: tab)
    }

    /// The switch in Settings > Extensions has moved for an extension: a
    /// panel bound to the tab in front comes back if it may be seen there
    /// now, and the window draws again for one let through or held back.
    /// `sidePanelHeld` is worked out, not kept, so every other way a tab
    /// comes to the front is right without knowing about the panel.
    func sidePanelPrivacyChanged() {
        if let active { sidePanelReturns(to: active) }
        objectWillChange.send()
    }

    /// A panel bound to this tab and not up: back, if this tab is one its
    /// extension may see.
    private func sidePanelReturns(to tab: Tab) {
        guard #available(macOS 15.4, *), sidePanel == nil,
              case .page(let id, let url, _)? = SidePanelPages.shared.bound(to: tab.id, in: self),
              let context = Extensions.of(profileID).contexts[id]
        else { return }
        showSidePanel(context, url: url, for: tab.id)
    }

    /// The panel is up and held back beside a private page: one of the
    /// pages on screen is a private tab, and its extension hasn't been let
    /// into private tabs. The window gives the panel's room to the page
    /// meanwhile, and the page in the panel is kept, so it comes back as
    /// you left it on a page the extension may see. An extension gone while
    /// its panel is up is held back too, having nothing left to say it may
    /// be there.
    var sidePanelHeld: Bool {
        guard case .page(let id, _, _) = sidePanel, panelPanes().contains(where: { $0.shy })
        else { return false }
        guard #available(macOS 15.4, *), let context = Extensions.of(profileID).contexts[id] else { return true }
        return Browser.holdsPanel(shy: true, letIn: context.hasAccessToPrivateData)
    }

    /// The decision itself, away from a window: a private page on screen and
    /// an extension not let into private tabs hold its panel back.
    static func holdsPanel(shy: Bool, letIn: Bool) -> Bool { shy && !letIn }

    /// Whether this extension's panel is held back from the pages in front.
    @available(macOS 15.4, *)
    func holdsPanel(of context: WKWebExtensionContext, for tab: Tab.ID? = nil) -> Bool {
        Browser.holdsPanel(shy: panelPanes(tab).contains { $0.shy }, letIn: context.hasAccessToPrivateData)
    }

    /// The pages a panel sits beside: the tab it was opened for, else the
    /// one in front, and in Split View the other half of its pair, since
    /// the panel stands beside both at once. A pair holds two tabs of the
    /// same kind today (`canSplit` asks for `first.shy == second.shy`), so
    /// the pair's half says nothing the tab in front hasn't already said;
    /// it is written on what is on screen rather than on that rule holding.
    /// `split(for:)` answers nothing while Split View is off, where a kept
    /// pair shows one page as any other tab does.
    private func panelPanes(_ tab: Tab.ID? = nil) -> [Tab] {
        guard let here = tabs.first(where: { $0.id == (tab ?? activeID) }) else { return [] }
        guard let pair = split(for: here) else { return [here] }
        return [here] + tabs.filter { pair.contains($0.id) && $0.id != here.id }
    }
}

// MARK: - the keys

extension SidePanelPages {
    /// The panel's page takes the keys only from a hand: a click in it, or
    /// Tab walking into it, which AppKit hands it. WebKit also asks for them
    /// itself as a page arrives (PageClientImpl::makeFirstResponder), and
    /// every load in the panel took them from the tab beside it, its page
    /// told it had lost them (a blur) while you were scrolling it, which may
    /// be what sent Facebook's and Reddit's feeds back to the top (idea
    /// 1432). WebKit's own switch turns that ask off; where it is gone, the
    /// panel is as before.
    static func leaveKeys(_ web: WKWebView) {
        let suppress = NSSelectorFromString("_setShouldSuppressFirstResponderChanges:")
        guard web.responds(to: suppress) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(web.method(for: suppress), to: Setter.self)(web, suppress, true)
    }
}

// MARK: - the extension's page

/// Each window's panel page, and the panels bound to its tabs.
@MainActor
final class SidePanelPages: NSObject {
    static let shared = SidePanelPages()

    private final class Page {
        let web: WKWebView
        let delegate: NSObject
        /// The extension it is a page of, and the address it was opened on;
        /// nil for a website's.
        let owner: String?
        let first: URL?
        init(web: WKWebView, delegate: NSObject, owner: String? = nil, first: URL? = nil) {
            self.web = web; self.delegate = delegate; self.owner = owner; self.first = first
        }
    }
    private var pages: [ObjectIdentifier: Page] = [:]
    private var bound: [ObjectIdentifier: [Tab.ID: SidePanelContent]] = [:]
    /// A tab's own panel while another tab is in front: kept alive, as
    /// Chrome keeps it, and put back as it was when its tab is (idea 643).
    /// Claude's came back cold on every return, and now and then blank.
    /// At most `keeps` per window, the one left longest ago let go first.
    private var parked: [ObjectIdentifier: [(tab: Tab.ID, page: Page)]] = [:]
    static let keeps = 4

    /// Each window's website, kept after the panel closed on it.
    private var kept: [ObjectIdentifier: Page] = [:]

    /// The page up in this window's panel, for SidePanelView and the bench.
    func web(in browser: Browser) -> WKWebView? { pages[ObjectIdentifier(browser)]?.web }

    /// Website panels follow the page frame rate. Extension panels use their own configuration.
    var siteViews: [WKWebView] {
        pages.values.compactMap { $0.owner == nil ? $0.web : nil } + kept.values.map(\.web)
    }

    /// A website's page that arrived (committed) in this window's panel: what
    /// its line names, what goes to a tab and what follows a space switch.
    /// Not where it is only on its way to.
    func siteArrived(in browser: Browser) -> URL? {
        (pages[ObjectIdentifier(browser)]?.delegate as? SitePanelDelegate)?.arrived
    }

    fileprivate func siteDelegate(in browser: Browser) -> SitePanelDelegate? {
        pages[ObjectIdentifier(browser)]?.delegate as? SitePanelDelegate
    }

    /// For the bench: the website's page as its line shows it, and how often
    /// it was made again after a crash.
    func siteReport(in browser: Browser) -> [String: Any] {
        guard let delegate = siteDelegate(in: browser) else { return [:] }
        return ["arrived": delegate.arrived?.absoluteString ?? "", "line": SiteLine.Seen.name(delegate.arrived),
                "reloads": delegate.reloads, "gaveUp": delegate.gaveUp]
    }

    /// For the bench: WebKit's word that the page's process is gone, as a
    /// crash gives it.
    func siteCrashed(in browser: Browser) {
        guard let page = pages[ObjectIdentifier(browser)], let delegate = page.delegate as? SitePanelDelegate else { return }
        delegate.webViewWebContentProcessDidTerminate(page.web)
    }

    @available(macOS 15.4, *)
    func load(_ url: URL, from context: WKWebExtensionContext, in browser: Browser, for tab: Tab.ID? = nil) -> Bool {
        let key = ObjectIdentifier(browser)
        // The same page already up: left as it is.
        if let page = pages[key], page.web.url == url { return true }
        // This tab's own panel, kept while another tab was in front.
        if let tab, let index = parked[key]?.firstIndex(where: { $0.tab == tab }) {
            let kept = parked[key]!.remove(at: index).page
            if kept.owner == context.uniqueIdentifier, kept.first == url {
                drop(in: browser)
                pages[key] = kept
                return true
            }
            close(kept)
        }
        drop(in: browser)
        guard let configuration = context.webViewConfiguration else { return false }
        ExtensionSandbox.attach(configuration, for: context)
        // No window opens from the panel without a click.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 380, height: 600), configuration: configuration)
        let delegate = PanelDelegate(browser: browser, base: context.baseURL, first: url)
        web.navigationDelegate = delegate
        web.uiDelegate = delegate
        web.allowsMagnification = true
        if #available(macOS 13.3, *) { web.isInspectable = true }
        SidePanelPages.holdForFirstFrame(web)
        SidePanelPages.leaveKeys(web)
        web.load(URLRequest(url: url))
        pages[key] = Page(web: web, delegate: delegate, owner: context.uniqueIdentifier, first: url)
        return true
    }

    /// The tab's own panel, its tab no longer in front: out of the window
    /// and kept, page and all, for when the tab comes back.
    func park(_ tab: Tab.ID, in browser: Browser) {
        let key = ObjectIdentifier(browser)
        guard let page = pages.removeValue(forKey: key) else { return }
        guard page.owner != nil else { return close(page) }
        page.web.removeFromSuperview()
        var kept = (parked[key] ?? []).filter { old in
            guard old.tab == tab else { return true }
            close(old.page)
            return false
        }
        kept.append((tab, page))
        while kept.count > Self.keeps { close(kept.removeFirst().page) }
        parked[key] = kept
    }

    /// How many tabs' panels this window keeps behind, for the bench.
    func parkedCount(in browser: Browser) -> Int { parked[ObjectIdentifier(browser)]?.count ?? 0 }

    /// The panel closed on a website: its page out of the window and kept,
    /// silent. Where it was, or nil for one not worth keeping: it never
    /// arrived, or keeps crashing.
    func keepSite(in browser: Browser) -> URL? {
        let key = ObjectIdentifier(browser)
        guard let page = pages[key], let delegate = page.delegate as? SitePanelDelegate,
              let arrived = delegate.arrived, !delegate.gaveUp else { return nil }
        pages[key] = nil
        // Paused first, so nothing plays by itself once it is back.
        // Empty handlers, not nil: see Tab.discard (#1031).
        page.web.pauseAllMediaPlayback {}
        page.web.setAllMediaPlaybackSuspended(true) {}
        page.web.closeAllMediaPresentations {}
        page.web.removeFromSuperview()
        kept[key] = page
        return arrived
    }

    /// The kept website back in the panel, and where it is: only with the
    /// sign-ins it had, and on `url`'s site if given.
    func resumeSite(on url: URL?, in browser: Browser) -> URL? {
        let key = ObjectIdentifier(browser)
        guard let page = kept[key], let arrived = (page.delegate as? SitePanelDelegate)?.arrived,
              page.web.configuration.websiteDataStore === browser.panelStore(browser.spaceID),
              url == nil || PanelSites.same(arrived, as: url)
        else { return nil }
        kept[key] = nil
        drop(in: browser)
        page.web.setAllMediaPlaybackSuspended(false) {}
        pages[key] = page
        return arrived
    }

    /// The website a window keeps behind.
    func keptSite(in browser: Browser) -> WKWebView? { kept[ObjectIdentifier(browser)]?.web }

    func dropKept(in browser: Browser) {
        kept.removeValue(forKey: ObjectIdentifier(browser)).map(close)
    }

    /// Every window's: memory is short.
    func dropKept() {
        kept.values.forEach(close)
        kept = [:]
    }

    /// The setting off, sites or history cleared, a space deleted or its
    /// sign-ins changed: no closed page stays behind, nor its address. Every
    /// window's, being rare.
    func forgetKept() {
        dropKept()
        Shared.prefs.panelLast = [:]
    }

    private func close(_ page: Page) {
        page.web.stopLoading()
        page.web.navigationDelegate = nil
        page.web.uiDelegate = nil
        page.web.removeFromSuperview()
    }

    /// A website, in a page made as a tab's is in `space` (Web.configuration):
    /// its store, its user agent, extensions where tabs have them. Never a
    /// private tab's store. No window opens from it without a click.
    func loadSite(_ url: URL, space: UUID, in browser: Browser) {
        drop(in: browser)
        dropKept(in: browser)
        // The window's profile's store for that space: signed in where
        // this window's tabs are, never another profile's.
        Store.network()
        let configuration = Web.configuration(space: space, store: browser.panelStore(space))
        FrameRate.apply(to: configuration.preferences)
        SpeedChanges.apply(to: configuration.preferences)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let make = { WKWebView(frame: NSRect(x: 0, y: 0, width: 380, height: 600), configuration: configuration) }
        let web = if #available(macOS 15.4, *) { Extensions.page(configuration, make) } else { make() }
        let delegate = SitePanelDelegate(browser: browser)
        delegate.watch(web)
        web.navigationDelegate = delegate
        web.uiDelegate = delegate
        web.allowsMagnification = true
        web.allowsBackForwardNavigationGestures = true
        // The Web Inspector as for a tab, by the same rule (Web.inspectable).
        Web.inspectable(web)
        SidePanelPages.holdForFirstFrame(web)
        SidePanelPages.leaveKeys(web)
        // The blocker, as on a tab's page (Tab.build): its lists and your
        // own filters, on or off for the site it opens on (#2660). Left
        // out, the panel loaded what every tab blocked.
        Shield.shared.protect(web.configuration.userContentController)
        Shield.shared.tune(web.configuration.userContentController, for: browser.curtain.host(of: url))
        web.load(URLRequest(url: url))
        pages[ObjectIdentifier(browser)] = Page(web: web, delegate: delegate)
    }

    /// A web view that has never drawn is opaque white: in dark mode the
    /// panel flashed it on opening, before its page came (idea 467). Unseen,
    /// over the panel's own ground, until WebKit says the page has drawn
    /// something (firstFrame), as a tab's page is (PageView.holdForFirstFrame).
    static func holdForFirstFrame(_ web: WKWebView) {
        let observe = NSSelectorFromString("_setObservedRenderingProgressEvents:")
        guard web.responds(to: observe) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(web.method(for: observe), to: Setter.self)(web, observe, PageView.firstFrame)
        web.alphaValue = 0
    }

    /// The panel's page has drawn, or is done: in, quickly.
    static func showFirstFrame(_ web: WKWebView) {
        guard web.alphaValue < 1 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.seconds(PageView.fadeIn)
            web.animator().alphaValue = 1
        }
    }

    func drop(in browser: Browser) {
        guard let page = pages.removeValue(forKey: ObjectIdentifier(browser)) else { return }
        close(page)
    }

    func bind(_ content: SidePanelContent, to tab: Tab.ID, in browser: Browser) {
        bound[ObjectIdentifier(browser), default: [:]][tab] = content
    }

    /// The tab's panel is done with (closed, the tab gone): its kept page too.
    func unbind(_ tab: Tab.ID, in browser: Browser) {
        let key = ObjectIdentifier(browser)
        bound[key]?[tab] = nil
        parked[key] = parked[key]?.filter { kept in
            guard kept.tab == tab else { return true }
            close(kept.page)
            return false
        }
    }

    func bound(to tab: Tab.ID, in browser: Browser) -> SidePanelContent? {
        bound[ObjectIdentifier(browser)]?[tab]
    }

    /// A window gone for good: none of its tabs will bring a panel back.
    func forget(in browser: Browser) {
        dropKept(in: browser)
        bound[ObjectIdentifier(browser)] = nil
        parked.removeValue(forKey: ObjectIdentifier(browser))?.forEach { close($0.page) }
    }

    /// An extension gone: its panels with it.
    func forget(_ id: String, in browsers: [Browser]) {
        for browser in browsers {
            if case .page(let shown, _, _) = browser.sidePanel, shown == id { browser.closeSidePanel() }
            bound[ObjectIdentifier(browser)] = bound[ObjectIdentifier(browser)]?.filter {
                if case .page(let owner, _, _) = $0.value { return owner != id }
                return true
            }
            parked[ObjectIdentifier(browser)] = parked[ObjectIdentifier(browser)]?.filter { kept in
                guard kept.page.owner == id else { return true }
                close(kept.page)
                return false
            }
        }
    }
}

/// A website in the panel: its own pages stay in it, a window it opens goes
/// to a tab, only on a click, and nothing but the web loads in it. It never
/// gets the camera, the microphone or the screen: it stays beside every tab,
/// so nobody could tell which page is listening.
@MainActor
private final class SitePanelDelegate: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    weak var browser: Browser?
    init(browser: Browser) { self.browser = browser }
    /// Closed and kept out of sight: it opens nothing, and a crash ends it.
    private func isKept(_ web: WKWebView) -> Bool {
        browser.map { SidePanelPages.shared.keptSite(in: $0) === web } ?? false
    }

    /// The window, for a page that asks its size: a site in the panel reads
    /// it as a tab's page does (see Browser.windowFrame, #666).
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    func webView(_ webView: WKWebView, getWindowFrameWithCompletionHandler done: @escaping (CGRect) -> Void) {
        done(browser?.windowFrame(for: webView) ?? webView.window?.frame ?? .zero)
    }

    /// The page that arrived: set when a main-frame navigation commits, and
    /// as the address moves inside the same site (a link the page handles
    /// itself, history.pushState). A page only asked for, or on its way,
    /// leaves it as it was, so the line never names a site not yet there.
    @Published private(set) var arrived: URL?
    private var watching: NSKeyValueObservation?

    private var styleChanges: AnyCancellable?
    private var styleScript: WKUserScript?
    private var refreshStyleOnCommit = false

    func watch(_ web: WKWebView) {
        styleChanges = SiteStyles.shared.changed.sink { [weak self, weak web] host in
            guard let self, let web, let here = SiteStyles.host(of: arrived),
                  host == nil || host == here else { return }
            if web.isLoading { refreshStyleOnCommit = true }
            applyStyle(to: web, host: here)
        }
        watching = web.observe(\.url, options: [.new]) { [weak self] web, _ in
            let now = web.url
            DispatchQueue.main.async {
                guard let self, let now, let was = self.arrived, Self.sameSite(now, was) else { return }
                self.arrived = now
            }
        }
    }

    static func sameSite(_ a: URL, _ b: URL) -> Bool {
        a.scheme?.lowercased() == b.scheme?.lowercased() && a.host()?.lowercased() == b.host()?.lowercased() && a.port == b.port
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        arrived = webView.url
        // Back and Forward can restore an old document without running its
        // start scripts. Pick up edits made while it was away.
        if refreshStyleOnCommit, let host = SiteStyles.host(of: arrived) {
            applyStyle(to: webView, host: host)
        }
        refreshStyleOnCommit = false
        let site = SiteStyles.host(of: arrived)
        SiteFonts.hand(SiteStyles.shared.css(on: site), of: site, to: webView)
    }

    private func applyStyle(to web: WKWebView, host: String) {
        let css = SiteStyles.shared.css(on: host) ?? ""
        web.callInSearch(Self.onSite(SiteStyles.live), arguments: ["host": host, "css": css])
        SiteFonts.hand(css, of: host, to: web)
    }

    /// Check the document itself too: a redirect or a live edit can race a load.
    private static func onSite(_ body: String) -> String {
        """
        if ((location.protocol === 'https:' || location.protocol === 'http:') &&
            location.hostname.toLowerCase().replace(/^www[.]/, '') === host) {
            \(body)
        }
        """
    }

    private func prepareStyle(for url: URL?, in web: WKWebView) {
        let host = SiteStyles.host(of: url)
        let css = SiteStyles.shared.css(on: host)
        guard styleScript != nil || css != nil else { return }
        let controller = web.configuration.userContentController
        if let styleScript {
            let keep = controller.userScripts.filter { $0 !== styleScript }
            controller.removeAllUserScripts()
            keep.forEach(controller.addUserScript)
            self.styleScript = nil
        }
        guard let host, let css else { return }
        let source = "(function(host) { \(Self.onSite(SiteStyles.script(css))) })(\(SiteStyles.literal(host)));"
        let script = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Web.world)
        styleScript = script
        controller.addUserScript(script)
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        prepareStyle(for: webView.url, in: webView)
    }

    @objc(_webView:renderingProgressDidChange:)
    func webView(_ webView: WKWebView, renderingProgressDidChange events: UInt) {
        if events & PageView.firstFrame != 0 { SidePanelPages.showFirstFrame(webView) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        SidePanelPages.showFirstFrame(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        SidePanelPages.showFirstFrame(webView)
    }

    /// Match the document that will load, including the last hop of a redirect.
    /// A subframe must not replace the main page's set. The scripts themselves
    /// still check each frame's address and run in their usual content world.
    private var pageScripts: [WKUserScript] = []

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.canShowMIMEType else { return decisionHandler(.cancel) }
        if navigationResponse.isForMainFrame {
            updateScripts(in: webView, for: navigationResponse.response.url)
        }
        decisionHandler(.allow)
    }

    private func updateScripts(in web: WKWebView, for url: URL?) {
        var next = UserScripts.shared.scripts(for: url)
        // Your filters' answers for this site, as a tab's page gets them
        // (Tab's scripts, Shield.responseScript).
        if let shield = Shield.shared.responseScript(for: url, in: web) { next.append(shield) }
        guard !pageScripts.elementsEqual(next, by: ===) else { return }
        let controller = web.configuration.userContentController
        if !pageScripts.isEmpty {
            // WebKit removes scripts in bulk. Keep anything the panel did not install here.
            let old = Set(pageScripts.map(ObjectIdentifier.init))
            let keep = controller.userScripts.filter { !old.contains(ObjectIdentifier($0)) }
            controller.removeAllUserScripts()
            keep.forEach(controller.addUserScript)
        }
        next.forEach(controller.addUserScript)
        pageScripts = next
    }

    /// Crashes in a row: the page is made again twice a minute at most, then
    /// left as it is (the panel's line still closes it or opens it in a tab).
    private var crashes = CrashCount()

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if navigationAction.shouldPerformDownload { return decisionHandler(.cancel, preferences) }
        guard navigationAction.targetFrame?.isMainFrame == true else { return decisionHandler(.allow, preferences) }
        let url = navigationAction.request.url
        guard PanelSites.allowed(url) || url?.scheme?.lowercased() == "about" else { return decisionHandler(.cancel, preferences) }
        refreshStyleOnCommit = navigationAction.navigationType == .backForward
        prepareStyle(for: url, in: webView)
        // The blocker on or off for where it is going, a site paused in
        // its card as well, as for a tab (Browser's decidePolicyFor).
        if let browser {
            Shield.shared.tune(webView.configuration.userContentController, for: browser.curtain.host(of: url))
        }
        // Settings › Privacy › Tell sites not to sell or share your data,
        // as for a tab: from this navigation, a switch moved since included
        // (#2666). A store that keeps nothing always has it, as private tabs.
        PrivacySignal.apply(to: preferences, shy: !webView.configuration.websiteDataStore.isPersistent)
        decisionHandler(.allow, preferences)
    }

    /// A link to a new window: a tab, after a click in the panel.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if !isKept(webView), PanelSites.allowed(navigationAction.request.url), let url = navigationAction.request.url {
            browser?.open(url, foreground: true)
        }
        return nil
    }

    /// No camera, no microphone.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    /// No screen sharing: answered here, as no (0), so WebKit never shows
    /// its picker for the panel.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func displayCapture(_ web: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo, systemAudio: Bool,
                        decisionHandler: @escaping (Int) -> Void) {
        decisionHandler(0)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let browser, isKept(webView) { return SidePanelPages.shared.dropKept(in: browser) }
        guard crashes.another() else { return }
        reloads += 1
        webView.reload()
    }

    /// How many times the page was made again, for the bench.
    private(set) var reloads = 0
    var gaveUp: Bool { crashes.gaveUp }
}

/// The panel page's own delegate: a link it opens elsewhere goes to a tab,
/// its camera and microphone are asked for as any extension page's are, and
/// recording the screen is Search's own call only (see ExtensionCapture).
@MainActor
private final class PanelDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var browser: Browser?
    /// The extension's own pages, the only ones the panel itself shows.
    let base: URL
    /// The touch a tab was last opened for: one click, one tab, whatever a
    /// script does with it in the second after.
    private var usedTouch: Date?
    /// The page the panel was opened on, a tab's if it fails to load.
    let first: URL
    /// The first page came up: a failure after it is the page's own.
    private var loaded = false
    init(browser: Browser, base: URL, first: URL) { self.browser = browser; self.base = base; self.first = first }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        SidePanelPages.showFirstFrame(webView)
    }

    @objc(_webView:renderingProgressDidChange:)
    func webView(_ webView: WKWebView, renderingProgressDidChange events: UInt) {
        if events & PageView.firstFrame != 0 { SidePanelPages.showFirstFrame(webView) }
    }

    /// A frame of the page's that can't work in the panel here, as its
    /// response arrives: the page is told what the site would tell it, and
    /// shows what it shows without that frame (PanelFrameFallback). Every
    /// other answer is WebKit's default.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.isForMainFrame, let script = PanelFrameFallback.script(for: navigationResponse.response.url) {
            webView.evaluateJavaScript(script) { _, _ in }
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    /// The panel's page never came up (a missing file, a page WebKit
    /// refuses): it opens as a tab instead, as it did before the panel.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fellThrough(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fellThrough(error)
    }

    private func fellThrough(_ error: Error) {
        // Cancelled is the panel's own doing (a link sent to a tab, a
        // download refused), not a page that failed.
        guard !loaded, (error as NSError).code != NSURLErrorCancelled,
              (error as NSError).code != 102 // WebKitErrorFrameLoadInterruptedByPolicyChange
        else { return }
        loaded = true
        // After WebKit's turn: this delegate goes with the page it drops.
        let url = first
        DispatchQueue.main.async { [weak browser] in browser?.sidePanelFailed(url) }
    }

    /// Its web process gone: the page is made again where it was.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if loaded { webView.reload() } else { fellThrough(NSError(domain: "Search", code: 1)) }
    }

    /// The same rule as tabs.create and a popup's links: never a file on
    /// this Mac, never javascript:.
    private func openInTab(_ url: URL?) {
        guard #available(macOS 15.4, *), let url, (try? Extensions.mayOpen(url)) != nil, let browser else { return }
        browser.open(url, foreground: true)
    }

    /// One of this extension's pages.
    private func own(_ url: URL) -> Bool {
        url.scheme?.lowercased() == base.scheme?.lowercased() && url.host?.lowercased() == base.host?.lowercased()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        openInTab(navigationAction.request.url)
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard let browser else { return decisionHandler(.deny) }
        browser.askedForCapture(webView, origin: origin, frame: frame, type: type, decisionHandler: decisionHandler)
    }

    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func displayCapture(_ web: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo, systemAudio: Bool,
                        decisionHandler: @escaping (Int) -> Void) {
        if #available(macOS 15.4, *) { decisionHandler(ExtensionCapture.shared.displayDecision(for: web)) } else { decisionHandler(0) }
    }

    /// navigator.permissions for the camera or microphone: what was answered
    /// for the extension (Browser.extensionPermission, #2122).
    @objc(_webView:queryPermission:forOrigin:completionHandler:)
    func webView(_ webView: WKWebView, queryPermission name: String, forOrigin origin: WKSecurityOrigin,
                 completionHandler: @escaping (WKPermissionDecision) -> Void) {
        completionHandler(Browser.extensionPermission(name, origin: origin, in: webView))
    }

    /// A download the panel starts is the browser's, as from any page. The
    /// panel itself only ever shows the extension's own pages: it has no
    /// address to read, and stays beside every tab, so a website in it would
    /// be a page nobody can tell the address of. A site the panel goes to
    /// opens in a tab instead. Frames inside the page are the page's business
    /// (ChatGPT's and Claude's panels show their site in one).
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { return decisionHandler(.cancel) }
        guard navigationAction.targetFrame?.isMainFrame == true, let url = navigationAction.request.url else {
            return decisionHandler(.allow)
        }
        if own(url) { return decisionHandler(.allow) }
        // A blank document, only as the extension's own page asks for one.
        if url.scheme?.lowercased() == "about",
           let from = navigationAction.sourceFrame.request.url, own(from) {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        // Into a tab only for a link followed or a form sent by a hand: a
        // real click or key in the panel this last second (a script's own
        // element.click() counts as a link too). A page setting `location`
        // over and over by itself would otherwise fill the window with tabs.
        guard #available(macOS 15.4, *), [.linkActivated, .formSubmitted].contains(navigationAction.navigationType),
              let browser, let touch = base.host.flatMap({ Extensions.touched[Extensions.of(browser.profileID).scoped($0)] }),
              Date().timeIntervalSince(touch) < 1, touch != usedTouch
        else { return }
        usedTouch = touch
        openInTab(url)
    }
}

/// Frames an extension's panel shows that can't work in Search, and what
/// the extension does without them.
///
/// Claude in Chrome (idea 686): for paid accounts its panel is claude.ai
/// itself, /cic/new in a frame, signed in by claude.ai's own session
/// cookies. Those are SameSite=Lax, and WebKit counts a frame in an
/// extension's page as another site, so it sends them none (Chrome counts
/// a site the extension may reach as the same site). The frame is signed
/// out, sends the panel nothing and stays empty; and the panel's own call
/// to claude.ai, which Search signs in (ExtensionFetch), says you are
/// signed in, so it never shows its "can't load" page either: a blank
/// panel. Claude's panel has its own way out, for a claude.ai that can't
/// host it there: claude.ai posts `cic_sidepanel_cowork_unavailable`, and
/// the panel shows the chat it had before, which runs on the extension's
/// own sign-in. That message is what the panel is given here, as the frame
/// starts, before it has shown anything. Drop this once WebKit sends a
/// frame in an extension's page its site's Lax cookies.
enum PanelFrameFallback {
    /// claude.ai's hosts, as Claude's panel accepts its messages from them.
    static let claudeHosts = ["claude.ai", "preview.claude.ai"]

    /// Test runs can add a local stand-in for claude.ai
    /// (`test.claudeHosts` in the test settings), so a fixture extension
    /// can be checked without claude.ai.
    static var claudeHostsThisRun: [String] {
        guard Store.testing else { return claudeHosts }
        return claudeHosts + (Store.settings.stringArray(forKey: "test.claudeHosts") ?? [])
    }

    /// What to run in the panel's page for a frame of it loading `url`:
    /// nil for every frame but Claude's panel on claude.ai.
    static func script(for url: URL?, hosts: [String] = claudeHostsThisRun) -> String? {
        guard let url, let host = url.host?.lowercased(), hosts.contains(host),
              url.path == "/cic" || url.path.hasPrefix("/cic/")
        else { return nil }
        let local = !claudeHosts.contains(host)
        // Its listener takes claude.ai's origin only; a stand-in's https.
        guard url.scheme?.lowercased() == "https" || local else { return nil }
        return """
        window.dispatchEvent(new MessageEvent("message", { origin: "https://claude.ai", \
        data: { type: "cic_sidepanel_cowork_unavailable" } }));
        """
    }
}

// MARK: - what the card shows

/// What is in the side panel, filling the card the window gives it.
struct SidePanelView: View {
    @ObservedObject var browser: Browser
    /// A toolbar of its own this tall in place of its line (SidePanelToolbar).
    var head: CGFloat = 0

    var body: some View {
        switch browser.sidePanel {
        case .page where head > 0, .site where head > 0:
            VStack(spacing: 0) {
                // Its own toolbar for each page made, watching that page.
                let web = SidePanelPages.shared.web(in: browser)
                SidePanelToolbar(browser: browser, web: web, height: head)
                    .id(web.map(ObjectIdentifier.init))
                Rectangle().fill(Palette.hairline).frame(height: 1)
                PanelPage(web: web)
            }
        case .page(let id, _, _):
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if #available(macOS 15.4, *), let icon = Extensions.of(browser.profileID).contexts[id]?.webExtension.icon(for: CGSize(width: 16, height: 16)) {
                        Image(nsImage: icon).resizable().interpolation(.high).frame(width: 14, height: 14)
                    }
                    Text(Browser.extensionName(id))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Rectangle().fill(Palette.hairline).frame(height: 1)
                PanelPage(web: SidePanelPages.shared.web(in: browser))
            }
        case .site:
            VStack(spacing: 0) {
                // Its own line for each page made: a new site's line
                // watches the new page, not the one let go.
                if let delegate = SidePanelPages.shared.siteDelegate(in: browser) {
                    SiteLine(browser: browser, delegate: delegate).id(ObjectIdentifier(delegate))
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
                PanelPage(web: SidePanelPages.shared.web(in: browser))
            }
        case .downloads:
            // As tall as the panel, as its list is in a tab.
            DownloadsPanel(browser: browser, loot: browser.loot, compact: true,
                           close: { browser.closeSidePanel() })
                .environment(\.asTab, true)
        case nil:
            Color.clear
        }
    }
}

/// A website's line above it in the panel: where it is, since it stays
/// beside every tab, then into a tab of its own, and close.
private struct SiteLine: View {
    @ObservedObject var browser: Browser
    @StateObject private var seen: Seen

    init(browser: Browser, delegate: SitePanelDelegate) {
        self.browser = browser
        _seen = StateObject(wrappedValue: Seen(delegate))
    }

    /// The address of the page that arrived, as it changes.
    @MainActor final class Seen: ObservableObject {
        @Published var host = ""
        private var watch: AnyCancellable?
        init(_ delegate: SitePanelDelegate) {
            host = Seen.name(delegate.arrived)
            watch = delegate.$arrived.receive(on: DispatchQueue.main).sink { [weak self] url in
                self?.host = Seen.name(url)
            }
        }
        nonisolated static func name(_ url: URL?) -> String {
            guard let url, let host = url.host() else { return "" }
            return Address.withoutWWW(host) + (url.scheme?.lowercased() == "http" ? " (not secure)" : "")
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(seen.host)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Door(icon: "arrow.up.forward.square", help: "Open in a Tab") { browser.sitePanelToTab() }
            Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// The page in the panel. It is handed the page itself, not the window:
/// SwiftUI only updates a representable whose values changed, and the window
/// stays the same object when another site (or the same one again, from
/// View › Side Panel) replaces the page. Holding the window, the holder kept
/// the page just let go, taken out of it, and the panel stayed white.
private struct PanelPage: NSViewRepresentable {
    let web: WKWebView?

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        place(in: holder)
        return holder
    }

    func updateNSView(_ holder: NSView, context: Context) { place(in: holder) }

    private func place(in holder: NSView) {
        guard let web else {
            holder.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        guard web.superview !== holder else { return }
        holder.subviews.forEach { $0.removeFromSuperview() }
        web.removeFromSuperview()
        web.frame = holder.bounds
        web.autoresizingMask = [.width, .height]
        holder.addSubview(web)
    }
}

/// The panel beside the page, on the side away from the column. With the
/// page as a card it is a card of its own after the same gap; edge to edge,
/// it meets the page at a hairline. The gap, or a strip along the hairline,
/// is its handle, with a small pill in the middle (see Grip): dragged, the panel is wider or narrower, kept within
/// reason and remembered; double-clicked, back to where it starts.
struct SidePanelBeside: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// On the left of the page, the column being on its right.
    let onLeft: Bool
    /// The page as a card, and so this one.
    let card: Bool
    /// As wide as it is drawn: the width asked for, or less in a narrow window.
    let width: CGFloat
    /// Its own toolbar's height, beside the page's (SidePanelToolbar);
    /// nought for the panel's usual line.
    var head: CGFloat = 0
    /// The width while the handle is held, nil once it is let go, for the
    /// window to draw the panel and the page at (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }

    @State private var start: CGFloat?
    /// The width while the handle is held. The setting is written once, when
    /// it is let go, as the column's is (see SideBar.edge).
    @State private var live: CGFloat?
    @State private var over = false

    var body: some View {
        HStack(spacing: 0) {
            if !onLeft { edge }
            SidePanelView(browser: browser, head: head)
                .background(Palette.ground)
                .modifier(CardEdge(on: card))
                .frame(width: width)
            if onLeft { edge }
        }
    }

    /// The card's gap, or the hairline, with the handle on it.
    @ViewBuilder private var edge: some View {
        if card {
            handle.frame(width: Metrics.cardGap)
        } else {
            Rectangle().fill(Palette.hairline).frame(width: 1)
                .overlay { handle.frame(width: 7) }
        }
    }

    /// The whole edge takes the pointer; a small pill in the middle of it
    /// shows under the pointer and while held (see Grip).
    private var handle: some View {
        EdgeGrip(lit: over || start != nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != over else { return }
                over = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let from = start ?? prefs.sidePanelWidth
                        if start == nil { start = from }
                        let moved = drag.translation.width
                        let wanted = from + (onLeft ? moved : -moved)
                        let kept = Preferences.sidePanelWidths
                        live = min(max(wanted, kept.lowerBound), kept.upperBound)
                        onDrag(live)
                    }
                    .onEnded { _ in
                        if let live { prefs.sidePanelWidth = live }
                        live = nil
                        start = nil
                        onDrag(nil)
                    }
            )
            // Double-click: back to where it starts.
            .onTapGesture(count: 2) { prefs.sidePanelWidth = Preferences.sidePanelStart }
            // Gone while held, the gesture never ends (see SideBar).
            .onDisappear {
                guard live != nil else { return }
                live = nil
                start = nil
                onDrag(nil)
            }
    }
}

/// The side panel's own toolbar, with Settings' toolbar for the page beside
/// the Side Panel and Show Side Panel's toolbar on: back, forward and reload
/// for the panel's page, and where it is, as tall as the page's toolbar
/// beside it so the two read as one row. A website's address can be typed
/// over, and it goes into a tab of its own from here; an extension's page
/// shows the extension's name instead. Close at the end, as on its line.
struct SidePanelToolbar: View {
    @ObservedObject var browser: Browser
    @StateObject private var nav: Nav
    let height: CGFloat
    @State private var typed = ""
    @FocusState private var typing: Bool

    init(browser: Browser, web: WKWebView?, height: CGFloat) {
        self.browser = browser
        self.height = height
        _nav = StateObject(wrappedValue: Nav(web))
    }

    /// The panel's page as it goes: where it is, and where it can go.
    @MainActor final class Nav: ObservableObject {
        let web: WKWebView?
        @Published var back = false
        @Published var forward = false
        @Published var loading = false
        @Published var url: URL?

        init(_ web: WKWebView?) {
            self.web = web
            guard let web else { return }
            web.publisher(for: \.canGoBack).receive(on: RunLoop.main).assign(to: &$back)
            web.publisher(for: \.canGoForward).receive(on: RunLoop.main).assign(to: &$forward)
            web.publisher(for: \.isLoading).receive(on: RunLoop.main).assign(to: &$loading)
            // A website's address is the page that arrived (committed), as
            // the panel's line names it: never one only on its way, which a
            // page could start and hold to pass for another site.
            if let site = web.navigationDelegate as? SitePanelDelegate {
                site.$arrived.receive(on: RunLoop.main).assign(to: &$url)
            } else {
                web.publisher(for: \.url).receive(on: RunLoop.main).assign(to: &$url)
            }
        }
    }

    private var isSite: Bool {
        if case .site = browser.sidePanel { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 4) {
            door("chevron.left", help: "Back", on: nav.back) { nav.web?.goBack() }
            door("chevron.right", help: "Forward", on: nav.forward) { nav.web?.goForward() }
            door(nav.loading ? "xmark" : "arrow.clockwise", help: nav.loading ? "Stop" : "Reload", on: nav.web != nil) {
                if nav.loading { nav.web?.stopLoading() } else { nav.web?.reload() }
            }
            where_
                .padding(.horizontal, 4)
            if isSite {
                Door(icon: "arrow.up.forward.square", help: "Open in a Tab") { browser.sitePanelToTab() }
            }
            Door(icon: "xmark", help: "Close") { browser.closeSidePanel() }
        }
        .padding(.horizontal, 8)
        .frame(height: height)
        .frame(maxWidth: .infinity)
        // A press beside the controls moves the window, as on the page's
        // toolbar beside it: the panel is at the window's top now.
        .background(DragStrip(reserved: .greatestFiniteMagnitude, band: 30))
    }

    private func door(_ icon: String, help: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Door(icon: icon, help: help, act: action)
            .disabled(!on)
            .opacity(on ? 1 : Helm.dimmed)
    }

    /// Where the panel's page is: a website's address, typed over to go
    /// elsewhere; an extension's name.
    @ViewBuilder private var where_: some View {
        switch browser.sidePanel {
        case .page(let id, _, _):
            HStack(spacing: 6) {
                if #available(macOS 15.4, *), let icon = Extensions.of(browser.profileID).contexts[id]?.webExtension.icon(for: CGSize(width: 16, height: 16)) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 14, height: 14)
                }
                Text(Browser.extensionName(id))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        default:
            ZStack(alignment: .leading) {
                TextField("Address", text: $typed)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .focused($typing)
                    .opacity(typing ? 1 : 0)
                    .onSubmit(go)
                    .onExitCommand { typing = false }
                // At rest, the site alone, cut at its start rather than its
                // end: a long host keeps the part that says whose it is in
                // sight, so paypal.com.evil.example never reads as paypal.com.
                if !typing {
                    Text(shown.isEmpty ? "Address" : shown)
                        .foregroundStyle(shown.isEmpty ? Color.secondary : Palette.ink)
                        .lineLimit(1)
                        .truncationMode(SidePanelToolbar.restTruncation)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { typing = true }
                }
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            // The whole address of the page that arrived to type over; let
            // go, nothing typed is kept.
            .onChange(of: typing) { _, now in typed = now ? SidePanelToolbar.editable(nav.url) : "" }
        }
    }

    /// How the site is cut at rest when it doesn't fit: at its start.
    static let restTruncation: Text.TruncationMode = .head

    /// The site alone, as the panel's line shows it.
    private var shown: String { SiteLine.Seen.name(nav.url) }

    /// What the field holds to type over: the whole address that arrived.
    static func editable(_ arrived: URL?) -> String { arrived?.absoluteString ?? "" }

    /// Where typed text takes the panel's page: a website only, never a
    /// script, a file, data or one of Search's own pages.
    static func target(_ typed: String) -> URL? {
        guard let url = Address.url(from: typed), PanelSites.allowed(url) else { return nil }
        return url
    }

    /// What was typed, if it is a website: the panel's page goes there.
    private func go() {
        guard let url = SidePanelToolbar.target(typed) else {
            NSSound.beep()
            return
        }
        nav.web?.load(URLRequest(url: url))
        typing = false
    }
}
