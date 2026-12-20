import SwiftUI

extension Browser {
    /// The bar above the page, as asked for the tab on screen and the fold.
    var bookmarksBarForTab: Bool {
        guard prefs.bookmarksBar else {
            return false
        }
        // Folded away, the bar goes with the tabs, except on a new tab when
        // it is asked for on new tabs only: there it is the way to the
        // bookmarks with the column out of sight (#1625). With the address in
        // its row above the page, that row stays when the column folds, and
        // the bar stays under it, as in other browsers (reported by email).
        if folded, !prefs.toolbar {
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
// bookmarks bar only on new tabs, or under the address's row above the page. A video filling the screen takes the bar away.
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
        guard all > open else {
            return widths.count
        }
        var end: CGFloat = 0
        for (index, width) in widths.enumerated() {
            end += (index == 0 ? 0 : gap) + width
            if end > open - more {
                return index
            }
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
                            BookmarkMenu.shared.popUp(node)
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
                    .contextMenu { BookmarkActions(browser: browser, bookmarks: bookmarks, node: node) }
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
                More { BookmarkMenu.shared.popUp(hidden, title: "More Bookmarks") }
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
                set: { browser.prefs.bookmarksIconsOnly = $0 }
            ))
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
                    if browser.homeCanShow {
                        HomeBlend(mix: browser.washMix, atRest: browser.homeBehindChrome) {
                            ground == .frame ? Palette.frame : Palette.ground
                        } home: {
                            Palette.ground.opacity(HomeBackground.chromeTint)
                        }
                    } else if !browser.glassy {
                        ground == .frame ? Palette.frame : Palette.ground
                    }
                    // The tabs' wash carried on under them, or the colour
                    // stopped at the bar's edge.
                    if !browser.glassy {
                        SpaceWash(look: browser.chromeWash, mix: browser.washMix)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if ground == .own {
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
        }
        // On a Bold space, its greys, unless the bar has a ground of its own.
        .transformEnvironment(\.greys) {
            if browser.boldGround && ground != .own {
                $0 = .bold
            }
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
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovering ? Palette.hover : .clear)
                )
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
        /// Drawn again when an icon arrives (Favicons.arrivals).
        @ObservedObject private var arrivals = Favicons.shared.arrivals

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
                    Mark(
                        icon: Favicons.shared.cached(for: node.address),
                        letter: String((node.host ?? "•").prefix(1)).uppercased(),
                        size: 13
                    )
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

/// What a right-click on a bookmark or a folder offers, on the bar above the
/// page and in the column alike (SideBookmarks), and in the list under the
/// bookmark button and the manager (BookmarkOutline, #1802).
struct BookmarkActions: View {
    let browser: Browser
    let bookmarks: Bookmarks
    let node: Bookmark

    /// Whether `node` sits in a folder rather than at the top level, so
    /// Move to can take it out.
    static func inFolder(_ node: Bookmark, _ roots: [Bookmark]) -> Bool {
        !roots.contains { $0.id == node.id }
    }

    var body: some View {
        if node.isFolder {
            folderMenu(node)
        } else if let url = node.url.flatMap(URL.init(string:)) {
            bookmarkMenu(node, url)
        }
    }

    @ViewBuilder
    func bookmarkMenu(_ node: Bookmark, _ url: URL) -> some View {
        Button("Open in New Tab") { browser.pickBookmark(url, inNewTab: true) }
        Button("Open in New Window") { browser.openInNewWindow([url]) }
        if browser.prefs.splitView {
            Button("Open in Split View") { browser.openInSplit(url) }
        }
        Button("Open in Private Tab") { browser.openShy(url) }
        if let browsers = OtherBrowsers(url, from: browser.tabInFront, enabled: browser.prefs.offersOtherBrowsers) {
            browsers.menu
        }
        Divider()
        Button("Rename…") { bookmarks.askRename(node) }
        Button("Edit Address…") { bookmarks.askAddress(node) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        }
        Divider()
        moveMenu(node)
        Button("Remove", role: .destructive) { bookmarks.askRemove(node) }
    }

    @ViewBuilder
    func folderMenu(_ node: Bookmark) -> some View {
        let urls = (node.children ?? []).compactMap { $0.url.flatMap(URL.init(string:)) }
        Button("Open All in New Tabs") { browser.openAll(node) }
            .disabled(urls.isEmpty)
        Button("Open All in New Window") { browser.openInNewWindow(urls) }
            .disabled(urls.isEmpty)
        if browser.prefs.usesTabGroups {
            Button("Open All in Tab Group") { browser.openInTabGroup(urls, named: node.title) }
                .disabled(urls.isEmpty)
        }
        Divider()
        Button("Rename…") { bookmarks.askRename(node) }
        Button("New Folder Inside…") { bookmarks.askNewFolder(in: node.id) }
        Divider()
        moveMenu(node)
        Button("Remove", role: .destructive) { bookmarks.askRemove(node) }
    }

    @ViewBuilder
    func moveMenu(_ node: Bookmark) -> some View {
        let targets = Bookmarks.folders(bookmarks.roots).filter { !Bookmarks.holds($0.node.id, node) }
        let inFolder = BookmarkActions.inFolder(node, bookmarks.roots)
        if !targets.isEmpty || inFolder {
            Menu("Move to") {
                // Out of its folder, as the manager's menu always offered.
                if inFolder {
                    Button("Top Level") { bookmarks.move(node.id, into: nil) }
                    if !targets.isEmpty {
                        Divider()
                    }
                }
                ForEach(targets, id: \.node.id) { target in
                    Button(String(repeating: "   ", count: target.depth) + target.node.title) {
                        bookmarks.move(node.id, into: target.node.id)
                    }
                }
            }
        }
    }
}

/// The bookmarks bar at the top of the column (Settings › Appearance › Tabs
/// › Show the bookmarks bar in the sidebar), in every space, before the pinned rows:
/// a row for each bookmark and folder on the bar, and a line under them.
/// A bookmark opens as it does from the bar; a folder opens inline, what
/// it holds indented under it, rather than as the bar's menu. With the
/// column icons only, each is a tile, its name the tooltip, and a folder
/// opens as the bar's menu, with no room to set anything in. With the bar's own Show Icons Only, the bookmarks between two
/// folders are tiles side by side, as many as fit across, and the folders
/// keep their rows and names, as on the bar.
struct SideBookmarks: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    let bookmarks: Bookmarks
    var compact = false
    /// With the column of icons opened over the page (Preferences.iconsOpened):
    /// each mark's name in the room beside it. The marks keep their lines and
    /// their heights, so opening the names moves nothing down the column.
    var names = false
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

    /// One line of it, a row's height: a bookmark or a folder, or with
    /// icons only a run of bookmarks as tiles; `depth` folders in.
    struct Line {
        var nodes: [Bookmark]
        var depth = 0
    }

    /// How far a line one folder deeper is set in.
    static let indent: CGFloat = 14
    /// With folders open in place, how far a line of tiles is set in: past
    /// the chevron's room, its icons under the folders' (a row's 10 of
    /// margin, the chevron's 8 and 4 after it, less half a tile's air).
    static let treeGutter: CGFloat = 16

    /// What it draws, line by line, each a row's height: a row for each
    /// bookmark and folder; with icons only (`tiles`), the bookmarks between
    /// two folders share lines of square tiles, `row` wide, as many as fit
    /// in `room`, in the bar's order. A line of tiles holds no folder.
    /// With `open`, the folders in it are
    /// open in place, what they hold on the lines straight after, set in.
    static func lines(
        _ roots: [Bookmark],
        tiles: Bool,
        room: CGFloat,
        row: CGFloat,
        open: Set<Bookmark.ID>? = nil
    ) -> [Line] {
        var lines: [Line] = []
        func walk(_ nodes: [Bookmark], depth: Int) {
            let set = indent * CGFloat(depth) + (open == nil ? 0 : treeGutter)
            let across = max(1, Int((room - set + gap) / (row + gap)))
            var run: [Bookmark] = []
            for node in nodes {
                if node.isFolder || !tiles {
                    if !run.isEmpty {
                        lines.append(Line(nodes: run, depth: depth))
                        run = []
                    }
                    lines.append(Line(nodes: [node], depth: depth))
                    if node.isFolder, let open, open.contains(node.id) {
                        walk(node.children ?? [], depth: depth + 1)
                    }
                } else {
                    run.append(node)
                    if run.count == across {
                        lines.append(Line(nodes: run, depth: depth))
                        run = []
                    }
                }
            }
            if !run.isEmpty {
                lines.append(Line(nodes: run, depth: depth))
            }
        }
        walk(roots, depth: 0)
        return lines
    }

    /// The folders open in place, or nil while they open as menus: with
    /// the column icons only, too narrow to set anything in.
    static func open(_ bookmarks: Bookmarks, compact: Bool) -> Set<Bookmark.ID>? {
        compact ? nil : bookmarks.sideOpen
    }

    /// Show Icons Only, in the column: not with the column icons only,
    /// where every bookmark is a tile already.
    static func tiles(_ prefs: Preferences, compact: Bool) -> Bool {
        prefs.bookmarksIconsOnly && !compact
    }

    var body: some View {
        let tiles = SideBookmarks.tiles(prefs, compact: compact)
        let open = SideBookmarks.open(bookmarks, compact: compact)
        let lines = SideBookmarks.lines(bookmarks.roots, tiles: tiles, room: room, row: prefs.sideRow, open: open)
        VStack(spacing: 0) {
            VStack(alignment: compact && !names ? .center : .leading, spacing: SideBookmarks.gap) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Group {
                        if tiles, let first = line.nodes.first, !first.isFolder {
                            HStack(spacing: SideBookmarks.gap) {
                                ForEach(line.nodes) { node in
                                    Row(
                                        browser: browser,
                                        prefs: prefs,
                                        bookmarks: bookmarks,
                                        node: node,
                                        compact: false,
                                        tile: true
                                    )
                                }
                            }
                            .padding(.leading, open == nil ? 0 : SideBookmarks.treeGutter)
                        } else {
                            ForEach(line.nodes) { node in
                                Row(
                                    browser: browser,
                                    prefs: prefs,
                                    bookmarks: bookmarks,
                                    node: node,
                                    compact: compact,
                                    tree: open != nil,
                                    isOpen: open?.contains(node.id) == true,
                                    named: names
                                )
                            }
                        }
                    }
                    .padding(.leading, SideBookmarks.indent * CGFloat(line.depth))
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
        /// A folder folds open in place: not with the column icons only.
        var tree = false
        var isOpen = false
        /// Its name beside its mark (the icons opened over the page).
        var named = false
        @State private var hovering = false
        /// Drawn again when an icon arrives (Favicons.arrivals).
        @ObservedObject private var arrivals = Favicons.shared.arrivals

        private var url: URL? {
            node.url.flatMap(URL.init(string:))
        }
        private var title: String {
            node.unnamed ? (node.host ?? node.title) : node.title
        }

        var body: some View {
            Group {
                if compact, named {
                    HStack(spacing: 8) {
                        mark.frame(width: Metrics.iconTile, height: Metrics.iconTile)
                        Text(title)
                            .font(.system(size: prefs.sideTitle))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .padding(.trailing, 10)
                    .frame(height: Metrics.iconTile)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if compact {
                    mark.frame(width: Metrics.iconTile, height: Metrics.iconTile)
                } else if tile {
                    mark.frame(width: prefs.sideRow, height: prefs.sideRow)
                } else {
                    HStack(spacing: 8) {
                        if tree {
                            // Folds open in place, as the pinned folders do.
                            // A bookmark keeps the chevron's room empty, so
                            // every icon and name at one depth lines up, as
                            // in a Finder list.
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(greys.bold ? greys.muted : Palette.muted)
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .opacity(node.isFolder ? 1 : 0)
                                .frame(width: 8)
                                .padding(.trailing, -4)
                        }
                        mark.frame(width: 15)
                        Text(title)
                            .font(.system(size: prefs.sideTitle))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: prefs.sideRow)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .foregroundStyle(
                greys.bold ? (hovering ? Palette.ink : greys.muted) : prefs
                    .highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.75)
            )
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering ? greys.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .onTapGesture {
                if node.isFolder && tree {
                    withAnimation(Motion.glide) { bookmarks.toggleSideOpen(node.id) }
                } else if node.isFolder {
                    BookmarkMenu.shared.popUp(node)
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
            .contextMenu { BookmarkActions(browser: browser, bookmarks: bookmarks, node: node) }
            .help(
                compact && !named ? title : tile ? BookmarksBar.Item
                    .tip(node, iconsOnly: true) : (node.url ?? node.title)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(node.isFolder ? .isButton : .isLink)
            .accessibilityValue(tree && node.isFolder ? (isOpen ? "Open" : "Folded") : "")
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
                Mark(
                    icon: tile || prefs.glyph == .icons ? Favicons.shared.cached(for: node.address) : nil,
                    letter: String((node.host ?? "•").prefix(1)).uppercased(),
                    size: compact ? 16 : 15
                )
            }
        }
    }
}
