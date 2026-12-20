import AppKit
import SwiftUI
import WebKit

// Your own keys for the menu commands (Settings › Shortcuts). Only what you
// change is kept, on top of the keys the menus already have, so a browser
// nobody has customised behaves exactly as it always did — and a default
// that changes later still reaches everyone who never touched it.

/// A key and the modifiers held with it.
struct KeyCombo: Codable, Hashable {
    /// A lowercased character, or the name of a key that has none:
    /// left, right, up, down, return, delete, space, f1…f12.
    var key: String
    var command = false
    var shift = false
    var option = false
    var control = false

    init(_ key: String, command: Bool = true, shift: Bool = false, option: Bool = false, control: Bool = false) {
        // ⌘+ is ⇧⌘= on some keyboards and a key of its own on others; both
        // mean the same thing, so both are kept as "+" with nothing about ⇧.
        let plus = key == "=" || key == "+"
        self.key = plus ? "+" : key.lowercased()
        self.shift = plus ? false : shift
        self.command = command
        self.option = option
        self.control = control
    }

    /// The key an event pressed, read the way the keyboard's own layout
    /// names it with nothing held — so ⇧⌘] is "]" with shift, not "}" —
    /// and the top row by where it sits, as ⌘1–⌘9 are.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let named = KeyCombo.names[event.keyCode] ?? ContentView.digits[event.keyCode].map(String.init)
        let key = named ?? event.shortcutKey
        guard !key.isEmpty else {
            return nil
        }
        self.init(
            key,
            command: flags.contains(.command),
            shift: flags.contains(.shift),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }

    private static let names: [UInt16: String] = [
        123: "left",
        124: "right",
        125: "down",
        126: "up",
        36: "return",
        76: "return",
        51: "delete",
        117: "delete",
        49: "space",
        48: "tab",
        53: "escape",
        122: "f1",
        120: "f2",
        99: "f3",
        118: "f4",
        96: "f5",
        97: "f6",
        98: "f7",
        100: "f8",
        101: "f9",
        109: "f10",
        103: "f11",
        111: "f12",
    ]

    private static let symbols: [String: String] = [
        "left": "←",
        "right": "→",
        "up": "↑",
        "down": "↓",
        "return": "↩",
        "delete": "⌫",
        "space": "Space",
        "tab": "⇥",
        "escape": "⎋",
    ]

    /// As a menu shows it: ⌃⌥⇧⌘ then the key.
    var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (KeyCombo.symbols[key] ?? key.uppercased())
    }

    /// `combo` pressed against the switcher's `key`: nil when it isn't that
    /// key, true when it is with ⇧ added (back through the switcher).
    static func recentSwitch(_ combo: KeyCombo, key: KeyCombo?) -> Bool? {
        guard let key else {
            return nil
        }
        if combo == key {
            return false
        }
        var unshifted = combo
        unshifted.shift = false
        return combo.shift && !key.shift && unshifted == key ? true : nil
    }

    private var isFunctionKey: Bool {
        key.count > 1 && key.hasPrefix("f") && Int(key.dropFirst()) != nil
    }

    /// A key alone, or with only ⇧, is typing — never a shortcut.
    var isUsable: Bool {
        command || option || control || isFunctionKey
    }

    /// A key the text system uses to move or select, so a command bound to
    /// it stands aside while the caret is in a field. ⌘ and an arrow is the
    /// line or the document; ⌥ and an arrow is a word or a paragraph; ⇧
    /// selects. A letter shortcut is not one of these: ⌘T and ⌘W stay the
    /// browser's while you type.
    var movesCaret: Bool {
        let arrow = key == "left" || key == "right" || key == "up" || key == "down"
        guard arrow, !control else {
            return false
        }
        return (command && !option) || (option && !command)
    }

    var swiftUI: KeyboardShortcut? {
        let equivalent: KeyEquivalent
        switch key {
        case "left":
            equivalent = .leftArrow
        case "right":
            equivalent = .rightArrow
        case "up":
            equivalent = .upArrow
        case "down":
            equivalent = .downArrow
        case "return":
            equivalent = .return
        case "delete":
            equivalent = .delete
        case "space":
            equivalent = .space
        default:
            if isFunctionKey, let n = Int(key.dropFirst()), let scalar = UnicodeScalar(NSF1FunctionKey + n - 1) {
                equivalent = KeyEquivalent(Character(scalar))
            } else if key.count == 1, let character = key.first {
                equivalent = KeyEquivalent(character)
            } else {
                return nil
            }
        }
        var modifiers: EventModifiers = []
        if command {
            modifiers.insert(.command)
        }
        if shift {
            modifiers.insert(.shift)
        }
        if option {
            modifiers.insert(.option)
        }
        if control {
            modifiers.insert(.control)
        }
        return KeyboardShortcut(equivalent, modifiers: modifiers)
    }

    /// macOS's own, the ones every text field relies on, and the ones Search
    /// keeps for itself: ⌘1–⌘9 for tabs, Tab alone, with ⇧ or with ⌘, and
    /// Escape with anything. Not ours to give, and so never taken from the
    /// Mac. Tab with ⌃ or ⌥ is a key like another: ⌃Tab is the recent-tabs
    /// switcher's until it is given to something else, as in Arc.
    /// ⌘Space is yours to give to one of Search's commands once Spotlight
    /// lets go of it (#1956): while Spotlight has it, macOS takes it first
    /// and Search never sees it. Never an extension's (isBrowserOnly).
    static func isReserved(_ combo: KeyCombo) -> Bool {
        let system: Set<KeyCombo> = [
            KeyCombo("q"),
            KeyCombo("q", option: true),
            KeyCombo("q", control: true),
            KeyCombo("q", shift: true),
            KeyCombo("q", shift: true, option: true),
            KeyCombo("h"),
            KeyCombo("h", option: true),
            KeyCombo("m"),
            KeyCombo("m", option: true),
            KeyCombo("c"),
            KeyCombo("v"),
            KeyCombo("x"),
            KeyCombo("a"),
            KeyCombo("z"),
            KeyCombo("z", shift: true),
            KeyCombo("`"),
            KeyCombo("`", shift: true),
            KeyCombo("f", control: true),
            KeyCombo("space", command: false, control: true),
            KeyCombo("space", option: true),
            KeyCombo("space", command: false, option: true, control: true),
        ]
        if system.contains(combo) || combo.key == "escape" {
            return true
        }
        if combo.key == "tab", combo.command || !(combo.control || combo.option) {
            return true
        }
        return combo.isTabNumber
    }

    /// ⌘1–⌘9 switch spaces and ⌃1–⌃9 pick tabs, the two swapped as in Arc
    /// (Settings › Spaces & Pins). Only while spaces are on: without them
    /// ⌘1–⌘9 are the tabs', as always. Read from the settings each time, so
    /// the switch, the bench and `defaults write` all count at once.
    static var spacesOnCommand: Bool {
        Store.settings.bool(forKey: "spaces") && Store.settings.bool(forKey: Preferences.spacesOnCommandKey)
    }

    /// What is held with the top row to pick a tab: ⌘, or ⌃ with spaces on ⌘.
    static var tabNumberModifier: NSEvent.ModifierFlags {
        spacesOnCommand ? .control : .command
    }

    /// Whether the tabs' numbers should show while their modifier is held.
    static func holdsTabNumbers(_ flags: NSEvent.ModifierFlags) -> Bool {
        holdsNumbers(tabNumberModifier, in: flags)
    }

    /// What is held with the top row to go to a space: ⌃, or ⌘ with spaces on ⌘.
    static var spaceNumberModifier: NSEvent.ModifierFlags {
        spacesOnCommand ? .command : .control
    }

    /// Whether the spaces' numbers should show while their modifier is held (idea 1451).
    static func holdsSpaceNumbers(_ flags: NSEvent.ModifierFlags) -> Bool {
        holdsNumbers(spaceNumberModifier, in: flags)
    }

    private static func holdsNumbers(_ modifier: NSEvent.ModifierFlags, in flags: NSEvent.ModifierFlags) -> Bool {
        // Clear the hints before macOS takes the screenshot key, including ⌃ for copying to the clipboard.
        flags.contains(modifier) && !flags.contains([.command, .shift])
    }

    /// The tab numbers as menus write them: "⌘1–⌘9", or "⌃1–⌃9".
    static var tabNumbers: String {
        spacesOnCommand ? "⌃1–⌃9" : "⌘1–⌘9"
    }

    /// The key that picks the Nth tab: ⌘N, or ⌃N with spaces on ⌘.
    static func tabNumber(_ number: Int) -> KeyCombo {
        KeyCombo(String(number), command: !spacesOnCommand, control: spacesOnCommand)
    }

    /// One of the keys that pick a tab by its place, kept for that.
    var isTabNumber: Bool {
        guard key.count == 1, ("1"..."9").contains(key), !option, !shift else {
            return false
        }
        return self == KeyCombo.tabNumber(Int(key)!)
    }

    /// Keys an extension never has, wherever Search's own commands are:
    /// closing, and opening a tab or a window, as Chrome keeps them, and
    /// Spotlight's ⌘Space. Yours to move among Search's commands, not to
    /// give to an extension.
    static func isBrowserOnly(_ combo: KeyCombo) -> Bool {
        [
            KeyCombo("w"),
            KeyCombo("w", shift: true),
            KeyCombo("w", option: true),
            KeyCombo("t"),
            KeyCombo("t", shift: true),
            KeyCombo("n"),
            KeyCombo("n", shift: true),
            KeyCombo("space"),
        ].contains(combo)
    }
}

/// A menu command, and the key it has unless you give it another.
struct Command: Identifiable {
    enum Section: String, CaseIterable {
        case app = "Search", file = "File", edit = "Edit", view = "View", tabs = "Tabs", spaces = "Spaces",
             profiles = "Profiles",
             bookmarks = "Bookmarks", history = "History"
    }

    /// Settings › Shortcuts' search: by name, by key as the menus write it
    /// ("tab" and "⌘T" both find New Tab), or by the menu it sits in, so
    /// "bookmark" finds Add This Page too (#2134).
    func found(by hunt: String, key: KeyCombo?) -> Bool {
        let words = hunt.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else {
            return true
        }
        let display = key?.display ?? ""
        return title.localizedCaseInsensitiveContains(words)
            || section.rawValue.localizedCaseInsensitiveContains(words)
            || display.localizedCaseInsensitiveContains(words.replacingOccurrences(of: " ", with: ""))
    }

    let id: String
    let title: String
    let section: Section
    /// The key as the menus first had it, before ⌘1–⌘9 went to the spaces.
    let baseKey: KeyCombo?
    let run: @MainActor (Browser) -> Void

    init(
        _ id: String,
        _ title: String,
        _ section: Section,
        _ key: KeyCombo?,
        _ run: @escaping @MainActor (Browser) -> Void
    ) {
        self.id = id
        self.title = title
        self.section = section
        self.baseKey = key
        self.run = run
    }

    /// Its key unless you give it another: a space's ⌃N is ⌘N while
    /// ⌘1–⌘9 switch spaces (KeyCombo.spacesOnCommand).
    var defaultKey: KeyCombo? {
        guard section == .spaces, KeyCombo.spacesOnCommand, var key = baseKey, key.control else {
            return baseKey
        }
        key.control = false
        key.command = true
        return key
    }

    static func named(_ id: String) -> Command? {
        byID[id]
    }
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// The same commands, keys and order as the menus (see App.swift).
    static let all: [Command] = [
        Command("app.settings", "Settings…", .app, KeyCombo(",")) { $0.tuning = true },
        Command("app.welcome", "Welcome…", .app, nil) { $0.welcoming = true },
        Command("app.passwords", "Passwords…", .app, KeyCombo("l", option: true)) { $0.managing = true },

        Command("file.newWindow", "New Window", .file, KeyCombo("n")) { _ in Browsers.newWindow() },
        Command("file.newTab", "New Tab", .file, KeyCombo("t")) { $0.launch() },
        Command("file.newPrivateTab", "New Private Tab", .file, KeyCombo("n", shift: true)) { $0.newShyTab() },
        Command("file.reopen", "Reopen Closed Tab", .file, KeyCombo("t", shift: true)) { $0.reopen() },
        Command("file.openAddress", "Open Address…", .file, KeyCombo("l")) { $0.edit() },
        Command("file.openFile", "Open File…", .file, KeyCombo("o")) { $0.openFile() },
        Command("file.closeTab", "Close Tab", .file, KeyCombo("w")) { $0.closeFront() },
        Command("file.closeWindow", "Close Window", .file, KeyCombo("w", shift: true)) { $0.closeWindow() },
        Command("file.import", "Bring Things Over…", .file, nil) { $0.bringingIn = "" },
        Command("file.exportSpaces", "Export Spaces…", .file, nil) { $0.exportSpaces() },
        Command("file.exportBookmarks", "Export Bookmarks…", .file, nil) { $0.exportBookmarks() },
        Command("file.exportHistory", "Export History…", .file, nil) { $0.exportHistory() },
        Command("file.share", "Share…", .file, nil) { $0.share() },
        Command("file.savePage", "Save Page As…", .file, nil) { $0.savePage() },
        Command("file.exportPDF", "Export as PDF…", .file, nil) { $0.exportPDF() },
        Command("file.print", "Print…", .file, KeyCombo("p")) { $0.printPage() },
        // A coding agent connected (AgentControl): Stop from the keyboard.
        Command("file.stopAgent", "Stop Agent", .file, KeyCombo(".", option: true, control: true)) { _ in
            AgentControl.shared.stopSession()
        },

        Command("edit.pasteMatchStyle", "Paste and Match Style", .edit, KeyCombo("v", shift: true, option: true)) { _ in
            Browser.pasteMatchingStyle()
        },
        Command("edit.find", "Find on Page…", .edit, KeyCombo("f")) { $0.openFind() },
        Command("edit.findNext", "Find Next", .edit, KeyCombo("g")) { $0.look(forward: true) },
        Command("edit.findPrevious", "Find Previous", .edit, KeyCombo("g", shift: true)) { $0.look(forward: false) },
        Command("edit.copyCleanLink", "Copy Clean Link", .edit, KeyCombo("c", shift: true, option: true)) {
            $0.copyCleanLink()
        },

        Command("view.sidebar", "Show Tabs in Sidebar", .view, KeyCombo("s", shift: true)) { $0.toggleSidebar() },
        Command("view.fold", "Hide Sidebar or Tab Bar", .view, KeyCombo("s")) { $0.toggleFold() },
        // As Arc's View › Show Toolbar: the address row above the page, on or off.
        Command("view.toolbar", "Show Toolbar", .view, nil) { $0.prefs.toggleToolbar() },
        Command(Command.floatingSidebar, "Toggle Floating Sidebar", .view, nil) { $0.toggleFloatingSidebar() },
        // Every tab group of the space at once, as Arc's folders (⌥⌘[ and ⌥⌘],
        // beside ⌘[ and ⌘], which go back and forward).
        Command("view.foldGroups", "Fold All Groups", .view, KeyCombo("[", option: true)) { $0.foldAllGroups(true) },
        Command("view.unfoldGroups", "Unfold All Groups", .view, KeyCombo("]", option: true)) {
            $0.foldAllGroups(false)
        },
        Command("view.reload", "Reload Page", .view, KeyCombo("r")) { $0.reload() },
        Command("view.reloadOrigin", "Reload Page From Origin", .view, KeyCombo("r", option: true)) {
            $0.reload(fromOrigin: true)
        },
        Command(SiteDataReload.command, SiteDataReload.title, .view, nil) { $0.clearSiteAndReload() },
        Command("view.reader", "Reading Mode", .view, KeyCombo("r", shift: true)) { $0.toggleReader() },
        Command("view.float", "Float Video", .view, KeyCombo("p", shift: true)) { $0.toggleFloat() },
        // Native always-on-top window level (#1974). No default key so nothing
        // collides with existing shortcuts (⇧⌘T is Reopen Closed Tab); bindable
        // in Settings › Shortcuts.
        Command("view.alwaysOnTop", "Keep Window on Top", .view, nil) { $0.toggleAlwaysOnTop() },
        Command("view.sitePanel", "Show Side Panel", .view, nil) { $0.toggleSitePanel() },
        Command("view.dusk", "Darken This Site", .view, KeyCombo("d", shift: true)) { $0.toggleDusk() },
        Command("view.duskPause", "Pause Darkening", .view, KeyCombo("d", shift: true, option: true)) {
            $0.pauseDusk()
        },
        Command("view.summarize", "Summarize Page", .view, nil) { $0.summarizePage() },
        Command("view.ask", "Ask About This Page…", .view, nil) { $0.askAboutPage() },
        // No key until you give one: Arc's ⇧⌘2 is a shifted digit, which
        // the menus read as a different character on many keyboards.
        Command("view.capture", "Capture…", .view, nil) { $0.toggleSnap() },
        Command("view.hide", "Hide Elements…", .view, KeyCombo("h", shift: true)) { $0.toggleHiding() },
        Command("view.hidden", "Hidden on This Site…", .view, KeyCombo("u", shift: true)) { $0.reviewing.toggle() },
        Command("view.style", "Edit Site Style…", .view, nil) { $0.editSiteStyle() },
        Command("view.zoomIn", "Zoom In", .view, KeyCombo("+")) { $0.zoom(by: 1.1) },
        Command("view.zoomOut", "Zoom Out", .view, KeyCombo("-")) { $0.zoom(by: 1 / 1.1) },
        Command("view.actualSize", "Actual Size", .view, KeyCombo("0")) { $0.resetZoom() },
        Command("view.inspector", "Web Inspector", .view, KeyCombo("i", option: true)) { $0.toggleInspector() },
        Command("view.console", "JavaScript Console", .view, KeyCombo("j", option: true)) { $0.showConsole() },
        Command("view.inspect", "Inspect Element", .view, KeyCombo("c", option: true)) { $0.inspectElement() },
        // Not ⌃D, Cra's: in a page's text field that deletes forward.
        Command("view.developerMode", "Developer Mode", .view, KeyCombo("i", shift: true, option: true)) {
            $0.toggleDeveloperMode()
        },

        Command("tabs.back", "Back", .tabs, KeyCombo("[")) { $0.back() },
        Command("tabs.forward", "Forward", .tabs, KeyCombo("]")) { $0.forward() },
        // No key until you give one (#2369): the list a held Back or Forward
        // shows, for whoever works from the keyboard or hides those buttons.
        Command("tabs.backHistory", "Show Back History", .tabs, nil) { Rewind.show($0, back: true) },
        Command("tabs.forwardHistory", "Show Forward History", .tabs, nil) { Rewind.show($0, back: false) },
        Command("tabs.next", "Next Tab", .tabs, KeyCombo("]", shift: true)) { $0.step(1) },
        // ⌃Tab's switcher, most recently used first, on a key of your own
        // (Arc lets you move it). Held, its ⌃, ⌥ or ⌘ keeps the switcher up;
        // with ⇧ too it walks back. No menu line: the key is read before the
        // menus (see ContentView.take and ShortcutStore.recentSwitch).
        Command(Command.recentTabs, "Switch to Recent Tab", .tabs, KeyCombo("tab", command: false, control: true)) {
            $0.switchTabs(backwards: false)
        },
        Command("tabs.previous", "Previous Tab", .tabs, KeyCombo("[", shift: true)) { $0.step(-1) },
        // A jump list of the tabs you were on, one press a step: no key of
        // their own, so nothing changes for anyone who doesn't set one
        // (⌃- and ⌃= are free).
        Command("tabs.visitedBack", "Previous Visited Tab", .tabs, nil) { $0.jumpTab(back: true) },
        Command("tabs.visitedForward", "Next Visited Tab", .tabs, nil) { $0.jumpTab(back: false) },
        Command("tabs.search", "Search Tabs…", .tabs, KeyCombo("k")) { browser in
            browser.searchTabsKey()
        },
        // ⌥⌘N, Chrome's on the Mac: ⌃⌘S is the Mac's own Show Sidebar, and
        // sits beside ⌘S, which folds the tabs away.
        Command("tabs.split", "Split Current Page", .tabs, KeyCombo("n", option: true)) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.splitKey()
        },
        // No key until you give one (#2182): one more empty page beside the
        // one with the keys, up to four, and on a page alone a split as
        // ⌥⌘N makes one. Given ⌥⌘N, a split grows to four rather than
        // coming apart.
        Command("tabs.addPane", "Add Page to Split View", .tabs, nil) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.addPaneKey()
        },
        Command("tabs.focusLeftPane", "Focus Left Page", .tabs, KeyCombo("left", control: true)) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.focusPane(onLeft: true)
        },
        Command("tabs.focusRightPane", "Focus Right Page", .tabs, KeyCombo("right", control: true)) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.focusPane(onLeft: false)
        },
        Command("tabs.focusOtherPane", "Focus Other Page", .tabs, nil) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.focusOtherPane()
        },
        Command("tabs.swapSplit", "Swap Pages", .tabs, nil) { browser in
            guard browser.prefs.splitView else {
                return
            }
            browser.swapSplit()
        },
        Command("tabs.separateSplit", "Separate Split Tabs", .tabs, nil) { browser in
            guard browser.prefs.splitView, let tab = browser.active else {
                return
            }
            browser.detachSplit(tab)
        },
        // No key until you give one: either unpins a pinned tab, as ⌥⌘N
        // takes away the split it made. With the rows off every pin is a
        // square, and so is the row's.
        Command("tabs.pin", "Pin Tab", .tabs, nil) { browser in
            guard let tab = browser.active else {
                return
            }
            if tab.pin != nil {
                browser.unpin(tab)
            } else if tab.isWeb {
                browser.pin(tab)
            }
        },
        Command("tabs.pinRow", "Pin Tab as Row", .tabs, nil) { browser in
            guard let tab = browser.active else {
                return
            }
            if tab.pin != nil {
                browser.unpin(tab)
            } else if tab.isWeb {
                browser.pin(
                    tab,
                    listed: browser.prefs.showsPinRows
                )
            }
        },
        Command("tabs.rename", "Rename Tab", .tabs, nil) { browser in
            if let tab = browser.active {
                browser.beginTabRename(tab)
            }
        },
        Command("tabs.duplicate", "Duplicate Tab", .tabs, KeyCombo("d")) { $0.duplicate() },
        Command("tabs.copyAddress", "Copy Address", .tabs, KeyCombo("c", shift: true)) { $0.copyAddress() },
        Command("tabs.copyMarkdown", "Copy as Markdown Link", .tabs, nil) { $0.copyMarkdownLink() },
        Command("tabs.pasteAndGo", "Paste and Go", .tabs, KeyCombo("v", shift: true)) { $0.pasteAndGo() },
        Command("tabs.closeOthers", "Close Other Tabs", .tabs, nil) { browser in
            if let tab = browser.active {
                browser.closeOthers(but: tab)
            }
        },
        // No key until you give one: the right-click menu's, for the tab in
        // front, so a key can be given in Settings › Shortcuts.
        Command("tabs.closeBelow", "Close Tabs Below", .tabs, nil) { browser in
            if let tab = browser.active {
                browser.closeTabsBelow(tab)
            }
        },
        Command("tabs.closeAbove", "Close Tabs Above", .tabs, nil) { browser in
            if let tab = browser.active {
                browser.closeTabsAbove(tab)
            }
        },
        // No key until you give one, as Pin Tab (#1790).
        Command("tabs.sleep", "Put Tab to Sleep", .tabs, nil) { $0.sleepFront() },
        Command("tabs.mute", "Stop Sound in Tab", .tabs, KeyCombo("m", shift: true)) { $0.pauseMedia() },

        Command("bookmarks.add", "Add This Page", .bookmarks, KeyCombo("b", shift: true)) { $0.bookmarkCurrent() },
        Command("bookmarks.show", "Show Bookmarks…", .bookmarks, nil) { $0.bookmarking = true },
        Command("bookmarks.bar", "Show Bookmarks Bar", .bookmarks, nil) { browser in
            withAnimation(Motion.glide) { browser.prefs.bookmarksBar.toggle() }
        },

        Command("history.show", "Show History…", .history, KeyCombo("y")) { $0.recalling = true },
        Command("history.downloads", "Downloads…", .history, KeyCombo("j", shift: true)) { $0.showDownloads() },
        Command(Command.downloadsPanel, "Toggle Downloads Side Panel", .history, nil) { browser in
            guard !browser.isPopup else {
                return
            }
            browser.toggleDownloadsPanel()
        },
        Command("history.archive", "Archived Tabs…", .history, nil) { $0.archiving = true },
        Command("history.clearData", "Clear Browsing Data…", .history, KeyCombo("delete", shift: true)) {
            $0.clearBrowsingData()
        },
        Command("history.clear", "Clear History…", .history, nil) { $0.clearBrowsingData() },
    ] + (1...9).map { number in
        Command(
            "spaces.\(number)",
            "Space \(number)",
            .spaces,
            KeyCombo(String(number), command: false, control: true)
        ) { browser in
            browser.switchSpace(index: number - 1)
        }
    } + [
        // As the swipe goes, and stopping at the ends as it does. No key
        // until you give one in Settings › Shortcuts (idea 761).
        Command("spaces.next", "Next Space", .spaces, nil) { $0.stepSpace(1) },
        Command("spaces.previous", "Previous Space", .spaces, nil) { $0.stepSpace(-1) },
        // No key until you give one, and listed only once there are two
        // profiles (#1437). Next and Previous go round, so one key goes
        // back and forth between two profiles.
        Command("profiles.next", "Next Profile", .profiles, nil) { Profiles.step(1, from: $0) },
        Command("profiles.previous", "Previous Profile", .profiles, nil) { Profiles.step(-1, from: $0) },
    ] + (1...9).map { number in
        Command("profiles.\(number)", "Profile \(number)", .profiles, nil) { Profiles.go(index: number - 1, from: $0) }
    }
}

/// What you've changed, on top of the defaults: a new key, or none. One for
/// the app, whichever window the key is pressed in. Only Settings › Shortcuts
/// changes it: no page and no extension can.
@MainActor
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()

    private struct Override: Codable, Equatable { var key: KeyCombo? }

    @Published private var changed: [String: Override]
    /// A key is being typed into Settings; the app's own keys stand aside.
    @Published var recording = false
    /// The key each extension command came with, as its extension loaded
    /// (see `adopt`), by its id here: "ext:" + extension + ":" + command.
    private var manifest: [String: Override] = [:]

    init() {
        // Read with the same rules the Settings box keeps: a key that isn't
        // ours to give stays the Mac's, whatever the file says.
        let saved = Store.settings.data(forKey: "shortcuts")
            .flatMap { try? JSONDecoder().decode([String: Override].self, from: $0) } ?? [:]
        changed = saved.filter { id, override in
            override.key
                .map { !KeyCombo.isReserved($0) && !(id.hasPrefix("ext:") && KeyCombo.isBrowserOnly($0)) } ?? true
        }
    }

    func key(for id: String) -> KeyCombo? {
        if let override = changed[id] {
            return override.key
        }
        return defaultKey(for: id)
    }

    private func defaultKey(for id: String) -> KeyCombo? {
        guard id.hasPrefix("ext:") else {
            return Command.named(id)?.defaultKey
        }
        // What the manifest asked for, while no key of Search's is in the
        // way: checked each time, so moving or resetting one of Search's
        // commands frees or takes an extension's key at once.
        return manifest[id]?.key.flatMap { extensionKey(asking: $0, for: id) }
    }

    /// The key an extension's command gets for the one its manifest asks
    /// for. A manifest's "Ctrl" is ⌘ on a Mac, as Chrome reads it and WebKit
    /// with it: Raindrop.io's Ctrl+Shift+S asks for ⇧⌘S, Show Tabs in
    /// Sidebar here, and kept from it, its Save page had no key at all —
    /// neither ⇧⌘S nor the ⌃⇧S its manifest spells out did anything. When
    /// Search or the Mac has the ⌘ key, the command gets the same key with ⌃
    /// instead, as the manifest wrote it, if nobody has that one either.
    ///
    /// Only with ⇧ or ⌥ kept: a plain ⌃ letter (⌃A, ⌃E, ⌃K…) is how text
    /// fields move and delete on a Mac, and an extension asking for Ctrl+A
    /// must not take it from every field by accident. Nor when another
    /// extension has the ⌃ key, set in Settings or asked for in its manifest,
    /// or asks for the same ⌘ key and comes first by id: one key, one command.
    func extensionKey(asking combo: KeyCombo, for id: String? = nil) -> KeyCombo? {
        if !keepsFromExtensions(combo) {
            return combo
        }
        guard combo.command, !combo.control, combo.shift || combo.option else {
            return nil
        }
        var control = combo
        control.command = false
        control.control = true
        if keepsFromExtensions(control) {
            return nil
        }
        if let id {
            if changed
                .contains(where: { $0.key != id && $0.key.hasPrefix("ext:") && $0.value.key == control }) {
                return nil
            }
            if manifest
                .contains(where: {
                    $0.key != id && ($0.value.key == control || ($0.value.key == combo && $0.key < id))
                }) {
                return nil
            }
        }
        return control
    }

    func isChanged(_ id: String) -> Bool {
        changed[id] != nil
    }

    /// Words that name a key, with each key moved in Settings › Shortcuts
    /// said as it is now: "⌘S keeps the tabs out" once the fold is on ⌥⌘S.
    /// Whole keys only, so ⇧⌘S is never read as ⌘S; a key taken away
    /// altogether is left as written.
    func relabel(_ text: String) -> String {
        let swapped = KeyCombo.spacesOnCommand
        guard !changed.isEmpty || swapped, text.contains(where: { "⌃⌥⇧⌘".contains($0) }) else {
            return text
        }
        var moved: [String: String] = [:]
        // As written, a space is on ⌃N and a tab on ⌘N; with the two
        // swapped, each says where it is now.
        for command in Command.all where changed[command.id] != nil || (swapped && command.section == .spaces) {
            guard let was = command.baseKey?.display,
                  let now = key(for: command.id)?.display,
                  now != was else {
                continue
            }
            moved[was] = now
        }
        if swapped {
            for number in 1...9 {
                moved[KeyCombo(String(number)).display] = KeyCombo.tabNumber(number).display
            }
        }
        guard !moved.isEmpty else {
            return text
        }
        let whole = NSRange(text.startIndex..., in: text)
        var out = text
        for match in ShortcutStore.keyWords.matches(in: text, range: whole).reversed() {
            guard let range = Range(match.range, in: text), let now = moved[String(text[range])] else {
                continue
            }
            out.replaceSubrange(range, with: now)
        }
        return out
    }

    /// A key as menus write it: its modifiers, then the key (see KeyCombo.display).
    private static let keyWords = try! NSRegularExpression(pattern: "[⌃⌥⇧⌘]+(?:Space|[^\\s⌃⌥⇧⌘])")

    /// A press of the recent-tabs switcher's key, and whether it walks back:
    /// its key as set, or the same with ⇧ added. Nil for any other key.
    func recentSwitch(_ event: NSEvent) -> Bool? {
        guard event.type == .keyDown, let combo = KeyCombo(event: event) else {
            return nil
        }
        return KeyCombo.recentSwitch(combo, key: key(for: Command.recentTabs))
    }

    /// The modifiers its key is held with — ⌃ for ⌃Tab — which keep the
    /// switcher up until one is let go of.
    var recentHold: NSEvent.ModifierFlags {
        key(for: Command.recentTabs)?.flags.intersection([.command, .option, .control]) ?? .control
    }

    /// Whether the switcher's modifiers are all still down.
    func recentHeld(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection(.deviceIndependentFlagsMask).isSuperset(of: recentHold)
    }

    /// Exactly the switcher's modifiers held, ⇧ aside: the arrows and the
    /// card keys move through it then.
    func recentOnly(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .option, .control]) == recentHold
    }
    var anyChanged: Bool {
        !changed.isEmpty
    }

    /// Changed commands, and Space keys which have no menu to handle their defaults.
    func customCommand(on combo: KeyCombo) -> Command? {
        Command.all.first { (changed[$0.id] != nil || $0.section == .spaces) && key(for: $0.id) == combo }
    }

    /// A key an extension may not have: one of the Mac's, or one of
    /// Search's commands has as things stand.
    func keepsFromExtensions(_ combo: KeyCombo) -> Bool {
        KeyCombo.isReserved(combo) || KeyCombo.isBrowserOnly(combo) || Command.all.contains { key(for: $0.id) == combo }
    }

    /// A key the menus had that no command has now: the page's again —
    /// unless you gave it to an extension's command.
    func isFreed(_ combo: KeyCombo) -> Bool {
        guard Command.all.contains(where: { $0.defaultKey == combo && changed[$0.id] != nil }),
              !Command.all.contains(where: { key(for: $0.id) == combo })
        else {
            return false
        }
        if #available(macOS 15.4, *), extensionCommands().contains(where: { key(for: $0.id) == combo }) {
            return false
        }
        return true
    }

    /// The command already on `combo`, other than `id`: one of Search's,
    /// or an extension's.
    func owner(of combo: KeyCombo, except id: String) -> (id: String, title: String)? {
        if let command = Command.all.first(where: { $0.id != id && key(for: $0.id) == combo }) {
            return (command.id, command.title)
        }
        if #available(macOS 15.4, *),
           let other = extensionCommands().first(where: { $0.id != id && key(for: $0.id) == combo }) {
            return (other.id, other.command.title)
        }
        return nil
    }

    /// `combo` for `id`, taken from whichever command had it. An
    /// extension's command doesn't take a key WebKit refuses (see
    /// KeyCombo.suitsExtensions).
    func assign(_ combo: KeyCombo, to id: String) {
        if id.hasPrefix("ext:") && !combo.suitsExtensions {
            NSSound.beep()
            return
        }
        if let other = owner(of: combo, except: id) {
            set(nil, for: other.id)
        }
        set(combo, for: id)
    }

    func clear(_ id: String) {
        set(nil, for: id)
    }

    func reset(_ id: String) {
        if let key = defaultKey(for: id) {
            assign(key, to: id)
        } else {
            set(nil, for: id)
        }
    }

    func resetAll() {
        changed = [:]
        save()
        applyExtensions()
    }

    /// Only a difference from the default is kept.
    private func set(_ combo: KeyCombo?, for id: String) {
        changed[id] = combo == defaultKey(for: id) ? nil : Override(key: combo)
        save()
        applyExtensions()
    }

    /// Every extension command's key as it now stands, handed to WebKit: a
    /// change to one of Search's can free or take an extension's.
    private func applyExtensions() {
        guard #available(macOS 15.4, *) else {
            return
        }
        for command in extensionCommands() {
            applied(command.id)
        }
    }

    /// An extension command's key, handed to WebKit, which matches it.
    private func applied(_ id: String) {
        guard id.hasPrefix("ext:"),
              #available(macOS 15.4, *),
              let command = extensionCommands().first(where: { $0.id == id })?.command else {
            return
        }
        // A key WebKit refuses it throws on, and with the key kept Search
        // quit at every launch: such a key is never handed to it.
        let combo = key(for: id), given = combo?.webKitKey
        command.activationKey = given
        command.modifierFlags = given == nil ? [] : combo?.flags ?? []
    }

    private func save() {
        if changed.isEmpty {
            Store.settings.removeObject(forKey: "shortcuts")
        } else {
            Store.settings.set(try? JSONEncoder().encode(changed), forKey: "shortcuts")
        }
    }
}

// Extension commands, #189: the keys an extension's manifest asks for, set
// otherwise here as WebKit means them to be — it matches the key it is
// given, and the app keeps it. Only single keys, as a manifest has them.

@available(macOS 15.4, *)
extension ShortcutStore {
    struct ExtensionCommand {
        let id: String
        let extensionName: String
        let command: WKWebExtension.Command
    }

    /// The commands of every extension loaded, with a name to show.
    func extensionCommands() -> [ExtensionCommand] {
        let names = Dictionary(Extensions.front.installed.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return Extensions.front.contexts.sorted { $0.key < $1.key }.flatMap { ext, context in
            context.commands.map {
                ExtensionCommand(id: "ext:\(ext):\($0.id)", extensionName: names[ext] ?? ext, command: $0)
            }
        }
    }

    /// An extension just loaded: the keys it came with noted, and yours
    /// put in their place. A key its manifest asks for that is the Mac's,
    /// or that one of Search's commands has, it doesn't get — as in Chrome,
    /// an extension never has a key the browser uses. Its command gets the
    /// same key with ⌃ for ⌘ if that one is free (extensionKey), else none,
    /// for you to give it one in Settings › Keyboard & Mouse › Shortcuts.
    func adopt(_ context: WKWebExtensionContext, id ext: String) {
        for command in context.commands {
            let id = "ext:\(ext):\(command.id)"
            // What WebKit holds is the manifest's on a fresh load, or an
            // update's; once applied here, it is ours, and not taken again.
            let current = KeyCombo(activation: command.activationKey, flags: command.modifierFlags)
            if manifest[id] == nil || current != key(for: id) {
                manifest[id] = Override(key: current)
            }
            applied(id)
        }
    }
}

extension KeyCombo {
    /// Whether WebKit takes it as an extension command's key (webKitKey).
    var suitsExtensions: Bool {
        webKitKey != nil
    }

    /// The key as WebKit's WKWebExtension.Command takes it, or nil for one
    /// it refuses: WebKit asserts on anything but one letter or digit, a
    /// comma, a full stop, a space, or the function-key characters of the
    /// arrows, F1–F12, Insert, Delete (forward), Home, End, Page Up and Page
    /// Down. Handed anything else, ";" or a key's name ("left") alike, it
    /// throws, and with the key saved Search quit at every launch. Named
    /// keys are written as WebKit's characters; Return, Tab, Escape and
    /// Backspace ("delete" here) it has none for.
    var webKitKey: String? {
        let named: [String: Unicode.Scalar] = [
            "up": "\u{F700}",
            "down": "\u{F701}",
            "left": "\u{F702}",
            "right": "\u{F703}",
            "space": " ",
        ]
        if let scalar = named[key] {
            return String(Character(scalar))
        }
        if key.count > 1,
           key.hasPrefix("f"),
           let n = Int(key.dropFirst()),
           (1...12).contains(n),
           let scalar = Unicode.Scalar(0xF704 + n - 1) {
            return String(Character(scalar))
        }
        guard key.unicodeScalars.count == 1, let c = key.unicodeScalars.first else {
            return nil
        }
        if ("a"..."z").contains(c) || ("0"..."9").contains(c) || c == "," || c == "." || c == " " {
            return key
        }
        // A key WebKit itself read from a manifest comes back as its character.
        let functionKeys: [ClosedRange<UInt32>] = [0xF700...0xF703, 0xF704...0xF70F, 0xF727...0xF729, 0xF72B...0xF72D]
        return functionKeys.contains { $0.contains(c.value) } ? key : nil
    }

    /// An extension command's key, as WebKit holds it.
    init?(activation key: String?, flags: NSEvent.ModifierFlags) {
        guard let key, !key.isEmpty else {
            return nil
        }
        self.init(
            key,
            command: flags.contains(.command),
            shift: flags.contains(.shift),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }

    var flags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if command {
            flags.insert(.command)
        }
        if shift {
            flags.insert(.shift)
        }
        if option {
            flags.insert(.option)
        }
        if control {
            flags.insert(.control)
        }
        return flags
    }
}

extension View {
    /// The command's key as it stands, or none (see ShortcutStore).
    @MainActor
    func shortcut(_ id: String?) -> some View {
        keyboardShortcut(id.flatMap { ShortcutStore.shared.key(for: $0)?.swiftUI })
    }

    /// A button's tooltip with its command's key as it stands, "Downloads
    /// ⇧⌘J": read from Settings › Shortcuts and drawn again when a key there
    /// changes. Typed into the text, the keys stayed what they were when
    /// written, whatever the key had become since. No command, or one with
    /// no key, and the title alone.
    @MainActor
    func shortcutHelp(_ title: String, _ id: String?) -> some View {
        modifier(ShortcutHelp { $0.tip(title, id) })
    }

    /// The same, for a tooltip that says the key inside a sentence.
    @MainActor
    func shortcutHelp(_ text: @escaping (ShortcutStore) -> String) -> some View {
        modifier(ShortcutHelp(text: text))
    }
}

/// Watches the keys, so the tooltip follows a change at once (see
/// View.shortcutHelp).
private struct ShortcutHelp: ViewModifier {
    @ObservedObject private var keys = ShortcutStore.shared
    let text: (ShortcutStore) -> String

    func body(content: Content) -> some View {
        content.help(text(keys))
    }
}

extension ShortcutStore {
    /// "Title   ⇧⌘J", or the title alone while the command has no key.
    func tip(_ title: String, _ id: String?) -> String {
        guard let id, let key = key(for: id) else {
            return title
        }
        return "\(title)   \(key.display)"
    }

    /// The command's key as a menu shows it, or nil with none.
    func display(_ id: String) -> String? {
        key(for: id)?.display
    }
}

extension Command {
    /// The recent-tabs switcher's id (⌃Tab unless changed).
    static let recentTabs = "tabs.recent"
    static let downloadsPanel = "history.toggleDownloadsPanel"
    static let floatingSidebar = "view.floatingSidebar"

    /// Split View's commands: with it off, not listed, and their keys go on
    /// to the page.
    static let split: Set<String> = [
        "tabs.split",
        "tabs.addPane",
        "tabs.focusLeftPane",
        "tabs.focusRightPane",
        "tabs.focusOtherPane",
        "tabs.swapSplit",
        "tabs.separateSplit",
    ]
    /// The AI add-on's: with it off, not listed.
    static let ai: Set<String> = ["view.summarize", "view.ask"]
    /// Dark pages': with them off, not listed, and their keys go on to the page.
    static let dusk: Set<String> = ["view.dusk", "view.duskPause"]
    /// The archive's: with tabs never closing by themselves, not listed.
    static let archive: Set<String> = ["history.archive"]
    /// Capture…: with Capture pages off, not listed, and its key goes on to the page.
    static let capture: Set<String> = ["view.capture"]
    /// Edit Site Style…: with Your own style for a site off, not listed,
    /// and its key goes on to the page.
    static let styles: Set<String> = ["view.style"]
}
