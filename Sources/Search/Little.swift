import SwiftUI

// A small window for a link from another app, and for a tab you already
// have (Open in Small Window): the page, and a thin line over it with the
// site, Open in Search and nothing else — to read and close, or to keep.
// Arc calls it Little Arc; the idea came to Search as #227.
//
// On for a new install, in Settings › General; an install from before it
// was the default keeps it off, and a link from Mail opens in the browser's
// window, as it always did, until it is turned on (see
// Preferences.settleLittleLinks).
//
// The page is a tab of its own, as a peek is (see Peek.swift), only in a
// window of its own: Open in Search moves it into the browser's row, where
// the space on screen is, loaded as it is and nothing loaded twice.
//
// It comes alone. The browser's window stays where it was — closed, in the
// Dock, behind another app — until Open in Search asks for it (see
// Links.little).

@MainActor
final class LittleWindow: NSObject, NSWindowDelegate {
    /// Open ones, each until it is closed or kept.
    private static var open: [LittleWindow] = []

    let tab: Tab
    /// Taken out of the row, rather than opened for a link. A quit puts it back.
    private(set) var lifted = false
    /// The space it was lifted from: a quit writes it back there, not into
    /// whatever space is on screen then.
    private(set) var liftedSpace: UUID?
    /// The browser it was opened for: the planet for ⌃Tab when no window is in front.
    private weak var browser: Browser?
    /// The space chosen for its page (see Links.open), whose sign-ins it
    /// loaded with; nil for the space of the window it was opened for.
    let chosenSpace: UUID?
    /// The space whose sign-ins its page loaded with, fixed when it opens:
    /// a later switch in the window it was opened for, or a rehome, leaves
    /// the page's sign-ins as they were. A script reads it as the window's
    /// `space` (Scripting.swift).
    let loadedSpace: UUID
    private let window: NSWindow
    private var kept = false
    /// Placed a step down from another one, not where anybody put it: the
    /// place is not worth keeping until it is moved or resized. Closed in
    /// any order, a stack of them walked the kept place across the screen.
    private var cascaded = false
    /// What it says for a moment at its foot: "Address copied".
    private let note = LittleNote()
    /// The list of other spaces under Open in's chevron.
    let spaces = LittleSpaces()
    /// What its page asks with alert(), confirm() and prompt().
    let asks = LittleAsks()
    /// No smaller than this, by hand or from a kept place.
    private static let smallest = NSSize(width: 420, height: 320)

    /// A link from another app, in a small window in front of it.
    /// `front: false` makes it without showing it — for the bench, which
    /// must never put a window on screen.
    static func show(_ url: URL, for browser: Browser, front: Bool = true, space: UUID? = nil) {
        let tab = Tab(configuration: Web.configuration(space: space ?? browser.spaceID))
        browser.prepare(tab)
        tab.go(to: url)
        show(tab, for: browser, front: front, space: space)
    }

    /// A page already made for it: a new window a small window's page asked
    /// for (see Browser's createWebViewWith), which WebKit loads itself, or
    /// a tab lifted out of the row (`lifted`).
    static func show(_ tab: Tab, for browser: Browser, front: Bool = true, lifted: Bool = false, space: UUID? = nil) {
        // Not in the row until kept: extensions are told of it here, as of a
        // peek (see Extensions.openedAside). A tab lifted from the row is
        // told once the row has let it go (Extensions.follow), not twice.
        if #available(macOS 15.4, *), !lifted { Extensions.of(browser.profileID).openedAside(tab) }
        // A page a small window's page opened has its opener's sign-ins
        // (WebKit hands it the opener's configuration), whatever space the
        // browser's window shows by now; a lifted tab has its row's.
        let opener = lifted ? nil : tab.opener.flatMap(holding)
        let over = front && !Store.testing && !lifted && StayBehind.overFullScreenApp()
        let little = LittleWindow(tab: tab, browser: browser, space: space,
                                  loaded: space ?? opener?.loadedSpace ?? browser.spaceID, overFullScreen: over)
        little.lifted = lifted
        little.liftedSpace = lifted ? browser.spaceID : nil
        // A tab from the row has its own history: back from its first page
        // goes nowhere, as in the row, rather than closing the window.
        if lifted { tab.leave = nil }
        // A step down and in from the newest one on screen, so that five
        // links from Mail are five windows you can see are there, not one
        // on top of four.
        if let last = open.last(where: { $0.window.isVisible }) {
            little.window.cascadeTopLeft(from: last.window.cascadeTopLeft(from: .zero))
            little.cascaded = true
        }
        open.append(little)
        watchKeys()
        watch()
        // Never a test run's in front: a probe started hidden stays off every screen.
        guard front, !Store.testing else { return }
        // On the desktop you are on, another app's full screen too (see
        // `behavior`), never a switch to the desktop Search last had.
        OneWindow.onActiveSpace(little.window, after: nil) { little.window.makeKeyAndOrderFront(nil) }
        little.came(over: StayBehind.takeCameOver())
        // It has the keys already, with the app in full screen still the app
        // in front: making Search that is what switches desktops.
        if over { return }
        // Asked again if the app in front didn't hand the front over: the
        // address field from any app is a panel that never made Search the
        // app in front, so a plain activate() left the window behind (#1494).
        // This window alone: the browser's stay behind the app it came
        // from (idea 1675).
        Links.comeForward(alone: true)
    }

    /// The small windows open now, newest last — for the bench.
    static var all: [LittleWindow] { open }

    /// Closed as its button closes it — for the bench.
    func close() { window.performClose(nil) }

    /// What it draws, for the bench's picture of it.
    var contentView: NSView? { window.contentView }

    /// Its window, for the bench to press keys on, and what its foot says.
    var windowNumber: Int { window.windowNumber }
    var said: String? { note.text }

    /// The small window a key was pressed in, if it was one.
    static func owning(_ window: NSWindow?) -> LittleWindow? {
        guard let window else { return nil }
        return open.first { $0.window === window }
    }

    /// The small window a tab is the page of, if it is one's.
    static func holding(_ id: Tab.ID) -> LittleWindow? {
        open.first { $0.tab.id == id }
    }

    /// Tabs lifted out of this window's row. A quit writes them back into
    /// it (see Browser.writeSession); a link from another app is not one
    /// of them, and goes when its window does.
    static func parked(beside browser: Browser, space: UUID) -> [Tab] {
        open.filter { $0.browser === browser && $0.space(in: browser) == space }.map(\.tab)
    }

    /// The space a lifted tab is written into: the one it came from, or the
    /// one on screen once that space has been deleted.
    private func space(in browser: Browser) -> UUID? {
        guard lifted, let liftedSpace else { return nil }
        return browser.spaces.contains { $0.id == liftedSpace } ? liftedSpace : browser.spaceID
    }

    /// The browser window a tab was lifted from is closing, with another of
    /// its profile still open: that one keeps the tab now, so a quit still
    /// writes it down, and ⇧⌘T after closing it still finds a row.
    static func rehome(from leaving: Browser, to heir: Browser) {
        for little in open where little.browser === leaving {
            little.browser = heir
            // Its page's delegate too, or a crash there reached the
            // closed window, or nobody, and the page stayed white.
            // Only the delegate: prepare would undo the handlers this window
            // set on the tab after it (leave, onZoom).
            little.tab.delegate = heir
            if let space = little.liftedSpace, !heir.spaces.contains(where: { $0.id == space }) {
                little.liftedSpace = heir.spaceID
            }
        }
    }

    /// A space's sign-ins changed: a small window whose page loaded in it
    /// opens again with the space's other store, as its tabs in the windows
    /// do (see Browser.setSpaceSignIns).
    static func rehome(in space: UUID) {
        for little in open where little.loadedSpace == space {
            // An extension's page has its own configuration, as Move to
            // Space leaves it: not a site whose sign-ins the space holds.
            guard little.tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil else { continue }
            little.tab.rehome(in: space, includingBench: true)
            // Its page is drawn here, not by the row: build the new view
            // now, rather than leave the window blank until something asks.
            _ = little.tab.wake()
        }
    }

    /// The small windows' tabs as the Mac stacks their windows, the one in
    /// front first; any never shown after them, newest first. The browser's
    /// switcher shows them in this order, beside its tabs.
    static var stacked: [Tab.ID] {
        // The Mac lists windows it has never shown too, oldest first: only
        // the ones on screen have a place in the stack.
        let stack = NSApp.orderedWindows.filter(\.isVisible)
        let depth = { (little: LittleWindow) in stack.firstIndex { $0 === little.window } ?? stack.count }
        return open.reversed().enumerated()
            .sorted { (depth($0.element), $0.offset) < (depth($1.element), $1.offset) }
            .map(\.element.tab.id)
    }

    /// ⌃Tab in a small window: the browser's switcher as it looks from
    /// here, the tabs as the planet and the small windows as its moons,
    /// walked from this moon. One for all of them, so the moons' order is
    /// the same whichever one it starts in; it shows over the one it started
    /// in, its home.
    static let switcher = TabSwitcher()

    /// The browser whose tabs are the planet for this gesture: the window
    /// in front, as Open in Search takes.
    private(set) static weak var planet: Browser?

    /// The last one brought forward on a test run, which never puts one
    /// on a screen — for the bench.
    private(set) static var fronted: Tab.ID?

    /// The last one ⌘P printed on a test run, which shows no print sheet.
    private(set) static var printed: Tab.ID?

    /// In front, with the keys, as a click on it would leave it.
    func front() {
        guard !Store.testing else { return LittleWindow.fronted = tab.id }
        if window.isMiniaturized { window.deminiaturize(nil) }
        OneWindow.onActiveSpace(window, after: nil) { window.makeKeyAndOrderFront(nil) }
        if let app = StayBehind.takeCameOver() { came(over: app) }
        Links.comeForward(alone: true)
    }

    /// The app it was opened over for a link, to hand the front back to
    /// when it closes (reported by email): closed, the Mac made the
    /// browser's window key and brought it over the app you were in. Nil
    /// once a browser window has been used meanwhile, and for one opened
    /// from inside Search: closing it then leaves Search as it is.
    private(set) var cameOver: pid_t?
    private var cameOverAt: TimeInterval = 0

    /// Opened over `app`, now or at `at` (the bench's clock).
    func came(over app: pid_t?, at: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        cameOver = app
        cameOverAt = at
    }

    /// A browser window made key: the person went to the browser, so a
    /// small window closed after that leaves Search in front. Not in the
    /// moment the small window comes in, when macOS may make the browser's
    /// window key on its way (see StayBehind).
    static func browserWindowBecameKey(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        for little in open where little.cameOver != nil && now - little.cameOverAt >= StayBehind.window {
            little.cameOver = nil
        }
    }

    /// Whom closing a small window hands the front back to: the app it came
    /// over, when it is the window in use (in front, with the keys), no
    /// other small window is on screen to take the keys, and the browser
    /// wasn't used meanwhile (`cameOver` is nil then). Nil leaves the
    /// front to the Mac, which gives it to Search's next window.
    nonisolated static func handBack(cameOver: pid_t?, own: pid_t, inUse: Bool, othersShown: Bool) -> pid_t? {
        guard let cameOver, cameOver != own, inUse, !othersShown else { return nil }
        return cameOver
    }

    /// The app handed the front on a test run, which activates nothing —
    /// for the bench.
    private(set) static var handedBack: pid_t?

    /// Closed by its button, ⌘W, Escape or a swipe back (not Open in
    /// Search): the app it came over goes back in front, before the Mac
    /// can bring the browser's window over it.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let others = LittleWindow.open.contains { $0 !== self && $0.window.isVisible && !$0.window.isMiniaturized }
        let inUse = Store.testing || (NSApp.isActive && window.isKeyWindow)
        guard let pid = LittleWindow.handBack(cameOver: cameOver, own: ProcessInfo.processInfo.processIdentifier,
                                              inUse: inUse, othersShown: others)
        else { return true }
        cameOver = nil
        guard !Store.testing else {
            LittleWindow.handedBack = pid
            return true
        }
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return true }
        // Its own front window only, as it was: never all of its windows.
        if #available(macOS 14, *) { NSApp.yieldActivation(to: app) }
        app.activate(options: [])
        return true
    }

    /// How it sits among the Mac's desktops (idea 1557): over whatever is
    /// on screen, another app in full screen included, as the floating
    /// video and the address field from any app do. A plain window could
    /// only open on a desktop of its own: over an app in full screen, macOS
    /// slid away to the desktop, and closed there, the app you were in
    /// seemed gone until the Dock brought it back. Such a window can't go
    /// full screen or into Split View itself, where it stopped answering;
    /// the green button zooms it, and Open in Search (⌘O) is the way to a
    /// whole window.
    ///
    /// It moves to the desktop you are on whenever it is made active, not
    /// only for the moment it is ordered in (reported by email): Search is
    /// made the app in front a moment after the window is ordered in, and
    /// by then OneWindow.onActiveSpace had already taken the move back, so
    /// over an app in full screen that activation slid you to another
    /// desktop to show it. With the move kept, being made active never
    /// switches desktops: the window comes to the one on screen.
    nonisolated static let behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary, .fullScreenDisallowsTiling, .moveToActiveSpace]

    /// The card the switcher is on, or the one clicked: a small window
    /// forward, or a tab in its browser window.
    static func commit(picking id: Tab.ID? = nil) {
        guard let target = switcher.finish(picking: id) else { return }
        if let little = holding(target) { little.front() } else { planet?.bringForward(target) }
    }

    /// Letting go of ⌃, and a click while the switcher is up, in whichever
    /// small window it is up in. The browser windows' own monitors hear
    /// these too, and leave them: a small window isn't theirs.
    private static var watching: [Any] = []

    private static func watch() {
        guard watching.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .leftMouseDown], handler: { event in
            guard switcher.active, let little = owning(event.window), switcher.home == little.tab.id
            else { return event }
            if event.type == .flagsChanged {
                if !ShortcutStore.shared.recentHeld(event.modifierFlags) { commit() }
                return event
            }
            // As in a browser window (Browser.clickTabSwitcher): ⌃ is held,
            // and a ⌃-click is a right-click to AppKit, so the switcher
            // takes the click before any view does.
            guard let height = little.window.contentView?.bounds.height else { return event }
            let at = event.locationInWindow
            return switcher.click(at: CGPoint(x: at.x, y: height - at.y), pick: { commit(picking: $0) }, close: { id in
                if let card = holding(id) { card.act(.close, in: switcher) } else { planet?.act(.close, onCard: id, in: switcher) }
            }) ? nil : event
        }) {
            watching.append(monitor)
        }
        watching.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { switcher.cancel() } })
        watching.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                if Browsers.isBrowserWindow(window) { browserWindowBecameKey() }
            }
        })
    }

    /// Over another app in full screen, a panel that doesn't activate
    /// Search, as the address field from any app and the floating video
    /// are: macOS lets only such a panel of an app with a Dock icon onto
    /// another app's full-screen desktop. A plain window, whatever its
    /// collection behavior, opened on another desktop and took you there
    /// (reported by email, twice). Anywhere else, a plain window as before.
    static func make(overFullScreen: Bool) -> NSWindow {
        let frame = NSRect(x: 0, y: 0, width: 900, height: 640)
        let style: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
        guard overFullScreen else {
            return NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        }
        // Said as it is made: macOS doesn't take the style in later.
        let panel = OverPanel(contentRect: frame, styleMask: style.union(.nonactivatingPanel), backing: .buffered, defer: false)
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isExcludedFromWindowsMenu = false
        return panel
    }

    private final class OverPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
        // A panel closes on Escape by itself; the page has it first here
        // (see take).
        override func cancelOperation(_ sender: Any?) {}
    }

    private init(tab: Tab, browser: Browser, space: UUID?, loaded: UUID, overFullScreen: Bool = false) {
        self.tab = tab
        self.browser = browser
        self.chosenSpace = space
        self.loadedSpace = loaded
        window = Self.make(overFullScreen: overFullScreen)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = Self.smallest
        window.collectionBehavior = Self.behavior
        if let frame = Self.remembered {
            window.setFrame(frame, display: false)
        } else if let screen = Self.screen {
            window.setFrame(Self.aside(window.frame.size, in: screen.visibleFrame), display: false)
        } else {
            window.center()
        }
        window.delegate = self
        let id = tab.id
        window.contentView = NSHostingView(rootView: LittleView(tab: tab, note: note, asks: asks, keep: { [weak self] in self?.keep() },
                                                             keepIn: { [weak self] in self?.keep(in: $0) },
                                                             spaces: spaces,
                                                             home: { [weak self] in self?.home })
            .overlay {
                TabSwitcherOverlay(
                    switcher: LittleWindow.switcher,
                    tab: { id in LittleWindow.holding(id)?.tab ?? LittleWindow.planet?.tabs.first { $0.id == id } },
                    current: id, host: id,
                    pick: { LittleWindow.commit(picking: $0) }
                )
            })
        // Back from the page it opened on is back to before it opened: a
        // swipe closes it (see PageView.leave).
        tab.leave = { [weak self] in self?.close() }
        // A zoom said at this window's foot, not the browser's behind it,
        // where Browser.prepare pointed it; kept, the tab is prepared again
        // and says it there.
        tab.onZoom = { [weak note] _, value in note?.say("\(Int((value * 100).rounded()))%") }
    }

    /// Its own key monitor, the only one that handles a small window's keys.
    /// A browser window's (ContentView.watchKeys) leaves them alone: a link
    /// that launched the app has no browser window at all, and a key the
    /// page should have first was gone before it got there.
    private static var keys: Any?

    private static func watchKeys() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in handle(event) }
    }

    /// A key press on the app, before its window has it: nil when a small
    /// window took it.
    static func handle(_ event: NSEvent) -> NSEvent? {
        // A sheet over it, a name and a password asked for or a file to
        // choose, takes the close button and the keys: ⌘W still closes the
        // window, sheet and all. Left to the menu, it went to the browser's
        // window behind.
        if let sheet = event.window, let parent = sheet.sheetParent, let little = owning(parent) {
            guard event.shortcutCharacters == "w",
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
            parent.endSheet(sheet, returnCode: .cancel)
            // On the next turn: the sheet's own answer goes first.
            DispatchQueue.main.async { little.close() }
            return nil
        }
        guard let little = owning(event.window) else { return event }
        if little.pageFirst(event) { return event }
        if little.take(event) { return nil }
        if little.leaveCaretKey(event) { return nil }
        return event
    }

    /// ⌘[ and ⌘] while the page has the keyboard go to the page first, as
    /// in the browser's window (ContentView.pageFirst): an editor outdents
    /// and indents with them. WebKit sends one the page leaves unused back
    /// through the app, and then it is this window's Back or Forward.
    /// Several, as PageView.handed keeps: pressed twice before WebKit
    /// answered, the first came back as a stranger and went to the menu,
    /// which ran Back in the browser's window.
    private static var passed: [NSEvent] = []

    private func pageFirst(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers, key == "[" || key == "]",
              let page = tab.built, window.firstResponder === page else { return false }
        if let index = LittleWindow.passed.firstIndex(where: { PageView.same($0, event) }) {
            LittleWindow.passed.remove(at: index)
            return false
        }
        // One the page used never comes back: none older than two seconds.
        LittleWindow.passed.removeAll { event.timestamp - $0.timestamp > 2 }
        LittleWindow.passed.append(event)
        return true
    }

    /// An arrow bound to a command, while the caret is in a field here, is
    /// the field's. Delivered directly so the menu bar never runs the command
    /// on the window behind (#1734).
    private func leaveCaretKey(_ event: NSEvent) -> Bool {
        guard let combo = KeyCombo(event: event), combo.movesCaret,
              ShortcutStore.shared.customCommand(on: combo) != nil,
              event.window?.firstResponder is NSTextView || tab.typing || tab.built?.inputContext != nil
        else { return false }
        if ContentView.deliverCaretKey(event) { return true }
        let stolen = ContentView.silenceCaretEquivalents()
        if !stolen.isEmpty { DispatchQueue.main.async { ContentView.restoreCaretEquivalents(stolen) } }
        return false
    }

    /// Its keys, before the browser's: ⌃Tab goes to the other small
    /// windows, ⌘O keeps it, Escape and ⌘W close it, and the page's own
    /// commands — copying its address, reloading it, zooming it, back and
    /// forward, previous and next among the small windows — act on this
    /// page, on whatever keys Settings › Shortcuts gives them. Left to the
    /// menus, they acted on the browser's tab, in a window behind this one
    /// or none, and said so there if anywhere. Everything else is the page's.
    func take(_ event: NSEvent) -> Bool {
        // Handle the toggle before spacesKey dismisses the menu on a modified key.
        let combo = KeyCombo(event: event)
        if combo == LittleSpaces.shortcut, LittleSpaces.shortcutAvailable,
           !OpenInPill.choices(home: home).others.isEmpty {
            if !event.isARepeat { spaces.toggle() }
            return true
        }
        if spaces.open, spacesKey(event) { return true }
        if let combo {
            let keys = ShortcutStore.shared
            if combo == keys.key(for: "tabs.copyAddress") { copy(markdown: false); return true }
            if combo == keys.key(for: "tabs.copyMarkdown") { copy(markdown: true); return true }
            if combo == keys.key(for: "view.reload") { tab.reload(fromOrigin: false); return true }
            if combo == keys.key(for: "view.reloadOrigin") { tab.reload(fromOrigin: true); return true }
            // By the same factor as the browser's window, and remembered
            // for the site the same way (see Tab.magnify).
            if combo == keys.key(for: "view.zoomIn") { tab.magnify(by: 1.1); return true }
            if combo == keys.key(for: "view.zoomOut") { tab.magnify(by: 1 / 1.1); return true }
            if combo == keys.key(for: "view.actualSize") { tab.resetZoom(); return true }
            // An arrow the text system uses moves the caret in this page.
            if combo.movesCaret, tab.typing || tab.built?.inputContext != nil { return false }
            if combo == keys.key(for: SiteDataReload.command) {
                if !event.isARepeat { tab.clearSiteAndReload() }
                return true
            }
            if combo == keys.key(for: "tabs.back") { tab.back(); return true }
            if combo == keys.key(for: "tabs.forward") { tab.forward(); return true }
            if combo == keys.key(for: "tabs.backHistory") {
                if !event.isARepeat { Rewind.show(tab, back: true, in: window) }
                return true
            }
            if combo == keys.key(for: "tabs.forwardHistory") {
                if !event.isARepeat { Rewind.show(tab, back: false, in: window) }
                return true
            }
            // Previous and next tab walk the small windows, not the row
            // in the window behind this one.
            if combo == keys.key(for: "tabs.next") { step(1); return true }
            if combo == keys.key(for: "tabs.previous") { step(-1); return true }
            if let id = Self.pageCommands.first(where: { combo == keys.key(for: $0) }) {
                if !event.isARepeat { run(id) }
                return true
            }
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.shortcutCharacters
        let switcher = LittleWindow.switcher
        // ⌃Tab, or the key Settings › Shortcuts gave the switcher.
        if let backwards = ShortcutStore.shared.recentSwitch(event) {
            // A Tab held down doesn't race through them.
            guard !event.isARepeat else { return true }
            if !switcher.active {
                let browser = Browsers.front ?? self.browser
                LittleWindow.planet = browser
                switcher.partners = browser?.switcherPartners ?? [:]
            }
            switcher.step(fromMoon: tab.id, moons: LittleWindow.stacked,
                          planet: LittleWindow.planet?.switcherPlanet ?? [], backwards: backwards)
            return true
        }
        // While the switcher is up, ⌃ and the arrows move through it; any
        // other key puts it away. Escape does nothing else: it would close
        // this window too, on the way out of the switcher.
        if switcher.active {
            if ShortcutStore.shared.recentOnly(flags) {
                let direction: TabSwitcher.Direction? = switch event.keyCode {
                case 123: .left
                case 124: .right
                case 125: .down
                case 126: .up
                default: nil
                }
                if let direction {
                    switcher.move(direction)
                    return true
                }
            }
            // ⌃W, ⌃R, ⌃M, ⌃O on the card picked, a moon or a tab, when
            // Settings › Tabs has them on.
            if Shared.prefs.switcherKeys, let action = TabSwitcher.Action(event), let id = switcher.selectedID {
                guard !event.isARepeat else { return true }
                if let little = LittleWindow.holding(id) {
                    little.act(action, in: switcher)
                } else {
                    LittleWindow.planet?.act(action, onCard: id, in: switcher)
                }
                return true
            }
            switcher.cancel()
            if event.keyCode == 53 { return true }
        }
        // Return answers what the page asks, as in a sheet; not in a prompt,
        // whose own field sends it. Escape closes a link's window, question
        // and all; a lifted tab stays, its question answered no.
        if let question = asks.first, flags.isEmpty {
            if event.keyCode == 36 || event.keyCode == 76, question.kind == .alert || question.kind == .confirm {
                if !event.isARepeat, Date().timeIntervalSince(question.asked) > 0.5 { asks.answer(question, ok: true) }
                return true
            }
            if event.keyCode == 53, lifted {
                asks.answer(question, ok: false)
                return true
            }
        }
        // Escape is a link's way out. A lifted tab is one of yours, and a
        // page's own Escape closing it lost it: ⌘W or the window's button.
        if event.keyCode == 53 && flags.isEmpty && !lifted || key == "w" && flags == .command {
            window.performClose(nil)
            return true
        }
        if key == "o" && flags == .command {
            keep()
            return true
        }
        return false
    }

    /// The rest of the page's commands, which the menus ran on the browser
    /// window's tab behind this one (#2548): ⇧⌘W closed that window with
    /// all its tabs, ⌘P printed its page, ⇧⌘V loaded the clipboard there.
    /// Here they are this page's, from their keys and from the menu bar
    /// (Browser.littleInFront). Find, Duplicate and Float have nowhere to
    /// go in a small window, and do nothing rather than act behind it.
    static let pageCommands = [
        "file.closeWindow", "file.print", "file.savePage", "file.exportPDF",
        "edit.copyCleanLink", "tabs.pasteAndGo", "tabs.mute", "view.reader",
        "view.dusk", "bookmarks.add", "edit.find", "tabs.duplicate", "view.float",
    ]

    /// One of them on this page.
    func run(_ id: String) {
        switch id {
        case "file.closeWindow":
            window.performClose(nil)
        case "file.print":
            guard tab.isWeb else { return NSSound.beep() }
            // A test run has no one to cancel the sheet: which page, said.
            guard !Store.testing else { return LittleWindow.printed = tab.id }
            Browser.printing(tab.web).runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        case "file.savePage":
            browser?.savePage(tab)
        case "file.exportPDF":
            browser?.exportPDF(tab)
        case "edit.copyCleanLink":
            guard let url = tab.address else { return NSSound.beep() }
            CleanLink.copy(url)
            note.say("Clean link copied")
        case "tabs.pasteAndGo":
            pasteAndGo()
        case "tabs.mute":
            // An empty handler, not nil: see Tab.discard (#1031).
            tab.web.pauseAllMediaPlayback {}
            Store.interacted(with: tab.web)
            note.say("Paused")
        case "view.reader":
            tab.toggleReader { [weak self] worked in
                if !worked { self?.note.say("Nothing to read on this page") }
            }
        case "view.dusk":
            guard let browser, browser.canDusk(tab) else { return NSSound.beep() }
            browser.dusk(!tab.dusked, tab)
        case "bookmarks.add":
            // No card to edit it on here: said, as with the bookmarks door hidden.
            guard let said = browser?.bookmarkWithoutCard(tab) else { return NSSound.beep() }
            note.say(said)
        default:
            NSSound.beep()
        }
    }

    /// ⇧⌘V as in the browser's window: while you type it pastes without
    /// formatting, never loading the clipboard over what you're typing in;
    /// otherwise the place, or a search, in this page.
    private func pasteAndGo() {
        if tab.typing || tab.built?.inputContext != nil || window.firstResponder is NSTextView {
            _ = window.firstResponder?.tryToPerform(#selector(NSTextView.pasteAsPlainText(_:)), with: nil)
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string),
              let url = browser?.destination(for: text.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return NSSound.beep() }
        tab.go(to: url)
    }

    /// While the list of other spaces is out: Escape puts it away, the
    /// arrows walk it, Return opens the page in the one marked. Anything
    /// else puts it away and goes on as it would.
    private func spacesKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let ids = OpenInPill.choices(home: home).others.map(\.space)
        guard flags.isEmpty, !ids.isEmpty else { spaces.close(); return false }
        switch event.keyCode {
        case 53:
            spaces.close()
        case 125, 126:
            let step = event.keyCode == 125 ? 1 : -1
            let here = spaces.marked.flatMap { ids.firstIndex(of: $0) }
            let next = here.map { min(max($0 + step, 0), ids.count - 1) } ?? (step > 0 ? 0 : ids.count - 1)
            spaces.marked = ids[next]
        case 36, 76:
            guard let marked = spaces.marked else { spaces.close(); return true }
            spaces.close()
            keep(in: marked)
        default:
            spaces.close()
            return false
        }
        return true
    }

    /// Previous and next tab, while this window has the keys: the other
    /// small windows. One window has nowhere to go, and the row behind
    /// stays where it is either way.
    private func step(_ direction: Int) {
        // In the order they were opened: by their stacking, the one just
        // left is always next, and with three the third is never reached.
        let ids = LittleWindow.open.map(\.tab.id)
        guard ids.count > 1, let here = ids.firstIndex(of: tab.id) else { return }
        let index = ((here + direction) % ids.count + ids.count) % ids.count
        LittleWindow.holding(ids[index])?.front()
    }

    /// A letter pressed on this window's card in a switcher (see
    /// TabSwitcher.Action): closed, reloaded, muted, or kept in the row.
    func act(_ action: TabSwitcher.Action, in switcher: TabSwitcher) {
        switch action {
        case .close:
            switcher.remove(tab.id)
            close()
        case .reload:
            tab.reload()
        case .mute:
            tab.toggleMute()
            switcher.redraw()
        case .keep:
            // Going to it in the row: nothing left to switch between here.
            switcher.cancel()
            keep()
        }
    }

    /// Its page's address on the pasteboard, plain or as a Markdown link,
    /// said at the foot of the window as the browser's window says it.
    private func copy(markdown: Bool) {
        guard let url = tab.address else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown ? Browser.markdownLink(Browser.ownTitle(of: tab), url) : url.absoluteString, forType: .string)
        note.say(markdown ? "Link copied" : "Address copied")
    }

    /// Into the browser's row, after the tab on screen (never among the
    /// pins), and in front; the small window goes. The one time a link in
    /// a small window brings the browser's window: the window in front, or
    /// one brought back for it, or the one showing the space chosen for it.
    /// With no window for that space, it isn't kept (see askAgain).
    func keep() {
        guard let browser = destination() else { return askAgain() }
        keep(into: browser)
    }

    /// The space Open in names: the one chosen for it, or else the one
    /// keep() puts it in, the space on screen in the window in front.
    var home: UUID? { chosenSpace ?? Browsers.frontBrowser.spaceID }

    /// Open in another space, from the menu beside Open in: into a window
    /// showing that space, reopened there with its sign-ins when they
    /// differ (see Browser.receive), as Move to Space does — asked first
    /// when the page has form entries that would be lost.
    func keep(in space: UUID) {
        guard space != home else { return keep() }
        guard Spaces.known[space] != nil else { return }
        let go = { [weak self] in
            guard let self, !self.kept, let browser = Browsers.window(showing: space) else { return }
            self.keep(into: browser)
        }
        guard !tab.shy, tab.store !== Spaces.store(for: space) else { return go() }
        let name = Spaces.known[space]?.name ?? "that Space"
        tab.unsaved { unsaved in
            guard unsaved else { return go() }
            Ask.sure("Open in “\(name)”?",
                     detail: "This page has unsaved form entries. It will reopen in “\(name)” with that Space’s sign-ins, so the entries may be lost.",
                     confirm: "Open", then: go)
        }
    }

    func keep(into browser: Browser) {
        kept = true
        asks.drop()
        // In the row, back from the first page goes nowhere, as any tab's.
        tab.leave = nil
        // Its page out of this window first: closed, the window isn't let
        // go of, and its page stage, still watching the tab, took the page
        // back from the browser's window, which stayed black until another
        // tab was picked (#2477, Open in another space with its own sign-ins).
        window.contentView = nil
        // As a tab moved from another window is: this window's delegate,
        // and this window's space, with its sign-ins.
        browser.receive(tab)
        window.close()
        guard let front = browser.window else { return }
        // Put away in the Dock, it stayed there (#95).
        if front.isMiniaturized { front.deminiaturize(nil) }
        front.makeKeyAndOrderFront(nil)
    }

    /// A page opened in a space chosen for it goes to a window showing that
    /// space, not the one on screen, so it keeps those sign-ins. Nil once
    /// that space is gone, and while spaces are off.
    private func destination() -> Browser? {
        guard let chosenSpace else { return Browsers.ensureWindow() }
        return Browsers.window(showing: chosenSpace)
    }

    /// Its space gone, the page goes nowhere else: the panel asks again
    /// which space it opens in, and the small window goes. With spaces off
    /// the space is still there, and the small window stays as it is.
    private func askAgain() {
        guard let chosenSpace, Spaces.known[chosenSpace] == nil, let url = tab.address else { return }
        LinkChooserPanel.shared.ask(url, sender: nil)
        window.close()
    }

    /// Stepping away puts the switcher away, and makes this the one ⌃Tab
    /// comes back to first.
    func windowDidResignKey(_ notification: Notification) {
        spaces.close()
        let switcher = LittleWindow.switcher
        if switcher.home == tab.id { switcher.cancel() }
        guard !kept else { return }
        switcher.left(tab, alive: Set(LittleWindow.open.map(\.tab.id)))
    }

    /// The last place used, given back only while a screen still shows most
    /// of it, as the floating video's is: a screen removed since the last
    /// visit must not strand the next link off screen.
    private static var remembered: NSRect? {
        guard let text = Store.settings.string(forKey: "little.frame") else { return nil }
        let frame = NSRectFromString(text)
        guard [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite),
              frame.width >= smallest.width, frame.height >= smallest.height else { return nil }
        return NSScreen.screens.contains {
            let seen = $0.visibleFrame.intersection(frame)
            return !seen.isNull && seen.width * seen.height > 0.6 * frame.width * frame.height
        } ? frame : nil
    }

    /// Where one goes with no place kept: toward the right of the screen,
    /// beside what you were reading rather than over the middle of it, as
    /// Little Arc's (idea 1446). Inside the visible frame, clear of the menu
    /// bar and the Dock, a little in from the edge and a little above the
    /// middle, as center() puts a window; smaller only when the screen is.
    nonisolated static func aside(_ size: NSSize, in visible: NSRect) -> NSRect {
        let inset: CGFloat = 24
        let width = min(size.width, max(visible.width - inset * 2, 0))
        let height = min(size.height, max(visible.height - inset * 2, 0))
        let x = visible.maxX - inset - width
        // A third of the room left over above it, two below, as center() does.
        let y = visible.minY + ((visible.height - height) * 2 / 3).rounded(.down)
        return NSRect(x: x.rounded(.down), y: max(y, visible.minY), width: width, height: height)
    }

    /// The screen a new one opens on: the one with the pointer, where you
    /// are working, as the address field from any app opens on.
    private static var screen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }

    /// Not in full screen: the screen's whole size, given back to a window
    /// that is not in full screen, covered the menu bar.
    private func rememberFrame() {
        guard !window.styleMask.contains(.fullScreen) else { return }
        Store.settings.set(NSStringFromRect(window.frame), forKey: "little.frame")
    }

    func windowDidMove(_ notification: Notification) {
        guard window.isVisible else { return }
        cascaded = false
        rememberFrame()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        cascaded = false
        rememberFrame()
    }

    func windowWillClose(_ notification: Notification) {
        if !cascaded { rememberFrame() }
        // Quitting writes a lifted page back into the row (see
        // Browser.writeSession). Taking it off the list here would forget it.
        if Browsers.quitting { return }
        if LittleWindow.switcher.home == tab.id { LittleWindow.switcher.cancel() }
        asks.shut()
        tab.leave = nil
        let owner = browser
        let from = owner.flatMap { self.space(in: $0) }
        // Out of the list before the session is written, so a closed one
        // isn't put back into the row.
        LittleWindow.open.removeAll { $0 === self }
        // Closed, a lifted tab is a tab closed: ⇧⌘T brings it back.
        if lifted, !kept { owner?.rememberLifted(tab) }
        if !kept { tab.close() }
        // Kept, it is in the row on screen, maybe another space's: the one
        // it came from still forgets it, or a relaunch would bring it twice.
        if let from { owner?.dropLifted(tab, from: from) }
    }
}

/// The page, and the line over it: the site, and Open in Search when there
/// is somewhere to keep it (an extension's popup window has no such button).
struct LittleView: View {
    @ObservedObject var tab: Tab
    /// Its window's line at the foot; an extension's popup has none.
    var note: LittleNote? = nil
    /// What its page asks, over the page alone.
    var asks: LittleAsks? = nil
    let keep: (() -> Void)?
    /// Open in another space, from the menu beside Open in.
    var keepIn: ((UUID) -> Void)? = nil
    /// The list of other spaces under the chevron; none for a popup.
    var spaces: LittleSpaces? = nil
    /// The space Open in names (see LittleWindow.home).
    var home: () -> UUID? = { nil }
    /// The browser whose window this is, for the accounts under a sign-in
    /// box and the code card, laid over the page (CardsOverPage); none for
    /// a window that has no such list.
    var cards: Browser? = nil

    /// The line lies over the page, which runs up under it (LittleGlass),
    /// rather than above it; an extension's popup window (no `keep`) is
    /// the browser's and keeps the line on its ground, above the page.
    private var underLine: Bool { keep != nil && LittleGlass.on }

    var body: some View {
        ZStack(alignment: .top) {
            ZStack {
                // Out from under the line until the page is scrolled.
                WebStage(page: tab.built ?? tab.web, top: underLine ? 34 : 0)
                if let cards { CardsOverPage(browser: cards, tab: tab.id) }
                // A page that never came says so, with Try again, as in a tab.
                if let failure = tab.failure {
                    Trouble(message: failure, address: tab.failedAt ?? tab.address,
                            back: tab.canGoBack ? { tab.back() } : nil) { tab.reload() }
                        .transition(.opacity)
                }
                Swiping(pulling: tab.pulling)
            }
            .animation(Motion.quick, value: tab.failure)
            // WebKit leaves the strip it holds the page out of clear, so the
            // band would blur the window's ground there until the page is
            // scrolled: the page's own colour instead, as Safari stretches
            // a page's top up under its toolbar (underPageBackgroundColor
            // paints only an overscroll, tried 11 Dec 2026).
            .background(underLine ? tab.pageColor.map(Color.init(nsColor:)) ?? Palette.ground : Palette.ground)
            .padding(.top, underLine ? 0 : 34)
            // Under the line, whose close button and Open in stay in reach.
            if let asks { LittleAsked(asks: asks).padding(.top, 34) }
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    // Room for the window's own buttons, which sit on this line.
                    Spacer().frame(width: 64)
                    Spacer(minLength: 0)
                    Text(site)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        // The end of a long name is the part that counts: the
                        // registrable domain, which a cut tail would lose.
                        .truncationMode(.head)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(maxHeight: .infinity)
                // The line is the window's title bar: a press there moves
                // the window and a double-click does what a title bar's does
                // (fills the screen and back, as System Settings says). The
                // page's view took the clicks a title bar would have had, and
                // a double-click did nothing. Not under Open in, which is a
                // real view's to press, as a strip lying over it would be.
                .background(LittleTitleStrip(spaces: spaces))
                Group {
                    if let keep, let spaces, keepIn != nil {
                        OpenInPill(keep: keep, home: home(), spaces: spaces)
                    } else if let keep {
                        Pill("Open in Search", glass: LittleGlass.on, action: keep)
                            .help("Open in Search   ⌘O")
                    } else {
                        Spacer().frame(width: 64)
                    }
                }
                .padding(.trailing, 10)
            }
            .frame(height: 34)
            .modifier(LittleGlass.Band(on: underLine))
        }
        .overlay(alignment: .bottom) { if let note { LittleToast(note: note) } }
        .overlay { if let spaces, let keepIn { LittleSpacesMenu(spaces: spaces, home: home(), pick: keepIn) } }
        .ignoresSafeArea()
    }

    /// The page on screen — not one still on its way, which a page can
    /// start and never finish — named as the site, or as what it is when
    /// it isn't a website, and marked when it came over plain http. Only
    /// what has arrived (`committed`): the address a pop-up was asked to
    /// open is not on screen until its page is. A page with nothing of its
    /// own yet, about:blank or blob:, is its opener's, and named as that.
    private var site: String {
        let arrived = tab.committed.flatMap { url -> URL? in
            ["about", "blob"].contains(url.scheme?.lowercased() ?? "") ? nil : url
        }
        guard let url = arrived ?? opened else { return "" }
        switch url.scheme?.lowercased() {
        case "https": return SiteCard.site(url)
        case "http": return "Not secure — " + SiteCard.site(url)
        case "chrome-extension", "webkit-extension": return "Extension page"
        default: return url.absoluteString == "about:blank" ? "" : "Not a website"
        }
    }

    /// What the tab that opened this one has on screen.
    private var opened: URL? {
        guard let id = tab.opener else { return nil }
        return Browsers.all.lazy.flatMap { $0.tabs }.first { $0.id == id }?.committed
    }
}

/// The small window's line as title bar (DragStrip), but not while the
/// spaces menu is open: the strip is a real view, and would take the click
/// on the line that closes the menu, as a click anywhere off it does.
private struct LittleTitleStrip: View {
    let spaces: LittleSpaces?

    var body: some View {
        if let spaces { Watching(spaces: spaces) } else { DragStrip() }
    }

    private struct Watching: View {
        @ObservedObject var spaces: LittleSpaces

        var body: some View {
            if !spaces.open { DragStrip() }
        }
    }
}

/// The small window's line as Maps has its toolbar on macOS 26 and later:
/// a blurred band across the top, the page running up under it, and
/// the one control on it in a capsule of Liquid Glass. Before 26, the line and
/// Open in keep the window's ground, as they were. Only with Settings ›
/// Appearance › Window › Glass on: a see-through window's link windows see
/// through too; off, they look as they always did.
@MainActor
enum LittleGlass {
    static var on: Bool {
        if #available(macOS 26, *) { return Shared.prefs.glass }
        return false
    }

    /// The line's band, copied from Maps' toolbar on macOS 27: the page
    /// under the line blurred and its colors lifted, cut off on a hard
    /// edge with a light hairline. AppKit draws that edge only over an
    /// NSScrollView, never a WKWebView (tried 11 Dec 2026), so the band is
    /// Core Image filters on what lies behind it. Tuned against Maps on a
    /// dark map: Maps' band 58.4 luminance, sd 6.5; this one 55.8, sd 9.
    /// The ground itself when off.
    struct Band: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            if on {
                content
                    .background(Blur())
                    .overlay(alignment: .bottom) {
                        Color.white.opacity(0.12).frame(height: 0.5).allowsHitTesting(false)
                    }
            } else {
                content.background(Palette.ground)
            }
        }

        private struct Blur: NSViewRepresentable {
            func makeNSView(context: Context) -> Backdrop { Backdrop() }
            func updateNSView(_ view: Backdrop, context: Context) {}
        }

        final class Backdrop: NSView {
            init() {
                super.init(frame: .zero)
                wantsLayer = true
                layerUsesCoreImageFilters = true
                layer?.masksToBounds = true
                // A layer with nothing in it gets no backdrop to filter.
                layer?.backgroundColor = NSColor.white.withAlphaComponent(0.001).cgColor
                let blur = CIFilter(name: "CIGaussianBlur")
                blur?.setValue(28, forKey: kCIInputRadiusKey)
                let color = CIFilter(name: "CIColorControls")
                color?.setValue(2.0, forKey: kCIInputSaturationKey)
                color?.setValue(0.002, forKey: kCIInputBrightnessKey)
                backgroundFilters = [blur, color].compactMap { $0 }
            }

            required init?(coder: NSCoder) { nil }

            // The line's strip under it takes the presses.
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }
    }

    /// The pill's capsule: Liquid Glass from 26, the ground and its hairline before.
    struct Capsuled: ViewModifier {
        func body(content: Content) -> some View {
            if #available(macOS 26, *) {
                content.clipShape(Capsule()).glassEffect(.regular, in: Capsule())
            } else {
                content
                    .background(Palette.ground)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            }
        }
    }
}

/// Open in Search, named for the space it opens in when there is more
/// than one, with a chevron beside it for the others: a page from a link
/// can go to another space than the one picked for it, without closing it
/// and opening the link again. One space, or spaces off: Open in Search.
struct OpenInPill: View {
    let keep: () -> Void
    let home: UUID?
    @ObservedObject var spaces: LittleSpaces
    @ObservedObject private var prefs = Shared.prefs
    @State private var hovering: Part?

    private enum Part { case open, more }

    /// What the pill says, and the spaces its menu lists: every space but
    /// the one it names, each profile's in the Spaces menu's order. No
    /// menu with one space, or spaces off: Open in Search.
    @MainActor static func choices(home: UUID?) -> (label: String, others: [LinkChooser.Row]) {
        let all = Shared.prefs.usesSpaces ? LinkChooserPanel.allRows : []
        guard all.count > 1 else { return ("Open in Search", []) }
        let here = all.first { $0.space == home }
        return ("Open in \(here?.name ?? "Search")", all.filter { $0.space != here?.space })
    }

    static let font = Font.system(size: 11.5)

    var body: some View {
        let _ = prefs.usesSpaces
        let (label, others) = Self.choices(home: home)
        if !others.isEmpty {
            HStack(spacing: 0) {
                Button {
                    spaces.open = false
                    keep()
                } label: {
                    // As wide as the name, up to a point: past it, the end goes.
                    Text(label)
                        .font(Self.font)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: min(LittleSpaces.width(of: label, size: 11.5), 180))
                        .padding(.leading, 10)
                        .padding(.trailing, 8)
                        .padding(.vertical, 5)
                        .background(hovering == .open ? Palette.hover : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 ? .open : (hovering == .open ? nil : hovering) }
                .help("\(label)   ⌘O")
                Rectangle().fill(Palette.hairline).frame(width: 1)
                Button {
                    spaces.toggle()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .rotationEffect(.degrees(spaces.open ? 180 : 0))
                        .padding(.horizontal, 7)
                        .frame(maxHeight: .infinity)
                        .background(hovering == .more || spaces.open ? Palette.hover : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 ? .more : (hovering == .more ? nil : hovering) }
                .help(LittleSpaces.shortcutAvailable
                      ? "Open in Another Space   \(LittleSpaces.shortcut.display)" : "Open in Another Space")
            }
            .fixedSize()
            .modifier(LittleGlass.Capsuled())
            .animation(Motion.quick, value: hovering)
            .animation(Motion.quick, value: spaces.open)
        } else {
            Pill("Open in Search", glass: LittleGlass.on, action: keep)
                .help("Open in Search   ⌘O")
        }
    }
}

/// Whether the small window's list of other spaces is out, and the row the
/// arrows have marked: kept by the window, whose keys move through it and
/// whose Escape puts it away before it would close the window.
@MainActor
final class LittleSpaces: ObservableObject {
    static let shortcut = KeyCombo("o", shift: true)
    static var shortcutAvailable: Bool {
        ShortcutStore.shared.customCommand(on: shortcut) == nil
    }

    @Published var open = false
    @Published var marked: UUID?

    func toggle() {
        open.toggle()
        marked = nil
    }

    func close() {
        open = false
        marked = nil
    }

    /// The width a line of the system font needs, for a list and a pill
    /// only as wide as their longest name.
    static func width(of text: String, size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width) + 1
    }

    /// The longest a name in the list runs before its end goes.
    static let longest: CGFloat = 200
}

/// The other spaces, in a list drawn in the small window under its chevron,
/// as wide as the longest name (to 200 points, the rest cut), never past
/// the window's foot. A click beside it puts it away.
struct LittleSpacesMenu: View {
    @ObservedObject var spaces: LittleSpaces
    let home: UUID?
    let pick: (UUID) -> Void
    @State private var hovering: UUID?

    private static let size: CGFloat = 13
    private static let row: CGFloat = 26
    private static let header: CGFloat = 22
    private static let inset: CGFloat = 5

    var body: some View {
        let others = OpenInPill.choices(home: home).others
        if spaces.open, !others.isEmpty {
            let profiles = Set(others.map(\.profile)).count > 1
            let text = min(others.map { LittleSpaces.width(of: $0.name, size: Self.size) }.max() ?? 0, LittleSpaces.longest)
            // Icon, gap, name, and the row's own room either side.
            let width = 16 + 8 + text + 10 * 2 + Self.inset * 2 + 2
            let headers = profiles ? Set(others.map(\.profile)).count : 0
            let tall = CGFloat(others.count) * Self.row + CGFloat(headers) * Self.header + Self.inset * 2
            GeometryReader { room in
                ZStack(alignment: .topTrailing) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { spaces.close() }
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(others.enumerated()), id: \.element.space) { index, row in
                                if profiles, index == 0 || others[index - 1].profile != row.profile {
                                    Text(row.profile)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Palette.muted)
                                        .lineLimit(1)
                                        .padding(.horizontal, 10)
                                        .frame(height: Self.header, alignment: .bottomLeading)
                                }
                                line(row)
                            }
                        }
                        .padding(Self.inset)
                    }
                    // No scroller's room taken from the names: it cut short ones.
                    .scrollIndicators(.never)
                    .scrollDisabled(tall <= room.size.height - 50)
                    .frame(width: width, height: min(tall, max(room.size.height - 50, Self.row + Self.inset * 2)))
                    .background(Palette.ground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                    // Just under the pill, its right edge on the chevron's.
                    .padding(.top, 34 + 4)
                    .padding(.trailing, 10)
                    .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
    }

    private func line(_ row: LinkChooser.Row) -> some View {
        let lit = hovering == row.space || spaces.marked == row.space
        return Button {
            spaces.close()
            pick(row.space)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: row.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(row.tint ?? Palette.muted)
                    .frame(width: 16)
                Text(row.name)
                    .font(.system(size: Self.size))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: LittleSpaces.longest, alignment: .leading)
            }
            // Left-aligned by its frame, not a Spacer: the stack's spacing
            // before one took 8 points from the name and cut short ones.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: Self.row)
            .background(lit ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 ? row.space : (hovering == row.space ? nil : hovering) }
        .help(row.name)
    }
}

/// What a small window's page is asking (Browser.askInLittle), first come
/// first shown, over the page and never over the window: the close button,
/// ⌘W and Escape work whatever the page asks, however often.
@MainActor
final class LittleAsks: ObservableObject {
    @Published private(set) var questions: [PaneQuestion] = []
    private var closed = false

    var first: PaneQuestion? { questions.first }

    /// Asked of a window on its way out: answered as dismissed, or a page
    /// asking in a loop would leave one more behind.
    func ask(_ question: PaneQuestion) {
        guard !closed else { return question.answer(ok: false) }
        questions.append(question)
    }

    func answer(_ question: PaneQuestion, ok: Bool, text: String? = nil) {
        let next = first?.id == question.id
        questions.removeAll { $0.id == question.id }
        if next { first?.asked = Date() }
        question.answer(ok: ok, text: text)
    }

    /// The page gone, or into the browser's window: answered as dismissed.
    func drop() {
        let dropping = questions
        questions = []
        dropping.forEach { $0.answer(ok: false) }
    }

    func shut() {
        closed = true
        drop()
    }
}

private struct LittleAsked: View {
    @ObservedObject var asks: LittleAsks

    var body: some View {
        GeometryReader { room in
            if let question = asks.first {
                PaneQuestionCard(question: question, width: room.size.width, height: room.size.height) { ok, text in
                    asks.answer(question, ok: ok, text: text)
                }
                .id(question.id)
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: asks.questions.map(\.id))
        .allowsHitTesting(asks.first != nil)
    }
}

/// A line said for a moment, as the browser's window says it (see
/// ContentView.announcement): an address copied.
@MainActor
final class LittleNote: ObservableObject {
    @Published private(set) var text: String?
    private var hush: DispatchWorkItem?

    func say(_ text: String) {
        self.text = text
        hush?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.text = nil }
        hush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7, execute: work)
    }
}

private struct LittleToast: View {
    @ObservedObject var note: LittleNote

    var body: some View {
        ZStack {
            if let text = note.text {
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(Palette.ground, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.10), radius: 18, y: 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 24)
        .animation(Motion.settle, value: note.text)
        .allowsHitTesting(false)
    }
}

/// A website's sized pop-up or an extension's popup window: the
/// browser's tab on screen as the small window shows a page, the site over
/// it. Its tabs, checks and passwords are the browser's, as in any window.
struct PopupWindowView: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if let tab = browser.active {
            LittleView(tab: tab, keep: nil, cards: browser).id(tab.id)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 8) {
                        if let ask = browser.asking {
                            if ask.screen { ScreenQuestion(browser: browser, ask: ask) }
                            else { CaptureQuestion(browser: browser, ask: ask) }
                        }
                        if let offer = browser.offering { PasswordOffer(browser: browser, offer: offer) }
                    }
                    .padding(12)
                }
        } else {
            Palette.ground
        }
    }
}
