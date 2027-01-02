import SwiftUI

/// Everything there is to set. Sections down the left, under a field that
/// finds any setting by its words (⌘F); one section at a time on the right,
/// in titled groups, each a card of rows. A row says what it is with a small
/// icon and a line of plain words, the rest behind its (i). Every row of a
/// card stands at the same level, hairlines from edge to edge; a row that
/// only counts while another is on is only there while it counts. Every
/// row comes from SettingsIndex, so what the find field finds is exactly
/// what the sections hold.
struct SettingsPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The section the tab's address names (search://settings/privacy),
    /// when Settings is a tab: asked for again, it moves there.
    var asked: String? = nil
    /// Words already in Find a setting when it opens (previews).
    var found: String? = nil
    /// The Settings tab this is drawn in: what Find a setting holds is kept
    /// for it, as only the tab on screen is drawn and going to another tab
    /// took the panel, and the words, away (#1655).
    var tabID: UUID? = nil
    /// What's New's release, for pictures; otherwise the last update's.
    var news: WhatsNew.Release? = nil
    @Environment(\.asTab) private var asTab

    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var spotify = SpotifyPlayer.shared
    @ObservedObject private var shield = Shield.shared
    @ObservedObject private var sync = Sync.shared
    @ObservedObject private var icloud = ICloudSync.shared
    /// The keys rows name, as Settings › Shortcuts has them now.
    @ObservedObject private var shortcuts = ShortcutStore.shared
    @ObservedObject private var profiles = Profiles.shared
    @State private var isDefault = Links.isDefault
    /// Whether Search opens email links, and which app does now.
    @State private var mailDefault = Mail.isDefault
    @State private var mailHandler = Mail.handlerName
    /// Whether macOS lets Search use its passkeys, kept here so the row that
    /// asks goes away once it has been answered: macOS says nothing when it
    /// changes.
    @State private var passkeyAccess = Passkeys.access
    /// A site shortcut being written, kept out of Preferences until it's saved.
    @State private var draft: Keyword?
    @State private var page: Page = Page.named(Store.settings.string(forKey: "settings.page") ?? "") ?? .general
    /// The chosen section's white: one, slid from row to row as the tab
    /// column slides its live tab's (Side.swift), and never taken away. Made
    /// again under the row picked (matchedGeometryEffect), it was there at
    /// once while the last one slid down to meet it, and two showed.
    @State private var whiteAt: Page?
    /// What is typed in Find a setting.
    @State private var query = ""
    @FocusState private var finding: Bool
    /// A row gone to from a result, lit for a moment.
    @State private var lit: String?
    /// The pages whose Advanced is open. Folded each time Settings opens.
    @State private var advancedOpen: Set<Page> = []
    /// The retired switches whose line says otherwise than what is built in
    /// (Retired.earlier), as they were when Settings opened: a row stays
    /// while its switch is flipped, and goes the next time.
    @State private var earlier = Retired.earlier()
    /// What Set Up Like Arc changed, for Undo.
    @ObservedObject private var likeArc = LikeArc.shared
    /// What's New's dot, until it's opened once after an update.
    @State private var newsDot = WhatsNew.unopened()
    /// What's New › Worth a look, read once as the section opens: a row
    /// switched on there stays rather than vanishing under the hand.
    @State private var worth: [String]?

    enum Page: String, CaseIterable, Identifiable {
        case general, appearance, themes, tabs, browsing, spaces, signIns, passwords, privacy, ai, extensions, keyboard, about
        /// What the last update added or changed (WhatsNew.swift), at the
        /// top of the rail. Last here so the find field's order holds.
        case whatsNew
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .themes: return "Themes"
            case .tabs: return "Tabs"
            case .browsing: return "Browsing"
            case .spaces: return "Spaces & Pins"
            case .signIns: return "Sign-Ins"
            case .passwords: return "Passwords"
            case .privacy: return "Privacy"
            case .ai: return "AI"
            case .extensions: return "Extensions"
            case .keyboard: return "Keyboard & Mouse"
            case .about: return "About"
            case .whatsNew: return "What's New"
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "paintbrush"
            case .themes: return "photo.artframe"
            case .tabs: return "square.on.square"
            case .browsing: return "globe"
            case .spaces: return "square.stack"
            case .signIns: return "person.badge.key"
            case .passwords: return "key"
            case .privacy: return "hand.raised"
            case .ai: return "sparkles"
            case .extensions: return "puzzlepiece.extension"
            case .keyboard: return "keyboard"
            case .about: return "info.circle"
            case .whatsNew: return "sparkle"
            }
        }
        /// A section by its name in an address or in the settings file,
        /// the old names included: Downloads is in General now, Shortcuts
        /// is Keyboard & Mouse.
        static func named(_ name: String) -> Page? {
            switch name.lowercased() {
            case "downloads": return .general
            case "profiles": return .spaces
            case "shortcuts", "mouse": return .keyboard
            case "whatsnew", "new": return .whatsNew
            case "signins", "sign-ins", "sign ins": return .signIns
            default: return Page(rawValue: name.lowercased())
            }
        }
        /// The rail's three blocks: the browser, your data and tools, About.
        /// The rail's row a page lights: Sign-Ins has none of its own, it is
        /// reached from Spaces & Pins › Spaces › Shared sign-ins.
        var railPage: Page { self == .signIns ? .spaces : self }
        static var blocks: [[Page]] {
            [[.whatsNew, .general, .appearance, .themes, .tabs, .browsing, .spaces],
             [.passwords, .privacy] + (AI.shipped ? [.ai] : []) + [.extensions, .keyboard],
             [.about]]
        }
    }

    private static let rail: CGFloat = 196
    private static let column: CGFloat = OwnPageMetrics.settingsColumn
    private static let width: CGFloat = 720
    private static let height: CGFloat = 540
    /// Where a row's words start, past its icon. What goes under a row's
    /// words (pictures, lists, fields) starts there too.
    static let textInset: CGFloat = 52
    /// A list under a row's words starts this far in, its lines adding
    /// their own 14 to reach textInset.
    static let listInset: CGFloat = textInset - 14

    var body: some View {
        Group {
            if asTab { tabbed } else { card }
        }
        .onChange(of: browser.settingsFind) { _, _ in
            if let tabID, browser.settingsQueries[tabID] == nil, found == nil { query = "" }
            finding = true
        }
        // Find a setting takes the keys as Settings opens, as System
        // Settings' search does: type a setting's name at once (#1611).
        // A turn later, once the tab has taken the window's keys.
        .onAppear {
            if let found { query = found } else if let tabID, let kept = browser.settingsQueries[tabID] { query = kept }
            DispatchQueue.main.async { finding = true }
        }
        .onChange(of: query) { _, words in
            if let tabID { browser.settingsQueries[tabID] = words.isEmpty ? nil : words }
        }
        // Advanced open in a tab stays open when the tab is gone back to,
        // so the place kept in it is still there.
        .onAppear { if let tabID, let kept = browser.settingsAdvanced[tabID] { advancedOpen.formUnion(kept) } }
        .onChange(of: advancedOpen) { _, open in
            if let tabID { browser.settingsAdvanced[tabID] = open.isEmpty ? nil : open }
        }
        .onAppear { if page == .whatsNew { sawNews() } }
        .onChange(of: page) { _, page in if page == .whatsNew { sawNews() } }
    }

    /// Where this tab keeps how far down the section on screen was read:
    /// none for the card or the find field's results.
    private var scrollKey: String? {
        guard asTab, let tabID, !searching else { return nil }
        return SettingsPanel.scrollKey(tab: tabID, page: page)
    }

    static func scrollKey(tab: UUID, page: Page) -> String { "\(tab.uuidString)/\(page.rawValue)" }

    private func sawNews() {
        if worth == nil {
            let ids = WhatsNew.worthALook(prefs)
            worth = ids
            WhatsNew.sawWorth(ids)
        }
        guard newsDot else { return }
        WhatsNew.opened()
        newsDot = false
    }

    /// In a tab of its own (see InternalPages.swift): the sections down the
    /// left, the window's whole height, and the section down the middle of
    /// the rest.
    private var tabbed: some View {
        HStack(spacing: 0) {
            pages
            Rectangle().fill(Palette.hairline).frame(width: 1)
            tabContent
                .padding(.top, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { follow(asked) }
        .onChange(of: asked) { _, asked in follow(asked) }
        .onChange(of: page) { _, page in
            Store.settings.set(page.rawValue, forKey: "settings.page")
            browser.settingsMoved(to: page)
        }
    }

    private func restoreBookmarks() {
        let copies = Backups.bookmarkCopies(of: "bookmarks.json")
        guard !copies.isEmpty else {
            browser.announce("No bookmark backups on this Mac yet")
            return
        }
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 26), pullsDown: false)
        for file in copies {
            let when = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            picker.menu?.addItem(withTitle: when?.formatted(date: .abbreviated, time: .standard) ?? file.lastPathComponent,
                                  action: nil, keyEquivalent: "")
        }
        picker.selectItem(at: 0)
        let alert = NSAlert()
        alert.messageText = "Restore missing bookmarks?"
        alert.informativeText = "Choose a backup on this Mac. Current bookmarks stay. With sync on, restored bookmarks go to your other devices too."
        alert.accessoryView = picker
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, copies.indices.contains(picker.indexOfSelectedItem) else { return }
        do {
            let data = try Data(contentsOf: copies[picker.indexOfSelectedItem])
            let backup = try JSONDecoder().decode([Bookmark].self, from: data)
            let store = Profiles.bookmarks(Profile.personalID)
            let restored = BookmarkSync.join(store.roots, backup)
            let count = Bookmarks.count(restored) - store.count
            store.adopt(restored)
            browser.announce(count == 1 ? "Restored 1 bookmark" : "Restored \(count) bookmarks")
        } catch { browser.announce("Couldn't read that bookmark backup") }
    }

    private func follow(_ asked: String?) {
        guard let asked, let wanted = Page.named(asked), wanted != .ai || AI.shipped, wanted != page else { return }
        if found == nil { query = "" }
        page = wanted
    }

    private var card: some View {
        HStack(spacing: 0) {
            pages
            Rectangle().fill(Palette.hairline).frame(width: 1)
            settingsScroll(columnWidth: .infinity)
        }
        .frame(width: SettingsPanel.width, height: SettingsPanel.height)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 34, y: 12)
        .onChange(of: page) { _, page in Store.settings.set(page.rawValue, forKey: "settings.page") }
    }

    // MARK: - the rail

    private var hits: [SettingsItem] { SettingsIndex.drawnOnce(SettingsIndex.find(query), prefs) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var pages: some View {
        let counts = Dictionary(grouping: hits, by: \.page).mapValues(\.count)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Settings")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 10)
            FindField(text: $query, focus: $finding)
                .padding(.bottom, 10)
            ForEach(Array(Page.blocks.enumerated()), id: \.offset) { index, block in
                if index > 0 {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                }
                ForEach(block) { item in
                    PageRow(page: item, on: !searching && (whiteAt ?? page).railPage == item,
                            under: !searching && (whiteAt ?? page).railPage == item,
                            count: searching ? counts[item] ?? 0 : nil,
                            dot: item == .whatsNew && newsDot) {
                        query = ""
                        page = item
                    }
                    .anchorPreference(key: RowSpots.self, value: .bounds) { [item: $0] }
                }
            }
            Spacer(minLength: 0)
        }
        .backgroundPreferenceValue(RowSpots.self) { spots in
            GeometryReader { geo in
                if let spot = spots[(whiteAt ?? page).railPage] {
                    let frame = geo[spot]
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Palette.ground)
                        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                        // Searching, the counts say where to look: no white.
                        .opacity(searching ? 0 : 1)
                        .animation(Motion.quick, value: searching)
                }
            }
        }
        .onAppear { whiteAt = page }
        // The white sets off, and on the same glide the words it leaves
        // dim as the ones it goes to light.
        .onChange(of: page) { _, page in withAnimation(slide) { whiteAt = page } }
        .padding(8)
        .frame(width: SettingsPanel.rail, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.wash.opacity(0.45), in: Rectangle())
    }

    /// Where each section's row is, for the white to go to.
    private struct RowSpots: PreferenceKey {
        static let defaultValue: [Page: Anchor<CGRect>] = [:]
        static func reduce(value: inout [Page: Anchor<CGRect>], nextValue: () -> [Page: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }

    /// The white's move: the tab column's own glide (Motion.glide), so
    /// the two read as one kind of thing. None with Reduce Motion, and a
    /// plain ease in Low Power Mode.
    private var slide: Animation? { Motion.glide }

    /// Find a setting: the wash, the glass, ⌘F beside it until something
    /// is typed. Escape empties it, and then lets go.
    ///
    /// What is typed is the field's own, so a key redraws the field alone;
    /// the results follow once the keys pause (`settle`), or at once when
    /// it is emptied. Every key redrew the whole of Settings, up to every
    /// row with its control, and the field lagged (idea 1333).
    private struct FindField: View {
        @Binding var text: String
        var focus: FocusState<Bool>.Binding
        @State private var typed = ""
        @State private var pending: Task<Void, Never>?

        /// How long the keys pause before the results follow them.
        static let settle: Duration = .milliseconds(120)

        var body: some View {
            field
                .onAppear { typed = text }
                // Gone before the keys paused (another tab gone to): what
                // was typed is still what Settings keeps (#1655).
                .onDisappear { if typed != text { pending?.cancel(); text = typed } }
                // Emptied or filled from outside (a section picked, a kept query).
                .onChange(of: text) { _, words in
                    guard words != typed else { return }
                    pending?.cancel()
                    typed = words
                }
                .onChange(of: typed) { _, words in
                    pending?.cancel()
                    guard words != text else { return }
                    if words.trimmingCharacters(in: .whitespaces).isEmpty { text = words; return }
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: Self.settle)
                        guard !Task.isCancelled else { return }
                        text = words
                    }
                }
        }

        private var field: some View {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ZStack(alignment: .leading) {
                    if typed.isEmpty {
                        Text("Find a setting").foregroundStyle(Palette.muted.opacity(0.8))
                    }
                    TextField("", text: $typed)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Palette.ink)
                        .focused(focus)
                        // Escape empties it; empty, it lets go of the keys,
                        // for Tab and the arrows to move around Settings.
                        .onExitCommand { if typed.isEmpty { focus.wrappedValue = false } else { typed = "" } }
                        .accessibilityLabel("Find a setting")
                }
                .font(.system(size: 12.5))
                if typed.isEmpty {
                    Text("⌘F")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                } else {
                    Button { typed = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    private struct PageRow: View {
        let page: Page
        let on: Bool
        /// Where the white is, or is going: no grey of the pointer's there,
        /// drawn over it as it comes.
        let under: Bool
        /// While searching: how many rows of this section match.
        let count: Int?
        /// What's New, until it's opened once after an update.
        var dot = false
        let act: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: act) {
                HStack(spacing: 9) {
                    Image(systemName: page.icon)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 16)
                    Text(page.title)
                        .font(.system(size: 13, weight: on ? .medium : .regular))
                    Spacer(minLength: 0)
                    if dot, count == nil {
                        Circle().fill(Palette.ink).frame(width: 6, height: 6)
                            .accessibilityLabel("New")
                    }
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Palette.ground, in: Capsule())
                    }
                }
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.75) : Palette.muted))
                .opacity(count == 0 ? 0.4 : 1)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background {
                    // The white is the rail's, laid under the rows (pages).
                    if hovering && !on && !under {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Palette.hover)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    // MARK: - the page

    private var tabContent: some View {
        GeometryReader { geometry in
            settingsScroll(columnWidth: OwnPageMetrics.settingsWidth(in: geometry.size.width))
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
    }

    private func settingsScroll(columnWidth: CGFloat) -> some View {
        let rowsWide = asTab ? columnWidth : CGFloat.infinity
        let rowAlign: Alignment = .top
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if !searching {
                    Image(systemName: page.icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
                Text(searching ? "Settings matching “\(query.trimmingCharacters(in: .whitespaces))”" : page.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                if !asTab {
                    Door(icon: "xmark", help: "Done   esc") { browser.tuning = false }
                }
            }
            .padding(.bottom, 18)
            .padding(.horizontal, 24)
            .frame(maxWidth: rowsWide)
            .frame(maxWidth: .infinity, alignment: rowAlign)

            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if searching { results } else { section(page) }
                    }
                    .environment(\.ruleInset, 0)
                    .padding(.bottom, 24)
                    // Keep the rows narrow, not the scroll view: the empty
                    // space beside them must receive scrolling too.
                    .padding(.horizontal, 24)
                    .frame(maxWidth: rowsWide)
                    .frame(maxWidth: .infinity, alignment: rowAlign)
                    // A Settings tab gone back to opens as far down as it
                    // was read, its own for each section (not the find
                    // field's results, nor a row gone to from them).
                    .modifier(SettingsScrollKept(browser: browser, key: scrollKey, goingTo: lit != nil))
                }
                .onAppear { if let lit { reader.scrollTo(lit, anchor: .center) } }
            }
            // A page of its own opens at its top. One scroll view kept for
            // them all opened Tabs as far down as General had been read.
            .id(searching ? "found" : page.rawValue)
        }
        .padding(.top, 18)
        .padding(.bottom, 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func section(_ page: Page) -> some View {
        switch page {
        case .about:
            aboutHeader
            groups(of: page)
        case .keyboard:
            groups(of: page)
            GroupBlock(title: "Shortcuts", icon: "command") {
                if let navigation = SettingsIndex.item("keys.singleNavigation") {
                    Card { row(navigation) }
                }
                ShortcutsPage(browser: browser, store: .shared, prefs: prefs)
            }
        case .privacy:
            groups(of: page)
            GroupBlock(title: "Proxy", icon: "network") {
                ProxySettings()
            }
        case .extensions:
            ExtensionsPage(browser: browser)
        case .signIns:
            SharedSignInsSettings(browser: browser, prefs: prefs)
        case .ai:
            if AI.shipped { AISettings(browser: browser, prefs: prefs) }
        case .whatsNew:
            whatsNew
        default:
            groups(of: page)
        }
        // Last on the page, under everything else it has.
        advanced(of: page)
    }

    /// What's New: the last update in a sentence, then the settings it
    /// added or changed, each its live row, and its notable changes with
    /// nothing to set. Every version's notes are a button away.
    @ViewBuilder
    private var whatsNew: some View {
        if let release = news ?? WhatsNew.latest {
            let items = WhatsNew.items(release)
            VStack(alignment: .leading, spacing: 4) {
                Text("Search \(release.version)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text((release.changes == nil ? "" : WhatsNew.summary(release) + ". ")
                     + (release.highlights.isEmpty ? "Everything is already set as it should be: try what you like, at your own pace." : "What changed, and nothing to decide."))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)
            if !release.highlights.isEmpty {
                Card { HighlightList(highlights: release.highlights).padding(14) }
            }
            if !items.isEmpty {
                GroupBlock(title: "New and changed settings", icon: "slider.horizontal.3") {
                    Card { rows(items, searched: true) }
                }
            }
            if !release.lines.isEmpty {
                GroupBlock(title: "Also new", icon: "sparkle") {
                    Card {
                        ForEach(Array(release.lines.enumerated()), id: \.offset) { index, line in
                            if index > 0 { Rule() }
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("•").foregroundStyle(Palette.faint)
                                Text(line)
                                    .foregroundStyle(Palette.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                    }
                }
            }
            let worthRows = (worth ?? []).compactMap(SettingsIndex.item)
            if !worthRows.isEmpty {
                GroupBlock(title: "Worth a look", icon: "hand.thumbsup") {
                    Card { rows(worthRows, searched: true) }
                }
            }
            HStack {
                Spacer()
                Pill("Every version's notes…") { browser.show(InternalPage(.notes)) }
            }
        }
    }

    private func groups(of page: Page) -> some View {
        ForEach(SettingsIndex.groups(of: page).filter { !SettingsIndex.items(in: $0.id).isEmpty }) { group in
            GroupBlock(title: group.title, icon: group.icon) {
                Card { rows(SettingsIndex.items(in: group.id).filter(shown), searched: false) }
            }
        }
    }

    /// The page's rare switches, folded under one line at its foot (idea
    /// 1259). Open, they are rows like any other; dependent ones show only
    /// while they count, as elsewhere.
    @ViewBuilder
    private func advanced(of page: Page) -> some View {
        let all = SettingsIndex.advanced(of: page)
        let earlier = page == .general ? earlier : []
        if !all.isEmpty || !earlier.isEmpty {
            let open = advancedOpen.contains(page)
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(Motion.quick) {
                        if open { advancedOpen.remove(page) } else { advancedOpen.insert(page) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(open ? 90 : 0))
                        Text("ADVANCED")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.5)
                        Text("\(all.filter(shown).count + earlier.count)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }
                    .foregroundStyle(Palette.ink.opacity(0.62))
                    .padding(.leading, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? "Hide advanced settings" : "Show advanced settings")
                if open {
                    Card { rows(all.filter(shown), searched: false) }
                        .transition(.opacity)
                    if !earlier.isEmpty {
                        earlierChoices(earlier)
                            .padding(.top, 10)
                            .transition(.opacity)
                    }
                }
            }
        }
    }

    private func earlierChoices(_ switches: [Retired.Switch]) -> some View {
        EarlierChoices(switches: switches, prefs: prefs, lit: lit)
    }

    /// Earlier choices whose title or the group's own words hold the words
    /// typed, for the find field.
    private var earlierHits: [Retired.Switch] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        return earlier.filter { item in
            let text = (item.title + " your earlier choices advanced retired old").lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    /// Goes to a row from a find result: its page, Advanced opened if it is
    /// there, and the row it is drawn in lit.
    private func go(to item: SettingsItem?) {
        guard let item else { return }
        page = item.page
        if item.advanced { advancedOpen.insert(item.page) }
        lit = item.findOnly ? nil : (item.within ?? item.id)
    }

    /// In its section, a dependent row is there only while it counts.
    private func shown(_ item: SettingsItem) -> Bool {
        SettingsIndex.applies(item, prefs) || SettingsIndex.staysDimmed.contains(item.id)
    }

    private func rows(_ items: [SettingsItem], searched: Bool) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            if index > 0 { Rule() }
            row(item)
            after(item, searched: searched)
        }
    }

    private func row(_ item: SettingsItem) -> some View {
        let counts = SettingsIndex.applies(item, prefs)
        // The switch that swaps ⌘1–⌘9 and ⌃1–⌃9 names both as they were.
        let relabel: (String) -> String = item.id == "spaces.commandNumbers" ? { $0 } : shortcuts.relabel
        // A row with a switch of its own keeps it on the right, and its
        // lines that count go under it (Roomier tabs › Bigger pinned
        // squares, idea 1484).
        let under = item.hasOwnControl ? SettingsIndex.lines(of: item.id).filter(shown) : []
        return VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                icon: item.icon,
                title: relabel(title(of: item)),
                detail: relabel(counts ? detail(of: item) : SettingsIndex.needs(item, prefs)),
                more: counts ? item.more.map(relabel) : nil,
                wide: item.kind == .wide,
                lit: lit == item.id
            ) {
                control(item)
            }
            if !under.isEmpty {
                lines(of: item)
                    .padding(.leading, 52)
                    .padding(.trailing, 14)
                    .padding(.bottom, 10)
            }
        }
        .disabled(!counts)
        .opacity(counts ? 1 : 0.5)
        .id(item.id)
    }

    // MARK: - found

    @ViewBuilder
    private var results: some View {
        let all = hits
        let mine = earlierHits
        if all.isEmpty && mine.isEmpty {
            Card { Nothing("No setting called that. Try other words, like dark, tabs or video") }
        }
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    query = ""
                    page = .general
                    advancedOpen.insert(.general)
                    lit = "earlier." + (mine.first?.key ?? "")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.quick) { lit = nil } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 10.5, weight: .medium))
                        Text("General  ›  Your earlier choices".uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.4)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).opacity(0.6)
                    }
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open General at Your earlier choices")
                earlierChoices(mine)
            }
        }
        // What is always there and has nothing to set comes apart, after
        // the settings: among them its row with no switch read as a setting
        // gone missing (idea 483).
        let found = all.filter { $0.kind != .note }
        let always = all.filter { $0.kind == .note }
        let byGroup = Dictionary(grouping: found, by: \.group)
        ForEach(SettingsIndex.groups.filter { byGroup[$0.id] != nil }) { group in
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    let first = byGroup[group.id]?.first
                    query = ""
                    page = group.page
                    go(to: first)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.quick) { lit = nil } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.icon).font(.system(size: 10.5, weight: .medium))
                        Text("\(group.page.title)  ›  \(group.title)".uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.4)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).opacity(0.6)
                    }
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(group.page.title) at \(group.title)")
                Card { rows(byGroup[group.id] ?? [], searched: true) }
            }
        }
        if !always.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 10.5, weight: .medium))
                    Text("Always on, nothing to set".uppercased())
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.4)
                }
                .foregroundStyle(Palette.muted)
                .padding(.leading, 2)
                Card { rows(always, searched: true) }
            }
        }
    }

    // MARK: - words that change

    private func title(of item: SettingsItem) -> String {
        switch item.id {
        case "updates.version": return versionTitle
        // ⌃ while it picks the tabs (Settings › Spaces & Pins).
        case "tabs.shortcuts" where prefs.usesSpaces && prefs.spacesOnCommand: return "Show tab numbers while ⌃ is held"
        // A line shows no detail: say it in the title, where it is read.
        case "pins.meetings" where meetingsDenied: return "Next meeting on calendar pins: Calendars access is off in System Settings › Privacy & Security"
        default: return item.title
        }
    }

    @State private var choosingCalendars = false

    /// On, but macOS no longer lets Search read Calendars (revoked since). Reading the status doesn't ask.
    private var meetingsDenied: Bool { prefs.showsMeetingCountdown && !MeetingClock.allowed }

    private func detail(of item: SettingsItem) -> String {
        switch item.id {
        case "general.default":
            return isDefault ? "Search is the default browser on this Mac" : item.detail
        case "mail.default":
            if mailDefault { return "Email links from other apps open here" }
            return mailHandler.map { "Email links from other apps go to \($0) now" } ?? item.detail
        case "downloads.folder":
            return profiles.several ? "Each profile's folder" : shortPath(prefs.downloads)
        case "sync": return sync.on ? sync.summary : item.detail
        case "icloud":
            // Which profile goes up, with more than one (idea 1330): only
            // Personal's tabs, pins and bookmarks reach the iPhone.
            let summary = icloud.summary(otherwise: item.detail)
            let front = Browsers.front.flatMap { $0.isPopup ? nil : $0 }
            let line = icloud.on && icloud.available
                ? ICloudSync.profileLine(several: Profiles.shared.several,
                                         name: Profiles.shared.profile(Profile.personalID).name,
                                         elsewhere: front.map { $0.profileID != Profile.personalID } ?? false)
                : nil
            return line.map { summary + "\n" + $0 } ?? summary
        case "search.engine": return searchDetail
        case "search.shift": return shiftDetail
        case "search.suggest": return suggestDetail
        case "search.keywords": return keywordDetail
        case "passwords.save": return savingDetail
        case "passkeys":
            return !prefs.passkeysPossible
                ? "Needs an Apple entitlement this build doesn't have"
                : Passkeys.access == .denied
                ? "macOS was told no: System Settings › Privacy & Security › Passkeys"
                : item.detail
        case "pins.meetings" where meetingsDenied: return "Calendars access is off in System Settings › Privacy & Security"
        case "shield": return shield.trouble ?? item.detail
        case "updates.version": return versionDetail
        case "arc.import": return arcHere ? item.detail : "Arc isn't on this Mac. Bring Things Over can read an export"
        case SpotifyPlayer.settingKey:
            // Denied once in macOS's question: say where to allow it again.
            return prefs.showsSpotifyPlayer && spotify.permission == .denied
                ? "macOS didn't allow it: System Settings › Privacy & Security › Automation"
                : item.detail
        default: return item.detail
        }
    }

    private var arcHere: Bool { FileManager.default.fileExists(atPath: Arc.file.path) }

    // MARK: - controls

    @ViewBuilder
    private func control(_ item: SettingsItem) -> some View {
        // Always there now, with nothing to set: what the find field says.
        if item.kind == .note {
            Always()
        } else if !item.hasOwnControl, !SettingsIndex.lines(of: item.id).isEmpty {
            lines(of: item)
        } else {
            pageControl(item)
        }
    }

    /// A row of several lines: each its title and its own control, as its
    /// row had them before they were put together. Only the lines that count
    /// as things are set.
    private func lines(of row: SettingsItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SettingsIndex.lines(of: row.id).filter(shown)) { line in
                if line.kind == .wide {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(shortcuts.relabel(title(of: line))).font(.system(size: 12)).foregroundStyle(Palette.ink)
                        pageControl(line)
                    }
                } else {
                    HStack(spacing: 10) {
                        Text(line.id == "spaces.commandNumbers" ? title(of: line) : shortcuts.relabel(title(of: line)))
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.ink)
                            .help(line.detail)
                        Spacer(minLength: 8)
                        pageControl(line)
                    }
                    .id(line.id)
                }
            }
        }
    }

    @ViewBuilder
    private func pageControl(_ item: SettingsItem) -> some View {
        switch item.page {
        case .general: generalControl(item.id)
        case .appearance: appearanceControl(item.id)
        case .themes: ThemesPage(prefs: prefs)
        case .tabs: tabsControl(item.id)
        case .browsing: browsingControl(item.id)
        case .spaces: spacesControl(item.id)
        case .passwords, .privacy: keptControl(item.id)
        case .keyboard, .about: otherControl(item.id)
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func generalControl(_ id: String) -> some View {
        switch id {
        case "general.default":
            if isDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                Pill("Make default", filled: true) {
                    Links.becomeDefault { worked in
                        isDefault = Links.isDefault
                        browser.announce(worked && isDefault ? "Links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "mail.webmail":
            Picker("", selection: $prefs.webmail) {
                ForEach(Webmail.allCases) { mail in
                    Text(mail.title).tag(mail)
                    if mail == .none { Divider() }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "mail.default":
            if mailDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                // Only ever from this click: macOS asks to confirm.
                Pill("Make default", filled: true) {
                    Mail.becomeDefault { worked in
                        mailDefault = Mail.isDefault
                        mailHandler = Mail.handlerName
                        browser.announce(worked && mailDefault ? "Email links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "general.import":
            // Coming from another browser, now or any time later: the same
            // page as File › Bring Things Over… and the Welcome's.
            Pill("Bring Things Over…") { browser.lead(to: InternalPage(.importing)) }
        case "general.settingsFile":
            HStack(spacing: 8) {
                Pill("Export…") { browser.exportSettings() }
                Pill("Import…") { browser.importSettings() }
            }
        case "general.exportSpaces":
            Pill("Export Spaces…") { browser.exportSpaces() }
        case "general.exportBookmarks":
            Pill("Export Bookmarks…") { browser.exportBookmarks() }
        case "sync":
            // On asks for the folder first; cancelled, it stays off. With
            // Sync with iCloud too, this Mac bridges the two (ICloudSync).
            Switch(on: Binding(get: { sync.on }, set: { $0 ? sync.choose() : sync.turnOff() }))
        case "handoff": Switch(on: $prefs.handoff)
        case "icloud":
            if browser.profileID == Profile.personalID, !Backups.bookmarkCopies(of: "bookmarks.json").isEmpty {
                Pill("Restore Bookmarks…") { restoreBookmarks() }
            }
            // Off limits in a build not signed for iCloud.
            let locked = !icloud.on && !icloud.available
            Switch(on: Binding(get: { icloud.on }, set: { $0 ? icloud.turnOn() : icloud.turnOff() }))
                .disabled(locked)
                .opacity(locked ? 0.4 : 1)
        case "icloud.erase":
            Pill("Delete…") {
                let alert = NSAlert()
                alert.messageText = "Delete Search's data from iCloud?"
                alert.informativeText = "Open tabs, pins, spaces, bookmarks and settings leave iCloud for every device. What is on each device stays. Sync with iCloud turns off here and on your other devices."
                alert.addButton(withTitle: "Delete")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn { icloud.erase() }
            }
        case "quit.confirm": Switch(on: $prefs.confirmsQuit)
        case "markdown.local": Switch(on: $prefs.localMarkdown)
        case "downloads.folder":
            // With several profiles, each has its own line under the row.
            if !profiles.several {
                Pill("Change…") { chooseFolder(from: prefs.downloads).map { prefs.downloads = $0 } }
            }
        case "downloads.ask": Switch(on: $prefs.asksWhereToSave)
        case "downloads.rememberFolder": Switch(on: $prefs.remembersDownloadFolder)
        case "downloads.twice": Switch(on: $prefs.warnsDownloadingTwice)
        case "downloads.button": Switch(on: $prefs.alwaysShowsDownloads)
        case "downloads.icons": Switch(on: $prefs.downloadIcons)
        case "downloads.speed": Switch(on: $prefs.showsDownloadSpeed)
        case "downloads.screenshots": ScreenshotsSwitch(prefs: prefs)
        case "downloads.open":
            Picker("Open Downloads", selection: $prefs.downloadsOpening) {
                ForEach(DownloadsOpening.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func appearanceControl(_ id: String) -> some View {
        switch id {
        case "look":
            Pictures(options: Look.allCases.map { look in
                (look, look == .system ? "Auto" : look.title, AnyView(LookPicture(look: look)))
            }, selection: $prefs.look)
        case "pages.dusk": Switch(on: $prefs.darkensPages)
        case "inspector.chrome": Switch(on: $prefs.inspectorChrome)
        case "inspector.dark": Switch(on: $prefs.inspectorDark)
        case "tabs.layout":
            Pictures(options: TabsLayout.allCases.map { ($0, $0.title, AnyView(LayoutPicture(layout: $0))) },
                     selection: Binding(
                        get: { prefs.tabsLayout },
                        set: { layout in
                            if layout == prefs.tabsLayout {
                                Browser.showTabs(sideHides: prefs.sideHides, sidebar: prefs.sidebar)
                            }
                            withAnimation(Motion.glide) { prefs.tabsLayout = layout }
                        }
                     ))
        case "sidebar.hides": Switch(on: $prefs.sideHides)
        case "sidebar.slides": Switch(on: $prefs.slidesColumn)
        case "sidebar.liveReflow": Switch(on: $prefs.liveReflow)
        case "sidebar.expandPlayers": Switch(on: $prefs.expandPlayers)
        case SpotifyPlayer.settingKey: Switch(on: $prefs.showsSpotifyPlayer)
        case SpotifyRowStyle.key:
            Segmented(options: SpotifyRowStyle.allCases.map { ($0, $0.title) }, selection: $prefs.spotifyRowStyle)
        case "sidebar.foldIcons": Switch(on: $prefs.foldsToIcons)
        case "sidebar.icons.pills": Switch(on: $prefs.openedIconPills)
        case "sidebar.icons.crossMiddle": Switch(on: $prefs.iconCrossInMiddle)
        case "sidebar.icons.crossEvery": Switch(on: $prefs.iconCrossOnEvery)
        case "sidebar.foldStays": Switch(on: $prefs.foldStaysPut)
        case "fold.saysOpenedBehind": Switch(on: $prefs.saysOpenedBehind)
        case "layout.cards":
            Pictures(options: [(true, "As a card", AnyView(CardPicture(card: true))),
                               (false, "Edge to edge", AnyView(CardPicture(card: false)))],
                     selection: Binding(
                        get: { prefs.cards },
                        set: { on in withAnimation(Motion.glide) { prefs.cards = on } }
                     ))
        case "layout.cardsFullScreen": Switch(on: $prefs.cardsInFullScreen)
        case "sidebar.floating": Switch(on: $prefs.floatingColumn)
        case "window.lightsFullScreen": Switch(on: $prefs.lightsInFullScreen)
        case "window.menuBarOver": Switch(on: $prefs.menuBarOverPage)
        case "window.squareFolded": Switch(on: $prefs.squareFolded)
        case "address.shown": Switch(on: $prefs.addressLine)
        case "address.siteOnly": Switch(on: $prefs.siteOnlyAddress)
        case "address.pageColour": Switch(on: $prefs.pageColourAddress)
        case "address.paneToolbars": Switch(on: $prefs.paneToolbars)
        case "address.panelBeside": Switch(on: $prefs.panelToolbarBeside)
        case "address.lights": Switch(on: $prefs.lightsAtLeft)
        case "address.panelToolbar": Switch(on: $prefs.panelToolbar)
        case "address.floatingOnCommand": Switch(on: $prefs.floatingAddressOnCommand)
        case "address.floatingOnClick": Switch(on: $prefs.floatingAddressOnClick)
        case "fold.loadingLine": Switch(on: $prefs.showsLoadingLine)
        case "scrollbars.fade": Switch(on: $prefs.scrollbarsFade)
        case "address.width": Segmented(options: AddressWidth.allCases.map { ($0, $0.title) }, selection: $prefs.addressWidth)
        case "address.place": Segmented(options: AddressPlace.allCases.map { ($0, $0.title) },
                                        selection: Binding(get: { prefs.addressPlace },
                                                           set: { place in withAnimation(Motion.glide) { prefs.addressPlace = place } }))
        case "window.glass": Switch(on: $prefs.glass)
        case "window.glass.pages": Switch(on: $prefs.glassPages)
        case "window.glass.dark": PercentSlider(value: $prefs.glassDark)
        case "window.glass.style": Segmented(options: GlassStyle.allCases.map { ($0, $0.title) }, selection: $prefs.glassStyle)
        case "window.glass.clear": Slider(value: $prefs.glassClear, in: 0...1).controlSize(.small).frame(width: 160)
        case "window.glass.grain": Slider(value: $prefs.glassGrain, in: 0...1).controlSize(.small).frame(width: 160)
        case "toolbar.left": Switch(on: $prefs.navigationLeft)
        case "tabs.compact":
            Switch(on: Binding(
                get: { prefs.compactStrip },
                set: { on in withAnimation(Motion.glide) { prefs.compactStrip = on } }
            ))
        case "tabs.liquid": Switch(on: $prefs.liquidTabs)
        case "tabs.liquid.pins": Switch(on: $prefs.liquidPins)
        case "sidebar.roomy":
            Switch(on: Binding(
                get: { prefs.roomyTabs },
                set: { on in withAnimation(Motion.glide) { prefs.roomyTabs = on } }
            ))
        case "sidebar.roomy.squares":
            Switch(on: Binding(
                get: { prefs.roomySquares },
                set: { on in withAnimation(Motion.glide) { prefs.roomySquares = on } }
            ))
        case "pins.corner":
            Segmented(options: PinCorner.allCases.map { ($0, $0.title) },
                      selection: Binding(get: { prefs.pinCorner },
                                         set: { corner in withAnimation(Motion.quick) { prefs.pinCorner = corner } }))
        case "pins.size":
            Segmented(options: PinSize.allCases.map { ($0, $0.title) },
                      selection: Binding(get: { prefs.pinSize },
                                         set: { size in withAnimation(Motion.quick) { prefs.pinSize = size } }))
        case "sidebar.foldButton": Switch(on: $prefs.foldButton)
        case "sidebar.arc":
            Switch(on: Binding(
                get: { prefs.arcSidebar },
                set: { on in withAnimation(Motion.glide) { prefs.arcSidebar = on } }
            ))
        case "sidebar.narrowIcons":
            Switch(on: Binding(
                get: { prefs.narrowsToIcons },
                set: { on in withAnimation(Motion.glide) { prefs.narrowsToIcons = on; if !on { prefs.narrowed = false } } }
            ))
        case "sidebar.narrowIcons.helm":
            Switch(on: Binding(
                get: { prefs.stripHelm },
                set: { on in withAnimation(Motion.glide) { prefs.stripHelm = on } }
            ))
        case "sidebar.doorsUp":
            Switch(on: Binding(
                get: { prefs.doorsUp },
                set: { on in withAnimation(Motion.glide) { prefs.doorsUp = on } }
            ))
        case "sidebar.still": Switch(on: $prefs.columnStill)
        case "sidebar.evenHelm":
            Switch(on: Binding(
                get: { prefs.evenHelm },
                set: { on in withAnimation(Motion.glide) { prefs.evenHelm = on } }
            ))
        case "extensions.atAddress":
            Switch(on: Binding(
                get: { prefs.extensionsAtAddress },
                set: { on in withAnimation(Motion.glide) { prefs.extensionsAtAddress = on } }
            ))
        case "extensions.atTop":
            Switch(on: Binding(
                get: { prefs.extensionsAtTop },
                set: { on in withAnimation(Motion.glide) { prefs.extensionsAtTop = on } }
            ))
        case "helm.shown":
            Ticks(items: [("Back", Binding(get: { !prefs.hidesBack }, set: { on in withAnimation(Motion.glide) { prefs.hidesBack = !on } })),
                          ("Forward", Binding(get: { !prefs.hidesForward }, set: { on in withAnimation(Motion.glide) { prefs.hidesForward = !on } })),
                          ("Reload", Binding(get: { !prefs.hidesReload }, set: { on in withAnimation(Motion.glide) { prefs.hidesReload = !on } }))])
        case "foot.shown":
            Ticks(items: [("New tab", Binding(get: { !prefs.hidesNewTabRow }, set: { on in withAnimation(Motion.glide) { prefs.hidesNewTabRow = !on } })),
                          ("Extensions", Binding(get: { !prefs.hidesExtensionsDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesExtensionsDoor = !on } })),
                          ("Bookmarks", Binding(get: { prefs.bookmarkDoorShown }, set: { on in withAnimation(Motion.glide) { prefs.hidesBookmarksDoor = !on } })),
                          ("History", Binding(get: { prefs.historyDoorShown }, set: { on in withAnimation(Motion.glide) { prefs.showsHistoryDoor = on } })),
                          ("Profile", Binding(get: { !prefs.hidesProfileDoor }, set: { on in withAnimation(Motion.glide) { prefs.hidesProfileDoor = !on } }))],
                  held: Set((prefs.inColumn(.bookmarks) ? ["Bookmarks"] : []) + (prefs.inColumn(.history) ? ["History"] : [])))
        case "glyph": Segmented(options: Glyph.allCases.map { ($0, $0.title) }, selection: $prefs.glyph)
        case "tabs.highContrast": Switch(on: $prefs.highContrastText)
        case "bookmarks.bar": Switch(on: $prefs.bookmarksBar)
        case "bookmarks.iconsOnly": Switch(on: $prefs.bookmarksIconsOnly)
        case "bookmarks.newTabOnly": Switch(on: $prefs.bookmarksNewTabOnly)
        case "bookmarks.side":
            Switch(on: Binding(
                get: { prefs.bookmarksInSidebar },
                set: { on in withAnimation(Motion.glide) { prefs.bookmarksInSidebar = on } }
            ))
        case "sidebar.icons.bookmarks": Switch(on: $prefs.iconBookmarks)
        case "bookmarks.side.reuse": Switch(on: $prefs.sideBookmarksReuse)
        case "bookmarks.open": BookmarksOpeningPicker(prefs: prefs)
        case "history.open": HistoryOpeningPicker(prefs: prefs)
        case "motion.instant": Switch(on: $prefs.instantMotion)
        case "motion.downloads": Switch(on: $prefs.animatesDownloads)
        case "motion.snappySpaces": Switch(on: $prefs.snappySpaces)
        case "note.split": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func tabsControl(_ id: String) -> some View {
        switch id {
        case "tabs.newPlace":
            Picker("New tab position", selection: $prefs.newTabPlace) {
                Text("After current").tag(NewTabPlace.next)
                Text(prefs.sidebar ? "Top" : "Leftmost").tag(NewTabPlace.top)
                Text(prefs.sidebar ? "Bottom" : "Rightmost").tag(NewTabPlace.end)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.newRowTop":
            Switch(on: Binding(
                get: { prefs.newTabRowOnTop },
                set: { on in withAnimation(Motion.glide) { prefs.newTabRowOnTop = on } }
            ))
        case "tabs.privateWindow": Switch(on: $prefs.privateTabsInSeparateWindow)
        case "tabs.newPrivate": Switch(on: $prefs.newTabsArePrivate)
        case "tabs.newEveryTime": Switch(on: $prefs.newTabEveryTime)
        case "tabs.newAfterCurrent": Switch(on: $prefs.newTabAfterCurrent)
        case "tabs.groupCommandLinks": Switch(on: $prefs.groupsCommandLinks)
        case "tabs.keepWindow": Switch(on: $prefs.keepWindowAfterLast)
        case "tabs.closeWindowWithPage": Switch(on: $prefs.closesWindowWithLastPage)
        case "tabs.closeUnderField": Switch(on: $prefs.closeUnderField)
        case "tabs.closeGroupedTabs": Switch(on: $prefs.closesGroupedTabs)
        case "tabs.closeGoesBack": Switch(on: $prefs.closeGoesBack)
        case "tabs.closeAfterApp": Switch(on: $prefs.closesLeftoverTabs)
        case "home.tiles": Switch(on: $prefs.homeTiles)
        case "tabs.switcherBehindFirst": Switch(on: $prefs.switcherBehindFirst)
        case "tabs.switcherLeavesOutPins": Switch(on: $prefs.switcherLeavesOutPins)
        case "tabs.numberStays": Switch(on: $prefs.tabNumberStays)
        case "tabs.keysLeaveOutPins":
            Picker("Pins counted by tab shortcuts", selection: $prefs.tabKeyPins) {
                Text("All pinned tabs").tag(TabKeyPins.all)
                Text("Pinned squares only").tag(TabKeyPins.squares)
                Text("No pinned tabs").tag(TabKeyPins.none)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.outPinless": Switch(on: $prefs.tabsOutPinless)
        case "tabs.mirror": Switch(on: $prefs.mirrorsTabs)
        case "tabs.livePages": Switch(on: $prefs.movesLivePages)
        case "tabs.lazy": Switch(on: $prefs.lazyTabs)
        case "tabs.sleep":
            VStack(alignment: .leading, spacing: 7) {
                Segmented(options: SleepChoice.allCases.map { ($0, $0.title) }, selection: $prefs.sleepChoice, wide: true)
                    .frame(maxWidth: 340)
                Text(prefs.sleepChoice.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
        case "tabs.sleep.dim": Switch(on: $prefs.dimsSleepingTabs)
        case "tabs.sleep.dimWaitingPins": Switch(on: $prefs.dimsWaitingPins)
        case "tabs.keepAwakeRing": Switch(on: $prefs.ringsKeptAwakeTabs)
        case PageLimit.key: PageLimitPicker(prefs: prefs)
        case "tabs.sleep.selfSaving": Switch(on: $prefs.sleepsSelfSaving)
        case "panel.keeps": Switch(on: $prefs.keepsPanelSite)
        case "pins.colours": Switch(on: $prefs.pinColours)
        case "tabs.memory": Switch(on: $prefs.showsTabMemory)
        case "tabs.pullRequestStatus": Switch(on: $prefs.showsPullRequestStatus)
        case "tabs.close.after":
            Picker("", selection: $prefs.tabLife) {
                ForEach(TabLife.allCases) { life in
                    Text(life.title).tag(life)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "tabs.shortcuts": Switch(on: $prefs.showsTabShortcuts)
        case "tabs.groupColourBelow": Switch(on: $prefs.showsGroupColourBelowTabs)
        case "tabs.copySelectedAddresses": Switch(on: $prefs.copiesSelectedTabAddresses)
        case "tabs.address":
            Switch(on: Binding(
                get: { prefs.showsAddress },
                set: { on in withAnimation(Motion.glide) { prefs.showsAddress = on } }
            ))
        case "tabs.clickKeepsName": Switch(on: $prefs.tabClickKeepsName)
        case "tabs.clickRenames": Switch(on: $prefs.tabClickRenames)
        case "tabs.doubleClickTitleBar": Switch(on: $prefs.tabRowDoubleClickLikeTitleBar)
        case "tabs.clearKeepsFront": Switch(on: $prefs.clearKeepsFront)
        case "tabs.tidy": Switch(on: $prefs.tidiesTitles)
        case "note.groups", "note.awake": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func browsingControl(_ id: String) -> some View {
        switch id {
        case "search.engine":
            Picker("", selection: $prefs.engine) {
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "search.shift":
            Picker("", selection: $prefs.shiftEngine) {
                Text("Off").tag(Engine?.none)
                Divider()
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(Engine?.some(engine))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "search.suggest": Switch(on: $prefs.engineSuggests)
        case "field.top": Switch(on: $prefs.returnTakesTop)
        case "search.keywords":
            if draft == nil {
                Pill("Add") { draft = Keyword() }
            } else {
                HStack(spacing: 6) {
                    Pill("Cancel") { draft = nil }
                    Pill("Save", filled: true) { saveDraft() }
                        .disabled(draftProblem != nil)
                        .opacity(draftProblem == nil ? 1 : 0.4)
                }
            }
        case "links.little": ExternalLinkDestination(little: $prefs.littleLinks, usesSpaces: prefs.usesSpaces)
        case "links.little.tabs": Switch(on: $prefs.linksFindTabs)
        case "float.style": Segmented(options: FloatStyle.allCases.map { ($0, $0.title) }, selection: $prefs.floatStyle)
        case YouTubePiPSkip.key: Switch(on: $prefs.floatYouTubeSkipAd)
        case ScrolledPast.key: Switch(on: $prefs.floatsScrolled)
        case "float.own":
            Segmented(options: FloatOwn.allCases.map { ($0, $0.title) }, selection: $prefs.floatOwn, wide: true)
                .frame(maxWidth: 340)
        case "media.click":
            Picker("Auto-play", selection: $prefs.autoplay) {
                ForEach(AutoplayChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case Preferences.smoothSpeedKey: Switch(on: $prefs.smoothSpeed)
        case "fullscreen.escapeTwice": Switch(on: $prefs.escapeTwice)
        case "fullscreen.keepsWindow": Switch(on: $prefs.keepsWindow)
        case InWindowFullScreen.key:
            if InWindowFullScreen.available { Switch(on: $prefs.fullScreenInWindow) }
            else { Text("Unavailable on this Mac").foregroundStyle(Palette.muted) }
        case "translate.target":
            if PageTranslator.available { TranslateTargetPicker(prefs: prefs) }
            else { Text("Requires macOS 15").foregroundStyle(Palette.muted) }
        case "translate.automatic":
            if PageTranslator.available { AutomaticTranslationControl(prefs: prefs) }
            else { Text("Requires macOS 15").foregroundStyle(Palette.muted) }
        case "pageZoom":
            // The number itself takes it back to 100%.
            Steps(stops: Preferences.zooms, value: $prefs.pageZoom, home: 1) { "\(Int(($0 * 100).rounded()))%" }
        case "pages.120": Segmented(options: FastPages.allCases.map { ($0, $0.title) }, selection: $prefs.fastPages)
        case "sites.styles": SiteStylesControl(prefs: prefs)
        case "sites.scripts": UserScriptsControl(prefs: prefs)
        case "find.center": Switch(on: $prefs.findCenters)
        case "pages.capture.copyOnly": Switch(on: $prefs.copiesCapturesOnly)
        case "hiding.shapes": Switch(on: $prefs.hidingShapes)
        case "autocorrect": Switch(on: $prefs.autocorrect)
        case "inlinePredictions": Switch(on: $prefs.inlinePredictions)
        case "note.panel", "note.translate", "note.sitesearch", "note.links", "note.flick": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func spacesControl(_ id: String) -> some View {
        switch id {
        case "arc.setup":
            if likeArc.undoable(prefs) {
                Pill("Undo") {
                    withAnimation(Motion.glide) { likeArc.undo(prefs) }
                    browser.announce("Put back as it was")
                }
            } else if prefs.looksLikeArc {
                Always(text: "Set up")
            } else {
                Pill("Set Up", filled: true) { setUpLikeArc() }
            }
        case "arc.import":
            Pill("Bring Over…") { browser.lead(to: InternalPage(.importing, "Arc")) }
                .disabled(!arcHere)
                .opacity(arcHere ? 1 : 0.4)
        case "spaces": Switch(on: $prefs.usesSpaces)
        case "signins.manage": Pill("Choose…") { query = ""; page = .signIns }
        case "spaces.commandNumbers": Switch(on: $prefs.spacesOnCommand)
        case "profiles": Pill("New Profile…") { ProfileMenu.askNew() }
        case "profiles.extensions": Switch(on: $prefs.profileExtensions)
        case "profiles.oneWindow": Switch(on: $prefs.profilesInOneWindow)
        case "spaces.links": Switch(on: $prefs.sendsLinksToSpaces)
        case "spaces.links.bookmarks": Switch(on: $prefs.sendsBookmarksToSpaces)
        case "spaces.buttons": Switch(on: $prefs.spaceButtons)
        case "spaces.dots": Switch(on: $prefs.spaceDots)
        case "spaces.plus": Switch(on: $prefs.spacePlus)
        case "spaces.buttons.everyProfile": Switch(on: $prefs.spaceButtonsEveryProfile)
        case "spaces.heading": Switch(on: $prefs.spaceHeading)
        case "spaces.collapse": Switch(on: $prefs.collapseSpacePins)
        case "spaces.wrap": Switch(on: $prefs.wrapSpaces)
        case "spaces.spread": Switch(on: $prefs.spreadDoor)
        case "spaces.spreadPages": Switch(on: $prefs.spreadPages)
        case "links.ask": Switch(on: $prefs.asksSpaceForLinks)
        case "pins.sameTab": Switch(on: $prefs.pinsSameTab)
        case "pins.list": Switch(on: $prefs.listsPins)
        // Turned on, macOS is asked whether Search may read Calendars; a no
        // leaves it off and says why.
        case "pins.meetings":
            HStack(spacing: 10) {
                // Every calendar counts until some are chosen off.
                Pill("Choose…") { choosingCalendars = true }
                    .disabled(!prefs.showsMeetingCountdown || !MeetingClock.allowed)
                    .opacity(prefs.showsMeetingCountdown && MeetingClock.allowed ? 1 : 0.4)
                Switch(on: Binding(get: { prefs.showsMeetingCountdown }, set: { on in
                    guard on else { prefs.showsMeetingCountdown = false; return }
                    Task { @MainActor in
                        guard await MeetingClock.shared.ask() else {
                            browser.announce("Search may not read Calendars: System Settings › Privacy & Security › Calendars")
                            return
                        }
                        prefs.showsMeetingCountdown = true
                    }
                }))
            }
            .sheet(isPresented: $choosingCalendars) { MeetingCalendarsSheet(prefs: prefs) }
        case "pins.listedTiles": Switch(on: $prefs.listedPinsTiles)
        case "tabs.horizontalPinFolders": Switch(on: $prefs.horizontalPinFolders)
        case "pins.folderPeek": Switch(on: $prefs.pinFolderPeek)
        case "tabs.preview": Switch(on: $prefs.tabPreviews)
        case "pins.folderKeepsOpen": FolderKeepsPicker(prefs: prefs)
        case "pins.slash": Switch(on: $prefs.pinSlash)
        case "pins.commandNewTab": Switch(on: $prefs.pinCommandOpensTab)
        case "pins.linksNewTab": Switch(on: $prefs.pinLinksOpenTabs)
        case "pins.crossDeletes": Switch(on: $prefs.pinCrossDeletes)
        case "newtab.floating": Switch(on: $prefs.floatingNewTab)
        case "field.window": Switch(on: $prefs.fieldOnWindow)
        case "newtab.high": Switch(on: $prefs.newTabFieldHigh)
        case "newtab.arc": Switch(on: $prefs.arcTabPopup)
        case "field.bookmarksAfter": Switch(on: $prefs.bookmarksAfterHistory)
        case "field.rowKeys": Switch(on: $prefs.rowKeys)
        case "news.note": Switch(on: $prefs.updateNote)
        case "start.fresh":
            Picker("", selection: $prefs.startupMode) {
                Text("Continue where you left off").tag(Preferences.StartupMode.continueLast)
                Text("Open a New Tab page").tag(Preferences.StartupMode.newTab)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "note.sharedpins", "note.pinback": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func keptControl(_ id: String) -> some View {
        switch id {
        case "passwords.open": Pill("Open…") { browser.lead(to: InternalPage(.passwords)) }
        case "passwords.save": Switch(on: $prefs.savesPasswords)
        case "passwords.generate": Switch(on: $prefs.generatesPasswords)
        case "passwords.fill": Switch(on: $prefs.fillsPasswords)
        case "passwords.messages": Switch(on: $prefs.offersMessageCodes)
        case "passwords.fill.prove": Switch(on: $prefs.asksBeforeFilling)
        case "passkeys": Switch(on: $prefs.passkeys)
        case "passwords.apple": Switch(on: $prefs.applePasswords)
        case "passwords.apple.keep": Switch(on: $prefs.appleStaysConnected)
        case "passwords.apple.save": Switch(on: $prefs.savesToApplePasswords)
        // Turned on, macOS is asked whether Search may read Contacts; a no,
        // or no card of yours, leaves it off and says why.
        case "contacts.fill":
            Switch(on: Binding(get: { prefs.fillsContacts }, set: { on in
                guard on else { prefs.fillsContacts = false; return }
                Task { @MainActor in
                    guard await MeCard.shared.ask() else {
                        browser.announce("Search may not read Contacts: System Settings › Privacy & Security › Contacts")
                        return
                    }
                    guard await MeCard.shared.reload() else {
                        browser.announce("No card of yours in Contacts: pick yours there, then Card › Make This My Card")
                        return
                    }
                    prefs.fillsContacts = true
                }
            }))
        // A copy that can't keep a card in the keychain (no access group)
        // says so and stays off.
        case "cards.fill":
            Switch(on: Binding(get: { prefs.fillsCards }, set: { on in
                guard on else { prefs.fillsCards = false; return }
                guard CardKeeper.usable else {
                    browser.announce("This copy of Search can't keep cards in the keychain")
                    return
                }
                prefs.fillsCards = true
            }))
        case "shield": Switch(on: $prefs.shielded)
        case "sites.keep": Switch(on: Binding(get: { !prefs.keepsSignIns }, set: { prefs.keepsSignIns = !$0 }))
        case "privacy.clickIDs": Switch(on: $prefs.removesClickIDs)
        case "privacy.gpc": Switch(on: $prefs.sendsPrivacySignal)
        case "privacy.httpsFirst":
            HStack(spacing: 16) {
                LabelledSwitch(title: "Wi-Fi sign-in", on: $prefs.detectsCaptivePortals)
                if HTTPSFirst.possible { LabelledSwitch(title: "HTTPS first", on: $prefs.triesHTTPSFirst) }
            }
        case "notifications.ask": Switch(on: $prefs.siteNotifications)
        case WebMIDI.key: Switch(on: $prefs.webMIDI)
        case "privacy.forget": Pill("Forget choices") { browser.forgetCaptureChoices() }
        case "clear.history":
            HStack(spacing: 8) {
                Pill("Export…") { browser.exportHistory() }
                Pill("Clear…") { browser.clearBrowsingData() }
            }
        case "clear.cookies": Pill("Sign out of everything") { browser.clearSites() }
        case "clear.cache": Pill("Clear") { browser.clearCache() }
        case "privacy.clearOnExit":
            ClearOnExitSwitch(label: "Clear browsing data on exit",
                              hint: "Automatically clear selected browsing data when Search quits or restarts.",
                              on: $prefs.clearOnExit)
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func otherControl(_ id: String) -> some View {
        switch id {
        case "links.peek":
            Picker("Peek at a link", selection: $prefs.peekChoice) {
                ForEach(PeekChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case "links.peek.stays": Switch(on: $prefs.peekStays)
        case "links.peek.mission": Switch(on: $prefs.peekMissionControl)
        case "links.optionSplit": Switch(on: $prefs.optionClickSplits)
        case "split.controls": Switch(on: $prefs.splitControls)
        case "tabs.dropOnto": Switch(on: $prefs.splitsOnDrop)
        case "tabs.splitRow": Switch(on: $prefs.splitsSideBySide)
        case "keys.singleNavigation": Switch(on: $prefs.singleKeyNavigation)
        case "keys.backspaceBack": Switch(on: $prefs.backspaceGoesBack)
        case "keys.tabLinks": Switch(on: $prefs.tabHighlightsLinks)
        case "keys.escapeStops": Switch(on: $prefs.escapeStopsLoading)
        case "media.keepKeys": Switch(on: $prefs.keepsMediaKeys)
        case "swipe.taps": Switch(on: $prefs.swipeTaps)
        case "autoscroll": Switch(on: $prefs.autoScroll)
        case "wheel.smooth": Switch(on: $prefs.wheelGlides)
        case "pages.bounce": Switch(on: $prefs.bounces)
        case "wheel.zoom": Switch(on: $prefs.wheelZoom)
        case "bookmarks.fromMenu":
            VStack(alignment: .leading, spacing: 6) {
                Ticks(items: [("Bookmark", $prefs.bookmarksFromMenu),
                              ("Go to selected address", $prefs.goToSelection)])
                Ticks(items: [("Open in another browser", $prefs.offersOtherBrowsers)])
            }
        case "launcher.on": Switch(on: $prefs.launcher)
        case "launcher.key": LauncherKeyBox(prefs: prefs)
        case "launcher.little": Switch(on: $prefs.launcherLittle)
        case "launcher.inSearch": Switch(on: $prefs.launcherInSearch)
        case "note.switcher": Always()
        case "updates.version": versionControl
        case "updates.auto": Switch(on: $prefs.installsUpdates)
        case "about.feedback": Pill("Send Feedback") { Links.writeFeedback() }
        case "about.notes": Pill("What's New…") { browser.lead(to: InternalPage(.notes)) }
        case "developer.local": Switch(on: $prefs.developerLocal)
        case "bench": Switch(on: $prefs.bench)
        case "scripting.setURL": Switch(on: $prefs.scriptsSetAddress)
        case "agents": Switch(on: $prefs.agents)
        case "news.updates": OptInSettingsField(betaOnly: false) { _ = browser.open($0, foreground: true) }
        case "news.iphone": OptInSettingsField(betaOnly: true) { _ = browser.open($0, foreground: true) }
        default: EmptyView()
        }
    }

    // MARK: - what goes under a row

    // Rows here are siblings of the one above, at its level; lists sit
    // under its words, as pictures do, their hairlines still edge to edge.

    @ViewBuilder
    private func after(_ item: SettingsItem, searched: Bool) -> some View {
        switch item.id {
        case "search.engine":
            if prefs.engine == .custom {
                templateField($prefs.customEngine, suggest: $prefs.customSuggest)
            }
        case "search.shift":
            if prefs.shiftEngine == .custom { templateField($prefs.shiftCustom) }
        case "search.keywords":
            keywordEditor
            // What ⌘T opens to, and the way back after an extension took
            // it. Only there while an extension offers a page.
            if !searched { HomePageLine(profile: browser.profileID) }
        case "shield":
            if let trouble = shield.trouble {
                Rule()
                Line(trouble, "Nothing is being blocked until this clears. Try again, or restart Search") {
                    Pill("Try again") { shield.compile() }
                }
                .under()
            }
            if !searched { ShieldSettings().under() }
        case "privacy.forget":
            if !searched {
                Group {
                    PermissionSites(browser: browser, prefs: prefs)
                    PopupSiteList(prefs: prefs)
                    AppSiteList(prefs: prefs)
                }
                .under()
            }
        case "privacy.clearOnExit":
            if !searched, prefs.clearOnExit {
                AnyView(ClearOnExitSettings(prefs: prefs).under())
            }
        case "passkeys":
            // Until macOS has been asked, the field offers none and never
            // asks (Passkeys.wait), so the question is put from here.
            if !searched, prefs.passkeysPossible, prefs.passkeys, passkeyAccess == .notDetermined {
                Rule()
                SettingRow(icon: "lock.open", title: "Let Search use this Mac's passkeys",
                           detail: "macOS asks once. Until then, sign-in fields offer no passkeys") {
                    Pill("Allow…") {
                        Passkeys.ask {
                            passkeyAccess = Passkeys.access
                            if passkeyAccess == .denied {
                                browser.announce("macOS was told no: System Settings › Privacy & Security › Passkeys")
                            }
                        }
                    }
                }
            }
            if !searched, !Vault.never.isEmpty {
                Rule()
                SettingRow(icon: "hand.raised.slash", title: "Sites never asked",
                           detail: "\(Vault.never.count) sites told to stop offering") {
                    Pill("Forget") {
                        Vault.never = []
                        browser.announce("Every site can ask again")
                    }
                }
            }
        case "bench":
            if prefs.bench, !Store.testing {
                Rule()
                Line("Bench token", "Copy it after opening the bench or restarting Search") {
                    Pill("Copy Token") { browser.copyBenchToken() }
                }
                .under()
            }
        case "agents":
            if !searched, prefs.agents { RememberedAgents() }
        case "devtools":
            DevToolsPackageList().under()
        case "passwords.apple":
            ApplePasswordsCard(prefs: prefs, bare: true)
                .under()
        case "contacts.fill":
            if !searched, prefs.fillsCards { SavedCardsSettings(browser: browser).under() }
        case "downloads.folder":
            ProfileDownloads(prefs: prefs).under()
        case "profiles":
            if !searched || searching {
                ProfileList(browser: browser)
                    .under()
            }
        case "spaces":
            if !searched, prefs.usesSpaces {
                SpaceList(browser: browser)
                    .under()
            }
        case "spaces.links":
            if !searched, prefs.usesSpaces, prefs.sendsLinksToSpaces {
                SpaceRouteList(prefs: prefs)
                    .under()
            }
        case "translate.target":
            if !searched, PageTranslator.available, prefs.automaticTranslation, !prefs.translateAlways.isEmpty {
                TranslateLanguageList(prefs: prefs)
                    .under()
            }
        default:
            EmptyView()
        }
    }

    /// A custom engine's address, under the row that chose Custom; and, under
    /// it, where its suggestions may come from (EngineSuggest.swift).
    private func templateField(_ text: Binding<String>, suggest: Binding<String>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            addressField(text, placeholder: "https://example.com/search?q=%s")
            if let suggest {
                Text("Suggestions address (optional)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 10)
                    .padding(.top, 2)
                addressField(suggest, placeholder: "https://example.com/suggest?q=%s")
            }
        }
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.bottom, 11)
    }

    private func addressField(_ text: Binding<String>, placeholder: String) -> some View {
        ZStack(alignment: .leading) {
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .foregroundStyle(Palette.muted.opacity(0.8))
            }
            TextField("", text: text)
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.ink)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    @ViewBuilder
    private var keywordEditor: some View {
        if let current = draft {
            HStack(spacing: 8) {
                // Plainly examples, not an entry already there (idea 810):
                // "word" and "address", in italics, with "e.g.".
                TextField("", text: Binding(
                    get: { current.keyword },
                    set: { draft?.keyword = $0 }
                ), prompt: Text("word").italic())
                .textFieldStyle(.plain)
                .frame(width: 50)
                Text("→").foregroundStyle(Palette.muted)
                TextField("", text: Binding(
                    get: { current.template },
                    set: { draft?.template = $0 }
                ), prompt: Text("e.g. https://youtube.com/results?search_query=%s").italic())
                .textFieldStyle(.plain)
                .onSubmit(saveDraft)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
        // The one being changed is up in the editor, not here as well.
        ForEach(prefs.keywords.filter { $0.id != draft?.id }) { entry in
            HStack(spacing: 8) {
                // Clicked, a saved shortcut opens in the editor to be
                // changed, rather than deleted and written again.
                HStack(spacing: 8) {
                    Text(entry.keyword)
                        .frame(width: 50, alignment: .leading)
                    Text("→").foregroundStyle(Palette.muted)
                    Text(entry.template)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture { draft = entry }
                .help("Click to change")
                Button {
                    prefs.keywords.removeAll { $0.id == entry.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.faint)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
    }

    /// Checked when it's saved, not as it's typed into the list: a shortcut
    /// only exists once its address is one it's safe to send words to.
    private var draftProblem: String? {
        guard let draft else { return nil }
        return Keyword.problem(word: draft.keyword, template: draft.template,
                               among: prefs.keywords.filter { $0.id != draft.id })
    }

    private var keywordDetail: String {
        guard let draft else { return SettingsIndex.item("search.keywords")?.detail ?? "" }
        if draft.keyword.isEmpty, draft.template.isEmpty {
            return "Type a word, like yt, then the site's search address with %s where the words you type go"
        }
        return draftProblem ?? "\(draft.keyword.trimmingCharacters(in: .whitespacesAndNewlines)) will search \(draft.name)"
    }

    private func saveDraft() {
        guard let current = draft, draftProblem == nil else { return }
        let saved = Keyword(
            id: current.id,
            keyword: current.keyword.trimmingCharacters(in: .whitespacesAndNewlines),
            template: Keyword.address(current.template)
        )
        // One being changed keeps its place in the list.
        if let index = prefs.keywords.firstIndex(where: { $0.id == saved.id }) {
            prefs.keywords[index] = saved
        } else {
            prefs.keywords.append(saved)
        }
        draft = nil
    }

    /// Said plainly: turned on, what you type leaves the Mac as you type it.
    private var suggestDetail: String {
        guard EngineSuggest.endpoint(for: prefs.engine, custom: prefs.customSuggest) != nil else {
            guard prefs.engine == .custom else { return "No suggestions address is set, so nothing is sent" }
            return prefs.customSuggest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "A custom engine has no suggestions until you give it an address, so nothing is sent"
                : "A custom engine's suggestions need an https address with %s, so nothing is sent"
        }
        if prefs.engine == .custom { return "What you type is sent to the suggestions address as you type" }
        let name = prefs.engine.name(custom: prefs.customEngine)
        return "What you type is sent to \(name) as you type"
    }

    private var searchDetail: String {
        guard prefs.engine == .custom else { return "Where words that aren't an address go" }
        guard Engine.accepts(Engine.written(prefs.customEngine)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Words go to \(prefs.engine.name(custom: prefs.customEngine))"
    }

    private var shiftDetail: String {
        guard let engine = prefs.shiftEngine else {
            return SettingsIndex.item("search.shift")?.detail ?? ""
        }
        guard engine == .custom else { return "Shift-Return sends what you typed to \(engine.title)" }
        guard Engine.accepts(Engine.written(prefs.shiftCustom)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Shift-Return sends what you typed to \(engine.name(custom: prefs.shiftCustom))"
    }

    /// Says so when a password manager extension has taken the saving over.
    private var savingDetail: String {
        if #available(macOS 15.4, *), let name = Extensions.of(browser.profileID).passwordSavingTakenBy {
            return "\(name) does the saving; it asked Search not to offer"
        }
        if prefs.applePasswords, prefs.savesToApplePasswords {
            return "Save or update in Apple Passwords after you confirm"
        }
        return "Asked once per site, never again for a site you refuse"
    }

    private func setUpLikeArc() {
        let changed = withAnimation(Motion.glide) { likeArc.setUp(prefs) }
        browser.announce(LikeArc.said(changed))
    }

    // MARK: - about

    private var aboutHeader: some View {
        HStack(spacing: 14) {
            Logomark()
                .fill(Palette.ink, style: FillStyle(eoFill: true))
                .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
                .frame(height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("Search")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("by Office Commun · version \(Updater.version)")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    /// The version line follows the newer build from found to fetched to
    /// in place; with none, it is simply this one.
    private var versionTitle: String {
        switch updater.stage {
        case .none: return "Updates"
        case .fetching(let next): return "Search \(next.version) is downloading…"
        case .ready(let next): return "Search \(next.version) is ready"
        case .offered(let next), .waiting(let next): return "Search \(next.version) is out"
        }
    }

    private var versionDetail: String {
        switch updater.stage {
        case .none:
            return updater.lastChecked.map { "Checked \($0.formatted(.relative(presentation: .named))), every hour on its own" }
                ?? "Checked every hour on its own"
        case .fetching(let next):
            return next.notes ?? "Quietly, in the background. Nothing you have set is touched"
        case .ready(let next):
            return next.notes ?? "It's there the next time you open Search"
        case .offered(let next):
            return next.notes ?? "Open the disk image, the same as the first time"
        case .waiting(let next):
            return next.notes ?? "Checked and put in place when you press Install"
        }
    }

    @ViewBuilder
    private var versionControl: some View {
        switch updater.stage {
        case .none:
            Pill(updater.checking ? "Checking…" : "Check now") {
                updater.check { found in
                    if found == nil { browser.announce("This is the latest one") }
                }
            }
            .disabled(updater.checking)
        case .fetching:
            Ring(size: 12)
        case .ready:
            Pill("Relaunch now", filled: true) { updater.relaunch() }
        case .offered:
            Pill(updater.fetchingDisk ? "Downloading…" : "Download", filled: true) { updater.openDisk() }
                .disabled(updater.fetchingDisk)
        case .waiting:
            Pill("Install", filled: true) { updater.install() }
        }
    }
}

/// A downloads folder picked, starting in the one there is now.
private func chooseFolder(from folder: URL) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.directoryURL = folder
    panel.prompt = "Use this folder"
    guard panel.runModal() == .OK else { return nil }
    return panel.url
}

private func shortPath(_ folder: URL) -> String {
    folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
}

/// Settings › General › Save to, once there is more than one profile: each
/// profile's folder. Personal's is Settings' own, which the others use until
/// given one of their own; a space's own folder still comes first.
private struct ProfileDownloads: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var profiles = Profiles.shared

    var body: some View {
        if profiles.several {
            ForEach(profiles.list) { profile in
                let own = profile.downloads.map { URL(fileURLWithPath: $0) }
                Rule()
                Line(profile.name, place(of: profile, own: own)) {
                    HStack(spacing: 6) {
                        if own != nil {
                            Pill("Reset") { profiles.setDownloads(profile.id, to: nil) }
                                .help("Save to \(personal.name)'s folder again")
                        }
                        Pill("Change…") {
                            guard let picked = chooseFolder(from: own ?? prefs.downloads) else { return }
                            if profile.isPersonal { prefs.downloads = picked } else { profiles.setDownloads(profile.id, to: picked) }
                        }
                    }
                }
            }
        }
    }

    private var personal: Profile { profiles.profile(Profile.personalID) }

    private func place(of profile: Profile, own: URL?) -> String {
        if let own { return shortPath(own) }
        return profile.isPersonal ? shortPath(prefs.downloads) : "\(shortPath(prefs.downloads)), as \(personal.name)"
    }
}

// MARK: - pieces

private extension View {
    /// A list under a row's words (sites, profiles, languages): its lines
    /// start where the row's title does, and its hairlines are pulled back
    /// out to the card's left edge, as every other one in Settings.
    func under() -> some View {
        padding(.leading, SettingsPanel.listInset)
            .environment(\.ruleInset, -SettingsPanel.listInset)
    }
}

/// A group of a section: its small heading with an icon, then its card.
/// No line under the heading: the rows say what they do.
struct GroupBlock<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.5)
            }
            .foregroundStyle(Palette.ink.opacity(0.62))
            .padding(.leading, 2)
            content()
        }
    }
}

/// One setting: its icon in a soft tile, what it is, one line on what it
/// does (the rest behind the (i)), and its control. A wide control goes
/// under the words.
/// The switches taken out on 27 Nov 2026 that this Mac had set the other
/// way: each its old title and its own switch, so a choice kept can still be
/// changed. Nobody else sees the group (Retired.earlier).
struct EarlierChoices: View {
    let switches: [Retired.Switch]
    @ObservedObject var prefs: Preferences
    var lit: String? = nil

    var body: some View {
        GroupBlock(title: "Your earlier choices", icon: "clock.arrow.circlepath") {
            Card {
                ForEach(Array(switches.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Rule() }
                    SettingRow(icon: item.icon, title: item.title,
                               detail: "Now \(item.builtIn ? "on" : "off") for everyone; your choice is kept",
                               lit: lit == "earlier." + item.key) {
                        Switch(on: Binding(get: { prefs.retired(item.key) }, set: { prefs.setRetired(item.key, $0) }))
                    }
                    .id("earlier." + item.key)
                }
            }
        }
    }
}

private struct ExternalLinkDestination: View {
    @Binding var little: Bool
    let usesSpaces: Bool

    var body: some View {
        Picker("Open links from other apps in", selection: $little) {
            Text("Small window").tag(true)
            Text(usesSpaces ? "Tab in last-used space" : "Browser tab").tag(false)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

struct SettingRow<Control: View>: View {
    let icon: String
    let title: String
    let detail: String
    var more: String? = nil
    var wide = false
    var lit = false
    @ViewBuilder let control: () -> Control

    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink.opacity(0.78))
                    .frame(width: 26, height: 26)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if more != nil {
                            Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                                Image(systemName: open ? "info.circle.fill" : "info.circle")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Palette.muted.opacity(0.8))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(more ?? "")
                            .accessibilityLabel("More about \(title)")
                        }
                    }
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if open, let more {
                        Text(more)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 3)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 8)
                if !wide { control() }
            }
            if wide {
                control()
                    .padding(.leading, 38)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .background(lit ? Palette.hover : .clear)
    }
}

/// Limit memory of open pages: Off, or a share of this Mac's memory. A view
/// of its own: one menu more in tabsControl's switch and it no longer
/// compiles in a debug build.
private struct PageLimitPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Picker("", selection: $prefs.pageLimit) {
            ForEach(PageLimit.allCases) { limit in
                Text(limit.title).tag(limit)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

/// For a feature that is simply there: no switch, a quiet word.
struct Always: View {
    var text = "Always on"
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.wash, in: Capsule())
    }
}

/// Choices shown as small pictures, as macOS's own Appearance pane has
/// them: a ring around the one picked, its name under each.
struct Pictures<Option: Hashable>: View {
    let options: [(Option, String, AnyView)]
    @Binding var selection: Option

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(options, id: \.0) { option, title, picture in
                let on = option == selection
                Button { withAnimation(Motion.settle) { selection = option } } label: {
                    VStack(spacing: 6) {
                        picture
                            .frame(width: 76, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Palette.hairline, lineWidth: 1)
                            )
                            .padding(3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                    .strokeBorder(on ? Palette.ink : .clear, lineWidth: 2)
                            )
                        Text(title)
                            .font(.system(size: 11.5, weight: on ? .medium : .regular))
                            .foregroundStyle(on ? Palette.ink : Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A window in miniature with the tabs where a layout puts them.
private struct LayoutPicture: View {
    let layout: TabsLayout

    var body: some View {
        let tab = Palette.ink.opacity(0.22)
        let lit = Palette.ink.opacity(0.55)
        ZStack {
            Palette.wash
            switch layout {
            case .top:
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        lights
                        Capsule().fill(lit).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 10, height: 4)
                        Spacer(minLength: 0)
                    }
                    page
                }
                .padding(5)
            case .left, .right:
                HStack(spacing: 4) {
                    if layout == .right { page }
                    VStack(alignment: .leading, spacing: 3) {
                        if layout == .left { lights } else { Color.clear.frame(height: 3) }
                        Capsule().fill(lit).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 12, height: 3.5)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 18)
                    if layout == .left { page }
                }
                .padding(5)
            case .icons:
                // A narrow column of squares, one under the other: the
                // tabs' icons, no titles.
                HStack(spacing: 4) {
                    VStack(spacing: 3) {
                        VStack(spacing: 1.5) {
                            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
                        }
                        .padding(.bottom, 1)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(lit).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 8)
                    page
                }
                .padding(5)
            }
        }
    }

    private var lights: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
        }
    }

    private var page: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Palette.ground)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Capsule().fill(Palette.ink.opacity(0.18)).frame(width: 22, height: 3)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 30, height: 2.5)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 26, height: 2.5)
                }
                .padding(5)
            }
    }
}

/// The page as a card, or reaching the window's edges.
private struct CardPicture: View {
    let card: Bool

    var body: some View {
        HStack(spacing: card ? 4 : 0) {
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Palette.ink.opacity(0.55)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 11, height: 3.5)
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .padding(.leading, card ? 0 : 5)
            .frame(width: card ? 17 : 22, alignment: .leading)
            if !card { Rectangle().fill(Palette.hairline).frame(width: 1) }
            RoundedRectangle(cornerRadius: card ? 4 : 0, style: .continuous)
                .fill(Palette.ground)
                .shadow(color: .black.opacity(card ? 0.12 : 0), radius: 1.5, y: 0.5)
        }
        .padding(card ? 5 : 0)
        .background(card ? Palette.wash : Palette.ground)
    }
}

/// Light, dark, or both halves for Auto: drawn in the look itself, not in
/// the one Search is in now.
private struct LookPicture: View {
    let look: Look

    var body: some View {
        switch look {
        case .light: Window(dark: false)
        case .dark: Window(dark: true)
        default:
            ZStack {
                Window(dark: false)
                Window(dark: true).mask(HStack(spacing: 0) { Color.clear; Color.black })
            }
        }
    }

    private struct Window: View {
        let dark: Bool
        var body: some View {
            let ground = Color(white: dark ? 0.11 : 1)
            let wash = Color(white: dark ? 0.17 : 0.93)
            let ink = Color(white: dark ? 0.93 : 0.09)
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(ink.opacity(0.55)).frame(width: 14, height: 3.5)
                    Capsule().fill(ink.opacity(0.2)).frame(width: 14, height: 3.5)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .frame(width: 16)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(ground)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Capsule().fill(ink.opacity(0.4)).frame(width: 20, height: 3)
                            Capsule().fill(ink.opacity(0.18)).frame(width: 28, height: 2.5)
                        }
                        .padding(5)
                    }
            }
            .padding(5)
            .background(wash)
        }
    }
}

/// A row of choices in a grey track, one of them lifted out in white. The
/// white slides to the one you pick rather than appearing there.
struct Segmented<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option
    /// True when the control has the whole width to itself, so the choices
    /// share it evenly instead of each taking only what its word needs.
    var wide = false

    @Namespace private var slide

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option, title in
                Text(title)
                    .font(.system(size: 11.5, weight: option == selection ? .medium : .regular))
                    .foregroundStyle(option == selection ? Palette.ink : Palette.muted)
                    .lineLimit(1)
                    .fixedSize(horizontal: !wide, vertical: false)
                    .frame(maxWidth: wide ? .infinity : nil)
                    .padding(.horizontal, wide ? 4 : 10)
                    .padding(.vertical, 5)
                    .background {
                        if option == selection {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Palette.ground)
                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "chosen", in: slide)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onTapGesture {
                        withAnimation(Motion.settle) { selection = option }
                    }
            }
        }
        .padding(2)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(Motion.settle, value: selection)
    }
}

/// On or off, in ink rather than in blue.
/// A few things each shown or not, side by side: a tick for each
/// (Back, Forward, Reload…).
struct Ticks: View {
    let items: [(String, Binding<Bool>)]
    /// Those held ticked by another setting: greyed, not to be unticked.
    var held: Set<String> = []

    var body: some View {
        HStack(spacing: 14) {
            ForEach(items.indices, id: \.self) { index in
                Toggle(items[index].0, isOn: items[index].1)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))
                    .disabled(held.contains(items[index].0))
            }
        }
    }
}

struct Switch: View {
    @Binding var on: Bool

    var body: some View {
        Capsule()
            .fill(on ? Palette.ink : Palette.faint)
            .frame(width: 30, height: 18)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(Palette.ground)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .padding(2)
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(Motion.settle) { on.toggle() } }
            .animation(Motion.settle, value: on)
    }
}

/// A value moved one stop at a time: − and + either side of it, in the same
/// outlined capsule as a pill. Pressing the value itself takes it home.
struct Steps: View {
    let stops: [Double]
    @Binding var value: Double
    let home: Double
    let label: (Double) -> String

    /// The nearest stop either way — a value between stops, from before
    /// there were stops, still moves to a round one.
    private var below: Double? { stops.last { $0 < value - 0.001 } }
    private var above: Double? { stops.first { $0 > value + 0.001 } }

    var body: some View {
        HStack(spacing: 0) {
            Step(icon: "minus", to: below) { value = $0 }
            Button { value = home } label: {
                Text(label(value))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .frame(minWidth: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Back to \(label(home))")
            Step(icon: "plus", to: above) { value = $0 }
        }
        .padding(.horizontal, 2)
        .frame(height: 24)
        .background(Palette.ground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private struct Step: View {
        let icon: String
        let to: Double?
        let act: (Double) -> Void
        @State private var hovering = false

        var body: some View {
            Button { if let to { act(to) } } label: {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(to == nil ? Palette.faint : Palette.ink)
                    .frame(width: 20, height: 20)
                    .background(hovering && to != nil ? Palette.hover : .clear, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(to == nil)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }
}

/// A small capsule that does one thing. Outlined by default; filled in ink
/// when it is the thing you came here to press.
struct Pill: View {
    let title: String
    var filled = false
    var tint: Color = Palette.ink
    /// In Liquid Glass, for a line with no ground of its own (LittleGlass).
    var glass = false
    let action: () -> Void

    @State private var hovering = false

    init(_ title: String, filled: Bool = false, tint: Color = Palette.ink, glass: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.filled = filled
        self.tint = tint
        self.glass = glass
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if glass {
                label
                    .background(hovering ? Palette.hover : .clear, in: Capsule())
                    .modifier(LittleGlass.Capsuled())
            } else {
                label
                    .background(filled ? Palette.ink : (hovering ? Palette.hover : Palette.ground), in: Capsule())
                    .overlay(Capsule().strokeBorder(filled ? .clear : Palette.hairline, lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }

    private var label: some View {
        Text(title)
            .font(.system(size: 11.5))
            .foregroundStyle(filled ? Palette.ground : tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Capsule())
    }
}

/// Settings › Privacy: saved choices, reset one permission at a time.
private struct PermissionSites: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var notifications = SiteNotifications.shared
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var kind: CaptureChoices.Kind?

    var body: some View {
        let saved = CaptureChoices.saved()
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sites = Dictionary(grouping: saved.filter {
            (kind == nil || $0.kind == kind) &&
            (search.isEmpty || $0.origin.localizedCaseInsensitiveContains(search))
        }, by: \.origin)
        if !saved.isEmpty {
            Rule()
            VStack(alignment: .leading, spacing: 10) {
                Text("Reset asks again next time. Devices already in use keep running.")
                    .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Hunt(text: $query, prompt: "Find a site", focus: $searching)
                        .accessibilityLabel("Find a site")
                    Picker("Filter by permission", selection: $kind) {
                        Text("All permissions").tag(Optional<CaptureChoices.Kind>.none)
                        ForEach(CaptureChoices.listedKinds) { permission in
                            Text(permission.title).tag(Optional(permission))
                        }
                    }
                    .labelsHidden().fixedSize()
                    .accessibilityLabel("Filter by permission")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            if sites.isEmpty { Nothing("No matching sites") }
            ForEach(sites.keys.sorted(), id: \.self) { origin in
                Rule()
                PermissionSiteRow(origin: origin, entries: sites[origin, default: []],
                                  notificationsEnabled: prefs.siteNotifications) { entry in
                    browser.setSitePermission(nil, kind: entry.kind, origin: entry.origin)
                }
            }
        }
    }
}

private struct PermissionSiteRow: View {
    let origin: String
    let entries: [CaptureChoices.Saved]
    let notificationsEnabled: Bool
    let reset: (CaptureChoices.Saved) -> Void
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        let count = entries.count == 1 ? "1 permission" : "\(entries.count) permissions"
        Button { expanded.toggle() } label: {
            HStack(spacing: 8) {
                Text(origin).font(.system(size: 13)).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                Text(count).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .padding(.leading, 14 + SettingsPanel.listInset)
            .padding(.trailing, 14).frame(minHeight: 44)
            .contentShape(Rectangle())
            .background(hovering ? Palette.hover : .clear)
        }
        .buttonStyle(.plain)
        .padding(.leading, -SettingsPanel.listInset)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(origin), \(count)")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")

        if expanded {
            ForEach(entries) { entry in
                let action = entry.alternativeSpelling ? "Remove record" : "Reset"
                Line(entry.kind.title, detail(entry)) {
                    Pill(action) { reset(entry) }
                        .accessibilityLabel("\(action): \(entry.kind.title) for \(entry.origin)")
                }
            }
        }
    }

    private func detail(_ entry: CaptureChoices.Saved) -> String {
        let status = entry.alternativeSpelling
            ? "Saved \(entry.choice.title) · May differ from current permission"
            : entry.choice == .different ? "Different answers; refusal applies" : entry.choice.title
        if entry.kind == .notifications && !notificationsEnabled {
            return status + " · Notifications are off"
        }
        return status
    }
}

/// The coding agents you said to always allow (AgentTrust), each with who
/// signed the program that starts it and when it was last let in, and
/// Forget. Under "Let coding agents use Search".
private struct RememberedAgents: View {
    @ObservedObject private var trust = AgentTrust.shared

    var body: some View {
        ForEach(trust.remembered) { entry in
            Rule()
            SettingRow(icon: "checkmark.shield", title: entry.client,
                       detail: (entry.suspended == true ? "Asked again since you stopped it" : "Allowed without asking")
                           + " · signed by \(entry.signer) · last used \(Self.when(entry.used)) · until \(Self.day(entry.expires))",
                       more: entry.path.isEmpty ? nil : "Started by \((entry.path as NSString).lastPathComponent) (\(entry.identifier), team \(entry.team)), last seen at \(entry.path). Let in only while that program still passes its code signature and it calls itself “\(entry.client)”.") {
                Pill("Forget") { trust.forget(entry.id) }
            }
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func when(_ date: Date) -> String {
        let format = RelativeDateTimeFormatter()
        format.unitsStyle = .full
        return Date().timeIntervalSince(date) < 60 ? "just now" : format.localizedString(for: date, relativeTo: Date())
    }
}

/// A switch with a word beside it, for a row that holds two.
struct LabelledSwitch: View {
    let title: String
    @Binding var on: Bool

    var body: some View {
        HStack(spacing: 7) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
            Switch(on: $on)
        }
    }
}


/// A Settings tab's scroll view, kept where it was read to under `key`;
/// not taken back there when it opens on a row gone to (`goingTo`).
private struct SettingsScrollKept: ViewModifier {
    let browser: Browser
    let key: String?
    var goingTo = false

    func body(content: Content) -> some View {
        // Always there, so a key coming or going never makes the section
        // a new view (it would lose its place, and its state, itself).
        content.scrollKept(goingTo ? nil : key.flatMap { browser.settingsScrolls[$0] }) { offset in
            if let key { browser.settingsScrolls[key] = offset }
        }
    }
}

/// A setting from nought to one, with how much it is written beside it.
private struct PercentSlider: View {
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $value, in: 0...1).controlSize(.small).frame(width: 160)
            Text("\(Int((value * 100).rounded()))%")
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.muted)
                .frame(width: 40, alignment: .trailing)
        }
    }
}

/// Which of the Mac's calendars count for the countdown on calendar pins:
/// by account, a switch each, on counting. Every one counts until chosen off.
private struct MeetingCalendarsSheet: View {
    @ObservedObject var prefs: Preferences
    @Environment(\.dismiss) private var dismiss
    @State private var calendars: [Meetings.CalendarInfo] = []
    @State private var loaded = false

    private var accounts: [String] {
        var seen: [String] = []
        for calendar in calendars where !seen.contains(calendar.account) { seen.append(calendar.account) }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Calendars that count")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink)
            Text("A pinned calendar shows the next meeting from these. Turn off the ones that aren't on that site.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if loaded && calendars.isEmpty {
                Text("No calendars to choose from")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(accounts, id: \.self) { account in
                            Text(account.isEmpty ? "Other" : account)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.muted)
                                .padding(.top, 8)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(calendars.filter { $0.account == account }) { calendar in
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(Color(red: calendar.red, green: calendar.green, blue: calendar.blue))
                                        .frame(width: 10, height: 10)
                                    Text(calendar.title)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Palette.ink)
                                    Spacer(minLength: 8)
                                    Switch(on: counts(calendar.id))
                                        .accessibilityElement()
                                        .accessibilityLabel("\(calendar.title), counts")
                                        .accessibilityValue(counts(calendar.id).wrappedValue ? "on" : "off")
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityAction { counts(calendar.id).wrappedValue.toggle() }
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            HStack {
                Spacer()
                Pill("Done", filled: true) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .task {
            calendars = await MeetingClock.shared.calendars()
            loaded = true
        }
    }

    private func counts(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !prefs.skippedMeetingCalendars.contains(id) },
            set: { on in
                var skipped = prefs.skippedMeetingCalendars.filter { $0 != id }
                if !on { skipped.append(id) }
                prefs.skippedMeetingCalendars = skipped
            }
        )
    }
}

/// Settings › Spaces & Pins › Open pins stay under a folded folder. A view
/// of its own, as the one below is.
private struct FolderKeepsPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Picker("Open pins stay under a folded folder", selection: $prefs.folderKeeps) {
            ForEach(FolderKeeps.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

/// Settings › Appearance › Tabs › Open History, as Open Bookmarks' menu is.
private struct HistoryOpeningPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Picker("Open History", selection: $prefs.historyOpening) {
            ForEach(HistoryOpening.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

/// Settings › Appearance › Tabs › Bookmarks › Open Bookmarks, as Open
/// Downloads' menu is. A view of its own: one more Picker among the switches'
/// cases was more than the compiler would work out.
private struct BookmarksOpeningPicker: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Picker("Open Bookmarks", selection: $prefs.bookmarksOpening) {
            ForEach(BookmarksOpening.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}
