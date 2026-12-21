import AppKit

/// A right-click on the column where there is no tab, pin or button of its
/// own to answer it — the space under the tabs, the gaps between groups,
/// the band at the top, the foot round its buttons — as Arc's sidebar
/// answers one: a new tab, a new folder, what is on the clipboard, and the
/// column's own settings. Right-clicks on a tab, a pin, a group or a
/// folder keep their own menus. With the tabs across the top, the empty
/// run after them answers with the same menu, less what only the column
/// has (#2293).
@MainActor
enum ColumnMenu {
    /// Where Paste and Go reads from: the Mac's clipboard, or on a test run
    /// a pasteboard of the bench's own (`columnmenu`).
    static var board: NSPasteboard = .general

    /// `strip`: the tabs across the top, where there are no pin folders and
    /// no column to hide.
    static func make(for browser: Browser, strip: Bool = false) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(Do.go), keyEquivalent: "")
            let does = Do(run)
            item.target = does
            // The target is weak: the item keeps it.
            item.representedObject = does
            menu.addItem(item)
            return item
        }
        add("New Tab") { [weak browser] in browser?.launch() }
        // As File › Reopen Closed Tab says it, a bulk close's count and the
        // key it has included: where there is no tab to right-click, this
        // is where a closed one is looked for (#2293).
        let reopen = add(browser.reopenTitle) { [weak browser] in browser?.reopen() }
        if let key = ShortcutStore.shared.key(for: "file.reopen"), key.key.count == 1 {
            reopen.keyEquivalent = key.key
            var mask: NSEvent.ModifierFlags = []
            if key.command { mask.insert(.command) }
            if key.shift { mask.insert(.shift) }
            if key.option { mask.insert(.option) }
            if key.control { mask.insert(.control) }
            reopen.keyEquivalentModifierMask = mask
        }
        // Pins are a regular window's: the private window keeps none.
        if !strip, browser.prefs.showsPinFolders, browser.regularWindow, !browser.hidesPins {
            add("New Folder") { [weak browser] in _ = browser?.newPinFolder() }
            add("New Live Folder…") { [weak browser] in
                guard let browser else { return }
                LiveFolders.ask(for: browser, in: nil)
            }
        }
        if let url = pasted(for: browser) {
            menu.addItem(.separator())
            add("Paste and Go") { [weak browser] in browser?.open(url, foreground: true) }
        }
        menu.addItem(.separator())
        // As View says it: a hidden column, out over the page because the
        // pointer brought it, is right-clicked only then, and ⌘S keeps it.
        if !strip { add(browser.foldTitle) { [weak browser] in browser?.toggleFold() } }
        // Pins are a regular window's; this window's alone (Pinless.swift).
        if browser.regularWindow, browser.offersPinless { add(browser.pinlessTitle) { [weak browser] in browser?.togglePinless() } }
        // The space this column shows, into a bookmarks folder of its name
        // (SpaceFolders.swift), as its menu offers.
        if browser.prefs.usesSpaces, browser.regularWindow {
            let here = browser.space
            add("Convert “\(here.name)” to Folder…") { [weak browser] in browser?.askFolderFromSpace(here.id) }
        }
        add(strip ? "Tab Settings…" : "Sidebar Settings…") { [weak browser] in
            browser?.settingsPage = .tabs
            browser?.tuning = true
        }
        return menu
    }

    /// An address on the clipboard, if that is what it holds: a link, or a
    /// name with a dot and no spaces. Words to search for are not offered.
    static func pasted(for browser: Browser) -> URL? {
        let text = (board.string(forType: .string) ?? board.string(forType: .URL) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count < 4096, !text.contains(where: \.isWhitespace) else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
           url.host?.isEmpty == false {
            return url
        }
        guard text.contains("."), !text.hasPrefix("."), !text.hasSuffix(".") else { return nil }
        guard let url = URL(string: "https://" + text), let host = url.host, host.contains(".") else { return nil }
        return url
    }

    private final class Do: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func go() { run() }
    }
}
