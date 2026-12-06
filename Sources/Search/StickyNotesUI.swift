import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

// What Sticky Notes looks like (StickyNotes.swift holds the notes): the
// mark in the address field, and the stickies across the top of a page.
//
// The mark is always there on a page that can have a note: faint with none,
// a yellow sticky with one. A click opens the page's stickies, or a new one
// if there are none, a line high, ready to type into or drop text on; a
// click again puts them away. Nothing opens by itself.
//
// The stickies are drawn by Search over the top of the tab's page, never
// put into the page: the site can't read them, restyle them or break them.
// The page moves down by their height (StageView's band), so nothing on it
// is hidden. A site's note sits above the page's when there are both. Each
// grows with what is written in it, all of them together up to about 40%
// of the page, then scrolls inside itself. Each has its own ×; which are
// open is kept for each tab, until the tab goes to another page.

/// Which stickies are open, tab by tab. One for the app: a tab's page is on
/// one stage at a time, and each window asks only about its own tabs.
@MainActor
final class StickyPanes: ObservableObject {
    static let shared = StickyPanes()

    struct Opened: Equatable {
        /// The page they were opened on: another page closes them.
        var pageKey: String
        /// Site's first, as they are stacked.
        var scopes: [PageNote.Scope]
        /// A new, empty one to put the caret in.
        var fresh: PageNote.Scope?
    }

    @Published private(set) var open: [UUID: Opened] = [:]

    /// What each open sticky says as it is being written, before it is
    /// kept: the stage sizes the stickies from it, keystroke by keystroke.
    /// Not published, so typing redraws nothing but the stage's band.
    private(set) var drafts: [String: NSAttributedString] = [:]
    let drafted = PassthroughSubject<UUID, Never>()

    static func draftKey(_ tab: Tab, _ scope: PageNote.Scope) -> String { "\(tab.id.uuidString)|\(scope.rawValue)" }

    func draft(_ text: NSAttributedString?, on tab: Tab, _ scope: PageNote.Scope) {
        let key = StickyPanes.draftKey(tab, scope)
        guard drafts[key] != text else { return }
        drafts[key] = text
        drafted.send(tab.id)
    }

    func draft(on tab: Tab, _ scope: PageNote.Scope) -> NSAttributedString? { drafts[StickyPanes.draftKey(tab, scope)] }

    /// The stickies to show on this tab's page now.
    func shown(for tab: Tab) -> Opened? {
        guard let opened = open[tab.id], let url = tab.address,
              StickyNotes.pageKey(for: url) == opened.pageKey, !opened.scopes.isEmpty else { return nil }
        return opened
    }

    func isOpen(_ tab: Tab) -> Bool { shown(for: tab) != nil }

    /// The mark's click: put them away, or open what the page has, or a new
    /// page note if it has nothing.
    func toggle(_ tab: Tab, in browser: Browser) {
        if isOpen(tab) { return close(tab) }
        guard let url = tab.address, let key = StickyNotes.pageKey(for: url) else { return }
        let found = browser.stickyNotes.notes(for: url)
        var scopes: [PageNote.Scope] = []
        if found.site != nil { scopes.append(.site) }
        if found.page != nil { scopes.append(.page) }
        let fresh: PageNote.Scope? = scopes.isEmpty ? .page : nil
        if scopes.isEmpty { scopes = [.page] }
        open[tab.id] = Opened(pageKey: key, scopes: scopes, fresh: fresh)
    }

    /// One sticky opened on the page: a menu's Add Note, or the other kind
    /// from a sticky's own menu. Kept in stacking order, the site's first.
    func show(_ scope: PageNote.Scope, on tab: Tab, focus: Bool = true) {
        guard let url = tab.address, let key = StickyNotes.pageKey(for: url) else { return }
        var opened = shown(for: tab) ?? Opened(pageKey: key, scopes: [], fresh: nil)
        if !opened.scopes.contains(scope) { opened.scopes.append(scope) }
        opened.scopes.sort { $0 == .site && $1 == .page }
        opened.fresh = focus ? scope : nil
        open[tab.id] = opened
    }

    /// One sticky's ×.
    func close(_ scope: PageNote.Scope, on tab: Tab) {
        guard var opened = open[tab.id] else { return }
        opened.scopes.removeAll { $0 == scope }
        if opened.fresh == scope { opened.fresh = nil }
        open[tab.id] = opened.scopes.isEmpty ? nil : opened
    }

    func close(_ tab: Tab) { open[tab.id] = nil }

    /// The caret has gone in: a later redraw doesn't take it there again.
    func focused(_ tab: Tab) {
        guard open[tab.id]?.fresh != nil else { return }
        open[tab.id]?.fresh = nil
    }
}

// MARK: - colours

enum StickyColour {
    /// Light yellow by day; a dimmed warm yellow by night, the ink light on it.
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.27, green: 0.25, blue: 0.15, alpha: 1)
            : NSColor(srgbRed: 1.0, green: 0.97, blue: 0.75, alpha: 1)
    })
    static let strip = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.31, green: 0.29, blue: 0.17, alpha: 1)
            : NSColor(srgbRed: 1.0, green: 0.93, blue: 0.62, alpha: 1)
    })
    static let edge = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.45, green: 0.40, blue: 0.20, alpha: 1)
            : NSColor(srgbRed: 0.88, green: 0.78, blue: 0.38, alpha: 1)
    })
    static let ink = Color(nsColor: inkNS)
    static let inkNS = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.96, green: 0.93, blue: 0.82, alpha: 1)
            : NSColor(srgbRed: 0.18, green: 0.16, blue: 0.08, alpha: 1)
    }
    static let muted = ink.opacity(0.6)
}

// MARK: - the mark

/// A tiny sticky note: a square with its bottom right corner turned up.
struct StickyGlyph: View {
    var filled: Bool
    var size: CGFloat = 12

    var body: some View {
        let fold = size * 0.34
        ZStack {
            Folded(fold: fold)
                .fill(filled ? StickyColour.paper : Color.clear)
            Folded(fold: fold)
                .stroke(filled ? StickyColour.edge : Palette.muted, lineWidth: 1)
            // The turned-up corner.
            Path { path in
                path.move(to: CGPoint(x: size - fold, y: size))
                path.addLine(to: CGPoint(x: size - fold, y: size - fold))
                path.addLine(to: CGPoint(x: size, y: size - fold))
            }
            .stroke(filled ? StickyColour.edge : Palette.muted, lineWidth: 1)
            if filled {
                // Two lines of writing.
                Path { path in
                    path.move(to: CGPoint(x: size * 0.22, y: size * 0.34))
                    path.addLine(to: CGPoint(x: size * 0.78, y: size * 0.34))
                    path.move(to: CGPoint(x: size * 0.22, y: size * 0.56))
                    path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.56))
                }
                .stroke(StickyColour.edge, lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
    }

    private struct Folded: Shape {
        let fold: CGFloat
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX + 0.5, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY - fold))
            path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.maxY - 0.5))
            path.addLine(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY - 0.5))
            path.closeSubpath()
            return path
        }
    }
}

/// The mark in the address field, for the tab the field is showing: on
/// every page that can have a note, faint or full.
struct NoteSign: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject var prefs: Preferences
    @ObservedObject var notes: StickyNotes
    @ObservedObject private var panes = StickyPanes.shared
    @State private var hovering = false

    init(browser: Browser, tab: Tab) {
        self.browser = browser
        self.tab = tab
        self.prefs = browser.prefs
        self.notes = browser.stickyNotes
    }

    var body: some View {
        if browser.notesShow(for: tab), !prefs.notesHidden, tab.page == nil, let url = tab.address, StickyNotes.pageKey(for: url) != nil {
            let found = notes.notes(for: url)
            let has = found.page != nil || found.site != nil
            let open = panes.isOpen(tab)
            Button {
                withAnimation(Motion.quick) { panes.toggle(tab, in: browser) }
            } label: {
                StickyGlyph(filled: has)
                    .opacity(has || hovering || open ? 1 : 0.55)
                    .frame(width: 22, height: 22)
                    .background {
                        if open {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.wash)
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(help(found))
            .accessibilityLabel(has ? (found.site != nil && found.page == nil ? "Note on \(found.site?.key ?? "this site")" : "Note on this page")
                                    : "Add a note")
            .accessibilityValue(open ? "Open" : "")
        }
    }

    private func help(_ found: (page: PageNote?, site: PageNote?)) -> String {
        let first = [found.site, found.page].compactMap { $0 }
            .compactMap { $0.text.split(whereSeparator: \.isNewline).first.map(String.init) }
            .first
        return first.map { String($0.prefix(120)) } ?? "Add a note"
    }
}

// MARK: - the stickies

/// How tall each open sticky is, worked out from what it says at the
/// page's width: the stage takes its band from this, and the stickies are
/// drawn to it. AppKit's measure, not SwiftUI's, so the page moves in the
/// same layout pass as the stickies change, the window shown or not.
@MainActor
enum StickyLayout {
    struct Sticky: Equatable {
        let scope: PageNote.Scope
        /// The text's room, and whether the warning line shows under it.
        let editor: CGFloat
        let warns: Bool
        var height: CGFloat { StickyNote.strip + editor + (warns ? StickyNote.warning : 0) + 1 }
    }

    static let font = NSFont.systemFont(ofSize: 13)
    /// The text's inset, top and bottom (NoteTextView).
    static let inset: CGFloat = 6

    /// The stickies on this tab's page now, at this width, all of them
    /// together no taller than `tallest`.
    static func stickies(_ browser: Browser, _ tab: Tab, width: CGFloat, tallest: CGFloat) -> [Sticky] {
        guard browser.notesShow(for: tab), !browser.prefs.notesHidden, tab.page == nil, let url = tab.address,
              let opened = StickyPanes.shared.shown(for: tab) else { return [] }
        let each = max(StickyNote.least, tallest / CGFloat(max(1, opened.scopes.count)))
        return opened.scopes.map { scope in
            let text = StickyPanes.shared.draft(on: tab, scope)
                ?? NoteRich.shown(browser.stickyNotes.note(scope, for: url), pictures: browser.stickyNotes.pictures)
            let warns = text.length == 0
            let room = max(StickyNote.line, each - StickyNote.strip - 1 - (warns ? StickyNote.warning : 0))
            return Sticky(scope: scope, editor: min(measure(text, width: width - 20), room), warns: warns)
        }
    }

    static func band(_ browser: Browser, _ tab: Tab, width: CGFloat, tallest: CGFloat) -> CGFloat {
        stickies(browser, tab, width: width, tallest: tallest).reduce(0) { $0 + $1.height }
    }

    /// The text's height at this width, pictures and all, a line at least.
    static func measure(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        let line = ceil(font.ascender - font.descender + font.leading)
        guard text.length > 0, width > 0 else { return max(StickyNote.line, line + inset * 2) }
        return max(StickyNote.line, NoteRich.height(of: text, width: width) + inset * 2 + 2)
    }

    /// Plain words' height: as `measure` for a note with no formatting.
    static func measure(_ text: String, width: CGFloat) -> CGFloat {
        measure(NSAttributedString(string: text, attributes: NoteRich.base), width: width)
    }
}

/// Every sticky open on one tab's page, stacked, as wide as the page.
struct StickyStack: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject var prefs: Preferences
    @ObservedObject var notes: StickyNotes
    @ObservedObject private var panes = StickyPanes.shared
    /// The page's width and the most the stack may take.
    var width: CGFloat
    var tallest: CGFloat
    /// Bumped by the stage as the band changes, so a draft's new height is
    /// drawn as well as laid out.
    var turn = 0

    init(browser: Browser, tab: Tab, width: CGFloat, tallest: CGFloat, turn: Int = 0) {
        self.browser = browser
        self.tab = tab
        self.prefs = browser.prefs
        self.notes = browser.stickyNotes
        self.width = width
        self.tallest = tallest
        self.turn = turn
    }

    var body: some View {
        VStack(spacing: 0) {
            if let url = tab.address, let opened = panes.shown(for: tab) {
                ForEach(StickyLayout.stickies(browser, tab, width: width, tallest: tallest), id: \.scope) { sticky in
                    StickyNote(browser: browser, tab: tab, url: url, scope: sticky.scope,
                               note: notes.note(sticky.scope, for: url), fresh: opened.fresh == sticky.scope,
                               others: opened.scopes, editor: sticky.editor, warns: sticky.warns)
                        .id("\(sticky.scope.rawValue)|\(StickyNotes.key(sticky.scope, for: url) ?? "")")
                    Rectangle().fill(StickyColour.edge).frame(height: 1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: width)
    }
}

/// One sticky: its strip, then what is written on it.
struct StickyNote: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    let url: URL
    let scope: PageNote.Scope
    let note: PageNote?
    let fresh: Bool
    let others: [PageNote.Scope]
    /// From StickyLayout: the text's room, and the warning under it.
    let editor: CGFloat
    let warns: Bool

    /// The strip across its top.
    static let strip: CGFloat = 24
    /// A new sticky: about the address field's height, room for a line.
    static let line: CGFloat = 28
    /// Never less than its strip and a line.
    static let least: CGFloat = strip + line
    /// The warning's line, under an empty sticky.
    static let warning: CGFloat = 22

    @State private var content = NSAttributedString()
    @State private var editing = false
    @State private var save: DispatchWorkItem?

    private var site: String { StickyNotes.siteKey(for: url) ?? "this site" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            strip
            NoteTextView(content: $content, editing: $editing, focus: fresh,
                         placeholder: "Write a note, or drag text or pictures here",
                         pictures: browser.stickyNotes.pictures,
                         key: StickyPanes.draftKey(tab, scope),
                         escape: { close() },
                         focused: { StickyPanes.shared.focused(tab) },
                         follow: { url in browser.open(url, foreground: true, from: tab, link: true) })
                .frame(height: editor)
                .padding(.horizontal, 10)
            if warns {
                Text(StickyNotesWarning.text)
                    .font(.system(size: 10.5))
                    .foregroundStyle(StickyColour.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 14)
                    .frame(height: StickyNote.warning)
                    .help(StickyNotesWarning.text)
            }
        }
        .background(StickyColour.paper)
        .onAppear {
            content = StickyPanes.shared.draft(on: tab, scope)
                ?? NoteRich.shown(note, pictures: browser.stickyNotes.pictures)
        }
        .onChange(of: note) { _, new in
            // Changed elsewhere (another window): taken, unless being written here.
            guard !editing, let new, !same(as: new) else { return }
            content = NoteRich.shown(new, pictures: browser.stickyNotes.pictures)
        }
        .onChange(of: content) { _, new in
            StickyPanes.shared.draft(new, on: tab, scope)
            schedule()
        }
        .onDisappear { commit() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(scope == .site ? "Note on \(site)" : "Note on this page")
    }

    private var strip: some View {
        HStack(spacing: 8) {
            Image(systemName: scope == .site ? "globe" : "doc.text")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(StickyColour.muted)
            Text(scope == .site ? "This site · \(site)" : "This page")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(StickyColour.ink)
                .lineLimit(1)
            if let note {
                Text("Edited \(note.edited.formatted(.dateTime.day().month()))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(StickyColour.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Menu {
                if !others.contains(.site) {
                    Button("Add a Note for \(site)") { StickyPanes.shared.show(.site, on: tab) }
                }
                if !others.contains(.page) {
                    Button("Add a Note for This Page") { StickyPanes.shared.show(.page, on: tab) }
                }
                if !others.contains(.site) || !others.contains(.page) { Divider() }
                Button("Copy Note") {
                    let board = NSPasteboard.general
                    board.clearContents()
                    board.writeObjects([content])
                    board.setString(NoteRich.stored(content).text, forType: .string)
                }
                .disabled(content.length == 0)
                Button("Delete Note") { delete() }
                    .disabled(note == nil && content.length == 0)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StickyColour.muted)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(StickyColour.muted)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close the note (it stays kept)")
            .accessibilityLabel("Close note")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: StickyNote.strip)
        .background(StickyColour.strip)
    }

    // MARK: - keeping it

    private func schedule() {
        save?.cancel()
        let item = DispatchWorkItem { commit() }
        save = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    /// Whether the note kept says what the sticky does.
    private func same(as kept: PageNote?) -> Bool {
        let now = NoteRich.stored(content)
        guard let kept else { return now.text.isEmpty && now.images.isEmpty }
        return kept.text == now.text && kept.rich == now.rich && kept.pictures == now.images
    }

    private func commit() {
        save?.cancel()
        save = nil
        guard !same(as: note) else { return }
        let now = NoteRich.stored(content)
        browser.stickyNotes.set(scope, for: url, title: Browser.ownTitle(of: tab), text: now.text,
                                rich: now.rich, images: now.images)
    }

    private func close() {
        commit()
        StickyPanes.shared.draft(nil, on: tab, scope)
        withAnimation(Motion.quick) { StickyPanes.shared.close(scope, on: tab) }
    }

    private func delete() {
        save?.cancel()
        save = nil
        let notes = browser.stickyNotes
        if let note {
            notes.delete(note.id)
            let undo = NSApp.keyWindow?.undoManager
            undo?.registerUndo(withTarget: notes) { notes in notes.restore(note) }
            undo?.setActionName("Delete Note")
        }
        content = NSAttributedString()
        StickyPanes.shared.draft(nil, on: tab, scope)
        withAnimation(Motion.quick) { StickyPanes.shared.close(scope, on: tab) }
    }
}

// MARK: - writing

/// A sticky's text, as tall as what is in it: words with a little
/// formatting, and pictures. Text, links and pictures dragged from the page
/// or from anywhere, or pasted, go in where the pointer or the caret is.
struct NoteTextView: NSViewRepresentable {
    @Binding var content: NSAttributedString
    @Binding var editing: Bool
    var focus: Bool
    var placeholder: String
    var pictures: NoteImages
    /// StickyPanes.draftKey: which tab's sticky this is, for Bench.
    var key = ""
    var escape: () -> Void
    var focused: () -> Void
    /// A link in the note clicked: opened in a tab of this window.
    var follow: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        // TextKit 1, as StickyLayout measures with it, so the sticky is
        // exactly as tall as the text it draws.
        let view = NoteTextNSView(usingTextLayoutManager: false)
        view.isRichText = true
        view.importsGraphics = true
        view.allowsImageEditing = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = StickyLayout.font
        view.textColor = StickyColour.inkNS
        view.insertionPointColor = StickyColour.inkNS
        view.typingAttributes = NoteRich.base
        view.textContainerInset = NSSize(width: 0, height: StickyLayout.inset)
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.placeholder = placeholder
        view.pictures = pictures
        view.key = key
        view.textStorage?.setAttributedString(content)
        view.delegate = context.coordinator
        view.onEscape = escape
        view.updateDragTypeRegistration()
        scroll.documentView = view
        context.coordinator.view = view
        if focus {
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                focused()
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = context.coordinator.view, let storage = view.textStorage else { return }
        view.onEscape = escape
        view.pictures = pictures
        if !storage.isEqual(to: content) {
            storage.setAttributedString(content)
            view.typingAttributes = NoteRich.base
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteTextView
        weak var view: NoteTextNSView?

        init(_ parent: NoteTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let storage = view?.textStorage else { return }
            if !storage.isEqual(to: parent.content) { parent.content = NSAttributedString(attributedString: storage) }
        }

        func textDidBeginEditing(_ notification: Notification) { set(editing: true) }
        func textDidEndEditing(_ notification: Notification) { set(editing: false) }

        private func set(editing: Bool) {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.parent.editing != editing else { return }
                self.parent.editing = editing
            }
        }

        /// A link: in a tab here, not in whatever browser the Mac opens
        /// links in.
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
            guard let url else { return false }
            parent.follow(url)
            return true
        }

        /// A picture: full size, in Preview or whatever opens pictures.
        func textView(_ textView: NSTextView, clickedOn cell: any NSTextAttachmentCellProtocol,
                      in cellFrame: NSRect, at charIndex: Int) {
            guard let storage = textView.textStorage, charIndex < storage.length,
                  let picture = storage.attribute(.attachment, at: charIndex, effectiveRange: nil) as? NoteImageAttachment,
                  let file = parent.pictures.file(picture.id) else { return }
            NSWorkspace.shared.open(file)
        }
    }
}

final class NoteTextNSView: NSTextView {
    var placeholder = ""
    var key = ""
    var onEscape: (() -> Void)?
    var pictures: NoteImages?

    override func cancelOperation(_ sender: Any?) { onEscape?() }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        needsDisplay = true
        return took
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? .systemFont(ofSize: 13),
            .foregroundColor: StickyColour.inkNS.withAlphaComponent(0.45),
        ]
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
                             y: textContainerInset.height)
        (placeholder as NSString).draw(at: origin, withAttributes: attributes)
    }

    // MARK: dropped and pasted in

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { NoteDrop.readable }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { NoteDrop.readable }

    /// Pictures already in this note.
    var pictureCount: Int {
        guard let storage = textStorage else { return 0 }
        var count = 0
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if value is NoteImageAttachment { count += 1 }
        }
        return count
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool { take(pboard) }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool { take(pboard) }

    /// What is on the pasteboard, in at the caret (or where it was dropped).
    @discardableResult
    func take(_ pboard: NSPasteboard) -> Bool {
        guard let pictures else { return false }
        switch NoteDrop.read(pboard, pictures: pictures, room: NoteImages.most - pictureCount) {
        case .none: return false
        case .full:
            NSSound.beep()
            return true
        case .text(var text):
            let range = rangeForUserTextChange
            if range.location != NSNotFound { text = NoteDrop.onItsOwnLines(text, in: string as NSString, at: range) }
            guard range.location != NSNotFound, shouldChangeText(in: range, replacementString: text.string) else { return false }
            textStorage?.replaceCharacters(in: range, with: text)
            didChangeText()
            setSelectedRange(NSRange(location: range.location + text.length, length: 0))
            typingAttributes = NoteRich.base
            return true
        }
    }

    /// A selection copied or dragged out of a sticky: kept as it is, so a
    /// picture moved within a note, or copied to another, stays itself.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let wrote = super.writeSelection(to: pboard, types: types)
        if wrote, let storage = textStorage {
            let range = selectedRange()
            if range.length > 0, NSMaxRange(range) <= storage.length {
                NoteDrop.own = (pboard.name, pboard.changeCount, storage.attributedSubstring(from: range))
            }
        }
        return wrote
    }
}

/// Reading a drop or a paste into a sticky.
@MainActor
enum NoteDrop {
    enum Taken {
        case text(NSAttributedString)
        /// Only pictures, and the note has 20 already.
        case full
    }

    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static let heic = NSPasteboard.PasteboardType("public.heic")
    static let gif = NSPasteboard.PasteboardType("com.compuserve.gif")
    static let webp = NSPasteboard.PasteboardType("org.webmproject.webp")
    static let urlName = NSPasteboard.PasteboardType("public.url-name")

    /// Picture kinds a drop may carry its picture as, best first.
    static let pictureKinds: [NSPasteboard.PasteboardType] = [.png, jpeg, heic, gif, webp, .tiff]

    static let readable: [NSPasteboard.PasteboardType] =
        [.fileURL, .rtf] + pictureKinds + [.URL, .string]

    /// What a sticky copied or dragged out last, and from which pasteboard
    /// at which change, so it comes back in whole.
    static var own: (name: NSPasteboard.Name, change: Int, text: NSAttributedString)?

    static func read(_ pboard: NSPasteboard, pictures: NoteImages, room: Int) -> Taken? {
        // The sticky's own, back in: its pictures still kept.
        if let own, own.name == pboard.name, own.change == pboard.changeCount {
            var kept = true
            own.text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: own.text.length)) { value, _, _ in
                if let picture = value as? NoteImageAttachment, pictures.file(picture.id) == nil { kept = false }
            }
            if kept { return .text(own.text) }
        }
        let types = pboard.types ?? []
        // Picture files, from Finder or anywhere.
        let files = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let pictureFiles = files.filter { (UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image)) == true }
        if !pictureFiles.isEmpty {
            return picturesIn(pictureFiles.compactMap { try? Data(contentsOf: $0) }, pictures: pictures, room: room)
        }
        // A picture from a page or an app: its own data, never fetched.
        // Text with a picture in it is text: words are what was meant.
        if !types.contains(.rtf) {
            let datas = (pboard.pasteboardItems ?? []).compactMap { item -> Data? in
                guard let kind = pictureKinds.first(where: { item.types.contains($0) }) else { return nil }
                return item.data(forType: kind)
            }
            if !datas.isEmpty { return picturesIn(datas, pictures: pictures, room: room) }
        }
        if let data = pboard.data(forType: .rtf),
           let rich = NSAttributedString(rtf: data, documentAttributes: nil), rich.length > 0 {
            return .text(NoteRich.tamed(rich))
        }
        // A link alone: its name, linked.
        if let url = NSURL(from: pboard) as URL?, !url.isFileURL,
           ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
            let name = pboard.string(forType: urlName).flatMap { $0.isEmpty ? nil : $0 }
            let words = name ?? pboard.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 } ?? url.absoluteString
            var attributes = NoteRich.base
            attributes[.link] = url
            return .text(NSAttributedString(string: words, attributes: attributes))
        }
        if let words = pboard.string(forType: .string), !words.isEmpty {
            return .text(NSAttributedString(string: words.replacingOccurrences(of: NoteRich.object, with: ""),
                                            attributes: NoteRich.base))
        }
        return nil
    }

    /// Pictures alone go in on a line of their own, so the words either
    /// side stay apart.
    static func onItsOwnLines(_ text: NSAttributedString, in note: NSString, at range: NSRange) -> NSAttributedString {
        let only = text.string.allSatisfy { String($0) == NoteRich.object || $0 == "\n" }
        guard only, text.length > 0 else { return text }
        let out = NSMutableAttributedString(attributedString: text)
        let newline = NSAttributedString(string: "\n", attributes: NoteRich.base)
        if range.location > 0, note.character(at: range.location - 1) != 10 { out.insert(newline, at: 0) }
        let end = NSMaxRange(range)
        // Ended, even last in the note, so what comes next goes under it.
        if end >= note.length || note.character(at: end) != 10 { out.append(newline) }
        return out
    }

    private static func picturesIn(_ datas: [Data], pictures: NoteImages, room: Int) -> Taken? {
        guard room > 0 else { return .full }
        let out = NSMutableAttributedString()
        for data in datas.prefix(room) {
            guard let id = pictures.keep(data) else { continue }
            let picture = NoteImageAttachment(id: id, image: pictures.image(id))
            let one = NSMutableAttributedString(attachment: picture)
            one.addAttributes(NoteRich.base, range: NSRange(location: 0, length: one.length))
            if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: NoteRich.base)) }
            out.append(one)
        }
        return out.length == 0 ? nil : .text(out)
    }
}

// MARK: - on the stage

/// The stickies' AppKit host over a page's stage: as tall as they are, and
/// telling the stage when that changes, so the page moves with them.
final class StickyHost: NSHostingView<AnyView> {
    var onResize: (() -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onResize?()
    }
}
