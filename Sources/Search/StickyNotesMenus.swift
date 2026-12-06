import AppKit
import SwiftUI

// Every place a note can be added from (STICKY-NOTES-PLAN.md §6): wherever
// a page can be bookmarked, a note can be left on it. Each place has the
// same item, Add Note or Edit Note, with a page's and a site's under it,
// and both open that sticky on the page. Never where notes don't show: the
// setting off, a private window, a private tab.

/// What a place offers for one page: the menu's name and its two items.
struct NoteChoices: Equatable {
    /// "Add Note" with neither kept, "Edit Note" with either.
    let title: String
    let page: String
    let site: String?

    static let pageItem = "Note on This Page\u{2026}"
    static func siteItem(_ site: String) -> String { "Note on \(site)\u{2026}" }
}

extension Browser {
    /// The choices for this address, or nil where no note can be: notes
    /// off or hidden for `tab`, or not a web page.
    func noteChoices(for url: URL?, tab: Tab?) -> NoteChoices? {
        guard notesShow(for: tab), let url, StickyNotes.pageKey(for: url) != nil else { return nil }
        let found = stickyNotes.notes(for: url)
        let site = StickyNotes.siteKey(for: url)
        return NoteChoices(title: found.page != nil || found.site != nil ? "Edit Note" : "Add Note",
                           page: NoteChoices.pageItem, site: site.map(NoteChoices.siteItem))
    }

    func noteChoices(for tab: Tab) -> NoteChoices? {
        guard tab.page == nil else { return nil }
        return noteChoices(for: tab.address, tab: tab)
    }

    /// A note opened on a tab: the tab brought to the front first, so the
    /// sticky is where you are looking.
    func openNote(_ scope: PageNote.Scope, on tab: Tab) {
        guard noteChoices(for: tab) != nil else { return }
        prefs.notesHidden = false
        if active !== tab { select(tab) }
        withAnimation(Motion.quick) { StickyPanes.shared.show(scope, on: tab) }
    }

    /// A note opened on a page from a list (bookmarks, history, archive):
    /// on its tab if it is open in this window, in a new tab if not.
    func openNote(_ scope: PageNote.Scope, at url: URL) {
        guard noteChoices(for: url, tab: nil) != nil, let key = StickyNotes.pageKey(for: url) else { return }
        if let tab = tabs.first(where: { $0.page == nil && $0.address.flatMap(StickyNotes.pageKey) == key }) {
            return openNote(scope, on: tab)
        }
        prefs.notesHidden = false
        let tab = open(url, foreground: true)
        withAnimation(Motion.quick) { StickyPanes.shared.show(scope, on: tab) }
    }

    /// ⌥⌘K, Bookmarks › Show Note: the tab in front's stickies, as the mark
    /// in the address field does.
    func toggleNote() {
        guard let tab = active, noteChoices(for: tab) != nil else { return }
        if prefs.notesHidden {
            // Hidden: ⌥⌘K brings them back with this tab's open.
            prefs.notesHidden = false
            if !StickyPanes.shared.isOpen(tab) { withAnimation(Motion.quick) { StickyPanes.shared.toggle(tab, in: self) } }
            return
        }
        withAnimation(Motion.quick) { StickyPanes.shared.toggle(tab, in: self) }
    }

    /// ⇧⌘K, Bookmarks › Hide Sticky Notes and Show Sticky Notes: every
    /// sticky and mark in every window, out of sight or back. Which were
    /// open stays as it was, so showing brings back the same ones.
    func toggleAllNotes() {
        guard prefs.stickyNotes, !privateWindow else { return }
        let hide = !prefs.notesHidden
        if hide, let window, window.firstResponder is NoteTextNSView {
            // The caret goes back to the page, not into a sticky out of sight.
            window.makeFirstResponder(active?.built ?? window.contentView)
        }
        withAnimation(Motion.quick) { prefs.notesHidden = hide }
        announce(hide ? "Sticky notes hidden. \u{21E7}\u{2318}K shows them again." : "Sticky notes shown")
    }
}

// MARK: - in SwiftUI menus

/// Add Note or Edit Note, and its page's and site's items, for a tab or for
/// an address in a list. Nothing where no note can be.
struct NoteMenu: View {
    let browser: Browser
    var tab: Tab? = nil
    var url: URL? = nil

    var body: some View {
        if let choices = tab.flatMap(browser.noteChoices(for:)) ?? (tab == nil ? browser.noteChoices(for: url, tab: nil) : nil) {
            Menu(choices.title) {
                Button(choices.page) { open(.page) }
                if let site = choices.site {
                    Button(site) { open(.site) }
                }
            }
        }
    }

    private func open(_ scope: PageNote.Scope) {
        if let tab { browser.openNote(scope, on: tab) } else if let url { browser.openNote(scope, at: url) }
    }
}

// MARK: - in AppKit menus

/// The same, as an NSMenuItem with a submenu, for the page's own right-click
/// menu and the address field's.
@MainActor
final class NoteMenuItem: NSMenuItem {
    private var pick: ((PageNote.Scope) -> Void)?

    static let identifier = NSUserInterfaceItemIdentifier("SearchStickyNote")

    convenience init(_ choices: NoteChoices, pick: @escaping (PageNote.Scope) -> Void) {
        self.init(title: choices.title, action: nil, keyEquivalent: "")
        self.pick = pick
        identifier = NoteMenuItem.identifier
        let menu = NSMenu(title: choices.title)
        let page = NSMenuItem(title: choices.page, action: #selector(choose(_:)), keyEquivalent: "")
        page.target = self
        page.representedObject = PageNote.Scope.page.rawValue
        menu.addItem(page)
        if let site = choices.site {
            let item = NSMenuItem(title: site, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = PageNote.Scope.site.rawValue
            menu.addItem(item)
        }
        submenu = menu
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let scope = PageNote.Scope(rawValue: raw) else { return }
        pick?(scope)
    }
}
