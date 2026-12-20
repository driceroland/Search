import AppKit
import Combine
import SwiftUI

// A window, a row of titles, and a field. Typing an address gets you a page;
// there is nothing else to learn and nothing else to press.

/// Where the program starts: as the keeper of a pairing with Apple Passwords
/// (AppleKeeper.swift), before anything of the app is made, or as Search.
@main
enum Start {
    static func main() {
        if #available(macOS 15.4, *) {
            AppleKeeper.runIfAsked()
        }
        SearchApp.main()
    }
}

struct SearchApp: App {
    /// The window in front's browser, for the menus (see Windows.swift).
    @StateObject private var front = Front.shared
    /// Your own keys (Settings › Shortcuts): the menus are drawn again when
    /// one changes, and show it.
    @ObservedObject private var shortcuts = ShortcutStore.shared
    /// Only for the File menu's Profile list, once there is a second one.
    @ObservedObject private var profiles = Profiles.shared
    /// Only for History's tabs on your other devices (Sync with iCloud).
    @ObservedObject private var icloud = ICloudSync.shared
    /// Only for Help › Search for iPhone…, for now (IPhoneAsk.swift).
    @ObservedObject private var iphoneAsk = IPhoneAskWatch.shared
    /// Links from other apps, and the Dock icon.
    @NSApplicationDelegateAdaptor(Links.self) private var links

    /// What the menus act on: the window in front's browser.
    private var browser: Browser {
        front.browser ?? SceneSlot.shared.browser
    }

    private var markdownTab: Tab? {
        guard !browser.peekInFront, let tab = browser.active, tab.markdown != nil else {
            return nil
        }
        return tab
    }

    private func sidebarShortcut(_ id: String) -> String? {
        guard markdownTab != nil,
              let combo = shortcuts.key(for: id),
              combo == KeyCombo("s") || combo == KeyCombo("s", shift: true) else {
            return id
        }
        return nil
    }

    /// A page open on another device, as History's menu lists it.
    @ViewBuilder
    private func elsewhere(_ page: DeviceTabs.Page) -> some View {
        if let url = URL(string: page.url) {
            Button {
                browser.open(url, foreground: true)
            } label: {
                MenuLine(title: page.title.isEmpty ? Address.withoutWWW(page.url) : page.title, url: url)
            }
        }
    }

    init() {
        // AppKit's guess at password fields (#1458): every time a native
        // field takes the keyboard (the address field, ⌘L, ⌘T…), it walks
        // the window's key views back from it, and through SwiftUI that is
        // a walk over every view in the window — the column with all its
        // tabs and folders. On a full window it held the main thread at
        // 100% for tens of seconds. Search fills its own passwords in
        // pages; its own fields aren't sign-in forms. Registered, so kept
        // in memory only: a `defaults write` still wins.
        UserDefaults.standard.register(defaults: ["NSAutoFillHeuristicsEnabled": false])
        // Settings › General › Start with a fresh window: the files are cut
        // down before any window reads its row from them.
        if Store.settings.bool(forKey: Preferences.freshKey) {
            Browsers.startFresh(spaces: Spaces.read())
        }
    }

    var body: some Scene {
        let _ = Bench.count("app")
        // Where you left it, at the size you left it. SwiftUI saves a
        // window's frame under its id and puts it back before the window
        // first shows; set by hand once the window was up, it showed at the
        // default size first and then jumped (#202). The id is the name the
        // frame has always been kept under. A test run keeps its own: the
        // name lives in the app's standard defaults, which every copy
        // shares, and a probe resized for a test once changed the size the
        // real window came back at. The other windows' frames are in
        // windows.json (see Windows.swift).
        Window("Search", id: Browsers.sceneID) {
            SceneRoot(slot: SceneSlot.shared)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        // No event from outside is SwiftUI's to route to this window: a
        // page handed off from an iPhone, or a file opened from the Finder,
        // had SwiftUI close the window before opening it again for the
        // event (AppWindowsController.activateWindowForExternalEvent). The
        // close counted as yours: with other windows open, its tabs all
        // went; alone, it left full screen (ideas 1247, 1173). Links takes
        // them all itself (application(_:continue:), (_:open:), the URL
        // Apple Event). `python3 Tests/handoff_scene.py`
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(replacing: .newItem) {
                // Another window, with tabs of its own (see Windows.swift).
                Button("New Window") { Browsers.newWindow() }
                    .shortcut("file.newWindow")
                // The profiles, once there is more than one (see Profiles.swift):
                // each one's window, brought forward or opened.
                if profiles.several {
                    Menu("Profile") {
                        ForEach(profiles.list) { profile in
                            Button(profile.id == browser.profileID ? "\(profile.name) ✓" : profile.name) {
                                Browsers.open(profile: profile.id)
                            }
                        }
                        Divider()
                        Button("New Profile…") { ProfileMenu.askNew() }
                        Button("Manage Profiles…") { ProfileMenu.manage(in: browser) }
                    }
                }
                Button("New Tab") { browser.launch() }
                    .shortcut("file.newTab")
                Button("New Private Tab") { browser.newShyTab() }
                    .shortcut("file.newPrivateTab")
                Button(browser.reopenTitle) { browser.reopen() }
                    .shortcut("file.reopen")
                Divider()
                Button("Open Address…") { browser.edit() }
                    .shortcut("file.openAddress")
                // A page, PDF or picture on this Mac, as Safari's File ›
                // Open File… (idea 755).
                Button("Open File…") { browser.openFile() }
                    .shortcut("file.openFile")
                Divider()
                // Another browser's bookmarks, history, passwords and the
                // rest, as Safari's File › Import From: the one sheet every
                // other way in opens too.
                Button("Bring Things Over…") { browser.bringingIn = "" }
                    .shortcut("file.import")
                // Every space, its pins and its tabs, to a file any browser
                // imports, or Search's own (SpacesExport.swift).
                Button("Export Spaces…") { browser.exportSpaces() }
                    .shortcut("file.exportSpaces")
                // The profile's bookmarks, to the file every browser
                // imports (BookmarksExport.swift).
                Button("Export Bookmarks…") { browser.exportBookmarks() }
                    .shortcut("file.exportBookmarks")
                // The profile's history, as Safari's history file, which
                // Bring Things Over reads back (HistoryExport.swift).
                Button("Export History…") { browser.exportHistory() }
                    .shortcut("file.exportHistory")
                Divider()
                Button("Close Tab") { browser.closeFront() }
                    .shortcut("file.closeTab")
                Button("Close Window") { browser.closeWindow() }
                    .shortcut("file.closeWindow")
                // A coding agent connected (AgentControl): Stop, one click away.
                StopAgentMenuItem()
            }
            CommandGroup(replacing: .printItem) {
                if let tab = markdownTab {
                    Button("Save") { tab.saveMarkdown() }
                        .keyboardShortcut("s")
                    Button("Save As…") { tab.saveMarkdown(as: true) }
                        .keyboardShortcut("s", modifiers: [.command, .shift])
                    Divider()
                }
                Button("Share…") { browser.share() }
                    .shortcut("file.share")
                    .disabled(!(browser.active?.isWeb ?? false))
                Button("Save Page As…") { browser.savePage() }
                    .shortcut("file.savePage")
                    .disabled(!(browser.active?.isWeb ?? false))
                Button("Export as PDF…") { browser.exportPDF() }
                    .shortcut("file.exportPDF")
                    .disabled(!(browser.active?.isWeb ?? false))
                Button("Print…") { browser.printPage() }
                    .shortcut("file.print")
                    .disabled(!(browser.active?.isWeb ?? false))
            }
            CommandGroup(after: .pasteboard) {
                // As Safari's: what ⇧⌘V already does while you type, said
                // in the menu (idea 814).
                Button("Paste and Match Style") { Browser.pasteMatchingStyle() }
                    .shortcut("edit.pasteMatchStyle")
                Button("Copy Clean Link") { browser.copyCleanLink() }
                    .shortcut("edit.copyCleanLink")
                    .disabled(browser.active?.isBlank ?? true)
                Divider()
                Button("Find on Page…") { browser.openFind() }
                    .shortcut("edit.find")
                    // On the Settings tab, ⌘F finds a setting.
                    .disabled(!(browser.active?.isWeb ?? false) && browser.active?.page?.kind != .settings)
                Button("Find Next") { browser.look(forward: true) }
                    .shortcut("edit.findNext")
                    .disabled(!browser.finding)
                Button("Find Previous") { browser.look(forward: false) }
                    .shortcut("edit.findPrevious")
                    .disabled(!browser.finding)
                Divider()
                // As in Safari: each follows the Mac until switched here
                // (see Substitutions.swift).
                Menu("Substitutions") {
                    Button("Show Substitutions") { Substitution.showPanel() }
                    Divider()
                    ForEach(Substitution.allCases, id: \.self) { kind in
                        Toggle(kind.title, isOn: Binding(
                            get: { browser.substitutes(kind) },
                            set: { _ in browser.toggleSubstitution(kind) }
                        ))
                    }
                }
                // Moved here from Settings, as Safari has it: every page,
                // open or to come (Preferences.switchWebKit).
                Menu("Spelling and Grammar") {
                    Toggle("Correct Spelling Automatically", isOn: Binding(
                        get: { browser.prefs.autocorrect },
                        set: { browser.prefs.autocorrect = $0 }
                    ))
                    // Off unless switched on here, whatever the Mac says.
                    Toggle("Show Inline Predictions", isOn: Binding(
                        get: { browser.prefs.inlinePredictions },
                        set: { browser.prefs.inlinePredictions = $0 }
                    ))
                }
            }
            CommandGroup(replacing: .toolbar) {
                if let document = markdownTab?.markdown {
                    MarkdownEditMenu(document: document)
                }
                Toggle("Show Tabs in Sidebar", isOn: Binding(
                    get: { browser.prefs.sidebar },
                    set: { _ in browser.toggleSidebar() }
                ))
                .shortcut(sidebarShortcut("view.sidebar"))
                // Folded away, not moved (see Fold.swift) — the column, or the
                // strip across the top.
                Button(browser.foldTitle) { browser.toggleFold() }
                    .shortcut(sidebarShortcut("view.fold"))
                Toggle("Show Toolbar", isOn: Binding(
                    get: { browser.prefs.toolbar },
                    set: { _ in browser.prefs.toggleToolbar() }
                ))
                .shortcut("view.toolbar")
                .disabled(!browser.prefs.sidebar)
                Picker("Tabs Wear", selection: Binding(
                    get: { browser.prefs.glyph },
                    set: { browser.prefs.glyph = $0 }
                )) {
                    ForEach(Glyph.allCases) { glyph in
                        Text(glyph.title).tag(glyph)
                    }
                }
                Toggle("Show Tab Memory on Hover", isOn: Binding(
                    get: { browser.prefs.showsTabMemory },
                    set: { browser.prefs.showsTabMemory = $0 }
                ))
                // Every group of the space on screen, folded or opened at once.
                Button("Fold All Groups") { browser.foldAllGroups(true) }
                    .shortcut("view.foldGroups")
                    .disabled(!browser.canFoldAllGroups)
                Button("Unfold All Groups") { browser.foldAllGroups(false) }
                    .shortcut("view.unfoldGroups")
                    .disabled(!browser.canUnfoldAllGroups)
                Divider()
                Button("Reload Page") { browser.reload() }
                    .shortcut("view.reload")
                Button("Reload Page From Origin") { browser.reload(fromOrigin: true) }
                    .shortcut("view.reloadOrigin")
                Button(SiteDataReload.title) { browser.clearSiteAndReload() }
                    .shortcut(SiteDataReload.command)
                    .disabled(!browser.canClearSiteAndReload)
                Button("Reading Mode") { browser.toggleReader() }
                    .shortcut("view.reader")
                Button("Float Video") { browser.toggleFloat() }
                    .shortcut("view.float")
                // Websites in the side panel, only once they are on
                // (Settings › General).
                if browser.prefs.sitesInPanel {
                    Menu("Side Panel") {
                        Button(browser.sidePanelShown ? "Close Side Panel" : "Show Side Panel") {
                            browser.toggleSitePanel()
                        }
                        .shortcut("view.sitePanel")
                        Divider()
                        ForEach(PanelSites.offered, id: \.name) { site in
                            Button(site.name) { browser.showSiteInPanel(site.url) }
                        }
                        Divider()
                        Button("This Page") {
                            if let tab = browser.active {
                                browser.openInSidePanel(tab)
                            }
                        }
                        .disabled(!(browser.active?.isWeb ?? false) || (browser.active?.shy ?? true))
                    }
                }
                // Dark pages, only once they are on (Settings › Appearance).
                if browser.prefs.darkensPages {
                    Divider()
                    Toggle("Darken This Site", isOn: Binding(
                        get: { browser.active?.dusked ?? false },
                        set: { _ in browser.toggleDusk() }
                    ))
                    .shortcut("view.dusk")
                    .disabled(!browser.canDusk)
                    Toggle("Pause Darkening", isOn: Binding(
                        get: { Dusk.shared.paused },
                        set: { _ in browser.pauseDusk() }
                    ))
                    .shortcut("view.duskPause")
                }
                // The AI add-on's, only once it is on (Settings › AI).
                if browser.prefs.ai {
                    Divider()
                    Button("Summarize Page") { browser.summarizePage() }
                        .shortcut("view.summarize")
                        .disabled(!(browser.active?.isWeb ?? false))
                    Button("Ask About This Page…") { browser.askAboutPage() }
                        .shortcut("view.ask")
                        .disabled(!(browser.active?.isWeb ?? false))
                }
                Divider()
                // Only once it is on (Settings › Browsing › Pages).
                if browser.prefs.capturesPages {
                    Button("Capture…") { browser.toggleSnap() }
                        .shortcut("view.capture")
                        .disabled(!(browser.active?.isWeb ?? false))
                }
                Button("Hide Elements…") { browser.toggleHiding() }
                    .shortcut("view.hide")
                Button("Hidden on This Site…") { browser.reviewing.toggle() }
                    .shortcut("view.hidden")
                // Only once it is on (Settings › Browsing › Pages).
                if browser.prefs.sitesStyles {
                    Button("Edit Site Style…") { browser.editSiteStyle() }
                        .shortcut("view.style")
                        .disabled(!(browser.active?.isWeb ?? false) || browser.active?.shy == true)
                }
                Divider()
                Button("Zoom In") { browser.zoom(by: 1.1) }
                    .shortcut("view.zoomIn")
                Button("Zoom Out") { browser.zoom(by: 1 / 1.1) }
                    .shortcut("view.zoomOut")
                Button(browser.prefs.actualSizeTitle) { browser.resetZoom() }
                    .shortcut("view.actualSize")
                Divider()
                // The same choice as Settings › About › Developer › Inspect
                // with, for switching on the go. Picking one swaps the
                // inspector on the page too.
                if let package = DevToolsPackages.shared.inspectingPrimary {
                    Picker("Inspect with", selection: Binding(
                        get: { DevToolsPackages.shared.prefersWebInspector ? "web" : package.offer.id },
                        set: { chosen in
                            let web = chosen == "web"
                            // Swapped only where one is up: choosing doesn't
                            // open an inspector on a page that had none.
                            let page = browser.active.flatMap { $0.isWeb ? $0.built : nil }
                            let wasOpen = page
                                .map {
                                    Browser.webInspectorOpen(on: $0) || DevToolsPackages.shared.packageOpen(on: $0)
                                } ?? false
                            DevToolsPackages.shared.prefersWebInspector = web
                            if let page, wasOpen {
                                if web {
                                    browser.showWebInspector(on: page)
                                } else {
                                    DevToolsPackages.shared.open("devtools", in: browser)
                                }
                            }
                        }
                    )) {
                        Text("Web Inspector").tag("web")
                        Text(package.offer.name).tag(package.offer.id)
                    }
                }
                // The Web Inspector, on the keys Chrome and Arc use (see Inspector.swift).
                // A developer tools package that inspects, when it is the one
                // View › Developer uses, takes these three keys; Web
                // Inspector stays here without them (DevToolsPackages.swift).
                let taken = DevToolsPackages.shared.takenKeys
                Button("Web Inspector") { browser.toggleWebInspector() }
                    .shortcut(taken["devtools"] == nil ? "view.inspector" : nil)
                Button("JavaScript Console") { browser.showWebConsole() }
                    .shortcut(taken["console"] == nil ? "view.console" : nil)
                Button("Inspect Element") { browser.inspectWebElement() }
                    .shortcut(taken["pick"] == nil ? "view.inspect" : nil)
                Button("Developer Mode") { browser.toggleDeveloperMode() }
                    .shortcut("view.developerMode")
                    .disabled(DevMode.host(of: browser.active?.pageAddress) == nil)
                // Only with a developer tools package installed (Settings ›
                // About › Developer, see DevToolsPackages.swift).
                if let package = DevToolsPackages.shared.primary, DevToolsPackages.shared.usable(package.offer.id) {
                    Menu("Developer") {
                        ForEach(package.offer.menu, id: \.self) { item in
                            Button(item.title) { DevToolsPackages.shared.open(item.id, in: browser) }
                                .shortcut(taken[item.id])
                        }
                    }
                    .disabled(!(browser.active?.isWeb ?? false) || browser.active?.page != nil)
                }
                // The system's own item, which replacing the toolbar group
                // above took with it: ⌃⌘F did nothing (#1176). The key is
                // the Mac's, never offered in Settings › Shortcuts.
                Divider()
                Button(browser.fullScreen ? "Exit Full Screen" : "Enter Full Screen") {
                    (NSApp.keyWindow ?? browser.window)?.toggleFullScreen(nil)
                }
                .keyboardShortcut("f", modifiers: [.control, .command])
            }
            CommandMenu("Tabs") {
                Button("Back") { browser.back() }
                    .shortcut("tabs.back")
                    .disabled(browser.active?.canGoBack != true)
                Button("Forward") { browser.forward() }
                    .shortcut("tabs.forward")
                    .disabled(browser.active?.canGoForward != true)
                Divider()
                Button("Next Tab") { browser.step(1) }
                    .shortcut("tabs.next")
                Button("Previous Tab") { browser.step(-1) }
                    .shortcut("tabs.previous")
                Button("Previous Visited Tab") { browser.jumpTab(back: true) }
                    .shortcut("tabs.visitedBack")
                Button("Next Visited Tab") { browser.jumpTab(back: false) }
                    .shortcut("tabs.visitedForward")
                Button("Search Tabs…") { browser.summon() }
                    .shortcut("tabs.search")
                Divider()
                if browser.prefs.splitView {
                    // The same key puts a pair apart: on a pair, the item
                    // says so, and the one below it without a key goes.
                    Button(
                        browser.activeSplit == nil || browser
                            .pickedSplit != nil ? "Split Current Page" : "Separate Split Tabs"
                    ) {
                        browser.splitKey()
                    }
                    .shortcut("tabs.split")
                    .disabled(browser.active == nil || browser.active?.bench == true)
                    // On a split with room: one more page, empty, beside
                    // the one with the keys (up to four).
                    if browser.activeSplit != nil {
                        Button("Add Page to Split View") { browser.addPaneToSplit() }
                            .shortcut("tabs.addPane")
                            .disabled(!browser.canAddPane)
                    }
                    Button("Focus Left Page") { browser.focusPane(onLeft: true) }
                        .shortcut("tabs.focusLeftPane")
                        .disabled(browser.activeSplit == nil)
                    Button("Focus Right Page") { browser.focusPane(onLeft: false) }
                        .shortcut("tabs.focusRightPane")
                        .disabled(browser.activeSplit == nil)
                    Button("Swap Pages") { browser.swapSplit() }
                        .shortcut("tabs.swapSplit")
                        .disabled(browser.activeSplit == nil)
                    if browser.activeSplit == nil || browser.pickedSplit != nil {
                        Button("Separate Split Tabs") {
                            if let tab = browser.active {
                                browser.detachSplit(tab)
                            }
                        }
                        .shortcut("tabs.separateSplit")
                        .disabled(browser.activeSplit == nil)
                    }
                    Button((browser.activeSplit?.tabs.count ?? 2) > 2 ? "Close All Pages" : "Close Both Pages") {
                        browser.closeSplit()
                    }
                    .disabled(browser.activeSplit == nil)
                    Divider()
                }
                if let tab = browser.active {
                    let rows = browser.prefs.showsPinRows
                    // Several picked with the tab in front: all of them, as
                    // their right-click menu does (#1692).
                    let targets = browser.pinTargets()
                    if tab.pin == nil, targets.count > 1 {
                        Button("Pin \(targets.count) Tabs") {
                            for each in targets {
                                browser.pin(each)
                            }
                        }
                        .shortcut("tabs.pin")
                        if rows {
                            Button("Pin \(targets.count) Tabs as Rows") {
                                for each in targets {
                                    browser.pin(
                                        each,
                                        listed: true
                                    )
                                }
                            }
                            .shortcut("tabs.pinRow")
                        }
                    } else if tab.pin == nil {
                        Button("Pin Tab") { browser.pin(tab) }
                            .shortcut("tabs.pin")
                            .disabled(!tab.isWeb || tab.shy)
                        if rows {
                            Button("Pin Tab as Row") { browser.pin(tab, listed: true) }
                                .shortcut("tabs.pinRow")
                                .disabled(!tab.isWeb || tab.shy)
                        }
                    } else {
                        if rows {
                            Button(tab.listed ? "Show Pin as Square" : "Show Pin as Row") {
                                browser.setListed(
                                    tab,
                                    !tab.listed
                                )
                            }
                        }
                        if !(rows && tab.listed) {
                            Button("Change Letter") { browser.editLetter(tab) }
                        }
                        Button("Unpin Tab") { browser.unpin(tab) }
                            .shortcut(rows && tab.listed ? "tabs.pinRow" : "tabs.pin")
                    }
                }
                Button("Rename Tab") {
                    if let tab = browser.active {
                        browser.beginTabRename(tab)
                    }
                }
                .shortcut("tabs.rename")
                .disabled(browser.active == nil)
                Button("Duplicate Tab") { browser.duplicate() }
                    .shortcut("tabs.duplicate")
                    .disabled(!(browser.active?.isWeb ?? false))
                // Only with small windows turned on in Settings › General:
                // someone who never asked for them never sees them.
                if browser.prefs.littleLinks {
                    Button("Open in Small Window") {
                        if let tab = browser.active {
                            browser.openInLittleWindow(tab)
                        }
                    }
                    .disabled(!(browser.active.map(browser.liftable) ?? false))
                }
                Button("Copy Address") { browser.copyAddress() }
                    .shortcut("tabs.copyAddress")
                    .disabled(!browser.copyAddressUsesSelection && !(browser.active?.isWeb ?? false))
                Button("Copy as Markdown Link") { browser.copyMarkdownLink() }
                    .shortcut("tabs.copyMarkdown")
                    .disabled(!(browser.active?.isWeb ?? false))
                Button("Paste and Go") { browser.pasteAndGo() }
                    .shortcut("tabs.pasteAndGo")
                Divider()
                Button("Close Other Tabs") {
                    if let tab = browser.active {
                        browser.closeOthers(but: tab)
                    }
                }
                .shortcut("tabs.closeOthers")
                .disabled(browser.tabs.count < 2)
                Button(browser.prefs.sidebar ? "Close Tabs Above" : "Close Tabs to the Left") {
                    if let tab = browser.active {
                        browser.closeTabsAbove(tab)
                    }
                }
                .shortcut("tabs.closeAbove")
                .disabled(browser.active.map { browser.tabsAbove($0).isEmpty } ?? true)
                Button(browser.prefs.sidebar ? "Close Tabs Below" : "Close Tabs to the Right") {
                    if let tab = browser.active {
                        browser.closeTabsBelow(tab)
                    }
                }
                .shortcut("tabs.closeBelow")
                .disabled(browser.active.map { browser.tabsBelow($0).isEmpty } ?? true)
                // The right-click menu's Put to Sleep, for the tab in front,
                // where App Shortcuts and Settings › Shortcuts can reach it
                // (#1729). Why a tab stays awake is said when it's chosen.
                Button("Put Tab to Sleep") { browser.sleepFront() }
                    .shortcut("tabs.sleep")
                    .disabled(!(browser.active?.isWeb ?? false) || browser.activeSplit != nil)
                Button("Stop Sound in Tab") { browser.pauseMedia() }
                    .shortcut("tabs.mute")
            }
            CommandMenu("Bookmarks") {
                Button(browser.pageKept ? "Edit Bookmark\u{2026}" : "Add This Page") { browser.bookmarkCurrent() }
                    .shortcut("bookmarks.add")
                    .disabled(!(browser.active?.isWeb ?? false))
                Button("Bookmark All Tabs…") { browser.bookmarkAllTabs(asking: Ask.bookmarkTabs) }
                    .disabled(!browser.canBookmarkAllTabs)
                if browser.prefs.homeTiles {
                    // Settings › Site tiles on a new tab (HomeTiles.swift).
                    Button("Add This Page to New Tabs") { browser.active.map { browser.addTile(from: $0) } }
                        .disabled(!(browser.active.map(browser.offersTile) ?? false))
                }
                Button("Show Bookmarks…") { browser.bookmarking = true }
                    .shortcut("bookmarks.show")
                Toggle("Show Bookmarks Bar", isOn: Binding(
                    get: { browser.prefs.bookmarksBar },
                    set: { on in withAnimation(Motion.glide) { browser.prefs.bookmarksBar = on } }
                ))
                .shortcut("bookmarks.bar")
                // The bookmarks themselves follow, put in by AppKit (see
                // BookmarkMenu in Bookmarks.swift).
            }
            CommandMenu("History") {
                Section("Recently Visited") {
                    RecentlyVisited(browser: browser, menu: browser.recentMenu)
                }
                if !browser.ghosts.isEmpty || !browser.recentlyClosedWindows.isEmpty {
                    Section("Recently Closed") {
                        ForEach(browser.recentlyClosedWindows.prefix(10)) { entry in
                            Button {
                                browser.restoreClosedWindow(entry.id)
                            } label: {
                                Text("Multiple Tabs (\(entry.tabCount))")
                            }
                        }
                        ForEach(browser.recentlyClosed.prefix(10)) { ghost in
                            Button {
                                browser.reopen(ghost)
                            } label: {
                                MenuLine(title: browser.closedTitle(for: ghost), url: ghost.url)
                            }
                        }
                    }
                }
                // As Safari's iCloud Tabs: what is open on your iPhone and
                // other Macs, a menu each, opened here only when picked.
                if icloud.on, !icloud.devices.isEmpty {
                    Section("Tabs on Your Other Devices") {
                        ForEach(icloud.devices, id: \.id) { device in
                            // Its tab groups first, a menu each, as they
                            // are on that device (idea 1093), then the rest.
                            Menu(ICloudSync.title(device.tabs)) {
                                ForEach(Array(device.tabs.sections.enumerated()), id: \.offset) { _, section in
                                    if let group = section.group {
                                        Menu(group.name.isEmpty ? "Group" : group.name) {
                                            ForEach(section.pages, id: \.self) { page in elsewhere(page) }
                                            if browser.prefs.usesTabGroups {
                                                Divider()
                                                Button("Open All in Tab Group") {
                                                    let urls = section.pages.compactMap { URL(string: $0.url) }
                                                    if let id = browser.openInTabGroup(urls, named: group.name),
                                                       let colour = group.colour {
                                                        browser.setTabGroupColour(id, to: colour)
                                                    }
                                                }
                                            }
                                        }
                                    } else {
                                        ForEach(section.pages, id: \.self) { page in elsewhere(page) }
                                    }
                                }
                            }
                        }
                    }
                }
                Divider()
                Button("Show History…") { browser.recalling = true }
                    .shortcut("history.show")
                Button("Downloads…") { browser.showDownloads() }
                    .shortcut("history.downloads")
                // Only while tabs close by themselves (Closing.swift).
                if browser.prefs.tabLife != .never {
                    Button("Archived Tabs…") { browser.archiving = true }
                        .shortcut("history.archive")
                }
                Divider()
                Button("Clear Browsing Data…") { browser.clearBrowsingData() }
                    .shortcut("history.clearData")
                Button("Clear History…") { browser.clearBrowsingData() }
                    .shortcut("history.clear")
            }
            // Search › About Search, our own window with a What's New button
            // (About.swift); then Check for Updates…, as in any Mac app, and
            // What's New…, this version's card again (idea 968).
            CommandGroup(replacing: .appInfo) {
                Button("About Search") { AboutWindow.show() }
                UpdateMenuItem()
                Button("What's New…") { WhatsNew.showAgain(in: browser) }
                    .disabled(WhatsNew.current == nil)
            }
            CommandGroup(after: .appSettings) {
                Button("Settings…") { browser.tuning = true }
                    .shortcut("app.settings")
                Button("Welcome…") { browser.welcoming = true }
                    .shortcut("app.welcome")
                Button("Passwords…") { browser.managing = true }
                    .shortcut("app.passwords")
            }
            QuitAndHelp(
                browser: browser,
                pinless: browser.pinless,
                offersPinless: browser.prefs.tabsOutPinless || browser.pinless,
                iphoneAsk: iphoneAsk.open
            )
        }
    }
}

/// Window always-on-top toggle, Quit Search (which can ask first in
/// Settings › General), and Help. One value, because a scene's commands take
/// at most ten.
private struct QuitAndHelp: Commands {
    /// The window in front's browser. Not observed: the menu would be built
    /// again on every change of it, as the other menu toggles aren't.
    let browser: Browser
    /// Whether the window in front leaves its pins out: passed as a value,
    /// so Show or Hide Pins is said again when it changes (Pinless.swift).
    let pinless: Bool
    /// Show or Hide Pins is offered only with Settings › Tabs › Tabs dragged
    /// out open in a window without pins on, or in a window already without
    /// them: nobody who never turned it on sees it.
    let offersPinless: Bool
    /// Whether Help offers Search for iPhone… (IPhoneAsk.swift).
    let iphoneAsk: Bool

    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Toggle("Keep Window on Top", isOn: Binding(
                get: { browser.alwaysOnTop },
                set: { browser.alwaysOnTop = $0 }
            ))
            .shortcut("view.alwaysOnTop")
            .disabled(browser.fullScreen)
            // This window's alone: the pins stay in the others.
            if offersPinless {
                Button(Browser.pinlessTitle(pinless)) { browser.togglePinless() }
                    .disabled(!browser.regularWindow)
            }
        }
        CommandGroup(replacing: .appTermination) {
            Button("Quit Search") {
                if Links.shouldQuit() {
                    NSApp.terminate(nil)
                }
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        CommandGroup(replacing: .help) {
            Button("Send Feedback…") { Links.writeFeedback() }
            // For now, until the iPhone beta opens (IPhoneAsk.swift).
            if iphoneAsk {
                Button(IPhoneAsk.menuTitle) { Browsers.frontBrowser.iphoneAsking = true }
            }
        }
    }
}

/// A page, as a line in a menu: its icon if one is known, and its name.
private struct MenuLine: View {
    let title: String
    let url: URL

    var body: some View {
        if let icon = Favicons.shared.cached(for: url) {
            Label {
                Text(title)
            } icon: {
                Image(nsImage: MenuLine.small(icon))
            }
        } else {
            Text(title)
        }
    }

    /// The cached icon is sixty-four points across; a menu wants sixteen.
    private static func small(_ icon: NSImage) -> NSImage {
        let copy = icon.copy() as! NSImage
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
}

private final class WeakWindow {
    weak var window: NSWindow?
}

/// Observes `WindowRoom` only while a floating/window-centred child is mounted.
private struct ActiveWindowWidth<Content: View>: View {
    @ObservedObject var windowRoom: WindowRoom
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        content(windowRoom.size.width)
    }
}

/// Bridges `WindowRoom` width updates into `observedWidth` only when `active` is true,
/// keeping the publisher type-checking out of `ContentView.body`.
private struct WidthBridge: View {
    let active: Bool
    let windowRoom: WindowRoom
    @Binding var width: CGFloat

    var body: some View {
        Color.clear
            .onChange(of: active) { _, now in
                width = now ? windowRoom.size.width : 0
            }
            .onReceive(publisher) { newWidth in
                width = newWidth
            }
    }

    private var publisher: AnyPublisher<CGFloat, Never> {
        active
            ? windowRoom.$size.map(\.width).removeDuplicates().eraseToAnyPublisher()
            : Empty<CGFloat, Never>().eraseToAnyPublisher()
    }
}

struct ContentView: View {
    @ObservedObject var browser: Browser

    /// Its window, held weakly: the window holds this view's state, and
    /// held strongly back, a window closed for good was never freed.
    @State private var held = WeakWindow()
    private var window: NSWindow? {
        held.window
    }
    @State private var resting: RestingLights?
    /// The room the page leaves for the column and the strip, set without
    /// animation (see `make(room:after:)`); nil only before the window is up.
    @State private var room: CGSize?
    /// The card's gap on the far side and along the bottom the page is laid
    /// out to leave, set with `room` and like it never animated; nil
    /// follows `farGap`.
    @State private var farRoom: CGFloat?
    @State private var roomTicket = 0
    @Environment(\.displayScale) private var displayScale
    @State private var immersionRevision = 0
    /// Shared window size reference; never observed by ContentView directly so
    /// resizing/maximizing does not rebuild the browser tree on every frame.
    @State private var windowRoom = WindowRoom()
    /// Populated only while a side panel or SpacesSpread is active.
    @State private var observedWidth: CGFloat = 0
    /// The column's and the side panel's widths while their edges are held.
    @StateObject private var edges = HeldEdges()

    /// The window: room at the top, one stage for the page, and the row when
    /// there is one.
    private var window_: some View {
        ZStack(alignment: sideOnRight ? .topTrailing : .topLeading) {
            // Black while a page has the screen, so the frame of our own window
            // that survives the transition is not a white band across the top.
            // With the tabs down the side, the ground the page's card and the
            // column sit on (see CardEdge).
            if fullscreenTab != nil {
                Color.black
            } else if browser.glassy {
                GlassGround(prefs: browser.prefs, look: browser.wash, mix: browser.washMix)
            } else if browser.homeCanShow {
                // Going between a space on its blank tab and one that isn't,
                // the one ground giving way to the other with the rows.
                HomeBlend(mix: browser.washMix, atRest: browser.homeBehindChrome) {
                    cards ? Palette.frame : Palette.ground
                } home: {
                    HomeBackground(
                        theme: browser.prefs.homeTheme,
                        tuning: browser.prefs.homeTuning,
                        image: browser.prefs.homeThemeImage
                    )
                }
            } else {
                cards ? Palette.frame : Palette.ground
            }
            // As cards, the column, the bookmarks bar and the gaps around the
            // page share that ground, so the space's colour washes all of it
            // alike. Edge to edge the column and the strip bring their own.
            // None over the Home background (chromeWash).
            if cards && !browser.glassy {
                SpaceWash(look: browser.chromeWash, mix: browser.washMix)
            }

            // One stage, always. It starts beside the column and under the
            // strip, not behind them — a page sliding beneath floating chrome
            // is a browser showing off, and it costs a compositing pass.
            //
            // When the column or the strip comes or goes, the page slides with
            // it and is resized once, not on every frame of the slide: laid out
            // again thirty times a second, the page juddered along its right
            // edge and overshot the window with the spring (see `room`).
            //
            // With the tabs down the side the page is a card on the window's
            // ground: a gap on the far side and along the bottom here, at the
            // top and on the column's side in the room (see chrome). Two pages
            // side by side are a card each (see PaneStage).
            //
            // The card itself — its clip, ground and edge — is drawn where
            // the column and the gaps leave it at every frame of a ⌘S, the
            // page inside laid out once at its new size: a page given its
            // room before the column slides away reached past the window's
            // far edge with the card's own round corners, and the card's
            // edge was seen to grow out of the window and come back. Folded
            // away, the card is the whole window, edge to edge, its corners
            // square; it grows into that and back with the column's slide.
            stage
                .modifier(DevToolsStage(browser: browser))
                // A line along the page's top says the page is coming, as
                // Arc's (idea 269), clear of the card's round corners: with
                // the tabs folded away, where nothing else said it, and with
                // them in sight too, where it is in the line of sight and
                // says how far along the page is (#1650, idea 1281). Only
                // with its switch on (Settings › Appearance), off by default.
                .overlay(alignment: .top) {
                    if browser.prefs.showsLoadingLine, fullscreenTab == nil, let tab = browser.active {
                        TabLoadingLine(tab: tab)
                            .padding(.horizontal, cardCorner)
                    }
                }
                .padding(.leading, sideOnRight ? laidFar + panelRoom : 0)
                .padding(.trailing, sideOnRight ? 0 : laidFar + panelRoom)
                .padding(.bottom, laidFar)
                .padding(.leading, sideOnRight ? 0 : roomed.width)
                .padding(.trailing, sideOnRight ? roomed.width : 0)
                .padding(.top, roomed.height)
                // On whole pixels as it slides: between them, the page was
                // drawn resampled, soft, for the length of the slide.
                .modifier(PixelOffset(
                    offset: CGSize(
                        width: sideOnRight ? farGap - laidFar : chrome.width - roomed.width,
                        height: chrome.height - roomed.height
                    ),
                    scale: displayScale
                ))
                .modifier(CardEdge(
                    on: cards && !browser.prefs.splitView && !browser.homeBehindChrome,
                    insets: cardInsets,
                    corner: cardCorner,
                    scale: displayScale
                ))
                // The page's own view cut to the card, on the same frames.
                .modifier(CardClip(
                    card: cardInsets,
                    corner: cardCorner,
                    scale: displayScale,
                    on: cards && !browser.homeBehindChrome,
                    squareTop: rowsInCard
                ))

            // An extension's side panel, on the side away from the column
            // (see SidePanel.swift); two pages in Split View share what's left.
            if panelRoom > 0 {
                sidePanel
            }

            // The column of tabs is Fold's, in its place beside the page or
            // folded away (see Fold.swift).

            if !browser.prefs.sidebar, !browser.folded, fullscreenTab == nil {
                TabBar(browser: browser)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // The pointer reaching an auto-hidden sidebar's edge brings it
            // over the rows above the page.
            // The band a column hidden for good keeps free at its edge, for
            // the pointer to bring it out: the row above the page runs on
            // over it to the window's edge, as Arc's does.
            // Not `band`, the strip's own height, which the bookmarks bar
            // below still goes under: named so, it hid that one here, and
            // with the tabs across the top the bar was drawn over them (#2325).
            let hiddenEdge = browser.folded && browser.prefs.sideHides ? Fold.hiddenEdge : 0
            let side = chrome.width + hiddenEdge

            // The address above the page, with back, forward, reload and the
            // extensions (Toolbar.swift): beside the column's top row, inside
            // the page's card at its top, or across the page edge to edge.
            // Inside the card, the card's top above the page: its ground and
            // round corners, under the address and the bookmarks bar.
            if rowsInCard {
                // On the card's own edges: not past the band an auto-hidden
                // column's edge keeps free (`side`), which the rows leave.
                CardHead(scale: displayScale)
                    .frame(height: chrome.height - Metrics.cardGap)
                    .padding(.leading, sideOnRight ? farGap + rowsPanelRoom : chrome.width)
                    .padding(.trailing, sideOnRight ? chrome.width : farGap + rowsPanelRoom)
                    .padding(.top, Metrics.cardGap)
                    .transition(.opacity)
            }
            if toolbarShown {
                Toolbar(
                    browser: browser,
                    prefs: browser.prefs,
                    ground: rowGround,
                    air: rowsInCard ? 8 : cards && !edgeToEdge ? 0 : 10
                )
                // Beside the side panel rather than over it, with
                // Settings' toolbar for the page beside it on.
                .padding(.leading, sideOnRight ? farGap + rowsPanelRoom : side - hiddenEdge)
                .padding(.trailing, sideOnRight ? side - hiddenEdge : farGap + rowsPanelRoom)
                .padding(.top, rowsInCard ? Metrics.cardGap : 0)
                .transition(.opacity)
                // Over the bookmarks bar under it: the address's
                // suggestions hang across the bar, and its folders drew
                // over the first one and took its click (idea 1509).
                .zIndex(1)
            }

            // The bookmarks bar, under the strip, the row above, or beside
            // the column's top — there on the window's ground above the
            // page's card, or in the card under the address, and no wider.
            if barShown {
                BookmarksBar(browser: browser, bookmarks: browser.bookmarks, ground: rowGround)
                    .padding(.leading, sideOnRight ? farGap + rowsPanelRoom : side)
                    .padding(.trailing, sideOnRight ? side : farGap + rowsPanelRoom)
                    .padding(.top, (rowsInCard ? Metrics.cardGap : band) + toolbarHeight)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .background { fullscreenWatch }
        .background {
            GeometryReader { geo in
                Color.clear.onAppear { windowRoom.update(geo.size) }
                    .onChange(of: geo.size) { _, size in windowRoom.update(size) }
            }
        }
        .animation(Motion.glide, value: browser.prefs.sidebar)
        .animation(Motion.glide, value: browser.prefs.sidePosition)
        .onAppear {
            if room == nil {
                room = chrome
            }
            if farRoom == nil {
                farRoom = farGap
            }
        }
        .onChange(of: chrome) { old, new in make(room: new, after: old) }
        // The column's edge let go where it was: the page its room at last.
        .onChange(of: edges.side == nil) { _, free in
            guard free, roomed != chrome else {
                return
            }
            roomTicket += 1
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                room = chrome
                farRoom = farGap
            }
        }
        // ⌘S folding the column: the page its room now, the column still
        // out over it, its far side past the window's edge; called off, the
        // column's room back. Never slid: what moves is the column, after.
        .onChange(of: browser.foldingAway) { _, away in
            roomTicket += 1
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if away, sidebar {
                    // Edge to edge once folded: the whole window, at once.
                    room = CGSize(width: foldedWidth, height: cards && !barShown && !toolbarShown ? 0 : roomed.height)
                    farRoom = 0
                } else {
                    room = chrome
                    farRoom = farGap
                }
            }
        }
    }

    // With Split View off, the stage is the one it always was: a single
    // Page that is never rebuilt from one tab to the next (see Stage.swift).
    @ViewBuilder
    private var stage: some View {
        if browser.prefs.splitView {
            SplitStage(
                browser: browser,
                aheadDrawn: browser.aheadDrawn,
                corner: cardCorner,
                squareTop: rowsInCard,
                immersed: fullscreenTab?.id
            )
        } else if let tab = browser.active {
            Page(tab: tab, corner: cardCorner, squareTop: rowsInCard, browser: browser)
                .overlay {
                    if browser.prefs.showsLinks {
                        // Beside the downloads tab at the window's edge, not under it.
                        let room = browser.downloadsEdge ? DownloadFlight.edgeRoom : 0
                        LinkBubble(
                            status: browser.linkStatus,
                            leadingRoom: sideOnRight ? 0 : room,
                            trailingRoom: sideOnRight ? room : 0
                        )
                    }
                }
                // Developer Mode's bar, for a site in it (DevMode.swift).
                .overlay(alignment: .bottomTrailing) { DevBar(browser: browser, tab: tab) }
                .overlay(alignment: .topTrailing) {
                    if browser.finding {
                        FindBar(browser: browser)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let assistant = browser.assisting, assistant.tab == tab.id {
                        AssistantPanel(browser: browser, assistant: assistant)
                            .padding(.top, browser.finding ? 64 : 14)
                            .padding(.trailing, 14)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(Motion.settle, value: browser.assisting?.id)
                .overlay(alignment: .topLeading) {
                    if let asked = browser.suggestionShown, asked.tab == tab.id {
                        AccountList(browser: browser, asked: asked)
                            .transition(.opacity)
                    }
                }
                .animation(Motion.quick, value: browser.suggesting)
                .overlay(alignment: .topLeading) {
                    if let pairing = browser.applePairing, pairing.tab == tab.id {
                        ApplePairingCard(browser: browser, apple: browser.applePasswords, pairing: pairing)
                            .transition(.opacity)
                    }
                }
                .animation(Motion.quick, value: browser.applePairing)
        } else if browser.homeBehindChrome {
            Color.clear
        } else if browser.prefs.homeTheme != .off {
            HomeBackground(
                theme: browser.prefs.homeTheme,
                tuning: browser.prefs.homeTuning,
                image: browser.prefs.homeThemeImage
            )
            .clipShape(Metrics.cardOutline(cardCorner, squareTop: rowsInCard))
        } else {
            Palette.ground
        }
    }

    /// What the column and the strip take from the page right now: animated
    /// as they come and go. With the page as a card, the column folded away
    /// still leaves the card's gap, and so does the top, unless the row above
    /// the page or the bookmarks bar is there: beside the card they take the
    /// gap's place, inside it (`rowsInCard`) they come after it.
    private var chrome: CGSize {
        let top = toolbarHeight + (barShown ? BookmarksBar.height : 0)
        if cards {
            // Folded away, edge to edge (see `edgeToEdge`).
            let gap = edgeToEdge ? 0 : Metrics.cardGap
            return CGSize(
                width: sidebar ? columnRoom : gap,
                height: rowsInCard ? gap + top : top > 0 ? top : gap
            )
        }
        return CGSize(width: sidebar ? columnRoom : 0, height: band + top)
    }

    /// The column's width folded away: the room ⌘S gives the page before
    /// the column slides (see Browser.toggleFold).
    private var foldedWidth: CGFloat {
        0
    }

    /// The column folded away with the page as a card: the card takes the
    /// whole window, with no gap around it and square corners. Out over the
    /// page, the column is a card of its own (see Fold).
    /// Not for a column hidden until the pointer reaches the edge
    /// (Settings' Hide the column…): that is how it rests, and the page
    /// keeps its card, gap, edge and corners (idea 1522).
    private var edgeToEdge: Bool {
        cards && browser.folded && !browser.prefs.sideHides
    }

    /// The card's corners: square edge to edge.
    private var cardCorner: CGFloat {
        cards && !edgeToEdge ? Metrics.cardRadius : 0
    }

    /// Where the card lies in the window, animated with the column: what
    /// the column and the strip take, and the gaps beyond.
    private var cardInsets: EdgeInsets {
        let far = farGap + panelRoom
        // The rows above the page inside the card: the card starts above them.
        return EdgeInsets(
            top: rowsInCard ? Metrics.cardGap : chrome.height,
            leading: sideOnRight ? far : chrome.width,
            bottom: farGap,
            trailing: sideOnRight ? chrome.width : far
        )
    }

    /// The far gap the page is laid out to leave (see `farRoom`).
    private var laidFar: CGFloat {
        farRoom ?? farGap
    }

    /// The column's width: the setting, or where its edge is while held.
    private var sideWidth: CGFloat {
        edges.side ?? browser.prefs.laidColumnWidth
    }

    /// What the page leaves the column: its width, or with every space side
    /// by side (SpacesSpread.swift), the tray's and the panels', so the page
    /// shrinks to what is left beside them rather than lying under them.
    private var spreads: Bool {
        browser.spacesSpread && sidebar && browser.showsSpaces
    }
    private var needsWidth: Bool {
        panelUp || spreads
    }
    private var columnRoom: CGFloat {
        spreads ? SpacesSpread.width(
            browser.spaces.count,
            least: sideWidth,
            across: observedWidth,
            place: browser.spreadShows
        ) : sideWidth
    }

    /// The page as a card on the window's ground: with the tabs down the
    /// side, the column out or folded away, the switch on, and neither the
    /// window nor a page filling the screen (see Browser.asCards).
    private var cards: Bool {
        browser.asCards && fullscreenTab == nil
    }

    /// The card's gap on the side away from the column, and along the bottom.
    private var farGap: CGFloat {
        cards && !edgeToEdge ? Metrics.cardGap : 0
    }

    /// The side panel is up: an extension's page in it, the tab in front one
    /// that extension may see, and no page filling the screen.
    private var panelUp: Bool {
        browser.sidePanelShown && browser.sidePanel != nil && !browser.sidePanelHeld && fullscreenTab == nil
    }

    /// The side panel's width as drawn: as you left it, or narrower in a
    /// window too narrow to keep 320 points of page beside it.
    private var panelWidth: CGFloat {
        let asked = edges.panel ?? browser.prefs.sidePanelWidth
        let width = observedWidth > 0 ? observedWidth : windowRoom.size.width
        guard width > 0 else {
            return asked
        }
        let left = width - chrome.width - farGap * 2 - 320
        return max(240, min(asked, left))
    }

    /// What the side panel takes from the page: its width, and the card's
    /// gap before it with the page as a card, or its hairline edge to edge.
    /// Folded away, the panel goes edge to edge with the page.
    private var panelRoom: CGFloat {
        panelUp ? panelWidth + (panelCard ? Metrics.cardGap : 1) : 0
    }

    /// The side panel as a card: as the page is.
    private var panelCard: Bool {
        cards && !edgeToEdge
    }

    /// The rows above the page stop at the side panel, which rises beside
    /// them to the window's top (Preferences.panelToolbarBeside), as each
    /// page of a split has its own row (PaneToolbar).
    private var panelBeside: Bool {
        panelUp && browser.prefs.panelToolbarBeside && toolbarShown
    }

    /// What the rows above the page leave free at the panel's side.
    private var rowsPanelRoom: CGFloat {
        panelBeside ? panelRoom : 0
    }

    /// The panel's top: under the rows above the page, or beside them where
    /// the page's card would start with no rows at all.
    private var panelTop: CGFloat {
        guard panelBeside else {
            return chrome.height
        }
        return cards ? (edgeToEdge ? 0 : Metrics.cardGap) : band
    }

    /// The panel's own toolbar (SidePanelToolbar), its foot on the line of
    /// the page's toolbar's beside it; nought without one.
    private var panelHead: CGFloat {
        guard panelBeside, browser.prefs.panelToolbar else {
            return 0
        }
        return max(0, (rowsInCard ? Metrics.cardGap : 0) + toolbarHeight - panelTop)
    }

    private var sidePanel: some View {
        SidePanelBeside(
            browser: browser,
            prefs: browser.prefs,
            onLeft: sideOnRight,
            card: panelCard,
            width: panelWidth,
            head: panelHead,
            onDrag: { [edges] in edges.panel = $0 }
        )
        .padding(.top, panelTop)
        .padding(.bottom, farGap)
        .padding(sideOnRight ? .leading : .trailing, farGap)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: sideOnRight ? .topLeading : .topTrailing
        )
        .transition(.opacity)
    }

    /// The top bar is up when the tab and fold allow it, there are bookmarks,
    /// and the page isn't filling the screen.
    private var barShown: Bool {
        browser.bookmarksBarForTab && !browser.prefs.sideBookmarks && !browser.bookmarks.isEmpty
            && fullscreenTab == nil
    }

    /// The row above the page is up (Preferences.toolbar): not while a page
    /// fills the screen.
    private var toolbarShown: Bool {
        // A split with a toolbar on each page has no row above them all.
        browser.prefs.toolbar && fullscreenTab == nil && !browser.paneToolbarsShown
    }

    private var toolbarHeight: CGFloat {
        guard toolbarShown else {
            return 0
        }
        return rowsInCard ? Toolbar.inCard : Toolbar.rowHeight(browser)
    }

    /// The address above the page, and the bookmarks bar under it, inside
    /// the page's card rather than on the window's ground above it (see
    /// Toolbar). Two pages side by side are each a card under the one row.
    private var rowsInCard: Bool {
        toolbarShown && cards && !edgeToEdge && !browser.homeBehindChrome
    }

    /// Beside a card, the window's ground; folded away (⌘S), the page is the
    /// whole window and the rows are on its ground, as in the card, never a
    /// grey band across the top of it.
    private var rowGround: RowGround {
        rowsInCard ? .card : cards && !edgeToEdge ? .frame : .own
    }

    /// The room the page is laid out to leave them, which is not animated.
    private var roomed: CGSize {
        room ?? chrome
    }

    private var sideOnRight: Bool {
        browser.prefs.sidebar && browser.prefs.sidePosition == .right
    }

    /// Chrome going away gives the page its room at once, the page sliding
    /// out from under it at its new size. Chrome arriving slides over a page
    /// still at its old size, which gives up the room once the slide is over.
    /// A column being dragged wider or narrower is followed as it goes.
    private func make(room new: CGSize, after old: CGSize) {
        let now = roomed
        // The column's edge held: the page is laid out once, as wide as the
        // narrowest column would leave it, and from then on only slides
        // with the edge. Its far side always reaches past the card's, which
        // cuts it, so no strip of nothing opens there and nothing is laid
        // out again while the edge moves: resized every 40 points, the far
        // side jumped each time as the page caught up a frame late. Let go,
        // it is resized once, to its room (below).
        if edges.side != nil, new.height == now.height, new.width > Metrics.cardGap {
            roomTicket += 1
            let least = Metrics.sideMin
            guard now.width > least else {
                return
            }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { room = CGSize(width: least, height: new.height) }
            return
        }
        // The card's far gap coming back as the column does (see
        // `edgeToEdge`): the page keeps the whole window until the slide is
        // over, the card closing in over it.
        let far = farGap
        let farComing = far > laidFar
        // Given already, with the chrome itself (see `immersing`).
        if now == new, !farComing {
            roomTicket += 1
            if farRoom != far {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { farRoom = far }
            }
            return
        }
        // Out of nothing, or out of the card's gap (see chrome): never more
        // than that unless something is there. Edge to edge, the gap is
        // what arrives.
        let floor = Metrics.cardGap
        let arriving = (old.width <= floor && new.width > old.width, old.height <= floor && new.height > old.height)
        var at = now
        if !arriving.0 {
            at.width = new.width
        }
        if !arriving.1 {
            at.height = new.height
        }
        roomTicket += 1
        var still = Transaction()
        still.disablesAnimations = true
        // With Reduce Motion on, nothing slides: the page takes its new room
        // with the chrome, not after a slide that isn't there.
        withTransaction(still) {
            room = Motion.reduced ? new : at
            farRoom = Motion.reduced || !farComing ? far : laidFar
        }
        guard !Motion.reduced, arriving.0 || arriving.1 || farComing else {
            return
        }
        let ticket = roomTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            guard ticket == roomTicket else {
                return
            }
            withTransaction(still) {
                room = chrome
                farRoom = farGap
            }
        }
    }

    /// Everything that rises from the bottom edge to say one thing.
    private var bars: some View {
        VStack(spacing: 8) {
            announcement
            // A coding agent's question; never anything over the page once
            // it is answered (AgentBanner).
            AgentBar(browser: browser)
            // Wi-Fi that wants a sign-in; never in the way of the page.
            CaptivePortalBar(browser: browser)
            if let ask = browser.asking {
                Group {
                    if ask.screen {
                        ScreenQuestion(browser: browser, ask: ask)
                    } else {
                        CaptureQuestion(browser: browser, ask: ask)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let offer = browser.offering {
                PasswordOffer(browser: browser, offer: offer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let offer = browser.cardOffering {
                CardSaveOffer(browser: browser, offer: offer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            StoreOffer(browser: browser)
            if browser.veiling {
                hint("Click anything to hide it   ⌥-click all like it   ↑↓ wider, narrower   ⌘Z undo   esc done")
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 30)
        .animation(Motion.settle, value: browser.veiling)
        .animation(Motion.settle, value: browser.asking)
        .animation(Motion.settle, value: browser.offering)
        .animation(Motion.settle, value: browser.cardOffering)
    }

    /// A field centred on the window (Settings › The field in the middle of
    /// the window) keeps clear of the column out beside it. In a window too
    /// narrow for that, it is centred on the page beside the column instead,
    /// rather than lying over the column's tabs (#2254).
    private func windowFieldInset(for width: CGFloat) -> CGFloat {
        guard sidebar, !Omnibox.clearsColumn(window: width, column: columnRoom) else {
            return 0
        }
        return columnRoom
    }

    /// The address field: raised over a page by ⌘L or ⌘K, and standing on its
    /// own whenever a tab has nowhere to be yet.
    @ViewBuilder
    private var field: some View {
        // SplitStage draws fields within their panes. Draw window-centred
        // fields here instead, with one owner for the keyboard.
        if browser.fieldOnWindow || browser.fieldOverPeek {
            // Settings › The field in the middle of the window: over the
            // whole window, as Arc's, in place of the page's (idea 753).
            // And over a peek, whose panel covers the pane's field. It
            // keeps the place the setting gives it (see fieldOverPeek).
            ActiveWindowWidth(windowRoom: windowRoom) { width in
                let inset = windowFieldInset(for: width)
                Omnibox(browser: browser, over: true, high: browser.prefs.fieldOnWindow)
                    .padding(.leading, sideOnRight ? 0 : inset)
                    .padding(.trailing, sideOnRight ? inset : 0)
            }
        } else if browser.prefs.splitView {
            // Keep the blank page's tiles with its field and use the page's
            // vertical room, with the full window's width.
            SwipeSided(side: browser.aheadDrawn) { _ in
                if let tab = browser.windowBlankID {
                    ActiveWindowWidth(windowRoom: windowRoom) { width in
                        let inset = windowFieldInset(for: width)
                        BlankField(browser: browser, tab: tab)
                            .padding(.leading, sideOnRight ? 0 : inset)
                            .padding(.trailing, sideOnRight ? inset : 0)
                    }
                    .transaction { $0.animation = nil }
                    .transition(.opacity)
                }
            }
            .padding(.top, chrome.height)
            .padding(.bottom, farGap)
        } else {
            let column = sidebar && browser.windowBlankID == nil ? columnRoom : 0
            ZStack {
                // Keep the arrow cursor across the New Tab canvas and site tiles
                // when leaving the address field in any direction (#2039).
                if browser.fieldShowing {
                    CursorGround()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea()
                }
                HomeGrid(browser: browser)
                // The iPhone beta, a line under the field for now (IPhoneAsk.swift).
                IPhoneAskNewTab(browser: browser)
                // Higher up on an empty tab for whoever asked (Settings ›
                // A new tab's field higher up); over a page it stays put.
                Omnibox(
                    browser: browser,
                    over: !(browser.active?.isBlank ?? true),
                    high: browser.prefs.newTabFieldHigh && (browser.active?.isBlank ?? true)
                )
            }
            .padding(sideOnRight ? .trailing : .leading, column)
        }
    }

    /// What still comes over the page. Settings, History, Downloads,
    /// Bookmarks, Passwords, Bring Things Over and the release notes are
    /// tabs of their own now (see InternalPages.swift); what is left here
    /// either comes before there are tabs (Welcome) or comes once by itself
    /// and goes (What's New).
    @ViewBuilder
    private var panels: some View {
        if browser.welcoming {
            WelcomePanel(browser: browser, prefs: browser.prefs)
                .ignoresSafeArea()
        }
        // What's new, once after an update (see WhatsNew.swift). Every
        // version's notes are a tab.
        if browser.newsShowing, let release = WhatsNew.current {
            sheet {
                WhatsNewCard(release: release, close: { browser.newsShowing = false }, settings: {
                    browser.newsShowing = false
                    browser.show(InternalPage(.settings, SettingsPanel.Page.whatsNew.rawValue))
                }, open: { url in
                    browser.newsShowing = false
                    _ = browser.open(url, foreground: true)
                })
            } close: { browser.newsShowing = false }
        }
        // Help › Search for iPhone… (see IPhoneAsk.swift).
        if browser.iphoneAsking {
            sheet {
                IPhoneAskCard(close: { browser.iphoneAsking = false }, open: { url in
                    browser.iphoneAsking = false
                    _ = browser.open(url, foreground: true)
                })
            } close: { browser.iphoneAsking = false }
        }
        if browser.reviewing {
            // No dimming for this one: the whole point is to keep looking at
            // the page while the list offers to put things back on it.
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { browser.reviewing = false }
                HiddenPanelPlace(browser: browser)
                    .transition(.scale(scale: 0.97, anchor: .top).combined(with: .opacity))
            }
            .ignoresSafeArea()
            .transition(.opacity)
        }
        if let host = browser.styling {
            // The same: the page stays in view, wearing what you type.
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { browser.styling = nil }
                StylePanel(browser: browser, host: host)
                    .id(host)
                    .padding(.top, Metrics.strip + 8)
                    .padding(.trailing, 14)
                    .transition(.scale(scale: 0.97, anchor: .topTrailing).combined(with: .opacity))
            }
            .ignoresSafeArea()
            .transition(.opacity)
        }
    }

    /// The ⌃Tab switcher, small windows' moons included. Its own property:
    /// written inline, body is more than the type checker will take.
    private var switcherOverlay: some View {
        TabSwitcherOverlay(
            switcher: browser.tabSwitcher,
            tab: { [browser] id in browser.tabs.first { $0.id == id } ?? LittleWindow.holding(id)?.tab },
            current: browser.activeID,
            glassy: browser.glassy,
            pick: { [browser] id in browser.commitTabSwitch(picking: id) }
        )
    }

    /// The window held, dressed and named for the page in front (see
    /// WindowTitle.swift), which it offers to your other devices too (see
    /// Handoff.swift).
    private var windowSetup: some View {
        ZStack {
            WindowSetup(ready: setUp)
            WidthBridge(active: needsWidth, windowRoom: windowRoom, width: $observedWidth)
            if let tab = browser.active {
                // Not the window a view leaving it (Browsers.rehost)
                // was in: its name and its Handoff are the next browser's.
                let window = browser.window === window ? window : nil
                WindowTitle(tab: tab, window: window).id(tab.id)
                Handoff(tab: tab, prefs: browser.prefs, window: window).id(tab.id)
            }
        }
        // With no tab in front, nothing stays offered from the last one.
        .onChange(of: browser.activeID) { _, id in
            // Not from a window this view is leaving (Browsers.rehost).
            if id == nil, let window, browser.window === window {
                Handoff.offer(nil, in: window)
            }
        }
    }

    var body: some View {
        let _ = Bench.count("content")
        window_
            // The column folded away, and out again at the edge (see Fold.swift).
            .overlay(alignment: sideOnRight ? .trailing : .leading) {
                if fullscreenTab == nil {
                    Fold(browser: browser, prefs: browser.prefs, onDrag: { [edges] in edges.side = $0 })
                }
            }
            .overlay(alignment: .bottom) { bars }
            .overlay {
                // The peeks over the page, and their Mission Control over the
                // whole window: the layer knows where the page sits, so the
                // peeks can move out from it to the grid.
                PeekLayer(
                    browser: browser,
                    pageInsets: EdgeInsets(
                        top: chrome.height,
                        leading: sideOnRight ? 0 : chrome.width,
                        bottom: 0,
                        trailing: sideOnRight ? chrome.width : 0
                    )
                )
                .ignoresSafeArea()
            }
            .overlay { field }
            // The card for a new space with the column as icons: too narrow
            // for its name and field, it comes over the page, beside the
            // column, as wide as it is anywhere else (idea 835).
            .overlay(alignment: sideOnRight ? .topTrailing : .topLeading) {
                if browser.makingSpace, sidebar, browser.prefs.iconColumn {
                    NewSpaceCard(browser: browser)
                        .frame(width: 260)
                        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
                            Palette.hairline,
                            lineWidth: 1
                        ))
                        .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
                        .padding(sideOnRight ? .trailing : .leading, sideWidth + 12)
                        .padding(.top, 60)
                        .transition(.opacity)
                }
            }
            // Every space's column side by side, from the button at the
            // column's foot (SpacesSpread.swift): over the column, in the
            // room the page gives up to them (columnRoom), the page beside.
            .overlay(alignment: sideOnRight ? .topTrailing : .topLeading) {
                if spreads {
                    // From the window's edge: the column is one of the panels
                    // while they are out, the tray in its place.
                    SpacesSpread(
                        browser: browser,
                        onRight: sideOnRight,
                        least: sideWidth,
                        page: PageCard(
                            corner: cardCorner,
                            top: cardInsets.top,
                            bottom: cardInsets.bottom
                        )
                    )
                    .frame(width: columnRoom, alignment: sideOnRight ? .trailing : .leading)
                    // Faded in and out: the panels themselves drop into
                    // place and fan out, and go back the same way
                    // (SpacesSpread.Phase).
                    .transition(.opacity)
                }
            }
            .overlay { panels }
            // A new download's file on its way to the downloads button.
            // Only with Settings › Appearance › Animate downloads on: off, nothing
            // here watches the downloads at all.
            .overlay {
                if browser.prefs.animatesDownloads || browser.downloadsEdge {
                    DownloadFlightLayer(browser: browser, gauge: browser.gauge, onRight: sideOnRight)
                }
            }
            .overlay { switcherOverlay }
            .overlay(alignment: .topTrailing) {
                if let job = browser.fileImport {
                    ImportProgress(browser: browser, job: job)
                }
            }
            .environment(\.tabShortcutNumbers, browser.tabShortcutNumbers)
            // One gradient across the column, the bars and the ground alike.
            .environment(\.windowRoom, windowRoom)
            // And as strongly, Subtle, Rich, Vivid or Bold, as the space on screen asks.
            .environment(\.washStrength, browser.washStrength)
            // The live tab as a pane of Liquid Glass, where the Mac has it.
            .environment(\.liquidTabs, browser.prefs.liquidTabs && LiquidTab.available)
            .environment(\.pinCorner, browser.prefs.pinCorner.ratio)
            // The field comes on its spring, and goes quickly: once Return
            // is pressed the page is on its way, and the field is not what
            // there is to watch.
            .animation(browser.fieldShowing ? Motion.settle : Motion.quick, value: browser.fieldShowing)
            // Follow the native title bar in full screen. The page stays in
            // place when the menu bar overlays it or the buttons sit beside the tabs.
            .padding(.top, browser.revealPush)
            .ignoresSafeArea()
            .background(windowSetup)
            .onChange(of: browser.prefs.sidebar) { _, _ in
                DispatchQueue.main.async {
                    Lights.refresh(window)
                    measureLights()
                }
            }
            .onChange(of: browser.asCards) { _, _ in
                // The ground the page's card sits on, or the page's own.
                browser.paintGround(window)
            }
            .onChange(of: browser.glassy) { _, _ in browser.paintGround(window) }
            .onChange(of: browser.prefs.glassPages) { _, _ in browser.paintGround(window) }
            .onChange(of: browser.fullScreen) { _, _ in browser.paintGround(window) }
            // Square corners with the column folded away (see WindowCorners):
            // from the moment ⌘S gives the page the column's room.
            .onChange(of: browser.squareCorners) { _, square in
                WindowCorners.set(window, square: square, animated: true)
            }
            // The lights sit on the strip's middle, which moves with its height.
            .onChange(of: browser.prefs.compactStrip) { _, _ in
                DispatchQueue.main.async {
                    Lights.refresh(window)
                    measureLights()
                }
            }
            .onChange(of: browser.prefs.sidePosition) { _, _ in
                DispatchQueue.main.async {
                    Lights.refresh(window)
                    measureLights()
                }
            }
            .onChange(of: browser.prefs.columnWidth) { _, _ in
                DispatchQueue.main.async {
                    Lights.refresh(window)
                    measureLights()
                }
            }
            // The stacked lights' band is a gap taller while the folded
            // column is a card, once as it starts and once as it docks.
            .onChange(of: browser.columnFloats) { _, _ in Lights.refresh(window) }
            // On the right, the lights sit in the column's corner, which
            // moves with its edge.
            .onChange(of: edges.side) { _, _ in
                guard sideOnRight else {
                    return
                }
                DispatchQueue.main.async {
                    Lights.refresh(window)
                    measureLights()
                }
            }
            // Stepping away to another app: macOS draws its own resting
            // buttons, and on a light window they come out nearly white. Ours
            // go on in their place until the app comes back.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                browser.tabSwitcher.cancel()
                if browser.commandHeld {
                    browser.commandHeld = false
                }
                if browser.spaceKeysHeld {
                    browser.spaceKeysHeld = false
                }
                measureLights()
                // Not in full screen, a split's half included: there macOS
                // brings its own buttons down with the title bar, and ours,
                // left where the window's buttons were before, made a second
                // row of them under it (idea 929).
                resting?.isHidden = window?.styleMask.contains(.fullScreen) ?? false
                // Only the window you were in, or every window's video would come.
                browser.appLeft()
                SecureInput.scheduleRelease()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
                if ours(note) != nil {
                    Browsers.becameKey(browser)
                    browser.windowReturned()
                }
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter
                    .publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            ) { _ in
                if browser.prefs.keepsWindow, browser.tabs.contains(where: \.immersed) {
                    immersing()
                }
                browser.windowReturned()
                SecureInput.scheduleRelease()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { note in
                if let window, (note.object as? NSWindow) === window {
                    browser.windowReturned()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMoveNotification)) { note in
                if ours(note) != nil {
                    browser.windowMoved()
                }
            }
            .onReceive(
                NotificationCenter.default
                    .publisher(for: NSWindow.didChangeOcclusionStateNotification)
            ) { note in
                if ours(note) != nil {
                    browser.windowVisibilityChanged()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                if let window, (note.object as? NSWindow) === window {
                    browser.tabSwitcher.cancel()
                    if browser.commandHeld {
                        browser.commandHeld = false
                    }
                    if browser.spaceKeysHeld {
                        browser.spaceKeysHeld = false
                    }
                    SecureInput.scheduleRelease()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { note in
                if let window = ours(note) {
                    browser.fullScreen = true
                    FullScreenReveal.of(window, browser: browser).entering()
                    resting?.isHidden = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { note in
                if let window = ours(note) {
                    browser.fullScreen = false
                    FullScreenReveal.of(window, browser: browser).leaving()
                    // The column's picture is full screen's alone (ColumnCarry).
                    Browsers.slot(of: window).map(ColumnCarry.cancel(in:))
                }
            }
            // And as it is once there, or back: a way in that macOS gave up
            // on half way says so only by where the window ends up.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { note in
                if let window = ours(note) {
                    browser.fullScreen = window.styleMask.contains(.fullScreen)
                    if browser.fullScreen {
                        FullScreenReveal.of(window, browser: browser).entering()
                    }
                    browser.paintGround(window)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { note in
                if let window = ours(note) {
                    browser.fullScreen = window.styleMask.contains(.fullScreen)
                    browser.paintGround(window)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { note in
                if let window = ours(note) {
                    browser.paintGround(window)
                }
            }
            .onReceive(
                NotificationCenter.default
                    .publisher(for: NSApplication.didChangeScreenParametersNotification)
            ) { _ in
                if let window, browser.window === window {
                    browser.paintGround(window)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                resting?.isHidden = true
                browser.appBack()
            }
            .onChange(of: browser.fieldShowing) { _, showing in
                if showing {
                    DispatchQueue.main.async { browser.askFocus() }
                } else {
                    handBack()
                }
            }
            .onChange(of: browser.activeID) { _, _ in handBack() }
            .animation(Motion.settle, value: browser.welcoming)
            .animation(Motion.settle, value: browser.newsShowing)
            .animation(Motion.settle, value: browser.iphoneAsking)
            .animation(Motion.settle, value: browser.reviewing)
            .animation(Motion.settle, value: browser.styling)
            .onAppear {
                watchKeys()
                browser.askFocus()
                // Over a page, the page has the keys from the start. Left with
                // the window, the Mac's keyboard navigation handed them to the
                // first button that takes them, Reload, ringed.
                handBack()
                // Addresses from other apps have somewhere to go from here on.
                Links.hand(to: browser)
                BookmarkMenu.shared.start(for: browser)
                Browsers.watchFrames()
            }
    }

    /// Give the keyboard back to the page once the field is done with it.
    ///
    /// Nothing did this before, so after typing an address the window's first
    /// responder was a text field that no longer existed: typing went nowhere
    /// until you clicked the page. It also mattered more than it looked —
    /// WebAuthn refuses to run on a document that isn't focused, and so do a
    /// number of paste and shortcut handlers pages install for themselves.
    private func handBack() {
        guard !browser.fieldShowing, browser.editingTab == nil else {
            return
        }
        DispatchQueue.main.async {
            guard !browser.fieldShowing, browser.editingTab == nil else {
                return
            }
            // Search's own pages have no web view to hand the keys to, and
            // nor has a tab whose page is in another window
            // (Twins.takeLivePage): asking for one would build it empty.
            guard browser.active?.page == nil, let web = browser.active?.built, let window = web.window else {
                return
            }
            // Not in a window a trade gave the other browser (Browsers.rehost):
            // its keys are that one's. Any other, WebKit's full screen too, still.
            if Browsers.tradedAway(window, from: browser) {
                return
            }
            if let responder = window.firstResponder as? NSView,
               responder === web || responder.isDescendant(of: web) {
                return
            }
            window.makeFirstResponder(web)
        }
    }

    // MARK: - the window

    /// A line at the bottom that comes into focus, says one thing, and goes.
    @ViewBuilder
    private var announcement: some View {
        if let text = browser.announcement {
            HStack(spacing: 8) {
                Text(text)
                    .foregroundStyle(Palette.ink)
                // A file just saved: the line shows it in the Finder.
                if browser.announcedFile != nil {
                    Text("Show in Finder")
                        .foregroundStyle(Palette.muted)
                } else if browser.announcedTab != nil {
                    // A link opened behind: the line goes to it (#1897).
                    Text("Go to Tab")
                        .foregroundStyle(Palette.muted)
                }
            }
            .font(.system(size: 12))
            .contentShape(Capsule())
            .onTapGesture {
                if let file = browser.announcedFile {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                } else if browser.announcedTab != nil {
                    browser.goToAnnouncedTab()
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.10), radius: 18, y: 6)
            // Comes into focus where it stands, and goes out of it: no
            // travel, so it doesn't rise from or sink into the edge. With
            // Reduce Motion, a plain fade.
            .transition(
                Motion.reduced ? .opacity
                    : .modifier(
                        active: Focus(blur: 8, scale: 0.9, opacity: 0),
                        identity: Focus(blur: 0, scale: 1, opacity: 1)
                    )
            )
        }
    }

    /// A dark pill, for the one mode this browser has. It stays up for as long
    /// as the mode does, which is how you know you are still in it.
    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Palette.ground.opacity(0.92))
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(Palette.ink.opacity(0.92), in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
    }

    /// The same dimmed ground and spring for every panel that floats over a
    /// page, so they read as one kind of thing.
    @ViewBuilder
    private func sheet<Panel: View>(
        @ViewBuilder _ panel: () -> Panel,
        close: @escaping () -> Void
    ) -> some View {
        ZStack {
            // The floor owns the cursor; see CursorGround.
            CursorGround()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            Color.black.opacity(0.10)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
            panel()
                .transition(.scale(scale: 0.97).combined(with: .opacity))
        }
        .transition(.opacity)
    }

    /// True while the tabs are down the left, and not folded away (see Fold.swift).
    private var sidebar: Bool {
        browser.prefs.sidebar && !browser.folded && fullscreenTab == nil
    }

    /// The column has its own corner for the lights, so the page beside it
    /// starts at the very top; the strip needs a band.
    private var band: CGFloat {
        guard fullscreenTab == nil else {
            return 0
        }
        // Folded, the strip is out of the window and the page has its height.
        return browser.prefs.sidebar || browser.folded ? 0 : Metrics.strip
    }

    /// Either visible pane may give its page to WebKit's fullscreen window.
    /// Read through immersionRevision: a tab's going full screen and coming
    /// back are the tab's changes, not the browser's, and this view watches
    /// only the browser (see fullscreenWatch).
    private var fullscreenTab: Tab? {
        _ = immersionRevision
        guard browser.prefs.splitView else {
            return browser.active.flatMap { browser.fillsHere($0) ? $0 : nil }
        }
        if let split = browser.activeSplit,
           let immersed = browser.tabs.first(where: { split.contains($0.id) && browser.fillsHere($0) }) {
            return immersed
        }
        return browser.active.flatMap { browser.fillsHere($0) ? $0 : nil }
    }

    /// The pages on screen, watched for full screen. The page alone too: left
    /// unwatched, a video's full screen ended with nothing to draw the window
    /// again, and the column stayed away until something else did — until
    /// the column was switched off and on again, as it was reported.
    @ViewBuilder
    private var fullscreenWatch: some View {
        if browser.prefs.splitView, let split = browser.activeSplit {
            ForEach(browser.tabs.filter { split.contains($0.id) }) { pane in
                TabImmersionWatch(tab: pane) { immersing() }.id(pane.id)
            }
        } else if let active = browser.active {
            TabImmersionWatch(tab: active) { immersing() }.id(active.id)
        }
    }

    /// A page going full screen or coming back: everything around it at
    /// once, in one transaction and without animation — the column, the
    /// strip, the card's gap and corners, the bookmarks bar, the side panel,
    /// Split View's other page, and the room the page leaves them, given
    /// with them rather than after a slide (see `make(room:after:)`). WebKit's
    /// window covers ours both ways when this happens (see Tab.immersed), so
    /// there is nothing to watch move; one at a time, each in its own turn
    /// and on its own curve, they resized the page four or five times on the
    /// way back from a YouTube video.
    private func immersing() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            // The folded column reads this too (Browser.fillsHere).
            browser.objectWillChange.send()
            immersionRevision += 1
            roomTicket += 1
            room = chrome
            farRoom = farGap
        }
    }

    /// Put the resting circles in the title bar, exactly over the buttons.
    private func measureLights() {
        guard let window,
              let close = window.standardWindowButton(.closeButton),
              let titlebar = close.superview
        else {
            return
        }

        // The circles of the window this view is in now: one moved here by
        // a trade (Browsers.rehost) finds those the other browser's view put
        // there, and its own are the other window's, which taken along
        // would leave that title bar without them.
        let view = titlebar.subviews.lazy.compactMap { $0 as? RestingLights }.first ?? RestingLights()
        if view.superview !== titlebar {
            view.frame = titlebar.bounds
            view.autoresizingMask = [.width, .height]
            titlebar.addSubview(view, positioned: .above, relativeTo: nil)
        }
        if resting !== view {
            resting = view
        }
        view.spots = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
            .compactMap { window.standardWindowButton($0) }
            .map { $0.convert($0.bounds, to: view) }
        view.isHidden = NSApp.isActive || window.styleMask.contains(.fullScreen)
    }

    /// The window, once there is one: held, dressed, and named for the page
    /// in front so its name doesn't wait for the next change.
    private func setUp(_ window: NSWindow) {
        // A view in a window that is another browser's by now (a trade,
        // Browsers.rehost, moved it on again before this turn came) dresses
        // nothing there: dressed for it a tucked one, it went out of sight.
        // Asked of the window rather than of browser.window, which can still
        // be a closed window's when SwiftUI brings its own back anew.
        if Browsers.tradedAway(window, from: browser) {
            return
        }
        held.window = window
        dress(window)
        if let tab = browser.active {
            WindowTitle.set(tab, in: window)
        }
        // Again for a view a trade moved here (Browsers.rehost): its onAppear
        // came in the window it left. Safe in any window: each is harmless twice.
        watchKeys()
        browser.askFocus()
        handBack()
    }

    private func dress(_ window: NSWindow) {
        browser.window = window
        // Off screen at once, while a link's small window keeps the browser's
        // windows away (see Browsers.keepAway).
        Browsers.putAway()
        // Tucked behind another profile's window before it had one: SwiftUI's
        // window, whose browser a relaunch tucks (Browsers.restore runs as
        // the scene appears, before this) when another profile was on screen
        // at quit. Nothing could order it out then, so it goes now, as a
        // tucked window opened by hand never comes in (#1060).
        if browser.tucked {
            window.animationBehavior = .none
            window.isExcludedFromWindowsMenu = true
            window.orderOut(nil)
        } else {
            // SwiftUI leaves the window of a Window scene out of the Window
            // menu, and so out of the Dock icon's list of windows and, it
            // seems, ⌘`'s round: with a second window open, there was no
            // going from one to the other there (idea 1047).
            window.isExcludedFromWindowsMenu = false
        }
        window.tabbingMode = .disallowed
        // The delegate that asks about Markdown drafts on closing; full
        // screen is macOS's own way in and out. Again on each setup: should
        // SwiftUI have put its own delegate back, that one goes behind anew.
        FullScreenTransition.adopt(window)
        // No picture of the window for macOS's state restoration: Search
        // brings its windows back itself, from its own files. AppKit drew
        // one a while after launch and after each change, a buffer the
        // window's size in pixels (16 MB for a 1280-point window, 60 for a
        // 5K screen) that the allocator then kept as part of the app.
        window.disableSnapshotRestoration()
        // Light or dark is the app's to say (Settings › Appearance); the
        // window only has to be the ground colour that goes with it.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // A window put back in full screen is so before any notice says it.
        // Not a tucked one's: its browser keeps the layout of the window on
        // screen, which it comes into at once (OneWindow.fitTucked, rehost).
        if !browser.tucked {
            browser.fullScreen = window.styleMask.contains(.fullScreen)
        }
        let reveal = FullScreenReveal.of(window, browser: browser)
        if window.styleMask.contains(.fullScreen) {
            reveal.entering()
        }
        browser.paintGround(window)
        WindowCorners.set(window, square: browser.squareCorners, animated: false)
        // The strip does the dragging, so the page underneath can't be grabbed
        // by accident while selecting text.
        window.isMovableByWindowBackground = false
        // Nor by its title bar, which the strip is all the way down: AppKit
        // would move the window on any drag there, a tab picked up to take
        // it elsewhere in the row included. DragStrip moves it instead. The
        // window stays movable, though — macOS's Window › Move & Resize, its
        // tiling and the tools that arrange windows ask for a movable one
        // (#286) — and is made unmovable only while the pointer is over the
        // strip (see DragStrip).
        window.isMovable = true

        // The traffic lights set in from the corner and centred in the strip's
        // height, in both modes, without a toolbar's rounder corners — see
        // Lights.swift. The column's first row is the strip's height too, so
        // its three doors sit on the lights' line.
        let edges = self.edges
        Lights.keep(window, centreX: { window in
            browser.prefs.sidebar && browser.prefs.sidePosition == .right
                ? window.frame.width - (edges.side ?? browser.prefs.columnWidth) + Lights.centre.x
                : Lights.centre.x
        }, vertical: { _ in browser.prefs.iconColumn }, drop: { _ in
            browser.columnFloats ? Metrics.cardGap : 0
        }) { measureLights() }
        DispatchQueue.main.async { measureLights() }

        // The traffic lights are drawn — measured, they paint themselves — but
        // the window shows white where they are. The content view fills the
        // whole window, title bar included, and its layer was compositing over
        // the title bar's own. AppKit's subview order said otherwise; Core
        // Animation is the one actually deciding, so it is told directly.
        DispatchQueue.main.async {
            guard let close = window.standardWindowButton(.closeButton),
                  let container = close.superview?.superview,
                  let content = window.contentView,
                  let frame = content.superview
            else {
                return
            }
            // Full screen keeps the title bar in a window of its own (see
            // Lights.place); a window put back in full screen at launch, or
            // opened from one, has it there already. Taken back into this
            // window, its buttons showed at the window's foot, out of reach.
            // Full screen ending puts it back above the content view itself,
            // its zPosition kept.
            if container.superview === frame {
                frame.addSubview(container, positioned: .above, relativeTo: content)
            }
            container.wantsLayer = true
            container.layer?.zPosition = 10
        }
    }

    // MARK: - keys

    /// A web view takes first responder and keeps most of the keyboard, so the
    /// shortcuts are caught before the event ever reaches it. The menu carries
    /// the same commands for anyone looking for them, and never sees these
    /// keystrokes because this runs first.
    private func watchKeys() {
        let id = ObjectIdentifier(browser)
        if let old = ContentView.monitors[id] {
            NSEvent.removeMonitor(old)
        }
        ContentView.monitors[id] = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown,
            .flagsChanged,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
        ]) { event in
            if event.type != .keyDown, event.type != .flagsChanged {
                // A click in this window means a close is no longer the last
                // thing done (Browser.lastClose). On the way down, so the
                // close a click on a tab's cross makes, on the way up, is.
                guard let window = ownWindow, event.window === window else {
                    return event
                }
                Browser.lastClose = nil
                Browser.lastMove = nil
                // Where a download a click starts sets off from (DownloadFlight).
                if event.type != .otherMouseDown, let height = window.contentView?.bounds.height {
                    let at = event.locationInWindow
                    browser.lastPress = (CGPoint(x: at.x, y: height - at.y), CACurrentMediaTime())
                }
                // A click on the tab switcher, in this window only (see
                // Browser.clickTabSwitcher), turned into the top-left
                // coordinates SwiftUI's frames are in.
                guard event.type == .leftMouseDown, let height = window.contentView?.bounds.height
                else {
                    return event
                }
                let at = event.locationInWindow
                return browser.clickTabSwitcher(at: CGPoint(x: at.x, y: height - at.y)) ? nil : event
            }
            // Every window has a monitor, and every monitor hears every key:
            // each takes only its own window's, and the one in front takes
            // those of windows that aren't a browser's (a panel). A small
            // window's are its own (LittleWindow.watchKeys).
            // The address field raised from another app answers its own keys
            // (Launcher.swift), as does the panel asking which space a link
            // opens in (LinkChooserPanel.swift): taken here, Escape would put
            // away what is up in the window behind it, ⌘W close a tab there,
            // and a key typed while this window's field is on its way be held
            // for it.
            if event.window is LauncherPanel {
                return event
            }
            guard mine(event) else {
                return event
            }
            guard event.type == .keyDown else {
                // ⌃ with the tab numbers on it (Settings › Spaces & Pins) is
                // also the switcher's: its cards are up, not the numbers.
                let held = browser.prefs.showsTabShortcuts && KeyCombo.holdsTabNumbers(event.modifierFlags)
                    && !(KeyCombo.spacesOnCommand && browser.tabSwitcher.active)
                if browser.commandHeld != held {
                    browser.commandHeld = held
                }
                // The spaces' key, for their buttons' numbers (idea 1451):
                // not while ⌃Tab's cards are up.
                let spacesHeld = browser.prefs.showsTabShortcuts && browser.showsSpaces
                    && KeyCombo.holdsSpaceNumbers(event.modifierFlags) && !browser.tabSwitcher.active
                if browser.spaceKeysHeld != spacesHeld {
                    browser.spaceKeysHeld = spacesHeld
                }
                // ⌃ let go of switches to the tab the switcher is on — or
                // whichever its key is held with (Settings › Shortcuts).
                if browser.tabSwitcher.active, !ShortcutStore.shared.recentHeld(event.modifierFlags) {
                    browser.commitTabSwitch()
                }
                // ⌘ let go of ends a ⌘K walk, wherever it stopped.
                if !event.modifierFlags.contains(.command) {
                    browser.landSummon()
                }
                return event
            }
            ContentView.keyed(event)
            // Escape while a page holds the pointer (a game, see PointerLock)
            // is the page's, which lets the pointer go on it, ahead of the
            // find bar, the field, or a full screen's Esc twice.
            if PointerLock.shared.escape(event) {
                return event
            }
            if DevToolsPackages.keyDown(event, in: browser) {
                return nil
            }
            // Escape on a page filling the screen is WebKit's, which leaves
            // on the first one, as Safari does. Its window isn't a browser's,
            // so the key came here first and put away what was left up in
            // the window behind the video, a find bar or the address field,
            // and only the second press reached the page.
            // A ⌃Tab switcher up behind it goes too, or letting ⌃ go would
            // switch tabs as the page comes back. With Esc twice asked for
            // (Settings › General), as in Arc, the first press only puts a
            // reminder up (see FullScreenEscape).
            if event.keyCode == 53, let page = ContentView.pageFillingScreen(event) {
                if browser.tabSwitcher.active {
                    browser.tabSwitcher.cancel()
                }
                if browser.prefs.escapeTwice, !FullScreenEscape.shared.passes(event, to: page) {
                    return nil
                }
                if page.usesInWindowFullScreen {
                    if !event.isARepeat {
                        InWindowFullScreen.leave(page)
                    }
                    return nil
                }
                return event
            }
            // ⌃Tab, ⌘T and ⌘1–⌘9 on a page filling the screen act on the
            // window behind it, as they did, and also end the page's full
            // screen as its own button does: the key says the video is being
            // left, and the tab they went to was there only after Esc (#1042).
            if let page = ContentView.pageFillingScreen(event), ContentView.movesTab(event) {
                if page.usesInWindowFullScreen {
                    InWindowFullScreen.leave(page)
                } else {
                    page.evaluateInSearch("if (document.fullscreenElement) document.exitFullscreen(); void 0")
                }
            }
            // A key typed while the field is on its way is the field's (holdKey),
            // Escape in a full-screen window included.
            if browser.holdKey(event) {
                return nil
            }
            // Escape in this window while it is itself in macOS full screen
            // (the green button, ⌃⌘F). Nothing in Search wanting it, it went
            // on through the page to AppKit, which takes the window out of
            // full screen on it: one press, whatever it was meant for. With
            // Esc twice asked for, Search's own Escape jobs still go first and
            // at one press — the find bar, the address field, a peek, a panel,
            // a rename, a new tab never sent anywhere, the ⌃Tab switcher —
            // and a press none of them wants is kept from the page and from
            // AppKit and counted instead (see FullScreenEscape): the first
            // puts the reminder up, a second within two seconds leaves. Held
            // down, its repeats are kept and count for nothing.
            // Without it, as in Safari: the press is the page's, to close
            // its own pop-up, and the window stays in full screen even when
            // the page has no use for it (idea 582). WebKit hands a key it
            // didn't use back through the app; that copy goes no further,
            // where AppKit would have taken the window out on it.
            if event.keyCode == 53,
               !browser.prefs.escapeTwice,
               let window,
               event.window === window,
               window.styleMask.contains(.fullScreen) {
                if FullScreenEscape.shared.cameBack(event) {
                    return nil
                }
                if take(event) {
                    return nil
                }
                if let page = (window.firstResponder as? NSView).flatMap(FullScreenEscape.page(holding:)) {
                    FullScreenEscape.shared.handOver(event)
                    page.keyDown(with: event)
                    return nil
                }
                return event
            }
            if event.keyCode == 53,
               browser.prefs.escapeTwice,
               let window,
               event.window === window,
               window.styleMask.contains(.fullScreen) {
                if event.isARepeat {
                    return nil
                }
                if take(event) {
                    return nil
                }
                FullScreenEscape.shared.press(event, leaving: window)
                return nil
            }
            return take(event) ? nil : event
        }
        ContentView.keyHooks[id] = { event in
            ContentView.keyed(event)
            return take(event) ? nil : event
        }
    }

    /// Any key but ⌘Z itself means a close is no longer the last thing
    /// done, and ⌘Z no longer undoes it (Browser.lastClose). Before anything
    /// acts on the key: ⌘W's own close is then the last.
    private static func keyed(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags != .command || event.shortcutCharacters != "z" {
            Browser.lastClose = nil
            Browser.lastMove = nil
        }
    }

    /// Each browser's key monitor. Kept here rather than in the view, so
    /// that a window closed for good takes its monitor and hook with it
    /// (see `forget`), and they no longer hold its browser.
    private static var monitors: [ObjectIdentifier: Any] = [:]

    /// The browser whose monitor takes a popup window's keys: the window in
    /// front that isn't a popup, or else the first that still listens.
    private static var popupKeys: Browser? {
        let front = Browsers.frontBrowser
        if monitors[ObjectIdentifier(front)] != nil {
            return front
        }
        return Browsers.all.first { monitors[ObjectIdentifier($0)] != nil }
    }

    static func forget(_ browser: Browser) {
        let id = ObjectIdentifier(browser)
        if let monitor = monitors.removeValue(forKey: id) {
            NSEvent.removeMonitor(monitor)
        }
        keyHooks[id] = nil
    }

    /// The window a notice is about, if it is this view's and still its
    /// browser's: a view whose browser traded windows (Browsers.rehost)
    /// can hear one more before it goes, about a window that now holds the
    /// other browser, which it would mark full screen or bring forward.
    private func ours(_ note: Notification) -> NSWindow? {
        guard let window, (note.object as? NSWindow) === window, browser.window === window else {
            return nil
        }
        return window
    }

    /// This view's window while it is still its browser's: not one a trade
    /// (Browsers.rehost) gave the other browser before setUp has heard.
    private var ownWindow: NSWindow? {
        guard let window, browser.window === window else {
            return nil
        }
        return window
    }

    /// Whether a key is this window's to act on.
    private func mine(_ event: NSEvent) -> Bool {
        if let window = event.window, let owner = Browsers.browser(for: window) {
            // Popup hosts have no ContentView monitor of their own: a window
            // behind takes their keys. Not `acting`, which is the popup
            // itself once it has opened in front (#1146), so no monitor took
            // them and Escape left its camera question up.
            return owner.isPopup ? ContentView.popupKeys === browser : window === ownWindow
        }
        return Browsers.acting === browser
    }

    /// The page a key goes to, if it fills the screen: one WebKit has in its
    /// own window, where the page's view takes the keys, or one whose page
    /// said it is going (Tab.immersed, which is how the bench fakes it).
    private static func pageFillingScreen(_ event: NSEvent) -> PageView? {
        guard let page = event.window?.firstResponder as? PageView else {
            return nil
        }
        let fills = page.fullscreenState != .notInFullscreen
            || Browsers.all.contains { $0.tabs.contains { $0.immersed && $0.built === page } }
        return fills ? page : nil
    }

    /// A key that goes to another tab or a new one: the switcher's, ⌘T,
    /// ⌘1 through ⌘9 (⌃1–⌃9 while ⌘1–⌘9 switch spaces).
    private static func movesTab(_ event: NSEvent) -> Bool {
        if ShortcutStore.shared.recentSwitch(event) != nil {
            return true
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if let number = digits[event.keyCode], number != 0, flags == KeyCombo.tabNumberModifier {
            return true
        }
        return flags == .command && event.shortcutCharacters == "t"
    }

    /// The same handling the key monitor gives an event, for the bench to
    /// put a key through the app's own path — each window's own.
    static var keyHooks: [ObjectIdentifier: (NSEvent) -> NSEvent?] = [:]

    /// Whether the keyboard is in WebKit's Web Inspector: its own web view,
    /// or a view inside it. WebKit names its classes WKInspector…, as
    /// Stage.isInspector reads them.
    static func inInspector(_ responder: NSResponder?) -> Bool {
        var view = responder as? NSView
        while let current = view {
            if String(describing: type(of: current)).hasPrefix("WKInspector") {
                return true
            }
            if current is PageView {
                return false
            }
            view = current.superview
        }
        return false
    }

    /// The last key handed to the page before Search acted on it (see
    /// `pageFirst`): if WebKit sends it back unused, it is Search's.
    private static var passed: NSEvent?

    /// A key a page may want for itself — ⌘K in Slack, ⌘F in a Google Doc,
    /// ⌘S in an editor — goes to the page first, as it does in Chrome, and is
    /// Search's only if the page leaves it unused: WebKit then sends the same
    /// event back through the app, and it comes here a second time. Only
    /// while the page has the keyboard; in the address field or a panel,
    /// Search's keys are Search's. The keys that make and close tabs and step
    /// to the next or previous one stay Search's first, as Chrome keeps them
    /// its own; ⌘1–⌘9 and ⌘0 are the page's first, as in Chrome.
    /// ⌘R also stays Search's first so a sheet can't edit cells in place of
    /// reloading (#1667).
    ///
    /// ⌘K is always Search's, on every page: the way to any open page is
    /// the one key that must never be taken (Drice; #238). Slack, X, GitHub
    /// and ChatGPT use it themselves, and given it first they kept it.
    ///
    /// ⌘← and ⌘→ are Search's too while nothing is being typed: WebKit takes
    /// them to scroll the page sideways and never hands them back, so
    /// passing them on left them dead for going back and forward (#324).
    ///
    /// The Web Inspector, docked or in its own window, is a page of WebKit's
    /// and gets the same first turn while it has the keyboard: ⌘F there
    /// searches the DOM tree, as in Safari, not the page under it (#2519).
    private func pageFirst(_ event: NSEvent, key: String, shifted: Bool) -> Bool {
        let reserved = (key == "t") || (key == "w") || (key == "n" && shifted)
            || ((key == "[" || key == "]" || key == "{" || key == "}") && shifted)
            || (key == "z" && browser.veiling)
            || (key == "k" && !shifted)
            || (key == "r" && !shifted && !event.modifierFlags.contains(.option))
            || (!shifted && (event.keyCode == 123 || event.keyCode == 124) && !caretIn(event))
        guard !reserved,
              event.window?.firstResponder is PageView || ContentView.inInspector(event.window?.firstResponder)
        else {
            return false
        }
        if let passed = ContentView.passed, PageView.same(passed, event) {
            ContentView.passed = nil
            return false
        }
        ContentView.passed = event
        return true
    }

    /// Whether the caret is in something editable: the address field or a
    /// panel's, or a text box on the page, the peek's while it is in front.
    /// The page's own word on typing misses a click straight into a frame
    /// and never reaches into another site's, such as an embedded comment
    /// box; the web view has an input context while the caret is in
    /// something editable, in any frame. Asked of the tab under the peek,
    /// ⌘← in the peek's text box took that tab back.
    private func caretIn(_ event: NSEvent) -> Bool {
        let page = (browser.peekInFront ? browser.peekTab : nil) ?? browser.active
        return event.window?.firstResponder is NSTextView || page?.typing == true
            || page?.built?.inputContext != nil
    }

    /// Sends a caret-moving arrow key straight to the focused text editor or
    /// web view so AppKit's menu bar never runs a command rebound to it.
    /// SwiftUI's menuNeedsUpdate restores a CommandMenu item's keyEquivalent
    /// right before performKeyEquivalent matches it, so merely clearing the
    /// menu item and letting the event pass through still triggered Back and
    /// Forward behind the floating New Tab field (#1734).
    static func deliverCaretKey(_ event: NSEvent) -> Bool {
        if let editor = event.window?.firstResponder as? NSTextView {
            editor.keyDown(with: event)
            return true
        }
        if let page = event.window?.firstResponder as? PageView {
            page.keyDown(with: event)
            return true
        }
        return false
    }

    /// Menu items wearing a caret key — ⌘ or ⌥ with an arrow — set aside for
    /// one press so the field can have it. Put back on the next turn, after
    /// this event has been delivered: restoring before then would let the
    /// menu run the command in the same breath.
    static func silenceCaretEquivalents() -> [(NSMenuItem, String, NSEvent.ModifierFlags)] {
        guard let main = NSApp.mainMenu else {
            return []
        }
        let arrows = Set([
            NSLeftArrowFunctionKey,
            NSRightArrowFunctionKey,
            NSUpArrowFunctionKey,
            NSDownArrowFunctionKey,
        ].map { String(UnicodeScalar($0)!) })
        var stolen: [(NSMenuItem, String, NSEvent.ModifierFlags)] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu {
                    walk(submenu)
                }
                let mask = item.keyEquivalentModifierMask
                let commandOnly = mask.contains(.command) && !mask.contains(.option) && !mask.contains(.control)
                let optionOnly = mask.contains(.option) && !mask.contains(.command) && !mask.contains(.control)
                guard arrows.contains(item.keyEquivalent), commandOnly || optionOnly else {
                    continue
                }
                stolen.append((item, item.keyEquivalent, mask))
                item.keyEquivalent = ""
            }
        }
        walk(main)
        return stolen
    }

    static func restoreCaretEquivalents(_ stolen: [(NSMenuItem, String, NSEvent.ModifierFlags)]) {
        for (item, key, mask) in stolen {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = mask
        }
    }

    /// Whether the caret is in the window's address field: its field editor
    /// answers to the field, and the field to AddressField (Omnibox.swift).
    private static func inAddressField(_ window: NSWindow) -> Bool {
        guard let editor = window.firstResponder as? NSTextView else {
            return false
        }
        return (editor.delegate as? NSTextField)?.delegate is AddressField.Coordinator
    }

    private static func inTabAddressField(_ window: NSWindow) -> Bool {
        guard let editor = window.firstResponder as? NSTextView else {
            return false
        }
        return (editor.delegate as? NSTextField)?.delegate is TabAddressField.Coordinator
    }

    /// Whether the tab switcher can come up: in this window, with nothing
    /// over the page it would have to cover. The find bar isn't one: it sits
    /// in a corner, stays open, and looks again on the tab picked (#553).
    private func canSwitchTabs(_ event: NSEvent) -> Bool {
        guard let window, event.window === window else {
            return false
        }
        // Settings, History and the rest are tabs, and ⌃Tab goes to and
        // from them like any other.
        return browser.allowsTabSwitcher
    }

    /// The keys of the top row, by where they sit rather than what they type.
    static let digits: [UInt16: Int] = [
        18: 1,
        19: 2,
        20: 3,
        21: 4,
        23: 5,
        22: 6,
        26: 7,
        28: 8,
        25: 9,
        29: 0,
    ]

    private func take(_ event: NSEvent) -> Bool {
        // A question hanging from the window (Ask) answers its own keys. Esc
        // there is its Cancel: taken here, it closed the panel under it and
        // left the question up, with Return still on its first button.
        if event.window?.sheetParent != nil || NSApp.modalWindow != nil {
            return false
        }
        // A small window's keys are its own monitor's (LittleWindow.watchKeys),
        // there with or without a browser window. Taken here too, ⌘[ was
        // gone before the page had it.
        if LittleWindow.owning(event.window) != nil {
            return false
        }
        // Nor the address field raised from another app's (Launcher.swift),
        // or the panel asking which space a link opens in.
        if event.window is LauncherPanel {
            return false
        }
        // A popup window: ⌘W closes it, not a tab of the
        // window menus act on. New tabs return to its browser; Escape
        // dismisses its permission question.
        if let popup = Browsers.browser(for: event.window), popup.isPopup {
            if popup.websitePopup, let combo = KeyCombo(event: event) {
                if combo == ShortcutStore.shared.key(for: "file.newTab") {
                    popup.newTabByHand()
                    return true
                }
                if combo == ShortcutStore.shared.key(for: "file.newPrivateTab") {
                    popup.newShyTab()
                    return true
                }
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53, flags.isEmpty, popup.asking != nil {
                popup.cancelCapture() // the screen's question too
                return true
            }
            guard event.shortcutCharacters == "w", flags == .command else {
                return false
            }
            popup.window?.performClose(nil)
            return true
        }
        // A key being typed into Settings › Shortcuts is for the box.
        guard !ShortcutStore.shared.recording else {
            return false
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.shortcutCharacters
        // The Mission Control over the peeks is in front: Escape puts it away
        // and leaves the peek where it was, and a key typed with nothing held
        // doesn't reach the page behind it.
        if browser.peekMission {
            if event.keyCode == 53 {
                browser.closePeekMission()
                return true
            }
            if flags.intersection([.command, .option, .control]).isEmpty {
                return true
            }
        }
        if let tab = browser.active,
           tab.markdown != nil,
           !browser.peekInFront,
           key == "s",
           flags == .command || flags == [.command, .shift] {
            if !event.isARepeat {
                tab.saveMarkdown(as: flags.contains(.shift))
            }
            return true
        }
        if key == "z",
           let source = browser.active?.markdownEditor?.scroll.documentView,
           source === event.window?.firstResponder {
            return false
        }
        // ⌃Tab, or the key Settings › Shortcuts gave the switcher instead,
        // and whether ⇧ sends it back.
        let recent = ShortcutStore.shared.recentSwitch(event)

        // While the tab switcher is up, ⌃ and the arrows move through it and
        // ⌃Tab goes on below; any other key puts it away, and Escape does
        // nothing else. ⌃ is whatever the switcher's key is held with.
        if browser.tabSwitcher.active, recent == nil {
            if ShortcutStore.shared.recentOnly(flags) {
                let direction: TabSwitcher.Direction? = switch event.keyCode {
                case 123:
                    .left
                case 124:
                    .right
                case 125:
                    .down
                case 126:
                    .up
                default:
                    nil
                }
                if let direction {
                    browser.tabSwitcher.move(direction)
                    return true
                }
            }
            // ⌃W, ⌃R, ⌃M, ⌃O, when Settings › Tabs has them on: the card
            // picked, closed, reloaded, muted or kept, and the switcher stays up.
            if browser.prefs.switcherKeys,
               let action = TabSwitcher.Action(event),
               let id = browser.tabSwitcher.selectedID {
                if !event.isARepeat {
                    browser.act(action, onCard: id, in: browser.tabSwitcher)
                }
                return true
            }
            browser.tabSwitcher.cancel()
            if event.keyCode == 53 {
                return true
            }
        }

        // The accounts hanging from the sign-in box the caret is in: ↓ and ↑
        // move through them, as in Safari and Chrome, and Return takes the
        // one lit, as a click would (⇧Return: one of your card's rows into
        // the box alone). Until an arrow lights one, Return is the page's and
        // sends its form, and ↑ moves the caret as it always did.
        // A word still being composed (Japanese, Chinese, Korean input) keeps
        // ↓, ↑ and Return for its own candidates.
        if browser.suggesting != nil,
           let page = event.window?.firstResponder as? PageView,
           !((page as AnyObject as? NSTextInputClient)?.hasMarkedText() ?? false),
           flags.intersection([.command, .option, .control]).isEmpty {
            let shifted = flags.contains(.shift)
            switch event.keyCode {
            case 125 where !shifted:
                if browser.moveChoice(by: 1) {
                    return true
                }
            case 126 where !shifted:
                if browser.moveChoice(by: -1) {
                    return true
                }
            case 36, 76:
                if browser.takeLitChoice(alone: shifted) {
                    return true
                }
            default:
                break
            }
        }

        // Escape puts the page back. On a blank tab there is no page to put
        // back, so it belongs to whatever else wants it.
        if event.keyCode == 53 {
            if browser.editingTab != nil {
                browser.cancelTabEdit()
                return true
            }
            if browser.peekInFront {
                // The field raised over the peek is above it: Escape puts
                // the list's pick away first, then the field, and only then
                // the peek, one step at a time.
                if browser.fieldOverPeek {
                    if browser.picked != nil {
                        browser.picked = nil
                        return true
                    }
                    browser.dismiss()
                    return true
                }
                browser.dismissPeek()
                return true
            }
            if browser.makingSpace {
                browser.cancelSpaceCreation()
                withAnimation(Motion.glide) { browser.makingSpace = false }
                return true
            }
            // The same panels in the same order as ⌘W (Browser.closeFront).
            if browser.closePanel() {
                return true
            }
            if let page = event.window?.firstResponder as? PageView,
               page.handleMessageCodeEscape(event) {
                browser.dropChoice()
                return true
            }
            if browser.suggestionShown != nil {
                browser.dropChoice()
                return true
            }
            if browser.assisting != nil {
                browser.closeAssistant()
                return true
            }
            if browser.veiling {
                browser.toggleHiding()
                return true
            }
            if browser.snapping {
                browser.stopSnapping()
                return true
            }
            if browser.reviewing {
                browser.reviewing = false
                return true
            }
            if browser.styling != nil {
                browser.styling = nil
                return true
            }
            if browser.finding {
                browser.closeFind()
                return true
            }
            // The empty menu's default blank row shouldn't cost an extra Escape.
            if browser.picked != nil, !browser.blankTabPickedByDefault {
                browser.picked = nil
                return true
            }
            if browser.dismissFloatingSidebar() {
                return true
            }
            // Something typed into a new tab: Escape clears it first, the
            // tab staying where it is, as in Arc and Safari; the next Escape
            // finds the tab unused and takes it away (below). Before, a typed
            // word left Escape with nothing to do on a new tab.
            if let blank = browser.active,
               blank.isBlank,
               browser.editingTab == nil,
               !browser.typed.isEmpty || browser.siteChip != nil {
                browser.siteChip = nil
                browser.picked = nil
                browser.typed = ""
                blank.draft = ""
                return true
            }
            // A site chip or its inline editor holds focus: let SwiftUI
            // handle Escape first (closing the editor or returning focus to
            // the field) before closing a blank tab or dismissing ⌘T's field.
            if browser.tilesHaveFocus {
                return false
            }
            // A new tab never sent anywhere is itself what is open: Escape
            // takes it away, back to the tab you were on, which is the one
            // touched last. Chosen before closing, so close() doesn't wake a
            // neighbour on the way. Anything typed keeps it; so does being
            // the last tab open, where closing it would close the window or
            // open a pin you put down (#2141).
            if let blank = browser.active,
               blank.isBlank,
               browser.typed.isEmpty,
               let back = Browser.escapeBack(from: blank, among: browser.tabs) {
                browser.select(back)
                browser.close(blank)
                return true
            }
            guard browser.editing, browser.active?.isBlank == false else {
                return browser.escapeStops()
            }
            browser.dismiss()
            return true
        }

        // Keep split focus ahead of WebKit's arrow-key handling. Its panes
        // remain native first responders, so the menu shortcut alone would
        // never see ⌃⌘→ on a page.
        if browser.prefs.splitView,
           browser.activeSplit != nil,
           let combo = KeyCombo(event: event),
           !(combo.movesCaret && caretIn(event)) {
            let store = ShortcutStore.shared
            if combo == store.key(for: "tabs.focusLeftPane") {
                browser.focusPane(onLeft: true)
                return true
            }
            if combo == store.key(for: "tabs.focusRightPane") {
                browser.focusPane(onLeft: false)
                return true
            }
            if combo == store.key(for: "tabs.focusOtherPane") {
                browser.focusOtherPane()
                return true
            }
        }

        // ⌘Return keeps a peek, as its other button does: Return or the
        // keypad's Enter, by the key rather than what it types, whatever Caps
        // Lock says. Not while typing in the peeked page — a comment box or
        // a mail there sends with the same keys — by the page's word or by
        // the caret being in something editable, in any frame.
        // ⌥⌘Return, with Split View on, keeps it beside the page instead.
        if event.keyCode == 36 || event.keyCode == 76,
           flags.intersection([.command, .shift, .option, .control]) == .command
           || (browser.prefs.splitView && flags.intersection([.command, .shift, .option, .control]) == [
               .command,
               .option,
           ]),
           browser.peekInFront,
           !browser.peekMission,
           let peek = browser.peekTab,
           !peek.typing,
           peek.built?.inputContext == nil {
            browser.keepPeek(beside: flags.contains(.option))
            return true
        }
        if key == "o",
           flags.intersection([.command, .shift, .option, .control]) == .command,
           browser.peekInFront,
           !browser.peekMission {
            browser.keepPeek()
            return true
        }

        // Tab is the page's: it moves between a form's fields and a page's
        // links, as in every browser. It used to walk the row of tabs, which
        // took it from anyone filling in a form. ⌃Tab walks the row and comes
        // round to the first again, ⌃⇧Tab the other way — the keys every
        // other browser uses for that.
        //
        // ⌃Tab brings up the switcher instead, most recently used first —
        // whenever there is nothing over the page it would have to cover;
        // otherwise it walks the row as before.
        //
        // While an address is being typed, the list under the field is what
        // there is to move through, and Return takes whatever the walk landed on.
        //
        // The switcher's key can be another (Settings › Shortcuts, as in
        // Arc); ⌃Tab is then whatever command has it, or the page's.
        if let backwards = recent {
            if canSwitchTabs(event) {
                // A key held down doesn't race through them.
                if !event.isARepeat {
                    browser.switchTabs(backwards: backwards)
                }
                return true
            }
            browser.step(backwards ? -1 : 1)
            return true
        }
        if event.keyCode == 48, !flags.contains(.command), !flags.contains(.option), !flags.contains(.control) {
            if browser.editingTab != nil {
                return true
            }
            // A site chip or its inline editor holds focus: let SwiftUI/AppKit
            // move focus within it rather than walking the suggestions list.
            if browser.tilesHaveFocus {
                return false
            }
            // "red" then Tab: Reddit, in the field (SiteSearch.swift).
            if browser.fieldShowing, !flags.contains(.shift), browser.lockSiteOffer() {
                return true
            }
            // Tab/⇧Tab walk recent places and continue seamlessly into the
            // site chips at the bottom (and wrap from the empty field on ⇧Tab).
            if browser.fieldShowing, HomeTiles.showing(browser), HomeTiles.count(browser) > 0 {
                let shift = flags.contains(.shift)
                if !shift, browser.offers.isEmpty || browser.picked == browser.offers.count - 1 {
                    return false
                }
                if shift, browser.picked == nil || browser.blankTabPickedByDefault {
                    return false
                }
            }
            if browser.fieldShowing, !browser.offers.isEmpty {
                browser.walk(flags.contains(.shift) ? -1 : 1)
                return true
            }
            return false
        }

        // Shift-Return in the address field, with an engine chosen for it in
        // Settings › Browsing: the words go there instead of to the default
        // engine. With none chosen it isn't taken, and Return has it as
        // before. Only this window's own address field, as ⌘Return below.
        if event.keyCode == 36 || event.keyCode == 76,
           flags.intersection([.command, .shift, .option, .control]) == .shift,
           browser.prefs.shiftEngine != nil,
           browser.fieldShowing,
           browser.editingTab == nil,
           let window,
           event.window === window,
           ContentView.inAddressField(window) {
            return browser.submitToShiftEngine()
        }

        // ⌃1–⌃9 pick a tab while ⌘1–⌘9 switch spaces (Settings › Spaces &
        // Pins), as in Arc: by the key, as ⌘1–⌘9 below, and before any
        // command a ⌃ digit was given while it was free.
        if KeyCombo.spacesOnCommand,
           flags.intersection([.command, .shift, .option, .control]) == .control,
           let number = ContentView.digits[event.keyCode],
           number != 0 {
            browser.select(index: number == 9 ? browser.tabShortcutTargets.count - 1 : number - 1)
            return true
        }

        // Space keys have no menu; other commands arrive here when rebound.
        // A key taken off a command goes back to the page.
        if ShortcutStore.shared.anyChanged || browser.prefs.usesSpaces, let combo = KeyCombo(event: event) {
            if let command = ShortcutStore.shared.customCommand(on: combo) {
                if command.section == .spaces, !browser.showsSpaces {
                    return false
                }
                if command.section == .profiles, !Profiles.shared.several {
                    return false
                }
                if Command.split.contains(command.id), !browser.prefs.splitView {
                    return false
                }
                if Command.ai.contains(command.id), !browser.prefs.ai {
                    return false
                }
                if Command.dusk.contains(command.id), !browser.prefs.darkensPages {
                    return false
                }
                if Command.archive.contains(command.id), browser.prefs.tabLife == .never {
                    return false
                }
                if Command.capture.contains(command.id), !browser.prefs.capturesPages {
                    return false
                }
                if Command.styles.contains(command.id), !browser.prefs.sitesStyles {
                    return false
                }
                if command.id == Command.floatingSidebar, !browser.canToggleFloatingSidebar {
                    return false
                }
                // An arrow the text system uses moves the caret, whichever
                // command wears it — Back on ⌘←, or anything else on ⌘↑ or
                // ⌥→. Handed straight to the focused editor or page here so
                // the menu bar never sees it (#1734); only fall back to
                // silencing menu items for other responders. A letter shortcut
                // is not one of these and still runs.
                if combo.movesCaret, caretIn(event) {
                    if ContentView.deliverCaretKey(event) {
                        return true
                    }
                    let stolen = ContentView.silenceCaretEquivalents()
                    if !stolen.isEmpty {
                        DispatchQueue.main.async { [stolen] in ContentView.restoreCaretEquivalents(stolen) }
                    }
                    return false
                }
                if event.isARepeat,
                   command.id == Command.downloadsPanel || command.id == Command.floatingSidebar {
                    return true
                }
                if event.isARepeat, command.id == SiteDataReload.command {
                    return true
                }
                if event.isARepeat,
                   command.id == "tabs.backHistory" || command.id == "tabs.forwardHistory" {
                    return true
                }
                command.run(browser)
                return true
            }
            if ShortcutStore.shared.isFreed(combo) {
                return false
            }
        }

        // A shortcut an extension registered — ⌥⇧D, ⌃⇧Y — before ours, since
        // none of ours use those. Never one of ours, nor one of the Mac's:
        // those an extension doesn't get (see ShortcutStore.adopt).
        if #available(macOS 15.4, *),
           !flags.intersection([.command, .option, .control]).isEmpty,
           KeyCombo(event: event).map({ !ShortcutStore.shared.keepsFromExtensions($0) }) ?? true,
           Extensions.front.take(event) {
            return true
        }

        guard flags.contains(.command) else {
            return false
        }
        let shifted = flags.contains(.shift)

        if flags.contains(.option),
           !shifted,
           !flags.contains(.control),
           event.shortcutKey == "r" {
            if pageFirst(event, key: "r", shifted: false) {
                return false
            }
            browser.reload(fromOrigin: true)
            return true
        }

        // ⌥⇧⌘D, dark pages paused (see Dusk.swift), here rather than left to
        // the View menu: its line only exists while dark pages are on, and a
        // menu line that appears after launch doesn't take its key.
        if flags.contains(.option),
           shifted,
           !flags.contains(.control),
           browser.prefs.darkensPages,
           event.characters(byApplyingModifiers: [])?.lowercased() == "d" {
            browser.pauseDusk()
            return true
        }

        // Other shortcuts with ⌥ or ⌃ on top are somebody else's.
        guard !flags.contains(.option), !flags.contains(.control) else {
            return false
        }

        // ⌘Return in the address field: what is typed there in a new tab,
        // the one you are on left as it was, as in Safari; ⇧⌘Return goes to
        // it. Here rather than in the field's delegate, which ⌘Return doesn't
        // reliably reach. Only this window's own address field: ⌘Return in a
        // page, the peek, or another box (Settings, History's search) is
        // theirs as before.
        if event.keyCode == 36 || event.keyCode == 76,
           browser.fieldShowing,
           browser.editingTab == nil,
           let window,
           event.window === window,
           ContentView.inAddressField(window) {
            browser.submit(aside: true, front: shifted)
            return true
        }
        // The same in a tab's own address, typed into in the column or across
        // the top (#2142): not while renaming it.
        if event.keyCode == 36 || event.keyCode == 76,
           browser.editingTab != nil,
           !browser.renamingTab,
           let window,
           event.window === window,
           ContentView.inTabAddressField(window) {
            browser.commitTabEdit(aside: true, front: shifted)
            return true
        }

        // ⌘1 through ⌘9, and ⌘0, by the key rather than the character it
        // types. On AZERTY and many other layouts the top row types &, é, "…
        // unless shift is held, so matching the character left these
        // shortcuts dead there; the shortcut belongs to the key, as it does
        // in every other browser. The ninth is the last tab or folded group;
        // a folded group counts once, under its heading.
        //
        // The page has them first, as in Safari and Chrome: a drawing app
        // zooms to 100% on ⌘1 and fits the artwork on ⌘0 (Photoshop and
        // Adobe Express on the web), and given them after Search they did
        // nothing. A page that leaves the key unused hands it back, and the
        // tab or the zoom changes as before (pageFirst).
        if !shifted, let number = ContentView.digits[event.keyCode] {
            if pageFirst(event, key: String(number), shifted: false) {
                return false
            }
            if number == 0 {
                browser.resetZoom()
            } else if KeyCombo.spacesOnCommand {
                // The spaces' (above), unless one was taken off: the page's then.
                return false
            } else {
                browser.select(index: number == 9 ? browser.tabShortcutTargets.count - 1 : number - 1)
            }
            return true
        }

        // Keep the clearing controls reachable from a focused page editor.
        if shifted, event.keyCode == 51 {
            browser.clearBrowsingData()
            return true
        }

        // The page's turn first, for the keys it may want (Refs #147).
        if pageFirst(event, key: key, shifted: shifted) {
            return false
        }

        switch key {
        case "t" where !shifted:
            // Held down, the field stays as the press left it: its repeats
            // would put it away and raise it again, over and over.
            if !event.isARepeat {
                browser.launch()
            }
        case "t" where shifted:
            browser.reopen()
        case "c" where shifted:
            browser.copyAddress()
        case "d" where !shifted:
            browser.duplicate()
        // Dark pages, the site you're on (see Dusk.swift). Off, the key is
        // the page's.
        case "d" where shifted:
            guard browser.prefs.darkensPages else {
                return false
            }
            browser.toggleDusk()
        case "n" where shifted:
            browser.newShyTab()
        // Shown, or brought forward if open: never a second one, and never
        // closed by the key that opened it — ⌘W does that, as for any tab.
        case "y" where !shifted:
            browser.recalling = true
        case "j" where shifted:
            browser.showDownloads()
        case "v" where !shifted:
            // Edit's Paste asks AppKit for an action target. The event's
            // window already knows which field editor has the keyboard.
            guard let editor = event.window?.firstResponder as? NSTextView,
                  editor.isFieldEditor,
                  editor.isEditable else {
                return false
            }
            return editor.tryToPerform(#selector(NSText.paste(_:)), with: nil)
        case "v" where shifted && flags.contains(.option):
            // ⌥⇧⌘V, Paste and Match Style as in Safari: never Paste and Go.
            Browser.pasteMatchingStyle()
        case "v" where shifted:
            // In a text field this key is paste without formatting — a Google
            // Doc, a form, the address field. It only means Paste and Go when
            // nothing is being typed. Passing the key on is not enough: WebKit
            // has no use for ⌘⇧V, hands it back, and the menu's Paste and Go
            // takes it. So the plain paste is done here, as Chrome does.
            // A web view has an input context only while the caret is in
            // something editable, in any frame — including frames the page's
            // own script can't look into, like the one a Google Doc types in.
            if browser.active?.typing == true || browser.active?.built?.inputContext != nil
                || browser.editing || event.window?.firstResponder is NSTextView {
                _ = event.window?.firstResponder?.tryToPerform(#selector(NSTextView.pasteAsPlainText(_:)), with: nil)
            } else {
                browser.pasteAndGo()
            }
        case "p" where !shifted:
            browser.printPage()
        case "f" where !shifted:
            browser.openFind()
        case "g":
            browser.look(forward: !shifted)
        case "m" where shifted:
            browser.pauseMedia()
        case "p" where shifted:
            browser.toggleFloat()
        case "k" where !shifted:
            // Held down, ⌘K walks the list a step at a time; letting go of ⌘
            // takes wherever it stopped. Pressed afresh, it puts it away.
            browser.searchTabsKey()
        case "s" where shifted:
            browser.toggleSidebar()
        case "s" where !shifted:
            // The column or the strip, folded away (see Fold.swift).
            browser.toggleFold()
        case "b" where shifted:
            browser.bookmarkCurrent()
        case "," where !shifted:
            browser.tuning = true
        case "h" where shifted:
            browser.toggleHiding()
        case "u" where shifted:
            browser.reviewing.toggle()
        case "z" where !shifted:
            // While pointing, the last thing hidden comes back.
            if browser.veiling {
                browser.undoHiding()
                return true
            }
            // With Settings › Tabs › ⌘Z reopens a closed tab on, the tab
            // just closed, as ⇧⌘T would bring it back, while closing it is
            // still the last thing done (Browser.lastClose): anything typed
            // or clicked since, and ⌘Z is the page's as before. A caret in a
            // text box the tab landed on doesn't keep it: nothing has been
            // typed there to undo. Only once the page has left the key
            // unused (pageFirst): a document or a drawing keeps its own
            // undo. Not in a panel or another window.
            // The same for a move of tabs into a folder or a group, or out
            // of one, and for a split made from two tabs (Browser.lastMove):
            // all of them back in one step.
            guard browser.prefs.undoReopensTab, let window, event.window === window else {
                return false
            }
            if browser.canUndoMove {
                browser.undoMove()
            } else if browser.canUndoClose {
                browser.undoClose()
            } else {
                return false
            }
        // ⌘+ arrives as "=" or "+" depending on the keyboard; both mean bigger.
        case "=", "+":
            browser.zoom(by: 1.1)
        case "-":
            browser.zoom(by: 1 / 1.1)
        case "0":
            browser.resetZoom()
        case "w" where !shifted:
            browser.closeFront()
        case "w" where shifted:
            browser.closeWindow()
        case "l" where !shifted:
            // Held down, the field stays up: its repeats would put it away
            // and raise it again, over and over.
            if !event.isARepeat {
                browser.edit()
            }
        case "r" where !shifted:
            browser.reload()
        case "r" where shifted:
            browser.toggleReader()
        case "[":
            shifted ? browser.step(-1) : browser.back()
        case "]":
            shifted ? browser.step(1) : browser.forward()
        default:
            // Moving or selecting text belongs to the editor, not the page's
            // history — in web forms and in the browser's own fields alike.
            guard !shifted, !caretIn(event) else {
                return false
            }
            // ⌘← and ⌘→, for hands that never learned the brackets.
            if event.keyCode == 123 {
                browser.back()
                return true
            }
            if event.keyCode == 124 {
                browser.forward()
                return true
            }
            return false
        }
        return true
    }
}

/// A page's own fullscreen state changes without changing the Browser's tab
/// identity. Listen to both visible pages so the surrounding chrome follows.
private struct TabImmersionWatch: View {
    let tab: Tab
    let changed: () -> Void

    var body: some View {
        // Once the flag has changed (Tab.immersion), never before: what the
        // window works out from it at once must read the new value.
        Color.clear.frame(width: 0, height: 0)
            .onReceive(tab.immersion) { _ in changed() }
    }
}

/// The update command, as the updater stands: Check for Updates…, Install
/// Update when installing on its own is off, Download Update… when it
/// couldn't install itself, Restart to Update once a newer build is in place.
/// Its own view, so only the updater's changes redraw it (see SearchApp.body).
private struct UpdateMenuItem: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        switch updater.stage {
        case .none:
            Button(updater.checking ? "Checking for Updates…" : "Check for Updates…") { updater.checkByHand() }
                .disabled(updater.checking)
        case .waiting:
            Button("Install Update") { updater.install() }
        case .fetching:
            Button("Downloading Update…") {}
                .disabled(true)
        case .ready:
            Button("Restart to Update") { updater.relaunch() }
        case .offered:
            Button(updater.fetchingDisk ? "Downloading Update…" : "Download Update…") { updater.openDisk() }
                .disabled(updater.fetchingDisk)
        }
    }
}

/// SwiftUI's window, around whichever browser it holds now (see SceneSlot):
/// the slot's own AppKit view, whose browsers' views a trade moves in and
/// out (Browsers.rehost). No smaller than a browser can be laid out in.
struct SceneRoot: View {
    let slot: SceneSlot

    var body: some View {
        Slot(slot: slot)
            .ignoresSafeArea()
            .frame(minWidth: 640, minHeight: 420)
            .onAppear { Browsers.restoreOnce() }
    }

    /// A view of its own around the one slot: SwiftUI making its window
    /// again tears the old one's views down, and the slot itself, handed
    /// over, could be taken out of the new window by then.
    struct Slot: NSViewRepresentable {
        let slot: NSView

        func makeNSView(context: Context) -> NSView {
            // At the slot's own size, never zero: the browser's live view
            // inside would lay itself out at nothing before SwiftUI sizes it.
            let view = NSView(frame: NSRect(origin: .zero, size: slot.frame.size))
            slot.frame = view.bounds
            slot.autoresizingMask = [.width, .height]
            view.addSubview(slot)
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}

        /// The room the window offers, taken as it is. Asked nothing,
        /// SwiftUI measured the slot by its fitting size: AppKit filled a
        /// layout engine with every view of the browser inside, at each
        /// step of a resize, and the window lagged as it zoomed or grew
        /// into full screen (#2255).
        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
            guard let width = proposal.width,
                  let height = proposal.height,
                  width.isFinite,
                  height.isFinite else {
                return nil
            }
            return CGSize(width: width, height: height)
        }
    }
}

/// A file being brought in, in the background (#380): its name, how far it
/// has got, and Cancel — in the corner, in the quiet grey of everything
/// else that floats over the page.
private struct ImportProgress: View {
    @ObservedObject var browser: Browser
    let job: Browser.FileImportJob

    private var fraction: CGFloat? {
        guard let total = job.total, total > 0 else {
            return nil
        }
        return min(1, CGFloat(job.completed) / CGFloat(total))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(job.filename)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(job.message)
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
            bar
            footer
        }
        .padding(14)
        .frame(width: 250, alignment: .leading)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 5)
        .padding(20)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Importing \(job.filename), \(job.message)")
    }

    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline)
                if let fraction {
                    Capsule().fill(Palette.ink.opacity(0.7)).frame(width: geo.size.width * fraction)
                }
            }
        }
        .frame(height: 3)
    }

    private var footer: some View {
        HStack {
            if let total = job.total, total > 0 {
                Text("\(job.completed.formatted()) of \(total.formatted())")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            Button { browser.cancelFileImport() } label: {
                Text(job.cancelling ? "Cancelling…" : "Cancel")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Palette.ink.opacity(0.07), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(job.cancelling)
        }
    }
}

/// Out of focus, smaller and clear, or none of those: the Saved line's way
/// in and out.
private struct Focus: ViewModifier {
    let blur: CGFloat
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).scaleEffect(scale).opacity(opacity)
    }
}

/// The History menu's last few places, drawn again when they change
/// (Browser.recentMenu) and not with every change to the window.
private struct RecentlyVisited: View {
    let browser: Browser
    @ObservedObject var menu: RecentMenu

    var body: some View {
        ForEach(browser.recentlyVisited) { trace in
            Button {
                browser.open(trace.url, foreground: true)
            } label: {
                MenuLine(title: trace.title.isEmpty ? Address.withoutWWW(trace.address) : trace.title, url: trace.url)
            }
        }
    }
}

/// See Browser.recentMenu.
final class RecentMenu: ObservableObject {}
