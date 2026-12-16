import SwiftUI
import WebKit

// A peek at a link, Arc's way: a modified click opens its page in a panel
// over the one you are reading, which stays where it was underneath. Escape,
// a click beside the panel or its cross puts away the one in front; its other
// button keeps it, as a tab beside this one, loaded as it is. A new window
// the peek's page opens on a click becomes another peek over it, the one
// under fanned down and left (see PeekLayer).
//
// Settings › General turns peeking off; Settings › Shortcuts chooses the
// click, Shift-click unless changed.
//
// The page is a tab of its own, only not in the row: keeping it is moving
// it there, with nothing loaded twice.
//
// A window keeps a peek on each of its tabs: the stack in front, and the ones
// waiting on their tabs (parkedPeeks), each shown again with its tab. With
// Peek stays with its tab turned off, only one is kept, as before.

extension Browser {
    /// Every peeked page the window keeps: the one in front and the pages
    /// under it, then those waiting on their tabs.
    var allPeekPages: [Tab] {
        parkedPeeks.values.flatMap { $0 } + peekBelow + [peekTab].compactMap { $0 }
    }

    /// Whether `tab` is a peek in front, or one of the pages under it.
    func isFrontPeek(_ tab: Tab) -> Bool { tab === peekTab || peekBelow.contains { $0 === tab } }

    /// The page a tab's peek badge shows: the top of its stack, in front or
    /// waiting on it while another tab is in front.
    func peekPage(for tab: Tab) -> Tab? {
        if peekFrom == tab.id { return peekTab }
        return parkedPeeks[tab.id]?.last
    }

    /// The peeked page a web view is, in front or waiting.
    func peekPage(of webView: WKWebView) -> Tab? {
        allPeekPages.first { $0.built === webView }
    }

    /// Shown. With Settings › Keyboard & Mouse › Peek stays with its tab on,
    /// only while the tab it was opened from is on screen: another tab
    /// hides it, and coming back shows it again. Off, another tab puts it
    /// away (see select), so a peek is always in front.
    var peekInFront: Bool {
        guard peekTab != nil else { return false }
        guard prefs.peekStays, let peekFrom else { return true }
        return visibleTabIDs.contains(peekFrom)
    }

    /// A peek hidden behind another tab (see peekInFront) is out of sight,
    /// so it plays and hears nothing: its video and sound wait, its camera
    /// and microphone are muted, and all of it goes on when it is in front
    /// again, with any question it asked meanwhile (see ask(from:)). A
    /// camera or microphone question already up for it is answered no:
    /// left over the tab in front, it would pass for that tab's. Told
    /// whenever the tab in front, the pairs, Split View or the setting
    /// changes.
    ///
    /// Only the peek in front plays: the pages under it are in sight at its
    /// edges, but they are not the page being read, and a video behind the
    /// one in front stays still until it comes forward.
    func followPeek() {
        guard let top = peekTab else { return }
        let inFront = peekInFront
        if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
        for page in peekBelow + [top] {
            let shown = inFront && page === top
            if let web = page.built {
                web.setAllMediaPlaybackSuspended(!shown) {}
                // A view out of its window goes on capturing (see Tab.close).
                // Search mutes capture nowhere else, so unmuting gives back
                // only what this took.
                let from: WKMediaCaptureState = shown ? .muted : .active
                let to: WKMediaCaptureState = shown ? .active : .muted
                if web.cameraCaptureState == from { web.setCameraCaptureState(to) {} }
                if web.microphoneCaptureState == from { web.setMicrophoneCaptureState(to) {} }
            }
            if !shown {
                settleCapture(for: page)
                if let web = page.built { cancelDisplay(for: web) }
            }
        }
        if !inFront { putAwayPeekField() }
        // Its page crashed while it was hidden (pageProcessEnded): back now.
        if inFront, top.stale { top.revive() }
        if inFront, let held = heldDialogs.removeValue(forKey: top.id) {
            DispatchQueue.main.async { held.forEach { $0.present() } }
        }
    }

    /// A modified click on a link, from a tab in the row or from the peek in
    /// front: over the page, or over the peek, as another peek on top.
    func peek(_ url: URL, from tab: Tab) {
        if !isFrontPeek(tab) { prepareForNewPeek(from: tab) }
        if tab.pin != nil, let host = url.host()?.lowercased() { tab.peeked = (Vault.registrable(host), Date()) }
        // On the window's space, as the other new tabs are, so a peek has the
        // same sign-ins as the tab it came from rather than the front
        // window's; a private tab's peek is private, with a store of its own.
        let page = Tab(shy: tab.shy,
                       configuration: Web.configuration(shy: tab.shy, space: spaceID))
        prepare(page)
        page.go(to: url)
        showPeek(page, over: tab)
    }

    /// A plain click in a pin, on a link to another site, with Settings ›
    /// Tabs › Open links from pins in a peek on: Arc's way, the link opens
    /// in a peek and the pin stays the page it was pinned for. Links within
    /// the site go as they always have, so moving about Gmail or Notion
    /// stays in the pin.
    func peeksFromPin(_ url: URL, in tab: Tab, on page: URL?) -> Bool {
        guard tab.pin != nil, !peekInFront else { return false }
        return Browser.pinWay(url, from: page, newWindow: false,
                              pinsPeek: prefs.pinsPeek, linksNewTab: prefs.pinLinksOpenTabs) == .peek
    }

    /// Where a plain click in a pin's page takes `url`.
    enum PinWay: Equatable {
        /// Loads in the pin, as any tab's link does.
        case stays
        /// A loose tab of its own (Links from pinned tabs open in a new tab).
        case tab
        /// The peek over the pin (Open links from pins in a peek).
        case peek
    }

    /// The one answer for every way a pin's link can go: a link in the
    /// page, the same click asked about again at a redirect (Google's
    /// /goto, t.co), and a new window the click asked for — a
    /// target="_blank" link or window.open, as all of X's links out are.
    /// `newWindow` is that last one. Links from pinned tabs open in a new
    /// tab, when on, outranks the peek on all of them: a new window was a
    /// peek before, the only way a pin's link still escaped the setting.
    static func pinWay(_ url: URL, from page: URL?, newWindow: Bool,
                       pinsPeek: Bool, linksNewTab: Bool) -> PinWay {
        if newWindow {
            if linksNewTab { return .tab }
            return pinsPeek && peekable(url) ? .peek : .tab
        }
        if linksNewTab { return leavesPin(url, from: page) ? .tab : .stays }
        guard pinsPeek, peekable(url),
              let there = url.host()?.lowercased(),
              let here = page?.host()?.lowercased()
        else { return .stays }
        return there != here && Vault.registrable(there) != Vault.registrable(here) ? .peek : .stays
    }

    /// Whether a click from a pin's page at `page` to `url` takes it to
    /// another page that belongs in a tab of its own, with Links from pinned
    /// tabs open in a new tab on: a web page, not the same one with another
    /// #fragment, and not a sign-in, which a site expects in the tab it
    /// started from (its own /login, accounts.google.com from Gmail).
    static func leavesPin(_ url: URL, from page: URL?) -> Bool {
        guard peekable(url), let host = url.host()?.lowercased() else { return false }
        if let page, var here = URLComponents(url: page, resolvingAgainstBaseURL: false),
           var there = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            here.fragment = nil
            there.fragment = nil
            if here.url == there.url { return false }
        }
        let signIn = ["login", "log-in", "log_in", "logon", "signin", "sign-in", "sign_in", "signon",
                      "logout", "log-out", "signout", "sign-out", "auth", "oauth", "oauth2", "sso", "saml", "authorize"]
        let first = host.split(separator: ".").first.map(String.init) ?? ""
        if signIn.contains(first) || ["accounts", "account", "id", "idp"].contains(first) { return false }
        let parts = url.path.lowercased().split(separator: "/").map(String.init)
        return !parts.contains { part in
            signIn.contains(part) || signIn.contains { part.hasPrefix($0 + ".") }
        }
    }

    /// What a pin may open in a peek: a web page, never about:blank, data:,
    /// blob: or anything else a page can name, which take the tab path.
    static func peekable(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }

    /// A new window a page asked for on a click, in the peek: built on the
    /// configuration WebKit hands over, whose view is given back to it, so
    /// the page loads into it and the one that asked keeps it as its
    /// opener. The click was checked before (see createWebViewWith). Asked
    /// from the peek in front, it opens as another peek over it rather than
    /// a tab the peek would cover; the stack keeps the tab in the row it was
    /// first opened from (see showPeek).
    func peekWindow(_ configuration: WKWebViewConfiguration, from tab: Tab, going url: URL) -> Tab {
        if !isFrontPeek(tab) { prepareForNewPeek(from: tab) }
        let page = Tab(shy: tab.shy, configuration: configuration)
        prepare(page)
        page.opener = tab.id
        page.setAddressOptimistically(url)
        if let host = url.host()?.lowercased() { tab.peeked = (Vault.registrable(host), Date()) }
        showPeek(page, over: tab)
        return page
    }

    /// The page up, over `tab`: the peek in front goes under it, and the
    /// stack moved down and left (see PeekLayer). Opened from a tab in the
    /// row, that tab is the one the whole stack belongs to; opened from a
    /// peek, the stack keeps the tab in the row it came from, so closing or
    /// leaving that tab still closes all of it.
    private func showPeek(_ page: Tab, over tab: Tab) {
        if !isFrontPeek(tab) { peekFrom = tab.id }
        // A field raised for the peek was about the page now going under it.
        putAwayPeekField()
        withAnimation(Motion.settle) {
            if let current = peekTab { peekBelow.append(current) }
            peekTab = page
        }
        // Not in the row, so extensions are told of it here (see openedAside),
        // once it is up: in front, it is its window's tab in front to them.
        if #available(macOS 15.4, *) { Extensions.of(profileID).openedAside(page) }
        // The page under it stops playing, and this one takes over: the
        // window's tab in front for extensions, media and questions.
        followPeek()
    }

    /// A pin's page going after a link it just peeked at, by script: Google's
    /// results do, when the click didn't take the page away by itself. The
    /// peek already has it, and the pin stays.
    func followsPeek(_ url: URL, in tab: Tab) -> Bool {
        guard prefs.pinsPeek, tab.pin != nil, let peeked = tab.peeked,
              Date().timeIntervalSince(peeked.at) < 3,
              let host = url.host()?.lowercased()
        else { return false }
        return Vault.registrable(host) == peeked.site
    }

    /// The field raised for the peek, if it is up, goes with the peek: left
    /// up, it would edit the tab that comes after it (see Browser.edit).
    private func putAwayPeekField() {
        guard editingPeek else { return }
        editing = false
        typed = ""
    }

    /// The stack in front put aside while its tab is left: its pages stay
    /// open and where they were, their video and sound waiting, for the tab
    /// to come back (see restorePeek). `notify` tells extensions the window's
    /// tab in front changed; off while another peek takes its place in the
    /// same breath.
    func parkPeek(notify: Bool = true) {
        guard let top = peekTab, let from = peekFrom else { return }
        let stack = peekBelow + [top]
        putAwayPeekField()
        peekPinch = 0
        peekFill = false
        for page in stack { quieten(page) }
        withAnimation(Motion.quick) {
            parkedPeeks[from] = stack
            peekBelow = []
            peekTab = nil
            peekFrom = nil
        }
        if notify, #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
    }

    /// A tab come back in front with a peek stack waiting on it: the stack
    /// shown again, where it was, its top in front (see parkPeek).
    func restorePeek(for id: Tab.ID) {
        guard let stack = parkedPeeks.removeValue(forKey: id), let top = stack.last else { return }
        withAnimation(Motion.quick) {
            peekBelow = Array(stack.dropLast())
            peekTab = top
            peekFrom = id
        }
    }

    /// The tab in front changed: the peek stack waiting on it comes back,
    /// and the one in front over another tab waits on its own, when it stays
    /// with its tab; turned off, that one goes (one peek at a time).
    func switchPeeks(to id: Tab.ID) {
        guard peekFrom != id, parkedPeeks[id] != nil else { return }
        guard prefs.peekStays else {
            closeParkedPeeks()
            return
        }
        if peekTab != nil { parkPeek(notify: false) }
        restorePeek(for: id)
    }

    /// Out of sight, a peeked page plays and hears nothing: its video and
    /// sound wait and its camera and microphone are muted, as a hidden
    /// peek's (see followPeek).
    private func quieten(_ page: Tab) {
        if let web = page.built {
            web.setAllMediaPlaybackSuspended(true) {}
            if web.cameraCaptureState == .active { web.setCameraCaptureState(.muted) {} }
            if web.microphoneCaptureState == .active { web.setMicrophoneCaptureState(.muted) {} }
        }
        settleCapture(for: page)
        if let web = page.built { cancelDisplay(for: web) }
    }

    /// The peeks out of the way before a new one opens over `tab`: the stack
    /// over this tab is replaced, one over another waits on its own tab (or
    /// goes, when it doesn't stay with it).
    private func prepareForNewPeek(from tab: Tab) {
        if peekTab != nil {
            if peekFrom == tab.id {
                closePeek()
            } else if prefs.peekStays {
                parkPeek()
            } else {
                closePeek()
            }
        }
        if let waiting = parkedPeeks.removeValue(forKey: tab.id) {
            for page in waiting { closePeekPage(page) }
        }
    }

    /// A peeked page let go for good: its questions, capture, any display,
    /// and the page itself. The panel's state is the caller's.
    func closePeekPage(_ page: Tab) {
        heldDialogs.removeValue(forKey: page.id)?.forEach { $0.dismiss() }
        dropCertificateAsks(for: page.id)
        settleCapture(for: page)
        if let web = page.built { cancelDisplay(for: web) }
        page.close()
    }

    /// A page in a waiting stack asked to close itself: it goes, and the
    /// stack closes over it.
    func removeParkedPeekPage(_ page: Tab) {
        for (id, stack) in parkedPeeks {
            guard let at = stack.firstIndex(where: { $0 === page }) else { continue }
            var left = stack
            left.remove(at: at)
            if left.isEmpty { parkedPeeks.removeValue(forKey: id) } else { parkedPeeks[id] = left }
            closePeekPage(page)
            if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
            return
        }
    }

    /// Every peek waiting on a tab, put away: another space, the window
    /// closing, or the setting turned off.
    func closeParkedPeeks() {
        guard !parkedPeeks.isEmpty else { return }
        let pages = parkedPeeks.values.flatMap { $0 }
        parkedPeeks.removeAll()
        for page in pages { closePeekPage(page) }
    }

    /// Every peek the window keeps: the one in front and those waiting.
    func closeAllPeeks() {
        closePeek()
        closeParkedPeeks()
    }

    /// A tab's peek stack, in front or waiting, goes with it.
    func closePeek(for tab: Tab) {
        if peekFrom == tab.id { closePeek() }
        if let waiting = parkedPeeks.removeValue(forKey: tab.id) {
            for page in waiting { closePeekPage(page) }
        }
    }

    /// Put away: the stack in front goes, and the page is back as it was.
    /// The cross, Escape and a click beside the panel put away only the one
    /// in front (see dismissPeek); this is for a tab closing, a space
    /// changing, or another peek opened from the row.
    func closePeek() {
        let pages = peekBelow + [peekTab].compactMap { $0 }
        guard !pages.isEmpty else { return }
        putAwayPeekField()
        peekPinch = 0
        peekFill = false
        withAnimation(Motion.quick) {
            peekBelow = []
            peekTab = nil
            peekFrom = nil
        }
        for page in pages { closePeekPage(page) }
        if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
    }

    /// The peek in front put away: the one under it comes forward, and with
    /// none left the page is back as it was. What Escape, the cross and a
    /// click beside the panel do.
    func dismissPeek() {
        guard let page = peekTab else { return }
        putAwayPeekField()
        peekPinch = 0
        peekFill = false
        withAnimation(Motion.quick) {
            if let under = peekBelow.popLast() {
                peekTab = under
            } else {
                peekTab = nil
                peekFrom = nil
            }
        }
        closePeekPage(page)
        if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
        // The page coming forward plays again, and its questions are asked.
        followPeek()
    }

    /// Its tab's page gone to another window, picked there (see
    /// Twins.takeLivePage): its whole peek stack goes with it, still open,
    /// in the order it was — as the tab is the same tab there. Not closed,
    /// so nothing in it loads again. A question up for one here is answered
    /// no, as hiding it answers one; an alert, confirm, prompt or file
    /// chooser it was holding back goes with it (handOverQuestions).
    func handOverPeek(for id: Tab.ID) -> [(page: Tab, held: [HeldQuestion])]? {
        let stack: [Tab]
        var wasInFront = false
        if peekFrom == id, let top = peekTab {
            stack = peekBelow + [top]
            wasInFront = true
            putAwayPeekField()
            peekPinch = 0
            peekFill = false
            peekBelow = []
            peekTab = nil
            peekFrom = nil
        } else if let waiting = parkedPeeks.removeValue(forKey: id) {
            stack = waiting
        } else {
            return nil
        }
        guard !stack.isEmpty else { return nil }
        var handed: [(page: Tab, held: [HeldQuestion])] = []
        for page in stack {
            dropCertificateAsks(for: page.id)
            settleCapture(for: page)
            if let web = page.built { cancelDisplay(for: web) }
            handed.append((page, handOverQuestions(for: page.id)))
        }
        if wasInFront {
            if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
        }
        return handed
    }

    /// The peek stack handed over with its tab's page (see handOverPeek),
    /// over that tab here: the ones another window had, in their order, over
    /// the tab they belonged to.
    func takePeek(_ pages: [(page: Tab, held: [HeldQuestion])], over tab: Tab) {
        guard !pages.isEmpty else { return }
        prepareForNewPeek(from: tab)
        for entry in pages {
            prepare(entry.page)
            takeQuestions(entry.held, for: entry.page.id)
        }
        peekBelow = pages.dropLast().map(\.page)
        peekTab = pages.last?.page
        peekFrom = tab.id
        if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
        followPeek()
    }

    /// A pinch spread past the line: the panel grows to the page's size,
    /// and once there it is the tab, in place — the zoom seen to its end.
    func openPeekGrown() {
        guard peekTab != nil, !peekFill else { return }
        if Motion.reduced {
            peekPinch = 0
            return keepPeek(instant: true)
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.92)) {
            peekFill = true
            peekPinch = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.peekFill else { return }
            self.keepPeek(instant: true)
        }
    }

    /// Kept: a tab beside the one it was opened from, and in front. With
    /// Split View on, `beside` keeps it in a pair with that page instead —
    /// the page and what it linked to, side by side.
    func keepPeek(beside: Bool = false, instant: Bool = false) {
        guard let page = peekTab else { return }
        // The tab it was opened from, which in a pair need not be the one
        // in front: kept, it goes beside that one, in its group.
        let from = peekFrom.flatMap { id in tabs.first { $0.id == id } } ?? active
        let place = placeForNew()
        // Kept from a grouped tab, it joins that group, as a link opened
        // from there does (see open).
        if prefs.usesTabGroups, !page.shy, let from { page.groupID = from.groupID }
        // Grown to the page already (a pinch, see openPeekGrown): it simply
        // becomes the tab, with no fade or shrink in between.
        var change = Transaction(animation: instant ? nil : Motion.quick)
        change.disablesAnimations = instant
        withTransaction(change) {
            peekTab = peekBelow.popLast()
            peekFill = false
            if peekTab == nil { peekFrom = nil }
        }
        if #available(macOS 15.4, *) { Extensions.of(profileID).peekChanged(in: self) }
        insert(page, at: place)
        if beside, prefs.splitView, let from, canJoin(page, beside: from) {
            pair(page, with: from, onLeft: false)
        } else {
            select(page)
        }
        // The peek under it, if any, is over the tab this one came from and
        // may have gone with the selection (see select); if it stays, it
        // plays again as the page in front of it has gone.
        followPeek()
    }
}

/// The peek over the page: the page dimmed around it, and the panels. A
/// peek opened from another sits over it, the one under moving down and
/// left as it goes back (see showPeek).
struct PeekLayer: View {
    @ObservedObject var browser: Browser

    var body: some View {
        let pages = browser.peekBelow + [browser.peekTab].compactMap { $0 }
        ZStack {
            if browser.peekInFront {
                // The dimming only fades. Grown and shrunk with the panel, its
                // edges travelled across the window as it came (Drice, 24 Sep 2026).
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture { browser.dismissPeek() }
                    .transition(.opacity)
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, tab in
                    let depth = pages.count - 1 - index
                    PeekPanel(browser: browser, tab: tab, depth: depth)
                        .id(tab.id)
                        .zIndex(Double(index))
                        // Only the one in front takes a click: the edges of
                        // the ones under are a way to put it away, as the
                        // dimmed page is.
                        .allowsHitTesting(depth == 0)
                        .accessibilityHidden(depth != 0)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
    }
}

/// The panel itself, in the middle of the page.
struct PeekPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    /// How far under the one in front it is: 0 in front, 1 the one just
    /// under it, and so on. Each goes a step down and left, a little
    /// smaller, so the stack reads as pages on top of each other.
    var depth: Int = 0

    /// Grown to the page it is about to become (Browser.peekFill), it wears
    /// the page's corners, so nothing changes when it becomes the tab.
    private var corner: CGFloat { browser.peekFill ? (browser.asCards ? Metrics.cardRadius : 0) : 12 }

    var body: some View {
        let step = CGFloat(min(depth, 4))
        GeometryReader { geo in
            ZStack {
                HStack(alignment: .top, spacing: 10) {
                    // Solid underneath, as the page in the window is (see
                    // Stage): until the page draws its first frame, the
                    // panel was only its border over the page behind.
                    Page(tab: tab)
                        .background(Palette.ground)
                        .overlay {
                            if !tab.painted && tab.failure == nil {
                                PeekSkeleton().transition(.opacity.animation(Motion.quick))
                            }
                            // A page that never came, or kept crashing, says
                            // so with Try again, as in a tab.
                            if let failure = tab.failure {
                                Trouble(message: failure, address: tab.failedAt ?? tab.address,
                                        back: tab.canGoBack ? { tab.back() } : nil) { tab.reload() }
                                    .transition(.opacity)
                            }
                        }
                        .animation(Motion.quick, value: tab.failure)
                        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: corner, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.25), radius: 30, y: 10)
                    if !browser.peekFill {
                        VStack(spacing: 8) {
                            Knob("xmark", help: "Close (esc)") { browser.dismissPeek() }
                            // ⌥ on it keeps the page beside this one, with Split
                            // View on, as the button under it does.
                            Knob("arrow.up.left.and.arrow.down.right", help: "Open as a tab (⌘O or ⌘↩)") {
                                browser.keepPeek(beside: NSEvent.modifierFlags.contains(.option))
                            }
                            if browser.prefs.splitView {
                                Knob("rectangle.split.2x1", help: "Keep beside this page (⌥⌘↩)") { browser.keepPeek(beside: true) }
                            }
                        }
                        // The ones under keep the room for the buttons, so
                        // their page is the same size as the one in front,
                        // but show none of them: they are not the page being
                        // read.
                        .opacity(depth == 0 ? 1 : 0)
                        .accessibilityHidden(depth != 0)
                    }
                }
                .frame(width: geo.size.width * (browser.peekFill ? 1 : 0.82), height: geo.size.height * (browser.peekFill ? 1 : 0.86))
                .offset(x: browser.peekFill ? 0 : 21 - step * 15,
                        y: browser.peekFill ? 0 : step * 15)
                .scaleEffect(browser.peekFill ? 1 : (1 + 0.04 * browser.peekPinch) * (1 - step * 0.02))
                .brightness(-0.02 * Double(step))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private struct Knob: View {
        let symbol: String
        let help: String
        let act: () -> Void
        @State private var hovering = false

        init(_ symbol: String, help: String, act: @escaping () -> Void) {
            self.symbol = symbol
            self.help = help
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 28, height: 28)
                    .background(hovering ? Palette.hover : Palette.ground, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(help)
            .onHover { hovering = $0 }
        }
    }
}

/// The peek's icon, worn by the tab it was opened from while it is open:
/// on a square's or a tile's corner, at the end of a row. The letter of
/// its site until the icon comes in.
struct PeekBadge: View {
    @ObservedObject var page: Tab
    var size: CGFloat = 16

    var body: some View {
        Mark(icon: page.icon, letter: page.monogram, size: size * 0.7)
            .frame(width: size, height: size)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
            .allowsHitTesting(false)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// What the peek shows until its page draws: the shape of a page — a bar
/// along the top, a heading, a picture, lines of text — in the faintest of
/// the window's own greys, with a light passing over it. Quick pages never
/// show it: it comes in only after a moment.
///
/// The light is moved by Core Animation: a perpetual SwiftUI animation lays
/// out the window every frame, even if the page never finishes loading.
/// Without motion, as the Mac's accessibility settings can ask, it is still.
struct PeekSkeleton: View {
    /// Unset in the app so the Mac's setting is read as the bones appear.
    var reducedMotion: Bool? = nil

    /// The light: a step above the shapes' grey toward the ground in light,
    /// and away from it in dark, so it reads as a sheen in both.
    static let light = NSColor(name: nil) { appearance in
        NSColor(white: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.225 : 0.975, alpha: 1)
    }

    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 64, 760)
            ZStack {
                Palette.ground
                if shown {
                    ZStack {
                        Bones(width: width).foregroundStyle(Palette.wash).drawingGroup()
                        if !(reducedMotion ?? Motion.reduced) {
                            PeekSweep()
                                .mask(Bones(width: width))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .transition(.opacity)
                }
            }
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(Motion.timed(.easeOut(duration: 0.2))) { shown = true }
        }
    }

    /// The shapes, filled with whatever is in front: a page laid out at
    /// `width`, centred, from the top.
    private struct Bones: View {
        let width: CGFloat

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Circle().frame(width: 22, height: 22)
                    bar(96, 10)
                    Spacer(minLength: 0)
                    bar(44, 8); bar(52, 8); bar(36, 8)
                }
                .padding(.bottom, 44)
                bar(width * 0.72, 22).padding(.bottom, 12)
                bar(width * 0.46, 22).padding(.bottom, 18)
                HStack(spacing: 8) {
                    Circle().frame(width: 16, height: 16)
                    bar(120, 8)
                }
                .padding(.bottom, 26)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .frame(width: width, height: width * 0.36)
                    .padding(.bottom, 28)
                ForEach(Array([1, 0.97, 0.93, 0.98, 0.62].enumerated()), id: \.offset) { _, part in
                    bar(width * part, 9).padding(.bottom, 14)
                }
                Color.clear.frame(height: 14)
                ForEach(Array([0.95, 1, 0.84].enumerated()), id: \.offset) { _, part in
                    bar(width * part, 9).padding(.bottom, 14)
                }
            }
            .frame(width: width, alignment: .leading)
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }

        private func bar(_ length: CGFloat, _ height: CGFloat) -> some View {
            Capsule().frame(width: max(0, length), height: height)
        }
    }
}

/// A light passing over the bones, without waking SwiftUI for each frame.
struct PeekSweep: NSViewRepresentable {
    func makeNSView(context: Context) -> SweepView { SweepView() }
    func updateNSView(_ view: SweepView, context: Context) {}

    final class SweepView: NSView {
        private let gradient = CAGradientLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            gradient.locations = [0, 0.5, 1]
            layer?.addSublayer(gradient)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let light = PeekSkeleton.light
                gradient.colors = [light.withAlphaComponent(0).cgColor, light.cgColor, light.withAlphaComponent(0).cgColor]
            }
        }

        override func layout() {
            super.layout()
            let sizeChanged = gradient.bounds.size != CGSize(width: bounds.width * 0.6, height: bounds.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.frame = CGRect(x: bounds.width * 0.2, y: 0, width: bounds.width * 0.6, height: bounds.height)
            CATransaction.commit()
            if sizeChanged { animate() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            viewDidChangeEffectiveAppearance()
            animate()
        }

        private func animate() {
            gradient.removeAnimation(forKey: "sweep")
            guard window != nil, bounds.width > 0 else { return }
            let sweep = CABasicAnimation(keyPath: "position.x")
            sweep.fromValue = bounds.width * -0.3
            sweep.toValue = bounds.width * 1.3
            sweep.duration = 1.3
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sweep.repeatCount = .infinity
            gradient.add(sweep, forKey: "sweep")
        }
    }
}
