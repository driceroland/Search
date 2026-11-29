import AppKit
import SwiftUI

extension Browser {
    /// The bar above the page, as asked for the tab on screen and the fold.
    var bookmarksBarForTab: Bool {
        guard prefs.bookmarksBar else { return false }
        // Folded away, the bar goes with the tabs, except on a new tab when
        // it is asked for on new tabs only: there it is the way to the
        // bookmarks with the column out of sight (#1625).
        if folded {
            return prefs.sidebar && prefs.bookmarksNewTabOnly && active?.isBlank == true
        }
        return !prefs.bookmarksNewTabOnly || (active?.isBlank ?? true)
    }
}

// The bookmarks bar: the top of the bookmarks, in a thin row above the page,
// as Chrome and Safari have one. A folder opens as a menu. What the row can't
// hold goes into a » at its end, a menu of the rest, as in Chrome and Safari
// (idea 958): the row once scrolled sideways, with nothing to show it did,
// and only a trackpad could scroll it.
//
// Off unless asked for — Settings › Tabs, or Bookmarks › Show Bookmarks Bar
// — since the page gives up a strip of its height to it. It goes with the
// tabs when they fold away (⌘S), except on a new tab with Show the
// bookmarks bar only on new tabs. A video filling the screen takes the bar away.
//
// Icons only (idea 980), also off unless asked for: every bookmark as its
// icon alone, its name on hover, as Edge's "Show icons only" and Vivaldi's
// "Icon only" do, rather than emptying each one's name (idea 334). Folders
// keep their names: every folder has the same icon, so a row of them would
// be a row of guesses, where a site's icon tells one from another.

struct BookmarksBar: View {
    @ObservedObject var browser: Browser
    let bookmarks: Bookmarks
    /// On its own ground, on the window's beside the page's card, or inside
    /// the card under the address (see RowGround).
    var ground = RowGround.own

    static let height: CGFloat = 30
    /// The space between two on the bar, and the air at its ends.
    static let gap: CGFloat = 2
    static let air: CGFloat = 10
    /// The » at the end, and the space before it.
    static let more: CGFloat = 22 + 4

    /// Each one's width as laid out, by id.
    @State private var widths: [Bookmark.ID: CGFloat] = [:]
    /// The bar's own width.
    @State private var room: CGFloat = 0

    /// How many, from the first, the bar holds in `room`, given their
    /// widths: all of them if they fit, or as many as fit beside the ».
    static func fit(_ widths: [CGFloat], room: CGFloat) -> Int {
        let open = room - 2 * air
        let all = widths.reduce(0, +) + gap * CGFloat(max(widths.count - 1, 0))
        guard all > open else { return widths.count }
        var end: CGFloat = 0
        for (index, width) in widths.enumerated() {
            end += (index == 0 ? 0 : gap) + width
            if end > open - more { return index }
        }
        return widths.count
    }

    var body: some View {
        let _ = Bench.count("bar")
        let roots = bookmarks.roots
        let shown = room > 0 ? BookmarksBar.fit(roots.map { widths[$0.id] ?? 0 }, room: room) : roots.count
        let hidden = Array(roots.dropFirst(shown))
        let _ = Bench.barHides(browser, hidden)
        // The row over the bar rather than in it: a row longer than the
        // window leaves the bar as wide as the window, held at its start.
        Color.clear.overlay(alignment: .leading) {
            HStack(spacing: BookmarksBar.gap) {
                ForEach(Array(roots.enumerated()), id: \.element.id) { index, node in
                    Item(node: node, iconsOnly: browser.prefs.bookmarksIconsOnly) {
                        if node.isFolder {
                            BookmarkFolderPanel.show(folder: node, in: browser)
                        } else if let text = node.url, let url = URL(string: text) {
                            browser.openBookmark(url)
                        }
                    }
                    .overlay {
                        // A middle-click: a bookmark in a new tab behind, a
                        // folder's bookmarks each in one (idea 959), as Brave
                        // and Firefox do; a folder's ⌘-click too, as Chrome
                        // does. A plain click still opens its menu, and a
                        // bookmark's ⌘-click is its own (openBookmark).
                        if let url = node.url.flatMap(URL.init(string:)) {
                            MiddleClick { browser.pickBookmark(url, inNewTab: true) }
                        } else if node.isFolder {
                            MiddleClick(command: true) { browser.openAll(node) }
                        }
                    }
                    .contextMenu { BookmarkActions(browser: browser, bookmarks: bookmarks, node: node, parentID: .some(nil)) }
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) {
                        widths[node.id] = $0.width
                        Bench.barLaid(node.id, $0)
                    }
                    .opacity(index < shown ? 1 : 0)
                    .allowsHitTesting(index < shown)
                    .accessibilityHidden(index >= shown)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, BookmarksBar.air)
        }
        .clipped()
        .overlay(alignment: .trailing) {
            if !hidden.isEmpty {
                More { BookmarkFolderPanel.show(overflow: hidden, in: browser) }
                    .padding(.trailing, BookmarksBar.air - 4)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { room = $0 }
        .frame(height: BookmarksBar.height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button("New Folder…") { bookmarks.askNewFolder(in: nil) }
            Divider()
            Toggle("Show Icons Only", isOn: Binding(
                get: { browser.prefs.bookmarksIconsOnly },
                set: { browser.prefs.bookmarksIconsOnly = $0 }))
            Button("Show Bookmarks…") { browser.bookmarking = true }
            Button("Hide Bookmarks Bar") {
                withAnimation(Motion.glide) { browser.prefs.bookmarksBar = false }
            }
        }
        .background {
            // In the card, the card's own ground.
            if ground != .card {
                ZStack {
                    // On glass the window's ground, colour and all, shows
                    // through (Glass.swift).
                    if !browser.glassy { ground == .frame ? Palette.frame : Palette.ground }
                    // The tabs' wash carried on under them, or the colour
                    // stopped at the bar's edge.
                    if !browser.glassy { SpaceWash(look: browser.wash) }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if ground == .own { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
    }

    /// The » at the bar's end, when some don't fit: a menu of those.
    struct More: View {
        let act: () -> Void
        @State private var hovering = false

        var body: some View {
            Image(systemName: "chevron.right.2")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.hover : .clear))
                .contentShape(Rectangle())
                .onTapGesture(perform: act)
                .onHover { hovering = $0 }
                .help("More bookmarks")
                .accessibilityLabel("More Bookmarks")
                .accessibilityAddTraits(.isButton)
        }
    }

    /// One on the bar. A bookmark without a name is its icon alone, in a
    /// square as tall as the others, its address on hover; with icons only
    /// (idea 980) every bookmark is, its name on hover.
    struct Item: View {
        let node: Bookmark
        var iconsOnly = false
        let act: () -> Void
        @State private var hovering = false

        /// Its icon alone: renamed to nothing, or every bookmark with icons
        /// only. A folder keeps its name.
        static func bare(_ node: Bookmark, iconsOnly: Bool) -> Bool {
            node.unnamed || (iconsOnly && !node.isFolder)
        }

        /// What hovering it says: with icons only its name (or, without one,
        /// its address); otherwise its address, as before.
        static func tip(_ node: Bookmark, iconsOnly: Bool) -> String {
            iconsOnly && !node.isFolder ? node.label : (node.url ?? node.title)
        }

        var body: some View {
            let bare = Item.bare(node, iconsOnly: iconsOnly)
            HStack(spacing: 6) {
                if node.isFolder {
                    Image(systemName: "folder")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Palette.muted)
                } else {
                    Mark(icon: Favicons.shared.cached(for: node.address), letter: String((node.host ?? "•").prefix(1)).uppercased(), size: 13)
                }
                if !bare {
                    Text(node.title)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .frame(maxWidth: 150, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                }
                if node.isFolder {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(Palette.faint)
                }
            }
            .padding(.horizontal, bare ? 0 : 8)
            .frame(minWidth: bare ? 22 : nil)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.hover : .clear))
            .contentShape(Rectangle())
            .onTapGesture(perform: act)
            .onHover { hovering = $0 }
            .help(Item.tip(node, iconsOnly: iconsOnly))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(node.label)
            .accessibilityAddTraits(node.isFolder ? .isButton : .isLink)
        }
    }
}

/// What a right-click on a bookmark or a folder offers everywhere bookmarks
/// are shown: the bar, the sidebar, the button's dropdown, the manager (tree
/// and search results), folder menus and the bar's overflow menu (#1802).
struct BookmarkActions: View {
    let browser: Browser
    let bookmarks: Bookmarks
    let node: Bookmark
    /// The item's direct parent folder when the caller already knows it,
    /// avoiding a DFS lookup in large trees (nil = unknown, .some(nil) = top level).
    var parentID: Bookmark.ID?? = nil
    /// Present in the list and search results, where a click opens directly
    /// and the menu also offers Open at the top.
    var open: (() -> Void)? = nil
    /// Present in the manager's search results to jump back to the tree.
    var showInFolder: (() -> Void)? = nil
    /// Precomputed folder list so large outlines don't walk the tree per row.
    var folders: [(node: Bookmark, depth: Int)]? = nil
    /// Called with the new folder's id after New Folder Inside… creates one.
    var onNewFolder: ((Bookmark.ID) -> Void)? = nil
    /// Closes a floating folder or overflow panel before running an action.
    var dismiss: (() -> Void)? = nil
    /// True in the button's dropdown popover so actions that bring a page,
    /// window or sheet forward don't leave the popover hanging over it.
    var closesDropdown = false

    struct MoveTarget: Equatable, Identifiable {
        let id: Bookmark.ID
        let title: String
        let depth: Int
    }

    /// A declarative menu item so the SwiftUI context menu and unit tests
    /// share the exact same structure and visibility rules.
    enum Entry: Equatable {
        case open
        case openInNewTab(URL)
        case openInNewWindow([URL], folder: Bool)
        case openInSplitView(URL)
        case openInPrivateTab(URL)
        case openAllInNewTabs(enabled: Bool)
        case openAllInTabGroup([URL], title: String, enabled: Bool)
        case showInFolder
        case rename
        case editAddress
        case copyLink(URL)
        case newFolderInside
        case moveTo(topLevel: Bool, folders: [MoveTarget])
        case remove
        case divider
    }

    /// A bookmark's URL when Search can open it as a page — javascript:
    /// bookmarklets are blocked by navigation policy, so opening them only
    /// spawns an empty tab or window, while Copy Link and Edit Address stay.
    static func openableURL(for node: Bookmark) -> URL? {
        guard !node.isFolder, let text = node.url, let url = URL(string: text) else { return nil }
        guard url.scheme?.lowercased() != "javascript" else { return nil }
        return url
    }

    static func directURLs(in folder: Bookmark) -> [URL] {
        (folder.children ?? []).compactMap(openableURL(for:))
    }

    /// Stops at the second openable URL so large folders don't parse every child
    /// just to decide whether to show the Open All footer.
    static func hasMultipleDirectURLs(in folder: Bookmark) -> Bool {
        var found = 0
        for child in folder.children ?? [] where openableURL(for: child) != nil {
            found += 1
            if found > 1 { return true }
        }
        return false
    }

    private static func folderSubtreeIDs(of node: Bookmark) -> Set<Bookmark.ID> {
        guard node.isFolder else { return [] }
        var ids: Set<Bookmark.ID> = [node.id]
        func walk(_ nodes: [Bookmark]) {
            for child in nodes where child.isFolder {
                ids.insert(child.id)
                if let kids = child.children { walk(kids) }
            }
        }
        if let kids = node.children { walk(kids) }
        return ids
    }

    static func moveTargets(for node: Bookmark, in bookmarks: Bookmarks,
                            parentID: Bookmark.ID?? = nil,
                            folders: [(node: Bookmark, depth: Int)]? = nil) -> (topLevel: Bool, folders: [MoveTarget]) {
        let currentParent: Bookmark.ID? = parentID ?? bookmarks.parent(of: node.id)
        let topLevel = currentParent != nil
        var excluded = folderSubtreeIDs(of: node)
        if let currentParent { excluded.insert(currentParent) }
        let targets = (folders ?? Bookmarks.folders(bookmarks.roots))
            .filter { !excluded.contains($0.node.id) }
            .map { MoveTarget(id: $0.node.id, title: $0.node.title, depth: $0.depth) }
        return (topLevel, targets)
    }

    static func copyLink(_ url: URL, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(url.absoluteString, forType: .string)
    }

    static func plan(for node: Bookmark, in browser: Browser, bookmarks: Bookmarks,
                     parentID: Bookmark.ID?? = nil,
                     hasOpen: Bool = false, hasShowInFolder: Bool = false,
                     folders: [(node: Bookmark, depth: Int)]? = nil) -> [Entry] {
        var entries: [Entry] = []
        let move = moveTargets(for: node, in: bookmarks, parentID: parentID, folders: folders)
        if node.isFolder {
            let urls = directURLs(in: node)
            let enabled = !urls.isEmpty
            entries.append(.openAllInNewTabs(enabled: enabled))
            entries.append(.openInNewWindow(urls, folder: true))
            if browser.prefs.usesTabGroups {
                entries.append(.openAllInTabGroup(urls, title: node.title, enabled: enabled))
            }
            if hasShowInFolder {
                entries.append(.divider)
                entries.append(.showInFolder)
            }
            entries.append(.divider)
            entries.append(.rename)
            entries.append(.newFolderInside)
            entries.append(.divider)
            if move.topLevel || !move.folders.isEmpty {
                entries.append(.moveTo(topLevel: move.topLevel, folders: move.folders))
            }
            entries.append(.remove)
            return entries
        }

        let openable = openableURL(for: node)
        let rawURL = node.url.flatMap(URL.init(string:))
        if hasOpen, openable != nil {
            entries.append(.open)
        }
        if let openable {
            entries.append(.openInNewTab(openable))
            entries.append(.openInNewWindow([openable], folder: false))
            if browser.prefs.splitView {
                entries.append(.openInSplitView(openable))
            }
            entries.append(.openInPrivateTab(openable))
            entries.append(.divider)
        }
        if hasShowInFolder {
            entries.append(.showInFolder)
            entries.append(.divider)
        }
        entries.append(.rename)
        if node.url != nil {
            entries.append(.editAddress)
        }
        if let rawURL {
            entries.append(.copyLink(rawURL))
        }
        entries.append(.divider)
        if move.topLevel || !move.folders.isEmpty {
            entries.append(.moveTo(topLevel: move.topLevel, folders: move.folders))
        }
        entries.append(.remove)
        return entries
    }

    var body: some View {
        let entries = Self.plan(
            for: node,
            in: browser,
            bookmarks: bookmarks,
            parentID: parentID,
            hasOpen: open != nil,
            hasShowInFolder: showInFolder != nil,
            folders: folders
        )
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            render(entry)
        }
    }

    @ViewBuilder
    private func render(_ entry: Entry) -> some View {
        switch entry {
        case .open:
            if let open {
                Button("Open") {
                    dismiss?()
                    open()
                }
            }
        case .openInNewTab(let url):
            Button("Open in New Tab") {
                dismiss?()
                browser.pickBookmark(url, inNewTab: true)
            }
        case .openInNewWindow(let urls, let folder):
            Button(folder ? "Open All in New Window" : "Open in New Window") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                browser.openInNewWindow(urls)
            }
            .disabled(urls.isEmpty)
        case .openInSplitView(let url):
            Button("Open in Split View") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                browser.openInSplit(url)
            }
        case .openInPrivateTab(let url):
            Button("Open in Private Tab") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                browser.openShy(url)
            }
        case .openAllInNewTabs(let enabled):
            Button("Open All in New Tabs") {
                dismiss?()
                browser.openAll(node)
            }
            .disabled(!enabled)
        case .openAllInTabGroup(let urls, let title, let enabled):
            Button("Open All in Tab Group") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                browser.openInTabGroup(urls, named: title)
            }
            .disabled(!enabled)
        case .showInFolder:
            if let showInFolder {
                Button("Show in Folder") {
                    dismiss?()
                    showInFolder()
                }
            }
        case .rename:
            Button("Rename…") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                bookmarks.askRename(node, in: browser.window)
            }
        case .editAddress:
            Button("Edit Address…") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                bookmarks.askAddress(node, in: browser.window)
            }
        case .copyLink(let url):
            Button("Copy Link") {
                dismiss?()
                Self.copyLink(url)
            }
        case .newFolderInside:
            Button("New Folder Inside…") {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                bookmarks.askNewFolder(in: node.id, window: browser.window) { onNewFolder?($0) }
            }
        case .moveTo(let topLevel, let targets):
            Menu("Move to") {
                if topLevel {
                    Button("Top Level") {
                        dismiss?()
                        bookmarks.move(node.id, into: nil)
                    }
                    if !targets.isEmpty { Divider() }
                }
                ForEach(targets) { target in
                    Button(String(repeating: "   ", count: target.depth) + target.title) {
                        dismiss?()
                        bookmarks.move(node.id, into: target.id)
                    }
                }
            }
        case .remove:
            Button("Remove", role: .destructive) {
                dismiss?()
                if closesDropdown { browser.bookmarksOpen = false }
                bookmarks.askRemove(node, in: browser.window)
            }
        case .divider:
            Divider()
        }
    }
}

/// The bookmarks bar at the top of the column (Settings › Appearance › Tabs
/// › Show the bookmarks bar in the sidebar), in every space, before the pinned rows:
/// a row for each bookmark and folder on the bar, and a line under them.
/// A bookmark opens as it does from the bar; a folder opens as the bar's
/// menu. With the column icons only, each is a tile, its name the
/// tooltip. With the bar's own Show Icons Only, the bookmarks between two
/// folders are tiles side by side, as many as fit across, and the folders
/// keep their rows and names, as on the bar.
struct SideBookmarks: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    let bookmarks: Bookmarks
    var compact = false
    /// The width the column has for it, inside its margins: how many tiles
    /// go across with icons only.
    var room: CGFloat = 0
    /// Whether it draws its line under it: not with the column's keep line
    /// (KeepLine) straight after, nothing between them, where the two read
    /// as one line drawn twice (idea 1255).
    var lined = true

    private static let gap: CGFloat = 2
    /// The line under them, and the air either side of it.
    private static let line: CGFloat = 1 + 2 * 6

    /// How tall it is drawn, for the column's sums (SideBar.rowsEnd), which
    /// can't wait for a measurement.
    static func height(_ count: Int, row: CGFloat, lined: Bool = true) -> CGFloat {
        count == 0 ? 0 : CGFloat(count) * row + CGFloat(count - 1) * gap + (lined ? line : 0)
    }

    /// What it draws, line by line, each a row's height: a row for each
    /// bookmark and folder; with icons only (`tiles`), the bookmarks between
    /// two folders share lines of square tiles, `row` wide, as many as fit
    /// in `room`, in the bar's order. A line of tiles holds no folder.
    static func lines(_ roots: [Bookmark], tiles: Bool, room: CGFloat, row: CGFloat) -> [[Bookmark]] {
        guard tiles else { return roots.map { [$0] } }
        let across = max(1, Int((room + gap) / (row + gap)))
        var lines: [[Bookmark]] = []
        var run: [Bookmark] = []
        for node in roots {
            if node.isFolder {
                if !run.isEmpty { lines.append(run); run = [] }
                lines.append([node])
            } else {
                run.append(node)
                if run.count == across { lines.append(run); run = [] }
            }
        }
        if !run.isEmpty { lines.append(run) }
        return lines
    }

    /// Show Icons Only, in the column: not with the column icons only,
    /// where every bookmark is a tile already.
    static func tiles(_ prefs: Preferences, compact: Bool) -> Bool {
        prefs.bookmarksIconsOnly && !compact
    }

    var body: some View {
        let tiles = SideBookmarks.tiles(prefs, compact: compact)
        let lines = SideBookmarks.lines(bookmarks.roots, tiles: tiles, room: room, row: prefs.sideRow)
        VStack(spacing: 0) {
            VStack(alignment: compact ? .center : .leading, spacing: SideBookmarks.gap) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if tiles, let first = line.first, !first.isFolder {
                        HStack(spacing: SideBookmarks.gap) {
                            ForEach(line) { node in
                                Row(browser: browser, prefs: prefs, bookmarks: bookmarks, node: node, compact: false, tile: true)
                            }
                        }
                    } else {
                        ForEach(line) { node in
                            Row(browser: browser, prefs: prefs, bookmarks: bookmarks, node: node, compact: compact)
                        }
                    }
                }
            }
            if lined {
                Rectangle()
                    .fill(Palette.hairline)
                    .frame(height: 1)
                    // As wide as the column's own lines (KeepLine).
                    .padding(.horizontal, compact ? 8 : 10)
                    .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private struct Row: View {
        @Environment(\.greys) private var greys
        let browser: Browser
        @ObservedObject var prefs: Preferences
        let bookmarks: Bookmarks
        let node: Bookmark
        let compact: Bool
        /// One of a line of tiles (Show Icons Only): its icon alone, its
        /// name on hover.
        var tile = false
        @State private var hovering = false

        private var url: URL? { node.url.flatMap(URL.init(string:)) }
        private var title: String { node.unnamed ? (node.host ?? node.title) : node.title }

        var body: some View {
            Group {
                if compact {
                    mark.frame(width: Metrics.iconTile, height: Metrics.iconTile)
                } else if tile {
                    mark.frame(width: prefs.sideRow, height: prefs.sideRow)
                } else {
                    HStack(spacing: 8) {
                        mark.frame(width: 15)
                        Text(title)
                            .font(.system(size: prefs.sideTitle))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        if node.isFolder {
                            // Opens as a menu, as on the bar: not a folder
                            // that folds open in place, as the pinned ones do.
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: prefs.sideRow)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(prefs.highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.75))
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering ? greys.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .onTapGesture {
                if node.isFolder {
                    BookmarkFolderPanel.show(folder: node, in: browser)
                } else if let url {
                    browser.openBookmark(url)
                }
            }
            .overlay {
                if let url {
                    MiddleClick { browser.pickBookmark(url, inNewTab: true) }
                } else if node.isFolder {
                    MiddleClick(command: true) { browser.openAll(node) }
                }
            }
            .onHover { hovering = $0 }
            .contextMenu { BookmarkActions(browser: browser, bookmarks: bookmarks, node: node, parentID: .some(nil)) }
            .help(compact ? title : tile ? BookmarksBar.Item.tip(node, iconsOnly: true) : (node.url ?? node.title))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(node.isFolder ? .isButton : .isLink)
        }

        @ViewBuilder
        private var mark: some View {
            if node.isFolder {
                Image(systemName: "folder")
                    .font(.system(size: compact ? 12 : 11))
                    .foregroundStyle(Palette.muted)
            } else {
                // Letters or icons, as the tabs show them; a tile its icon,
                // as on the bar.
                Mark(icon: tile || prefs.glyph == .icons ? Favicons.shared.cached(for: node.address) : nil,
                     letter: String((node.host ?? "•").prefix(1)).uppercased(), size: compact ? 16 : 15)
            }
        }
    }
}

/// Floating cascading menu for bookmark bar folders, sidebar folders and the
/// bar's » overflow button. AppKit's NSMenu tracking loop swallows right-clicks
/// on items, so a borderless non-activating panel (like FolderPeek) lets every
/// nested bookmark and subfolder open BookmarkActions on right-click (#1802).
@MainActor
enum BookmarkFolderPanel {
    static let didClose = Notification.Name("SearchBookmarkFolderPanelDidClose")

    enum Source: Equatable {
        case folder(Bookmark.ID)
        case overflow([Bookmark.ID])

        var key: String {
            switch self {
            case .folder(let id): return "folder:\(id.uuidString)"
            case .overflow: return "overflow"
            }
        }

        var parentID: Bookmark.ID? {
            switch self {
            case .folder(let id): return id
            case .overflow: return nil
            }
        }
    }

    private struct Level {
        let panel: Panel
        let source: Source
    }

    private static var levels: [Level] = []
    private static weak var browser: Browser?
    private static var rootKey: String?
    private static var lastClosed: (key: String, at: TimeInterval)?
    private static var pendingSubmenu: (id: Bookmark.ID, level: Int, work: DispatchWorkItem)?
    private static var monitor: Any?
    private static var observers: [Any] = []
    private static var trackingMenus: Set<ObjectIdentifier> = []

    static var isShown: Bool { !levels.isEmpty }
    static var levelCount: Int { levels.count }

    static func isShown(in candidate: Browser) -> Bool {
        !levels.isEmpty && browser === candidate
    }

    /// Resolves the items for a panel source in O(N) over top-level roots for
    /// overflow so large bookmark bars never do O(N²) per-id DFS lookups.
    static func resolvedNodes(for source: Source, in bookmarks: Bookmarks) -> [Bookmark] {
        switch source {
        case .folder(let id):
            return bookmarks.bookmark(id)?.children ?? []
        case .overflow(let ids):
            let wanted = Set(ids)
            return bookmarks.roots.filter { wanted.contains($0.id) }
        }
    }

    static func show(folder: Bookmark, in browser: Browser) {
        show(source: .folder(folder.id), in: browser, fallback: { BookmarkMenu.shared.popUp(folder) })
    }

    static func show(overflow nodes: [Bookmark], in browser: Browser) {
        show(source: .overflow(nodes.map(\.id)), in: browser,
             fallback: { BookmarkMenu.shared.popUp(nodes, title: "More Bookmarks") })
    }

    private static func show(source: Source, in browser: Browser, fallback: () -> Void) {
        let key = "\(ObjectIdentifier(browser)):\(source.key)"
        if let closed = lastClosed, closed.key == key,
           ProcessInfo.processInfo.systemUptime - closed.at < 0.25 {
            lastClosed = nil
            return
        }
        lastClosed = nil
        if rootKey == key, !levels.isEmpty {
            hide(rememberToggle: false)
            return
        }
        guard let window = browser.window else {
            fallback()
            return
        }
        hide(rememberToggle: false)
        self.browser = browser
        self.rootKey = key
        let pointer = NSEvent.mouseLocation
        let visible = screenFrame(containing: pointer, fallback: window)
        let panel = makePanel(source: source, level: 0, in: browser, window: window, visible: visible)
        let origin = placeRoot(size: panel.frame.size, at: pointer, in: visible)
        panel.setFrameOrigin(origin)
        window.addChildWindow(panel, ordered: .above)
        levels = [Level(panel: panel, source: source)]
        installMonitors(for: window, bookmarks: browser.bookmarks)
    }

    static func hoverSubfolder(_ folder: Bookmark, level: Int, beside rect: NSRect, immediately: Bool = false) {
        guard trackingMenus.isEmpty else { return }
        pendingSubmenu?.work.cancel()
        pendingSubmenu = nil
        if levels.indices.contains(level + 1), levels[level + 1].source == .folder(folder.id) { return }
        // Guard against cycles if malformed data nests a folder inside itself.
        if levels.prefix(level + 1).contains(where: { $0.source == .folder(folder.id) }) { return }
        let open = {
            guard trackingMenus.isEmpty, let browser, let window = browser.window,
                  levels.indices.contains(level) else { return }
            closeLevels(from: level + 1)
            let anchor = NSPoint(x: rect.midX, y: rect.midY)
            let visible = screenFrame(containing: anchor, fallback: window)
            let panel = makePanel(source: .folder(folder.id), level: level + 1, in: browser, window: window, visible: visible)
            let origin = placeSubmenu(size: panel.frame.size, beside: rect, in: visible)
            panel.setFrameOrigin(origin)
            window.addChildWindow(panel, ordered: .above)
            levels.append(Level(panel: panel, source: .folder(folder.id)))
        }
        if immediately {
            open()
        } else {
            let work = DispatchWorkItem {
                MainActor.assumeIsolated {
                    pendingSubmenu = nil
                    open()
                }
            }
            pendingSubmenu = (folder.id, level, work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
        }
    }

    static func cancelPending(for folderID: Bookmark.ID, level: Int) {
        guard let pending = pendingSubmenu, pending.id == folderID, pending.level == level else { return }
        pending.work.cancel()
        pendingSubmenu = nil
    }

    static func hoverBookmark(level: Int) {
        guard trackingMenus.isEmpty else { return }
        pendingSubmenu?.work.cancel()
        pendingSubmenu = nil
        closeLevels(from: level + 1)
    }

    static func hide(rememberToggle: Bool = false) {
        pendingSubmenu?.work.cancel()
        pendingSubmenu = nil
        let closingBrowser = browser
        let wasShown = !levels.isEmpty
        if rememberToggle, let key = rootKey {
            lastClosed = (key, ProcessInfo.processInfo.systemUptime)
        } else {
            lastClosed = nil
        }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        trackingMenus.removeAll()
        closeLevels(from: 0)
        rootKey = nil
        browser = nil
        if wasShown, let closingBrowser {
            NotificationCenter.default.post(name: didClose, object: closingBrowser)
        }
    }

    static func placeRoot(size: CGSize, at point: NSPoint, in visible: NSRect?) -> NSPoint {
        var origin = NSPoint(x: point.x, y: point.y - size.height)
        guard let visible else { return origin }
        if origin.y < visible.minY + 4 {
            origin.y = min(visible.maxY - size.height - 4, point.y)
        }
        origin.x = max(visible.minX + 4, min(origin.x, visible.maxX - size.width - 4))
        origin.y = max(visible.minY + 4, min(origin.y, visible.maxY - size.height - 4))
        return origin
    }

    static func placeSubmenu(size: CGSize, beside row: NSRect, in visible: NSRect?) -> NSPoint {
        var x = row.maxX - 4
        var y = row.maxY + 6 - size.height
        guard let visible else { return NSPoint(x: x, y: y) }
        if x + size.width > visible.maxX - 4 {
            x = row.minX - size.width + 4
        }
        x = max(visible.minX + 4, min(x, visible.maxX - size.width - 4))
        y = max(visible.minY + 4, min(y, visible.maxY - size.height - 4))
        return NSPoint(x: x, y: y)
    }

    private static func screenFrame(containing point: NSPoint, fallback window: NSWindow) -> NSRect? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            ?? window.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
    }

    private static func closeLevels(from index: Int) {
        guard index < levels.count else { return }
        for level in levels[index...].reversed() {
            level.panel.parent?.removeChildWindow(level.panel)
            level.panel.orderOut(nil)
        }
        levels.removeSubrange(index...)
    }

    private static func makePanel(source: Source, level: Int, in browser: Browser,
                                  window: NSWindow, visible: NSRect?) -> Panel {
        let maxHeight = min(CGFloat(480), max(CGFloat(160), (visible?.height ?? 600) - 80))
        let view = BookmarkFolderList(browser: browser, bookmarks: browser.bookmarks,
                                      source: source, level: level, maxHeight: maxHeight)
        let host = Host(rootView: AnyView(view))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let panel = Panel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = true
        panel.appearance = window.appearance
        return panel
    }

    private static func installMonitors(for window: NSWindow, bookmarks: Bookmarks) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { event in
            let isKey = event.type == .keyDown
            let isEscape = isKey && event.keyCode == 53
            let eventWindow = event.window
            let consume = MainActor.assumeIsolated { () -> Bool in
                guard !levels.isEmpty else { return false }
                guard trackingMenus.isEmpty else { return false }
                if isKey {
                    hide(rememberToggle: false)
                    return isEscape
                }
                if !levels.contains(where: { $0.panel === eventWindow }) {
                    hide(rememberToggle: true)
                }
                return false
            }
            return consume ? nil : event
        }
        let center = NotificationCenter.default
        // Delivered synchronously (queue: nil) so trackingMenus updates before
        // any pending submenu timer or window-change event can race it.
        observers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { hide(rememberToggle: false) }
            },
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in
                MainActor.assumeIsolated { hide(rememberToggle: false) }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: nil) { _ in
                MainActor.assumeIsolated {
                    if trackingMenus.isEmpty { hide(rememberToggle: false) }
                }
            },
            center.addObserver(forName: NSWindow.willMiniaturizeNotification, object: window, queue: nil) { _ in
                MainActor.assumeIsolated { hide(rememberToggle: false) }
            },
            center.addObserver(forName: Bookmarks.saved, object: bookmarks, queue: nil) { _ in
                MainActor.assumeIsolated {
                    if trackingMenus.isEmpty { hide(rememberToggle: false) }
                }
            },
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    guard let menu = note.object as? NSMenu else { return }
                    // Opening the macOS menu bar dismisses our floating panel
                    // rather than pinning it beside the main menu.
                    if menu === NSApp.mainMenu {
                        hide(rememberToggle: false)
                        return
                    }
                    pendingSubmenu?.work.cancel()
                    pendingSubmenu = nil
                    trackingMenus.insert(ObjectIdentifier(menu))
                }
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    if let menu = note.object as? NSMenu { trackingMenus.remove(ObjectIdentifier(menu)) }
                }
            },
        ]
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// Takes left and right clicks immediately though its panel never becomes key.
    private final class Host: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

private struct BookmarkFolderList: View {
    let browser: Browser
    let bookmarks: Bookmarks
    let source: BookmarkFolderPanel.Source
    let level: Int
    let maxHeight: CGFloat

    private static let width: CGFloat = 240
    private static let rowHeight: CGFloat = 26

    private var nodes: [Bookmark] {
        BookmarkFolderPanel.resolvedNodes(for: source, in: bookmarks)
    }

    private var folder: Bookmark? {
        guard case .folder(let id) = source else { return nil }
        return bookmarks.bookmark(id)
    }

    private var showsOpenAll: Bool {
        guard let folder else { return false }
        return BookmarkActions.hasMultipleDirectURLs(in: folder)
    }

    var body: some View {
        let items = nodes
        let listHeight = min(maxHeight, CGFloat(max(items.count, 1)) * Self.rowHeight + 12)
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("Empty")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.faint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(items) { node in
                            BookmarkFolderRow(
                                browser: browser,
                                bookmarks: bookmarks,
                                node: node,
                                parentID: source.parentID,
                                level: level
                            )
                        }
                    }
                    .padding(6)
                }
                .frame(height: listHeight)
            }
            if showsOpenAll, let folder {
                Divider().overlay(Palette.hairline)
                BookmarkFolderFoot(title: "Open All in New Tabs", level: level) {
                    BookmarkFolderPanel.hide(rememberToggle: false)
                    browser.openAll(folder)
                }
                .padding(6)
            }
        }
        .frame(width: Self.width, alignment: .leading)
        .background(Palette.ground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .padding(1)
    }
}

private struct BookmarkFolderRow: View {
    let browser: Browser
    let bookmarks: Bookmarks
    let node: Bookmark
    let parentID: Bookmark.ID?
    let level: Int

    @State private var hovering = false
    @State private var spot = FolderPeek.Spot()

    private var url: URL? { BookmarkActions.openableURL(for: node) }

    var body: some View {
        HStack(spacing: 8) {
            if node.isFolder {
                Mark(icon: nil, letter: "", size: 15)
                    .overlay(
                        Image(systemName: "folder.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.muted)
                    )
            } else {
                Mark(icon: Favicons.shared.cached(for: node.address),
                     letter: String((node.host ?? "•").prefix(1)).uppercased(), size: 15)
            }
            Text(node.label)
                .font(.system(size: 12.5))
                .foregroundStyle(node.unnamed ? Palette.muted : Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if node.isFolder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Palette.faint)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 25)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Palette.wash : .clear))
        .background(FolderPeek.Holder(spot: spot))
        .contentShape(Rectangle())
        .onTapGesture {
            if node.isFolder {
                openSubfolder(immediately: true)
            } else if let url {
                BookmarkFolderPanel.hide(rememberToggle: false)
                browser.openBookmark(url)
            }
        }
        .overlay {
            if let url {
                MiddleClick(firstMouse: true) {
                    if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                        BookmarkFolderPanel.hide(rememberToggle: false)
                    }
                    browser.pickBookmark(url, inNewTab: true)
                }
            } else if node.isFolder {
                MiddleClick(command: true, firstMouse: true) {
                    BookmarkFolderPanel.hide(rememberToggle: false)
                    browser.openAll(node)
                }
            }
        }
        .onHover { inside in
            hovering = inside
            if !inside {
                if node.isFolder { BookmarkFolderPanel.cancelPending(for: node.id, level: level) }
                return
            }
            if node.isFolder {
                openSubfolder(immediately: false)
            } else {
                BookmarkFolderPanel.hoverBookmark(level: level)
            }
        }
        .contextMenu {
            BookmarkActions(
                browser: browser,
                bookmarks: bookmarks,
                node: node,
                parentID: .some(parentID),
                dismiss: { BookmarkFolderPanel.hide(rememberToggle: false) }
            )
        }
        .help(node.url ?? node.label)
    }

    private func openSubfolder(immediately: Bool) {
        guard let view = spot.view, let window = view.window else { return }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        BookmarkFolderPanel.hoverSubfolder(node, level: level, beside: rect, immediately: immediately)
    }
}

private struct BookmarkFolderFoot: View {
    let title: String
    let level: Int
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: 25)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Palette.wash : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: act)
        .onHover { inside in
            hovering = inside
            if inside { BookmarkFolderPanel.hoverBookmark(level: level) }
        }
    }
}
