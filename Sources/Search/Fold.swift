import SwiftUI
import WebKit

// The column of tabs, folded away with ⌘S.
//
// The column is two hundred and some points the page never gets back, even
// while all you do is read. Folded, the page takes the whole window. The tabs
// are one push against its edge away: the column slides out over the
// page, the same column with the same rows, and goes again once the pointer
// leaves it. A short grace before it goes, so a hand that overshoots on the
// way back in doesn't lose it.
//
// The traffic lights go with it. They live in the column's corner, and left
// alone over a page they sit on top of whatever the page put in its own
// corner — a logo, a menu button. They come back with the column when it
// slides out, which is also where the window is dragged from.
//
// Folding lasts as long as you leave it: each window's fold is written
// down with the window (windows.json) and comes back with it at the next
// launch and with ⇧⌘T, as Safari and Arc keep a hidden sidebar hidden
// (idea 738). A new window folds as the one it came from. Switching
// between the column and the strip still brings the tabs back out.
//
// Unless that is the reason: Settings can keep the column folded for good,
// Arc's way, and then the fold is where it rests, at launch and after every
// change of layout. ⌘S still brings it out to stay, and puts it away again.
// Folded like that, the edge is met far more often by a hand on its way
// somewhere else — the Dock, the window beside — than by one reaching for
// the tabs, so the column waits for the pointer to settle there a moment
// before it comes. Folded by hand with ⌘S, it comes at once, as it always did.
//
// The edge isn't only where the pointer stops. A hand flung at it, with the
// window away from the screen's own edge, sails past it off the window, and
// was never seen at the edge at all. Just past the edge counts as the edge,
// if the pointer got there from the window, not from beyond, and once it
// rests there a moment: a pointer only crossing to a display on that side
// goes on through. And while the column is out, a pointer just past the
// edge is still on it. Faster still, the pointer goes from the page to
// well past the edge between two of its moves: with the column folded by
// hand, leaving the window through its side counts as reaching the edge,
// as in Zen, and the column waits a moment for the pointer to come back
// (idea 1144). Not with the window against the screen's edge, where the
// pointer stops at the edge anyway.
//
// While a tab's address is being typed into its row, the column stays out:
// the pointer drifting off it is no reason to take the field away.
//
// The strip across the top folds the same way: up out of the window, the
// page taking the full height, and back down over the page when the pointer
// rests against the top edge. There the edge is crossed on every trip to the
// menu bar just above, so the strip always waits for the pointer to settle.

extension Browser {
    /// What ⌘S does now, as View and the column's own menu say it: the
    /// column hidden, out over the page only while the pointer brings it, is
    /// shown; one in its place is hidden.
    var foldTitle: String {
        Browser.foldTitle(sidebar: prefs.sidebar, folded: folded, shrinks: prefs.shrinks, icons: prefs.sideIcons)
    }

    /// The folded column comes out over the page as a card of its own, a
    /// gap in from the window's edges (see Fold). The lights stand that gap
    /// in with it (Fold.lightsInset), out or away, and the title bar's band
    /// is that much taller for them (Lights.keep's `drop`).
    /// Also on in edge-to-edge mode when Settings › Appearance › Advanced ›
    /// The column › Float the hidden column as a card is enabled (#1952).
    var columnFloats: Bool {
        folded && !frontFillsHere && (asCards || (prefs.sidebar && prefs.floatingColumn))
    }

    static func foldTitle(sidebar: Bool, folded: Bool, shrinks: Bool, icons: Bool) -> String {
        if shrinks, !folded { return icons ? "Show Sidebar Titles" : "Show Sidebar as Icons Only" }
        if sidebar { return folded ? "Show Sidebar" : "Hide Sidebar" }
        return folded ? "Show Tab Bar" : "Hide Tab Bar"
    }

    /// ⌘S. The column, or the strip across the top, out of the way, or back.
    func toggleFold() {
        // Asked to keep the tabs in sight: the column goes to icons only and
        // back to its titles, the layout Settings calls Icons only, and is
        // not folded away. One folded before the switch was turned on comes
        // out first, as it always did.
        if prefs.shrinks, !folded {
            // Narrowed to the strip by its edge: the titles come back, as
            // pulling the edge out would bring them.
            // The other spaces' rows, kept out of sight for a swipe, out of
            // the column while its width glides: laid out again with it,
            // with three spaces of 25 tabs the column moved on every other
            // frame at best (idea 927, since 1.0.16: frames 20 ms apart at
            // 120 Hz, 8 with one space). Made again once it rests, as after
            // the edge is let go (SideBar.pages).
            turnTicket += 1
            let ticket = turnTicket
            if !columnTurning { columnTurning = true }
            withAnimation(Motion.turn) {
                if prefs.narrowStrip { prefs.narrowed = false } else { prefs.turnIconsByFold() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, ticket == self.turnTicket else { return }
                self.columnTurning = false
            }
            return
        }
        // Out over the page already (the pointer at the edge brought it):
        // it stays where it is, beside the page now. Put away first and then
        // brought out, it went for a frame — the page bare where the column
        // had been, the window's buttons over it — and slid out again.
        if folded, peeking {
            foldTicket += 1
            columnRises = true
            moveColumn(out: true) {
                self.peeking = false
                self.folded = false
            }
            return
        }
        columnRises = false
        // Only if it was out: set at all, every row of the column is built
        // again, 30 of them with 30 tabs, before the slide starts.
        if peeking { peeking = false }
        // A reveal from the keyboard may still be waiting for its first frame.
        floatingSidebarHeld = false
        foldTicket += 1
        // Going away, however the column or the strip moves, what a page
        // grows into is in its own colour until WebKit has drawn it there
        // (see cover). Called off, it shrinks back and the cover goes.
        if !folded, !foldingAway, !prefs.liveReflow { Browser.cover(shownPages) }
        // Pressed again before the column went: it stays.
        if foldingAway {
            foldingAway = false
            leaveOnGlass(false)
            return
        }
        if !folded { sayFolded() }
        // On glass, the column keeps it until it has gone (columnGlass).
        if prefs.sidebar, glassy { leaveOnGlass(!folded) }
        // Going away, the page is given the column's room first, and the
        // column slides only once WebKit has drawn the page at that size.
        // Given it as the slide started, the page grew while it slid, and
        // what WebKit hadn't drawn yet came in from the far edge as a bar
        // of the web view's own ground, black or white with the theme. Out
        // over the far edge, where the room goes, nothing of it shows.
        // Under Reduce Motion or Reduce animations too, where the column
        // then goes at once: gone before the page was drawn, its place was
        // a flat band of the page's ground until WebKit caught up (idea
        // 1254). It now goes the moment the page is there, still in a
        // single step. Not when it fades instead (Motion.fadesColumn),
        // which gives the page its room at once and fades over it.
        let pages = shownPages
        if !prefs.liveReflow, !folded, prefs.sidebar, !Motion.fadesColumn, !pages.isEmpty {
            let ticket = foldTicket
            foldingAway = true
            Browser.drawn(pages, within: 0.12) { [weak self] in
                guard let self, ticket == self.foldTicket, self.foldingAway else { return }
                self.moveColumn(out: false) {
                    self.foldingAway = false
                    self.folded = true
                }
                self.leaveOnGlass(false, after: Motion.columnAway + 0.1)
            }
            return
        }
        let away = !folded
        moveColumn(out: folded) { self.folded.toggle() }
        if away, leavingOnGlass { leaveOnGlass(false, after: Motion.columnAway + 0.1) }
    }

    /// The first time the tabs are put away, a line says what brings them
    /// back: pressed by mistake, as Save is in other browsers, ⌘S left a
    /// window with no tabs and no buttons, launch after launch (#2835).
    private func sayFolded() {
        guard !isPopup, !Store.settings.bool(forKey: "fold.told") else { return }
        Store.settings.set(true, forKey: "fold.told")
        let way = ShortcutStore.shared.key(for: "view.fold")?.display
            ?? "View › " + Browser.foldTitle(sidebar: prefs.sidebar, folded: true, shrinks: false, icons: false)
        announce((prefs.sidebar ? "Sidebar" : "Tab bar") + " hidden. \(way) brings it back", seconds: 4)
    }

    /// The layout already on, picked again in Settings › Appearance › Tabs:
    /// tabs put away with ⌘S come out, as whoever looks for them there
    /// expects. Not those Settings keeps out of sight.
    static func showTabs(sideHides: Bool, sidebar: Bool) {
        guard !(sidebar && sideHides) else { return }
        for browser in Browsers.all where browser.folded { browser.toggleFold() }
    }

    /// `change`, which brings the column out (`out`) or puts it away, on
    /// the column's motion: its slide (Motion.folding), nothing under
    /// Reduce Motion, or with Slide the column in and out on under Reduce
    /// Motion a fade where it stands (Motion.fadesColumn). Fading, the
    /// column is held in its place (`fadeHeld`) while its opacity goes, and
    /// only then sent off the window's edge, where it waits for the next
    /// time; coming back, it is put in its place, still clear, a turn
    /// before it fades in.
    func moveColumn(out: Bool, _ change: @escaping () -> Void) {
        // The column is about to lift off the glass or come back onto it:
        // the blur is whole at once, not left with the hole cut around the
        // folded page that covered the window, or the column would show the
        // desktop through it until the page's card settled and cut it again.
        GlassPanes.unsettle(window)
        guard prefs.sidebar, Motion.fadesColumn else {
            withAnimation(Motion.folding(out: out)) { change() }
            return
        }
        fadeTicket += 1
        let ticket = fadeTicket
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { fadeHeld = true }
        // Nothing else moves, as under Reduce Motion: the page takes or
        // gives its room at once. Only the column's opacity is animated, by
        // its own modifier (see Fold).
        if out {
            DispatchQueue.main.async { withTransaction(Transaction()) { change() } }
        } else {
            withTransaction(Transaction()) { change() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.fade + 0.05) { [weak self] in
            guard let self, ticket == self.fadeTicket else { return }
            withTransaction(still) { self.fadeHeld = false }
        }
    }

    /// The pages on screen beside the column: the one in front, and its
    /// other half in Split View.
    private var shownPages: [WKWebView] {
        guard let active else { return [] }
        // Not `tabs`: a local of that name is in scope in its own closure,
        // which Swift 6.3 rejects as captured before it is declared.
        let shown = activeSplit.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? [active]
        return shown.compactMap { $0.isWeb && !$0.asleep && !$0.floating ? $0.built : nil }
    }

    /// `done` once each of `pages` has its new size and WebKit has put it
    /// on screen drawn at that size — its next presentation after the
    /// resize, asked of its private side — or after `within` seconds,
    /// whichever is first: a WebKit without that question, or a page too
    /// busy to answer, holds nothing up for long.
    static func drawn(_ pages: [WKWebView], within: TimeInterval, _ done: @escaping @MainActor () -> Void) {
        var finished = false
        let finish = {
            guard !finished else { return }
            finished = true
            done()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + within) { MainActor.assumeIsolated { finish() } }
        // Asked before the layout that resizes them, the next presentation
        // is the one already on its way, at the old size.
        let sizes = pages.map(\.frame.size)
        func resized() {
            guard !finished else { return }
            guard zip(pages, sizes).contains(where: { $0.frame.size != $1 }) else {
                DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
                return
            }
            presented(pages, finish)
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
    }

    /// What each of `pages` grows into, once its size changes, covered in
    /// the page's own colour until WebKit has drawn it at that size.
    ///
    /// WebKit draws a page that has grown at its old size until its web
    /// process has laid it out again, and the rest of the view shows the web
    /// view's own ground: black or white with the theme, the column's width
    /// across. A page waited for (see `drawn`) is ready before the column
    /// moves; one busy for longer than that wait — a large app, a page that
    /// does work on resize — had the bar slide into the window on the far
    /// side and stay there until it was ready (idea 737, seen frame by
    /// frame at 250 ms). Reduce Motion and the strip across the top, which
    /// give the page its room at once, showed it too. The cover lies over
    /// only what the page hasn't drawn, in the colour WebKit gives the
    /// page's surround, and goes once the page has been put on screen at
    /// its new size, or after a second whatever happens.
    static func cover(_ pages: [WKWebView]) {
        guard !pages.isEmpty else { return }
        let sizes = pages.map(\.frame.size)
        let until = CFAbsoluteTimeGetCurrent() + 0.25
        // Covered here, so the stage leaves them be (PaneStage.backPages).
        pages.forEach { FoldCover.coming.add($0) }
        func resized() {
            let grown = zip(pages, sizes).filter { page, size in
                page.frame.width > size.width + 0.5 || page.frame.height > size.height + 0.5
            }
            guard !grown.isEmpty else {
                guard CFAbsoluteTimeGetCurrent() < until,
                      zip(pages, sizes).allSatisfy({ $0.frame.size == $1 }) else {
                    pages.forEach { FoldCover.coming.remove($0) }
                    return
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
                return
            }
            pages.forEach { FoldCover.coming.remove($0) }
            var covers: [NSView] = []
            for (page, old) in grown {
                for rect in undrawn(page, old: old) {
                    let cover = FoldCover(frame: rect)
                    cover.wantsLayer = true
                    cover.layer?.backgroundColor = page.underPageBackgroundColor.cgColor
                    page.addSubview(cover)
                    covers.append(cover)
                }
            }
            Bench.foldCovers = covers.count
            var gone = false
            let remove = {
                guard !gone else { return }
                gone = true
                covers.forEach { $0.removeFromSuperview() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { remove() } }
            presented(grown.map(\.0), remove)
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { resized() } }
    }

    /// The part of `page`, now larger than `old`, that WebKit has yet to
    /// draw: past the old width, and below the old height. Its drawing
    /// keeps to the top left corner.
    static func undrawn(_ page: NSView, old: CGSize) -> [CGRect] {
        let size = page.bounds.size
        var rects: [CGRect] = []
        if size.width > old.width {
            rects.append(CGRect(x: old.width, y: 0, width: size.width - old.width, height: size.height))
        }
        if size.height > old.height {
            let tall = size.height - old.height
            rects.append(CGRect(x: 0, y: page.isFlipped ? old.height : 0, width: min(old.width, size.width), height: tall))
        }
        return rects
    }

    private static func presented(_ pages: [WKWebView], _ finish: @escaping @MainActor () -> Void) {
        var left = pages.count
        let ask = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        for page in pages {
            guard page.responds(to: ask), let imp = page.method(for: ask) else { continue }
            typealias Then = @convention(block) () -> Void
            typealias After = @convention(c) (AnyObject, Selector, Then) -> Void
            let then: Then = {
                MainActor.assumeIsolated {
                    left -= 1
                    if left == 0 { finish() }
                }
            }
            unsafeBitCast(imp, to: After.self)(page, ask, then)
        }
    }

    var canToggleFloatingSidebar: Bool {
        prefs.sidebar && folded && !frontFillsHere && !isPopup
    }

    func toggleFloatingSidebar() {
        guard canToggleFloatingSidebar else { return }
        if dismissFloatingSidebar() { return }
        floatingSidebarHeld = true
        if !peeking { peek(true, fromShortcut: true) }
    }

    func dismissFloatingSidebar() -> Bool {
        guard floatingSidebarHeld else { return false }
        floatingSidebarHeld = false
        if peeking { peek(false) }
        return true
    }

    /// The folded column out over the page, or back in.
    func peek(_ out: Bool, fromShortcut: Bool = false) {
        if out, leavingOnGlass { leaveOnGlass(false) }
        moveColumn(out: out) {
            // In fade mode the reveal starts a turn later. It may have
            // been dismissed or docked while waiting for that frame.
            guard !fromShortcut || (self.floatingSidebarHeld && self.canToggleFloatingSidebar) else { return }
            self.peeking = out
        }
    }

    /// A page filling the screen in front of this window. With
    /// Preferences.keepsWindow, one settled in a Space of its own isn't, once
    /// this window's Space is the one in view: the window is whole again, to
    /// be used beside the video.
    func fillsHere(_ tab: Tab) -> Bool {
        guard tab.immersed else { return false }
        if tab.built?.usesInWindowFullScreen == true { return true }
        guard prefs.keepsWindow, let window, tab.built?.fullscreenState == .inFullscreen else { return true }
        return !window.isOnActiveSpace
    }

    /// The tab in front is such a page.
    var frontFillsHere: Bool { active.map(fillsHere) ?? false }

    /// Whether something of the window's lies over `page` at `point`, in the
    /// window's own coordinates: a peek over the page in front (not over its
    /// own), the address field or a panel over it, the Find bar, or the
    /// folded column or strip out over the page. The page then
    /// hears nothing of the pointer there (see PageView.underCover). The
    /// column's edge while it is away, and the column sliding back in,
    /// cover the page from the pointer's moves but not from a `press`.
    func covers(_ page: NSView, at point: NSPoint, press: Bool = false) -> Bool {
        cover(page, at: point, press: press) != nil
    }

    /// What lies over the page there, if anything (see covers).
    enum Cover {
        /// A peek, the address field, a panel, the Find bar: the page is
        /// told the pointer has gone, so nothing stays lit up under it.
        case over
        /// The column (or strip) away or out over the page: its edge, the
        /// column out, or sliding back in. The page keeps what it last
        /// heard, as in Arc: a menu the pointer was on as it went for the
        /// edge (Gmail's rail) carries on opening under the column, and is
        /// open as the column goes (idea 1703). Told the pointer had gone,
        /// Gmail folded its rail away before the column came, and the
        /// pointer coming off the column found it shut.
        case column
    }

    func cover(_ page: NSView, at point: NSPoint, press: Bool = false) -> Cover? {
        guard let window, page.window === window else { return nil }
        if coversOver(page, window, at: point) { return .over }
        return coversColumn(window, at: point, press: press) ? .column : nil
    }

    private func coversOver(_ page: NSView, _ window: NSWindow, at point: NSPoint) -> Bool {
        if peekInFront, let peek = peekTab, peek.built !== page { return true }
        // The address field raised over the page in front, by ⌘L or by ⌘T's
        // floating field, dims all of that page and only that page: with
        // Split View on, the other pane is still there to point at.
        if editing, let active, !active.isBlank, active.built === page { return true }
        // What comes over the whole window: the ⌃Tab switcher, the hidden
        // elements' list and a site's style (a click beside either puts it
        // away), Welcome and What's New.
        if tabSwitcher.visible || reviewing || styling != nil || welcoming || newsShowing || iphoneAsking { return true }
        // The Find bar is a pill over one corner of the page: whatever a
        // click there would land on decides. Asking the window costs far more
        // than the flags above, so only while the bar is open.
        if finding, let frame = window.contentView?.superview,
           let hit = frame.hitTest(frame.convert(point, from: nil)),
           hit !== page, !hit.isDescendant(of: page) {
            return true
        }
        return false
    }

    private func coversColumn(_ window: NSWindow, at point: NSPoint, press: Bool) -> Bool {
        // ⌘S's icons opened over the page by its edge (idea 1604): the
        // column's width, titles and all, lies over the page.
        if prefs.iconsOpened, !folded, let size = window.contentView?.bounds.size {
            let right = prefs.sidePosition == .right
            return right ? point.x >= size.width - prefs.columnWidth : point.x <= prefs.columnWidth
        }
        guard folded, !frontFillsHere, let size = window.contentView?.bounds.size else { return false }
        let fromTop = size.height - point.y - revealPush
        if !prefs.sidebar, fromTop < 0 { return false }
        let right = prefs.sidebar && prefs.sidePosition == .right
        // Out, or still sliding back in: where it lies.
        func lies() -> Bool {
            if !prefs.sidebar { return fromTop <= Metrics.strip + stripDrop }
            // A floating card stands a gap in, its edge to pull just past it.
            let reach = prefs.columnWidth + (asCards ? Metrics.cardGap + 5 : 0)
            return right ? point.x >= size.width - reach : point.x <= reach
        }
        if peeking { return lies() }
        guard !press else { return false }
        if ProcessInfo.processInfo.systemUptime < columnGoneAt { return lies() }
        // Away: the edge that brings it out. The pointer waits there for
        // the column, and a page's own menu along that edge (Gmail's rail
        // opens on hover) is not to stir for a column on its way (idea
        // 1048). Not in full screen's corner, which doesn't bring it
        // (Fold.follow).
        if !prefs.sidebar { return fromTop <= Fold.edge }
        if window.styleMask.contains(.fullScreen), size.height - point.y < Fold.fullScreenCorner { return false }
        let zone = prefs.sideHides ? Fold.hiddenZone(window, right: right, at: window.frame.minY + point.y) : Fold.edge
        guard right ? point.x >= size.width - zone : point.x < zone else { return false }
        // Off the very edge, over something the page has to press there
        // (Airtable's button 6 points in): the page's, hover and all
        // (idea 1308). Plain page in the band stays covered (Gmail's rail).
        if prefs.sideHides, (right ? size.width - point.x : point.x) >= Fold.trueEdge,
           EdgeAsk.pageHas(window, at: point) == true { return false }
        return true
    }
}

/// What the page under the hidden column's edge band has there, asked as
/// the pointer comes into the band (idea 1308): the same question the band
/// along the top asks (PageUnder) — a field, a button, a link, something
/// with a hand for a pointer, text. One question out at a time; the last
/// answer is kept for the point it was asked at, and the box it named.
@MainActor
enum EdgeAsk {
    private static var answer: (window: ObjectIdentifier, at: NSPoint, box: NSRect?)?
    private static var out: (point: NSPoint, since: TimeInterval)?
    private static var next: (window: NSWindow, point: NSPoint)?
    private static var ticket = 0

    /// What the page has said of `point` (the window's): true, something of
    /// its own to press there; false, nothing; nil, not asked or not yet.
    static func pageHas(_ window: NSWindow, at point: NSPoint) -> Bool? {
        guard let answer, answer.window == ObjectIdentifier(window) else { return nil }
        if let box = answer.box { return box.insetBy(dx: -0.5, dy: -0.5).contains(point) ? true : nil }
        return hypot(answer.at.x - point.x, answer.at.y - point.y) <= 3 ? false : nil
    }

    /// Asks the page under `point`, unless its answer is in already. Once it
    /// says it has something there and the pointer is still on it, the page
    /// is handed the move it was kept from, so it lights up under a pointer
    /// that hasn't moved since.
    static func ask(_ window: NSWindow, at point: NSPoint, then: (@MainActor () -> Void)? = nil) {
        guard pageHas(window, at: point) == nil else { then?(); return }
        // One at a time, but not behind a page that never answers.
        if out != nil, !late { next = (window, point); return }
        out = (point, ProcessInfo.processInfo.systemUptime)
        ticket &+= 1
        let mine = ticket
        PageUnder.ask(in: window, at: point) { [weak window] web, box in
            if mine == ticket { out = nil }
            guard let window else { return }
            answer = (ObjectIdentifier(window), point, box)
            if box != nil, let page = web as? PageView, page.covered,
               let move = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 0, pressure: 0) {
                page.mouseMoved(with: move)
            }
            then?()
            if let waiting = next {
                next = nil
                ask(waiting.window, at: waiting.point)
            }
        }
    }

    /// Whether a question has been out longer than the edge waits.
    static var late: Bool {
        guard let out else { return false }
        return ProcessInfo.processInfo.systemUptime - out.since > Fold.askWait
    }
}

/// The menus open in the app: a tab's right-click menu, the column's own,
/// a menu opened from one of them. The column stays out while one is,
/// wherever the pointer goes on it: a menu opens beside the column, and the
/// hand reading it has left the column, which the fold used to take as its
/// cue to slide away — with the menu still open, or a Site Information…
/// card left hanging from a column that had gone.
@MainActor
enum OpenMenus {
    /// Menus tracking now. A submenu begins and ends within its menu's
    /// tracking, hence a count rather than a flag.
    private static var open = 0
    private static var watching = false

    static var isOpen: Bool { open > 0 }

    /// Hears every menu begin and end, once, the first time a column asks.
    static func watch() {
        guard !watching else { return }
        watching = true
        let centre = NotificationCenter.default
        centre.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { open += 1 }
        }
        centre.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { open = max(0, open - 1) }
        }
        // A menu is let go as the app goes behind, and one that doesn't say
        // so would keep the column out for good.
        centre.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { open = 0 }
        }
    }
}

/// Over the window: the column, beside the page or folded away, and the
/// strip while it is folded; out over the page once the pointer is at the
/// window's chosen side, or its top edge.
struct Fold: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The column's width while its edge is held, for the page beside it
    /// (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }

    /// The column going back in, a moment after the pointer left it.
    @State private var leaving: DispatchWorkItem?
    /// The column coming out, once the pointer has settled on the edge.
    @State private var arriving: DispatchWorkItem?
    /// The pointer is over the column.
    @State private var inside = false
    @State private var pointer = Pointer()
    @Environment(\.displayScale) private var displayScale

    /// How near the edge the pointer has to be.
    static let edge: CGFloat = 6
    /// For a column hidden for good, which waits for the pointer to settle
    /// (see dwell): a wider edge to find, as a hand reaches for it (#1279).
    /// A band of 10 points stayed hard to catch for a pointer arriving fast
    /// at the side (a user's report); a press in the band still reaches the
    /// page until the column is out (Browser.covers).
    static let hiddenEdge: CGFloat = 28
    /// With the window's side on its screen's own edge, the pointer stops
    /// there however fast it comes, so only the edge itself brings the
    /// column: the 28-point band came out a few points short of it, over
    /// the back button and whatever else sits near that side (#1901).
    static let screenEdge: CGFloat = 2

    /// The band that brings a column hidden for good out of `window`'s
    /// `right` (or left) side: the edge itself where the screen stops the
    /// pointer, the wider band where a hand can sail past it.
    /// `y` is the pointer's height on the screen: a display beside this one
    /// may cover only part of the window's side.
    static func hiddenZone(_ window: NSWindow, right: Bool, at y: CGFloat) -> CGFloat {
        hiddenZone(window: window.frame, screen: window.screen?.frame,
                   screens: NSScreen.screens.map(\.frame), right: right, at: y)
    }

    /// The same from the frames alone, the window's, its screen's and every
    /// screen's, as a test can't arrange real displays. On no screen at all
    /// (a probe's, off every one), nothing stops the pointer: the band. Nor
    /// where another display lies beyond the screen's edge: the pointer goes
    /// on to it rather than stopping, and sailed past the 2 points (#1988).
    static func hiddenZone(window: CGRect, screen: CGRect?, screens: [CGRect], right: Bool, at y: CGFloat) -> CGFloat {
        guard let screen else { return hiddenEdge }
        return hiddenZone(againstScreen: againstScreenEdge(window, screen: screen, right: right)
            && !screenBeyond(screen, right: right, at: y, among: screens))
    }

    /// Whether one of `screens` lies just past `screen`'s `right` (or left)
    /// edge at height `y`, where the pointer crosses over to it.
    static func screenBeyond(_ screen: CGRect, right: Bool, at y: CGFloat, among screens: [CGRect]) -> Bool {
        let further = NSPoint(x: right ? screen.maxX + 1 : screen.minX - 1, y: y)
        return screens.contains { $0 != screen && NSMouseInRect(further, $0, false) }
    }

    static func hiddenZone(againstScreen: Bool) -> CGFloat {
        againstScreen ? screenEdge : hiddenEdge
    }
    /// The window's very edge, inside that band. A page's own buttons lie
    /// in the band too, Airtable's collapsed sidebar 6–12 points in: there
    /// the pointer was kept from the page (no hover), and resting on the
    /// button for the dwell brought the column out over it, which then took
    /// the click (idea 1308). Off this edge, where the page says it has
    /// something to press (EdgeAsk), the band is the page's: it hears the
    /// pointer, and the column comes only from the edge itself.
    static let trueEdge: CGFloat = 4
    /// How long the edge waits for the page's answer before leaving the
    /// band to it: a page too busy to say keeps its band, the edge itself
    /// still brings the column.
    static let askWait: TimeInterval = 0.25

    /// Whether the column hidden for good comes for the pointer resting
    /// `distance` points in from its edge, the page having said `pageHas`
    /// of what lies there (nil: not yet). True to come, false not to,
    /// nil to wait for the page.
    static func edgeComes(distance: CGFloat, pageHas: Bool?) -> Bool? {
        guard distance >= trueEdge else { return true }
        guard let pageHas else { return nil }
        return !pageHas
    }

    /// How far past the window's edge, on the column's side, the pointer
    /// still counts as on it.
    static let overshoot: CGFloat = 48
    /// How long a column brought out by a pointer flung off the window
    /// through its edge (see flung) waits for the pointer to come back.
    private static let flingHold: TimeInterval = 0.6
    /// The grace before the column goes back in. With the time the slide
    /// takes to start, the column begins to go as soon after the pointer
    /// leaves as Dia's does. Arc doesn't wait at all, which loses the column
    /// to a hand that overshoots on the way back in.
    private static let grace: TimeInterval = 0.065
    /// How far down from the top, in full screen, the edge leaves the
    /// window's buttons alone: the menu bar and the title bar macOS brings
    /// down with it.
    static let fullScreenCorner: CGFloat = 60
    /// The band along the top that is the title bar over the page. At 8
    /// it was hard to find with the pointer; 12 is still under a page's
    /// own first line of anything to click.
    private static let top: CGFloat = 12
    /// How long the pointer rests on the edge before a column hidden for
    /// good, or the strip across the top, comes out: a hand on its way
    /// crosses the edge in a frame or two, and anything longer was felt as
    /// a wait (#1279; the strip's 0.15 s too, idea 1253). The strip's edge
    /// is also the way to the menu bar: its wait starts again for as long
    /// as the pointer is still rising (see rising), so a pointer only
    /// grazing it on the way up doesn't bring it out.
    static let dwell: TimeInterval = 0.05

    /// Whether the edge brings the column (or the strip) out with these
    /// mouse buttons down: not while the left one is held. The edge is
    /// watched on drags too, and a drag in the page that reached it — a
    /// text selection, cells, a row, or a page's own sidebar along the same
    /// edge pulled open (Airtable's lies 6 points in) — had the column slide
    /// out over it on the way.
    static func edgeBrings(pressed buttons: Int) -> Bool { buttons & 1 == 0 }

    /// Whether ⌘S's icons-only column is to be open with its titles over
    /// the page (idea 1604), the pointer `distance` in from the window's
    /// side and `over` the window: opened by the pointer on the icons
    /// themselves, which is what a hand reaching for them is over, not only
    /// by the few points of the edge; not with the button held, so a tile
    /// carried up the column doesn't open them mid-drag. Kept open while the
    /// pointer is over it (`width`, the titles'), or something of the
    /// column's own holds it. Nothing moves down the column as they open
    /// (SideBar keeps the icons' places), so the hand stays on its tile.
    static func iconsOpen(opened: Bool, over: Bool, distance: CGFloat, width: CGFloat,
                          pressed: Int, holding: Bool) -> Bool {
        if opened { return holding || (over && distance >= 0 && distance < width) }
        return over && distance >= 0 && distance < Metrics.iconColumn && edgeBrings(pressed: pressed)
    }

    /// Whether the pointer is watched at all for the column's edge: not with
    /// the column folded by hand and Only ⌘S brings the folded column back
    /// on, where ⌘S alone brings it out. One already out stays watched, so
    /// it still goes once the pointer leaves it. The strip across the top,
    /// and a column hidden until the edge, are watched as before.
    static func edgeWatched(sidebar: Bool, hides: Bool, staysPut: Bool, peeking: Bool) -> Bool {
        !(sidebar && !hides && staysPut && !peeking)
    }

    /// Whether the pointer, from `last` to `point` in the window's own
    /// coordinates, is still going up: on its way past the strip's edge to
    /// the menu bar rather than come to rest on it. Against the screen's
    /// top, in full screen or a window under the menu bar's own edge, it
    /// can't rise any further, and the wait runs.
    static func rising(from last: NSPoint?, to point: NSPoint) -> Bool {
        guard let last else { return false }
        return point.y > last.y
    }

    /// Whether the pointer is still heading for the column's side.
    static func outward(from last: NSPoint?, to point: NSPoint, right: Bool) -> Bool {
        guard let last else { return false }
        return right ? point.x > last.x : point.x < last.x
    }

    /// In full screen the menu bar takes the very top from the window
    /// (#2718). A pointer resting against that edge still brings the strip.
    /// Once out, give it the way back across the menu bar to the tabs too.
    ///
    /// `above`: how much of the screen lies over the window, the camera's
    /// band on a Mac with one, where the menu bar comes down instead.
    static func menuEdge(_ point: NSPoint, in size: CGSize, above: CGFloat = 0, fullScreen: Bool, key: Bool,
                         through inset: CGFloat) -> Bool {
        guard fullScreen, key, point.x >= 0, point.x < size.width, point.y <= size.height + above else { return false }
        let down = size.height - point.y
        if inset > 0 { return down <= inset }
        return abs(down) <= edge || down + above <= edge
    }

    /// The menu bar over the top of a window: its height, less what of the
    /// screen the window leaves free above it.
    static func menuOverlap(menuBar: CGFloat, above: CGFloat) -> CGFloat { max(0, menuBar - above) }

    /// On the desktop, only a window overlapping an auto-hidden menu bar
    /// whose top screen edge was reached drops the folded strip beneath it.
    static func desktopMenuTrigger(_ point: NSPoint, in size: CGSize, above: CGFloat,
                                   autoHiddenMenuBar: Bool, menuBar: CGFloat, key: Bool) -> Bool {
        guard autoHiddenMenuBar, key, menuOverlap(menuBar: menuBar, above: above) > 0,
              point.x >= 0, point.x < size.width else { return false }
        let downToScreenTop = (size.height + above) - point.y
        return downToScreenTop >= -1 && downToScreenTop <= edge
    }

    // The menu can lie over the page without pushing it. With Search's own
    // buttons, the native title bar is hidden and only the menu comes down.
    private var menuReach: CGFloat {
        guard browser.peeking else { return 0 }
        return max(browser.ownLights ? browser.stripDrop : browser.revealInset, 1)
    }

    var body: some View {
        ZStack(alignment: onRight ? .topTrailing : .topLeading) {
            // In the column's mode the page reaches the window's top edge —
            // beside the column, and everywhere once it is folded away — and
            // there was nowhere there to drag the window from, or to
            // double-click to fill the screen: only the column's own corner,
            // gone when folded. A band too thin to be in a page's way stands
            // in for the title bar along the whole top; the column lies over
            // it with its own. The strip across the top, folded away, leaves
            // the page the top edge too, and the same band: there was nothing
            // to take hold of until the strip came down. Unfolded, the strip
            // is its own title bar, and no band lies over its tabs.
            if prefs.sidebar || folding, !browser.frontFillsHere {
                // Over the page, which keeps what it has to press there.
                DragStrip(overPage: true)
                    .frame(height: Fold.top)
                    .frame(maxWidth: .infinity)
            }
            if folding, !prefs.sidebar {
                // Kept while folded, above the window's top edge, and slid
                // down and back up, as the column is (see below).
                //
                // The row has no ground of its own: in the window it lies on
                // the window's. Out over the page it brings that ground along,
                // as the column does, or the page showed through between the
                // tabs, and the shadow fell from every title and icon rather
                // than from the row's edge.
                //
                // With the menu bar lying over the page rather than pushing
                // it, the tabs come out under the menu bar, on the same
                // ground up to the window's top (#2718).
                TabBar(browser: browser)
                    .padding(.top, browser.stripDrop)
                    .modifier(FoldShadow(y: 4, behind: true, strength: browser.peeking ? 1 : 0))
                    .offset(y: browser.peeking ? 0 : -(Metrics.strip + browser.stripDrop))
                    .allowsHitTesting(browser.peeking)
            }
            ZStack(alignment: onRight ? .trailing : .leading) {
                Color.clear.frame(width: 0)
                if prefs.sidebar {
                    // The one column, beside the page or folded away: ⌘S
                    // slides it rather than trading it for another. Two
                    // columns, one beside the page and one here for the fold,
                    // had every row built four times over on each ⌘S, 130 to
                    // 165ms of the main thread with 30 tabs before the slide's
                    // first frame, against a slide of 150ms (measured
                    // 2026-11-06, bench foldtime).
                    //
                    // Kept while folded, off the window's edge, and slid out
                    // and back rather than made anew each time. Made anew,
                    // every row was built again on every peek, about 60ms of
                    // the main thread before the first frame, so the column
                    // came out late; and a pointer turning back met a new
                    // column rather than the one on its way in. It stays in
                    // accessibility while away: taken out of it as it went
                    // and put back as it came, its rows had the window's
                    // whole accessibility tree rebuilt each time, up to
                    // 120ms of the main thread with the slide waiting.
                    //
                    // Its shadow falls from a ground laid under it, as the
                    // strip's does. Cast by the column itself, it was drawn
                    // again from every row, icon and title on each frame of
                    // the slide, the column's full height over: in full
                    // screen, the whole screen's, and the slide lagged there.
                    // The column's own ground is opaque, so it is the same
                    // rectangle either way. It wears the window's ground, as
                    // it does beside the page's card (see CardEdge), or its
                    // own white where the page is no card.
                    // Away exactly when the lights are, which ride with it.
                    SideBar(browser: browser, prefs: prefs, onFrame: browser.asCards || floating,
                            corner: floating ? Metrics.cardRadius : 0, onDrag: { [pointer, onDrag] width in
                        pointer.edgeHeld = width != nil
                        onDrag(width)
                    })
                        .frame(maxHeight: .infinity, alignment: .top)
                        .modifier(FoldShadow(x: onRight ? -4 : 4, behind: true,
                                             strength: browser.folded && browser.peeking || prefs.iconsOpened ? 1 : 0,
                                             // Opened over the page from icons, a ground of its own
                                             // whatever lies behind the column at rest.
                                             ground: prefs.iconsOpened || browser.columnGround && !(browser.homeBehindChrome && !browser.folded),
                                             corner: floating ? Metrics.cardRadius : 0))
                        // Folded away beside a page that is a card, the
                        // page has the whole window, and the column comes
                        // out over it as a card of its own, as Arc's does:
                        // clear of the window's edges, its corners round.
                        .padding(onRight ? .trailing : .leading, floating ? Metrics.cardGap : 0)
                        .padding(.vertical, floating ? Metrics.cardGap : 0)
                        // Under the row above the page while that has the
                        // window's buttons (Browser.columnUnderRow).
                        .animation(browser.columnRises ? Motion.glide : nil) { column in
                            column.padding(.top, browser.columnUnderRow ? Toolbar.rowHeight(browser) : 0)
                        }
                        // Faded rather than slid under Reduce Motion with
                        // Slide the column in and out on (Browser.moveColumn).
                        .animation(Motion.fadesColumn ? .easeInOut(duration: Motion.fade) : nil) { column in
                            column.opacity(lightsOff && Motion.fadesColumn ? 0 : 1)
                        }
                        .modifier(PixelOffset(offset: CGSize(width: columnOffset, height: 0), scale: displayScale))
                        // The window's buttons ride the column's own frames:
                        // on an animation of Core Animation's they ran ahead
                        // of it by a frame or two each way (see LightsRide).
                        .modifier(LightsRide(offset: lightsOffset, inset: lightsInset, away: columnAway, rides: ridesLights))
                        .allowsHitTesting(!lightsOff)
                        .transition(.move(edge: onRight ? .trailing : .leading))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: onRight ? .trailing : .leading)
            // As the page beside it moves (see ContentView).
            .animation(Motion.glide, value: prefs.sidebar)
            .animation(Motion.glide, value: prefs.sidePosition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: onRight ? .topTrailing : .topLeading)
        .ignoresSafeArea()
        .onAppear {
            hideLights()
            watch()
            OpenMenus.watch()
        }
        .onDisappear {
            resetPending()
            pointer.stop()
        }
        // A column folded for good is folded before there is a window to
        // hide the lights of; they go once there is one.
        .background(WindowSetup { window in
            // Not a window a trade (Browsers.rehost) has given the other
            // browser since: its buttons and pointer are that one's.
            if Browsers.tradedAway(window, from: browser) { return }
            window.standardWindowButton(.closeButton)?.superview?.isHidden = lightsGone && !window.styleMask.contains(.fullScreen)
            pointer.window = window
            watch()
        })
        // Slid with the column, they are placed frame by frame there
        // (LightsRide): placed here as well, they stood at the slide's end
        // for its first frame.
        .onChange(of: lightsGone ? nil : lightsInset) { _, _ in if !ridesLights { hideLights() } }
        .onChange(of: browser.stripDrop) { _, _ in if !prefs.sidebar, !inFullScreen { hideLights() } }
        // Into full screen, the buttons are given back to macOS; out of it,
        // they go the way the fold says again.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
            if (note.object as? NSWindow) === browser.window { hideLights() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
            if (note.object as? NSWindow) === browser.window { hideLights() }
        }
        .onChange(of: folding) { _, _ in
            resetPending()
            watch()
        }
        .onChange(of: opensIcons) { _, opens in
            resetPending()
            if !opens, prefs.iconsOpened { prefs.iconsOpened = false }
            watch()
        }
        // Back to the strip and then to the column again: the column comes
        // back as it rests — whole, not folded from a time nobody remembers,
        // unless Settings says it rests folded.
        .onChange(of: prefs.sidebar) { _, _ in
            resetPending()
            browser.folded = prefs.sidebar && prefs.sideHides
            browser.peeking = false
        }
        .onChange(of: prefs.sidePosition) { _, _ in
            resetPending()
            browser.peeking = false
            // This window's own bar: every window hears the change, and each
            // had set the front window's by its own fold, the last one
            // deciding. In full screen the buttons are macOS's to show (see
            // hideLights); hidden here, they were missing from the bar that
            // comes down with the menu bar until the column next came out.
            if let window = browser.window, let bar = window.standardWindowButton(.closeButton)?.superview {
                Fold.reset(bar, hidden: lightsGone && !window.styleMask.contains(.fullScreen))
            }
        }
        .onChange(of: prefs.columnWidth) { _, _ in
            if browser.folded { hideLights() }
        }
        .onChange(of: prefs.sideHides) { _, hides in
            resetPending()
            guard prefs.sidebar else { return }
            browser.peeking = false
            browser.moveColumn(out: !hides) { browser.folded = hides }
        }
        // The address typed into a row, or the name of a new group or
        // folder, is done with, and the pointer went elsewhere while it was:
        // the column goes the way it would have.
        .onChange(of: browser.namingInColumn) { _, naming in
            if !naming, !inside, browser.peeking { peek(false) }
        }
        // The bookmarks list closed with the pointer elsewhere: the same.
        .onChange(of: browser.bookmarksOpen) { _, open in
            if !open, !inside, browser.peeking { peek(false) }
        }
        // And the downloads list by its button.
        .onChange(of: browser.downloadsHanging) { _, open in
            if !open, !inside, browser.peeking { peek(false) }
        }
    }

    /// Something opened from the column, still open: the bookmarks list, the
    /// downloads list, an extension's menu, the site card, or any menu in the app — a tab's
    /// right-click menu, the column's own, or a menu opened from either.
    /// Folding the column would take it along, or leave a card hanging from
    /// a column that had gone, so it holds the column out wherever the
    /// pointer goes, on the way to a menu beside it included (#88).
    private var holding: Bool {
        if browser.bookmarksOpen || browser.downloadsHanging { return true }
        if #available(macOS 15.4, *), Extensions.of(browser.profileID).menuOpen { return true }
        if SiteCardPanel.isShown(in: browser.window) { return true }
        return OpenMenus.isOpen
    }

    /// Folded, and not taken over by a page filling the screen.
    private var folding: Bool {
        browser.folded && !browser.frontFillsHere
    }

    /// Made icons only by ⌘S, which the pointer at the window's edge opens
    /// over the page (Preferences.edgeOpensIcons, idea 1604).
    private var opensIcons: Bool {
        prefs.edgeOpensIcons && !browser.folded && !browser.frontFillsHere
    }

    private var lightsOff: Bool {
        browser.folded && !browser.peeking
    }

    /// The window's buttons themselves: with the column, unless they stay
    /// in the row above the page (Browser.lightsInToolbar).
    private var lightsGone: Bool { lightsOff && !browser.lightsInToolbar }
    private var lightsOffset: CGFloat { browser.lightsInToolbar ? 0 : columnOffset }

    /// The column out over the page as a floating card (see body).
    private var floating: Bool {
        browser.columnFloats
    }

    /// The card stands a gap in from the window's edges. The lights ride in
    /// its corner as they do in the docked column. Down is −y in the title bar.
    static func lightsInset(floating: Bool, right: Bool, gap: CGFloat) -> CGSize {
        floating ? CGSize(width: right ? -gap : gap, height: -gap) : .zero
    }

    private var lightsInset: CGSize {
        Fold.lightsInset(floating: prefs.sidebar && floating && !browser.lightsInToolbar, right: onRight, gap: Metrics.cardGap)
    }

    /// How far the column is slid off the window's edge: all of it, the
    /// floating card's gap included.
    private var columnOffset: CGFloat {
        guard lightsOff, !browser.fadeHeld else { return 0 }
        return columnAway
    }

    /// The column's offset wholly off the window's edge.
    private var columnAway: CGFloat {
        let away = prefs.columnWidth + (floating ? Metrics.cardGap : 0)
        return onRight ? away : -away
    }

    /// The lights slide with the column, frame by frame (LightsRide): with
    /// the column down the side, out of full screen, where it slides.
    private var ridesLights: Bool {
        prefs.sidebar && !Motion.fadesColumn && !inFullScreen
    }

    private var inFullScreen: Bool {
        browser.window?.styleMask.contains(.fullScreen) == true
    }

    private var onRight: Bool {
        prefs.sidebar && prefs.sidePosition == .right
    }

    private func resetPending() {
        arriving?.cancel()
        arriving = nil
        leaving?.cancel()
        leaving = nil
        inside = false
    }

    /// The pointer is watched only while there is something folded for it
    /// to bring out; the rest of the time no move of it costs anything.
    private func watch() {
        if folding || opensIcons {
            pointer.start { follow() }
            // What the pointer is already doing: one that came to the edge
            // or the icons before the watch began never moved again, and
            // the column waited for a move that didn't come.
            follow()
        } else {
            pointer.stop()
        }
    }

    /// Opens or closes the column from the pointer's actual position, on
    /// every move. Hover events weren't enough: a view that appears under a
    /// still pointer never gets "entered", so it never gets "exited" either,
    /// and after a few quick opens and closes the column stayed open, or the
    /// edge stopped opening it.
    private func follow() {
        if !folding, opensIcons, let window = pointer.window, window.isVisible { return followIcons(in: window) }
        guard folding, let window = pointer.window, window.isVisible else { return pass() }
        guard Fold.edgeWatched(sidebar: prefs.sidebar, hides: prefs.sideHides,
                               staysPut: prefs.foldStaysPut, peeking: browser.peeking)
        else { return pass() }
        let screen = NSEvent.mouseLocation
        let point = window.convertPoint(fromScreen: screen)
        let size = window.frame.size
        let inWindow = point.x >= 0 && point.x < size.width && point.y >= 0 && point.y < size.height
        // The strip follows the menu bar down, by the same amount as the page.
        let distance = prefs.sidebar ? (onRight ? size.width - point.x : point.x)
                                     : size.height - point.y - browser.revealPush
        let above = window.screen.map { max(0, $0.frame.maxY - window.frame.maxY) } ?? 0
        let desktopOverlap = browser.desktopMenuOverlap
        let barH = max(NSApp.mainMenu?.menuBarHeight ?? 0, NSStatusBar.system.thickness)
        let atDesktopScreenTop = !inFullScreen && !prefs.sidebar
            && Fold.desktopMenuTrigger(point, in: size, above: above, autoHiddenMenuBar: desktopOverlap > 0,
                                       menuBar: barH, key: window.isKeyWindow || window.isMainWindow)
        let keepDesktopDrop = !inFullScreen && !prefs.sidebar && (browser.peeking || arriving != nil)
            && browser.desktopMenuDropped && desktopOverlap > 0
            && (size.height + above) - point.y >= -1
            && (size.height + above) - point.y <= desktopOverlap + Metrics.strip
        let nextDesktopDrop = atDesktopScreenTop || keepDesktopDrop
        if browser.desktopMenuDropped != nextDesktopDrop { browser.desktopMenuDropped = nextDesktopDrop }
        let menuEdge = (!prefs.sidebar && Fold.menuEdge(point, in: size, above: above, fullScreen: inFullScreen,
                                                       key: window.isKeyWindow, through: menuReach))
            || atDesktopScreenTop
        // The menu bar goes as the pointer leaves it for the tabs, and they
        // move back up from under the pointer: they stay out for as far down
        // as they were, long enough to follow them.
        pointer.dropped = browser.peeking && !prefs.sidebar ? max(pointer.dropped, browser.revealPush, browser.stripDrop) : 0
        // Just past the column's edge, beside the window rather than above
        // or below it, come off the window to get there, and not on the Dock
        // or the menu bar.
        let past = onRight ? point.x - size.width : -point.x
        let beside = prefs.sidebar && past > 0 && past < Fold.overshoot
            && point.y >= 0 && point.y < size.height
        let overshot = beside && pointer.crossing
            && NSScreen.screens.contains { $0.visibleFrame.contains(screen) }
        pointer.crossing = inWindow || overshot
        let last = pointer.last
        pointer.last = point
        let now = ProcessInfo.processInfo.systemUptime
        // Flung off the window through the column's edge (idea 1144): out at
        // once, as the edge would have brought it had the pointer been seen
        // there. Only with the column folded by hand, which comes at once
        // from its edge; one hidden for good waits for the pointer to settle.
        // Not while dragging something out of the window, and not with the
        // window against its screen's edge, where the pointer stops at the
        // edge itself or goes on to the display beyond (left as it was).
        let flung = prefs.sidebar && !prefs.sideHides && !browser.peeking
            && NSEvent.pressedMouseButtons == 0
            && Fold.flung(from: last, to: point, size: size, right: onRight)
            && !Fold.againstScreenEdge(window, right: onRight)
            && last.map { NSWindow.windowNumber(at: window.convertPoint(toScreen: $0), belowWindowWithWindowNumber: 0) } == window.windowNumber
        if flung { pointer.flungUntil = now + Fold.flingHold }
        // Flung out, the column waits a moment for the pointer to come back,
        // while it is still beside the window on that side.
        let flingHeld = prefs.sidebar && now < pointer.flungUntil && past > 0
            && point.y >= 0 && point.y < size.height
        let frontColumn = Fold.frontColumn(sidebar: prefs.sidebar, key: window.isKeyWindow, main: window.isMainWindow)
        if browser.peeking {
            pass()
            // Where the pointer is decides for the column in front, as at
            // its edge below. Still ask what's under it: a popover opened
            // from the column holds it out even past its width.
            let top = NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0)
            let onWindow = frontColumn || top == window.windowNumber
            let onOwnPanel = Fold.ownPanel(top, of: window)
            // Floating, the column stands a gap in from the edge, and its
            // edge to pull reaches half its width past it.
            let reach = prefs.sidebar ? prefs.columnWidth + (floating ? Metrics.cardGap + 5 : 0) : Metrics.strip + pointer.dropped - browser.revealPush
            // An extension's popup hangs from its button in the column: the
            // column stays out while it is up, or the popup is left hanging
            // from nothing (see ExtensionPopup).
            let popup = if #available(macOS 15.4, *) { ExtensionPopup.shared.isUp } else { false }
            // The edge held: the column stays out for the whole drag. Measured
            // against the width saved before it, or the strip's, the pointer
            // counted as off the column halfway and it slid away (#1462).
            let over = onOwnPanel || popup || holding || pointer.edgeHeld || overshot || flingHeld
                || menuEdge || (onWindow && inWindow && distance < reach)
            if over != inside { inside = over }
            peek(over)
        } else if menuEdge || (inWindow && distance >= 0),
                  distance < (prefs.sidebar && prefs.sideHides ? Fold.hiddenZone(window, right: onRight, at: screen.y) : Fold.edge),
                  // Not with the button held: a drag in the page, a text
                  // selection or Airtable's own sidebar edge pulled, came
                  // to the edge and the column slid out over it mid-drag.
                  Fold.edgeBrings(pressed: NSEvent.pressedMouseButtons),
                  // In full screen, not from the corner where macOS brings
                  // the window's buttons down with the menu bar: the column
                  // came out over them there, on the way to the red one (#241).
                  !(prefs.sidebar && window.styleMask.contains(.fullScreen) && size.height - point.y < Fold.fullScreenCorner) {
            // Ask what's under the pointer only when the column's window
            // isn't in front: another app's window over it shouldn't bring
            // it out. In front, a window manager's floating panel can
            // cover the screen's outermost points without covering the column,
            // so position decides, even with picture in picture over the edge.
            guard menuEdge || frontColumn || NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == window.windowNumber
            else { return pass() }
            if !prefs.sidebar, Fold.rising(from: last, to: point) { pass() }
            // In the wide band of a column hidden for good, and still on its
            // way out of the window: the wait starts again, so a pointer only
            // crossing to the window beside doesn't bring the column.
            if prefs.sidebar, prefs.sideHides, distance >= Fold.trueEdge,
               Fold.outward(from: last, to: point, right: onRight) { pass() }
            // Off the very edge of a column hidden for good: ask the page
            // what is there before the dwell is out (idea 1308).
            if prefs.sidebar, prefs.sideHides, distance >= Fold.trueEdge { EdgeAsk.ask(window, at: point) }
            if arriving == nil { arrive() }
        } else if flung {
            pass()
            peek(true)
            // Gone in again once the hold is over, should the pointer not
            // move again before then.
            DispatchQueue.main.asyncAfter(deadline: .now() + Fold.flingHold + 0.01) { follow() }
        } else if overshot {
            // Off the window, so whatever is under the pointer isn't it. The
            // wait starts again with every move: the column comes once the
            // pointer stops, not while it is on its way somewhere else.
            // Unless it is pinned against the screen's own edge, with no
            // display beyond: it has nowhere else to be going. A window kept
            // off the screen's edge by a tiling window manager's gaps
            // otherwise always waited here, and a hand still settling after
            // the fling started the wait again with every move. Not with the
            // Dock hidden on that side, which the same push brings out.
            let further = NSPoint(x: screen.x + (onRight ? 1 : -1), y: screen.y)
            if NSScreen.screens.contains(where: { NSMouseInRect(further, $0.frame, false) })
                || Fold.dockHides(right: onRight) {
                arrive(resting: true)
            } else {
                pass()
                peek(true)
            }
        } else {
            pass()
        }
    }

    /// ⌘S's icons-only column: open with its titles over the page once the
    /// pointer is on the icons, as a column folded by ⌘S comes out at the
    /// edge, and back to its icons a moment after the pointer leaves it
    /// (idea 1604). ⌘S while it is open gives it its titles for good.
    private func followIcons(in window: NSWindow) {
        let screen = NSEvent.mouseLocation
        let point = window.convertPoint(fromScreen: screen)
        let size = window.frame.size
        let inWindow = point.x >= 0 && point.x < size.width && point.y >= 0 && point.y < size.height
        let distance = onRight ? size.width - point.x : point.x
        let top = NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0)
        let front = Fold.frontColumn(sidebar: true, key: window.isKeyWindow, main: window.isMainWindow)
        let onOwnPanel = Fold.ownPanel(top, of: window)
        // Not from the corner where full screen brings the window's buttons.
        let corner = window.styleMask.contains(.fullScreen) && size.height - point.y < Fold.fullScreenCorner
        let popup = if #available(macOS 15.4, *) { ExtensionPopup.shared.isUp } else { false }
        let open = Fold.iconsOpen(opened: prefs.iconsOpened, over: inWindow && !corner && (front || top == window.windowNumber),
                                  distance: distance, width: prefs.columnWidth, pressed: NSEvent.pressedMouseButtons,
                                  holding: onOwnPanel || popup || holding || pointer.edgeHeld
                                      || browser.namingInColumn || Bench.iconsHeld)
        if open {
            if let leaving { leaving.cancel(); self.leaving = nil }
            // A hover's answer, not a slide: the hand is already on its tile,
            // and the titles are out within a frame or two of it.
            if !prefs.iconsOpened { withAnimation(Motion.quick) { prefs.iconsOpened = true } }
        } else if prefs.iconsOpened, leaving == nil {
            let going = DispatchWorkItem {
                leaving = nil
                guard prefs.iconsOpened, !browser.namingInColumn, !holding else { return }
                withAnimation(Motion.quick) { prefs.iconsOpened = false }
            }
            leaving = going
            DispatchQueue.main.asyncAfter(deadline: .now() + Fold.grace, execute: going)
        }
    }

    /// Whether the window numbered `top`, the one under the pointer, is a
    /// panel, popover or menu of Search's that may hang from `window`'s
    /// column, and so holds it out. Not another browser window or a small
    /// one, nor what hangs from those: with two windows side by side, the
    /// column brought out by a pointer crossing to the other stayed out for
    /// as long as the pointer was over there.
    static func ownPanel(_ top: Int, of window: NSWindow) -> Bool {
        guard top != window.windowNumber, var under = NSApp.windows.first(where: { $0.windowNumber == top }) else { return false }
        while let parent = under.parent { under = parent }
        return under === window || !(Browsers.browser(for: under) != nil || LittleWindow.owning(under) != nil)
    }

    static func frontColumn(sidebar: Bool, key: Bool, main: Bool) -> Bool {
        sidebar && (key || main)
    }

    /// Whether a move of the pointer from `last` to `point`, both in the
    /// window's own coordinates, left the window through the column's
    /// side (`right`, or the left): from inside the window to past that
    /// edge, crossing its line between the window's top and bottom. Between
    /// two samples of a fast hand the pointer can go from the page to well
    /// past the edge, and was never seen at the edge or just past it at
    /// all (idea 1144). Zen counts the crossing, and so does this.
    static func flung(from last: NSPoint?, to point: NSPoint, size: CGSize, right: Bool) -> Bool {
        guard let last, last.x >= 0, last.x < size.width, last.y >= 0, last.y < size.height else { return false }
        let edge = right ? size.width : 0
        let past = right ? point.x - size.width : -point.x
        guard past > 0, point.x != last.x else { return false }
        // Where the move crossed the edge's line: within the window's height,
        // not off its top or bottom corner on the way somewhere above or below.
        let t = (edge - last.x) / (point.x - last.x)
        let y = last.y + (point.y - last.y) * t
        return y >= 0 && y < size.height
    }

    /// Whether the window's `right` (or left) side lies on its screen's own
    /// edge, or past it.
    static func againstScreenEdge(_ window: NSWindow, right: Bool) -> Bool {
        guard let screen = window.screen?.frame else { return true }
        return againstScreenEdge(window.frame, screen: screen, right: right)
    }

    static func againstScreenEdge(_ window: CGRect, screen: CGRect, right: Bool) -> Bool {
        right ? window.maxX >= screen.maxX - 1 : window.minX <= screen.minX + 1
    }

    /// Whether the Dock hides on the screen's `right` (or left) edge, and
    /// comes out there when the pointer pushes against it.
    static func dockHides(right: Bool) -> Bool {
        guard let dock = UserDefaults(suiteName: "com.apple.dock"), dock.bool(forKey: "autohide") else { return false }
        return dock.string(forKey: "orientation") == (right ? "right" : "left")
    }

    /// The pointer on the edge: out at once, or after the dwell when the
    /// column is folded for good, and always for the strip, whose edge is
    /// the way to the menu bar, and for the pointer just past the edge.
    private func arrive(resting: Bool = false, after wait: TimeInterval = Fold.dwell) {
        guard resting || !prefs.sidebar || prefs.sideHides else { return peek(true) }
        pass()
        let coming = DispatchWorkItem {
            arriving = nil
            // Pressed during the wait: the hand is at work in the page.
            guard resting || Fold.edgeBrings(pressed: NSEvent.pressedMouseButtons) else { return }
            // Off the very edge, over a button of the page's, the band is
            // the page's: the column comes from the edge itself (idea 1308).
            if !resting, prefs.sidebar, let window = pointer.window {
                let point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
                let distance = onRight ? window.frame.width - point.x : point.x
                switch Fold.edgeComes(distance: distance, pageHas: EdgeAsk.pageHas(window, at: point)) {
                case false?: return
                case nil:
                    // The page has yet to answer: a moment more, unless it
                    // is too busy to, and the band stays its own.
                    guard !EdgeAsk.late else { return }
                    EdgeAsk.ask(window, at: point)
                    return arrive(after: 0.02)
                case true?: break
                }
            }
            peek(true)
            // Asked again shortly: a pointer gone on to another app's window
            // meanwhile, its moves never heard, left the column out until it
            // came back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if browser.peeking { follow() } }
        }
        arriving = coming
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: coming)
    }

    /// The pointer crossed the edge without stopping.
    private func pass() {
        guard let arriving else { return }
        arriving.cancel()
        self.arriving = nil
    }

    /// Out at once; in only once the pointer has stayed away for the grace,
    /// counted from when it left rather than from its latest move.
    private func peek(_ out: Bool) {
        guard !browser.floatingSidebarHeld else { return }
        if out {
            if let leaving {
                leaving.cancel()
                self.leaving = nil
            }
            guard !browser.peeking else { return }
            browser.peek(true)
        } else {
            guard leaving == nil else { return }
            let going = DispatchWorkItem {
                leaving = nil
                guard !browser.floatingSidebarHeld, !browser.namingInColumn, !holding else { return }
                browser.peek(false)
            }
            leaving = going
            DispatchQueue.main.asyncAfter(deadline: .now() + Fold.grace, execute: going)
        }
    }

    /// The title bar's own view holds the three buttons and the resting
    /// circles drawn over them while the app is behind (see RestingLights),
    /// so hiding it hides both, and hidden buttons take no clicks.
    private func hideLights() {
        guard let bar = browser.window?.standardWindowButton(.closeButton)?.superview else { return }
        // In full screen the buttons are macOS's to show, in the bar that
        // comes down with the menu bar; hidden or slid away here, they were
        // missing from it, or out of reach behind the column (#241).
        if browser.window?.styleMask.contains(.fullScreen) == true {
            bar.layer?.removeAnimation(forKey: "fold")
            LightsRide.place(bar, offset: 0, hidden: false)
            return
        }
        if prefs.sidebar {
            // Ridden frame by frame with the column (LightsRide), unless it fades.
            if Motion.fadesColumn {
                Fold.slide(bar, off: lightsGone, by: prefs.columnWidth, right: onRight, inset: lightsInset)
            } else {
                LightsRide.place(bar, offset: lightsOffset, inset: lightsInset, hidden: lightsGone)
            }
        } else {
            let drop = browser.stripDrop
            Fold.slide(bar, off: lightsOff, by: Metrics.strip + drop, up: true, inset: CGSize(width: 0, height: -drop))
        }
    }

    /// The window in front's title bar, for the bench.
    static var titlebar: NSView? {
        Links.window?.standardWindowButton(.closeButton)?.superview
    }

    /// Bumped by every slide, so one that was overtaken doesn't hide the
    /// lights on its way out.
    private static var slides = 0

    /// Drop an overtaken slide when the column changes sides.
    static func reset(_ bar: NSView, hidden: Bool) {
        slides += 1
        bar.layer?.removeAnimation(forKey: "fold")
        LightsRide.place(bar, offset: 0, hidden: hidden)
    }

    /// The lights ride with the column, as everything else in its corner
    /// does. Shown or hidden at once, they stood in their place while the
    /// column was still sliding in under them, and vanished before it had
    /// gone. So they come in from the chosen edge and go back off it, on the
    /// column's own spring (Motion.fold, in Core Animation's terms) — from
    /// wherever they are, when the pointer turns back halfway. `up` sends
    /// the strip's lights off the top edge.
    static func slide(_ bar: NSView, off: Bool, by width: CGFloat, up: Bool = false,
                      right: Bool = false, inset: CGSize = .zero) {
        slides += 1
        let turn = slides
        guard let layer = bar.layer else {
            bar.isHidden = off
            return
        }
        LightsRide.position(bar, layer: layer, offset: 0, inset: inset)
        // Faded in place with the column (Browser.moveColumn).
        if !up, Motion.fadesColumn {
            layer.removeAnimation(forKey: "fold")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = bar.isHidden ? 0 : (layer.presentation()?.opacity ?? 1)
            fade.toValue = off ? 0 : 1
            fade.duration = Motion.fade
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            bar.isHidden = false
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                MainActor.assumeIsolated {
                    guard turn == slides else { return }
                    layer.removeAnimation(forKey: "fold")
                    bar.isHidden = off
                }
            }
            layer.add(fade, forKey: "fold")
            CATransaction.commit()
            return
        }
        // With Reduce Motion on, the column comes and goes at once, and the
        // lights with it.
        if Motion.reduced {
            layer.removeAnimation(forKey: "fold")
            bar.isHidden = off
            return
        }
        // Up is +y in a superview that isn't flipped, -y in one that is.
        let path = up ? "transform.translation.y" : "transform.translation.x"
        let gone: CGFloat = up ? ((bar.superview?.isFlipped ?? false) ? -width : width)
            : (right ? width : -width)
        let other = up ? "transform.translation.x" : "transform.translation.y"
        let moving = layer.animation(forKey: "fold") != nil
        // A slide still running on the other axis — the layout was switched
        // halfway — is simply let go.
        if moving, (layer.animation(forKey: "fold") as? CABasicAnimation)?.keyPath == other {
            layer.removeAnimation(forKey: "fold")
        }
        let still = layer.animation(forKey: "fold") != nil
        let from = still
            ? (layer.presentation()?.value(forKeyPath: path) as? CGFloat ?? 0)
            : (bar.isHidden ? gone : 0)
        let to: CGFloat = off ? gone : 0
        guard from != to else {
            layer.removeAnimation(forKey: "fold")
            bar.isHidden = off
            return
        }
        let spring: CABasicAnimation
        if let slide = Motion.slide(out: !off) {
            // The column's eased slide (Slide the column in and out).
            spring = CABasicAnimation(keyPath: path)
            spring.timingFunction = CAMediaTimingFunction(name: off ? .easeIn : .easeOut)
            spring.duration = slide
        } else {
            let fold = Motion.fold(out: !off)
            let bounce = CASpringAnimation(keyPath: path)
            bounce.mass = 1
            bounce.stiffness = pow(2 * .pi / fold.response, 2)
            bounce.damping = 4 * .pi * fold.damping / fold.response
            bounce.duration = bounce.settlingDuration
            spring = bounce
        }
        spring.fromValue = from
        spring.toValue = to
        spring.fillMode = .forwards
        spring.isRemovedOnCompletion = false
        bar.isHidden = false
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                guard turn == slides else { return }
                layer.removeAnimation(forKey: "fold")
                bar.isHidden = off
            }
        }
        layer.add(spring, forKey: "fold")
        CATransaction.commit()
    }
}

/// The window's buttons, slid off the window's edge with the column and back
/// on the column's own frames. Slid by an animation of Core Animation's of
/// their own on the same spring, they started a frame or two ahead of the
/// column each way, measured frame by frame (Bench foldframes "track"): the
/// column moves on SwiftUI's frames, worked out on the main thread, and
/// Core Animation's ran on without it. Here each frame of the column's
/// offset puts the buttons there too, in the same pass, so they are on
/// screen together, and a stalled frame holds both.
private struct LightsRide: ViewModifier, Animatable {
    var offset: CGFloat
    var inset: CGSize
    /// The offset wholly off the window's edge, where they are hidden.
    let away: CGFloat
    let rides: Bool

    var animatableData: AnimatablePair<CGFloat, CGSize.AnimatableData> {
        get { AnimatablePair(offset, inset.animatableData) }
        set { offset = newValue.first; inset.animatableData = newValue.second }
    }

    func body(content: Content) -> some View {
        content.background(LightsRider(offset: offset, inset: inset, hidden: abs(offset) >= abs(away) - 0.5, rides: rides))
    }

    /// The buttons' bar at `offset`, out of sight once wholly off the edge.
    @MainActor static func place(_ bar: NSView, offset: CGFloat, inset: CGSize = .zero, hidden: Bool) {
        guard let layer = bar.layer else {
            bar.isHidden = hidden
            return
        }
        layer.removeAnimation(forKey: "fold")
        position(bar, layer: layer, offset: offset, inset: inset)
        if bar.isHidden != hidden { bar.isHidden = hidden }
    }

    @MainActor static func position(_ bar: NSView, layer: CALayer, offset: CGFloat, inset: CGSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The slide is the layer's. The inset stays when the slide ends, so
        // AppKit needs it too: slid on the layer alone, a button took its
        // clicks a gap away from where it was drawn. No view's frame moves.
        let origin = NSPoint(x: -inset.width, y: -inset.height)
        if bar.bounds.origin != origin { bar.setBoundsOrigin(origin) }
        layer.setAffineTransform(CGAffineTransform(translationX: offset, y: 0))
        CATransaction.commit()
    }
}

/// Where LightsRide reaches the window: updated with every frame of the
/// offset it is handed.
private struct LightsRider: NSViewRepresentable {
    let offset: CGFloat
    let inset: CGSize
    let hidden: Bool
    let rides: Bool

    func makeNSView(context: Context) -> NSView { Rider() }

    func updateNSView(_ view: NSView, context: Context) {
        guard rides, let window = view.window, !window.styleMask.contains(.fullScreen),
              let bar = window.standardWindowButton(.closeButton)?.superview else { return }
        LightsRide.place(bar, offset: offset, inset: inset, hidden: hidden)
    }

    private final class Rider: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The shadow the column or the strip casts over the page while it is out.
/// It draws past their edge, where a slide by their own size doesn't take
/// it: sliding away, the column was gone and its shadow still lay along the
/// window's edge, until it vanished at once (#441). So it goes with the
/// slide, from full to nothing, and is gone when they are. The slide itself
/// stays their size: the window's buttons ride in the column's corner by
/// exactly that much.
private struct FoldShadow: ViewModifier {
    var x: CGFloat = 0
    var y: CGFloat = 0
    /// Cast from a ground laid behind: the strip has no ground of its own,
    /// and a shadow from the row itself fell from every title and icon.
    /// Combined with the slide, this comes first and the offset second: the
    /// offset moves only what it wraps, and a ground laid outside it
    /// stayed where the column or the strip had been, a blank band over the
    /// page until the slide was over.
    var behind = false
    var strength: Double = 1
    /// Left out where the window's glass is to show through (see Glass.swift).
    var ground = true
    /// Round, for the column floating over the page as a card.
    var corner: CGFloat = 0

    func body(content: Content) -> some View {
        let color = Color.black.opacity(0.14 * strength)
        if behind {
            content.background {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(ground ? Palette.ground : Color.clear)
                    .shadow(color: color, radius: 20, x: x, y: y)
            }
        } else {
            content.shadow(color: color, radius: 20, x: x, y: y)
        }
    }
}

/// The pointer's moves, wherever it goes, while something is folded: over
/// this app's windows, and over everything else while another app is in
/// front, since the edge is still the edge with Search behind.
@MainActor
private final class Pointer {
    weak var window: NSWindow?
    /// The pointer is over the window, or just went off the column's edge from
    /// it and hasn't gone further.
    var crossing = false
    /// How far down the strip has been while out, with the menu bar over or
    /// above it in full screen (Fold.follow).
    var dropped: CGFloat = 0
    /// Where the pointer was at the move before, in the window's own
    /// coordinates.
    var last: NSPoint?
    /// Until when a column brought out by a fling off the window's edge
    /// stays out for the pointer to come back (see Fold.flung).
    var flungUntil: TimeInterval = 0
    /// The column's edge is held: its width is the drag's, not yet saved,
    /// and the pointer can be anywhere along the drag (#1462).
    var edgeHeld = false
    private var local: Any?
    private var global: Any?
    /// The window's own say on mouse-moved events, given back when the
    /// watch ends.
    private var accepted = false

    func start(_ moved: @escaping @MainActor () -> Void) {
        guard local == nil, let window else { return }
        crossing = false
        last = nil
        flungUntil = 0
        // The pointer's moves reach the monitor wherever it is over the
        // window, not only over what tracks it — for as long as the watch
        // lasts, and no longer.
        accepted = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { event in
            MainActor.assumeIsolated { moved() }
            return event
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { _ in
            MainActor.assumeIsolated { moved() }
        }
    }

    func stop() {
        guard local != nil || global != nil else { return }
        if let local { NSEvent.removeMonitor(local) }
        if let global { NSEvent.removeMonitor(global) }
        local = nil
        global = nil
        window?.acceptsMouseMovedEvents = accepted
    }
}

/// What a page has yet to draw while it grows (see Browser.cover): its
/// own colour, never in the way of the pointer.
final class FoldCover: NSView {
    /// Pages about to grow with ⌘S, whose new room a cover is coming for:
    /// the stage doesn't clear their ground for it as well (see
    /// PaneStage.backPages).
    @MainActor static let coming = NSHashTable<WKWebView>.weakObjects()

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { true }
}

/// Settings › The column folded away › A loading line (idea 269): with the
/// tabs out of sight nothing said a page was coming, since the ring is on
/// its tab. A hairline along the page's top, as far as WebKit says the page
/// has come, only until its document is in (PageView.documentIn): WebKit's
/// own measure sits at a third from the document's arrival until its last
/// image or tracker, and a page already there to read read as stuck. Drawn
/// by a layer watching the view, so the page's progress never makes SwiftUI
/// lay anything out again.
struct LoadingLine: NSViewRepresentable {
    let web: WKWebView?

    func makeNSView(context: Context) -> LineView { LineView() }
    func updateNSView(_ view: LineView, context: Context) { view.watch(web) }
    static func dismantleNSView(_ view: LineView, coordinator: ()) { view.watch(nil) }

    final class LineView: NSView {
        private let line = CALayer()
        private var watched: [NSKeyValueObservation] = []
        private weak var web: WKWebView?
        /// What the bench reads: shown, and how far along.
        private(set) var shown = false
        private(set) var fraction: Double = 0

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            line.backgroundColor = NSColor.controlAccentColor.cgColor
            line.opacity = 0
            line.anchorPoint = .zero
            layer?.addSublayer(line)
        }

        required init?(coder: NSCoder) { nil }

        /// Seen, never pressed.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }

        func watch(_ next: WKWebView?) {
            guard next !== web || (next == nil && !watched.isEmpty) else { return }
            watched = []
            web = next
            guard let next else { show(false, 0, animated: false); return }
            let changed: (WKWebView) -> Void = { [weak self] web in
                MainActor.assumeIsolated { self?.show(Self.loading(web), web.estimatedProgress, animated: true) }
            }
            watched = [
                next.observe(\.estimatedProgress, options: [.new]) { web, _ in changed(web) },
                next.observe(\.isLoading, options: [.new]) { web, _ in changed(web) },
            ]
            if let page = next as? PageView {
                watched.append(page.observe(\.documentIn, options: [.new]) { web, _ in changed(web) })
            }
            show(Self.loading(next), next.estimatedProgress, animated: false)
        }

        /// Loading, as far as the line goes: until the document is in.
        private static func loading(_ web: WKWebView) -> Bool {
            web.isLoading && (web as? PageView)?.documentIn != true
        }

        override func layout() {
            super.layout()
            place(animated: false)
        }

        private func show(_ loading: Bool, _ progress: Double, animated: Bool) {
            let was = shown
            // Already stopped: the page's progress goes on after its document
            // is in, and must not cut the line's run to the end short.
            if !loading, !was, animated { return }
            fraction = loading ? max(0.08, progress) : (was ? 1 : 0)
            shown = loading
            CATransaction.begin()
            // A new load starts from the left at once, not run back to it.
            CATransaction.setDisableActions(!animated || (loading && !was))
            CATransaction.setAnimationDuration(0.2)
            place(animated: animated)
            if loading {
                line.opacity = 0.9
            } else if was {
                // Run to the end, then fade, as a line that just stopped
                // halfway reads as a page that didn't come.
                CATransaction.setCompletionBlock { [weak self] in
                    guard let self, !self.shown else { return }
                    CATransaction.begin()
                    CATransaction.setAnimationDuration(0.3)
                    self.line.opacity = 0
                    CATransaction.commit()
                }
            } else {
                line.opacity = 0
            }
            CATransaction.commit()
        }

        private func place(animated: Bool) {
            line.frame = CGRect(x: 0, y: 0, width: bounds.width * fraction, height: 2)
        }
    }
}

/// The loading line for the tab in front, following its view as it is
/// built, woken or let go.
struct TabLoadingLine: View {
    @ObservedObject var tab: Tab

    var body: some View {
        LoadingLine(web: tab.isWeb ? tab.built : nil)
            .frame(height: 2)
            .allowsHitTesting(false)
    }
}
