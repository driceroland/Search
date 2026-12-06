import AppKit
import SwiftUI

// Notes (STICKY-NOTES-PLAN.md §7): every note in the profile, newest edit
// first, by day, as History lists visits. In a tab of its own at
// search://notes, and beside the spaces' tray after Archive. A row opens
// its page with the sticky on it.

extension Browser {
    /// Bookmarks › Show All Notes…, the tray's Notes: in a tab, or beside the
    /// tray while the spaces are out.
    var notesListing: Bool {
        get { pageTab(.stickies) != nil }
        set {
            if newValue {
                guard prefs.stickyNotes, !privateWindow else { return }
                if !takenBySpread(.notes) { show(InternalPage(.stickies)) }
            } else {
                leaveSpread(.notes)
                putAway(.stickies)
            }
        }
    }

    /// Where a note in the list opens: its page, or its site's front page.
    static func address(of note: PageNote) -> URL? {
        guard let text = note.url, let url = URL(string: text) else {
            return note.scope == .site ? URL(string: "https://\(note.key)/") : nil
        }
        guard note.scope == .site, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.path = "/"
        parts.query = nil
        parts.fragment = nil
        return parts.url ?? url
    }

    /// A row clicked: the page, with its sticky open on it. With the spaces
    /// out, they go away first, so the page is what you see.
    func openListedNote(_ note: PageNote, newTab: Bool = false) {
        guard let url = Browser.address(of: note) else { return }
        if spacesSpread { closeSpacesSpread() }
        prefs.notesHidden = false
        if newTab {
            let tab = open(url, foreground: true)
            withAnimation(Motion.quick) { StickyPanes.shared.show(note.scope, on: tab, focus: false) }
        } else {
            openNote(note.scope, at: url)
        }
    }
}

struct NotesPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var notes: StickyNotes
    @ObservedObject var prefs: Preferences

    @FocusState private var hunting: Bool
    @State private var hunt = ""
    @State private var only: PageNote.Scope?

    init(browser: Browser) {
        self.browser = browser
        self.notes = browser.stickyNotes
        self.prefs = browser.prefs
    }

    private var shows: Bool { prefs.stickyNotes && !browser.privateWindow }
    private var listed: [PageNote] { shows ? notes.listed(matching: hunt, scope: only) : [] }

    var body: some View {
        let listed = self.listed
        Plate("Notes", width: 600, close: { browser.notesListing = false }) {
            VStack(alignment: .leading, spacing: 14) {
                if shows {
                    HStack(spacing: 10) {
                        Hunt(text: $hunt, prompt: "Search your notes", focus: $hunting)
                        Picker("Show", selection: $only) {
                            Text("All").tag(PageNote.Scope?.none)
                            Text("Pages").tag(PageNote.Scope?.some(.page))
                            Text("Sites").tag(PageNote.Scope?.some(.site))
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                if listed.isEmpty {
                    Card { Nothing(empty) }
                    if shows, hunt.isEmpty, only == nil { warning }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines(listed)) { line in
                                switch line.kind {
                                case .day(let day):
                                    Caption(day)
                                        .padding(.top, line.first ? 0 : 14)
                                        .padding(.bottom, 6)
                                case .note(let note, let first, let last):
                                    VStack(spacing: 0) {
                                        if !first { Rule() }
                                        Row(note: note, browser: browser, remove: { delete(note) })
                                    }
                                    .background(Palette.ground)
                                    .clipShape(HistoryPanel.Slice(first: first, last: last))
                                    .overlay(
                                        HistoryPanel.Slice(first: first, last: last)
                                            .strokeBorder(Palette.hairline, lineWidth: 1)
                                            .padding(.top, first ? 0 : -1)
                                            .padding(.bottom, last ? 0 : -1)
                                            .clipped()
                                    )
                                }
                            }
                        }
                        .padding(.bottom, 2)
                    }
                    .listHeight(420)
                }
            }
        } foot: {
            HStack {
                Text(listed.count == 1 ? "1 note" : "\(listed.count.formatted()) notes")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                Text("· in this profile")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.faint)
                Spacer()
                if shows, notes.count > 0 {
                    Pill("Export\u{2026}") { browser.exportNotes() }
                        .help("Save every note as Markdown, or as JSON")
                }
            }
        }
        .onAppear { hunting = true }
    }

    private var empty: String {
        if !prefs.stickyNotes { return "Sticky Notes is off. Turn it on in Settings › Browsing." }
        if browser.privateWindow { return "Notes aren't shown in a private window." }
        if !hunt.isEmpty { return "Nothing matches." }
        switch only {
        case .page?: return "No notes on pages yet."
        case .site?: return "No notes on sites yet."
        case nil:
            return "No notes yet. Click the little note in the address field, or choose Add Note when you right-click a page or a tab, to leave one on a page or on a whole site."
        }
    }

    private var warning: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Palette.unsafe)
            Text(StickyNotesWarning.text)
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    /// Deleted from the list: its × or right-click, and Edit › Undo brings
    /// it back.
    private func delete(_ note: PageNote) {
        notes.delete(note.id)
        let undo = NSApp.keyWindow?.undoManager
        undo?.registerUndo(withTarget: notes) { notes in notes.restore(note) }
        undo?.setActionName("Delete Note")
    }

    private struct Line: Identifiable {
        enum Kind {
            case day(String)
            case note(PageNote, first: Bool, last: Bool)
        }
        let id: String
        let kind: Kind
        var first = false
    }

    /// Each day's name, then its notes, newest edit first.
    private func lines(_ listed: [PageNote]) -> [Line] {
        let calendar = Calendar.current
        var made: [Line] = []
        var at = 0
        while at < listed.count {
            let day = calendar.startOfDay(for: listed[at].edited)
            var end = at
            while end < listed.count, calendar.startOfDay(for: listed[end].edited) == day { end += 1 }
            made.append(Line(id: "day \(day.timeIntervalSince1970)", kind: .day(When.day(day)), first: made.isEmpty))
            for index in at..<end {
                made.append(Line(id: listed[index].id.uuidString,
                                 kind: .note(listed[index], first: index == at, last: index == end - 1)))
            }
            at = end
        }
        return made
    }

    /// Its page or site, the first two lines of the note, and when it was
    /// last written.
    private struct Row: View {
        let note: PageNote
        let browser: Browser
        let remove: () -> Void

        @State private var hovering = false

        private var url: URL? { Browser.address(of: note) }
        private var place: String {
            note.scope == .site ? note.key : Address.withoutWWW(url.map(Address.editable) ?? note.key)
        }
        private var said: String {
            let lines = note.text.split(whereSeparator: \.isNewline).prefix(2).map(String.init)
            if lines.isEmpty { return note.pictures.isEmpty ? "" : (note.pictures.count == 1 ? "A picture" : "\(note.pictures.count) pictures") }
            return lines.joined(separator: " · ")
        }

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Mark(icon: url.flatMap { Favicons.shared.cached(for: $0) },
                     letter: place.first.map { String($0).uppercased() } ?? "•", size: 16)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(note.title.isEmpty ? place : note.title)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Badge(scope: note.scope)
                    }
                    if !said.isEmpty {
                        Text(said)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Palette.ink.opacity(0.85))
                            .lineLimit(2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(StickyColour.paper, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    Text(note.scope == .site ? "Every page on \(note.key)" : place)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if hovering {
                    Quick("Remove", tint: .red.opacity(0.75), act: remove)
                } else {
                    Text(When.clock(note.edited))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onTapGesture { browser.openListedNote(note, newTab: NSEvent.modifierFlags.contains(.command)) }
            .onHover { hovering = $0 }
            .contextMenu {
                Button("Open") { browser.openListedNote(note) }
                Button("Open in New Tab") { browser.openListedNote(note, newTab: true) }
                Divider()
                Button("Copy Note") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(note.text, forType: .string)
                }
                .disabled(note.text.isEmpty)
                if let url {
                    Button("Copy Address") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    }
                }
                Divider()
                Button("Delete Note", role: .destructive, action: remove)
            }
            .animation(Motion.quick, value: hovering)
            .help(note.scope == .site ? "Open \(note.key) with its note" : "Open this page with its note")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Page or Site, small, beside the title.
    private struct Badge: View {
        let scope: PageNote.Scope

        var body: some View {
            Text(scope == .site ? "Site" : "Page")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }
}
