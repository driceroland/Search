import SwiftUI

// Bookmarks and Downloads in the column (Open Bookmarks and Open Downloads ›
// In the column, in Settings), each on its own: pages of the column before
// the first space, Downloads furthest out, in the order of their buttons in
// the foot. They belong to no space, so whichever space is on screen moves
// aside for them and comes back after. The buttons bring them, and so do
// two fingers past the first space (SpaceSwipe.columnPageStep).
//
// A page is made when it comes and let go once the spaces are back, so
// nothing of it is drawn while they slide. Never shown, never made.

/// The pages, in their order along the column.
enum ColumnPage: CaseIterable {
    case downloads, bookmarks
}

extension Preferences {
    /// Whether `page` is to open in the column, and there is a column of
    /// titles for it to be a page of.
    func inColumn(_ page: ColumnPage) -> Bool {
        guard sidebar, !iconColumn else { return false }
        switch page {
        case .downloads: return downloadsOpening == .column
        case .bookmarks: return bookmarksOpening == .column
        }
    }

    /// The Bookmarks button: always with its page in the column, as Downloads'
    /// is, so the swipe never brings a page with no button. Otherwise as ticked.
    var bookmarkDoorShown: Bool { !hidesBookmarksDoor || inColumn(.bookmarks) }
}

extension Motion {
    /// The pages' push: short and with no overshoot, which would show the
    /// edge of what is beyond, the list there before the eye looks for it.
    static var columnPageSlide: Animation? {
        reduced ? nil : light ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 1)
    }
}

extension Browser {
    /// Whether the button and the swipe bring `page`: its setting on, the
    /// tabs down a side with their titles, and the column in sight, in its
    /// place or slid out over the page while folded (Fold.swift), as it
    /// always is with the column hidden until the pointer is at its edge.
    /// Never in a site's pop-up, which has no column: ⇧⌘J there did nothing.
    func hasColumnPage(_ page: ColumnPage) -> Bool {
        !isPopup && (!folded || peeking) && prefs.inColumn(page)
    }

    func showColumnPage(_ page: ColumnPage?) {
        guard columnPage != page else { return }
        columnPageMoving = true
        withAnimation(Motion.columnPageSlide, completionCriteria: .logicallyComplete) {
            columnPage = page
        } completion: { [weak self] in
            // Only the last of several quick ones: an earlier one ending
            // under a later one is still on its way.
            guard let self, columnPage == page else { return }
            columnPageMoving = false
        }
    }

    /// The page on screen gone from the column: its setting off, the column
    /// to icons or the tabs to the top. Nothing moves, as the column it was
    /// in may be gone, and it isn't back when the column is.
    func dropColumnPageGone() {
        guard let columnPage, !prefs.inColumn(columnPage) else { return }
        self.columnPage = nil
        columnPageMoving = false
    }

    /// The pages in their order, those turned on.
    var columnPageOrder: [ColumnPage] { ColumnPage.allCases.filter(hasColumnPage) }

    /// A button: its page, or back to the space if it is the one on screen.
    func toggleColumnPage(_ page: ColumnPage) {
        showColumnPage(columnPage == page ? nil : page)
    }

    /// One step along Downloads, Bookmarks and the spaces, from a page or
    /// from the first space; `step` 1 toward the spaces, -1 away. False
    /// when the step is not the pages' to take.
    func columnPageStep(_ step: Int, atFirstSpace: Bool) -> Bool {
        let order = columnPageOrder
        if let at = columnPage.flatMap(order.firstIndex(of:)) {
            let next = at + step
            if next >= order.count { showColumnPage(nil) } else if next >= 0 { showColumnPage(order[next]) }
            return true
        }
        guard step == -1, atFirstSpace, let nearest = order.last else { return false }
        showColumnPage(nearest)
        return true
    }
}

/// The pages, laid over the column's rows where they stand and pushed
/// along with them. Handed what it shows rather than watching the window,
/// whose every change (a title, a load) would draw them again unseen.
private struct ColumnPageSheets: View {
    let browser: Browser
    let columnPage: ColumnPage?
    let order: [ColumnPage]
    let at: Int
    let width: CGFloat
    let inSight: Bool
    @State private var made: Set<ColumnPage> = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(order.enumerated()), id: \.element) { index, which in
                if made.contains(which) {
                    page(which)
                        .padding(.horizontal, 10)
                        .frame(width: width, alignment: .topLeading)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .offset(x: CGFloat(index - at) * width)
                        .allowsHitTesting(columnPage == which)
                        .accessibilityHidden(columnPage != which)
                }
            }
        }
        .onChange(of: columnPage, initial: true) { _, page in
            guard let page, let to = order.firstIndex(of: page) else { return }
            // The pages passed on the way too: they go by in sight.
            made.formUnion(order[to...])
        }
        .onChange(of: inSight) { _, inSight in
            if !inSight { made = [] }
        }
    }

    @ViewBuilder
    private func page(_ which: ColumnPage) -> some View {
        switch which {
        case .downloads: DownloadsPage(browser: browser, prefs: browser.prefs, fetches: browser.fetches, loot: browser.loot)
        case .bookmarks: BookmarksPage(browser: browser, prefs: browser.prefs)
        }
    }
}

/// The spaces' rows standing aside for the pages, the pages laid over where
/// the rows were, both moving as one. Clipped to the column only while a
/// page is in sight or on its way, so nothing else in the column (a pin
/// carried out, a menu) is ever cut off. With neither page turned on, the
/// rows as they are and nothing more.
struct ColumnPagePush: ViewModifier {
    let browser: Browser
    let columnPage: ColumnPage?
    let moving: Bool
    let order: [ColumnPage]
    let width: CGFloat

    @MainActor init(browser: Browser, width: CGFloat) {
        self.browser = browser
        columnPage = browser.columnPage
        moving = browser.columnPageMoving
        // By the settings alone, not whether the column is in sight: a
        // folded column slid out and back must not lay its rows out anew.
        order = ColumnPage.allCases.filter(browser.prefs.inColumn)
        self.width = width
    }

    func body(content: Content) -> some View {
        if order.isEmpty {
            content
        } else {
            let at = columnPage.flatMap(order.firstIndex(of:)) ?? order.count
            let inSight = columnPage != nil || moving
            content
                .offset(x: CGFloat(order.count - at) * width)
                // Undrawn while a page is up and still: they lie aside then,
                // and the column slid away as a whole (Fold) showed them.
                .opacity(columnPage != nil && !moving ? 0 : 1)
                .allowsHitTesting(columnPage == nil)
                .overlay(alignment: .topLeading) {
                    // The rows' room stands 10 in from each edge of the column;
                    // the pages, as a space's, take its whole width.
                    ColumnPageSheets(browser: browser, columnPage: columnPage, order: order, at: at, width: width, inSight: inSight)
                        .padding(.horizontal, -10)
                        // Out of sight once the spaces are back: the column
                        // isn't clipped then, and they would lie over the page.
                        .opacity(inSight ? 1 : 0)
                }
                .clipShape(ColumnClip(open: !inSight))
        }
    }
}

/// The column's own width, or, open, as far as anything reaches.
private struct ColumnClip: Shape {
    let open: Bool

    func path(in rect: CGRect) -> Path {
        Path(open ? rect.insetBy(dx: -10_000, dy: -10_000) : rect.insetBy(dx: -10, dy: -10_000))
    }
}

/// A page's name over its rows, as a space's is (SpaceHeading), with what
/// it offers at the far end.
private struct PageHeading<Doors: View>: View {
    let symbol: String
    let name: String
    let size: CGFloat
    @ViewBuilder let doors: Doors

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: size - 1, weight: .medium))
                .foregroundStyle(Palette.muted)
                .frame(width: 16)
            Text(name)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
            Spacer(minLength: 0)
            doors
        }
        .padding(.leading, 10)
        // Its button over the rows' own, at a row's end (PageRow).
        .padding(.trailing, PageRow<EmptyView, EmptyView>.trailing)
        .frame(height: SpaceHeading.height)
        .padding(.bottom, 2)
    }
}

/// What a page says when it has nothing to list.
private struct PageNote: View {
    let text: String
    let prefs: Preferences

    var body: some View {
        Text(text)
            .font(.system(size: prefs.sideTitle))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 10)
            .frame(height: prefs.sideRow)
    }
}

/// One line of a page, as a tab's row is: its icon, its name, and what it
/// says at the end, washed under the pointer.
private struct PageRow<Icon: View, End: View>: View {
    @Environment(\.greys) private var greys
    let name: String
    let height: CGFloat
    let size: CGFloat
    var faint = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let end: (Bool) -> End
    let act: () -> Void
    @State private var hovering = false

    /// From a row's end to the button at its end.
    static var trailing: CGFloat { 6 }

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                icon.frame(width: 16, height: 16)
                Text(name)
                    .font(.system(size: size))
                    .foregroundStyle(faint ? greys.faint : hovering ? Palette.ink : greys.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                end(hovering)
            }
            .padding(.leading, 10)
            .padding(.trailing, Self.trailing)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering ? greys.hover : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// Downloads: those under way, then those done, newest first, as rows.
private struct DownloadsPage: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var fetches: Fetches
    @ObservedObject var loot: Loot

    var body: some View {
        let current = fetches.entries.filter { $0.profile == browser.profileID }
        VStack(alignment: .leading, spacing: 0) {
            PageHeading(symbol: "arrow.down.circle", name: "Downloads", size: prefs.sideTitle) {
                Door(icon: "folder", help: "Open the Downloads Folder") { NSWorkspace.shared.open(browser.downloadsFolder) }
            }
            if current.isEmpty && loot.kept.isEmpty {
                PageNote(text: "Nothing downloaded yet", prefs: prefs)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(current) { entry in
                            FetchLine(browser: browser, prefs: prefs, entry: entry)
                        }
                        ForEach(loot.kept) { keep in
                            PageRow(name: keep.name, height: prefs.sideRow, size: prefs.sideTitle, faint: !keep.stillThere) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: keep.path)).resizable()
                            } end: { hovering in
                                if hovering {
                                    Door(icon: "magnifyingglass", help: "Show in Finder") { loot.reveal(keep) }
                                }
                            } act: {
                                loot.open(keep)
                            }
                            .contextMenu {
                                Button("Open") { loot.open(keep) }
                                Button("Show in Finder") { loot.reveal(keep) }
                                Divider()
                                Button("Remove from List") { loot.forget(keep) }
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }
}

/// A download under way: its name, and how far it has come at the end.
private struct FetchLine: View {
    let browser: Browser
    let prefs: Preferences
    @ObservedObject var entry: FetchEntry

    var body: some View {
        PageRow(name: entry.name, height: prefs.sideRow, size: prefs.sideTitle) {
            Image(systemName: "arrow.down")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
        } end: { _ in
            Text(entry.fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "…")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Palette.muted)
                .padding(.trailing, 4)
        } act: {}
        .contextMenu {
            Button("Cancel") { browser.cancelDownload(entry) }
        }
    }
}

/// Every bookmark, as the list under the bookmark button has them. The
/// bookmarks are watched by reading them (Observation), the window not at all.
private struct BookmarksPage: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @State private var expanded: Set<Bookmark.ID>

    init(browser: Browser, prefs: Preferences) {
        self.browser = browser
        self.prefs = prefs
        _expanded = State(initialValue: BookmarksDropdown.opening(browser.bookmarks.roots))
    }

    var body: some View {
        let bookmarks = browser.bookmarks
        VStack(alignment: .leading, spacing: 0) {
            PageHeading(symbol: "bookmark", name: "Bookmarks", size: prefs.sideTitle) {
                KeepDoor(browser: browser)
            }
            if bookmarks.isEmpty {
                PageNote(text: "No bookmarks yet", prefs: prefs)
            } else {
                ScrollView {
                    BookmarkOutline(bookmarks: bookmarks, expanded: $expanded, browser: browser, commandClickInNewTab: true) { url in
                        open(url, inNewTab: false)
                    } openInNewTab: { url in
                        open(url, inNewTab: true)
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }
}

extension BookmarksPage {
    /// A bookmark picked: the page goes, for the tab it opened in to be in
    /// sight. One opened behind (⌘-click) leaves it up, for the next.
    func open(_ url: URL, inNewTab: Bool) {
        if browser.pickBookmark(url, inNewTab: inNewTab) { browser.showColumnPage(nil) }
    }
}

/// Save to Bookmarks, or Edit This Bookmark on a page kept: the one view that
/// follows the tab in front, as the bookmark button does.
private struct KeepDoor: View {
    @ObservedObject var browser: Browser

    var body: some View {
        Door(icon: browser.pageKept ? "bookmark.fill" : "plus",
             help: browser.pageKept ? "Edit This Bookmark" : "Save to Bookmarks") { browser.bookmarkCurrent() }
    }
}
