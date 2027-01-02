import AppKit

// Links from elsewhere. A click in Mail, in Slack, in a PDF — macOS hands the
// address to whichever app owns http, and this is how that app takes it.
//
// The bundle says it owns http and https (build.sh writes that into the
// plist); this is the other half. Addresses can arrive before the window has
// been built, so they wait here until the browser says it is ready for them.

final class Links: NSObject, NSApplicationDelegate {
    /// A keeper's socket left from an earlier Search (AppleKeeper.swift).
    private static var leftoverKeeper: Bool {
        guard #available(macOS 15.4, *) else { return false }
        return FileManager.default.fileExists(atPath: AppleKeeper.socket.path)
    }

    /// Where an address goes once there is somewhere for it to go.
    private static var deliver: ((URL) -> Void)?
    /// Addresses that arrived first.
    private static var waiting: [URL] = []
    /// The window in front's, or the first one's, once there is one.
    @MainActor static var window: NSWindow? { Browsers.front?.window ?? Browsers.primary?.window }
    /// Whether the window has been asked for on a link's behalf (summon).
    private static var summoned = false
    /// Whether the app has finished launching: a link that comes before
    /// then is what launched it (see keepWindowsAway).
    private(set) static var launched = false
    /// This launch was made for a link, or one came while it was under way.
    @MainActor private(set) static var launchedByLink = false
    /// When the app was last shown after ⌘H, and last brought in front
    /// (see watchShowing).
    private static var shownAt: Date?
    private static var activatedAt: Date?
    private static var watching: [Any] = []
    /// A first quit waits for an import worker to remove its temporary files.
    /// AppKit calls us again when that cleanup has finished.
    private var terminationPending = false
    /// Prevents repeated or concurrent exit-cleanup runs during termination.
    private var exitCleanupRunning = false
    private var exitCleanupDone = false
    private var exitCleanupClearedHistory = false

    @MainActor private static var askingToQuit = false

    /// Only the user's Quit command asks; updater and system termination
    /// still go straight through the existing cleanup below.
    ///
    /// Asks whenever Settings › General › Ask before quitting is on, or while
    /// any download is still running so ⌘Q doesn't silently stop it (#1528,
    /// idea 1154).
    @MainActor static func shouldQuit(activeDownloads: Int? = nil) -> Bool {
        guard !askingToQuit else { return false }
        let activeDownloads = activeDownloads ?? Shared.fetches.activeCount
        let confirms = Store.settings.bool(forKey: Preferences.confirmQuitKey)
        guard confirms || activeDownloads > 0 else { return true }
        askingToQuit = true
        defer { askingToQuit = false }
        let alert = NSAlert()
        alert.messageText = "Quit Search?"
        if activeDownloads == 1 {
            alert.informativeText = "A download is still in progress. Quitting now will stop it."
        } else if activeDownloads > 1 {
            alert.informativeText = "\(activeDownloads) downloads are still in progress. Quitting now will stop them."
        } else {
            alert.informativeText = "Your windows and tabs will close."
        }
        alert.addButton(withTitle: "Quit").keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Cancel")
        alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
        // Making Cancel the Return default replaces its Escape equivalent.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, event.keyCode == 53 else { return event }
            cancel.performClick(nil)
            return nil
        }
        defer { if let escape { NSEvent.removeMonitor(escape) } }
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Quitting closes every window on the way out; that isn't a window
    /// closed for good, whose tabs would go (see Browsers.closing).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard MainActor.assumeIsolated({ Tab.reviewMarkdownChanges(in: Browsers.all.flatMap(\.tabsWithMarkdownDrafts)) }) else {
            MainActor.assumeIsolated { Updater.shared.cancelRelaunch() }
            return .terminateCancel
        }
        let waiting = MainActor.assumeIsolated { Browser.cancelAllFileImports() }
        guard waiting else {
            terminationPending = false
            return MainActor.assumeIsolated {
                handleTermination(systemQuit: Links.systemQuit, prefs: Shared.prefs) {
                    sender.terminate(nil)
                }
            }
        }
        if !terminationPending {
            terminationPending = true
            Task { @MainActor in
                // Five seconds at most: an import stuck on a slow disk
                // doesn't keep Search from quitting.
                let until = Date().addingTimeInterval(5)
                while Browser.hasActiveFileImports, Date() < until {
                    try? await Task.sleep(for: .milliseconds(50))
                }
                self.terminationPending = false
                sender.terminate(nil)
            }
        }
        // Returning from AppKit's first terminate call lets MainActor finish
        // the worker continuation and remove it from Browser's registry.
        return .terminateCancel
    }

    /// Coordinates exit cleanup and session-cookie saving during quit.
    /// Shared by normal quits, AppleScript quits, and `Updater.relaunch()`.
    @MainActor
    func handleTermination(
        systemQuit: Bool,
        prefs: Preferences,
        runner: (@MainActor () async -> ExitCleanup.Result)? = nil,
        markerURL: URL = ExitCleanup.pendingMarkerURL,
        triggerQuit: @escaping @MainActor () -> Void
    ) -> NSApplication.TerminateReply {
        if exitCleanupDone {
            Browsers.quitting = true
            return .terminateNow
        }
        if exitCleanupRunning {
            return .terminateCancel
        }

        if prefs.clearOnExit {
            // Persist a marker before cleanup begins so a crash, timeout, or
            // system shutdown finishes recovery on the next launch.
            ExitCleanup.writePendingMarker(
                ExitCleanup.PendingMarker(createdAt: Date(), attempts: 0, lastIssueCount: 0, lastReason: "quit-in-progress"),
                at: markerURL
            )
            if systemQuit {
                // Do not block macOS logout, restart, or shutdown; startup
                // recovery processes the pending marker on the next launch.
                Browsers.quitting = true
                return .terminateNow
            }
            exitCleanupRunning = true
            Task { @MainActor [weak self] in
                if !prefs.clearOnExitCookies {
                    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                        if !SessionCookies.saveBeforeQuit(then: { done.resume() }) {
                            done.resume()
                        }
                    }
                }
                let result: ExitCleanup.Result
                if let runner {
                    result = await runner()
                } else {
                    result = await ExitCleanup.runAll(prefs: prefs, forQuit: true)
                }
                if result.succeeded {
                    ExitCleanup.removePendingMarker(at: markerURL)
                } else {
                    ExitCleanup.writePendingMarker(
                        ExitCleanup.PendingMarker(
                            createdAt: Date(),
                            attempts: 0,
                            lastIssueCount: result.issues.count,
                            lastReason: result.timedOut ? "timeout" : "quit-cleanup-failed"
                        ),
                        at: markerURL
                    )
                }
                guard let self else { return }
                self.exitCleanupRunning = false
                self.exitCleanupDone = true
                self.exitCleanupClearedHistory = prefs.clearOnExitHistory
                triggerQuit()
            }
            return .terminateCancel
        }

        // Feature disabled: preserve existing session-cookie save behavior.
        if !systemQuit {
            let saving = SessionCookies.saveBeforeQuit { triggerQuit() }
            if saving { return .terminateCancel }
        }
        Browsers.quitting = true
        return .terminateNow
    }

    /// A quit sent by macOS for a logout, restart or shutdown: its Apple
    /// Event says why ('why?'), one from a menu, ⌘Q or a script doesn't.
    static var systemQuit: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == AEEventClass(kCoreEventClass), event.eventID == AEEventID(kAEQuitApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(0x7768_793F)) != nil  // 'why?'
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Every window, and windows.json (see Windows.swift).
        Browsers.flush()
        // And the bookmarks or downloads list saved a moment ago, still on
        // their way to the disk.
        Disk.drain()
        // Browsers.flush() writes session/windows files, which re-creates
        // Backups/ after exit cleanup already wiped it. Re-wipe when this
        // quit cleared history so no tab-address backup survives on disk.
        if exitCleanupClearedHistory {
            Backups.wipe()
        }
        // No app an extension started stays running once Search has gone,
        // as with Chrome (idea 1549).
        if #available(macOS 15.4, *) { ExtensionNative.stopAll() }
        MainActor.assumeIsolated { Updater.shared.relaunchAfterQuit() }
    }

    /// The nearest thing to a crash reporter a browser with no server can
    /// have: nothing is sent anywhere, but a beta with no record of what
    /// went wrong is a beta nobody can fix. One line, appended, so it
    /// survives the crash that is about to end the process.
    static func watchForTrouble() {
        NSSetUncaughtExceptionHandler { exception in
            let line = "\(Date()) — \(exception.name.rawValue): \(exception.reason ?? "?")\n"
                + exception.callStackSymbols.joined(separator: "\n") + "\n\n"
            let file = Store.file("crash.log")
            if let handle = FileHandle(forWritingAtPath: file.path) {
                handle.seekToEndOfFile()
                handle.write(line.data(using: .utf8) ?? Data())
                handle.closeFile()
            } else {
                try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
                try? line.write(to: file, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Addresses come in as Apple Events, one each. Taking them straight
    /// from the event manager keeps them out of SwiftUI's hands: left to it,
    /// every address handed at launch had the window presented afresh, and
    /// five of them meant five rebuilds of the content before the window
    /// had shown once.
    func applicationWillFinishLaunching(_ notification: Notification) {
        // The proxy, before anything can fetch. It is read when BrowserProxy
        // is first asked for, and until then Search's own requests would go
        // out directly: making a store happens to ask for it early on
        // macOS 15.4, but on 14 the first update check can beat it.
        MainActor.assumeIsolated { PerfLog.install(); _ = BrowserProxy.shared }
        Links.watchForTrouble()
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handle(getURL:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
        Links.watchShowing()
        // Which app was in front before Search, for a small window to leave
        // the browser's windows behind it (StayBehind).
        MainActor.assumeIsolated { StayBehind.start() }
        // A test run takes no links from outside (see handle), so it is
        // handed one this way to launch with, taken where the Apple Event
        // would be (Tests/little_window.py).
        if Store.testing, let text = ProcessInfo.processInfo.environment["SEARCH_LINK"], let url = URL(string: text) {
            Links.take(url)
        }
    }

    /// A launch macOS doesn't call a plain one — started hidden, as `open -j`
    /// or anything asking for a hidden launch does — SwiftUI treats like the
    /// launch a link makes below: it leaves its window to whatever the launch
    /// came for, and nothing comes. The app ran with no window at all. The
    /// window is asked for here instead; started hidden, it stays hidden
    /// with the app until the app is shown.
    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftUI opens its window at launch, a link's launch included, and
        // asks nobody first (applicationShouldOpenUntitledFile isn't
        // consulted). A launch made for a small window came to read it alone,
        // and one made for the panel that asks which space, to choose one
        // (see little), so the browser's windows are put away as they come:
        // here, before the first is drawn, once more a turn later, and as
        // each is dressed. Open, with their tabs, and written down as they
        // were, until one is wanted (see Browsers.keepAway).
        MainActor.assumeIsolated { PerfLog.mark("didFinishLaunching"); Browsers.putAway() }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                Browsers.putAway()
                Links.launched = true
                LinkChooserPanel.shared.launched()
            }
        }
        // What an import left in the temporary folder when Search stopped
        // in the middle of it — a Safari export's passwords in the clear
        // among it — goes (Security).
        DispatchQueue.global(qos: .utility).async { ImportFile.sweepScratch() }
        Trim.start()
        MainActor.assumeIsolated {
            Store.networkOnFirstInput()
            Shared.prefs.followFile()
            // The address field from any app, once asked for (Launcher.swift).
            Launcher.shared.start()
            // Live folders fetched, and kept fresh (LiveFolders.swift).
            LiveFolders.start()
            // Back to a page's full screen after ⌘Tab (FullScreenReturn.swift).
            FullScreenReturn.start()
            // The Mac's screenshots in Downloads, once asked for (Screenshots.swift).
            if Shared.prefs.screenshotsInDownloads { Screenshots.shared.watch(true) }
            // The pairing with Apple Passwords the last Search kept, picked
            // up with no code while its helper still runs (AppleKeeper.swift),
            // or let go if Apple Passwords has been turned off since: a kept
            // pairing has no time limit, so none is left behind.
            // A leftover keeper's socket is checked too, both switches off.
            if Shared.prefs.applePasswords || Shared.prefs.appleStaysConnected
                || Self.leftoverKeeper {
                Task { await ApplePasswords.shared.resume() }
            }
        }
        let plain = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        if !plain {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { Links.recoverLaunchWindow(plain: false, allowFollowUp: false) }
            }
        }
        // After quitting from native Full Screen, macOS state restoration can
        // finish launching with no visible browser window until the Dock icon
        // is clicked (#2003). Check once AppKit's restoration pass has settled
        // and summon or front the browser window if none became visible.
        if !Store.testing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                MainActor.assumeIsolated { Links.recoverLaunchWindow(plain: plain, allowFollowUp: true) }
            }
        }
    }

    @objc private func handle(getURL event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        // A test run takes nothing from outside it: an address from another
        // app would bring a window forward. The bench hands links in itself.
        guard !Store.testing else { return }
        guard let text = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: text), Links.takes(url)
        else { return }
        // A page is coming: WebKit's network process starts before its tab
        // is made (Store.network).
        MainActor.assumeIsolated { Store.network() }
        let sender = Self.sender(of: event)
        Links.take(url, sender: sender?.localizedName, pid: sender?.processIdentifier)
    }

    /// The app a link was clicked in, for the panel that asks which space it
    /// opens in: its name, and where Esc goes back to. Nil when the event
    /// doesn't say.
    private static func sender(of event: NSAppleEventDescriptor) -> NSRunningApplication? {
        guard let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value, pid > 0
        else { return nil }
        return NSRunningApplication(processIdentifier: pid)
    }

    /// macOS shows a hidden app (⌘H), and brings it in front, about 40 ms
    /// before it hands it a link: by the time the link comes the app is
    /// neither hidden nor behind, so when it last was is kept here.
    private static func watchShowing() {
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { _ in
                shownAt = Date()
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                activatedAt = Date()
            },
        ]
    }

    /// Whether a link came while the app was hidden, or behind another app:
    /// it is so now, or stopped being so less than a second ago.
    static func cameWhile(_ now: Bool, endedAgo seconds: TimeInterval?) -> Bool {
        now || (seconds ?? .infinity) < 1
    }

    /// A link that came while the app was hidden (⌘H).
    @MainActor static var cameWhileHidden: Bool {
        cameWhile(NSApp.isHidden, endedAgo: since(shownAt))
    }

    /// A link that brought the app in front: one that launched it, or came
    /// while another app was in front.
    @MainActor static var broughtForward: Bool {
        !launched || cameWhile(!NSApp.isActive, endedAgo: since(activatedAt))
    }

    private static func since(_ date: Date?) -> TimeInterval? {
        date.map { Date().timeIntervalSince($0) }
    }

    /// Files and anything else the system opens with the app: an address, or
    /// a page on this Mac — an .html or .xhtml double-clicked in the Finder
    /// once Search is the Mac's browser (it says it can open them, see
    /// build.sh), which this used to drop without a word.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !Store.testing else { return }
        for url in urls where url.isFileURL || Links.takes(url) {
            Links.take(url)
        }
    }

    /// A page handed off from your iPhone or another Mac, Search being the
    /// default browser: opened as a link from another app is, and only an
    /// http or https address (see Handoff.incoming). A test run takes none.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard !Store.testing, let url = Handoff.incoming(userActivity) else { return false }
        Links.take(url)
        return true
    }

    /// The Dock icon clicked with the window closed: bring the window back
    /// rather than doing nothing, which is what a hidden-title-bar SwiftUI
    /// window does by default.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A test run started hidden stays so: another launch of the same app
        // (`open -n` of a second probe) can reach it as a reopen, and nothing
        // is brought back, made or brought forward for it.
        guard !Store.testing else { return false }
        if Browsers.reopening(anyShown: flag) { Browsers.reopen(anyShown: flag) }
        return true
    }

    /// Closing the last window leaves the app running, as Safari and Chrome
    /// do (#327): the Dock icon, ⌘N or a link brings a window back, with its
    /// tabs. Its session is written as it closes (see Browsers.closing).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// New Window and New Private Tab in the Dock icon's menu, as every
    /// browser has them (idea 1490).
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("New Window", #selector(newWindow)), ("New Private Tab", #selector(newPrivateTab))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func newWindow() {
        MainActor.assumeIsolated { Browsers.newWindow() }
    }

    /// As ⇧⌘N: into the window in front, the closed one brought back first.
    @objc private func newPrivateTab() {
        MainActor.assumeIsolated {
            Browsers.frontBrowser.newShyTab()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// The browser, once it has a window. Anything that came earlier is
    /// handed over now — but none of it before the window is on screen.
    ///
    /// Five addresses at launch used to mean five web views built before the
    /// first frame, and a window that took a second to appear instead of a
    /// third of one. Now the window comes first; the first page goes into
    /// the blank tab that is already there, and the others fill in behind
    /// it, a few frames apart, in the order they came.
    @MainActor
    static func hand(to browser: Browser) {
        // Only the first window's arrival starts the delivery; the others
        // find it running.
        guard deliver == nil else { return }
        deliver = { url in
            land(url)
            comeForward()
        }
        let early = waiting
        waiting = []
        guard let first = early.first else { return }
        onceShown { [weak browser] in
            guard let browser else { return }
            (browser.routed(first) ?? browser).arrive(first)
            comeForward()
            for (n, url) in early.dropFirst().enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 * Double(n + 1)) { [weak browser] in
                    guard let browser else { return }
                    // One a rule sends to a space opens there, in front.
                    if let routed = browser.routed(url) {
                        routed.open(url, foreground: true)
                    } else {
                        browser.open(url, foreground: false, atEnd: true, mayWait: true)
                    }
                }
            }
        }
    }

    /// An address from outside the window — a link from another app, or what
    /// was typed into the address field raised from one (Launcher.swift) —
    /// into the window in front, or one brought back for it: it lands where
    /// you are, not in the first window. Or the window, in its space, a rule
    /// of Settings › Spaces & Pins › Send links to a space sends it to (see
    /// SpaceRoutes.swift). The window it went to, which is left for the
    /// caller to bring the app forward to.
    @MainActor
    @discardableResult
    static func land(_ url: URL) -> Browser {
        let front = Browsers.ensureWindow()
        let browser = front.routed(url) ?? front
        // Sent to a space, by a rule or as everything else: the tab that has
        // it there, once the window shows that space (goToOpen looks only in
        // windows already showing it).
        if Shared.prefs.linksFindTabs, SpaceRoutes.space(forOutside: url)?.id == browser.spaceID,
           let tab = browser.openTab(for: url) {
            tab.goToSection(of: url)
            browser.bringForward(tab.id)
            return browser
        }
        arrive(url, in: browser)
        return browser
    }

    /// A link in the space chosen for it (see LinkChooser), with that
    /// space's sign-ins from its first request: in a small window, or a tab
    /// of a window showing that space. False when the space is gone or no
    /// window can show it: it opens nowhere else.
    @MainActor
    static func open(_ url: URL, in space: UUID, little: Bool) -> Bool {
        if little {
            guard let profile = Spaces.known[space]?.profileID else { return false }
            let front = Browsers.frontBrowser
            let browser = front.profileID == profile ? front : Browsers.outOfSight(profile: profile)
            LittleWindow.show(url, for: browser, space: space)
            return true
        }
        guard let browser = Browsers.window(showing: space) else { return false }
        arrive(url, in: browser)
        comeForward()
        return true
    }

    /// In a tab of `browser`, with its window in front.
    @MainActor
    private static func arrive(_ url: URL, in browser: Browser) {
        browser.arrive(url)
        // Put away in the Dock, it stayed there: bringing a window to the
        // front doesn't take it out (#95).
        if let window = browser.window, window.isMiniaturized { window.deminiaturize(nil) }
        // A hidden probe's window stays out of sight.
        if !(Store.testing && NSApp.isHidden) { browser.window?.makeKeyAndOrderFront(nil) }
    }

    /// Runs once a window is actually showing, and one turn of the run loop
    /// after that, so the frame is on the screen before the work starts.
    /// Gives up waiting after a second or so and runs anyway — a launch
    /// started hidden has a window nobody can see yet.
    @MainActor
    static func onceShown(_ then: @escaping @MainActor () -> Void, tries: Int = 0) {
        let shown = NSApp.windows.contains { $0.isVisible && $0.contentView != nil }
        if shown || tries > 40 {
            DispatchQueue.main.async { then() }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { onceShown(then, tries: tries + 1) }
        }
    }

    /// In front of the app the link was clicked in, the way a browser comes
    /// forward for Mail. Since macOS 14 an app is let in front when the app
    /// it is asked by hands the front over, and asks with `activate()`.
    /// Not every app hands it over: a link clicked in Notion, and in other
    /// apps built on Electron, left Search behind them. So if Search still
    /// isn't in front a moment later, it asks again the way it did before
    /// macOS 14.
    ///
    /// `lookedAt`: a test world opened to be looked at (./fresh.sh, with no
    /// script driving it) comes forward too — the launcher's Return there is
    /// how the launcher is tried by hand. Never one the bench drives.
    ///
    /// `alone`: only the window in front comes, a small window (idea
    /// 1675). The app's activation brought every one of its windows
    /// forward: a browser window behind the app the link was clicked in,
    /// WhatsApp, came over it with the small window, and WhatsApp seemed
    /// gone, closed with it too; a browser window in full screen took the
    /// Mac to its desktop. Activated as NSRunningApplication activates,
    /// only the key and main windows come (`aloneActivation`).
    @MainActor
    static func comeForward(lookedAt: Bool = false, alone: Bool = false) {
        // Never a test run's: a probe started hidden stays off every screen.
        guard !Store.testing || (lookedAt && !Launcher.benchDriven) else { return }
        guard #available(macOS 14, *) else {
            if alone {
                NSRunningApplication.current.activate(options: aloneActivation.union(.activateIgnoringOtherApps))
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
            return
        }
        if alone { NSRunningApplication.current.activate(options: aloneActivation) } else { NSApp.activate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard !NSApp.isActive else { return }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// How a small window brings the app in front: its own window, never
    /// all of them (see comeForward).
    nonisolated static let aloneActivation: NSApplication.ActivationOptions = []

    /// A link as another app hands one over, for the bench.
    static func arrived(_ url: URL, sender: String? = nil) { take(url, sender: sender) }

    /// What another app may hand over: a web address, an email link once
    /// Search is the Mac's email app (build.sh declares mailto), or a page on
    /// this Mac as an address. Python's webbrowser, and the apps built on it
    /// that open their local page through a file that sends you on to
    /// localhost (Jupyter's way), hands a file:// address to the default
    /// browser with "open location", not as a file to open: dropped here,
    /// nothing opened (#775), where Safari and Firefox open it.
    private static func takes(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        return scheme.hasPrefix("http") || scheme == "mailto" || url.isFileURL
    }

    private static func take(_ url: URL, sender: String? = nil, pid: pid_t? = nil) {
        // An email link: the webmail's compose page, which then goes where
        // any link from another app goes — a tab, or a small window for
        // whoever chose that. With no webmail chosen, the next app that
        // takes email links, never Search again (see Mail.handToSystem).
        if url.scheme?.lowercased() == "mailto" {
            MainActor.assumeIsolated {
                if let compose = Mail.compose(for: url) {
                    if Store.testing { Mail.seen.append("app: " + compose.absoluteString) }
                    take(compose, sender: sender, pid: pid)
                } else {
                    Mail.handToSystem(url)
                }
            }
            return
        }
        if MainActor.assumeIsolated({ if !launched { launchedByLink = true }; return little(url, sender: sender, pid: pid) }) { return }
        if let deliver {
            deliver(url)
        } else {
            waiting.append(url)
            DispatchQueue.main.async { summon() }
        }
    }

    /// In a small window of its own, for whoever chose that (see
    /// Little.swift), and nothing else: the browser's window stays where it
    /// is — closed, in the Dock, behind another app, or never opened by a
    /// launch this link made. It went through `deliver`, which brings a
    /// window back first, so the browser came up behind the small window
    /// every time. Open in Search is what brings it now.
    ///
    /// Or, for whoever turned on asking which space (see
    /// LinkChooserPanel.swift), nowhere yet: the panel asks first, and the
    /// window stays where it is unless a tab is chosen there.
    @MainActor
    private static func little(_ url: URL, sender: String?, pid: pid_t?) -> Bool {
        let prefs = Shared.prefs
        let markdown = LocalMarkdown.accepts(url, enabled: prefs.localMarkdown)
        // A site sent to a space opens there, with that space's sign-ins.
        if SpaceRoutes.space(for: url) != nil { return false }
        if prefs.linksFindTabs, goToOpen(url, includingSmallWindows: !markdown && prefs.littleLinks, markdown: markdown) { return true }
        if markdown { return false }
        if asksSpace(for: url) {
            keepWindowsAway()
            LinkChooserPanel.shared.ask(url, sender: sender, pid: pid)
            return true
        }
        guard prefs.littleLinks else { return false }
        openLittle(url)
        return true
    }

    /// Which space a web address opens in, asked before anything loads, for
    /// whoever turned that on: while there is more than one space, in all
    /// the profiles, to choose from. With one, the link goes as it always did.
    @MainActor
    private static func asksSpace(for url: URL) -> Bool {
        let prefs = Shared.prefs
        // The count last: it reads every profile's spaces from disk.
        return prefs.asksSpaceForLinks && prefs.usesSpaces && ["http", "https"].contains(url.scheme?.lowercased() ?? "")
            && LinkChooserPanel.allRows.count > 1
    }

    /// A small window for `url`, and the browser's windows left where they
    /// are: for a link from another app, and for the address field from
    /// any app with its small window asked for (Launcher.submit).
    @MainActor
    static func openLittle(_ url: URL, for asked: Browser? = nil) {
        keepWindowsAway()
        // The browser's windows stay behind the app it came over (idea 1834).
        if !Store.testing { StayBehind.smallWindowComing() }
        // The space and sign-ins of the window in front, on screen or not.
        let browser = asked.flatMap { !$0.isPopup ? $0 : nil } ?? Browsers.frontBrowser
        LittleWindow.show(url, for: browser)
    }

    /// The browser's windows kept away for a link that launched the app, as
    /// a launch's are, or one that came while it was hidden (⌘H): the app is
    /// shown again with every window it had (see watchShowing), and the
    /// browser's came up beside the small window or the panel, as if the
    /// link had opened twice.
    @MainActor
    private static func keepWindowsAway() {
        guard !launched || cameWhileHidden else { return }
        Browsers.keepAway()
        Browsers.putAway()
    }

    /// Reuse a small window only when external links are allowed there.
    /// Then look for the page in each browser window's current space
    /// (Browser.openTab), starting with the window in front: the tab found
    /// goes to the link's section. Only the space chosen for links no rule
    /// names, if one is: the page open in another has other sign-ins. False
    /// when none has it.
    @MainActor
    static func goToOpen(_ url: URL, includingSmallWindows: Bool, markdown: Bool) -> Bool {
        let page = Browser.pageKey(url)
        if includingSmallWindows, let little = LittleWindow.all.last(where: { !$0.tab.shy && !$0.tab.bench && Browser.shows(page: page, in: $0.tab) }) {
            if !Store.testing { StayBehind.smallWindowComing() }
            little.tab.goToSection(of: url)
            little.front()
            return true
        }
        let windows = [Browsers.front].compactMap { $0 } + Browsers.all.reversed()
        let space = SpaceRoutes.space(forOutside: url)?.id
        for browser in windows where browser.isOpen && (space == nil || browser.spaceID == space) {
            guard let tab = browser.openTab(for: url, markdown: markdown) else { continue }
            // Windows a small window's launch kept off screen come back
            // first, all of them, as Open in Search brings them.
            Browsers.bringBack()
            tab.goToSection(of: url)
            browser.bringForward(tab.id)
            comeForward()
            return true
        }
        return false
    }

    /// A link that launches the app arrives as an Apple Event, taken above,
    /// and SwiftUI — seeing a launch that came to open something rather than
    /// a plain one — leaves its window for that event to open. It never sees
    /// the event, so nothing opened it: every link clicked in another app
    /// while Search was closed launched it with no window and the page
    /// nowhere. SwiftUI's delegate is asked instead for what a plain launch
    /// gets, its window; a single window, so asking twice can't make two.
    @MainActor
    private static func summon() {
        guard deliver == nil, window == nil, !summoned else { return }
        summoned = true
        _ = NSApp.delegate?.applicationOpenUntitledFile?(NSApp)
    }

    /// Ensures cold launch ends with a visible browser window when macOS state
    /// restoration (such as after quitting from native Full Screen, #2003) or a
    /// non-default launch left none.
    @MainActor
    private static func recoverLaunchWindow(plain: Bool, allowFollowUp: Bool) {
        let windows = NSApp.windows
        let action = Browsers.launchRecovery(
            plain: plain,
            keptAway: Browsers.keptAway,
            hidden: NSApp.isHidden,
            testing: Store.testing,
            hasLittle: !LittleWindow.all.isEmpty,
            hasBrowserWindow: !Browsers.browserWindows(in: windows).isEmpty,
            hasShownBrowserWindow: Browsers.hasShownBrowserWindow(in: windows),
            everShown: Browsers.everShown
        )
        switch action {
        case .none:
            return
        case .summon:
            if deliver == nil, window == nil {
                summon()
            } else if window == nil {
                _ = NSApp.delegate?.applicationOpenUntitledFile?(NSApp)
            }
            if !NSApp.isHidden, !Store.testing { comeForward() }
            if allowFollowUp {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    MainActor.assumeIsolated { recoverLaunchWindow(plain: plain, allowFollowUp: false) }
                }
            }
        case .front:
            _ = Browsers.frontLaunchWindow()
        }
    }

    /// ⌘⇧F, the Help menu, and the About page all come here: a draft, in
    /// Mail, that already knows what build this is. The person still reads
    /// it and presses send themselves — nothing here sends anything.
    static func writeFeedback() {
        var text = URLComponents()
        text.scheme = "mailto"
        text.path = "hello@searchbrowser.app"
        text.queryItems = [
            URLQueryItem(name: "subject", value: "Search feedback — \(Updater.version) (\(Updater.build))"),
            URLQueryItem(name: "body", value: "\n\n—\nSearch \(Updater.version), build \(Updater.build), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"),
        ]
        guard let url = text.url else { return }
        // With a webmail chosen, its compose page, in a tab of the window in
        // front: no round trip through macOS, which may not send email
        // links here at all.
        let compose = MainActor.assumeIsolated { Mail.compose(for: url) }
        if let compose {
            MainActor.assumeIsolated {
                if Store.testing { Mail.seen.append("feedback: " + compose.absoluteString) }
                land(compose)
                comeForward()
            }
            return
        }
        // A test run opens no other app (Tests/webmail.py).
        if Store.testing { MainActor.assumeIsolated { Mail.seen.append("feedback: system") }; return }
        NSWorkspace.shared.open(url)
    }

    /// Search's own site, for Help › Search Website and the About window:
    /// with more people searching for "Search", a web search no longer
    /// brings it up first.
    static let website = URL(string: "https://searchbrowser.app")!

    /// The site in a tab of the window in front, as a link from another app.
    @MainActor
    static func openWebsite() {
        AboutWindow.close()
        land(website)
        if !Store.testing { comeForward() }
    }

    // MARK: - being the browser

    private static let probe = URL(string: "https://example.com")!

    /// True when this app is where links from other apps go.
    static var isDefault: Bool {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
        return handler.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    /// Asks macOS to send http and https here. The system puts up its own
    /// confirmation; the answer arrives through `done`, on the main thread.
    static func becomeDefault(_ done: @escaping (Bool) -> Void) {
        let app = Bundle.main.bundleURL
        let group = DispatchGroup()
        var worked = true
        for scheme in ["http", "https"] {
            group.enter()
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme) { error in
                if error != nil { worked = false }
                group.leave()
            }
        }
        group.notify(queue: .main) { done(worked) }
    }
}
