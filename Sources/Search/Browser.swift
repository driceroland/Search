import Combine
import Security
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// Everything the window knows: which tabs exist, which one is showing, and
// whether the address field is up. Small enough to read in one sitting, which
// is the point of a browser with no features.

/// What every window shares: the settings, History, bookmarks, the
/// downloads under way, hidden elements, and the one floating video. The
/// downloads list is each profile's (Loot.of). Each window's Browser holds only its own tabs and
/// what is drawn over them.
@MainActor
enum Shared {
    static let prefs = Preferences()
    static let curtain = Curtain()
    static let floater = Float()
    static let fetches = Fetches()
}

@MainActor
final class Browser: NSObject, ObservableObject {
    private static var activeFileImports: [UUID: ImportFile.Control] = [:]
    private static var fileImportTerminating = false

    static func cancelAllFileImports() -> Bool {
        fileImportTerminating = true
        for control in activeFileImports.values {
            control.cancel()
        }
        return !activeFileImports.isEmpty
    }

    static var hasActiveFileImports: Bool {
        !activeFileImports.isEmpty
    }
    /// Where the run of tabs across the top is in the window, from its top
    /// left corner, and whether it holds more than it shows: a mouse's
    /// wheel over it turns it sideways then (WheelSteps.sideways, idea 1702).
    var topRun: (frame: CGRect, overflowing: Bool) = (.zero, false)
    /// With groups on, every change to the row ends with it put back in the
    /// order it is shown in (see arrangeGroupedTabs): a tab made by a link,
    /// Peek, the little window or Move to Space lands wherever its own code
    /// puts it, and is then taken to its group or out of the groups' way.
    /// ⌘1–9, ⌃Tab and the extensions' tab indexes read this row, so it and
    /// what is on screen never disagree.
    @Published private(set) var tabs: [Tab] = [] {
        didSet {
            // What was worked out from the row goes with it (see grouped, active).
            groupedRow = nil
            activeHit = nil
            arrangeGroupedTabs()
            if !selectedTabIDs.isEmpty {
                let valid = selectedTabIDs.intersection(Set(tabs.map(\.id)))
                if valid != selectedTabIDs {
                    selectedTabIDs = valid
                }
            }
            if let selectionAnchor, !tabs.contains(where: { $0.id == selectionAnchor }) {
                self.selectionAnchor = nil
            }
        }
    }
    /// Tabs picked with Command or Shift. The active page remains where it is.
    @Published private(set) var selectedTabIDs: Set<Tab.ID> = []
    private var selectionAnchor: Tab.ID?
    @Published private(set) var splits: [TabSplit] = [] {
        // A pair taken apart can leave a peek's tab off screen.
        didSet {
            if peekTab != nil {
                followPeek()
            }
        }
    }
    /// Named tab sections in the current space, in display order.
    @Published var tabGroups: [TabGroup] = [] {
        didSet { groupedRow = nil }
    }
    @Published var editingGroupID: UUID?
    /// The tab on screen before the last change, and when it changed: a tab
    /// in the column opens as the button goes down (#625), so a tab carried
    /// from there onto the page finds its own page under the hand, and
    /// TabDrag puts this one back to split with.
    private(set) var cameFrom: (id: Tab.ID?, at: TimeInterval)?

    @Published var activeID: Tab.ID? {
        didSet {
            // The tab just left is the tab just looked at. Whether a tab has
            // gone unwatched long enough to sleep is counted from here, not
            // from when it was first picked.
            // A question the page asked while it was in the background.
            if let id = activeID, id != oldValue, let held = heldDialogs.removeValue(forKey: id) {
                DispatchQueue.main.async { held.forEach { $0.present() } }
            }
            guard oldValue != activeID else {
                return
            }
            if let oldValue {
                tabs.first { $0.id == oldValue }?.built?.clearMessageCodeHint()
            }
            cameFrom = (oldValue, ProcessInfo.processInfo.systemUptime)
            // Previous and Next Visited Tab's trail. A pair is one place,
            // under its first page, so focus moving within it adds nothing.
            if let id = activeID {
                tabJumps.visit(prefs.splitView ? splits.first { $0.contains(id) }?.left ?? id : id)
            }
            // A Meet call left gets Meet's own little window, as in Chrome;
            // the one come back to loses it (see MeetPiP.swift).
            MeetPiP.switched(
                from: oldValue.flatMap { id in tabs.first { $0.id == id } },
                to: activeID.flatMap { id in tabs.first { $0.id == id } }
            )
            // A tab with a peek waiting on it comes back with it; the one in
            // front over another tab waits on its own (see Peek.swift).
            if let id = activeID, !parkedPeeks.isEmpty {
                switchPeeks(to: id)
            }
            followPeek()
            // Going to another tab ends a page's run of links (see
            // placeForLink) — but with links opened in front beside their
            // page, not going between the page and the tabs it opened: each
            // of them is in front as it opens, and you go back to the page
            // for the next.
            if !(frontLinksBeside && linkRun.map({ run in
                [oldValue, activeID].allSatisfy { $0 == run.opener || $0.map(run.opened.contains) == true }
            }) == true) {
                linkRun = nil
            }
            if veiling {
                stopHiding()
            }
            if snapping {
                stopSnapping()
            }
            if styling != nil {
                styling = nil
            }
            if displayTab?.id == oldValue {
                cancelDisplay()
            }
            if decideTab?.id == oldValue {
                settleCapture()
            }
            clearTabSelection()
            // What was found belongs to the page just left; the words typed
            // go on to be looked for on this one.
            invalidateFindPage(retryOnActiveTab: true)
            guard let old = oldValue else {
                return
            }
            linkStatus.dismiss()
            let left = tabs.first { $0.id == old }
            left?.touch()
            // Let the caller finish using its tab indexes before removing
            // the field. A draft, a split or a page now owns a real tab.
            if let left, left.isFloatingPlaceholder, activeID != nil, typed.isEmpty {
                DispatchQueue.main.async { [weak self, weak left] in
                    guard let self,
                          let left,
                          left.isFloatingPlaceholder,
                          let active,
                          active !== left,
                          !splits.contains(where: { $0.contains(left.id) })
                    else {
                        return
                    }
                    close(left)
                }
            }
            if prefs.splitView,
               let pair = splits.first(where: { $0.contains(old) }),
               activeID.map({ !pair.contains($0) }) ?? true {
                for other in tabs where pair.others(than: old).contains(other.id) {
                    other.touch()
                }
            }
            // The page to come back to, when the pair is chosen again.
            if prefs.splitView,
               let id = activeID,
               let index = splits.firstIndex(where: { $0.contains(id) }),
               splits[index].focused != id {
                splits[index].focused = id
            }
            // The switcher's order and pictures, most recently used first.
            // Focus moving within a pair isn't leaving it; a pair left is
            // one entry, under its first page.
            let departed: Tab?
            if prefs.splitView, let pair = splits.first(where: { $0.contains(old) }) {
                if let id = activeID, pair.contains(id) {
                    return
                }
                departed = tabs.first { $0.id == pair.left }
            } else {
                departed = left
            }
            tabSwitcher.cancel()
            if let departed {
                tabSwitcher.left(
                    departed,
                    alive: Set((tabs + parkedTabs).map(\.id)),
                    current: activeSplit?.left ?? activeID
                )
            }
        }
    }

    var activeSplit: TabSplit? {
        guard prefs.splitView, let activeID else {
            return nil
        }
        return splits.first { $0.contains(activeID) }
    }

    /// The pair a tab is in, while Split View is on. Turned off, pairs are
    /// kept, as groups are, and nothing acts on them until it is back on.
    func split(for tab: Tab) -> TabSplit? {
        guard prefs.splitView else {
            return nil
        }
        return splits.first { $0.contains(tab.id) }
    }

    /// Whether a tab has a place of its own in the row: any tab but a
    /// pair's later pages, which share the first one's.
    func standsInRow(_ tab: Tab) -> Bool {
        split(for: tab).map { $0.left == tab.id } ?? true
    }

    /// The pairs' later pages, which stand in no place of their own: the
    /// tabs `standsInRow` turns away, all at once, for walks of the whole row
    /// that would otherwise look every tab up in every pair.
    var pairedOff: Set<Tab.ID> {
        guard prefs.splitView else {
            return []
        }
        var ids = Set<Tab.ID>()
        for pair in splits {
            for id in pair.tabs where id != pair.left {
                ids.insert(id)
            }
        }
        return ids
    }

    var hiddenRowIDs: Set<Tab.ID> {
        var off = pairedOff
        if let active, active.isFloatingPlaceholder, !splits.contains(where: { $0.contains(active.id) }) {
            off.insert(active.id)
        }
        return off
    }

    var displayedTabs: [Tab] {
        let off = hiddenRowIDs
        guard !off.isEmpty else {
            return tabs
        }
        return tabs.filter { !off.contains($0.id) }
    }

    var visibleTabIDs: Set<Tab.ID> {
        guard let activeID else {
            return []
        }
        guard let pair = activeSplit else {
            return [activeID]
        }
        return Set(pair.tabs)
    }

    /// Whether a pair can stand as it is in a row: all its tabs there, next
    /// to each other in its order, of one kind and one group, and either
    /// none pinned or all pinned together in one shape (see pin).
    /// A pair kept while Split View was off may have come apart since.
    static func holds(_ pair: TabSplit, in row: [Tab]) -> Bool {
        let places = pair.tabs.compactMap { id in row.firstIndex { $0.id == id } }
        guard pair.tabs.count >= 2,
              places.count == pair.tabs.count,
              let first = places.first,
              places == Array(first..<first + places.count) else {
            return false
        }
        let members = places.map { row[$0] }
        let lead = members[0]
        return members.allSatisfy { tab in
            let pinnedAlike = tab.pin == nil
                ? lead.pin == nil
                : lead.pin != nil && tab.listed == lead.listed && tab.everywhere == lead.everywhere
            return pinnedAlike && !tab.bench && tab.shy == lead.shy && tab.groupID == lead.groupID
        }
    }

    let tabSwitcher = TabSwitcher()

    var allowsTabSwitcher: Bool {
        !welcoming && !reviewing && styling == nil && !bookmarksOpen && !veiling && !summoning &&
            !makingSpace && !peekInFront && editingTab == nil && asking == nil && offering == nil &&
            cardOffering == nil && suggestionShown == nil
    }
    private(set) var tabJumps = TabJumps()

    /// The tab whose page is currently out in the little window. Nothing
    /// floating means no window: the two are checked against each other rather
    /// than trusted to stay in step.
    @Published private(set) var floating: Tab.ID? {
        didSet {
            if floating != oldValue {
                floatingFrame = nil
            }
            guard floating == nil, floater.showing else {
                return
            }
            floater.drop()
        }
    }

    /// The tabs making sound, or paused from the player at the foot of the
    /// sidebar, the newest to start last (see Player.swift). Kept with the
    /// player off too, so that turning it on shows what already plays, but
    /// only redrawing the window while it is on: a tab starting or stopping
    /// a sound is otherwise nothing the window shows beyond its own row.
    var sounding: [Tab.ID] = [] {
        willSet { playersWillChange() }
    }

    private func playersWillChange() {
        guard prefs.showsPlayer else {
            return
        }
        objectWillChange.send()
        // Tucked behind another profile's window, its rows are drawn
        // there too (idea 1511).
        if tucked, let head = OneWindow.head(of: self), head !== self {
            head.objectWillChange.send()
        }
    }

    private(set) var playerHolds = PlayerHolds()

    private func holdPlayers(for tab: Tab, otherwise: Tab?) -> [Tab.ID] {
        let ids = [tab.id, otherwise?.id].compactMap { $0 }
        for id in ids {
            playerHolds.begin(id)
        }
        return ids
    }

    private func releasePlayers(_ ids: [Tab.ID]) {
        if ids.contains(where: sounding.contains) {
            playersWillChange()
        }
        for id in ids {
            playerHolds.end(id)
        }
    }

    /// Everything there is to set. Held here so the whole window redraws when
    /// one of them changes.
    let prefs = Shared.prefs
    let linkStatus = LinkStatus()
    /// Settings, in its own tab (see InternalPages.swift). True while the
    /// window has one; set, it is shown or closed.
    var tuning: Bool {
        get { pageTab(.settings) != nil }
        set {
            guard newValue else {
                leaveSpread(.settings)
                return putAway(.settings)
            }
            // With the spaces out, in their place beside the tray instead.
            if takenBySpread(.settings) {
                settingsFind += 1
                return
            }
            show(InternalPage(.settings, settingsPage.rawValue))
            // Already open: its Find a setting takes the keys again, as it
            // does as Settings first opens (SettingsPanel).
            settingsFind += 1
        }
    }
    /// The first-launch walk-through, over everything. Also from the menu.
    @Published var welcoming = false
    /// What's new, once after an update (see WhatsNew.swift).
    @Published var newsShowing = false
    /// Help › Search for iPhone… (see IPhoneAsk.swift).
    @Published var iphoneAsking = false

    // MARK: - bookmarks

    /// This window's profile's (see Profiles.swift).
    let bookmarks: Bookmarks
    /// The full list, for taking things out, in a tab.
    var bookmarking: Bool {
        get { pageTab(.bookmarks) != nil }
        set {
            if newValue {
                if !takenBySpread(.bookmarks) {
                    show(InternalPage(.bookmarks))
                }
            } else {
                leaveSpread(.bookmarks)
                putAway(.bookmarks)
            }
        }
    }
    /// The dropdown off the button.
    @Published var bookmarksOpen = false
    /// What hangs off the button instead of the list: the card for one
    /// bookmark, its name and folder, as ⇧⌘B opens it.
    @Published var bookmarkCard: Bookmark.ID?

    /// The page you are on is kept, wherever it is filed.
    /// The keys back to the address field, as a new tab gives them: from
    /// a new tab's tiles, on Escape (HomeTiles.swift).
    func giveFieldTheKeys() {
        focusRequest += 1
    }
    /// A site chip or its inline editor currently holds focus: Escape goes
    /// to it first before closing a blank tab or dismissing the floating field.
    var tilesHaveFocus = false

    var pageKept: Bool {
        active?.address.map(bookmarks.contains) ?? false
    }

    /// ⇧⌘B. The page you are on, at the end of the list, and the card off
    /// the button to name it and file it — or the card for it, if it was
    /// kept already. Without the button on screen (the tabs folded away,
    /// or the button taken out in Settings › Buttons under the column)
    /// there is nothing to hang the card from, and a word says what
    /// happened instead (#1496).
    ///
    /// With ⌘T's field up over a page and an address typed into it, that
    /// address is the one kept, not the page under the field (#2210).
    func bookmarkCurrent() {
        if toLittle("bookmarks.add") {
            return
        }
        if launching,
           let url = Address.url(from: typed),
           ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           url.host()?.isEmpty == false {
            dismiss()
            launchDraft = ""
            bookmark(url, title: url.host() ?? url.absoluteString)
            return
        }
        active.map(bookmark)
    }

    var canBookmarkAllTabs: Bool {
        tabs.contains { $0.isWeb && !$0.shy && !$0.bench }
    }

    /// Take the window's row and profile before asking, so the folder
    /// holds the same pages even if a tab changes while the sheet is open.
    func bookmarkAllTabs(asking: @MainActor (Int, [Bookmark], @escaping (String, Bookmark.ID?) -> Void) -> Void) {
        let pages = tabs.compactMap { tab -> Bookmark? in
            guard !tab.shy, !tab.bench, let url = tab.address else {
                return nil
            }
            return .site(tab.title, url)
        }
        guard !pages.isEmpty else {
            return
        }
        let bookmarks = bookmarks
        asking(pages.count, bookmarks.roots) { name, folder in
            bookmarks.insert(.folder(name, pages), into: folder)
        }
    }

    /// One tab's page, as ⇧⌘B does for the tab in front: from the tab's
    /// right-click menu and the page's, with Settings › Bookmarks from the
    /// right-click menu on. The card names it and files it whichever tab it is.
    func bookmark(_ tab: Tab) {
        guard let url = tab.address else {
            return
        }
        bookmark(url, title: tab.title)
    }

    private func bookmark(_ url: URL, title: String) {
        guard let (id, said) = file(url, title: title) else {
            return
        }
        guard !folded, !prefs.hidesBookmarksDoor else {
            return announce(said)
        }
        bookmarkCard = id
        bookmarksOpen = true
    }

    /// A small window's page kept, where there is no card to show it on
    /// (#2548): what to say there.
    func bookmarkWithoutCard(_ tab: Tab) -> String? {
        guard let url = tab.address else {
            return nil
        }
        return file(url, title: tab.title)?.said
    }

    /// The bookmark for a place, made if new, and what to say of it.
    private func file(_ url: URL, title: String) -> (id: Bookmark.ID, said: String)? {
        let kept = bookmarks.bookmark(for: url)
        guard let id = (kept ?? bookmarks.add(url, title: title))?.id else {
            return nil
        }
        // A new one goes into the folder picked last on the card, not the
        // top level every time. One kept before stays where it is.
        let folder = kept == nil ? bookmarks.lastFolder : nil
        if let folder {
            bookmarks.move(id, into: folder)
        }
        let name = folder.flatMap { bookmarks.bookmark($0)?.title }
        return (id, kept == nil ? name.map { "Bookmarked in \($0)" } ?? "Bookmarked" : "Already a bookmark")
    }

    /// The button: the list, never a card left from before.
    func toggleBookmarks() {
        if !bookmarksOpen {
            bookmarkCard = nil
        }
        bookmarksOpen.toggle()
    }

    /// Right-click or double-click on the bookmark button: put away its
    /// dropdown and open the full Bookmarks tab (idea 1007).
    func openBookmarksTab() {
        bookmarksOpen = false
        bookmarkCard = nil
        bookmarking = true
    }

    /// Another browser's bookmarks, folders and all — one profile's, or
    /// every profile's when nil — and, behind them, the icons it had for
    /// those sites, so the menu wears them from the start instead of a
    /// letter each. Returns how many pages came over, and how many were
    /// here already. `replacing`: what came from this browser before —
    /// as recorded, nothing guessed — is taken out first, and these come
    /// fresh in its place.
    ///
    /// Only when every profile read cleanly: a file that didn't read is not
    /// an empty browser, and taking out what came before for it lost
    /// bookmarks for good (#375). Then what came before stays, what could be
    /// read is added as usual, and `kept` says so.
    @discardableResult
    func takeBookmarks(
        from source: ImportSource,
        profile: String? = nil,
        replacing: Bool = false
    ) -> (added: Int, already: Int, kept: Bool) {
        let read = source.bookmarkRead(profile: profile)
        let found = read.nodes
        var kept = false
        if replacing, let earlier = ImportRecords.of(source.name), !earlier.bookmarkIDs.isEmpty {
            if read.complete {
                bookmarks.withdraw(earlier.bookmarkIDs)
                ImportRecords.forgetBookmarks(source.name)
            } else {
                kept = true
            }
        }
        let (count, already, ids) = bookmarks.takeNoting(found, from: source.name)
        ImportRecords.note(source.name, bookmarks: ids, bookmarks: count)
        announce(
            kept ? "Couldn't read all of \(source.name)'s bookmarks: what came from it before was kept"
                : Bookmarks.count(found) == 0 ? "No bookmarks in \(source.name)"
                : count == 0 ? "The bookmarks from \(source.name) were all here already"
                : already == 0 ? "\(count) bookmarks from \(source.name)"
                : "\(count) new bookmarks from \(source.name), \(already) already here"
        )
        let urls = Bookmarks.urls(found)
        DispatchQueue.global(qos: .utility).async {
            let icons = source.icons(profile: profile, for: urls)
            Task { @MainActor in
                for (host, data) in icons {
                    await Favicons.shared.adopt(data, for: host)
                }
                self.objectWillChange.send()
            }
        }
        return (count, already, kept)
    }

    /// Bring Things Over, in a tab, open while set: the browser it starts
    /// on by name, or "" for the first one found.
    var bringingIn: String? {
        get { pageTab(.importing).map { $0.page?.detail ?? "" } }
        set {
            if let newValue {
                show(InternalPage(.importing, newValue))
            } else {
                putAway(.importing)
            }
        }
    }
    struct FileImportJob: Identifiable {
        let id: UUID
        let filename: String
        var message: String
        var completed = 0
        var total: Int?
        var cancelling = false
    }
    @Published private(set) var fileImport: FileImportJob?
    private var fileImportControl: ImportFile.Control?

    func cancelFileImport() {
        guard fileImport != nil else {
            return
        }
        fileImport?.cancelling = true
        fileImport?.message = "Cancelling…"
        fileImportControl?.cancel()
    }
    /// The sheet opened from Settings › Extensions: only the extensions
    /// ticked, on a browser that has some. Read once as it opens.
    var bringingExtensions = false

    /// ⇧⌘S. The same tabs, down the left or across the top.
    func toggleSidebar() {
        withAnimation(Motion.glide) { prefs.sidebar.toggle() }
    }

    func searchURL(for text: String) -> URL? {
        Engine.url(for: text, template: prefs.engine.template(custom: prefs.customEngine))
    }

    func destination(for typed: String) -> URL? {
        if let site = siteChip {
            return site.url(for: typed)
        }
        if let url = Address.file(from: typed) ?? Address.url(from: typed) {
            return url
        }
        if let (keyword, rest) = Keyword.match(typed, in: prefs.keywords),
           let url = Engine.url(for: rest, template: keyword.template) {
            return url
        }
        return searchURL(for: typed)
    }

    /// ⌘S: the column folded away, and slid out over the page for a look
    /// while it is (see Fold.swift). Written down with the window, so it is
    /// still folded at the next launch (idea 738).
    @Published var folded = false {
        didSet {
            if !folded {
                floatingSidebarHeld = false
            }
            if folded != oldValue, !isPopup {
                Browsers.saveSoon()
            }
        }
    }
    /// The window's pins left out of its column and its strip: a window of
    /// open tabs alone, as one a tab was dragged out to is in Arc (see
    /// Pinless.swift). Written down with the window, as the fold is.
    @Published var pinless = false {
        didSet {
            guard pinless != oldValue, !isPopup else {
                return
            }
            Browsers.saveSoon()
            leaveHiddenPin()
        }
    }
    @Published var peeking = false {
        // Going back in, the column still lies over the page while it
        // slides, and the page under it hears nothing until it has gone
        // (see covers).
        didSet {
            guard !peeking else {
                return
            }
            floatingSidebarHeld = false
            if oldValue {
                columnGoneAt = ProcessInfo.processInfo.systemUptime + Motion.columnAway
            }
        }
    }
    /// A keyboard reveal stays out when the pointer leaves the column.
    var floatingSidebarHeld = false
    /// When the folded column last put back in is off the page: the end of
    /// its slide, on the system's uptime clock.
    var columnGoneAt: TimeInterval = 0
    /// ⌘S on its way to folding the column: the page already has the room,
    /// the column has not moved yet (see Browser.toggleFold).
    @Published var foldingAway = false
    /// ⌘S folding the column away on glass: the column keeps the glass it
    /// sat on until it has gone (see Browser.columnGlass, idea 1317).
    @Published var leavingOnGlass = false
    var leaveTicket = 0
    /// ⌘S taking the column to icons only or back (Preferences.shrinks):
    /// its width glides, and the other spaces' rows kept out of sight for a
    /// swipe (SideBar.others) are left out meanwhile (idea 927).
    @Published var columnTurning = false
    var turnTicket = 0
    var foldTicket = 0
    /// The column kept in its place while it fades out or in (see
    /// Browser.moveColumn and Motion.fadesColumn).
    @Published var fadeHeld = false
    var fadeTicket = 0

    /// The address field, raised over a page by ⌘L. A blank tab shows it
    /// without being asked — there is nothing else for that tab to show.
    @Published var editing = false {
        // The field put away takes its chip with it.
        didSet {
            if !editing, siteChip != nil {
                siteChip = nil
            }
            if !editing, launching {
                launching = false
            }
            // The field put away is no longer the address line's: left set,
            // the next ⌘T or ⌘K came up in the line instead of over the
            // page, and with the line turned off, nowhere at all (#1374).
            if !editing, inlineEdit {
                inlineEdit = false
            }
            if !editing {
                editingPeek = false
            }
        }
    }
    /// The field was raised by ⌘L over a peek: it shows the peek's address,
    /// and Return takes the peek there, not the tab underneath (idea 691).
    private(set) var editingPeek = false
    /// True while the field is up over a page for a tab that doesn't exist
    /// yet (Settings › General › New tab in a floating field): Return opens
    /// what was typed in a new tab, and putting the field away leaves the
    /// page you were on as it was.
    @Published private(set) var launching = false {
        didSet {
            if !launching {
                launchGroup = nil
            }
        }
    }
    /// The group the floating field was raised for, by New Tab in Group
    /// (newTab(inGroup:)): the tab Return makes goes to its end. Gone with
    /// the field.
    private var launchGroup: UUID?
    /// The page links were last opened behind from, and the last of them:
    /// the next one from that page goes after it (see placeForLink).
    private struct LinkRun {
        let opener: Tab.ID
        let last: Tab.ID
        /// Every tab of the run, for going between them and the page
        /// without ending it (see frontLinksBeside).
        var opened: Set<Tab.ID> = []
    }
    private var linkRun: LinkRun?
    /// The run as it was when a page's script opened a tab in front, for the
    /// ⌘-click that tab turns out to be (see openClicked).
    private var runBeforeScript: (tab: Tab.ID, run: LinkRun)?
    /// The site the list offers to search, for what has been typed so far
    /// (Settings › General › Search a site from the address field).
    private(set) var siteOffer: SearchSite? {
        get { typing.siteOffer }
        set {
            if typing.siteOffer != newValue {
                typing.siteOffer = newValue
            }
        }
    }
    /// The site Tab put in the field: what is typed next searches it.
    @Published var siteChip: SearchSite? {
        didSet {
            guard siteChip != oldValue else {
                return
            }
            // What one place suggested, or was searched for, is no answer
            // for another.
            suggester.stop()
            engineWords = ("", [])
            pastSearches = nil
            guess()
        }
    }
    /// What is in the field. Every change re-reads the history, because the
    /// list under the field and the grey ending inside it are both just
    /// answers to this string.
    ///
    /// It and what answers it live apart, in `typing`, watched by the field
    /// and its list alone: published here, every key typed drew the whole
    /// window again — every row, every pin — and the menu bar with it.
    var typed: String {
        get { typing.typed }
        set {
            typing.typed = newValue
            guess()
            warmBlank()
        }
    }
    let typing = FieldState()

    /// The space on screen's: its profile's (see Profiles.swift), or its own
    /// when it is signed out of the others (see Spaces.history).
    var history: History {
        Spaces.history(for: spaceID)
    }

    /// Where a tab's visits go: the history of the space whose store it
    /// uses, wherever the tab is now, a parked space's or a pin's included.
    func history(of tab: Tab) -> History {
        Spaces.owner(of: tab.store).map(Spaces.history(for:)) ?? Profiles.history(profileID)
    }
    /// What the field is offering, best first.
    private(set) var offers: [Suggestion] {
        get { typing.offers }
        set {
            if typing.offers != newValue {
                typing.offers = newValue
            }
        }
    }
    /// The rest of the best match, drawn grey after the caret. Tab takes it.
    private(set) var ending: String? {
        get { typing.ending }
        set {
            if typing.ending != newValue {
                typing.ending = newValue
            }
        }
    }
    /// Which row the arrow keys have walked to, if any.
    var picked: Int? {
        get { typing.picked }
        set {
            // Walked to, or let go of: the field shows the row again.
            if typing.pickedByTyping {
                typing.pickedByTyping = false
            }
            if typing.picked != newValue {
                typing.picked = newValue
            }
        }
    }
    var blankTabPickedByDefault: Bool {
        launching && typing.pickedByTyping && picked == 0 && offers.first?.kind == .command(.openBlankTab)
    }

    /// Bumped when what was typed isn't an address and can't be searched for.
    @Published private(set) var refusals = 0
    /// Bumped whenever the cursor should go back into the field.
    @Published private(set) var focusRequest = 0 {
        didSet { focusAsked = CACurrentMediaTime() }
    }
    /// When the field was last asked for the keys and hasn't taken them yet.
    private var focusAsked: CFTimeInterval?
    /// What was typed in that moment, for the field once it has the keys.
    private var heldKeys: [NSEvent] = []

    /// True while the field is a switcher rather than an address bar. ⌘K asks
    /// one question — which of the pages I already have open — and answering it
    /// with somewhere you went last week would be answering a different one.
    @Published private(set) var summoning = false
    /// True between the first ⌘K and letting go of ⌘.
    var cycling = false

    /// Asked for many times in each pass of the column (every row, the
    /// stage, the field): the last answer is kept until the row or the
    /// tab in front changes, rather than the row walked each time.
    var active: Tab? {
        if let activeHit, activeHit.id == activeID {
            return activeHit
        }
        let found = tabs.first { $0.id == activeID }
        activeHit = found
        return found
    }
    /// See active. Let go of whenever the row changes.
    private var activeHit: Tab?
    var fieldShowing: Bool {
        editing || active?.isBlank ?? true
    }
    /// The field is up over a page, centred on the whole window (Settings ›
    /// The field in the middle of the window, idea 753): drawn by the
    /// window rather than by the page's pane.
    var fieldOnWindow: Bool {
        prefs.fieldOnWindow && editing && !editingInline && active.map { !$0.isBlank } ?? false
    }
    /// An empty tab can also use the window's centre. An empty side of a
    /// split keeps its own field so it is clear where typing will open a page.
    var windowBlankID: Tab.ID? {
        guard prefs.fieldOnWindow,
              pageAhead != nil || activeSplit == nil,
              let tab = pageAhead ?? active,
              tab.isBlank else {
            return nil
        }
        return tab.id
    }
    /// The field is up over a peek: the window draws it, above the peek panel,
    /// rather than the page's pane, which the panel covers (see Peek.swift).
    var fieldOverPeek: Bool {
        editing && !editingInline && peekInFront && active.map { !$0.isBlank } ?? false
    }
    /// The editing was started in the address line (AddressLine.swift), not
    /// by ⌘L: the field is that line's, and its suggestions hang under it.
    @Published var inlineEdit = false
    var editingInline: Bool {
        editing && inlineEdit
    }

    /// What Return in the field will do, which the field says with its
    /// placeholder and a mark before the words: ⌘T, ⌘L and ⌘K raise one field
    /// that looked the same for all three.
    enum FieldMode: Equatable {
        /// A blank tab's own field: there is no other page to keep.
        case blank
        /// ⌘T's floating field: a tab that doesn't exist yet.
        case newTab
        /// ⌘L over a page: that page goes somewhere else.
        case thisTab
        /// ⌘K: a page already open.
        case switcher
    }

    var fieldMode: FieldMode {
        if summoning {
            return .switcher
        }
        if launching {
            return .newTab
        }
        if editing, active?.isBlank == false {
            return .thisTab
        }
        return .blank
    }

    /// Typed plus whatever the field is quietly finishing for you.
    var completed: String {
        if let picked, offers.indices.contains(picked), !typing.pickedByTyping {
            return offers[picked].key
        }
        return typed + (ending ?? "")
    }

    // MARK: - looking for something on the page

    @Published var finding = false
    /// The AI panel's conversation about the page, while it is open.
    @Published var assisting: Assistant?
    /// The side panel, beside the page (see SidePanel.swift): up or
    /// not, and what is in it.
    @Published var sidePanelShown = false
    @Published var sidePanel: SidePanelContent?
    /// What Find a setting held in each Settings tab, for the tab to have
    /// it again when it is gone back to (SettingsPanel.tabID). Not
    /// published: only the panel reads it, as it appears.
    var settingsQueries: [UUID: String] = [:]
    /// How far down each Settings tab's sections were read, and which of
    /// their Advanced were open, for the tab to open there again when it is
    /// gone back to: only the tab on screen is drawn, and it came back at
    /// the top of its section (reported by email). Not published either.
    var settingsScrolls: [String: CGFloat] = [:]
    var settingsAdvanced: [UUID: Set<SettingsPanel.Page>] = [:]

    /// Switching away keeps the panel's place (#1655). A closed tab's
    /// ID is never used again, even by Reopen Closed Tab.
    func forgetSettings(for id: Tab.ID) {
        settingsQueries[id] = nil
        settingsAdvanced[id] = nil
        guard !settingsScrolls.isEmpty else {
            return
        }
        for page in SettingsPanel.Page.allCases {
            settingsScrolls[SettingsPanel.scrollKey(tab: id, page: page)] = nil
        }
    }

    /// The Settings page it opens on next.
    var settingsPage: SettingsPanel.Page {
        get {
            let page = SettingsPanel.Page.named(Store.settings.string(forKey: "settings.page") ?? "") ?? .general
            return page == .ai && !AI.shipped ? .general : page
        }
        set { Store.settings.set(newValue.rawValue, forKey: "settings.page") }
    }
    /// What is looked for and what the page answered, kept apart in
    /// `seeking` for the find bar alone to watch: published here, every
    /// letter typed into Find drew the whole window again, every row and pin.
    let seeking = FindState()
    // The same words written back (the field does, as it appears) aren't
    // a Next: Return and the buttons ask for that themselves.
    var needle: String {
        get { seeking.needle }
        set {
            let old = seeking.needle
            seeking.needle = newValue
            if !resettingFind, old != newValue {
                look(forward: true)
            }
        }
    }
    var matchCase: Bool {
        get { seeking.matchCase }
        set {
            let old = seeking.matchCase
            seeking.matchCase = newValue
            if !resettingFind, old != newValue {
                look(forward: true)
            }
        }
    }
    var wholeWords: Bool {
        get { seeking.wholeWords }
        set {
            let old = seeking.wholeWords
            seeking.wholeWords = newValue
            if !resettingFind, old != newValue {
                look(forward: true)
            }
        }
    }
    /// Set when the page doesn't hold what was asked for.
    private(set) var missed: Bool {
        get { seeking.missed }
        set { seeking.missed = newValue }
    }
    private(set) var findFocus: Int {
        get { seeking.focus }
        set { seeking.focus = newValue }
    }
    /// The count and which match is current, as the page last answered.
    private(set) var findResult: PageFind.Result? {
        get { seeking.result }
        set { seeking.result = newValue }
    }

    private let pageFind = PageFind()
    private let findIndicator = FindIndicator()
    private struct FindSpec: Equatable {
        let tab: Tab.ID
        let query: String
        let matchCase: Bool
        let wholeWords: Bool
    }
    private var findSpec: FindSpec?
    /// Goes up whenever what is looked for, or the page it is looked for on,
    /// changes: an answer for an older one is dropped.
    private var findGeneration: UInt64 = 0
    /// One question to the page at a time. Letters typed while it answers
    /// wait here, and only the last of them is asked next: on a long page
    /// every letter would otherwise queue a whole search of its own.
    private var findAsking: UInt64?
    private var findAsked: UInt64 = 0
    /// A new search not yet asked, and Next / Previous presses not yet sent.
    private var findFresh = false
    private var findSteps = 0
    private var resettingFind = false
    private weak var findWeb: WKWebView?

    /// A question to the page not answered yet, or one waiting to be asked.
    var findBusy: Bool {
        findAsking != nil || findFresh || findSteps != 0
    }

    var findStatus: String? {
        guard !needle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let result = findResult else {
            return nil
        }
        guard result.available else {
            return "Search unavailable"
        }
        if result.nativeFallback {
            if wholeWords && !result.wholeWordsAvailable {
                return "Whole words unavailable"
            }
            return result.found ? "Match found" : "No matches"
        }
        guard let index = result.index, let count = result.count, count > 0 else {
            return "No matches"
        }
        return "\(index) of \(count)\(result.more ? "+" : "")"
    }

    /// ⌘F on the Settings tab: its Find a setting field takes the keys.
    @Published var settingsFind = 0

    func openFind() {
        if toLittle("edit.find") {
            return
        }
        if active?.page?.kind == .settings {
            settingsFind += 1
            return
        }
        guard active?.isWeb == true else {
            return
        }
        finding = true
        findFocus += 1
    }

    func closeFind() {
        guard finding || !needle.isEmpty || findResult != nil else {
            return
        }
        // The page's own selection back, and the match's highlight gone.
        resetFindState()
        // The keyboard back to the page, as in Safari. Left with the window,
        // the Mac's keyboard navigation handed it to the first button next.
        if let web = active?.built,
           let window = web.window,
           window.firstResponder === window || window.firstResponder is NSText {
            window.makeFirstResponder(web)
        }
    }

    func look(forward: Bool, showsIndicator: Bool = true) {
        findIndicator.dismiss()
        guard let tab = active else {
            missed = false
            findResult = nil
            return
        }

        guard !needle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            missed = false
            findResult = nil
            guard findSpec != nil || findWeb != nil else {
                return
            }
            let web = findWeb ?? tab.built
            forgetFind()
            if let web {
                clearFind(on: web)
            }
            return
        }

        let web = tab.web
        let spec = FindSpec(tab: tab.id, query: needle, matchCase: matchCase, wholeWords: wholeWords)
        if findSpec != spec || findWeb !== web {
            findGeneration &+= 1
            findSpec = spec
            findWeb = web
            findFresh = true
            findSteps = 0
        } else {
            findSteps += forward ? 1 : -1
        }
        askFind(showsIndicator: showsIndicator)
    }

    /// Sends what is waiting to the page, unless a question is still out:
    /// its answer sends the next one.
    private func askFind(showsIndicator: Bool = true) {
        guard findAsking == nil,
              let spec = findSpec,
              let web = findWeb,
              findFresh || findSteps != 0 else {
            return
        }
        findAsked &+= 1
        let asking = findAsked
        let generation = findGeneration
        let steps = findSteps
        findAsking = asking
        findFresh = false
        findSteps = 0
        Task { [weak self, weak web] in
            guard let self else {
                return
            }
            guard let web, self.activeID == spec.tab, self.active?.built === web else {
                if self.findAsking == asking {
                    self.findAsking = nil
                }
                return
            }
            let result = await self.pageFind.update(
                on: web,
                query: spec.query,
                matchCase: spec.matchCase,
                wholeWords: spec.wholeWords,
                centers: self.prefs.findCenters,
                steps: steps,
                generation: generation
            )
            // Something newer took over while the page was answering.
            guard self.findAsking == asking else {
                return
            }
            self.findAsking = nil
            if !result.stale,
               self.findGeneration == generation,
               self.findSpec == spec,
               self.activeID == spec.tab,
               self.active?.built === web {
                self.findResult = result
                self.missed = result.available && !result.found
                    && (!result.nativeFallback || !spec.wholeWords || result.wholeWordsAvailable)
                if showsIndicator,
                   self.finding,
                   !self.findBusy,
                   self.prefs.findCenters,
                   let indicator = result.indicator {
                    self.findIndicator.show(indicator, on: web)
                }
            }
            self.askFind()
        }
    }

    /// Nothing asked or waiting any more; whatever answer is out is dropped.
    private func forgetFind() {
        findIndicator.dismiss()
        findGeneration &+= 1
        findSpec = nil
        findWeb = nil
        findAsking = nil
        findFresh = false
        findSteps = 0
    }

    private func clearFind(on web: WKWebView) {
        let generation = findGeneration
        Task { [pageFind] in
            _ = await pageFind.clear(on: web, generation: generation)
        }
    }

    private func resetFindState() {
        let web = findWeb
        forgetFind()
        resettingFind = true
        finding = false
        needle = ""
        matchCase = false
        wholeWords = false
        resettingFind = false
        findResult = nil
        missed = false
        if let web {
            clearFind(on: web)
        }
    }

    /// A tab or document changed under an open find bar. Keep what was typed,
    /// but retire every result and callback tied to the page that just left.
    private func invalidateFindPage(retryOnActiveTab: Bool) {
        let web = findWeb
        forgetFind()
        findResult = nil
        missed = false
        if let web {
            clearFind(on: web)
        }
        guard retryOnActiveTab,
              finding,
              !needle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let tab = active,
              !tab.loading,
              tab.isWeb else {
            return
        }
        look(forward: true, showsIndicator: false)
    }

    /// ⌘⇧M. Whatever is making noise in this tab stops making noise.
    func pauseMedia() {
        if toLittle("tabs.mute") {
            return
        }
        guard let tab = active else {
            return
        }
        // An empty handler, not nil: see Tab.discard (#1031).
        tab.web.pauseAllMediaPlayback {}
        Store.interacted(with: tab.web)
        announce("Paused")
    }

    // MARK: - taking things off pages

    let curtain = Shared.curtain
    /// The profile's own downloads list.
    var loot: Loot {
        Loot.of(profileID)
    }
    let floater = Shared.floater
    /// True while the pointer is picking things to hide.
    @Published private(set) var veiling = false
    /// The tab doing the picking, which is not always the one in front.
    private weak var picking: Tab?
    /// True while Capture…'s layer is over a page (see Snap.swift).
    @Published var snapping = false
    /// The tab it is over.
    weak var snapTab: Tab?
    /// True while the list of what is hidden here is up.
    @Published var reviewing = false {
        didSet {
            if !reviewing {
                stopPeeking()
            }
        }
    }

    /// Where the list was dragged to in this window, kept while it is open;
    /// nil, a top corner (see HiddenPanelPlace).
    var hiddenPanelSpot: HiddenPanelPlace.Spot?

    var hereHost: String? {
        curtain.host(of: active?.address)
    }
    var hereVeils: [Veil] {
        curtain.veils(on: hereHost)
    }

    /// The site whose style is being written, while View › Edit Site Style…
    /// is up (see SiteStyles.swift).
    @Published var styling: String?

    /// View › Edit Site Style…. Not from a private tab, which writes nothing
    /// down; a style written elsewhere is still worn there, as hidden
    /// elements are.
    func editSiteStyle() {
        guard styling == nil else {
            styling = nil
            return
        }
        guard prefs.sitesStyles, let tab = active, tab.isWeb else {
            return
        }
        guard !tab.shy else {
            return announce("Not in a private tab")
        }
        guard let host = SiteStyles.host(of: tab.address) else {
            return
        }
        if veiling {
            stopHiding()
        }
        reviewing = false
        styling = host
    }

    /// A site's style as it now stands, into the next page and the page up
    /// now of every tab on that site; `host` nil, every tab.
    private func restyle(_ host: String?) {
        if !SiteStyles.shared.on, styling != nil {
            styling = nil
        }
        for tab in tabs + parkedTabs + allPeekPages {
            let here = SiteStyles.host(of: tab.pageAddress)
            guard host == nil || here == host else {
                continue
            }
            tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
            tab.built?.callInSearch(SiteStyles.live, arguments: ["css": SiteStyles.shared.css(on: here) ?? ""])
        }
    }

    /// ⌘⇧H. Point at anything on the page and it goes, for good, on this site.
    func toggleHiding() {
        if veiling {
            return stopHiding()
        }
        guard let tab = active, tab.isWeb else {
            return
        }
        if snapping {
            stopSnapping()
        }
        reviewing = false
        veiling = true
        picking = tab
        tab.startPicking(shaping: prefs.hidingShapes)
        // The keyboard to the page, for ↑ and ↓ (see Veiling.picker): left
        // in the address field or the column, they would never reach it.
        if let web = tab.built, let window = web.window, window.firstResponder !== web {
            window.makeFirstResponder(web)
        }
    }

    private func stopHiding() {
        veiling = false
        picking?.stopPicking()
        picking = nil
    }

    /// Said when the page keeps what you picked on screen whatever its
    /// stylesheet says. ↑ is usually the way past it: the thing around it.
    static let keptOnScreen = "The page keeps that on screen — try ↑ for what's around it"

    /// ⌘Z, while pointing: the last thing you took off comes back.
    func undoHiding() {
        if let tab = active, tab.shy {
            guard tab.passingVeils.popLast() != nil else {
                return
            }
            tab.applyVeils(curtain.css(on: hereHost) + tab.passingCSS)
            announce("It's back")
            return
        }
        guard let host = hereHost, let back = curtain.undo(on: host) else {
            return
        }
        redress()
        announce("\(back.label) is back")
    }

    /// The pointer resting on a row in the list brings that one thing back,
    /// outlined, and scrolls the page to it.
    func peek(_ veil: Veil) {
        guard let tab = active else {
            return
        }
        tab.peek(veil.target, keeping: curtain.css(on: hereHost, without: veil.selector))
    }

    func stopPeeking() {
        active?.unpeek(curtain.css(on: hereHost))
    }

    func restore(_ veil: Veil) {
        guard let host = hereHost else {
            return
        }
        curtain.restore(veil, on: host)
        redress()
    }

    func restoreAll() {
        guard let host = hereHost else {
            return
        }
        curtain.restoreAll(on: host)
        redress()
        reviewing = false
        announce("Everything is back")
    }

    /// Both the page in front of you and the one that loads next time.
    private func redress() {
        guard let host = hereHost else {
            return
        }
        reveil(host)
    }

    /// A site's hidden things as they now stand, into every open page of
    /// it and the next page each loads: this window's tabs, other windows',
    /// a site's sized pop-up window, a small window's, a peek's. Only the
    /// page they were picked on took them, and the same site in a pop-up
    /// window kept showing them until it was reloaded (idea 1142). A private
    /// tab keeps what it took off for itself as well.
    private func reveil(_ host: String) {
        let css = curtain.css(on: host)
        func dress(_ tab: Tab) {
            guard curtain.host(of: tab.address) == host else {
                return
            }
            tab.arm(hiding: css)
            guard tab.built != nil else {
                return
            }
            tab.applyVeils(css + tab.passingCSS)
        }
        for browser in Browsers.all {
            for tab in browser.tabs + browser.parkedTabs + browser.allPeekPages {
                dress(tab)
            }
        }
        for little in LittleWindow.all {
            dress(little.tab)
        }
    }

    // MARK: - passwords

    /// A name and password a page has just sent, waiting to be offered a place
    /// in the keychain. Held only until you answer.
    @Published private(set) var offering: Offer?

    enum PasswordDestination: Equatable {
        case search
        case apple(origin: String, tab: Tab.ID)
    }

    struct Offer: Equatable {
        let login: Login
        /// The same account is already kept, with a different password.
        let changed: Bool
        var destination: PasswordDestination = .search
        var accounts: [String] = []
        var needsUsername: Bool {
            if case .apple = destination {
                return !changed && login.user.isEmpty
            }
            return false
        }
    }
    private var credentialOfferRevision = 0
    private var appleOfferExpiry: UUID?

    /// The accounts kept for the site whose sign-in box has the caret, and
    /// where that box is — a list hangs from it, and a click fills the form.
    /// Nothing is put into a page until you have pointed at it.
    @Published private(set) var suggesting: Suggesting? {
        didSet {
            // Rows joining the list while one is lit (Apple Passwords answers
            // after it is up): the light stays on the same row, not the same
            // place, which is now another account's.
            if let old = oldValue,
               let at = old.lit,
               var list = suggesting,
               list.tab == old.tab,
               list.lit == at,
               old.choices.indices.contains(at),
               list.choices != old.choices {
                list.lit = list.choices.firstIndex(of: old.choices[at])
                suggesting = list
            }
            // The offer to use Apple Passwords went without a click on it
            // or its ✕: counted, and after twice it isn't made again.
            guard let site = oldValue?.appleOffer, suggesting?.appleOffer != site else {
                return
            }
            if offerAnswered {
                offerAnswered = false
            } else {
                applePasswordsOffer.unanswered()
            }
        }
    }
    /// The offer's row or its ✕ was clicked: not counted as unanswered.
    private var offerAnswered = false
    /// Where "Use your Apple passwords?" was offered and answered
    /// (ApplePasswordsOffer). A test gives its own.
    var applePasswordsOffer = ApplePasswordsOffer(store: Store.settings)

    struct Suggesting: Equatable {
        let tab: Tab.ID
        var spot: CGRect
        /// Without secrets: one is read only for the account picked.
        let logins: [Kept]
        /// The Mac's passkeys for a page waiting for one under its field.
        var passkeys: [Passkeys.Offered] = []
        /// The page the list was made for: its site, and whether it came in
        /// the clear. A click fills only a page that still is that one.
        let host: String
        let clear: Bool
        /// Hung from a first step's name box: a pick puts in the name alone.
        var nameOnly = false
        var generation: String?
        /// Accounts from the Mac's Passwords app (ApplePasswords.swift),
        /// names only, and the page host they were asked for. Set when the
        /// helper answers, after the list is up.
        var apple: [AppleLogin] = []
        /// Under a box for a verification code: the accounts the Mac's
        /// Passwords app keeps a code for, without the codes.
        var codes: [AppleCode] = []
        var appleHost: String?
        /// Apple Passwords is on but not paired: a row to connect.
        var appleConnect = false
        /// Paired: "Open Passwords App" at the foot, to look the site up in
        /// the app, as Apple's extension offers.
        var appleOpen = false
        /// Apple Passwords is off and Search keeps nothing for this site: a
        /// quiet row at the bottom offers it, once (ApplePasswordsOffer). The
        /// site it is counted against.
        var appleOffer: String?
        /// When it came up. A page can put the caret in a sign-in box
        /// itself, an invisible one under the pointer included: a click that
        /// was already on its way is not a choice, so the list takes none for
        /// its first half second, as Chrome's does.
        var shown = Date()
        /// Hung from a box that is clearly a sign-in's, with the site's
        /// other hosts' accounts; false: this host's alone.
        var wide = true
        /// Hung from a box for your name, email, phone or address: your
        /// card in Contacts (MeCard), a row per address, email or number.
        var contacts: [MeCard.Offer] = []
        /// Hung from a payment card's box: the cards saved in Search,
        /// without a number (Cards.swift).
        var cards: [SavedCard] = []
        /// The frame that box is in (nil: the page), the only one a pick fills.
        var frame: WKFrameInfo?
        /// For those: the page's number for the box, and the page they were
        /// offered on, which a pick has to find still up, origin and all.
        var box: Int?
        var page: URL?
        /// The row ↓ and ↑ have come to (`choices`, counted from 0), which
        /// Return takes as a click on it. None until an arrow is pressed:
        /// Return is the page's until then.
        var lit: Int?
        /// What is typed in the name box so far: only the accounts whose
        /// name starts with it are rows (`choices`), as in Safari. It used
        /// to be ignored, so a site with many accounts, Apple Passwords'
        /// above all, offered every one of them however much was typed.
        var typed = ""
    }

    /// The list as it is drawn: none while what is typed leaves it no row,
    /// so it comes back as a letter is taken away rather than going for good.
    var suggestionShown: Suggesting? {
        suggesting.flatMap { $0.choices.isEmpty ? nil : $0 }
    }
    /// Set once you have picked, so the list doesn't come straight back for
    /// the box you are still in. Cleared when the caret leaves the boxes.
    private var pickedInto: Tab.ID?
    /// The list is taken down a beat after the caret leaves, not the same
    /// instant: clicking a row can take the caret out of the page first, and
    /// a list that vanished on the way down would never be clicked.
    private var lowering: DispatchWorkItem?
    /// The page whose accounts were last looked up for the box the caret is
    /// in. The box reports where it is on every frame of a scroll so the
    /// list can follow it; the keychain is asked once per box, not per frame.
    private var looked: (tab: Tab.ID, host: String, clear: Bool, name: Bool, wide: Bool, code: Bool, fill: Tab.Fill?)?
    /// The frame `looked` was for, as CardGate names it ("page" for the
    /// page itself): a card box in a payment frame numbers its boxes from 1
    /// as the page does, and must not be taken for the page's.
    private var lookedFrame = "page"
    /// The sign-in box the caret is in, for a list that changes while it is
    /// there: the page's passkeys arrive when they arrive.
    private var field: (tab: Tab.ID, spot: CGRect, passwords: Bool, name: Bool, code: Bool)?
    /// Counts the boxes Apple Passwords was asked about: an answer for a box
    /// the caret has left since is dropped.
    private var appleAsk = 0

    /// A registration can omit its username. Resolve the supplied name
    /// under the original origin before asking to save or update.
    func identifyAppleAccount(_ name: String, for offer: Offer) {
        let user = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard offering == offer,
              offer.needsUsername,
              !user.isEmpty,
              case let .apple(origin, tab) = offer.destination,
              appleSaveEnabled,
              passwordOffersEnabled(on: offer.login.host) else {
            return
        }
        var login = offer.login
        login.user = user
        dropOffer()
        credentialOfferRevision += 1
        offerAppleSave(login, origin: origin, tabID: tab)
    }

    /// Choosing a target only prepares the confirmation. A stale menu
    /// must not act on a later submission.
    func selectAppleAccount(_ user: String, for offer: Offer) {
        guard offering == offer,
              offer.changed,
              case .apple = offer.destination,
              let account = offer.accounts.first(where: { $0.utf8.elementsEqual(user.utf8) }) else {
            return
        }
        var login = offer.login
        login.user = account
        offering = Offer(login: login, changed: true, destination: offer.destination)
    }

    func keepOffer(_ expected: Offer? = nil) {
        guard let offer = offering,
              !offer.needsUsername,
              offer.accounts.isEmpty,
              expected.map({ $0 == offer }) ?? true else {
            return
        }
        if case let .apple(origin, tab) = offer.destination {
            keepAppleOffer(offer.login, origin: origin, tab: tab, updating: offer.changed)
            return
        }
        dropOffer()
        let login = offer.login
        guard Vault
            .save(host: login.host, user: login.user, password: login.password, used: Date(), clear: login.clear)
        else {
            announce("The keychain refused it")
            return
        }
        relist()
        announce(offer.changed ? "Password updated for \(login.host)" : "Password saved for \(login.host)")
    }

    private func keepAppleOffer(_ login: Login, origin: String, tab: Tab.ID, updating: Bool) {
        guard appleSaveEnabled, passwordOffersEnabled(on: login.host) else {
            dropOffer()
            return
        }
        let apple = applePasswords
        guard apple.state == .paired else {
            return
        }
        let revision = credentialOfferRevision
        dropOffer()
        Task { [weak self] in
            do {
                let result = try await apple.saveLogin(
                    user: login.user,
                    password: login.password,
                    origin: origin,
                    tab: tab,
                    updating: updating
                ) { [weak self] in
                    guard let self, !retired else {
                        return false
                    }
                    return appleSaveEnabled && passwordOffersEnabled(on: login.host)
                }
                switch result {
                case .saved:
                    self?.announce(updating ? "Updated in Apple Passwords" : "Saved to Apple Passwords")
                case .accountChanged:
                    self?.announce("Account changed. Check Apple Passwords.")
                case .alreadyExists:
                    // The account may have appeared while the person paired.
                    // A click on Save isn't consent to replace it.
                    guard let self, credentialOfferRevision == revision else {
                        return
                    }
                    if updating {
                        announce("Couldn't update this account. Check Apple Passwords.")
                    } else {
                        offerAppleSave(login, origin: origin, tabID: tab, updateOnly: true)
                    }
                case .unconfirmed:
                    self?.announce("Couldn't confirm the save. Check Apple Passwords.")
                }
            } catch is CancellationError {
                return
            } catch {
                let detail = apple.state == .paired
                    ? ApplePasswords.words(for: error) : "Connect again in Settings › Passwords"
                self?.announce("Couldn't save to Apple Passwords. \(detail)")
            }
        }
    }

    func dropOffer() {
        offering = nil
        appleOfferExpiry = nil
    }

    private var appleSaveEnabled: Bool {
        if #available(macOS 15.4, *) {
            return prefs.applePasswords && prefs.savesToApplePasswords
        }
        return false
    }

    private func passwordOffersEnabled(on host: String) -> Bool {
        guard prefs.savesPasswords, !Vault.isNever(host) else {
            return false
        }
        if #available(macOS 15.4, *), Extensions.of(profileID).passwordSavingTakenBy != nil {
            return false
        }
        return true
    }

    private func offerAppleSave(_ login: Login, origin: String, tabID: Tab.ID, updateOnly: Bool = false) {
        guard let host = URL(string: origin)?.host() else {
            return
        }
        if !updateOnly && login.user.isEmpty {
            showAppleOffer(Offer(login: login, changed: false, destination: .apple(origin: origin, tab: tabID)))
            return
        }
        let revision = credentialOfferRevision
        let apple = applePasswords
        Task { [weak self] in
            let names = await apple.logins(for: host, tab: tabID, forSaving: true) { [weak self] in
                self?.credentialOfferRevision == revision && self?.appleSaveEnabled == true
            }
            guard let self,
                  !retired,
                  credentialOfferRevision == revision,
                  appleSaveEnabled,
                  passwordOffersEnabled(on: login.host) else {
                return
            }
            let updating = updateOnly || names.contains { $0.user == login.user }
            var accounts: [String] = []
            if login.user.isEmpty {
                accounts = ApplePasswords.updateAccounts(names, origin: origin)
                guard !accounts.isEmpty else {
                    announce("No matching account in Apple Passwords.")
                    return
                }
            } else if updating && !ApplePasswords.canUpdate(names, user: login.user, origin: origin) {
                if updateOnly {
                    announce("Check this account in Apple Passwords.")
                }
                return
            }
            let offer = Offer(
                login: login,
                changed: updating,
                destination: .apple(origin: origin, tab: tabID),
                accounts: accounts
            )
            showAppleOffer(offer)
        }
    }

    private func showAppleOffer(_ offer: Offer) {
        guard offering != offer else {
            return
        }
        offering = offer
        // Enough time to connect in Settings, even if the form is gone.
        let expiry = UUID()
        appleOfferExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard let self, appleOfferExpiry == expiry else {
                return
            }
            if case .apple = offering?.destination {
                dropOffer()
            }
        }
    }

    // MARK: - cards (Cards.swift)

    /// A card typed into a page and sent, waiting to be offered a place in
    /// the keychain: held in memory only until you answer, or two minutes.
    @Published private(set) var cardOffering: CardOffer?

    struct CardOffer: Equatable {
        let secret: CardSecret
        /// The site it was sent from (registrable domain).
        let site: String
        let at: Date
        var title: String {
            secret.brand.name + " " + CardNumber.masked(secret.last4)
        }
    }

    /// The card offer's Save.
    func keepCardOffer() {
        guard let offer = cardOffering else {
            return
        }
        cardOffering = nil
        guard CardKeeper.macHasPassword else {
            announce(CardKeeper.needsPassword)
            return
        }
        guard CardKeeper.shelf.keep(offer.secret, nickname: "", replacing: nil) != nil else {
            announce(CardKeeper.macHasPassword ? "The keychain refused it" : CardKeeper.needsPassword)
            return
        }
        cardsChanged &+= 1
        announce("\(offer.title) saved in Search")
    }

    func dropCardOffer() {
        cardOffering = nil
    }

    /// Never offered again for this site.
    func neverCardOffer() {
        guard let offer = cardOffering else {
            return
        }
        CardKeeper.never.insert(offer.site)
        cardOffering = nil
        announce("Never for \(offer.site)")
    }

    /// Bumped when Settings' list of cards or addresses should read again.
    @Published var cardsChanged = 0

    /// A page sent a form with a card in it: offered a place in the
    /// keychain if it is a real number (Luhn and length), with an expiry,
    /// and not already kept. Never silently, never in a private tab (Tab
    /// says nothing there), never from a site told never.
    private func cardSent(from tab: Tab, site host: String, _ fields: [String: String]) {
        guard prefs.fillsCards,
              CardKeeper.usable,
              !tab.shy,
              !tab.agent,
              tab.address.flatMap(Browser.extensionHost(of:)) == nil,
              CardGate.secure(scheme: tab.pageAddress?.scheme, host: tab.pageAddress?.host()),
              !CardKeeper.isNever(host),
              let number = fields["number"].flatMap(CardNumber.clean),
              CardNumber.valid(number)
        else {
            return
        }
        let expiry = fields["cc-exp"].flatMap(CardExpiry.parse)
            ?? fields["cc-exp-month"].flatMap(Int.init).flatMap { month in
                fields["cc-exp-year"].flatMap(Int.init).flatMap { CardExpiry(month: month, year: $0) }
            }
        guard let expiry, !expiry.expired() else {
            return
        }
        let holder = fields["cc-name"]
            ?? [fields["cc-given-name"], fields["cc-family-name"]].compactMap { $0 }.joined(separator: " ")
        let secret = CardSecret(number: number, holder: String(holder.prefix(80)), expiry: expiry)
        guard !CardKeeper.known(secret) else {
            return
        }
        let offer = CardOffer(secret: secret, site: Vault.registrable(host), at: Date())
        cardOffering = offer
        // Not left in memory for ever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard let self, self.cardOffering == offer else {
                return
            }
            self.cardOffering = nil
        }
    }

    /// Never for this site. Some sites you sign into on purpose with nothing
    /// you want remembered.
    func neverOffer() {
        guard let offer = offering else {
            return
        }
        Vault.never(offer.login.host)
        dropOffer()
        announce("Never for \(offer.login.host)")
    }

    /// The caret in a sign-in box: the accounts kept for this site, and the
    /// Mac's passkeys for a page waiting for one, hang from the box, and go
    /// when the caret does. Nothing is filled on its own — the way Safari
    /// does it, and what a person expects.
    private func hang(
        from tab: Tab,
        _ spot: CGRect?,
        passwords: Bool,
        name: Bool = false,
        wide: Bool = true,
        code: Bool = false,
        fill: Tab.Fill? = nil
    ) {
        guard let spot else {
            if field?.tab == tab.id {
                field = nil
                appleAsk += 1
            }
            if looked?.tab == tab.id {
                looked = nil
            }
            if pickedInto == tab.id {
                pickedInto = nil
            }
            guard suggesting?.tab == tab.id else {
                return
            }
            lowering?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, suggesting?.tab == tab.id else {
                    return
                }
                suggesting = nil
            }
            lowering = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            return
        }
        lowering?.cancel()
        field = (tab.id, spot, passwords, name, code)
        // Picking the current password must not suppress a different
        // action when the caret moves to the new-password field.
        if case .generate = fill, pickedInto == tab.id {
            pickedInto = nil
        }
        guard tab.id == activeID,
              pickedInto != tab.id,
              let host = curtain.host(of: tab.pageAddress)
        else {
            return
        }
        // A page that came over plain http can have been written by
        // anyone on the way here — a café's network, a hotel's. It is
        // offered only what was kept from plain http too, never an
        // account kept from the https site of the same name.
        let inTheClear = tab.pageAddress?.scheme?.lowercased() == "http"
        // The same box, moved by a scroll: the list up follows it, keeping
        // its accounts and the moment it came up (a click is refused for
        // its first half second, which every frame used to start again);
        // a box with no accounts stays without, and the keychain isn't
        // asked again until the caret leaves.
        let frameKey = Self.gateFrame(tab.fieldFrame)?.origin ?? "page"
        if let looked,
           looked.tab == tab.id,
           looked.host == host,
           looked.clear == inTheClear,
           looked.name == name,
           looked.wide == wide,
           looked.code == code,
           looked.fill == fill,
           lookedFrame == frameKey {
            // A keystroke in the box: the same accounts, narrowed.
            if var up = suggesting, up.tab == tab.id, up.spot != spot || up.typed != tab.fieldTyped {
                up.spot = spot
                up.typed = tab.fieldTyped
                suggesting = up
            }
            return
        }
        looked = (tab.id, host, inTheClear, name, wide, code, fill)
        lookedFrame = frameKey
        if case let .generate(field, needsAccount) = fill {
            appleAsk += 1
            suggesting = nil
            guard canGenerate(in: tab, host: host),
                  let origin = ApplePasswords.saveOrigin(for: tab.pageAddress) else {
                return
            }
            let list = Suggesting(
                tab: tab.id,
                spot: spot,
                logins: [],
                host: host,
                clear: false,
                generation: field,
                page: tab.pageAddress
            )
            guard needsAccount else {
                suggesting = list
                return
            }
            // A nameless change has no new-account save path. Check that
            // the picker can offer an exact account before generating.
            guard tab.built?.window?.isKeyWindow == true else {
                return
            }
            let ask = appleAsk, apple = applePasswords
            Task { [weak self, weak tab] in
                let names = await apple.logins(for: host, tab: list.tab, forSaving: true) { [weak self, weak tab] in
                    self?.appleAsk == ask && tab?.built?.window?.isKeyWindow == true
                }
                guard let self,
                      let tab,
                      appleAsk == ask,
                      tab.id == activeID,
                      tab.pageAddress == list.page,
                      tab.built?.window?.isKeyWindow == true,
                      looked?.fill == fill,
                      canGenerate(in: tab, host: host),
                      !ApplePasswords.updateAccounts(names, origin: origin).isEmpty else {
                    return
                }
                var ready = list
                ready.shown = Date()
                ready.spot = self.field?.spot ?? spot
                suggesting = ready
            }
            return
        }
        if code {
            hangCodes(from: tab, spot, host: host, wide: wide)
            return
        }
        // Passwords only for a box that goes with one: a box for passkeys
        // alone has no password to put anywhere. A box that only might be a
        // sign-in's gets this host's own accounts, never the rest of the
        // site's: console.cloud.google.com's project name is not Gmail's.
        // A same-site sign-in frame of another host (#2320) is looked up by
        // its own host, as Chrome keys an iframe's accounts on the frame's
        // origin: a box there that only might be a sign-in gets that host's
        // own accounts, never the page's.
        let accountsHost = FormRelay.accountsHost(
            page: host,
            frame: tab.fieldFrameHost,
            signInFrame: tab.signInFrameFocused
        )
        var kept = prefs.fillsPasswords && passwords
            ? Vault.kept(matching: accountsHost, wide: wide).filter { !inTheClear || $0.clear } : []
        // The account whose name the step before was sent with comes first:
        // the password page of a sign-in that asks for the name first.
        if let given = tab.givenName(),
           let at = kept.firstIndex(where: { $0.user.caseInsensitiveCompare(given) == .orderedSame }) {
            kept.insert(kept.remove(at: at), at: 0)
        }
        // All of them: a long list scrolls (#1215), and a cap left the
        // sixth account out of reach (#1525).
        let known = kept
        // A page waiting for a passkey has it under its sign-in's boxes, not
        // under a box for your address.
        let passkeys = fill == nil ? Passkeys.shared.offered(in: tab.built) : []
        // The Mac's Passwords app, when turned on: an https page of an
        // ordinary tab only, asked about by its own host. Paired, its names
        // join the list when the helper answers; not yet, a row offers to
        // connect.
        let appleHost = prefs.applePasswords && prefs.fillsPasswords && passwords
            ? ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) : nil
        let apple = applePasswords
        let connect = appleHost != nil && apple.state == .idle && applePairing?.tab != tab.id
        // Paired: the app's own row at the foot of a list that is up anyway.
        // Alone it waits for the helper's answer (lookUpApple), so a list
        // doesn't come up with it and then grow.
        let open = appleHost != nil && apple.state == .paired
        // Off, and nothing of Search's own for this site: the offer, once.
        // The row already up under this box stays up while it is there.
        let offer: String? = {
            if let up = suggesting,
               up.tab == tab.id,
               let site = up.appleOffer,
               site == Vault.registrable(host) {
                return site
            }
            return applePasswordsOffer.site(
                for: .init(
                    page: tab.pageAddress,
                    privateTab: tab.shy,
                    frameHost: tab.fieldFrameHost,
                    passwords: passwords,
                    kept: known.count
                ),
                .init(
                    appleOn: prefs.applePasswords,
                    fills: prefs.fillsPasswords,
                    helper: ApplePasswordsOffer.benchHelper ?? ApplePasswordsOffer.helperHere,
                    testRun: Store.testing,
                    benchAsks: ApplePasswordsOffer.benchAsks
                )
            )
        }()
        appleAsk += 1
        // Asked only for the tab in front of you, in the window you are in.
        if let appleHost, apple.state == .paired, tab.built?.window?.isKeyWindow == true {
            lookUpApple(appleHost, in: tab, host: host, name: name, wide: wide)
        }
        // A box for a detail of yours: your card in Contacts, if turned on
        // and allowed.
        let box: Int? = switch fill {
        case .contact(_, let box), .card(_, let box):
            box
        case .generate, nil:
            nil
        }
        let contacts: [MeCard.Offer] = {
            guard case .contact(let kind, _) = fill else {
                return []
            }
            let mine = prefs.fillsContacts && MeCard.allowed ? MeCard.shared.offers(for: kind) : []
            // Addresses saved in Search, never in a private tab.
            let saved = prefs.fillsCards && !tab.shy ? SavedAddress.offers(CardKeeper.shelf.addresses(), for: kind) : []
            return Array((mine + saved).prefix(6))
        }()
        // A card's box: the cards saved in Search, where CardGate allows
        // (never a private tab, an agent's, plain http, or a frame of
        // another site that is no known payment service's).
        let frame = tab.fieldFrame
        let cards: [SavedCard] = {
            guard case .card = fill,
                  prefs.fillsCards,
                  CardKeeper.usable,
                  CardGate.offers(
                      page: tab.pageAddress,
                      privateTab: tab.shy,
                      agent: tab.agent,
                      frame: Self.gateFrame(frame),
                      extra: Store.testing ? CardGate.testPaymentOrigins : [],
                      site: Vault.registrable
                  )
            else {
                return []
            }
            return CardKeeper.shelf.cards().filter { !$0.expiry.expired() }
        }()
        guard !known.isEmpty || !passkeys.isEmpty || connect || offer != nil || !contacts.isEmpty || !cards.isEmpty
        else {
            suggesting = nil
            return
        }
        let targetFrame = frame.flatMap { $0.isMainFrame ? nil : $0 }
        // What is under the pointer changed: the half second starts again.
        if let up = suggesting,
           up.tab == tab.id,
           up.logins == known,
           up.passkeys == passkeys,
           up.nameOnly == name,
           up.appleConnect == connect,
           up.appleOpen == open,
           up.apple.isEmpty,
           up.wide == wide,
           up.appleOffer == offer,
           up.contacts == contacts,
           up.box == box,
           up.cards == cards,
           Self.gateFrame(up.frame)?.origin == Self.gateFrame(targetFrame)?.origin,
           up.page == (contacts.isEmpty && cards.isEmpty ? nil : tab.pageAddress) {
            suggesting?.spot = spot
            suggesting?.frame = targetFrame
            suggesting?.typed = tab.fieldTyped
            return
        }
        suggesting = Suggesting(
            tab: tab.id,
            spot: spot,
            logins: known,
            passkeys: passkeys,
            host: host,
            clear: inTheClear,
            nameOnly: name,
            appleHost: appleHost,
            appleConnect: connect,
            appleOpen: open,
            appleOffer: offer,
            wide: wide,
            contacts: contacts,
            cards: cards,
            frame: targetFrame,
            box: box,
            page: contacts.isEmpty && cards.isEmpty ? nil : tab.pageAddress,
            typed: tab.fieldTyped
        )
        if let offer {
            applePasswordsOffer.shown(on: offer)
        }
    }

    private func canGenerate(in tab: Tab, host: String) -> Bool {
        prefs.generatesPasswords && prefs.fillsPasswords && appleSaveEnabled && !tab.agent &&
            ApplePasswords.saveOrigin(for: tab.pageAddress) != nil && !tab.shy &&
            applePasswords.state == .paired && passwordOffersEnabled(on: host)
    }

    func generatePassword() {
        guard let list = suggesting,
              let field = list.generation,
              let page = list.page,
              let tab = tabs.first(where: { $0.id == list.tab }),
              tab.id == activeID,
              Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        guard tab.pageAddress == page, canGenerate(in: tab, host: list.host) else {
            return
        }
        guard let password = SecCreateSharedWebCredentialPassword() as String? else {
            announce("Couldn't generate a password")
            return
        }
        tab.fillGeneratedPassword(password, field: field, onlyOn: page) { [weak self] filled in
            if !filled {
                self?.announce("Check the password fields and the site's password rules")
            }
        }
    }

    /// The caret in a box for a verification code: the accounts the Mac's
    /// Passwords app keeps a code for hang from it, when it is turned on.
    /// Nothing of Search's own goes in such a box, and the offer to turn it
    /// on stays with sign-in boxes. `wide`: the box says it takes a code, so
    /// codes kept for a domain above this host may come (udg.edu's on
    /// adas.udg.edu, ApplePasswords.codeBelongs), and not paired yet a row offers
    /// to connect. Otherwise it is a guess: this host's codes alone, and no
    /// row of its own for a box that may be something else.
    private func hangCodes(from tab: Tab, _ spot: CGRect, host: String, wide: Bool) {
        appleAsk += 1
        guard prefs.applePasswords,
              prefs.fillsPasswords,
              let appleHost = ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy)
        else {
            suggesting = nil
            return
        }
        let apple = applePasswords
        // Asked only for the tab in front of you, in the window you are in.
        // A test run has no such window, and no real helper to ask.
        if apple.state == .paired, tab.built?.window?.isKeyWindow == true || Store.testing {
            lookUpCodes(appleHost, in: tab, host: host, wide: wide)
        }
        guard wide, apple.state == .idle, applePairing?.tab != tab.id else {
            suggesting = nil
            return
        }
        let targetFrame = tab.fieldFrame.flatMap { $0.isMainFrame ? nil : $0 }
        suggesting = Suggesting(
            tab: tab.id,
            spot: spot,
            logins: [],
            host: host,
            clear: false,
            appleHost: appleHost,
            appleConnect: true,
            frame: targetFrame
        )
    }

    /// Asks Apple's helper whose codes it keeps for the page, and hangs them
    /// from the box if the caret is still in it, on the same page.
    private func lookUpCodes(_ appleHost: String, in tab: Tab, host: String, wide: Bool) {
        let ask = appleAsk
        Task { [weak self] in
            guard let keeper = self?.applePasswords else {
                return
            }
            let found = await keeper.codes(for: appleHost, tab: tab.id) { [weak self] in
                self?.appleAsk == ask
            }
            guard let self,
                  ask == appleAsk,
                  let field,
                  field.tab == tab.id,
                  field.code,
                  tab.id == activeID,
                  ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost
            else {
                return
            }
            let codes = found.filter { ApplePasswords.codeBelongs($0.domain, to: appleHost, wide: wide) }
            guard !codes.isEmpty else {
                return
            }
            let targetFrame = tab.fieldFrame.flatMap { $0.isMainFrame ? nil : $0 }
            suggesting = Suggesting(
                tab: tab.id,
                spot: field.spot,
                logins: [],
                host: host,
                clear: false,
                codes: codes,
                appleHost: appleHost,
                wide: wide,
                frame: targetFrame
            )
        }
    }

    /// Asks Apple's helper for the names it keeps for the page, and adds
    /// them under the box if the caret is still in it, on the same page.
    private func lookUpApple(_ appleHost: String, in tab: Tab, host: String, name: Bool, wide: Bool) {
        let ask = appleAsk
        Task { [weak self] in
            // A page that moves the caret from box to box queues no backlog:
            // a question the caret has already left is never sent.
            guard let keeper = self?.applePasswords else {
                return
            }
            let found = await keeper.logins(for: appleHost, tab: tab.id) { [weak self] in
                self?.appleAsk == ask
            }
            guard let self,
                  ask == appleAsk,
                  let field,
                  field.tab == tab.id,
                  tab.id == activeID,
                  ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost
            else {
                return
            }
            let mine = suggesting?.tab == tab.id ? suggesting?.logins ?? [] : []
            let apple = ApplePasswords.offered(
                found,
                to: FormRelay.accountsHost(
                    page: appleHost,
                    frame: tab.fieldFrameHost,
                    signInFrame: tab.signInFrameFocused
                ),
                wide: wide,
                besides: mine
            )
            if mine.isEmpty {
                ApplePasswords.noteNoneOffered(found, offered: apple.count, wide: wide)
            }
            if var up = suggesting, up.tab == tab.id {
                guard !apple.isEmpty || !up.appleOpen else {
                    return
                }
                up.apple = apple
                up.appleHost = appleHost
                up.appleConnect = false
                up.appleOpen = true
                // New rows under the pointer: the half second starts again.
                up.shown = Date()
                suggesting = up
            } else {
                // Nothing kept for the site, in either place: a box that is
                // clearly a sign-in's still gets the app's row, as under
                // Apple's extension, for a login kept under another site's
                // name. A box that only might be one gets nothing.
                guard !apple.isEmpty || wide else {
                    return
                }
                let targetFrame = tab.fieldFrame.flatMap { $0.isMainFrame ? nil : $0 }
                suggesting = Suggesting(
                    tab: tab.id,
                    spot: field.spot,
                    logins: [],
                    host: host,
                    clear: false,
                    nameOnly: name,
                    apple: apple,
                    appleHost: appleHost,
                    appleOpen: true,
                    frame: targetFrame,
                    typed: tab.fieldTyped
                )
            }
        }
    }

    /// One of the rows from your card in Contacts: its details into the
    /// boxes of the form, if the page is still the one it was offered on.
    /// `alone` (shift held as it was clicked): into the box with the caret
    /// only.
    func choose(_ contact: MeCard.Offer, alone: Bool = false) {
        lowering?.cancel()
        guard let list = suggesting, let tab = tabs.first(where: { $0.id == list.tab }) else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        guard let page = list.page,
              let origin = Tab.origin(of: page),
              Tab.origin(of: tab.pageAddress) == origin else {
            return
        }
        pickedInto = tab.id
        tab
            .fillContact(
                contact.fields,
                alone: alone,
                box: list.box,
                onlyOn: page,
                flash: !Motion.reduced
            ) { [weak self] worked in
                if !worked {
                    self?.announce("Couldn't find the form's boxes anymore")
                }
            }
    }

    /// A frame as CardGate weighs it; nil for the page itself.
    static func gateFrame(_ frame: WKFrameInfo?) -> CardGate.Frame? {
        guard let frame, !frame.isMainFrame else {
            return nil
        }
        let origin = frame.securityOrigin
        return CardGate.Frame(scheme: origin.protocol, host: origin.host, port: origin.port)
    }

    /// One of the cards saved in Search, picked under a card box: the Mac's
    /// owner is asked (Touch ID or the Mac's password; a yes holds a minute
    /// for the site), the card read from the keychain, and only the details
    /// the box's form has boxes for go into the frame the list hung from,
    /// if it is still on the origin it was offered on. Never the security
    /// code. The number is let go of as soon as it is handed over.
    func choose(_ card: SavedCard) {
        lowering?.cancel()
        guard let list = suggesting, let tab = tabs.first(where: { $0.id == list.tab }) else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        let frame = list.frame
        guard prefs.fillsCards,
              let page = list.page,
              let pageOrigin = Tab.origin(of: page),
              Tab.origin(of: tab.pageAddress) == pageOrigin,
              let host = page.host()?.lowercased(),
              CardGate.offers(
                  page: page,
                  privateTab: tab.shy,
                  agent: tab.agent,
                  frame: Self.gateFrame(frame),
                  extra: Store.testing ? CardGate.testPaymentOrigins : [],
                  site: Vault.registrable
              )
        else {
            return
        }
        let origin = Self.gateFrame(frame)?.origin ?? pageOrigin
        pickedInto = tab.id
        CardProof.ask(Vault.registrable(host), reason: "fill your \(card.title)") { [weak self] context in
            guard let self, let context else {
                return
            }
            // Touch ID can take a while: still the same page, in front.
            guard tabs.contains(where: { $0 === tab }),
                  tab.id == activeID,
                  Tab.origin(of: tab.pageAddress) == pageOrigin else {
                return
            }
            tab.cardKinds(box: list.box, frame: frame, origin: origin) { [weak self] kinds in
                MainActor.assumeIsolated {
                    guard let self else {
                        return
                    }
                    guard !kinds.isEmpty else {
                        self.announce("Couldn't find the card's boxes anymore")
                        return
                    }
                    guard let secret = CardKeeper.shelf.secret(of: card.id, context: context) else {
                        self.announce("The keychain didn't hand the card over")
                        return
                    }
                    tab.fillCard(
                        secret.fields(for: Set(kinds)),
                        box: list.box,
                        frame: frame,
                        origin: origin,
                        flash: !Motion.reduced
                    ) { [weak self] filled in
                        MainActor.assumeIsolated {
                            if filled <= 0 {
                                self?.announce("Couldn't find the card's boxes anymore")
                            }
                        }
                    }
                }
            }
        }
    }

    /// One of the Passwords app's accounts, picked by name. Its password is
    /// asked for now (macOS may want Touch ID), put into the page if it is
    /// still the page it was asked for, and not kept.
    func choose(_ apple: AppleLogin) {
        lowering?.cancel()
        guard let list = suggesting,
              let tab = tabs.first(where: { $0.id == list.tab }),
              let appleHost = list.appleHost else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        let frame = list.frame
        guard ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost,
              ApplePasswords.belongs(apple.sites, to: appleHost),
              frame.map({
                  FormRelay.sameSiteFrame(
                      scheme: $0.securityOrigin.protocol,
                      host: $0.securityOrigin.host,
                      as: tab.pageAddress
                  )
              }) ?? true
        else {
            return
        }
        pickedInto = tab.id
        if list.nameOnly {
            tab.fillName(apple.user, in: frame) { [weak self] worked in
                if !worked {
                    self?.announce("Couldn't find the sign-in fields anymore")
                }
            }
            return
        }
        Task { [weak self] in
            guard let keeper = self?.applePasswords else {
                return
            }
            let found = await keeper.password(for: apple.user, host: appleHost, tab: tab.id)
            guard let self else {
                return
            }
            guard let found else {
                announce("Apple Passwords didn't hand that password over")
                return
            }
            // Touch ID can take a while: the page must still be the one
            // asked for, in front, and the account still this site's.
            guard tabs.contains(where: { $0 === tab }),
                  tab.id == activeID,
                  ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost,
                  ApplePasswords.belongs(found.sites, to: appleHost),
                  frame.map({
                      FormRelay.sameSiteFrame(
                          scheme: $0.securityOrigin.protocol,
                          host: $0.securityOrigin.host,
                          as: tab.pageAddress
                      )
                  }) ?? true
            else {
                return
            }
            tab.appleFill = AppleFill(host: appleHost, user: apple.user, password: found.password)
            // Over https only, on that host (just checked), and in the page
            // or same-site frame at that very origin, port and all (Tab.fill).
            tab
                .fill(
                    user: apple.user,
                    password: found.password,
                    apple: true,
                    onlyOn: tab.pageAddress,
                    in: frame
                ) { [weak self] worked in
                    if !worked {
                        self?.announce("Couldn't find the sign-in fields anymore")
                    }
                }
        }
    }

    /// One of the Passwords app's verification codes, picked by its account.
    /// It is asked for now (macOS may want Touch ID), put into the page if it
    /// is still the page it was asked for, and not kept.
    func choose(_ code: AppleCode) {
        lowering?.cancel()
        guard let list = suggesting,
              let tab = tabs.first(where: { $0.id == list.tab }),
              let appleHost = list.appleHost else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        let frame = list.frame
        guard ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost,
              ApplePasswords.codeBelongs(code.domain, to: appleHost, wide: list.wide),
              frame.map({
                  FormRelay.sameSiteFrame(
                      scheme: $0.securityOrigin.protocol,
                      host: $0.securityOrigin.host,
                      as: tab.pageAddress
                  )
              }) ?? true
        else {
            return
        }
        pickedInto = tab.id
        Task { [weak self] in
            guard let keeper = self?.applePasswords else {
                return
            }
            let value = await keeper.code(of: code, host: appleHost, tab: tab.id)
            guard let self else {
                return
            }
            guard let value else {
                announce("Apple Passwords didn't hand that code over")
                return
            }
            // Touch ID can take a while: the page must still be the one
            // asked for, and in front.
            guard tabs.contains(where: { $0 === tab }),
                  tab.id == activeID,
                  ApplePasswords.offers(on: tab.pageAddress, privateTab: tab.shy) == appleHost,
                  frame.map({
                      FormRelay.sameSiteFrame(
                          scheme: $0.securityOrigin.protocol,
                          host: $0.securityOrigin.host,
                          as: tab.pageAddress
                      )
                  }) ?? true,
                  let page = tab.pageAddress
            else {
                return
            }
            tab.fillCode(value, onlyOn: page, in: frame) { [weak self] worked in
                if !worked {
                    self?.announce("Couldn't find the box for the code anymore")
                }
            }
        }
    }

    /// The row that connects Apple Passwords: the pairing starts, and the
    /// code is typed into a small card of Search's own where the list was,
    /// not in Settings. Once paired, the caret goes back to the box and the
    /// accounts come up under it.
    func connectApplePasswords() {
        lowering?.cancel()
        // The same half second as any row: a click already on its way when
        // a page put the caret in a box isn't a choice.
        guard let list = suggesting, Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        beginApplePairing(on: list.tab, at: list.spot)
    }

    /// "Open Passwords App": the app comes up looking for the page's host,
    /// brought up by Apple's helper, or by Search itself if the helper
    /// couldn't be told. The box is looked at afresh next time the caret
    /// is in it, so an account given this site in the app meanwhile comes
    /// up under it.
    func openApplePasswordsApp() {
        lowering?.cancel()
        guard let list = suggesting,
              list.appleOpen,
              let host = list.appleHost,
              Date().timeIntervalSince(list.shown) > 0.5
        else {
            return
        }
        suggesting = nil
        looked = nil
        guard !applePasswords.openApp(searching: host),
              !Store.testing,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords")
        else {
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// "Use your Apple passwords?" clicked: the switch turned on, as in
    /// Settings › Passwords, and the pairing card where the list was. Once
    /// paired, the caret goes back to the box and the accounts come up.
    func useApplePasswords() {
        lowering?.cancel()
        guard let list = suggesting, list.appleOffer != nil, Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        offerAnswered = true
        suggesting = nil
        prefs.applePasswords = true
        beginApplePairing(on: list.tab, at: list.spot)
    }

    /// The offer's ✕: "don't offer again", anywhere. The rest of the list
    /// stays.
    func neverOfferApplePasswords() {
        lowering?.cancel()
        guard var list = suggesting, list.appleOffer != nil, Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        applePasswordsOffer.dismissed()
        offerAnswered = true
        list.appleOffer = nil
        let empty = list.logins.isEmpty && list.passkeys.isEmpty && list.apple.isEmpty && !list.appleConnect
            && !list.appleOpen && list.contacts.isEmpty && list.cards.isEmpty
        suggesting = empty ? nil : list
    }

    /// For a test run only: the offer under a box of `tab`, as `hang` puts
    /// it up, `age` seconds ago; or (nil) the list taken down as the caret
    /// leaving takes it.
    func testOffer(on tab: Tab.ID?, site: String = "example.com", age: TimeInterval = 1) {
        guard Store.testing else {
            return
        }
        guard let tab else {
            suggesting = nil
            return
        }
        var list = Suggesting(
            tab: tab,
            spot: CGRect(x: 40, y: 120, width: 280, height: 30),
            logins: [],
            host: site,
            clear: false,
            appleOffer: site
        )
        list.shown = Date().addingTimeInterval(-age)
        suggesting = list
        applePasswordsOffer.shown(on: site)
    }

    /// For a test run only: `list` hung up as `hang` puts one up.
    func testSuggest(_ list: Suggesting) {
        guard Store.testing else {
            return
        }
        suggesting = list
    }

    /// Pairing with Apple Passwords from under a sign-in box: the card that
    /// takes the code, over the page it was asked from. Native, never in the
    /// page; the page learns nothing of it.
    @Published private(set) var applePairing: ApplePairing?

    struct ApplePairing: Equatable {
        let tab: Tab.ID
        let spot: CGRect
    }

    /// The Passwords app's connection. One for the whole app; a test gives
    /// its own, with a made-up helper.
    var applePasswords = ApplePasswords.shared
    private var pairingWatch: AnyCancellable?

    func beginApplePairing(on tab: Tab.ID, at spot: CGRect) {
        let apple = applePasswords
        applePairing = ApplePairing(tab: tab, spot: spot)
        pairingWatch = apple.$state
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                MainActor.assumeIsolated {
                    if state == .paired {
                        self?.endApplePairing(paired: true)
                    }
                }
            }
        if apple.state == .idle {
            Task {
                await apple.connect()
            }
        }
    }

    /// The card goes. Paired: the caret back in the page's box, which says
    /// so again (focusin), and its accounts are asked for. Cancelled: the
    /// helper is stopped and its window with it.
    func endApplePairing(paired: Bool) {
        guard let pairing = applePairing else {
            return
        }
        applePairing = nil
        pairingWatch = nil
        if !paired, applePasswords.state != .paired {
            applePasswords.disconnect()
        }
        // Only the page it was asked from, still in front: never another.
        guard pairing.tab == activeID,
              let tab = tabs.first(where: { $0.id == pairing.tab }),
              let web = tab.built,
              let window = web.window
        else {
            return
        }
        looked = nil
        pickedInto = nil
        window.makeFirstResponder(web)
    }

    /// One of the accounts in the list, picked by name.
    func choose(_ login: Kept) {
        lowering?.cancel()
        guard let list = suggesting, let tab = tabs.first(where: { $0.id == list.tab }) else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        // The tab may have gone somewhere else while the list was up: a
        // redirect, a script. What was offered for one site is never put
        // into another's page.
        let frame = list.frame
        guard curtain.host(of: tab.pageAddress) == list.host,
              (tab.pageAddress?.scheme?.lowercased() == "http") == list.clear,
              frame.map({
                  FormRelay.sameSiteFrame(
                      scheme: $0.securityOrigin.protocol,
                      host: $0.securityOrigin.host,
                      as: tab.pageAddress
                  )
              }) ?? true
        else {
            return
        }
        pickedInto = tab.id
        // A first step: the name alone, the password waits for its page.
        if list.nameOnly {
            tab.fillName(login.user, in: frame) { [weak self] worked in
                if !worked {
                    self?.announce("Couldn't find the sign-in fields anymore")
                }
            }
            return
        }
        // Asked for Touch ID first, when Settings says so (idea 993): the
        // secret is not even read until the owner has said yes, and a
        // cancel fills nothing.
        guard prefs.asksBeforeFilling else {
            fill(login, into: tab, host: list.host, clear: list.clear, frame: frame)
            return
        }
        Vault.FillProof.ask(list.host, shy: tab.shy) { [weak self, weak tab] ok in
            guard ok, let self, let tab else {
                return
            }
            self.fill(login, into: tab, host: list.host, clear: list.clear, frame: frame)
        }
    }

    /// A kept account's password into the page it was picked for: read from
    /// the keychain now, once it is picked (see `Vault.kept(for:)`). Asked
    /// again whether the tab is still on that site, since the Touch ID
    /// question may have stood a while; a page that moved on gets nothing.
    private func fill(_ kept: Kept, into tab: Tab, host: String, clear: Bool, frame: WKFrameInfo? = nil) {
        guard tabs.contains(where: { $0.id == tab.id }),
              curtain.host(of: tab.pageAddress) == host,
              (tab.pageAddress?.scheme?.lowercased() == "http") == clear,
              frame.map({
                  FormRelay.sameSiteFrame(
                      scheme: $0.securityOrigin.protocol,
                      host: $0.securityOrigin.host,
                      as: tab.pageAddress
                  )
              }) ?? true
        else {
            return
        }
        guard let login = Vault.login(kept) else {
            announce("The keychain refused it")
            return
        }
        tab.fill(user: login.user, password: login.password, onlyOn: tab.pageAddress, in: frame) { [weak self] worked in
            guard worked else {
                self?.announce("Couldn't find the sign-in fields anymore")
                return
            }
            Vault.touch(kept)
        }
    }

    /// One of the passkeys in the list: the Mac's sheet for it, and the
    /// page's request answered with it.
    func choose(_ passkey: Passkeys.Offered) {
        lowering?.cancel()
        guard let list = suggesting,
              let tab = tabs.first(where: { $0.id == list.tab }),
              let web = tab.built else {
            return
        }
        guard Date().timeIntervalSince(list.shown) > 0.5 else {
            return
        }
        suggesting = nil
        guard curtain.host(of: tab.pageAddress) == list.host,
              (tab.pageAddress?.scheme?.lowercased() == "http") == list.clear
        else {
            return
        }
        pickedInto = tab.id
        Passkeys.shared.sign(in: web, with: passkey.id)
    }

    func dropChoice() {
        appleAsk += 1 // A lookup still underway must not reopen a dismissed list.
        suggesting = nil
    }

    /// ↓ or ↑ while the list hangs from the box the caret is in: the row lit
    /// moves, as in Safari. ↓ from the box lights the first; ↑ from the first
    /// goes back to the box, nothing lit; ↓ on the last stays there. False
    /// when the key isn't the list's: no list, or ↑ with nothing lit, which
    /// stays the page's.
    func moveChoice(by step: Int) -> Bool {
        guard var list = suggesting, list.tab == activeID else {
            return false
        }
        let count = list.choices.count
        guard count > 0 else {
            return false
        }
        switch (list.lit, step > 0) {
        case (nil, true):
            list.lit = 0
        case (nil, false):
            return false
        case (let at?, true):
            list.lit = min(at + 1, count - 1)
        case (let at?, false):
            list.lit = at > 0 ? at - 1 : nil
        }
        suggesting = list
        return true
    }

    /// Return on the row lit: as a click on it. `alone` (⇧ held) puts one of
    /// your card's rows into the box alone, as a shift-click does. False with
    /// nothing lit: Return is the page's, and sends its form.
    func takeLitChoice(alone: Bool = false) -> Bool {
        guard var list = suggesting,
              list.tab == activeID,
              let at = list.lit,
              list.choices.indices.contains(at) else {
            return false
        }
        // Come to with the arrows: chosen, not a click already on its way
        // when the list came up, which the half second is there to refuse.
        list.shown = .distantPast
        suggesting = list
        switch list.choices[at] {
        case .passkey(let passkey):
            choose(passkey)
        case .login(let login):
            choose(login)
        case .apple(let login):
            choose(login)
        case .code(let code):
            choose(code)
        case .connect:
            connectApplePasswords()
        case .generate:
            generatePassword()
        case .openApp:
            openApplePasswordsApp()
        case .offer:
            useApplePasswords()
        case .contact(let contact):
            choose(contact, alone: alone)
        case .card(let card):
            choose(card)
        }
        return true
    }

    // The list of what is kept.

    /// Passwords, in a tab. The list is read again each time it is asked for.
    var managing: Bool {
        get { pageTab(.passwords) != nil }
        set {
            if newValue {
                show(InternalPage(.passwords))
            } else {
                putAway(.passwords)
            }
        }
    }
    /// The list, without secrets: see `Kept` and `Vault.all()`.
    @Published private(set) var saved: [Kept] = []
    @Published var hunting = ""
    /// A Remove All… under way, off the main thread (see `forgetShown`).
    @Published private(set) var forgetting = false

    struct SiteRow {
        let host: String
        let logins: [Kept]
    }

    /// Grouped by site, filtered by what has been typed.
    var shownSites: [SiteRow] {
        let needle = hunting.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = needle.isEmpty ? saved : saved.filter {
            $0.host.contains(needle) || $0.user.lowercased().contains(needle)
                || $0.http?.origin.contains(needle) == true || $0.http?.realm?.lowercased().contains(needle) == true
        }
        let groups = Dictionary(grouping: rows, by: \.host)
        return groups.keys.sorted().map { host in
            SiteRow(host: host, logins: groups[host]!.sorted { $0.user < $1.user })
        }
    }

    func relist() {
        saved = Vault.all()
    }

    func keep(host: String, user: String, password: String) {
        guard Vault.save(host: host, user: user, password: password) else {
            announce("The keychain refused it")
            return
        }
        relist()
        announce("Kept for \(host)")
    }

    func forget(_ login: Kept) {
        Vault.forget(login)
        relist()
    }

    /// The panel's Remove All…, or Remove N… while its search narrows the
    /// list: every account the list shows, out of the keychain, once asked.
    /// Only what is shown, so a search for one site never takes the rest
    /// with it. For moving what is kept to a manager of one's own: all at
    /// once, rather than one Remove at a time (#469). Asked, then proved the
    /// way showing one is, since it can't be undone; Return is Cancel's.
    func forgetShown() {
        let shown = shownSites.flatMap(\.logins)
        guard !shown.isEmpty, !forgetting else {
            return
        }
        let count = shown.count
        let many = count == 1 ? "1 password" : "\(count) passwords"
        Ask.sure(
            count == 1 ? "Remove 1 Password?" : "Remove \(count) Passwords?",
            detail: "They're taken out of your keychain. Only the passwords Search keeps are removed: password managers, other apps and other browsers keep theirs. This can't be undone.",
            confirm: "Remove",
            returnCancels: true
        ) { [weak self] in
            Vault.prove("remove \(many)") { ok in
                guard ok, let self, !self.forgetting else {
                    return
                }
                // A keychain delete is a few milliseconds, a few hundred of
                // them a second: off the main thread, as imports are (#380).
                self.forgetting = true
                DispatchQueue.global(qos: .userInitiated).async {
                    // Counted as the keychain answers, not as asked: one
                    // it kept is not reported gone.
                    let gone = shown.filter { Vault.forget($0) }.count
                    DispatchQueue.main.async {
                        self.forgetting = false
                        self.relist()
                        let removed = gone == 1 ? "1 password" : "\(gone) passwords"
                        self.announce(
                            gone == count ? "Removed \(removed)"
                                : gone == 0 ? "The keychain refused them"
                                : "Removed \(gone) of \(many)"
                        )
                    }
                }
            }
        }
    }

    /// A password copied is asked for the way one shown is. It goes on this
    /// Mac's clipboard only, not to your other devices', marked concealed
    /// and transient, which is what clipboard managers go by to keep it out
    /// of their history, and it is taken off again after a minute and a
    /// half unless something else has been copied since.
    func copy(_ login: Kept) {
        Vault.prove("copy the password for \(login.host)") { [weak self] ok in
            guard ok, let self else {
                return
            }
            // Read here, once the Mac has said who this is: what the panel
            // drew its list from holds no secrets.
            guard let password = Vault.secret(of: login) else {
                self.announce("The keychain refused it")
                return
            }
            copySecret(password)
            announce("Password copied")
        }
    }

    func copyBenchToken() {
        guard let token = Bench.shared.token else {
            announce("The bench isn't listening")
            return
        }
        copySecret(token)
        announce("Bench token copied")
    }

    private func copySecret(_ secret: String) {
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(secret, forType: .string)
        board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        let copied = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
            if board.changeCount == copied {
                board.clearContents()
            }
        }
    }

    /// What came back from another browser's store, put in the keychain,
    /// with the sites it was told never to ask about. Saving one already
    /// kept updates it, so bringing the same in again adds nothing twice.
    /// Returns how many were kept.
    func keep(_ found: Chromium.Found) -> Int {
        var kept = 0
        for login in found.logins
            where Vault.save(
                host: login.host,
                user: login.user,
                password: login.password,
                used: login.used,
                clear: login.clear
            ) {
            kept += 1
        }
        var never = Vault.never
        found.never.forEach { never.insert($0) }
        Vault.never = never
        relist()
        return kept
    }

    /// The same, said as it lands.
    func took(_ outcome: Result<Chromium.Found, Error>, from name: String) {
        switch outcome {
        case .success(let found):
            let kept = keep(found)
            ImportRecords.note(name, passwords: kept)
            let locked = found.undecrypted > 0 ? " (\(found.undecrypted) couldn't be decrypted)" : ""
            announce((kept == 0 ? "Nothing new in \(name)" : "\(kept) passwords from \(name)") + locked)
        case .failure(Chromium.Trouble.noPassphrase):
            announce("\(name) didn't give up its keychain key")
        case .failure(Mozilla.Trouble.primaryPassword):
            announce(
                "\(name) has a primary password — export your passwords from it (Settings › Passwords › ⋯ › Export) and bring in the CSV file"
            )
        case .failure:
            announce("Nothing readable in \(name)")
        }
    }

    /// The other browser's history, into this one's. Off the main thread for
    /// the reading; the merge itself is a moment.
    func takePlaces(from source: ImportSource, profile: String? = nil, then done: @escaping (Int) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let places = source.places(profile: profile)
            DispatchQueue.main.async {
                // The profile's history, the one its first space shares,
                // whichever space is on screen: not a signed-out space's own.
                let history = Profiles.history(self.profileID)
                for place in places {
                    history.take(place.url, title: place.title, count: place.count, last: place.last)
                }
                history.settle()
                ImportRecords.note(source.name, places: places.count)
                done(places.count)
            }
        }
    }

    /// Something another browser exported: a bookmarks page, a passwords
    /// file, or Safari's own export (see ImportFile). Read once, never copied.
    ///
    /// `replacing`: Replace Bookmarks… beside File… in Bring Things Over, the
    /// way back of File › Export Bookmarks… after the file was tidied with
    /// another tool: its bookmarks take the place of these rather than
    /// joining them. A command of its own, not a tick box in the panel: the
    /// open panel runs in another process, and a control put in it there
    /// could be neither seen nor ticked.
    func importFile(replacing: Bool = false) {
        guard fileImport == nil else {
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !replacing
        panel.allowsMultipleSelection = false
        if replacing {
            panel.allowedContentTypes = [.html]
            panel.prompt = "Replace"
            panel.message = "A bookmarks file (.html), as File › Export Bookmarks… saves one: its bookmarks take the place of the ones here."
        } else {
            panel.allowedContentTypes = [.html, .commaSeparatedText, .plainText, .zip, .json]
            panel.prompt = "Bring In"
            panel.message = "Choose bookmarks (.html), passwords (.csv), a Safari browsing data export (.zip), or a Search spaces or settings file (.json)."
        }
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        if !replacing, takeSettingsFile(url) {
            return
        }
        // Search's own spaces file (File › Export Spaces…): its spaces.
        if !replacing, let said = takeSpacesFile(url) {
            announce(said)
            return
        }
        Task {
            announce((await takeFile(
                url,
                replacing: replacing ? { [weak self] in self?.confirmReplacing($0, $1, dropped: $2) ?? false } : nil
            )).said)
        }
    }

    /// Asked before a file's bookmarks take the place of these: what goes
    /// is everything here, so the counts are given, to catch the wrong
    /// file being chosen.
    private func confirmReplacing(_ incoming: Int, _ current: Int, dropped: Int) -> Bool {
        func count(_ n: Int) -> String {
            n == 1 ? "1 bookmark" : "\(n.formatted()) bookmarks"
        }
        let profiles = Profiles.shared
        let alert = NSAlert()
        alert.messageText = profiles.several
            ? "Replace the \(count(current)) in \(profiles.profile(profileID).name) with the \(count(incoming)) in the file?"
            : "Replace your \(count(current)) with the \(count(incoming)) in the file?"
        alert.informativeText = Browser.replacingDetail(dropped: dropped)
        alert.addButton(withTitle: "Replace").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// The file's bookmarks, history and passwords, taken in as a browser's
    /// are: bookmarks merged without doubles, history counted once. Says
    /// what came in, and after Safari's export, that the file holds your
    /// passwords in the clear.
    struct FileTake {
        let said: String
        let bookmarks: Int
        let already: Int
        let places: Int
        let kept: Int
        let skipped: Int
        let cancelled: Bool
    }

    /// What Replace Bookmarks… says under its question: what goes, that
    /// sync takes it everywhere, and what in the file won't come.
    static func replacingDetail(dropped: Int) -> String {
        var text = "Every bookmark and folder here now goes, and the file's take their place. With sync on, your other devices get the change too. A copy of the ones here is kept in Backups; to keep one of your own, cancel and choose File › Export Bookmarks…"
        if dropped > 0 {
            text += "\n\n" + (dropped == 1
                ? "1 link in the file isn't a web address (a bookmarklet or a file, say) and won't come in."
                :
                "\(dropped.formatted()) links in the file aren't web addresses (bookmarklets or files, say) and won't come in.")
        }
        return text
    }

    /// `replacing`: the file's bookmarks take the place of these, once it
    /// says yes, given how many come and how many go (asked only when
    /// there are some here to lose); a no brings nothing in.
    @discardableResult
    func takeFile(
        _ url: URL,
        replacing confirm: ((_ incoming: Int, _ current: Int, _ dropped: Int) -> Bool)? = nil
    ) async -> FileTake {
        guard !Browser.fileImportTerminating, fileImport == nil else {
            return FileTake(
                said: "An import is already running",
                bookmarks: 0,
                already: 0,
                places: 0,
                kept: 0,
                skipped: 0,
                cancelled: false
            )
        }
        let id = UUID()
        fileImport = FileImportJob(id: id, filename: url.lastPathComponent, message: "Reading…")
        let control = ImportFile.Control { [weak self] progress in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.fileImport?.id == id, self.fileImport?.cancelling == false else {
                    return
                }
                self.fileImport?.message = progress.message
                self.fileImport?.completed = progress.completed
                self.fileImport?.total = progress.total
            }
        }
        fileImportControl = control
        Browser.activeFileImports[id] = control
        defer {
            Browser.activeFileImports[id] = nil
            if fileImport?.id == id {
                fileImport = nil
                fileImportControl = nil
            }
        }
        var added = 0, already = 0, places = 0, kept = 0, skipped = 0, replaced = 0
        var safari = false
        var failed = false
        var mergedBookmarks = false
        do {
            let found: ImportFile.Found = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        continuation.resume(returning: try ImportFile.read(url, control: control))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            safari = found.fromSafari
            try control.checkCancellation()
            let name = found.fromSafari ? "Safari" : url.deletingPathExtension().lastPathComponent
            if !found.bookmarks.isEmpty, let confirm {
                guard bookmarks.isEmpty || confirm(
                    Bookmarks.count(found.bookmarks),
                    bookmarks.count,
                    found.droppedBookmarks
                ) else {
                    control.cancel()
                    throw CancellationError()
                }
                replaced = bookmarks.replace(with: found.bookmarks, from: name)
                mergedBookmarks = true
            } else if !found.bookmarks.isEmpty {
                fileImport?.message = "Merging bookmarks…"
                fileImport?.completed = 0
                fileImport?.total = nil
                let result = try await bookmarks.takeFile(found.bookmarks, from: name, control: control)
                mergedBookmarks = true
                added = result.added
                already = result.already
            }
            if !found.places.isEmpty {
                fileImport?.message = "Adding history…"
                // The profile's, as takePlaces: not a signed-out space's own.
                let history = Profiles.history(profileID)
                fileImport?.completed = 0
                fileImport?.total = found.places.count
                for batch in stride(from: 0, to: found.places.count, by: 200) {
                    guard !control.isCancelled else {
                        break
                    }
                    let end = min(batch + 200, found.places.count)
                    for place in found.places[batch..<end] {
                        history.take(place.url, title: place.title, count: place.count, last: place.last)
                        places += 1
                    }
                    fileImport?.completed = places
                    fileImport?.total = found.places.count
                    await Task.yield()
                }
                if places > 0 {
                    history.settle()
                }
            }
            if !found.passwords.isEmpty && !control.isCancelled {
                fileImport?.message = "Saving passwords…"
                fileImport?.completed = 0
                fileImport?.total = nil
                for text in found.passwords {
                    guard !control.isCancelled else {
                        break
                    }
                    let result = await withCheckedContinuation { continuation in
                        DispatchQueue.global(qos: .userInitiated).async {
                            continuation.resume(returning: Vault.take(csv: text, control: control))
                        }
                    }
                    kept += result.kept
                    skipped += result.skipped
                }
            }
        } catch {
            failed = !control.isCancelled
        }
        if kept > 0 || skipped > 0 {
            saved = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: Vault.all())
                }
            }
        }
        func count(_ n: Int, _ one: String, _ many: String) -> String {
            n == 1 ? "1 \(one)" : "\(n) \(many)"
        }
        var parts: [String] = []
        if mergedBookmarks, confirm != nil {
            parts.append("\(count(replaced, "bookmark", "bookmarks")) in place of the ones before")
        }
        if added > 0 || already > 0 {
            parts
                .append(
                    already == 0 ? count(added, "bookmark", "bookmarks") :
                        "\(count(added, "new bookmark", "new bookmarks")), \(already) already here"
                )
        }
        if places > 0 {
            parts.append(count(places, "place", "places"))
        }
        if kept > 0 || skipped > 0 {
            parts
                .append(
                    skipped == 0 ? count(kept, "password", "passwords") :
                        "\(count(kept, "password", "passwords")), \(skipped) skipped"
                )
        }
        var said = parts.joined(separator: " · ")
        if control.isCancelled {
            said = said
                .isEmpty ?
                (mergedBookmarks ? "Import cancelled after merging bookmarks" :
                    "Import cancelled; nothing was changed") : "Import cancelled after " + said
        } else if failed {
            said = said.isEmpty ? "That file couldn't be read" : "Import stopped after " + said
        } else if said
            .isEmpty {
            said = mergedBookmarks ? "Bookmark folders imported" : "Nothing to bring in from that file"
        }
        if safari, kept > 0 {
            said += " — the exported file holds your passwords in the clear: delete it now"
        }
        return FileTake(
            said: said,
            bookmarks: added + replaced,
            already: already,
            places: places,
            kept: kept,
            skipped: skipped,
            cancelled: control.isCancelled
        )
    }

    // MARK: - what is kept, and getting rid of it

    enum RecallMode {
        case history, clearing
    }

    // One state keeps closing History from leaving its clearing controls open.
    @Published var recallMode: RecallMode?
    /// History, in a tab.
    var recalling: Bool {
        get { pageTab(.history) != nil }
        set {
            if newValue {
                // With the spaces out and Settings › Spaces' switch on,
                // beside the tray instead (SpacesSpread.swift).
                if !takenBySpread(.history) {
                    show(InternalPage(.history))
                }
            } else {
                leaveSpread(.history)
                putAway(.history)
            }
        }
    }
    /// Downloads, in a tab.
    var hoarding: Bool {
        get { pageTab(.downloads) != nil }
        set {
            if newValue {
                if !takenBySpread(.downloads) {
                    show(InternalPage(.downloads))
                }
            } else {
                leaveSpread(.downloads)
                putAway(.downloads)
            }
        }
    }
    /// Downloads as a card floating by its button (see DownloadsFloat).
    @Published var downloadsHanging = false

    /// Downloads, wherever Settings › Downloads › Open Downloads says.
    /// `toggles`: the button, which closes the list or the panel it opened,
    /// as a second press on an extension's button does; ⇧⌘J and the menu
    /// only ever show, as they do the tab.
    func showDownloads(toggles: Bool = false) {
        // With the spaces out, beside the tray, whatever the setting says.
        if takenBySpread(.downloads) {
            return
        }
        switch prefs.downloadsOpening {
        case .tab:
            hoarding = true
        case .popover:
            downloadsHanging = toggles ? !downloadsHanging : true
        case .panel:
            toggleDownloadsPanel(closes: toggles)
        }
    }
    @Published var recallHunt = ""

    /// History › Clear Browsing Data…, from the menu, its shortcut, or
    /// ⇧⌘Delete with a page editor focused. The clearing controls are part
    /// of History, so the page comes out first; History opening afresh puts
    /// the mode back to its list (see show), so the mode is set after it is
    /// out, not before (#749).
    func clearBrowsingData() {
        // Open the clearing controls in the same browser that hosts History for a private window or site pop-up (see show(_:)).
        if privateWindow {
            Browsers.regularWindow(profile: profileID, foreground: true).clearBrowsingData()
            return
        }
        if websitePopup {
            tabDestination.clearBrowsingData()
            return
        }
        recalling = true
        recallMode = .clearing
    }

    /// Cookies, caches, local storage — everything a site left on this Mac,
    /// in every space. Clearing it signs you out of everything, which is
    /// the point.
    func clearSites(then done: @escaping () -> Void = {}) {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let cleared = DispatchGroup()
        // This profile's: another profile is another browser.
        for store in Spaces.stores(of: profileID) {
            SessionCookies.forget(store)
            cleared.enter()
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                SessionCookies.forgotten(store)
                cleared.leave()
            }
        }
        cleared.notify(queue: .main, execute: done)
        // And the tabs Backups kept copies of (see Backups).
        Backups.wipe()
        announce("Signed out of everything")
    }

    /// Only what was fetched to draw pages, not what identifies you: the
    /// HTTP caches, and the copies sites' service workers keep in Cache
    /// Storage. Without those a worker answering from its own copy kept
    /// serving a site's old version through every clear (idea 793). The
    /// workers themselves stay, with the push subscriptions and offline data
    /// they hold: one that finds its copy gone fetches the page again, and
    /// Cookies and sign-ins removes them as it removes everything.
    func clearCache(then done: @escaping () -> Void = {}) {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache,
        ]
        let cleared = DispatchGroup()
        for store in Spaces.stores(of: profileID) {
            cleared.enter()
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { cleared.leave() }
        }
        // And what Search fetched itself through its proxied session
        // (ProxyNetwork.session: extensions from the Web Store, update
        // checks), kept in ~/Library/Caches beside WebKit's (idea 1438).
        URLCache.shared.removeAllCachedResponses()
        cleared.notify(queue: .main, execute: done)
        announce("Cache cleared")
    }

    /// `space`: nil for everywhere you have been, or a space for the
    /// history it keeps alone, chosen in History's Clear… (see historyScopes).
    /// `span`: how far back to clear (#1835), with a start date for Custom….
    func clearHistory(
        in space: UUID? = nil,
        span: History.Span = .all,
        since custom: Date? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let cutoff = span.cutoff(now: now, calendar: calendar, custom: custom)
        if span == .custom {
            guard let cutoff, cutoff <= now else {
                return
            }
        }
        let all = Spaces.read(profile: profileID).map(\.id)
        let forgotten: [UUID]
        if let space {
            Spaces.history(for: space).forget(since: cutoff)
            // The spaces that write to that history: it alone, or the ones signed in together.
            forgotten = Spaces.ownsStore(space) ? [space] : all.filter { !Spaces.ownsStore($0) }
        } else {
            forgotten = all
            // Everywhere you have been: the signed-out spaces' own histories too.
            for history in Spaces.histories(of: profileID) {
                history.forget(since: cutoff)
            }
            // The tabs Search closed by itself are pages you have been to.
            archive.clear(since: cutoff)
            // And so are the tabs and windows you closed (#749): this
            // profile's windows, another profile being another browser.
            for browser in Browsers.all where browser.profileID == profileID {
                browser.forgetClosed(since: cutoff)
            }
            Browsers.forgetClosed(spaces: Set(all), since: cutoff)
            ClosedWindows.forgetClosed(spaces: Set(all), since: cutoff)
        }
        if let cutoff {
            // A partial clear: where files came from in the range, and the
            // copies Backups kept of the rows of tabs from that day on.
            Shared.forgetDownloadAddresses(of: profileID, since: cutoff)
            Backups.wipe(since: cutoff, calendar: calendar)
        } else {
            // Where links went is a list of where you have been, too.
            let choices = LinkChooser.cleared(prefs.linkChoices, spaces: Set(forgotten))
            if choices != prefs.linkChoices {
                prefs.linkChoices = choices
            }
            // The sites' icons are a list of where you have been, too, and so
            // are the searches learned from sites visited (SiteSearch.swift).
            // Every space shares them, so they go whichever history does.
            Favicons.shared.forgetAll()
            SiteSearch.forget()
            Shared.forgetDownloadAddresses(of: profileID)
            // The copies Backups keeps of every row of tabs are where you have
            // been too: all of them go, whichever history was cleared.
            Backups.wipe()
        }
        switch span {
        case .lastHour:
            announce("Cleared the last hour")
        case .today:
            announce("Cleared today's history")
        case .todayAndYesterday:
            announce("Cleared today and yesterday")
        case .lastDay:
            announce("Cleared the last 24 hours")
        case .lastWeek:
            announce("Cleared the last 7 days")
        case .lastMonth:
            announce("Cleared the last 30 days")
        case .all, .custom:
            announce("History cleared")
        }
    }

    /// The histories this window's spaces keep, for Clear…'s choice: the one
    /// the first space shares with the spaces signed in with it, named for
    /// them all, then each signed-out space's own. None while there is only
    /// the one history, so nothing is shown to choose from.
    var historyScopes: [(space: UUID, name: String)] {
        guard prefs.usesSpaces else {
            return []
        }
        let apart = spaces.filter { Spaces.ownsStore($0.id) }
        guard !apart.isEmpty else {
            return []
        }
        let shared = spaces.filter { !Spaces.ownsStore($0.id) }
        let first = shared.first.map { [(space: $0.id, name: shared.map(\.name).joined(separator: ", "))] } ?? []
        return first + apart.map { (space: $0.id, name: $0.name) }
    }

    /// The last few places, for the History menu.
    var recentlyVisited: [History.Trace] {
        history.recent()
    }

    /// Said when the History menu's last few places change. The menu alone
    /// watches it (RecentlyVisited, in App.swift): passed on as the window's
    /// own change, as it was, every page that finished loading drew the
    /// whole window again, the menu bar and every row of the column with it
    /// — on the main thread, while the new page's frames waited for it to
    /// let them in (idea 1327, `python3 Tests/nav_click.py --tabs 150 --cost 10`).
    let recentMenu = RecentMenu()

    // MARK: - the camera and the microphone

    /// A page asking to see or hear you, waiting for an answer. WebKit hands
    /// over a decision handler and holds the page until it is called — so this
    /// keeps the handler and the question together, and never drops either.
    struct CaptureAsk: Equatable, Identifiable {
        let host: String
        let wants: String
        /// Location is also given for this once, and kept only when you say
        /// always; in a private tab it is never kept.
        var once = false
        var keeps = true
        var screen = false
        /// The page also asks for the Mac's own sound with the screen.
        var sound = false
        /// For a frame asking for its cookies: the site of the page it is in.
        var under = ""
        /// When it came up. A page can time a click to land where Allow is
        /// about to be: the card takes none in its first half second.
        var shown = Date()
        var id: String {
            host + wants
        }
    }

    @Published private(set) var asking: CaptureAsk?
    private var decide: ((WKPermissionDecision) -> Void)?
    /// The tab whose card `decide` answers. Leaving it, or it going away,
    /// refuses the card, as the screen's does: Allow must never reach a page
    /// you are no longer looking at.
    private weak var decideTab: Tab?
    /// WebKit's screen-sharing answers: deny (0), screen (1), window (2).
    private var decideDisplay: ((Int) -> Void)?
    private weak var displayTab: Tab?
    private var displayHeld: HeldQuestion?
    private var displayRequest: UUID?
    /// A card on screen. A screen question held for a tab behind has no card
    /// yet, so it keeps out only another screen question, not the camera,
    /// location or notifications on the tab you are on.
    private var permissionBusy: Bool {
        decide != nil || asking?.screen == true
    }
    private(set) static var displayAnswered: Int?
    private var askedAbout = ""
    private var askedRevision: UInt?
    func allowCapture() {
        answerCapture(.grant)
    }
    func allowCaptureOnce() {
        answerCapture(.grant, keep: false)
    }
    func denyCapture() {
        answerCapture(.deny)
    }

    func shareScreen() {
        answerDisplay(1)
    }
    func shareWindow() {
        answerDisplay(2)
    }
    func denyShare() {
        answerDisplay(0)
    }

    private func answerDisplay(_ decision: Int) {
        guard decideDisplay != nil,
              let asking,
              asking.screen,
              Date().timeIntervalSince(asking.shown) > 0.5 else {
            return
        }
        finishDisplay(decision)
    }

    /// A page going away, or going elsewhere: its screen question is refused,
    /// and so is its camera, location or notifications card.
    func cancelDisplay(for webView: WKWebView? = nil) {
        if let webView, decideTab?.built === webView {
            settleCapture()
        }
        guard webView == nil || displayTab?.built === webView else {
            return
        }
        finishDisplay(0)
    }

    private func finishDisplay(_ decision: Int) {
        guard let reply = decideDisplay else {
            return
        }
        decideDisplay = nil
        displayRequest = nil
        if let tab = displayTab, let held = displayHeld {
            heldDialogs[tab.id]?.removeAll { $0 === held }
        }
        displayHeld = nil
        displayTab = nil
        if asking?.screen == true {
            asking = nil
        }
        // A test records the choice without ever opening the system picker.
        if Store.testing {
            Browser.displayAnswered = decision
        }
        reply(Store.testing ? 0 : decision)
    }

    /// A page or popup going away must settle its permission callback too,
    /// the screen's included.
    func cancelCapture() {
        cancelDisplay()
        settleCapture()
    }

    /// A camera or microphone question up for this page alone, answered no:
    /// a peek gone out of sight, whose question would pass for another tab's.
    func settleCapture(for tab: Tab) {
        if decideTab?.id == tab.id {
            settleCapture()
        }
    }

    private func settleCapture() {
        let pending = decide
        decide = nil
        decideTab = nil
        askedAbout = ""
        askedRevision = nil
        asking = nil
        pending?(.deny)
    }

    /// A setting changed while another window was showing this question.
    static func cancelSiteQuestions(keys: Set<String>, including source: Browser) {
        let browsers = Browsers.all + (Browsers.all.contains { $0 === source } ? [] : [source])
        for browser in browsers where !browser.askedAbout.isEmpty && keys.contains("capture." + browser.askedAbout) {
            browser.cancelCapture()
        }
    }

    /// Change a site's saved answer and end matching tabs' active capture.
    func setSitePermission(_ value: Bool?, kind: CaptureChoices.Kind, origin: String) {
        let keys = CaptureChoices.set(value, for: kind, origin: origin)
        Browser.cancelSiteQuestions(keys: keys, including: self)
        if kind == .notifications, value == true {
            SiteNotifications.shared.authorize()
        }
        SiteNotifications.shared.objectWillChange.send()
        guard value == false, kind.media else {
            return
        }

        let browsers = Browsers.all + (Browsers.all.contains { $0 === self } ? [] : [self])
        let tabs = browsers.flatMap { $0.tabs + $0.parkedTabs + $0.allPeekPages }
            + LittleWindow.all.map(\.tab)
        var visited: Set<ObjectIdentifier> = []
        for tab in tabs where !tab.shy {
            guard let web = tab.built,
                  web.configuration.websiteDataStore.isPersistent,
                  visited.insert(ObjectIdentifier(web)).inserted,
                  let url = web.url,
                  let scheme = url.scheme,
                  let host = url.host(),
                  Browser.origin(scheme, host, url.port ?? 0) == origin else {
                continue
            }
            if kind == .camera || kind == .cameraAndMicrophone {
                web.setCameraCaptureState(.none) {}
            }
            if kind == .microphone || kind == .cameraAndMicrophone {
                web.setMicrophoneCaptureState(.none) {}
            }
        }
    }

    private func answerCapture(_ decision: WKPermissionDecision, keep: Bool = true) {
        guard let decide, let asking, Date().timeIntervalSince(asking.shown) > 0.5 else {
            return
        }
        if let revision = askedRevision, revision != CaptureChoices.revision(for: "capture." + askedAbout) {
            return cancelCapture()
        }
        var invalidated: Set<String> = []
        // Remembered per site, so a call you take every week asks once.
        if keep, !askedAbout.isEmpty {
            if let split = askedAbout.lastIndex(of: "|"),
               let kind = [CaptureChoices.Kind.camera, .microphone, .cameraAndMicrophone, .location, .notifications]
                   .first(where: { $0.suffix == String(askedAbout[askedAbout.index(after: split)...]) }) {
                let origin = String(askedAbout[..<split])
                if kind == .cameraAndMicrophone, decision == .deny {
                    // A combined request can include a device already allowed.
                    // Refuse only the devices for which this prompt asked.
                    for device: CaptureChoices.Kind in [.camera, .microphone]
                        where CaptureChoices.mediaDecision(device, origin: origin) == nil {
                        invalidated.formUnion(CaptureChoices.set(false, for: device, origin: origin))
                    }
                } else {
                    invalidated.formUnion(CaptureChoices.set(decision == .grant, for: kind, origin: origin))
                }
            } else {
                Store.settings.set(decision == .grant, forKey: "capture." + askedAbout)
            }
        }
        self.decide = nil
        decideTab = nil
        askedAbout = ""
        askedRevision = nil
        self.asking = nil
        Browser.cancelSiteQuestions(keys: invalidated, including: self)
        if !invalidated.isEmpty {
            SiteNotifications.shared.objectWillChange.send()
        }
        decide(decision)
    }

    /// Everything a site has been allowed or refused, for the day you want to
    /// change your mind.
    func forgetCaptureChoices() {
        for key in Store.settings.dictionaryRepresentation().keys
            where key.hasPrefix("capture.") || key.hasPrefix(Grounded.prefix) {
            Store.settings.removeObject(forKey: key)
        }
        SiteNotifications.shared.objectWillChange.send()
        announce("Camera, microphone, location and notification choices forgotten")
    }

    /// What was last answered to a page asking where you are, in a test run
    /// — which never goes on to ask the Mac: that would put macOS's own
    /// question on the screen of whoever is working beside it.
    private(set) static var locationAnswered: String?

    // MARK: - pinning

    /// The pinned tab whose letter is being typed over, in place. There is no
    /// dialog: pinning happens at once, with a letter guessed from the address,
    /// and that letter arrives selected so the next keystroke replaces it.
    @Published var editingPin: Tab.ID?
    /// The pin folder whose name is being typed (see PinFolders.swift).
    @Published var editingPinFolder: UUID?

    var pinnedCount: Int {
        tabs.filter { $0.pin != nil }.count
    }

    /// The pins drawn as squares: those not kept as rows, and every pin
    /// while the rows are off. They come first among the pins, so a
    /// square's place in the grid is its place in the row.
    /// A split pinned whole is one square, at its first page, showing each
    /// of its pages' icons (see PinSquare).
    /// None in a window that leaves its pins out (see Pinless.swift).
    var squarePins: [Tab] {
        guard !hidesPins else {
            return []
        }
        return tabs.filter { $0.pin != nil && !pinnedAsRow($0) && standsInRow($0) }
    }
    /// The pins kept as rows, under the squares (see Tab.listed). None
    /// while the rows are off: they are drawn as squares then.
    var listedPins: [Tab] {
        hidesPins ? [] : tabs.filter(pinnedAsRow)
    }

    /// A pin drawn as a row under the squares: one kept as a row while the
    /// rows are on.
    func pinnedAsRow(_ tab: Tab) -> Bool {
        Browser.pinnedAsRow(tab, rows: prefs.showsPinRows, sidebar: prefs.sidebar, splits: splits, in: tabs)
    }

    /// The same for any row, another space's included.
    static func pinnedAsRow(_ tab: Tab, rows: Bool, sidebar: Bool, splits: [TabSplit], in row: [Tab]) -> Bool {
        tab.pin != nil && tab.listed && rows
    }

    /// `listed`: as a row under the squares rather than as a square.
    /// A page in Split View brings the rest of its split along, pinned
    /// together, when every page of it can be a pin: one square showing
    /// each page's icon, or one row; otherwise it leaves the split and is
    /// pinned alone.
    func pin(_ tab: Tab, listed: Bool = false) {
        // Pinned where pins are left out, it goes from the row: said so,
        // rather than gone without a word (see Pinless.swift).
        let hadPin = tab.pin != nil
        defer {
            if hidesPins,
               !hadPin,
               tab
                   .pin != nil {
                announce("Pinned. This window leaves its pins out: Window › Show Pins in This Window")
            }
        }
        if tab.pin == nil, let members = pinnableSplit(tab) {
            for member in members {
                pin(member, listed: listed, keepingSplit: true)
            }
            return
        }
        pin(tab, listed: listed, keepingSplit: false)
    }

    /// `keepingSplit`: still in its Split View, for a split pinned whole.
    private func pin(_ tab: Tab, listed: Bool, keepingSplit: Bool) {
        // Drawn again even when the tab stays where it is (see unpin).
        objectWillChange.send()
        // Pins are the space's, kept on disk and shown in every window: a
        // private tab can't be one, or its page would outlive it there.
        // An already-pinned tab stays as it is: pinned with its pair, it
        // stays in the pair.
        // One of Search's own pages (Settings…) only with the split it is
        // in, pinned whole: its address, search://settings, brings it back.
        guard !tab.shy, tab.page == nil || keepingSplit, tab.pin == nil else {
            return
        }
        if !keepingSplit {
            leaveSplit(tab)
        }
        let previousGroup = tab.groupID
        tab.groupID = nil
        removeEmptyGroup(previousGroup)
        tab.pin = tab.monogram
        // Yours now: no longer only an extension's (Tab.extensionPinned).
        tab.extensionPinned = false
        // A pin's back from its first page goes nowhere.
        armSwipeClose(tab)
        tab.home = tab.pending ?? tab.address ?? tab.page?.url
        // Pinned tabs live at the head of the row, in the order they were
        // pinned, so their letters never move under your hand: a square after
        // the squares, a row after the rows.
        tab.listed = listed
        settlePin(tab)
        // No dialog and no waiting cursor: the letter is taken from the
        // address and applied. Changing it is a separate act, for the day it
        // matters — which is why it is not folded into this one.
        writeSession(now: true)
    }

    /// Pinned by an extension (see Tab.extensionPinned): never a pin of
    /// yours, which is kept in pins.json and synced, but an ordinary tab
    /// moved to the top of the row, under the pins, that extensions read
    /// as pinned. One in a group or a Split View stays where it is.
    func pinForExtension(_ tab: Tab) {
        guard tab.pin == nil, !tab.extensionPinned, tabs.contains(where: { $0 === tab }) else {
            return
        }
        tab.extensionPinned = true
        guard tab.groupID == nil,
              split(for: tab) == nil,
              let from = tabs.firstIndex(where: { $0 === tab }) else {
            return
        }
        var row = tabs
        row.remove(at: from)
        row.insert(tab, at: row.filter { $0.pin != nil }.count)
        tabs = row
        writeSession()
    }

    /// The pages of the tab's Split View, when every one of them could be a
    /// pin: web pages or Search's own (Settings beside a page is pinned with
    /// it), none private, none pinned yet.
    func pinnableSplit(_ tab: Tab) -> [Tab]? {
        guard let pair = split(for: tab) else {
            return nil
        }
        let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
        guard members.count == pair.tabs.count,
              members.allSatisfy({ $0.pin == nil && ($0.isWeb || $0.page != nil) && !$0.shy && !$0.bench })
        else {
            return nil
        }
        return members
    }

    /// The Split View a pin is in with other pins alone (see pin),
    /// whether Split View is on or not: off, the pair waits, as other
    /// pairs do.
    func pinnedPair(of tab: Tab) -> TabSplit? {
        guard tab.pin != nil, let pair = splits.first(where: { $0.contains(tab.id) }) else {
            return nil
        }
        let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
        return members.count == pair.tabs.count && members.allSatisfy({ $0.pin != nil }) ? pair : nil
    }

    /// A square made a row, or a row a square: it keeps its letter, its
    /// page and its home, and moves to the nearer end of its new kind (the
    /// top of the rows, or the end of the squares), so it travels no
    /// further than the line between them.
    func setListed(_ tab: Tab, _ listed: Bool) {
        // A split pinned whole changes kind whole, its pages in their order:
        // a row each, or one square.
        if let pair = pinnedPair(of: tab), !pairChangingKind {
            guard tab.listed != listed else {
                return
            }
            pairChangingKind = true
            defer { pairChangingKind = false }
            let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
            for member in listed ? members.reversed() : members {
                setListed(member, listed)
            }
            return
        }
        guard tab.pin != nil, tab.listed != listed else {
            return
        }
        objectWillChange.send()
        if editingPin == tab.id {
            editingPin = nil
        }
        tab.listed = listed
        // A square is in no folder (see PinFolders.swift).
        if !listed {
            tab.pinFolder = nil
        }
        settlePin(tab, first: listed)
        writeSession(now: true)
    }

    private var pairChangingKind = false

    /// A pin put in its place: the squares, then the rows, then everything
    /// else. `first`: at the head of its kind rather than the end.
    private func settlePin(_ tab: Tab, first: Bool = false) {
        guard let here = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        var row = tabs
        row.remove(at: here)
        let squares = row.filter { $0.pin != nil && !$0.listed }.count
        let pins = row.filter { $0.pin != nil }.count
        row.insert(tab, at: tab.listed ? (first ? squares : pins) : squares)
        if !row.elementsEqual(tabs, by: { $0.id == $1.id }) {
            tabs = row
        }
    }

    /// The same tabs in another order, for the pin folders
    /// (BrowserPinFolders.swift); anything else is turned away.
    func rearrangeTabs(_ row: [Tab]) {
        guard row.count == tabs.count,
              Set(row.map(\.id)) == Set(tabs.map(\.id)),
              !row.elementsEqual(tabs, by: { $0.id == $1.id }) else {
            return
        }
        tabs = row
    }

    /// The squares ahead of the rows, each kind in its own order. Pins
    /// only; everything else is left as it is.
    static func tiered(_ pins: [Tab]) -> [Tab] {
        pins.filter { !$0.listed } + pins.filter(\.listed)
    }

    /// A pin's page, from the session: the one it was pinned at, or — for a
    /// pin from before pins kept theirs — where it was when it came back.
    static func home(of entry: Session.Entry, at url: URL) -> URL? {
        guard entry.pin != nil else {
            return nil
        }
        return entry.home.flatMap(URL.init(string:)) ?? url
    }

    /// A double-click on the pin you are on: back to the page it was pinned
    /// at, as a pin in Arc goes home (#141). Already there, the double-click
    /// changes its letter, as it always did.
    func goHome(_ tab: Tab) {
        guard tab.pin != nil else {
            return
        }
        guard let home = tab.home, !Browser.samePage(home, tab.address) else {
            return editLetter(tab)
        }
        tab.go(to: home)
        rememberSession()
    }

    /// ⌘-click on a pin: if it has wandered from its home address, moves that
    /// tab into the loose tabs and opens a fresh tab for the pin at its home,
    /// or opens a new tab with the pin's address if it is already at home.
    func commandClickPin(_ tab: Tab) {
        guard tab.pin != nil else {
            return
        }
        clearTabSelection()
        if editingPin == tab.id {
            editingPin = nil
        }

        let home = tab.home ?? tab.address
        let wandered = tab.home != nil && tab.address != nil && !Browser.samePage(tab.home!, tab.address)

        if wandered, let home {
            let wasActive = activeID == tab.id
            guard let newPin = handOverPin(tab, home: home) else {
                return
            }
            newPin.go(to: home)

            if wasActive {
                leaving()
                activeID = newPin.id
                editing = false
                typed = ""
            }
            writeSession(now: true)
            rememberSession()
        } else if let url = home {
            open(url, foreground: false, from: tab)
        }
    }

    /// A fresh tab for the pin, in its place, with everything that makes it
    /// that pin (its id, letter, home, folder, name and every-space mark),
    /// and `tab` let go of as a loose tab at `slot` — the first after the
    /// pins unless given — still holding its page, which nothing loads
    /// again. ⌘-click on a pin that has wandered, and a pin's page going
    /// into Split View (see splittable). The fresh tab goes nowhere yet:
    /// the caller sends it home or lets it sleep there.
    private func handOverPin(_ tab: Tab, home: URL, at slot: Int? = nil) -> Tab? {
        guard tab.pin != nil, let pinIndex = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return nil
        }
        objectWillChange.send()
        if editingPin == tab.id {
            editingPin = nil
        }
        let newPin = Tab(configuration: Web.configuration(space: spaceID))
        prepare(newPin)
        newPin.pin = tab.pin
        newPin.home = home
        newPin.pinID = tab.pinID
        newPin.listed = tab.listed
        newPin.everywhere = tab.everywhere
        newPin.pinFolder = tab.pinFolder
        newPin.name = tab.name
        newPin.pinTitle = tab.pinTitle

        tab.pin = nil
        tab.listed = false
        tab.pinFolder = nil
        tab.home = nil
        tab.pinID = nil
        tab.everywhere = false
        tab.name = nil
        tab.pinTitle = nil

        var row = tabs
        row[pinIndex] = newPin
        let loose = slot ?? row.filter { $0.pin != nil }.count
        row.insert(tab, at: min(loose, row.count))
        tabs = row
        return newPin
    }

    /// Pin menu › Replace Pinned Page with Current URL: where the pin has
    /// wandered becomes the page it goes home to, as Arc's pins can. The
    /// other windows follow through pins.json (see writeSession).
    func rehome(_ tab: Tab) {
        guard tab.pin != nil,
              let here = tab.address,
              tab.isWeb,
              !(tab.home.map { Browser.samePage($0, here) } ?? false) else {
            return
        }
        objectWillChange.send()
        tab.home = here
        // Its own title now the new page's, as when it was pinned.
        if !tab.title.isEmpty {
            tab.pinTitle = tab.title
        }
        writeSession(now: true)
    }

    /// The same page, give or take a trailing slash.
    static func samePage(_ one: URL, _ other: URL?) -> Bool {
        guard let other else {
            return false
        }
        func bare(_ url: URL) -> String {
            var text = url.absoluteString
            while text.hasSuffix("/") {
                text.removeLast()
            }
            return text
        }
        return bare(one) == bare(other)
    }

    /// Change Letter, or a double-click on the square itself.
    func editLetter(_ tab: Tab) {
        guard tab.pin != nil else {
            return
        }
        editingPin = tab.id
    }

    /// Typed into the square. Empty leaves the letter as it was — a pinned tab
    /// with nothing on it would be a blank square you could never identify.
    func letter(_ typed: String, for tab: Tab) {
        guard let first = typed.trimmingCharacters(in: .whitespacesAndNewlines).first else {
            return
        }
        tab.pin = String(first).uppercased()
    }

    func endPinEdit() {
        guard editingPin != nil else {
            return
        }
        editingPin = nil
        writeSession(now: true)
    }

    /// A pin away for good in one go: unpinned and closed, as the tab menu's
    /// Delete (#834) and, with Settings › Spaces & Pins › A pinned row's
    /// cross deletes the pin, the row's cross (idea 1453). ⇧⌘T brings it
    /// back as a tab. A pinned pair goes together.
    func deletePin(_ tab: Tab) {
        let members = pinnedPair(of: tab)
            .map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } }
            ?? [tab]
        unpin(tab)
        for member in members where tabs.contains(where: { $0.id == member.id }) {
            close(member)
        }
    }

    /// `keepingSplit`: still in its Split View, for a pinned split carried
    /// out among the tabs whole (see unpinDropped), and for this function
    /// on its way through a pair's other members.
    func unpin(_ tab: Tab, keepingSplit: Bool = false) {
        // The row is drawn again whether or not the tab moves. Unpinning the
        // only tab, or the last pin, leaves it where it is; `tabs` didn't
        // change, only the tab did, and the column went on drawing it as a
        // pinned square — with no letter left, an empty tile — and never as
        // a row (from X).
        objectWillChange.send()
        // Pinned with a pair: both pages come out of the pins, still a
        // Split View among the tabs (the pair acts as a group).
        if !keepingSplit, let pair = pinnedPair(of: tab) {
            let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
            for member in members {
                clearPin(member)
            }
            // The pair stays side by side where the pins were; move it as
            // one to the head of the loose tabs, in its order.
            let idSet = Set(members.map(\.id))
            var row = tabs.filter { !idSet.contains($0.id) }
            let at = row.firstIndex { $0.pin == nil } ?? row.count
            row.insert(contentsOf: members, at: at)
            if !row.elementsEqual(tabs, by: { $0.id == $1.id }) {
                tabs = row
            }
            rememberSession()
            writeSession(now: true)
            return
        }
        clearPin(tab)
        defer { writeSession(now: true) }
        // Back out of the pinned block, to the head of the loose tabs.
        if let here = tabs.firstIndex(where: { $0.id == tab.id }) {
            let home = pinnedCount
            if here != home {
                tabs.move(fromOffsets: IndexSet(integer: here), toOffset: home > here ? home + 1 : home)
            }
        }
        rememberSession()
    }

    /// A tab's pin bits dropped; it stays where it is in the row, so a pair
    /// taken out together keeps its order (see unpin).
    private func clearPin(_ tab: Tab) {
        if editingPin == tab.id {
            editingPin = nil
        }
        if tab.everywhere, let id = tab.pinID {
            // One every space shows: out of them all, as unpinning in one
            // window is out of every window.
            tab.everywhere = false
            Pins.setShared(Pins.shared(profileID).filter { $0.id != id }, from: self)
            for space in Array(parked.keys) {
                pinsChanged(in: space)
            }
        }
        tab.pin = nil
        tab.listed = false
        tab.pinFolder = nil
        tab.home = nil
        tab.pinID = nil
        tab.pinTitle = nil
    }

    // MARK: - carried onto the pins, and off them

    /// Whether a tab carried onto the pins may become one there. Not a
    /// private tab (see pin). A page in Split View only when the whole
    /// split can go, pinned together: one half pinned would undo the pair
    /// under the hand.
    func pinsByDrag(_ tab: Tab) -> Bool {
        // Nowhere to let it go where its pins are left out.
        !hidesPins && tab.pin == nil && !tab.shy && (split(for: tab) == nil || pinnableSplit(tab) != nil)
            && tabs.contains { $0.id == tab.id }
    }

    /// The place a tab let go at `proposed` among the squares (or, with
    /// `listed`, the pinned rows) would really take: past the pins every
    /// space shows, which keep the head of the block (see keepBlocks) — and
    /// a shared pin among them — and never past the end.
    func pinSlot(_ tab: Tab, listed: Bool, proposed: Int) -> Int {
        let tier = tabs.filter { $0.pin != nil && $0.listed == listed && $0.id != tab.id }
        let shared = prefs.showsSharedPins ? tier.prefix(while: \.everywhere).count : 0
        let low = tab.everywhere ? 0 : shared
        let high = tab.everywhere ? shared : tier.count
        return min(max(proposed, low), high)
    }

    /// A tab carried onto the pins and let go there (Arc's drag): pinned as
    /// Pin Tab pins it — its page, its web view and its place in history
    /// kept — then put at `slot` among the squares, or with `listed` among
    /// the pinned rows. A pin of the other kind carried there changes kind,
    /// as Show as Row does. The pin is this space's own, as Pin Tab makes
    /// it; with pins in every space on, it lands after the shared ones.
    @discardableResult
    func pinDropped(_ tab: Tab, listed: Bool, at slot: Int) -> Bool {
        // Snapshot the carried selection before pinning changes tab.pin and
        // would leave the rest of the picked tabs out (#1395, idea 930).
        let batch = carried(with: tab)
        var pinned: [Tab] = []
        for item in batch {
            if item.pin == nil {
                guard pinsByDrag(item) else {
                    continue
                }
                pin(item, listed: listed)
                guard item.pin != nil else {
                    continue
                }
            } else if item.listed != listed {
                setListed(item, listed)
            }
            pinned.append(item)
        }
        guard !pinned.isEmpty else {
            return false
        }
        let lead = pinned.contains(where: { $0.id == tab.id }) ? tab : pinned[0]
        let at = pinSlot(lead, listed: listed, proposed: slot)
        // A split pinned whole lands as one, and a picked selection keeps its order.
        var movingIDs = Set<Tab.ID>()
        for item in pinned {
            if let pair = pinnedPair(of: item) {
                movingIDs.formUnion(pair.tabs)
            } else {
                movingIDs.insert(item.id)
            }
        }
        let moving = tabs.filter { movingIDs.contains($0.id) }
        let carried = Set(moving.map(\.id))
        let pins = tabs.filter { $0.pin != nil }
        var tier = pins.filter { $0.listed == listed && !carried.contains($0.id) }
        tier.insert(contentsOf: moving, at: min(at, tier.count))
        let squares = listed ? pins.filter { !$0.listed } : tier
        let rows = listed ? tier : pins.filter(\.listed)
        let row = squares + rows + tabs.filter { $0.pin == nil }
        if !row.elementsEqual(tabs, by: { $0.id == $1.id }) {
            tabs = row
        }
        writeSession(now: true)
        return true
    }

    /// A pin carried out among the tabs and let go there: unpinned as Unpin
    /// unpins it — a pin every space shows leaves them all, as it does from
    /// the menu — and put at `slot` among the tabs in no group, or into
    /// `group`. The page stays as it is.
    @discardableResult
    func unpinDropped(_ tab: Tab, at slot: Int, group: UUID? = nil) -> Bool {
        guard tab.pin != nil, tabs.contains(where: { $0.id == tab.id }) else {
            return false
        }
        // A split pinned whole comes out whole, still a split: the last page
        // first, as each goes to the head of the tabs.
        let together = pinnedPair(of: tab).map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } }
        if let together {
            for member in together.reversed() {
                unpin(member, keepingSplit: true)
            }
        } else {
            unpin(tab)
        }
        let lead = together?.first ?? tab
        if let group, prefs.usesTabGroups, tabGroups.contains(where: { $0.id == group }) {
            move(lead, toGroup: group)
        } else if prefs.usesTabGroups {
            let peers = tabs(in: nil).filter(standsInRow)
            move(lead, within: nil, to: min(max(0, slot), peers.count - 1))
        } else {
            moveDisplayedTab(lead, to: min(pinnedCount + max(0, slot), displayedTabs.count - 1))
        }
        writeSession(now: true)
        return true
    }

    // MARK: - the address, in the tab itself

    /// Clicking the tab you are already on turns it into the address, short
    /// form, ready to be changed.
    @Published private(set) var editingTab: Tab.ID?
    @Published var tabDraft = ""
    /// Set while that field is being used to name the tab rather than to go
    /// somewhere: the same field, the same keys, a different thing at the end.
    @Published private(set) var renamingTab = false
    /// What the field in the tab offers as you type, as ⌘L's does (#534),
    /// and the row the arrow keys are on.
    @Published private(set) var tabOffers: [Suggestion] = []
    @Published private(set) var tabPicked: Int?
    /// The address the edit began with: nothing is offered for that.
    private var tabOriginal = ""
    /// Whether this edit brings the site card under the field: not for a
    /// click with Settings › "Clicking the tab you're on edits its address
    /// only" on; always for Site Information… (SiteCardPanel.follow).
    private(set) var tabEditCard = true

    /// A click on the tab you're on does nothing: Settings' switch is on and
    /// the address bar it needs is in sight. Not in the column of icons,
    /// which has no address bar (Side.swift draws it with the titles).
    var clickKeepsTabName: Bool {
        prefs.tabClickKeepsName && prefs.addressLine && !prefs.iconColumn
    }

    /// A double-click on a tab renames it (Settings › Tabs › Double click to
    /// rename).
    var clickRenamesTab: Bool {
        prefs.tabClickRenames && !prefs.iconColumn
    }

    /// A click on the tab you're on, waiting out the double-click time while
    /// Double click to rename could still make it a rename.
    private var pendingTabClick: DispatchWorkItem?

    /// A click on the tab you're on, from its row, its tab across the top or
    /// its half of a split; `clicks`, AppKit's count for it (TabClick.clicks).
    /// Its address, as beginTabEdit opens it. With Double click to rename
    /// on, the click waits out the double-click time first, and a second
    /// click renames the tab instead, the first having opened nothing.
    func clickedTabOnScreen(_ tab: Tab, clicks: Int) {
        pendingTabClick?.cancel()
        pendingTabClick = nil
        guard clickRenamesTab, renamesInPlace(tab) else {
            return beginTabEdit(tab)
        }
        if clicks >= 2 {
            return beginTabRename(tab)
        }
        let click = DispatchWorkItem { [weak self, weak tab] in
            guard let self, let tab else {
                return
            }
            self.pendingTabClick = nil
            // Gone to another tab meanwhile, or into ⌘L's field: the click
            // is spent.
            guard self.active?.id == tab.id, self.editingTab == nil, !self.editing else {
                return
            }
            self.beginTabEdit(tab)
        }
        pendingTabClick = click
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: click)
    }

    /// `card`: nil for a click on the tab, which follows the setting.
    func beginTabEdit(_ tab: Tab, card: Bool? = nil) {
        // The tab you're on clicked while its video is full screen in a
        // Space of its own: all this window has of it is WebKit's
        // placeholder, so the video comes front (FullScreenReturn.swift).
        if card == nil, FullScreenReturn.front(tab) {
            return
        }
        // A click, with the address already in sight in its bar: the tab
        // keeps its name (Settings › Tabs › Clicking the tab you're on keeps
        // its name). Site Information… and ⌘L still open it.
        if card == nil, clickKeepsTabName {
            return
        }
        // The column of icons has no row to type in: the field over the
        // page, with the address in it, as ⌘L brings it.
        guard let url = tab.shownURL, !prefs.iconColumn else {
            edit()
            return
        }
        renamingTab = false
        tabDraft = Address.editable(url)
        tabOriginal = tabDraft
        tabOffers = []
        tabPicked = nil
        tabEditCard = card ?? !prefs.tabClickAddressOnly
        editingTab = tab.id
    }

    /// Typed into the field in the tab: its list, and the rest of the
    /// address the field completes to, if any.
    func tabTyped(_ text: String) -> String? {
        tabPicked = nil
        let words = text.trimmingCharacters(in: .whitespaces)
        guard editingTab != nil, !renamingTab, !words.isEmpty, text != tabOriginal else {
            tabOffers = []
            return nil
        }
        let (offers, ending) = placeOffers(for: text)
        tabOffers = offers
        return ending
    }

    /// ↓ and ↑ in the tab's field, off either end and back to what was typed.
    func walkTab(_ step: Int) {
        guard !tabOffers.isEmpty else {
            return
        }
        switch tabPicked {
        case nil:
            tabPicked = step > 0 ? 0 : tabOffers.count - 1
        case let here?:
            let next = here + step
            tabPicked = (next < 0 || next >= tabOffers.count) ? nil : next
        }
    }

    /// A row of the tab's list, clicked or walked to and Return pressed.
    func takeTabOffer(_ offer: Suggestion) {
        guard let id = editingTab, let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        cancelTabEdit()
        if case .command(let command) = offer.kind {
            command.run(on: self)
        } else if let open = offer.tab, let other = tabs.first(where: { $0.id == open }) {
            select(other, taking: true)
        } else {
            tab.go(to: offer.url)
        }
    }

    /// Rename. The name the tab is wearing arrives selected, so typing
    /// replaces it; emptying the field gives the page its own title back.
    func beginTabRename(_ tab: Tab) {
        // A pinned square or the column of icons has no title to type
        // over: the field never came, and the edit stayed open, unseen,
        // until Escape (#1354). The name is asked for in a small sheet, as
        // a bookmark's is.
        guard renamesInPlace(tab) else {
            cancelTabEdit()
            let shown = tab.label
            Ask.name(
                "Rename Tab",
                detail: "Without a name, the tab shows its page's title.",
                placeholder: tab.title,
                initial: shown,
                confirm: "Rename",
                empty: true
            ) { [
                weak self,
                weak tab
            ] typed in
                guard let self, let tab else {
                    return
                }
                // Rename pressed on the title as it came: still no name (see commitTabEdit).
                if tab.name == nil, typed == shown.trimmingCharacters(in: .whitespacesAndNewlines) {
                    return
                }
                tab.name = typed.isEmpty ? nil : typed
                self.writeSession(now: true)
            }
            return
        }
        renamingTab = true
        tabDraft = tab.label
        tabOriginal = tab.label
        editingTab = tab.id
    }

    /// Whether the tab is drawn with its title, where Rename can be typed:
    /// a row of the column, or a tab across the top. Not a pinned square,
    /// nor any tab in the column of icons.
    func renamesInPlace(_ tab: Tab) -> Bool {
        guard prefs.sidebar else {
            return true
        }
        if prefs.iconColumn {
            return false
        }
        return tab.pin == nil || pinnedAsRow(tab)
    }

    /// `aside`: ⌘Return, as in ⌘L's field: the place opens in a new tab and
    /// the tab being edited keeps its page, behind unless `front` (⇧⌘Return)
    /// (#2142).
    func commitTabEdit(address: URL? = nil, aside: Bool = false, front: Bool = false) {
        guard let id = editingTab, let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        if renamingTab {
            guard address == nil else {
                return
            }
            let typed = tabDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            // A tab with no name of its own, its page's title left as it
            // was: still no name, so it goes on following its page (#1354 —
            // an edit ended before anything was typed kept the title it was
            // showing as the tab's name for good).
            if tab.name == nil, typed == tabOriginal.trimmingCharacters(in: .whitespacesAndNewlines) {
                cancelTabEdit()
                return
            }
            tab.name = typed.isEmpty ? nil : typed
            cancelTabEdit()
            writeSession(now: true)
            return
        }
        if address == nil, let picked = tabPicked, tabOffers.indices.contains(picked) {
            let offer = tabOffers[picked]
            if aside, offer.tab == nil, !offer.kind.isCommand {
                cancelTabEdit()
                open(offer.url, foreground: front, from: tab, mayWait: true)
                return
            }
            takeTabOffer(offer)
            return
        }
        guard let url = address ?? destination(for: tabDraft) else {
            // Stay put and say so, rather than quietly throwing the edit away.
            refusals += 1
            return
        }
        editingTab = nil
        tabOffers = []
        tabPicked = nil
        if aside {
            tabDraft = ""
            open(url, foreground: front, from: tab, mayWait: true)
            return
        }
        tab.go(to: url)
    }

    func cancelTabEdit() {
        editingTab = nil
        renamingTab = false
        tabDraft = ""
        tabOffers = []
        tabPicked = nil
    }

    /// A click somewhere else — the page, the column below, the rest of the
    /// strip — while a tab's address or name is being edited in the tab: what
    /// was typed is kept, as Return keeps it. An address left as it was loads
    /// nothing again, and a field left empty is let go.
    /// The same, from the field made for `tab`'s edit: nothing once
    /// another tab's edit has begun.
    func finishTabEdit(of tab: Tab.ID?) {
        guard editingTab == tab else {
            return
        }
        finishTabEdit()
    }

    func finishTabEdit() {
        guard let id = editingTab, let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        if renamingTab {
            commitTabEdit()
            return
        }
        let draft = tabDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.isEmpty || tab.address.map({ Address.editable($0) == draft }) == true
            || destination(for: draft) == nil {
            cancelTabEdit()
            return
        }
        commitTabEdit()
    }

    // MARK: - saying so

    /// A line that rises from the bottom, says one thing, and leaves.
    @Published private(set) var announcement: String?
    /// The file a "Saved …" line is about: clicked, the line shows it in
    /// the Finder, and it stays long enough to be clicked.
    @Published private(set) var announcedFile: URL?
    /// The tab a line is about, which a click on the line goes to: a link
    /// just opened behind the folded column (#1897).
    @Published private(set) var announcedTab: Tab.ID?
    /// The last link opened behind its page (see noteLink), for that line.
    private var openedBehindLast: Tab.ID?
    /// Downloads while they happen (see Fetching.swift).
    let fetches = Shared.fetches
    /// This profile's downloads button: its circle shows only its downloads.
    var gauge: FetchGauge {
        fetches.gauge(of: profileID)
    }
    /// Where and when the pointer last went down in this window, in the
    /// top-left points SwiftUI's frames are in (ContentView.watchKeys): where
    /// a download's flight sets off from (DownloadFlight.swift).
    var lastPress: (at: CGPoint, time: CFTimeInterval)?
    /// A new download's file on its way to the downloads button.
    @Published var flight: DownloadTrip?
    /// The tab at the window's edge a flight lands in, the column folded away.
    @Published var downloadsEdge = false
    /// The downloads button's pulse: as a download begins, or, after a
    /// flight, as it lands.
    @Published var doorBeat = 0
    /// The downloads button this window shows, for a flight to aim at.
    let doorSpot = DoorSpot()

    /// The page the copy keys are about: a peek, while it is over the page
    /// (#2062), else the tab in front.
    var tabInFront: Tab? {
        (peekInFront ? peekTab : nil) ?? active
    }

    var copyAddressUsesSelection: Bool {
        prefs.copiesSelectedTabAddresses && selectedTabLinkCount > 1
    }

    /// ⌘⇧C copies the address in front, or the selected tabs' addresses
    /// when enabled. From a tab's right-click menu, copy that tab's address
    /// without bringing it forward (#2061).
    func copyAddress(of tab: Tab? = nil, to board: NSPasteboard = .general) {
        if tab == nil, copyAddressUsesSelection {
            copySelectedTabLinks(to: board)
            return
        }
        guard let url = (tab ?? tabInFront)?.address else {
            return
        }
        board.clearContents()
        board.setString(url.absoluteString, forType: .string)
        announce("Address copied")
    }

    /// Edit › Paste and Match Style: the clipboard as plain text, in the
    /// field or page being typed in (idea 814), as ⇧⌘V there already does.
    static func pasteMatchingStyle() {
        NSApp.sendAction(#selector(NSTextView.pasteAsPlainText(_:)), to: nil, from: nil)
    }

    /// ⌥⇧⌘C. The address without its tracking parameters (CleanLink).
    func copyCleanLink(of tab: Tab? = nil) {
        if tab == nil, toLittle("edit.copyCleanLink") {
            return
        }
        guard let url = (tab ?? tabInFront)?.address else {
            return
        }
        CleanLink.copy(url)
        announce("Clean link copied")
    }

    static func ownTitle(of tab: Tab) -> String {
        if let name = tab.name, !name.isEmpty {
            return name
        }
        if tab.atPinnedPage, let pinTitle = tab.pinTitle, !pinTitle.isEmpty {
            return pinTitle
        }
        if !tab.title.isEmpty {
            return tab.title
        }
        if let address = tab.address {
            return Address.pretty(address)
        }
        return "New Tab"
    }

    /// For pasting into notes and messages that read Markdown: a title that
    /// links, not a bare address to explain in your own words.
    func copyMarkdownLink(of tab: Tab? = nil) {
        guard let tab = tab ?? tabInFront, let url = tab.address else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Browser.markdownLink(Browser.ownTitle(of: tab), url), forType: .string)
        announce("Link copied")
    }

    /// A page as a Markdown link, its title the text. A backslash first, so
    /// the ones added next aren't doubled; then both brackets, either of
    /// which would end or break the link's text.
    static func markdownLink(_ title: String, _ url: URL) -> String {
        let text = title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
        return "[\(text)](\(url.absoluteString))"
    }

    /// A page's address dragged out of the address bar (#2447): its link,
    /// for a field or the tabs, and a .webloc named after the page, which
    /// is what the Finder keeps. A web address only, never a password in
    /// it, as Copy Address in the downloads list (Keep.address).
    static func draggedLink(_ url: URL?, named name: String) -> NSItemProvider? {
        guard let address = Keep.address(of: url), let link = URL(string: address) else {
            return nil
        }
        let provider = NSItemProvider(object: link as NSURL)
        // SwiftUI hands a named provider's types to the Finder as promised
        // files, and the Finder takes those over the link, so the promised
        // file is the .webloc itself. A colon becomes a dash, as in the
        // Finder's own .webloc names. The promise cuts a longer name at 200
        // characters, its ".webloc" too, and past 255 bytes gives a generic
        // name in place of the title, so the title is clipped first.
        var title = String(name.replacingOccurrences(of: ":", with: "-").prefix(193))
        while title.utf16.count > 193 || title.utf8.count > 255 {
            title.removeLast()
        }
        provider.suggestedName = title
        provider.registerFileRepresentation(
            forTypeIdentifier: "com.apple.web-internet-location",
            fileOptions: [],
            visibility: .all
        ) { done in
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                    UUID().uuidString,
                    isDirectory: true
                )
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("link.webloc")
                try PropertyListSerialization.data(fromPropertyList: ["URL": address], format: .binary, options: 0)
                    .write(to: file)
                // Copied by the time this returns: nothing left behind.
                done(file, false, nil)
                try? FileManager.default.removeItem(at: folder)
            } catch {
                done(nil, false, error)
            }
            return nil
        }
        return provider
    }

    /// How the Saved line comes and goes: its spring, or with Reduce Motion
    /// a short fade, which moves nothing.
    static var lineMotion: Animation {
        Motion.settle ?? .easeOut(duration: 0.2)
    }

    func announce(_ text: String, file: URL? = nil, tab: Tab.ID? = nil) {
        // Its coming and going animated here, where it is put up and taken
        // away: an animation on the line itself began only once it was
        // there, so it came in half-animated, juddering, and went with none.
        // One already up takes the new words at once.
        withAnimation(announcement == nil ? Browser.lineMotion : nil) {
            announcement = text
            announcedFile = file
            announcedTab = tab
        }
        hush?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(Browser.lineMotion) {
                self?.announcement = nil
                self?.announcedFile = nil
                self?.announcedTab = nil
            }
        }
        hush = work
        // Long enough to reach for, with something to click.
        DispatchQueue.main.asyncAfter(deadline: .now() + (file != nil ? 4 : tab != nil ? 3 : 1.7), execute: work)
    }

    /// The names extensions asked their downloads to be saved under.
    var namedDownloads: [URL: String] = [:]
    /// The page each view last loaded again after WebKit handed it an empty
    /// answer (see decidePolicyFor response), so it is asked for only once.
    private var emptyAnswerRetried: [ObjectIdentifier: URL] = [:]

    /// Tabs you closed, newest last, so ⌘⇧T can put them back where they were
    /// and the History menu can offer them by name.
    @Published private(set) var ghosts: [Ghost] = []

    /// The close ⌘Z may undo (Settings › Tabs › ⌘Z reopens a closed tab):
    /// one only, and only while it is still the last thing done. Any key or
    /// click after it lets it go (ContentView.take, watchKeys); so does the
    /// row or the tab in front changing some other way, a swipe or a page
    /// opening a tab of its own, which `scene` catches. One for the whole
    /// app: a close in one window, then something done in another, isn't
    /// the last thing done any more.
    struct LastClose {
        weak var browser: Browser?
        let ghost: Ghost.ID
        /// The row and the tab in front just after the close, read once it
        /// has settled.
        var scene: [Tab.ID]?
    }
    static var lastClose: LastClose?

    /// What `LastClose.scene` compares: the tab in front, then the row.
    private var closeScene: [Tab.ID] {
        [activeID].compactMap { $0 } + tabs.map(\.id)
    }

    /// Whether ⌘Z brings back a close: the one made last here, with nothing
    /// done since, not even a window closed.
    var canUndoClose: Bool {
        guard let last = Browser.lastClose,
              last.browser === self,
              let ghost = ghosts.last,
              ghost.id == last.ghost,
              (Browsers.lastClosedAt ?? .distantPast) <= ghost.at else {
            return false
        }
        return last.scene == nil || last.scene == closeScene
    }

    /// ⌘Z, just after a close: what ⇧⌘T would bring back, once.
    func undoClose() {
        Browser.lastClose = nil
        reopen()
    }

    /// Groups that lost their last tab, kept while a tab they held can still
    /// come back with ⌘⇧T: the first one back brings its group back too.
    private var closedGroups: [UUID: (group: TabGroup, at: Int)] = [:]

    enum CloseKind {
        case clear, group, tabs
    }

    struct Ghost: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let title: String
        let index: Int
        let groupID: UUID?
        /// When it was closed, to weigh against a window closed since.
        var at = Date()
        /// The other page of the pair it was in, and whether it was on that
        /// page's left: ⇧⌘T puts it back beside it, while that page is alone.
        var partner: Tab.ID? = nil
        var onLeft = false
        /// The tab it was, so a pair closed together finds its other half
        /// again when both come back (see reopen(batch:)).
        var was: Tab.ID? = nil
        /// The bulk close it went with: one ⇧⌘T brings back the whole of it.
        var batch: UUID? = nil
        var kind: CloseKind = .clear
        /// The tab you were on, which comes back in front.
        var front = false
        /// Silenced by hand when it closed, so it comes back the same way.
        var muted = false
        /// The page's own history when it closed (Tab.keepsake): ⇧⌘T puts
        /// it back with Back, Forward and where it was scrolled to, as Safari
        /// and Chrome do. Held only here, gone with the ghost.
        var keepsake: Keepsake? = nil
        /// The name you gave the tab: ⇧⌘T brings it back named, and the
        /// closed list calls it what its tab did.
        var name: String? = nil

        var label: String {
            name ?? (title.isEmpty ? Address.pretty(url) : title)
        }
    }

    /// WebKit's interactionState is opaque; boxed so a Ghost still compares.
    struct Keepsake: Equatable {
        let state: Any
        static func == (a: Keepsake, b: Keepsake) -> Bool {
            (a.state as AnyObject) === (b.state as AnyObject)
        }
    }

    /// The bulk close under way, whose tabs are remembered
    /// together (see closingTogether).
    private var batching: (id: UUID, kind: CloseKind)?
    /// The last Clear, and the empty tab it left in front: an undo takes
    /// that tab away again while it is still empty.
    private var lastClear: (batch: UUID, blank: Tab.ID?)?

    private var bag = Set<AnyCancellable>()
    /// How many things the window itself listens to: the same however many tabs have come and gone.
    var listeningCount: Int {
        bag.count
    }
    /// The minute-by-minute look for tabs to put to sleep, and the ear for
    /// macOS saying memory is short. See Sleep.swift.
    var dozing: Timer?
    var pressure: DispatchSourceMemoryPressure?
    /// Downloads still under way. See `keep(_:)`.
    var downloading: [WKDownload] = []
    /// alert(), confirm() and prompt() from tabs that weren't in front,
    /// waiting for them to be (see Dialogs.swift).
    var heldDialogs: [Tab.ID: [HeldQuestion]] = [:]
    /// Questions asked by a page of the pair on screen, each drawn over its
    /// own page, oldest first (see Dialogs.swift).
    @Published var paneQuestions: [PaneQuestion] = []
    /// Sites asking a tab for a client certificate, and the tabs whose page
    /// you refused one (see ClientCertificates.swift).
    var certificateAsks: [CertificateAsk] = []
    var certificateDeclined: Set<Tab.ID> = []
    /// What handOff decided, in a test run, for the bench.
    static var handedOff: [String] = []
    /// Downloads from private tabs, which the Downloads list never shows.
    var unlisted: Set<ObjectIdentifier> = []
    /// The Chrome Web Store's pages, told when installs come and go. See StoreRelay.swift.
    var storeWatch: AnyCancellable?
    private var hush: DispatchWorkItem?
    private var zoomShown = 100
    private var remembering = false
    /// Spaces (see Spaces.swift): every one, the one on screen, and the
    /// rows of tabs of the others.
    /// The window's profile's spaces only: another profile's never show
    /// here (see Profiles.swift).
    @Published var spaces: [Space]
    /// The profile this window is in, for its whole life: its spaces, its
    /// sign-ins, its history and bookmarks.
    let profileID: UUID
    @Published var spaceID = Space.firstID
    /// The space on its way in while its rows slide into place, before the
    /// column takes it (SpaceSwipe.bring): drawn in the place beside this one.
    var spaceComing: UUID?
    /// The space a click or ⌃1–⌃9 is on its way to (goToSpace), from the
    /// moment it is asked for: the wash and the space buttons follow it at
    /// once, where spaceID comes only once the rows stand still, up to most
    /// of a second later. Published, unlike spaceComing, which a swipe sets
    /// at every step; this changes once a switch.
    @Published var spaceHeading: UUID?
    /// The space this window was just brought to from another profile's
    /// window (OneWindow.join), and when: arriving there is a change of
    /// profile, not of space, so its name isn't put up as a switch's is —
    /// the profile's badge says whose it is (idea 1114).
    var quietArrival: (space: UUID, at: Date)?
    func arrivedQuietly(at space: UUID) -> Bool {
        guard let quiet = quietArrival, quiet.space == space else {
            return false
        }
        return Date().timeIntervalSince(quiet.at) < 1
    }
    /// Where it lies in the map, in pages from this space: next to the
    /// space it came from, wherever it is among the spaces (mapSlot).
    var comingSlot = 0
    /// Its page, in front already in place of this space's (SplitStage).
    var pageAhead: Tab? {
        didSet {
            if oldValue !== pageAhead {
                blankFade = nil
            }
        }
    }
    /// The fade bringing New Tab in, until it finishes or the preview changes.
    /// A reversal can return to the same tab before its first fade finishes.
    var blankFade: UUID?
    /// Told when the rows stand still, or earlier for a New Tab fade,
    /// so the page can be drawn without updating the whole window.
    let aheadDrawn = SwipeSide()
    /// The key each loose row of the column is drawn under (see rowKey).
    var rowKeys: [Tab.ID: Int] = [:]
    var lastRowKey = 0
    var parked: [UUID: Parked] = [:]
    /// With profiles in one window, the other profiles' spaces past this
    /// window's first (-1) and last (1), as a swipe draws them (PeekBeyond).
    var beyond: [Int: BeyondPage] = [:]
    /// The last row to own this profile's shared pages, across a visit to
    /// a space with separate sign-ins.
    var sharedPinOwner: UUID?
    /// How far the column's rows have followed two fingers sideways, and
    /// whether the card for a new space stands in for them (see SpaceSwipe).
    /// The distance changes with every event of the swipe, so it is kept
    /// apart, for the views that move with it alone (SwipeShift): published
    /// here, each event drew the whole window again, every row and the menu
    /// bar with it. Which way it goes, which decides whether a neighbour's
    /// rows are drawn, is kept apart too (SwipeSide).
    let spaceSwipeOffset = SwipeOffset()
    /// The space's colour between two spaces as the rows go (WashMix.swift).
    let washMix = WashMix()
    let swipeSide = SwipeSide()
    /// How far a stroke toward the card for a new space has gone (CardRing).
    let cardPull = CardPull()
    /// Told when a space is drawn out of its order in the map (comingSlot).
    let mapDrawn = SwipeSide()
    /// How far the column's rows are scrolled, in which space, and how far
    /// down the map draws each space's, its tab in front in the middle
    /// (SideBar.mapPage).
    var columnScrolled: (space: UUID, y: CGFloat)?
    /// Where the column's rows are in its view, for the picture ColumnCarry
    /// slides out: only they move, the strip above and the foot below stand
    /// still. Not published: it changes as the rows are laid out, and must
    /// not redraw the window.
    var columnRows: CGRect?
    var mapScrolled: [UUID: CGFloat] = [:]
    /// What the map was last told of the column's scroll (mapScroll).
    var mapDrew: (fits: Bool, scrolled: CGFloat?) = (true, nil)

    /// Where the map draws this space's rows scrolled to: as the column is,
    /// unless that is where it would draw them anyway, its tab in front in
    /// the middle, as it is once the space has come. Told every time, its
    /// rows in sight were all made again as a swipe set off.
    func mapScroll(fits: Bool) -> CGFloat? {
        let scrolled = fits ? 0 : columnScrolled.flatMap { $0.space == spaceID ? $0.y : nil }
        guard let scrolled, abs(scrolled - (mapScrolled[spaceID] ?? scrolled)) >= 0.5 else {
            return nil
        }
        return scrolled
    }
    var spaceSwipe: CGFloat {
        get { spaceSwipeOffset.value }
        set {
            spaceSwipeOffset.value = newValue
            let side = newValue > 0 ? 1 : newValue < 0 ? -1 : 0
            if side != swipeSide.value {
                swipeSide.value = side
            }
            // The colour goes with the rows (WashMix.swift).
            mixWash(newValue)
        }
    }
    @Published var makingSpace = false
    /// New Space… sliding the card in (SpaceSwipe.slide): the spaces stop
    /// going round (spacesWrap) until it is up, so the card comes in alone.
    var cardComing = false
    /// The blank tab each space with nothing in front opens on, made when
    /// a swipe first draws it (blankAhead) and taken as it lands (frontBlank).
    var blanksAhead: [UUID: Tab] = [:]
    /// Every space's column laid out side by side beside this one
    /// (SpacesSpread.swift), from the button at the foot.
    @Published var spacesSpread = false
    /// The panels going away (SpacesSpread.swift): back under the first,
    /// then lifted off, before spacesSpread itself is let go.
    @Published var spreadClosing = false
    /// What the room beside the tray shows while the spaces are out
    /// (SpacesSpread.swift): every space's panel, or one of Search's own
    /// pages in a single panel in their place, from the tray's buttons.
    @Published var spreadShows: SpreadPlace = .spaces
    @Published private(set) var spreadZoom: CGFloat = 1
    /// A tab being sent into the Space being made from its context menu.
    var afterSpaceCreated: ((Space) -> Void)?
    /// A link's page, peeked at over this one (see Peek.swift).
    @Published var peekTab: Tab?
    /// The peeked pages under it, bottom first: a new window the peek in
    /// front asks for opens as another peek over it, and the ones before
    /// stay in sight, fanned down and left (see PeekLayer).
    @Published var peekBelow: [Tab] = []
    /// How far two fingers spreading on the peek are towards opening it as a
    /// tab, 0 to 1 (see PageView.magnify): the panel grows with it.
    @Published var peekPinch: CGFloat = 0
    /// The peek grown to the page's whole size, on its way to being the tab.
    @Published var peekFill = false
    /// The tab the peek was opened from: it wears the peek's icon while the
    /// peek is open (see PeekBadge).
    @Published var peekFrom: UUID?
    /// The stacks waiting on tabs that aren't in front: a tab keeps its own,
    /// bottom first, and it comes back with the tab (see Peek.swift). Never
    /// the tab whose peek is in front.
    @Published var parkedPeeks: [Tab.ID: [Tab]] = [:]
    /// Every peek in the window laid out as pictures, like Mission Control
    /// (see PeekMission.swift): the stack in front and those waiting on
    /// their tabs. Off unless opened from the peek's button.
    @Published var peekMission = false
    /// Which way the last change of space went: 1 to the next, -1 back.
    /// Read by the space's icon as the space changes (SpaceDot), which draws
    /// it again then anyway. Published, it drew the whole window again as a
    /// slide began, the page and the toolbar too, before anything moved.
    var spaceStep = 1

    // MARK: - beginning and ending

    /// In SwiftUI's own window rather than one made for it (see Windows.swift).
    var inScene = false
    /// Its window, once it has one.
    weak var window: NSWindow? {
        didSet {
            if oldValue !== window {
                stopAwayWatch()
                windowWasParked = window.map(Self.windowParked) ?? false
            }
            if window != nil {
                shut = false
                applyWindowLevel()
            }
        }
    }
    /// Its window closed and kept: the last one, closed with the app running.
    /// Its tabs sleep meanwhile (see sleepShut); back, the ones it shows wake.
    var shut = false {
        didSet {
            if oldValue, !shut {
                wakeShown()
            }
        }
    }
    /// The tabs sleepShut has still to put to sleep, one at a time; nil
    /// when it isn't going.
    var shutting: [Tab]?
    /// Out of sight behind another profile's window that has taken its
    /// place, with profiles in one window (see OneWindow.swift): kept as it
    /// is, its pages loaded, until a space of its profile is chosen again.
    var tucked = false
    /// The merged window it is one of, with profiles in one window: the
    /// windows of different profiles that take turns in one place.
    var mergeID: UUID?
    /// Its window closed for good, with others open (see closeAll): it
    /// writes nothing from here on. A write still waiting (rememberSession)
    /// found its row empty, and told every other window it had no pins.
    private(set) var retired = false
    /// Its window is there to be seen — on screen, or behind a hidden app.
    /// Not one tucked behind another profile's.
    var isOpen: Bool {
        window != nil && !shut && !tucked
    }
    /// Its window fills the screen. macOS takes the window's buttons away
    /// then, so the room kept for them at the top goes too (idea 184).
    @Published var fullScreen = false {
        didSet { applyWindowLevel() }
    }
    /// The room kept at the top for the window's buttons is let go: in full
    /// screen, unless Settings keeps the buttons beside the tabs there, drawn
    /// by Search itself (FullScreenLights, idea 1679).
    var lightsAway: Bool {
        fullScreen && !prefs.lightsInFullScreen
    }
    /// The window's buttons are Search's own, in the room macOS's leave.
    var ownLights: Bool {
        fullScreen && prefs.lightsInFullScreen
    }
    /// Native macOS always-on-top mode for this window (#1974): raises
    /// `window.level` to `.floating` so it stays above ordinary windows of
    /// other apps while remaining interactive.
    @Published var alwaysOnTop = false {
        didSet { applyWindowLevel() }
    }

    func toggleAlwaysOnTop() {
        alwaysOnTop.toggle()
    }

    func applyWindowLevel() {
        guard let window else {
            return
        }
        window.level = alwaysOnTop && !fullScreen ? .floating : .normal
    }
    /// How far down the top bars sit in full screen while macOS has its menu
    /// bar and the bar with the window's buttons brought down over the top:
    /// they move down with it instead of lying under it (see
    /// FullScreenReveal). Zero when nothing is revealed.
    @Published var revealInset: CGFloat = 0
    /// Follow the native title bar when it is used and the menu bar is set
    /// to push the page down (#2112).
    var revealPush: CGFloat {
        ownLights || prefs.menuBarOverPage ? 0 : revealInset
    }
    /// The page as a card on the window's ground, the one switch for it
    /// (see CardEdge): with the tabs down the side, unless Settings › Tabs ›
    /// The page as a card is off, and never with the window filling the
    /// screen, where the page goes edge to edge (#607). A page's own video
    /// filling the screen is the window's to add (see ContentView.cards).
    /// Settings › Appearance › Window › Keep the card in full screen, off
    /// unless turned on, keeps it there too, as Arc and Zen do (#1152).
    var asCards: Bool {
        prefs.sidebar && prefs.cards && (!fullScreen || prefs.cardsInFullScreen)
    }
    /// The extension a popup window was opened for (windows.create with
    /// type "popup"), or nil for a browser window. Such a window is small,
    /// the page under a thin line with its site; it is never saved, never
    /// brought back, and never the window menus act on (see Windows.swift).
    var extensionPopup: String?
    /// A sized website pop-up, kept separately from an extension's identity.
    let websitePopup: Bool
    /// The profile's window of private tabs (Settings › Tabs › Open private
    /// tabs in a separate window): every tab in it is private, it keeps
    /// nothing, and it has no spaces of its own, its space being only its
    /// profile's home (see Browsers.privateWindow).
    let privateWindow: Bool
    /// A window of your tabs: neither a popup nor the private window.
    var regularWindow: Bool {
        !isPopup && !privateWindow
    }
    /// Whether the window shows its spaces: never the private window's.
    var showsSpaces: Bool {
        prefs.usesSpaces && !privateWindow
    }
    /// The space's name over the column's rows (Settings › Spaces & Pins ›
    /// Advanced): never in the private window, which belongs to no space (#2533).
    var showsSpaceHeading: Bool {
        prefs.showsSpaceHeading && !privateWindow
    }
    var isPopup: Bool {
        websitePopup || extensionPopup != nil
    }
    /// Its saved state, for a window other than the oldest (see Windows.swift).
    var record = WindowRecord()
    /// Whether its rows are the session files' — the oldest window's — or
    /// its own line in windows.json.
    private(set) var usesFiles = false
    /// Whether it has taken in the open tabs every window lists, and says
    /// its own to the others (see Twins.swift); and whether it is about to.
    var twinsJoined = false
    var twinsDue = false
    /// The first browser does what is done once for the app.
    private static var booted = false

    /// The first window: yesterday's tabs, from the session files.
    override convenience init() {
        self.init(record: nil)
    }

    /// `record`: another window's, from windows.json or ⇧⌘T, or a new
    /// window's, empty.
    init(record: WindowRecord?, websitePopup: Bool = false, privateWindow: Bool = false) {
        self.privateWindow = privateWindow
        self.websitePopup = websitePopup
        // The profile of the space the window shows: the one it was in, or
        // the space the app was last in, for the first window.
        let shown = record?.space ?? Store.settings.string(forKey: "space.current").flatMap(UUID.init) ?? Space.firstID
        let profile = Spaces.profile(of: shown)
        profileID = profile
        let loaded = Spaces.read(profile: profile)
        spaces = loaded
        bookmarks = Profiles.bookmarks(profile)
        // With spaces off, the window is the profile's home: the session and
        // the store that were there before spaces, wherever its dot has been
        // moved to. With them on, the last space is chosen below.
        spaceID = prefs.usesSpaces
            ? loaded.first?.id ?? Space.firstID
            : {
                let home = Profiles.shared.profile(profile).home
                return loaded.contains { $0.id == home } ? home : loaded.first?.id ?? home
            }()
        super.init()
        let first = !Browser.booted
        Browser.booted = true
        // The session files of a profile are its oldest window's: the first
        // window's, and a window of a profile no open window is in.
        // A pop-up window never holds a profile's session files.
        usesFiles = regularWindow &&
            (record == nil || !Browsers.all.contains { $0.profileID == profile && $0.usesFiles && !$0.isPopup })
        if first {
            Spaces.seedHistories()
            Shield.shared.enabled = prefs.shielded
            Shield.shared.compile()
            CaptivePortal.shared.setEnabled(prefs.detectsCaptivePortals)
            CustomFilters.shared.start()
            if #available(macOS 15.4, *) {
                Extensions.of(profileID).start(for: self)
            }
            if prefs.bench {
                Bench.shared.start(for: self)
            } else if prefs.benchRefused {
                announce("“Let a script drive Search” was turned on outside Settings, and stays off")
            }
            if prefs.agents {
                AgentControl.shared.start()
            } else if prefs.agentsRefused {
                announce("“Let coding agents use Search” was turned on outside Settings, and stays off")
            }
            welcoming = !prefs.welcomed
            newsShowing = WhatsNew.due(prefs: prefs, welcoming: welcoming)
            // Once a day, quietly: is there a newer one?
            Updater.shared.checkIfDue { [weak self] line in self?.announce(line) }
            // With your other Macs, if that is on (see Sync.swift).
            Sync.shared.start()
            // With iCloud, if that is on instead (see ICloudSync.swift).
            ICloudSync.shared.start()
            // An icon that arrives is looked for again by every tab showing
            // that site, in every window, not only the one that asked for it:
            // each puts on its own page's, or its nearest neighbour's.
            Favicons.shared.arrived = { site in
                let lower = site.lowercased()
                for browser in Browsers.all {
                    for tab in browser.tabs + browser.parkedTabs {
                        guard let tabHost = tab.address.flatMap(Favicons.site) else {
                            continue
                        }
                        if tabHost == lower || tabHost == "www." + lower || lower == "www." + tabHost {
                            tab.adoptIcon()
                        }
                    }
                }
            }
            // What a deleted space left behind, if WebKit wouldn't let it go then.
            Spaces.sweep()
        }
        // Asked to stay out of the way: it starts that way (see Fold.swift).
        folded = prefs.sidebar && prefs.sideHides
        // Otherwise as it was left: folded with ⌘S when the window was last
        // open, it is folded again (idea 738). The first window's line is
        // the first in windows.json; another's, or a new one's, is its record.
        if !folded, !websitePopup {
            folded = (record ?? Browsers.read().first)?.folded == true
        }
        // Pins left out as they were, the same way (see Pinless.swift).
        // Set before its rows are read, so a pin in front there is left
        // for a tab the window shows (see the end of init).
        if !websitePopup, !privateWindow {
            pinless = (record ?? Browsers.read().first)?.pinless == true
        }

        // The History menu lists the last few places: a change to those is
        // passed on to the menu, from the history of whichever space is on
        // screen (see recentMenu).
        $spaceID
            .removeDuplicates()
            .map { Spaces.history(for: $0).recentChanges }
            .switchToLatest()
            .sink { [weak self] in self?.recentMenu.objectWillChange.send() }
            .store(in: &bag)

        prefs.$offersMessageCodes.removeDuplicates().dropFirst()
            .filter { !$0 }
            .sink { [weak self] _ in
                self?.tabs.forEach { $0.built?.clearMessageCodeHint() }
            }
            .store(in: &bag)

        // A page's passkeys for under its field, arriving while the caret
        // is already there, or going with the page's request.
        NotificationCenter.default.publisher(for: Passkeys.offeredChanged)
            .sink { [weak self] note in
                guard let self,
                      let web = note.object as? WKWebView,
                      let field,
                      let tab = tab(for: web),
                      tab.id == field.tab
                else {
                    return
                }
                looked = nil
                hang(from: tab, field.spot, passwords: field.passwords, name: field.name, code: field.code)
            }
            .store(in: &bag)

        // So are the pins.
        NotificationCenter.default.publisher(for: Pins.changed)
            .sink { [weak self] note in
                guard let self, !isPopup, (note.object as? Browser) !== self else {
                    return
                }
                if note.userInfo?["shared"] as? Bool == true {
                    // Another profile's are nothing to this window.
                    guard (note.userInfo?["profile"] as? UUID) == profileID else {
                        return
                    }
                    return sharedPinsChanged()
                }
                guard let space = note.userInfo?["space"] as? UUID else {
                    return
                }
                pinsChanged(in: space)
            }
            .store(in: &bag)

        // And, with Same tabs in every window, the open tabs (Twins.swift).
        NotificationCenter.default.publisher(for: Twins.changed)
            .sink { [weak self] note in
                guard let self,
                      (note.object as? Browser) !== self,
                      let space = note.userInfo?["space"] as? UUID else {
                    return
                }
                twinsChanged(in: space)
            }
            .store(in: &bag)

        // The spaces are every window's: one renamed, added or taken away in
        // another window is so here too.
        NotificationCenter.default.publisher(for: Spaces.changed)
            .sink { [weak self] note in
                guard let self, let all = note.object as? [Space] else {
                    return
                }
                if websitePopup {
                    if !all.contains(where: { $0.id == self.spaceID }) {
                        window?.close()
                    }
                    return
                }
                guard !isPopup else {
                    return
                }
                // This profile's alone, in the order the user arranged them.
                let list = Spaces.read(profile: profileID)
                guard list != spaces, !list.isEmpty, all.contains(where: { $0.id == list[0].id }) else {
                    return
                }
                spaces = list
                // The private window's home gone: the profile's next one,
                // its private tabs where they are.
                if !list.contains(where: { $0.id == self.spaceID }) {
                    if privateWindow {
                        spaceID = homeSpaceID
                    } else {
                        enter(list[0].id)
                    }
                }
            }
            .store(in: &bag)

        // Yesterday's tabs, or one empty one. Either way a web view is built
        // now, which starts a content process while the window is still being
        // drawn — so the first address you type navigates instead of waiting
        // for WebKit to get up.
        defer {
            follow()
            if !isPopup {
                watchForSleep()
            }
            // Before the first frame: tabs whose time ran out while Search
            // was quit are gone, rather than drawn and taken away a minute on.
            if !isPopup {
                closeLeftAlone()
            }
            // A pin in front of a window that leaves them out: a tab it
            // shows instead, once the window is made (see Pinless.swift).
            if hidesPins {
                DispatchQueue.main.async { [weak self] in self?.leaveHiddenPin() }
            }
        }

        if let record {
            // Another window: the space it showed, and its own rows.
            self.record = record
            if prefs.usesSpaces || websitePopup,
               spaces.contains(where: { $0.id == record.space }) {
                spaceID = record.space
            }
            // The first window of its profile this run: its rows, if it
            // brought any (⇧⌘T, last launch's windows.json), are the
            // profile's session files from now on; a new one reads them.
            if usesFiles {
                for (key, row) in record.rows {
                    guard let space = UUID(uuidString: key),
                          spaces.contains(where: { $0.id == space }) else {
                        continue
                    }
                    Session.write(now: true, space: space, row)
                }
                self.record.rows = [:]
            }
        } else if prefs.usesSpaces, spaces.contains(where: { $0.id == shown }) {
            // The space you were in, when there are spaces (see Spaces.swift).
            spaceID = shown
        }
        if record == nil {
            Spaces.current = spaceID
        }
        // A website pop-up holds only the page WebKit hands over: no pins,
        // restored tabs or warm pages from other spaces.
        guard !websitePopup, !privateWindow else {
            return
        }
        if prefs.reusesSharedPins {
            // The window's line is read only here, where the space on screen
            // can't say who holds the shared pages: one with its own sign-ins.
            if sharesPinPages(in: spaceID) {
                sharedPinOwner = spaceID
            } else if let owner = (record ?? Browsers.read().first)?.sharedPinOwner,
                      spaces.contains(where: { $0.id == owner }),
                      sharesPinPages(in: owner) {
                sharedPinOwner = owner
            }
        }
        restoreSession()
        // The open tabs every window lists, a turn from now: by then a
        // window made for an extension's pop-up is known to be one, and has
        // none of them (see joinTwins).
        if prefs.mirrorsTabs {
            DispatchQueue.main.async { [weak self] in self?.joinTwins() }
        }
        // After the first frame, a space a turn: the other spaces' rows are
        // only for a swipe to show beside this one, and made here, every tab
        // of every space was made before the window could draw (see
        // preloadSpaces).
        if prefs.usesSpaces {
            Links.onceShown { [weak self] in self?.preloadSpaces(gradually: true) }
        }
    }

    /// The window the floating video's return button last brought forward,
    /// for the bench.
    weak static var returnedTo: Browser?

    /// The floating video's buttons answer the window whose video it is:
    /// set as it comes out of one (see lift).
    private func ownFloater() {
        floater.onReturn = { [weak self, weak floater] in
            // The window it came out of is gone: the little one closes, and
            // nothing else comes up.
            guard let self else {
                floater?.drop()
                return
            }
            // The window closes first, and unconditionally. Hanging that on
            // finding the tab again is how a little window survives the button
            // meant to dismiss it.
            let came = self.floating
            self.land()
            Self.returnedTo = nil
            guard let came else {
                return
            }
            if let space = self.parked.first(where: { $0.value.tabs.contains { $0.id == came } })?.key {
                self.switchSpace(to: space)
            }
            // Its tab gone (closed, or put to sleep with its window): the
            // little window was all there was to close.
            guard let tab = self.tabs.first(where: { $0.id == came }) else {
                return
            }
            self.select(tab)
            // This window to the front, wherever it is (another desktop, behind
            // another profile's, minimized), and no other. The first of the
            // app's windows was brought forward before: often another browser
            // window, a profile's tucked one or a closed one, or the launcher —
            // "a random new window" (idea 1177).
            guard self.isOpen || self.tucked, !self.retired else {
                return
            }
            Self.returnedTo = self
            // Never a test run's: a probe started hidden stays off every screen.
            guard !Store.testing else {
                return
            }
            Browsers.show(self)
        }
        floater.onSkip = { [weak self] seconds in
            guard let self,
                  let id = self.floating,
                  let tab = (self.tabs + self.parkedTabs).first(where: { $0.id == id })
            else {
                return
            }
            tab.web.evaluateInSearch(Isolate.skip(seconds), in: self.floatingFrame)
            Store.interacted(with: tab.web)
        }
        floater.onSkipAd = { [weak self] in
            guard YouTubePiPSkip.enabled,
                  let self,
                  self.floatingFrame == nil,
                  let id = self.floating,
                  let tab = (self.tabs + self.parkedTabs).first(where: { $0.id == id }),
                  let page = tab.built,
                  YouTubePiPSkip.isYouTube(page.url)
            else {
                return
            }
            page.evaluateInSearch(YouTubePiPSkip.floating(
                hosts: YouTubeAds.hostsThisRun,
                arm: true
            )) { [weak self, weak page] result in
                MainActor.assumeIsolated {
                    guard let page, self?.floating == id else {
                        return
                    }
                    YouTubePiPSkip.activate(page, armed: result)
                }
            }
        }
        floater.onProgress = { [weak self] answer in
            guard let self,
                  let id = self.floating,
                  let tab = (self.tabs + self.parkedTabs).first(where: { $0.id == id }),
                  let page = tab.built
            else {
                return
            }
            let hosts = self.floatingFrame == nil && YouTubePiPSkip.enabled && YouTubePiPSkip.isYouTube(page.url)
                ? YouTubeAds.hostsThisRun : []
            page.evaluateInSearch(Isolate.controls(skipAdHosts: hosts), in: self.floatingFrame) { found in
                MainActor.assumeIsolated {
                    guard let state = found as? [Any],
                          state.count == 3,
                          let through = state[0] as? Double,
                          let playing = state[1] as? Bool
                    else {
                        return
                    }
                    answer(through, playing, state[2] as? Bool == true)
                }
            }
        }
        floater.onPlayPause = { [weak self] answer in
            guard let self,
                  let id = self.floating,
                  let tab = (self.tabs + self.parkedTabs).first(where: { $0.id == id })
            else {
                return
            }
            tab.web.evaluateInSearch(Isolate.toggle, in: self.floatingFrame) { playing in
                MainActor.assumeIsolated { answer((playing as? Bool) ?? true) }
            }
            Store.interacted(with: tab.web)
        }
        floater.onGone = { [weak self] answer in
            guard let self,
                  let id = self.floating,
                  let tab = (self.tabs + self.parkedTabs).first(where: { $0.id == id })
            else {
                return
            }
            guard let frame = self.floatingFrame else {
                tab.web.evaluateInSearch(Isolate.gone) { gone in
                    MainActor.assumeIsolated { answer((gone as? Bool) == true) }
                }
                return
            }
            tab.web.evaluateInSearch(Isolate.frameGone) { [weak tab] hostGone in
                MainActor.assumeIsolated {
                    if (hostGone as? Bool) == true {
                        answer(true)
                        return
                    }
                    guard let tab else {
                        answer(true)
                        return
                    }
                    tab.web.evaluateInSearch(Isolate.gone, in: frame) { frameGone in
                        MainActor.assumeIsolated {
                            // nil means the subframe navigated or was destroyed.
                            answer((frameGone as? Bool) ?? true)
                        }
                    }
                }
            }
        }
        floater.onClose = { [weak self] in self?.land() }
    }

    /// The row of tabs the space on screen had last time, or one empty tab.
    /// The pins are every window's (see Pins.swift): a window new to this
    /// space has them too, before an empty tab.
    func restoreSession() {
        PerfLog.mark("restoreStart")
        defer { PerfLog.mark("restored") }
        let saved = twinned(readRow(spaceID), space: spaceID)
        tabGroups = (saved.groups ?? []).filter { group in
            saved.tabs.contains { $0.groupID == group.id }
        }
        let restored = restoreRow(saved, space: spaceID, groups: tabGroups)
        splits = restored.splits
        tabs += restored.tabs
        twinsSoon()
        // No tab in front (a fresh start, see Session.startFresh): an empty
        // one beside the pins.
        let front = saved.tabs.isEmpty || saved.active < 0 ? nil
            : restored.active.flatMap { id in tabs.first { $0.id == id } } ?? tabs.first { $0.pin == nil } ?? tabs.first
        guard let first = front else {
            frontBlank()
            return
        }
        activeID = first.id
        // Its page loads at once: WebKit's network process is started now,
        // as early as it always was, rather than with the page (Store.network).
        if first.isWeb {
            Store.network()
        }
        // Only the panes in view load. Started hidden, they wait for the
        // extensions' early scripts (#199). On either launch, wake() waits
        // for any extension that lists the page for messages (#1769).
        if #available(macOS 15.4, *), NSApp.isHidden, Extensions.of(profileID).starting {
            Extensions.of(profileID).whenStarted(within: 1.5) { [weak self] in
                self?.wakeShown()
            }
        } else {
            wakeShown()
        }
    }

    /// An empty tab at the end of the row, in front: a row with nothing in
    /// front (a fresh start, see Session.startFresh) opens on one, beside its
    /// pins, rather than on the first of them.
    func frontBlank() {
        // A blank tab costs nothing until it is asked for its page: its web
        // view is made at the first key typed into its field (warmBlank),
        // not a moment after launch. Made then, it started WebKit's GPU
        // process at once, 4.5 MB and a process more for a browser at rest
        // that may never be given an address.
        let tab = blanksAhead.removeValue(forKey: spaceID) ?? Tab(configuration: Web.configuration(space: spaceID))
        adopt(tab)
        activeID = tab.id
    }

    /// The blank tab in front, its page made as soon as something is typed
    /// for it, so that the address finds WebKit's helpers started by the
    /// time Return is pressed, as it did when the page was made a second
    /// after launch. Once: a tab's page is never made twice.
    private func warmBlank() {
        guard !typed.isEmpty, let tab = active, tab.isBlank, tab.built == nil else {
            return
        }
        _ = tab.web
    }

    /// The few settings that something else has to be told about. The rest are
    /// read where they are used.
    private func follow() {
        followStore()
        // Spaces turned off: back to the first, whose tabs are the ones there
        // were before (see Spaces.swift).
        prefs.$usesSpaces
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                if websitePopup {
                    if !on, spaceID != homeSpaceID {
                        window?.close()
                    }
                    return
                }
                guard !privateWindow else {
                    return
                }
                guard !isPopup else {
                    return
                }
                if on {
                    preloadSpaces()
                } else {
                    leaveSpaces()
                }
            }
            .store(in: &bag)
        // Swipe back closes a tab a link opened, switched: the tabs already
        // open follow it, not only those opened from now on.
        prefs.$swipeBackCloses
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.armSwipeCloseEverywhere() }
            .store(in: &bag)
        // Same tabs in every window, switched: on, every window's open tabs
        // come together, nothing lost; off, each window keeps what it has.
        // Received on the next turn, once the setting has changed.
        prefs.$mirrorsTabs
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in
                guard let self, !isPopup, !retired else {
                    return
                }
                if on {
                    joinTwins()
                } else {
                    leaveTwins()
                }
            }
            .store(in: &bag)
        // Pins in every space, or Spaces, switched: every row takes the
        // shared pins or lets them go. Received on the next turn of the run
        // loop, once the setting has changed, so the rows are built from
        // what it is now.
        prefs.$sharesPins.dropFirst().map { _ in () }
            .merge(with: prefs.$usesSpaces.dropFirst().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.sharedPinsChanged()
                // Whoever held the shared pages before the switch may hold
                // none now (see claimSharedPins).
                self?.claimSharedPins()
            }
            .store(in: &bag)
        prefs.$pinsSameTab.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sharedPinReuseChanged() }
            .store(in: &bag)
        // Peek stays with its tab turned off: a peek hidden behind another
        // tab goes at once, as that tab would have put it away, and so do
        // the ones waiting on other tabs. Left, they would come back over
        // whatever tab is in front.
        prefs.$peekStays
            .dropFirst()
            .sink { [weak self] on in
                guard let self, !on else {
                    return
                }
                if let from = peekFrom, !visibleTabIDs.contains(from) {
                    closePeek()
                }
                closeParkedPeeks()
            }
            .store(in: &bag)
        // What is on screen, read once the setting has changed: a peek
        // hidden or shown by it plays or waits (see followPeek).
        prefs.$peekStays.dropFirst().map { _ in () }
            .merge(with: prefs.$splitView.dropFirst().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.followPeek() }
            .store(in: &bag)
        prefs.$usesTabGroups
            .dropFirst()
            .sink { [weak self] on in
                guard let self, on else {
                    return
                }
                // Sent before the setting changes, so it is passed on.
                arrangeGroupedTabs(on)
                writeSession(now: true)
            }
            .store(in: &bag)
        prefs.$splitView
            .dropFirst()
            .sink { [weak self] on in
                // Off, the pairs stay, as groups do; back on, the ones that
                // came apart meanwhile go. The others' files are looked at
                // when their spaces come back (see restoreRow).
                guard let self else {
                    return
                }
                // Off, no page is drawn over on its own: what a page asked
                // is answered as dismissed rather than left unanswered.
                guard on else {
                    return dropQuestions()
                }
                splits = splits.filter { Browser.holds($0, in: self.tabs) }
                for key in parked.keys {
                    if let row = parked[key] {
                        parked[key]?.splits = row.splits.filter { Browser.holds($0, in: row.tabs) }
                    }
                }
                writeSession(now: true)
            }
            .store(in: &bag)
        prefs.$shielded
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                Shield.shared.enabled = on
                Shield.shared.apply()
                announce(on ? "Ads and trackers blocked" : "Blocking off — reload to see the difference")
            }
            .store(in: &bag)

        // The look changes — from Settings, or from the Mac while set to
        // System — and the icons a site keeps for each scheme change with it.
        // A beat after, so the appearance has actually turned over.
        prefs.$look
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.relook() }
            }
            .store(in: &bag)
        DistributedNotificationCenter.default()
            .publisher(for: Notification.Name("AppleInterfaceThemeChangedNotification"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard self?.prefs.look == .system else {
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.relook() }
            }
            .store(in: &bag)

        prefs.$bench
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                if on {
                    Bench.shared.start(for: self)
                    announce(
                        Bench.shared
                            .running ? "Scripts can drive Search — see ./bench" : "The bench couldn't open"
                    )
                } else {
                    Bench.shared.stop()
                    announce("The bench is closed")
                }
            }
            .store(in: &bag)

        prefs.$agents
            .dropFirst()
            .removeDuplicates()
            .sink { on in
                if on {
                    AgentControl.shared.start()
                } else {
                    AgentControl.shared.stop()
                }
            }
            .store(in: &bag)

        // Every tab's next page, and the page each is showing now: the form
        // script looks at boxes for your card only with this on.
        prefs.$fillsContacts
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                    tab.built?.evaluateInSearch(FormRelay.contacts(on || prefs.fillsCards))
                }
                if on {
                    Task {
                        await MeCard.shared.reload()
                    }
                }
            }
            .store(in: &bag)
        // Your card read ahead, so the first box you click has it.
        if prefs.fillsContacts {
            Task {
                await MeCard.shared.reload()
            }
        }
        // Cards and addresses saved in Search: every tab's next page, and
        // the flags of the pages up now (a page loaded before it was on
        // finds card boxes once reloaded).
        prefs.$fillsCards
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                    tab.built?.evaluateInSearch(FormRelay.contacts(on || prefs.fillsContacts) + CardRelay.cards(on))
                }
                if !on {
                    cardOffering = nil
                }
            }
            .store(in: &bag)

        // Every tab's next page, and the page each is showing now (see AutoScroll.swift).
        prefs.$autoScroll
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                    tab.built?.evaluateInSearch(on ? AutoScroll.script : AutoScroll.off)
                }
            }
            .store(in: &bag)

        // Google Meet's own little window: its scripts from the next page
        // on, as the switch now says (MeetPiP.on is set after this runs);
        // off, the windows open now close.
        prefs.$meetPiP
            .dropFirst()
            .sink { [weak self] on in
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }
                    if !on {
                        MeetPiPWindow.all.forEach { $0.close() }
                    }
                    for tab in self.tabs + self.parkedTabs {
                        tab.arm(hiding: self.curtain.css(on: self.curtain.host(of: tab.address)))
                    }
                }
            }
            .store(in: &bag)

        // The same for the keys on a video's controls (see VideoKeys.swift).
        prefs.$videoKeys
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                    tab.built?.evaluateInSearch(on ? VideoKeys.script : VideoKeys.off)
                }
            }
            .store(in: &bag)

        // A site's own style (see SiteStyles.swift), written or switched off.
        SiteStyles.shared.changed
            .sink { [weak self] host in self?.restyle(host) }
            .store(in: &bag)

        // Your own page scripts (UserScripts.swift): toggled or reloaded.
        UserScripts.shared.changed
            .sink { [weak self] in
                guard let self else {
                    return
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                }
            }
            .store(in: &bag)

        // Dark pages (see Dusk.swift), turned on or off, paused, or switched
        // for a site: every tab's next page, and the page each is showing now.
        Dusk.shared.$revision
            .dropFirst()
            .sink { [weak self] _ in
                // Published before it is set; the pages read the set one.
                DispatchQueue.main.async { self?.redusk() }
            }
            .store(in: &bag)
        // A page darkened or let go: the View menu's line says which.
        Dusk.shared.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &bag)

        // Every tab's next page, and the page each is showing now.
        prefs.$showsLinks
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                if !on {
                    linkStatus.dismiss()
                }
                for tab in tabs + parkedTabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                    tab.built?.evaluateJavaScript(
                        on ? HoveredLink.script : HoveredLink.off,
                        in: nil,
                        in: .defaultClient
                    )
                }
            }
            .store(in: &bag)

        // Every open page that hasn't a size of its own takes the new one.
        // Asleep, a tab has no page to resize; it takes it on waking.
        prefs.$pageZoom
            .dropFirst()
            .sink { [weak self] _ in
                // Published before it is stored; the tabs read the stored one.
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }
                    for tab in self.tabs + self.parkedTabs where tab.built != nil {
                        tab.applyRememberedZoom()
                    }
                }
            }
            .store(in: &bag)

        prefs.$passkeys
            .dropFirst()
            .sink { [weak self] on in
                guard let self else {
                    return
                }
                FormRelay.passkeysOffered = on
                // Each tab keeps whatever is hidden on the site it is showing:
                // re-arming with nothing would quietly restore every element
                // this person had taken off, everywhere.
                for tab in tabs {
                    tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
                }
                announce(on ? "Passkeys offered again — reload the page" : "Sites will ask for a password instead")
            }
            .store(in: &bag)

        // The window and the menus are drawn from this object; a setting that
        // changes what they show has to be heard here.
        prefs.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &bag)

        // Settings › Auto-play: every tab's next page view follows.
        prefs.$waitsForPlay.dropFirst().map { _ in () }
            .merge(with: prefs.$playsSound.dropFirst().map { _ in () })
            .sink { [weak self] _ in
                guard let self else {
                    return
                }
                DispatchQueue.main.async {
                    for tab in self.tabs + self.parkedTabs {
                        tab.playbackChanged()
                    }
                }
            }
            .store(in: &bag)

        // Autocorrect reaches WebKit from Preferences (switchWebKit), for
        // every page at once; each window only says so.
        prefs.$autocorrect
            .dropFirst()
            .sink { [weak self] on in
                self?.announce(on ? "Autocorrect on" : "Autocorrect off")
            }
            .store(in: &bag)
    }

    /// Edit › Substitutions: whether one is on in pages. WebKit keeps a
    /// single answer for every page, so the tab in front's view speaks for
    /// all of them.
    func substitutes(_ kind: Substitution) -> Bool {
        kind.isOn(in: active?.built)
    }

    /// Edit › Substitutions: one switched for every page. Sent to the page's
    /// view rather than to whatever has the keyboard, so the address field
    /// having the caret doesn't make it switch only that field.
    func toggleSubstitution(_ kind: Substitution, in web: WKWebView? = nil) {
        kind.toggle(in: web ?? active?.built ?? (tabs + parkedTabs).lazy.compactMap(\.built).first)
        objectWillChange.send()
    }

    private func relook() {
        Favicons.shared.relook(tabs.filter { !$0.asleep })
        // Dark pages are only ever put into a page while Search is dark: a
        // change of look takes them in, or lets them go.
        redusk()
    }

    func writeSession(now: Bool = false) {
        guard regularWindow, !retired else {
            return
        }
        // The pins as they are here, for the other windows (see Pins.swift):
        // the space's own, and the ones every space shows (only from a row
        // that holds them: see Pins.sharedToWrite).
        if prefs.showsSharedPins {
            keepBlocks()
        }
        let defs = pinDefs(tabs)
        let everywhere = Set(tabs.filter(\.everywhere).compactMap(\.pinID))
        let parts = Pins.split(defs, shared: everywhere)
        Pins.set(spaceID, parts.own, from: self)
        if let shared = Pins.sharedToWrite(parts.shared, showing: prefs.showsSharedPins),
           Pins.setShared(shared, from: self) {
            for space in Array(parked.keys) {
                pinsChanged(in: space)
            }
        }
        writeRow(spaceID, session(
            tabs,
            active: activeID,
            groups: tabGroups,
            splits: splits,
            aside: lifted(from: spaceID, besides: tabs)
        ), now: now)
        twinsSoon()
    }

    /// Tabs lifted from a space into small windows, not back in its row.
    /// A quit would otherwise forget them: they come back in the row.
    private func lifted(from space: UUID, besides row: [Tab]) -> [Tab] {
        LittleWindow.parked(beside: self, space: space).filter { tab in !row.contains { $0.id == tab.id } }
    }

    // MARK: - pins, the same in every window

    /// What makes this row's pinned tabs pins, in their order.
    private func pinDefs(_ row: [Tab]) -> [PinDef] {
        row.compactMap { tab -> PinDef? in
            guard let letter = tab.pin, !tab.shy else {
                return nil
            }
            if tab.pinID == nil {
                tab.pinID = UUID()
            }
            Browser.settlePinTitle(tab)
            return PinDef(
                id: tab.pinID ?? UUID(),
                letter: letter,
                home: (tab.home ?? tab.pending ?? tab.address)?.absoluteString ?? "",
                title: tab.pinTitle ?? tab.title,
                name: tab.name,
                listed: tab.listed ? true : nil,
                folder: tab.listed && !tab.everywhere ? tab.pinFolder : nil,
                pair: pinnedPair(of: tab)?.id,
                titled: tab.pinTitle == nil ? nil : true,
                shape: pinnedPair(of: tab).flatMap { pair in
                    pair.left == tab.id && !pair.isFlat
                        ? PairShape(
                            axis: pair.axis,
                            lanes: pair.lanes,
                            sizes: pair.sizes,
                            across: pair.across
                        ) : nil
                }
            )
        }
    }

    /// A pin's own title (Tab.pinTitle), taken from its page only while it
    /// has none worth keeping: none yet, or the host that stood in for the
    /// page's title, and the pin is showing the page it was pinned at.
    /// Anything else it has — a name brought in from Arc or Zen, the
    /// page's title when pinned — stays, wherever the pin goes.
    static func settlePinTitle(_ tab: Tab) {
        let had = tab.pinTitle ?? ""
        guard had.isEmpty || had == tab.home?.host || had == tab.home?.absoluteString else {
            return
        }
        guard !tab.asleep,
              !tab.title.isEmpty,
              let home = tab.home,
              let here = tab.address,
              Browser.samePage(home, here) else {
            return
        }
        tab.pinTitle = tab.title
    }

    /// The pairs pinned together (see pin) as pins.json has them, for
    /// a row whose pins were just matched to it: one for each set of pins
    /// sharing a pair that don't already stand together, and still hold.
    /// So a pair pinned in one window is a pair in the others too.
    func pinnedPairs(in row: [Tab], space: UUID, besides kept: [TabSplit]) -> [TabSplit] {
        let showing = prefs.showsSharedPins
        let defs = Pins.row(own: Pins.defs(space), shared: showing ? Pins.shared(profileID) : [], showing: showing)
        let taken = Set(kept.flatMap(\.tabs))
        var made: [TabSplit] = []
        var seen = Set<UUID>()
        for def in defs {
            guard let id = def.pair, seen.insert(id).inserted else {
                continue
            }
            let members = defs.filter { $0.pair == id }.compactMap { member in row.first { $0.pinID == member.id } }
            let shape = defs.first { $0.pair == id && $0.shape != nil }?.shape
            let pair = TabSplit(
                id: id,
                tabs: members.map(\.id),
                axis: shape?.axis ?? .horizontal,
                sizes: shape?.sizes,
                lanes: shape?.lanes,
                across: shape?.across
            )
            guard members.count >= 2,
                  members.count <= TabSplit.most,
                  !members.contains(where: { taken.contains($0.id) }),
                  Browser.holds(pair, in: row) else {
                continue
            }
            made.append(pair)
        }
        return made
    }

    /// A row with the space's pins as they are now: this window's own tab
    /// for each, relettered and in order, one made asleep at its page for a
    /// pin new to this window, and the tab of a pin taken away closed. A
    /// pinned tab from before pins had ids is matched by letter and page,
    /// then by place.
    func reconcilePins(_ row: [Tab], space: UUID) -> [Tab] {
        let showing = prefs.showsSharedPins
        let shared = showing ? Pins.shared(profileID) : []
        let sharedIDs = Set(shared.map(\.id))
        let defs = Pins.row(own: Pins.defs(space), shared: shared, showing: showing)
        var pinned = row.filter { $0.pin != nil && !$0.shy }
        let loose = row.filter { $0.pin == nil || $0.shy }
        var out: [Tab] = []
        for def in defs {
            let found = pinned.first { $0.pinID == def.id }
                ?? pinned
                .first { $0.pinID == nil && $0.pin == def.letter && ($0.home?.absoluteString ?? "") == def.home }
                ?? pinned.first { $0.pinID == nil }
            let tab: Tab
            if let found {
                pinned.removeAll { $0 === found }
                tab = found
            } else {
                tab = Tab(configuration: Web.configuration(space: space))
                prepare(tab)
                tab.restore(url: URL(string: def.home) ?? URL(string: "about:blank")!, title: def.title, name: def.name)
            }
            tab.pinID = def.id
            tab.everywhere = sharedIDs.contains(def.id)
            if tab.pin != def.letter {
                tab.pin = def.letter
            }
            if tab.name != def.name {
                tab.name = def.name
            }
            if def.titled == true {
                tab.pinTitle = def.title
            }
            if tab.listed != (def.listed == true) {
                tab.listed = def.listed == true
            }
            tab.pinFolder = def.folder
            tab.home = URL(string: def.home)
            out.append(tab)
        }
        for gone in pinned {
            gone.close()
        }
        // In the order they were written, which already holds it; a file
        // put together by hand, or an import, may not. With pin folders on,
        // the rows in the order their folders draw them.
        let tiered = Browser.tiered(out) + loose
        return prefs.pinFolders ? Browser.arrangedPins(tiered, folders: PinFolders.folders(space)) : tiered
    }

    /// Another window changed a space's pins: this window's row there follows.
    func pinsChanged(in space: UUID) {
        guard regularWindow, !retired else {
            return
        }
        if space == spaceID {
            // Drawn again even when only a pin's letter or name changed.
            objectWillChange.send()
            let row = reconcilePins(tabs, space: space)
            if row.map(\.id) != tabs.map(\.id) {
                tabs = row
            }
            if !tabs.contains(where: { $0.id == activeID }) {
                activeID = tabs.first { $0.pin == nil }?.id ?? tabs.first?.id
                if activeID == nil {
                    newTab()
                }
            }
            splits.removeAll { pair in
                !pair.tabs.allSatisfy { id in tabs.contains { $0.id == id } }
            }
            splits += pinnedPairs(in: tabs, space: space, besides: splits)
            writeRow(spaceID, session(tabs, active: activeID, groups: tabGroups, splits: splits), now: false)
        } else if var row = parked[space] {
            row.tabs = reconcilePins(row.tabs, space: space)
            row.splits.removeAll { pair in
                !pair.tabs.allSatisfy { id in row.tabs.contains { $0.id == id } }
            }
            row.splits += pinnedPairs(in: row.tabs, space: space, besides: row.splits)
            if let active = row.active, !row.tabs.contains(where: { $0.id == active }) {
                row.active = row.tabs.first { $0.pin == nil }?.id ?? row.tabs.first?.id
            }
            parked[space] = row
        }
    }

    /// The shared pins ahead of the space's own, squares ahead of rows (see
    /// Browser.tiered): a drag or a Show as Row that crossed the line goes
    /// back to its side of it, where pins.json, every other space and the
    /// next launch have it.
    private func keepBlocks() {
        let pinned = tabs.filter { $0.pin != nil && !$0.shy }
        let loose = tabs.filter { $0.pin == nil || $0.shy }
        let blocked = Browser.tiered(pinned.filter(\.everywhere) + pinned.filter { !$0.everywhere })
        if !blocked.elementsEqual(pinned, by: { $0.id == $1.id }) {
            tabs = blocked + loose
        }
    }

    /// The shared pins changed, here or in another window: every row this
    /// window holds follows, the one on screen and every space parked.
    func sharedPinsChanged() {
        for space in Array(parked.keys) {
            pinsChanged(in: space)
        }
        pinsChanged(in: spaceID)
    }

    /// Pin menu › Keep in Every Space: this space's pin, shown by every
    /// space from now on, after the shared ones. This tab stays as it is;
    /// the other spaces make theirs, asleep at the pin's page.
    func shareEverywhere(_ tab: Tab) {
        guard prefs.showsSharedPins, tab.pin != nil, !tab.everywhere, !tab.shy else {
            return
        }
        writeSession(now: true)
        guard let id = tab.pinID else {
            return
        }
        let moved = Pins.share(id, own: Pins.defs(spaceID), shared: Pins.shared(profileID))
        // The shared list first: in between, the pin is in both lists, which
        // Pins.row counts once, so every other window keeps its tab for it.
        // The other way round it was in neither, and they closed theirs.
        Pins.setShared(moved.shared, from: self)
        Pins.set(spaceID, moved.own, from: self)
        sharedPinsChanged()
        writeSession(now: true)
    }

    /// Pin menu › Only in This Space: a shared pin kept by this space alone,
    /// first among its own. The other spaces close theirs.
    func keepHere(_ tab: Tab) {
        guard tab.everywhere, let id = tab.pinID else {
            return
        }
        let moved = Pins.unshare(id, own: Pins.defs(spaceID), shared: Pins.shared(profileID))
        Pins.set(spaceID, moved.own, from: self)
        Pins.setShared(moved.shared, from: self)
        sharedPinsChanged()
        writeSession(now: true)
    }

    /// Arc's sidebar brought over (see ImportArc.swift), or Zen's spaces read
    /// into its shape (see ImportZen.swift). Each of its spaces
    /// becomes a space here — the one of the same name if there is one,
    /// signed in with the others when Arc's used its first profile — its
    /// pinned list the space's tabs, asleep until gone to, folders opened
    /// out in their order; the favourites, the icons above every space of
    /// a profile in Arc, become the pins of that profile's spaces. A lone space, with spaces off, comes
    /// into the one there is; more than one turns spaces on. Nothing twice:
    /// a page already in the row, or a pin already there, isn't added again.
    @discardableResult
    func takeArc(_ sidebar: ArcSidebar, from source: ImportSource? = nil, profile: String? = nil)
        -> (spaces: Int, pins: Int, tabs: Int) {
        if privateWindow {
            return Browsers.regularWindow(profile: profileID, foreground: true).takeArc(
                sidebar,
                from: source,
                profile: profile
            )
        }
        var made = 0, pins = 0, added = 0
        // This profile's home as it was before: replaced by the spaces that
        // come in, below, if nothing was ever put in it.
        let home = homeSpaceID
        // Every address this brings in, for its icon below.
        var brought: [URL] = []
        var targets: [(id: UUID, space: ArcSidebar.Space?, profile: UUID)] = []
        // Arc's profiles become Search's (see Profiles.swift): its first,
        // "Default", is this window's; each other one a profile of the same
        // name, made if there is none, with its spaces in it, signed in
        // with that profile's own cookies.
        let others = Set(sidebar.spaces.map(\.profile)).subtracting(["Default"])
        let named = others.isEmpty ? [:] : (sidebar.profileNames ?? Arc.profileNames())
        var profileFor: [String: UUID] = ["Default": profileID]
        for folder in others.sorted() {
            let name = named[folder] ?? folder
            if let same = Profiles.shared.list
                .first(where: { $0.id != profileID && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                profileFor[folder] = same.id
            } else {
                let home = sidebar.spaces.first { $0.profile == folder }
                    .map { Space(id: UUID(), name: $0.name, colour: 0, icon: $0.symbol, sharesSignIns: true) }
                profileFor[folder] = Profiles.shared.add(named: name, home: home).id
                // Its first space, made with it, is a space this brought in.
                if home != nil {
                    made += 1
                }
            }
        }
        if sidebar.spaces.count > 1 || (prefs.usesSpaces && !sidebar.spaces.isEmpty) {
            if !prefs.usesSpaces {
                prefs.usesSpaces = true
            }
            var all = Spaces.read()
            for arc in sidebar.spaces {
                let profile = profileFor[arc.profile] ?? profileID
                let mine = all.filter { $0.profileID == profile }
                if let same = mine.first(where: { $0.name.localizedCaseInsensitiveCompare(arc.name) == .orderedSame }) {
                    targets.append((same.id, arc, profile))
                } else {
                    let space = Space(
                        id: UUID(),
                        name: arc.name,
                        colour: arc.colour,
                        icon: arc.symbol,
                        sharesSignIns: true,
                        profile: profile == Profile.personalID ? nil : profile,
                        gradient: arc.gradient
                    )
                    all.append(space)
                    targets.append((space.id, arc, profile))
                    made += 1
                }
            }
            if all.count != Spaces.read().count {
                Spaces.write(all)
                spaces = Spaces.read(profile: profileID)
            }
        } else if let arc = sidebar.spaces.first, let profile = profileFor[arc.profile], profile != profileID {
            // A lone space of another Arc profile: that profile's first space.
            targets = [(Profiles.shared.profile(profile).home, arc, profile)]
        } else {
            targets = [(spaceID, sidebar.spaces.first, profileID)]
            // The one space there is takes the Arc space's name and look,
            // while it still has the ones it started with: turned on later,
            // Spaces shows the space you brought, not a "Personal" beside it.
            if let arc = sidebar.spaces.first,
               let at = spaces.firstIndex(where: { $0.id == spaceID }),
               spaces[at].isFirst,
               spaces[at].name == Space.first().name,
               spaces[at].icon == nil,
               spaces[at].colour == 0 {
                spaces[at].name = arc.name
                spaces[at].icon = arc.symbol
                spaces[at].colour = arc.colour
                spaces[at].gradient = arc.gradient
                Spaces.write(spaces, profile: profileID)
            }
        }
        // The pins every space showed, from a Search spaces file: shared
        // again where shared pins show (below, once the home is settled),
        // else each space's own.
        let sharesEverySpace = !sidebar.everySpace.isEmpty && prefs.showsSharedPins
        let everySpace = sharesEverySpace ? [] : sidebar.everySpace
        for target in targets {
            var defs = Pins.defs(target.id)
            // The pins this space had before any of this, for telling a
            // favourite that is already here from one this import is adding.
            let had = defs
            // The space's own pins, for a browser that keeps them by space;
            // else its profile's favourites, as Arc shows them above it.
            let favourites = (target.profile == profileID ? everySpace : [])
                +
                (target.space?.favorites ?? target.space
                    .flatMap { sidebar.favoritesByProfile[$0.profile] } ?? sidebar.favorites)
            // A favourite whose site is already pinned is the pin you have,
            // however far it has gone from the address it was pinned at: Gmail
            // pinned at mail.google.com answers at mail.google.com/mail/u/0/,
            // and comparing the two as strings brought it in a second time.
            // Only against the pins that were already here: two favourites of
            // Arc's own on one site are two favourites, and stay two.
            for favourite in favourites where !had.contains(where: { Browser.samePin($0, favourite.url) })
                && !defs.contains(where: { $0.home == favourite.url.absoluteString }) {
                let host = favourite.url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
                defs.append(PinDef(
                    id: UUID(),
                    letter: host.first.map { String($0).uppercased() } ?? "•",
                    home: favourite.url.absoluteString,
                    title: favourite.title,
                    name: favourite.name,
                    titled: true
                ))
                pins += 1
                brought.append(favourite.url)
            }
            let pinned = Browser.opened(target.space?.pinned ?? [])
            brought += pinned.map(\.item.url)
            // Arc's pinned list, split the way Arc itself holds it. A page it
            // keeps loose is a page you keep, which is what a row is for, so
            // it comes in as one. A page it filed in a folder stays a tab in a
            // group of that name, because a pin is never in a group and the
            // folder is the thing that would be lost (see #478). With rows off
            // nothing is split: the whole list comes in as tabs, as before.
            // With Pin folders on as well, the folders come too, nested as
            // Arc nests them (see PinTree.fromArc), and every page is a row:
            // nothing is left over for a tab group.
            let folded = prefs.listsPins && prefs.pinFolders
            let filed = folded ? PinTree.fromArc(target.space?.pinned ?? [], into: PinFolders.folders(target.id)) : nil
            let rows: [(item: ArcSidebar.Item, folder: UUID?)] = filed?.pages
                ?? (prefs.listsPins ? pinned.filter { $0.folder == nil }.map { ($0.item, nil) } : [])
            for page in rows where !had.contains(where: { Browser.samePin($0, page.item.url) })
                && !defs.contains(where: { $0.home == page.item.url.absoluteString }) {
                let host = page.item.url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
                defs.append(PinDef(
                    id: UUID(),
                    letter: host.first.map { String($0).uppercased() } ?? "•",
                    home: page.item.url.absoluteString,
                    title: page.item.title,
                    name: page.item.name,
                    listed: true,
                    folder: page.folder,
                    titled: true
                ))
                pins += 1
            }
            if let filed {
                // Before the pins, so the row rebuilt for them finds their folders.
                let before = Set(PinFolders.folders(target.id).map(\.id))
                PinFolders.set(target.id, PinTree.withoutEmpty(filed.folders, keeping: before, pins: defs), from: self)
            }
            Pins.set(target.id, defs, from: self)
            let pages = (folded ? [] : rows.isEmpty ? pinned : pinned.filter { $0.folder != nil })
                + (target.space?.open ?? []).map { ($0.item, $0.group) }
            brought += (target.space?.open ?? []).map(\.item.url)
            if target.profile == profileID {
                pinsChanged(in: target.id)
                added += takeAsleep(pages, into: target.id)
            } else if let owner = Browsers.all.first(where: { $0.profileID == target.profile && $0.usesFiles }) {
                // Another profile's window holds that space's row.
                owner.pinsChanged(in: target.id)
                added += owner.takeAsleep(pages, into: target.id)
            } else {
                added += takeAsleep(pages, into: target.id, files: true)
            }
        }
        // The home there was before, untouched — no pins and no tab but an
        // empty one — is replaced by the spaces that came, as in Arc, rather
        // than left beside them as a "Personal" nobody uses.
        if targets.contains(where: { $0.profile == profileID && $0.id != home }),
           !targets.contains(where: { $0.id == home }),
           isUntouched(home) {
            deleteSpace(home)
        }
        // The spaces that came, made ahead of time as at launch, so a swipe
        // or the map shows their rows at once (idea 1109). Spaces turned on
        // above told the window while the list was still the old one, and
        // with Spaces already on (Set Up Like Arc first) nothing told it at
        // all: they stood empty beside this one until Spaces went off and on.
        if sharesEverySpace {
            var shared = Pins.shared(profileID)
            let had = shared
            for item in sidebar.everySpace where !had.contains(where: { Browser.samePin($0, item.url) })
                && !shared.contains(where: { $0.home == item.url.absoluteString }) {
                let host = item.url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
                shared.append(PinDef(
                    id: UUID(),
                    letter: host.first.map { String($0).uppercased() } ?? "•",
                    home: item.url.absoluteString,
                    title: item.title,
                    name: item.name,
                    titled: true
                ))
                pins += 1
                brought.append(item.url)
            }
            if Pins.setShared(shared, from: self) {
                sharedPinsChanged()
            }
        }
        if prefs.usesSpaces {
            preloadSpaces()
        }
        adoptIcons(for: brought, from: source, profile: profile)
        return (made, pins, added)
    }

    /// A space nothing was put in: no pins, and no tab but an empty one.
    func isUntouched(_ id: UUID) -> Bool {
        guard Pins.defs(id).isEmpty, PinFolders.folders(id).isEmpty else {
            return false
        }
        if let row = id == spaceID ? tabs : parked[id]?.tabs {
            return row.allSatisfy { $0.pin == nil && $0.isBlank && $0.pending == nil }
        }
        return Session.read(space: id).tabs.allSatisfy { $0.pin == nil && ($0.url.isEmpty || $0.url == "about:blank") }
    }

    /// Another browser's open tabs (see ImportSession.swift, and
    /// MozillaSession for Firefox and Zen), from
    /// the snapshot read when the sheet counted them, into this space (a
    /// Zen tab into the space of its space's name, when there is one): its
    /// pinned tabs as pins, the rest asleep at the end of the row, a grouped
    /// tab in the group of that name, made if missing and folded as it was.
    /// Kept whether or not tab groups are turned on, as takeAsleep keeps
    /// Arc's folders. Nothing twice: a page already in the row, or a pin
    /// already there, isn't added again.
    @discardableResult
    func takeSession(_ snapshot: SessionImport.Snapshot, from source: ImportSource? = nil, profile: String? = nil)
        -> (pins: Int, tabs: Int, groups: Int) {
        if privateWindow {
            return Browsers.regularWindow(profile: profileID, foreground: true).takeSession(
                snapshot,
                from: source,
                profile: profile
            )
        }
        let all = snapshot.capped().windows.joined()
        var brought: [URL] = []
        var defs = Pins.defs(spaceID)
        let had = defs
        for page in all where page.pinned && !had.contains(where: { Browser.samePin($0, page.url) })
            && !defs.contains(where: { $0.home == page.url.absoluteString }) {
            let host = page.url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
            defs.append(PinDef(
                id: UUID(),
                letter: host.first.map { String($0).uppercased() } ?? "•",
                home: page.url.absoluteString,
                title: page.title,
                name: nil,
                titled: true
            ))
            brought.append(page.url)
        }
        let pins = defs.count - had.count
        if pins > 0 {
            Pins.set(spaceID, defs, from: self)
            pinsChanged(in: spaceID)
        }
        // A tab open in one of Zen's spaces goes to the space here of that
        // name — the one its spaces import made, or one you already had —
        // asleep at the end of its row; the rest come into this one
        // (idea 1116).
        var elsewhere: [UUID: [SessionImport.Tab]] = [:]
        var order: [UUID] = []
        var here: [SessionImport.Tab] = []
        for page in all where !page.pinned {
            let name = page.space.flatMap { snapshot.spaceNames[$0] }
            let target = name
                .flatMap { name in spaces.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }?.id }
            if let target, target != spaceID {
                if elsewhere[target] == nil {
                    order.append(target)
                }
                elsewhere[target, default: []].append(page)
            } else {
                here.append(page)
            }
        }
        var placed = 0
        for target in order {
            let pages = elsewhere[target] ?? []
            placed += takeAsleep(pages.map { page in
                (ArcSidebar.Item(title: page.title, url: page.url), page.group.flatMap { snapshot.groups[$0]?.title })
            }, into: target)
            brought += pages.map(\.url)
        }
        var seen = Set(tabs.compactMap { ($0.pending ?? $0.address)?.absoluteString })
        let new = here.filter { seen.insert($0.url.absoluteString).inserted }
        var groups = tabGroups
        var made: [SessionImport.Token: UUID] = [:]
        func group(_ token: SessionImport.Token?) -> UUID? {
            guard let token, let found = snapshot.groups[token] else {
                return nil
            }
            if let id = made[token] {
                return id
            }
            let id = groups.first(where: { $0.name == found.title })?.id ?? {
                let fresh = TabGroup(id: UUID(), name: found.title, collapsed: found.collapsed)
                groups.append(fresh)
                return fresh.id
            }()
            made[token] = id
            return id
        }
        tabs += new.map { page in
            let tab = Tab(configuration: Web.configuration(space: spaceID))
            prepare(tab)
            tab.restore(url: page.url, title: page.title)
            tab.groupID = group(page.group)
            return tab
        }
        let newGroups = groups.count - tabGroups.count
        if groups != tabGroups {
            tabGroups = groups
            arrangeGroupedTabs()
        }
        if !new.isEmpty || pins > 0 {
            writeRow(spaceID, session(tabs, active: activeID, groups: tabGroups, splits: splits), now: true)
        }
        brought += new.map(\.url)
        adoptIcons(for: brought, from: source, profile: profile)
        return (pins, new.count + placed, newGroups)
    }

    /// The icons for what Arc's side of the import brought in, from Arc's own
    /// cache, as the bookmarks take theirs (see takeBookmarks). A pin and a
    /// tab read the icon cache as they are made, and these were made a moment
    /// ago, when nothing had been put there for them yet: without this every
    /// one of them wears a letter until its page is opened, which is the only
    /// other way an icon arrives (see Favicons.fetch).
    private func adoptIcons(for urls: [URL], from source: ImportSource?, profile: String?) {
        guard let source, !urls.isEmpty else {
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let icons = source.icons(profile: profile, for: urls)
            guard !icons.isEmpty else {
                return
            }
            Task { @MainActor in
                for (host, data) in icons {
                    await Favicons.shared.adopt(data, for: host)
                }
                // The ones made before the icons arrived, now that they are here.
                for tab in self.tabs + self.parkedTabs where tab.icon == nil {
                    tab.adoptIcon()
                }
                self.objectWillChange.send()
            }
        }
    }

    /// Whether a pin is the one a favourite would make: the same site, and
    /// one address inside the other (mail.google.com and
    /// mail.google.com/mail/u/0/), or failing a site to compare (a file, an
    /// about: page), the same address. github.com/me and github.com/work are
    /// two pins, and stay two. A site is its host without the www. that is
    /// not part of who it is, as a pin's letter already reads it, and its
    /// port: localhost:3000 and localhost:5173 are two sites.
    static func samePin(_ pin: PinDef, _ url: URL) -> Bool {
        guard let home = URL(string: pin.home), let mine = site(of: url), let theirs = site(of: home) else {
            return pin.home == url.absoluteString
        }
        guard mine == theirs else {
            return false
        }
        let a = folder(of: url), b = folder(of: home)
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    private static func site(of url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else {
            return nil
        }
        let name = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return url.port.map { "\(name):\($0)" } ?? name
    }

    /// The path, ending in a slash, so that /me is never taken for the start of /media.
    private static func folder(of url: URL) -> String {
        let path = url.path().lowercased()
        return path.hasSuffix("/") ? path : path + "/"
    }

    /// Arc's pinned list, folders opened out in their order, each page with
    /// the top folder it came from: a tab group's name, when groups are on.
    private static func opened(_ nodes: [ArcSidebar.Node], in folder: String? = nil) -> [(
        item: ArcSidebar.Item,
        folder: String?
    )] {
        nodes.flatMap { node -> [(item: ArcSidebar.Item, folder: String?)] in
            switch node {
            case .item(let item):
                [(item, folder)]
            case .folder(let inner):
                opened(inner.items, in: folder ?? inner.title)
            }
        }
    }

    /// Pages as tabs at the end of a space's row, asleep: the row on
    /// screen, a parked one, or the one saved for a space not brought up.
    /// With tab groups on, a page from one of Arc's folders goes into the
    /// group of that name in the space, made if there is none; with them
    /// off, the folders stay opened out. Groups are never turned on here.
    /// `files`: a space of another profile no window is in, its row written
    /// straight into the profile's session file.
    private func takeAsleep(
        _ items: [(item: ArcSidebar.Item, folder: String?)],
        into space: UUID,
        files: Bool = false
    ) -> Int {
        func asleep(_ item: ArcSidebar.Item) -> Tab {
            let tab = Tab(configuration: Web.configuration(space: space))
            prepare(tab)
            tab.restore(url: item.url, title: item.title, name: item.name)
            return tab
        }
        func fresh(_ have: [String]) -> [(item: ArcSidebar.Item, folder: String?)] {
            var seen = Set(have)
            return items.filter { seen.insert($0.item.url.absoluteString).inserted }
        }
        /// The group a folder's pages go into, by name, made if missing.
        /// Kept whether or not tab groups are turned on, as the session keeps
        /// them (see Session.Shape.groups): a folder Arc had is a name this
        /// import is the only chance to learn, and turning groups on later
        /// finds it waiting rather than gone.
        func group(_ folder: String?, in groups: inout [TabGroup]) -> UUID? {
            guard let folder else {
                return nil
            }
            if let same = groups.first(where: { $0.name == folder }) {
                return same.id
            }
            let made = TabGroup(id: UUID(), name: folder, collapsed: false)
            groups.append(made)
            return made.id
        }
        if files {
            var saved = Session.read(space: space)
            var groups = saved.groups ?? []
            let new = fresh(saved.tabs.map(\.url))
            saved.tabs += new.map { page in
                Session.Entry(
                    url: page.item.url.absoluteString,
                    title: page.item.title,
                    name: page.item.name,
                    groupID: group(page.folder, in: &groups)
                )
            }
            saved.groups = groups
            Session.write(now: true, space: space, saved)
            return new.count
        }
        if space == spaceID {
            let new = fresh(tabs.compactMap { ($0.pending ?? $0.address)?.absoluteString })
            var groups = tabGroups
            tabs += new.map { page in
                let tab = asleep(page.item)
                tab.groupID = group(page.folder, in: &groups)
                return tab
            }
            if groups != tabGroups {
                tabGroups = groups
                arrangeGroupedTabs()
            }
            writeRow(spaceID, session(tabs, active: activeID, groups: tabGroups, splits: splits), now: true)
            return new.count
        }
        // A parked row's groups are the ones saved for it (see allRows).
        var saved = readRow(space)
        var groups = parked[space]?.groups ?? saved.groups ?? []
        if var row = parked[space] {
            let new = fresh(row.tabs.compactMap { ($0.pending ?? $0.address)?.absoluteString })
            row.tabs += new.map { page in
                let tab = asleep(page.item)
                tab.groupID = group(page.folder, in: &groups)
                return tab
            }
            row.groups = groups
            parked[space] = row
            // The tabs with their groups, now: written with the groups
            // alone, the pages lived only in memory until the space was
            // gone to, and a quit before that lost them (idea 1633).
            writeSession(now: true, space: space, row: row)
            return new.count
        }
        let new = fresh(saved.tabs.map(\.url))
        saved.tabs += new.map { page in
            Session.Entry(
                url: page.item.url.absoluteString,
                title: page.item.title,
                name: page.item.name,
                groupID: group(page.folder, in: &groups)
            )
        }
        saved.groups = groups
        writeRow(space, saved, now: true)
        return new.count
    }

    // MARK: - this window's rows, wherever they are kept

    /// A space's row as saved: the session files' for the oldest window,
    /// this window's own record for any other.
    func readRow(_ space: UUID) -> Session.Shape {
        usesFiles ? Session.read(space: space) : (record.rows[space.uuidString] ?? Session.Shape(tabs: [], active: 0))
    }

    func writeRow(_ space: UUID, _ shape: Session.Shape, now: Bool) {
        if usesFiles {
            Session.write(now: now, space: space, shape)
        } else {
            record.rows[space.uuidString] = shape
            if now {
                Browsers.save(now: true)
            } else {
                Browsers.saveSoon()
            }
        }
    }

    /// Every row this window has, by space: the one on screen, the parked
    /// ones, and those saved but not brought up this time. `keeping`, for
    /// a window going away (Windows.retire): each open tab's history too, so
    /// ⇧⌘T brings the window back with Back and Forward where they were.
    func allRows(keeping: Bool = false) -> [String: Session.Shape] {
        var rows: [String: Session.Shape] = [:]
        for space in spaces {
            let saved = readRow(space.id)
            if !saved.tabs.isEmpty {
                rows[space.id.uuidString] = saved
            }
        }
        // Tabs lifted into small windows, as writeSession writes them: in a
        // window after the first, its rows are its record (Windows.save).
        // Not for a window going away (`keeping`): ⇧⌘T bringing it back
        // would bring them twice.
        func aside(_ space: UUID, _ row: [Tab]) -> [Tab] {
            keeping ? [] : lifted(from: space, besides: row)
        }
        rows[spaceID.uuidString] = session(
            tabs,
            active: activeID,
            groups: tabGroups,
            splits: splits,
            keeping: keeping,
            aside: aside(spaceID, tabs)
        )
        for (space, row) in parked {
            rows[space.uuidString] = session(
                row.tabs,
                active: row.active,
                groups: row.groups ?? readRow(space).groups,
                splits: row.splits,
                keeping: keeping,
                aside: aside(space, row.tabs)
            )
        }
        return rows
    }

    /// The oldest window closed: this one is the oldest now, and its rows go
    /// into the session files, every space's — an empty row where it has
    /// none, or the closed window's would come back there.
    func becomePrimary() {
        takeFiles()
        Store.settings.set(spaceID.uuidString, forKey: "space.current")
        // SwiftUI's window, opened next launch, comes back where this one is.
        window?.saveFrame(usingName: Browsers.sceneID)
    }

    /// The oldest window of its profile closed: this one's rows go into the
    /// profile's session files, every space's — an empty row where it has
    /// none, or the closed window's would come back there.
    func takeFiles() {
        guard !usesFiles else {
            return
        }
        let rows = allRows()
        usesFiles = true
        for space in spaces {
            Session.write(now: true, space: space.id, rows[space.id.uuidString] ?? Session.Shape(tabs: [], active: 0))
        }
        record.rows = [:]
    }

    /// The last window of its profile closing, others open: its rows stay
    /// in the profile's files, written now, and nothing it does from here on
    /// touches them — the next window of the profile opens with its tabs.
    func leaveFiles() {
        guard usesFiles else {
            return
        }
        flushSession()
        record.rows = allRows()
        usesFiles = false
    }

    /// Its window closed for good, with others open: every page let go.
    func closeAll() {
        // Before it stops being one of the windows listing the same tabs.
        handOffLivePages()
        retired = true
        stopAwayWatch()
        dozing?.invalidate()
        dozing = nil
        pressure?.cancel()
        pressure = nil
        cancelDisplay()
        cancelCapture()
        for questions in heldDialogs.values {
            questions.forEach { $0.dismiss() }
        }
        heldDialogs = [:]
        dropQuestions()
        if floating != nil {
            land(covering: false)
        }
        if pictured != nil {
            unpicture()
        }
        closeAllPeeks()
        closeSidePanel()
        SidePanelPages.shared.forget(in: self)
        for tab in tabs + parkedTabs {
            tab.close()
        }
        parked = [:]
        splits = []
        tabs = []
    }

    /// `aside`: tabs lifted into small windows, written after the row and
    /// marked as theirs (see dropLifted).
    func session(
        _ tabs: [Tab],
        active id: Tab.ID?,
        groups: [TabGroup]? = nil,
        splits: [TabSplit] = [],
        keeping: Bool = false,
        aside: [Tab] = []
    ) -> Session.Shape {
        var entries: [Session.Entry] = []
        // A row with nothing in front — a space not yet gone to since a fresh
        // start — stays that way in its file, rather than its first tab (a
        // pin) coming to the front next time.
        var active = id == nil ? -1 : 0
        var indices: [Tab.ID: Int] = [:]
        let liftedIDs = Set(aside.map(\.id))
        for tab in tabs + aside {
            guard kept(tab), let url = tab.pending ?? tab.address ?? tab.page?.url else {
                continue
            }
            if tab.id == id {
                active = entries.count
            }
            indices[tab.id] = entries.count
            entries.append(Session.Entry(
                url: url.absoluteString,
                title: tab.title,
                pin: tab.pin,
                name: tab.name,
                home: tab.pin == nil ? nil : tab.home?.absoluteString,
                groupID: tab.groupID,
                pinID: tab.pin == nil ? nil : tab.pinID,
                // A page on screen is being looked at now, not when it was
                // arrived at: quitting on it is leaving it.
                touched: visibleTabIDs.contains(tab.id) ? Date() : tab.touched,
                letGo: tab.pin == nil ? tab.letGo : nil,
                listed: tab.pin != nil && tab.listed ? true : nil,
                muted: tab.muted,
                // Asked for only when the window goes: reading it for every
                // tab at every save would be work for nothing.
                keepsake: keeping ? tab.keepsake.map(Keepsake.init) : nil,
                // Only with Same tabs in every window on: off, the file is
                // what it always was.
                twinID: prefs.mirrorsTabs && twinnable(tab) ? tab.twinID : nil,
                lifted: liftedIDs.contains(tab.id) ? tab.id : nil,
                unseen: tab.pin != nil && !tab.looked && !visibleTabIDs.contains(tab.id) ? true : nil
            ))
        }
        // The tab you were on isn't kept — a private one: the one kept just
        // before it comes back in front, not the first of the row. An empty
        // one stays an empty one, beside the pins (see frontBlank): the tab
        // just before it is the last of the row, often the last page of a
        // folded group, which then came out of its folder in front.
        if let id, let at = tabs.firstIndex(where: { $0.id == id }), indices[id] == nil {
            active = tabs[at].isBlank && !tabs[at].shy ? -1 : max(0, tabs[..<at].filter(kept).count - 1)
        }
        let keptGroups = groups?.filter { group in
            entries.contains { $0.groupID == group.id }
        }
        // The pages of a split that are in the file: an empty page, or a
        // private one, isn't written. Two or more left stay a split, their
        // shares made up between them; one alone comes back as a tab.
        let savedSplits = splits.compactMap { pair -> Session.Split? in
            // The pages not written go as a closed page goes, the others
            // keeping their places and taking its room (TabSplit.remove).
            var kept = pair
            for id in pair.tabs where indices[id] == nil {
                kept.remove(id)
            }
            let places = kept.tabs.compactMap { indices[$0] }
            guard places.count >= 2,
                  places.count == kept.tabs.count,
                  places == Array(places[0]..<places[0] + places.count) else {
                return nil
            }
            return Session.Split(
                tabs: places,
                axis: kept.axis,
                sizes: kept.sizes,
                focused: pair.focused.flatMap { indices[$0] },
                lanes: kept.isFlat ? nil : kept.lanes,
                across: kept.isFlat ? nil : kept.across
            )
        }
        return .init(tabs: entries, active: active, groups: keptGroups, splits: savedSplits)
    }

    /// Whether a tab goes into the session: not a private one or the
    /// bench's, and only a web page, local file or one of Search's own pages.
    /// A sleeping view is blank, so `pending` must win or its page disappears.
    func kept(_ tab: Tab) -> Bool {
        // A tab holding an extension's sign-in answer (Tab.hold) carries its
        // code in the address: that is never written down.
        let url = tab.pending ?? tab.address
        return !tab.shy && !tab.bench && tab.held == nil
            && (url?.scheme?.hasPrefix("http") == true || url?.isFileURL == true || tab.page != nil)
    }

    /// Another space's row. Its groups are the ones in its own file, the
    /// only place a space off screen keeps them: written without them, the
    /// space would lose every group it had.
    func writeSession(now: Bool, space: UUID, row: Parked) {
        let groups = row.groups ?? readRow(space).groups
        writeRow(space, session(
            row.tabs,
            active: row.active,
            groups: groups,
            splits: row.splits,
            aside: lifted(from: space, besides: row.tabs)
        ), now: now)
        twinsSoon()
    }

    /// The session written a moment from now, for other files.
    func writeSessionSoon() {
        rememberSession()
    }

    private func rememberSession() {
        // The other windows hear at once; the file waits a moment.
        twinsSoon()
        guard !remembering else {
            return
        }
        remembering = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else {
                return
            }
            remembering = false
            writeSession()
        }
    }

    /// The app is quitting. Whatever the debounce above was waiting out, it
    /// stops waiting: this writes straight to disk, on the thread asking to
    /// quit, before there is a process left to finish the wait on its behalf.
    ///
    /// Every space this window holds in memory too, not only the one on
    /// screen (idea 1633): a row parked in memory can hold what its file
    /// doesn't yet — open tabs an import put there (takeAsleep), pins that
    /// came from another window — and the next launch reads the file. Never
    /// an empty row over a file that has tabs: a row emptied by hand, or by
    /// tabs closing themselves, was written then (closeParked), so an empty
    /// one here is one that was never read, not tabs you closed.
    func flushSession() {
        writeSession(now: true)
        guard regularWindow, !retired else {
            return
        }
        for (space, row) in parked where space != spaceID {
            if !row.tabs.contains(where: kept), !readRow(space).tabs.isEmpty {
                continue
            }
            writeSession(now: true, space: space, row: row)
        }
    }

    // MARK: - tabs

    /// A pin can be split with: its page goes into the pair as a tab of its
    /// own, and the pin stays where it is (see splittable).
    func canSplit(_ first: Tab, with second: Tab) -> Bool {
        prefs.splitView && first.id != second.id && !first.bench && !second.bench
            && first.shy == second.shy
            && tabs.contains(where: { $0.id == first.id })
            && tabs.contains(where: { $0.id == second.id })
    }

    /// The splits as they were before a move, put back by ⌘Z (see
    /// MoveUndo.undoMove). The property itself is private to this file, so
    /// its extension in MovePicked.swift asks here.
    func restoreSplits(_ saved: [TabSplit]) {
        splits = saved
    }

    /// Whether `tab` can go beside `target` on screen: into the split
    /// `target` is in, while it has room, or as a pair with it. Moving
    /// within its own split is always room enough.
    func canJoin(_ tab: Tab, beside target: Tab) -> Bool {
        guard canSplit(tab, with: target) else {
            return false
        }
        guard let there = split(for: target) else {
            return true
        }
        return there.contains(tab.id) || !there.isFull
    }

    /// Zen's rule for pins: a pin never goes into a pair — it keeps its
    /// place among the pins, in every window (Pins.swift) — but its page
    /// does, as a tab of its own beside the other page. Anything else is
    /// itself. The page that goes is the one the pin had, as it is: a copy
    /// loaded from its address lost what was typed into it, how far it
    /// was scrolled and whatever a web app keeps only in the page (#1573).
    /// The pin gets a fresh tab, asleep at the page it was pinned at, as
    /// ⌘-click on a pin that has wandered gives it one (handOverPin); a
    /// pin of a pinned split keeps its place in that split with it.
    /// `bothPins`: the pair is of two pins, which stay pins as one pinned
    /// split (see pair).
    private func splittable(_ tab: Tab, bothPins: Bool = false) -> Tab {
        guard !bothPins,
              tab.pin != nil,
              let home = tab.home ?? tab.address,
              let fresh = handOverPin(tab, home: home, at: tabs.count) else {
            return tab
        }
        fresh.restore(
            url: home,
            title: fresh.pinTitle ?? (Browser.samePage(home, tab.address) ? tab.title : ""),
            name: fresh.name
        )
        replaceSplitMember(tab.id, with: fresh.id)
        return tab
    }

    /// `dragged` beside `target`, on its left or right. With `target`
    /// already in a split that has room, `dragged` joins it there and the
    /// pages are made even; alone, the two make a pair. `joining` false
    /// takes `target` out of its split first, for a pair of exactly these
    /// two (see pairPickedTabs). `dragged` leaves any split it was in.
    func pair(_ dragged: Tab, with target: Tab, onLeft: Bool, joining: Bool = true) {
        pair(dragged, with: target, on: onLeft ? .left : .right, joining: joining)
    }

    /// `dragged` on `edge` of `target`, as Arc lays a tab let go on a
    /// page's side: left or right of it side by side, above or below it
    /// stacked (TabSplit.insert(_:beside:on:)). The rest as `pair` above.
    /// `whole`: on that edge of the whole split `target` is in, not of the
    /// page alone (see dropsOnWholeSplit). One step for ⌘Z, as a move is.
    func pair(_ dragged: Tab, with target: Tab, on edge: TabSplit.Edge, joining: Bool = true, whole: Bool = false) {
        undoableMove(.split) {
            pairNow(dragged, with: target, on: edge, joining: joining, whole: whole)
        }
    }

    private func pairNow(
        _ dragged: Tab,
        with target: Tab,
        on edge: TabSplit.Edge,
        joining: Bool,
        whole: Bool
    ) {
        let onLeft = edge.before
        guard joining ? canJoin(dragged, beside: target) : canSplit(dragged, with: target) else {
            return
        }
        if whole, let there = split(for: target), !there.contains(dragged.id), !there.takesWhole(edge) {
            return
        }
        if floating == dragged.id || floating == target.id {
            land()
        }
        // Two unshared pins paired together stay pins, as one pinned split
        // (always rows, since a square has room for one page). A pin paired
        // with anything else sends its page into the pair as a tab of its
        // own, and starts again at home (see splittable).
        let bothPins = dragged.pin != nil && target.pin != nil
            && !dragged.everywhere && !target.everywhere
        let dragged = splittable(dragged, bothPins: bothPins)
        let target = splittable(target, bothPins: bothPins)
        // One pinned split, one kind: a square, or with the rows on, rows.
        if bothPins, dragged.listed != target.listed {
            setListed(dragged, target.listed)
        }
        leaveSplit(dragged)
        if !joining {
            leaveSplit(target)
        }
        let oldGroup = dragged.groupID
        dragged.groupID = target.groupID
        var row = tabs.filter { $0.id != dragged.id }
        guard let index = row.firstIndex(where: { $0.id == target.id }) else {
            return
        }
        row.insert(dragged, at: onLeft ? index : index + 1)
        let members: [Tab.ID]
        if let at = splits.firstIndex(where: { $0.contains(target.id) }) {
            if whole {
                splits[at].insert(dragged.id, onWhole: edge)
            } else {
                splits[at].insert(dragged.id, beside: target.id, on: edge)
            }
            splits[at].focused = dragged.id
            members = splits[at].tabs
            // In the row, the pages stand in the split's order, lane by lane.
            row = Browser.aligned(row, to: splits[at])
        } else {
            let left = onLeft ? dragged : target
            let right = onLeft ? target : dragged
            splits.append(TabSplit(
                tabs: [left.id, right.id],
                axis: edge.across ? .horizontal : .vertical,
                focused: dragged.id
            ))
            members = [left.id, right.id]
        }
        tabs = row
        removeEmptyGroup(oldGroup)
        focusPane(dragged)
        for pane in tabs where members.contains(pane.id) && !pane.isBlank {
            if !pane.wake() {
                pane.revive()
            }
        }
        rememberSession()
    }

    /// A whole split carried onto a page (or a page of another split), as
    /// one: the two made one split, the carried one on `edge` of what is on
    /// screen, each keeping its own layout as far as one split can hold
    /// both (TabSplit.combine). Nil when they can't: more than four pages,
    /// a pin, a private tab beside an ordinary one, or a layout three deep.
    func groupDrop(_ source: Tab, onto target: Tab, on edge: TabSplit.Edge) -> TabSplit? {
        guard let carried = split(for: source), !carried.contains(target.id) else {
            return nil
        }
        let there = split(for: target) ?? TabSplit(tabs: [target.id])
        let pages = (carried.tabs + there.tabs).compactMap { id in tabs.first { $0.id == id } }
        guard pages.count == carried.tabs.count + there.tabs.count,
              pages.allSatisfy({ $0.pin == nil && !$0.bench && $0.shy == source.shy }) else {
            return nil
        }
        return TabSplit.combine(there, carried, on: edge)
    }

    /// The sides of `target` (or of its whole split) a carried split can go.
    func groupDropSides(_ source: Tab, onto target: Tab) -> Set<TabSplit.Edge> {
        Set(TabSplit.Edge.allCases.filter { groupDrop(source, onto: target, on: $0) != nil })
    }

    /// Let go (see groupDrop): the two splits one, where the page let go on
    /// stands in the row, the carried one's pages focused.
    func dropGroup(_ source: Tab, onto target: Tab, on edge: TabSplit.Edge) {
        guard prefs.splitView,
              var made = groupDrop(source, onto: target, on: edge),
              let carried = split(for: source) else {
            return
        }
        if let floating, made.contains(floating) {
            land()
        }
        let there = split(for: target)
        made.focused = source.id
        let group = target.groupID
        var oldGroups = Set<UUID>()
        for tab in tabs where carried.contains(tab.id) {
            if let old = tab.groupID, old != group {
                oldGroups.insert(old)
            }
            tab.groupID = group
        }
        splits.removeAll { $0.id == carried.id || $0.id == there?.id }
        let kept = TabSplit(
            id: there?.id ?? UUID(),
            tabs: made.tabs,
            axis: made.axis,
            sizes: made.sizes,
            focused: made.focused,
            lanes: made.lanes,
            across: made.across
        )
        splits.append(kept)
        // In the row, all of them where the page let go on stood.
        var row = tabs.filter { !carried.contains($0.id) }
        if let at = row.firstIndex(where: { kept.contains($0.id) }) {
            row.insert(contentsOf: tabs.filter { carried.contains($0.id) }, at: at)
        }
        tabs = Browser.aligned(row, to: kept)
        for old in oldGroups {
            removeEmptyGroup(old)
        }
        focusPane(source)
        for pane in tabs where kept.contains(pane.id) && !pane.isBlank {
            if !pane.wake() {
                pane.revive()
            }
        }
        rememberSession()
    }

    /// A tab carried onto a page of a split it isn't in goes on an edge of
    /// the whole split, as one place, rather than into the page under the
    /// hand. Moved within its own split, it goes beside that page.
    func dropsOnWholeSplit(_ dragged: Tab, onto target: Tab) -> Bool {
        split(for: target).map { !$0.contains(dragged.id) } ?? false
    }

    /// `row` with a split's pages, next to each other where its first was,
    /// in the split's own order.
    static func aligned(_ row: [Tab], to pair: TabSplit) -> [Tab] {
        let members = pair.tabs.compactMap { id in row.first { $0.id == id } }
        guard members.count == pair.tabs.count,
              let start = row.firstIndex(where: { pair.contains($0.id) }) else {
            return row
        }
        var rest = row.filter { !pair.contains($0.id) }
        rest.insert(contentsOf: members, at: min(start, rest.count))
        return rest
    }

    /// ⌥⌘N, and Tabs › Split Current Page: on one page, an empty page
    /// beside it (or the two tabs picked, side by side); on a pair, the
    /// pair taken apart, both pages staying as tabs. The key that made the
    /// split puts it away, as ⌘T, ⌘L and ⌘K each put away what they raised
    /// (#912). It used to go to the right-hand page, which ⌃⌘→ already does.
    func splitKey() {
        if pickedSplit == nil, activeSplit != nil, let tab = active {
            return detachSplit(tab)
        }
        startSplit()
    }

    func startSplit() {
        // Two to four tabs picked in the column: those side by side.
        if pickedSplit != nil {
            return pairPickedTabs()
        }
        guard prefs.splitView, let shown = active, !shown.bench else {
            return
        }
        if let pair = activeSplit {
            if let right = tabs.first(where: { $0.id == pair.right }) {
                focusPane(right)
            }
            return
        }
        if floating == shown.id {
            land()
        }
        let current = splittable(shown)
        let right = Tab(
            shy: current.shy,
            configuration: current.shy ? Web.configuration(shy: true, space: spaceID, store: current.store)
                : Web.configuration(space: spaceID)
        )
        prepare(right)
        right.groupID = current.groupID
        guard let index = tabs.firstIndex(where: { $0.id == current.id }) else {
            return
        }
        splits.append(TabSplit(tabs: [current.id, right.id], focused: right.id))
        tabs.insert(right, at: index + 1)
        focusPane(right)
        editing = true
        typed = ""
        focusRequest += 1
        rememberSession()
    }

    /// Tabs › Add Page to Split View: with a split on screen that has
    /// room, an empty page beside the one with the keys, to its right, as
    /// ⌥⌘N puts one beside a page alone.
    func addPaneToSplit() {
        guard prefs.splitView, let pair = activeSplit, !pair.isFull, let shown = active, !shown.bench else {
            return
        }
        let right = Tab(
            shy: shown.shy,
            configuration: shown.shy ? Web.configuration(shy: true, space: spaceID, store: shown.store)
                : Web.configuration(space: spaceID)
        )
        prepare(right)
        right.groupID = shown.groupID
        guard let index = tabs.firstIndex(where: { $0.id == shown.id }),
              let at = splits.firstIndex(where: { $0.id == pair.id }) else {
            return
        }
        splits[at].insert(right.id, beside: shown.id)
        splits[at].focused = right.id
        tabs.insert(right, at: index + 1)
        focusPane(right)
        editing = true
        typed = ""
        focusRequest += 1
        rememberSession()
    }

    /// Add Page to Split View's key, when given one (#2182): on a split
    /// with room, a page more; on a page alone, or tabs picked, a split as
    /// ⌥⌘N starts one. A full split, or a split of the picked tabs' own,
    /// is left as it is: never taken apart.
    func addPaneKey() {
        if pickedSplit == nil, activeSplit != nil {
            return addPaneToSplit()
        }
        startSplit()
    }

    /// Whether Add Page to Split View has somewhere to add one.
    var canAddPane: Bool {
        guard let pair = activeSplit, let shown = active else {
            return false
        }
        return !pair.isFull && !shown.bench
    }

    /// The whole split taken apart: every page stays, as a tab of its own.
    func detachSplit(_ tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else {
            return
        }
        splits.remove(at: index)
        rememberSession()
    }

    /// One page out of its split, the others staying together; a split
    /// left with one page is no split, and that page is a tab again. Of a
    /// pair, the same as taking it apart.
    func leaveSplit(_ tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else {
            return
        }
        var rest = splits[index]
        if rest.remove(tab.id) {
            if rest.focused == nil, let id = activeID, rest.contains(id) {
                rest.focused = id
            }
            splits[index] = rest
        } else {
            splits.remove(at: index)
        }
        rememberSession()
    }

    /// Once a drag of the divider is over, or once an arrow key moved it:
    /// the drag itself is followed by the stage alone (see PaneStage).
    func setSplitFraction(_ id: UUID, fraction: Double) {
        guard fraction.isFinite else {
            return
        }
        setSplitSizes(id, [fraction, 1 - fraction])
    }

    /// Each lane's share at once (each page's, for pages side by side; two
    /// as a fraction), and with pages stacked, each page's share of its
    /// lane (TabSplit.across). One step for ⌘Z: the sizes it had before.
    func setSplitSizes(_ id: UUID, _ sizes: [Double], across: [Double]? = nil) {
        guard let index = splits.firstIndex(where: { $0.id == id }),
              sizes.count == splits[index].lanes.count,
              sizes.allSatisfy(\.isFinite) else {
            return
        }
        let sizes = TabSplit.clamp(sizes)
        var next = splits[index]
        next.sizes = sizes
        if let across, across.count == next.tabs.count, across.allSatisfy(\.isFinite) {
            for lane in next.lanes.indices {
                let range = next.places(inLane: lane)
                for (i, share) in zip(range, TabSplit.clamp(Array(across[range]))) {
                    next.across[i] = share
                }
            }
        }
        guard splits[index] != next else {
            return
        }
        undoableMove(.resize) { splits[index] = next }
        rememberSession()
    }

    func focusPane(_ tab: Tab) {
        guard tabs.contains(where: { $0.id == tab.id }) else {
            return
        }
        if let pair = split(for: tab), activeSplit?.id == pair.id {
            guard activeID != tab.id else {
                return
            }
            // Both pages of the pair are on screen: a peek that stays with
            // its tab stays over either.
            if peekTab != nil, !prefs.peekStays {
                closePeek()
            }
            // Find stays open with what it was looking for, and looks in
            // this page instead (see activeID).
            cancelTabEdit()
            summoning = false
            suggesting = nil
            looked = nil
            editing = false
            typed = tab.isBlank ? tab.draft : ""
            activeID = tab.id
            tab.touch()
            if tab.isBlank {
                focusRequest += 1
            }
            rememberSession()
        } else {
            select(tab)
        }
    }

    /// An extension asking for a tab to be the one in front. A page of the
    /// pair on screen is in view already: the keys stay where they are, so
    /// an extension can't move typing from one page to the other.
    func activateForExtension(_ tab: Tab) {
        if let pair = activeSplit, pair.contains(tab.id) {
            return
        }
        select(tab)
    }

    /// ⌃⌘← and ⌃⌘→: the page next to it on that side, none past the ends.
    /// Of two, the page on that side.
    func focusPane(onLeft: Bool) {
        guard let pair = activeSplit, let id = activeID, let at = pair.tabs.firstIndex(of: id) else {
            return
        }
        let next = min(max(0, at + (onLeft ? -1 : 1)), pair.tabs.count - 1)
        guard let tab = tabs.first(where: { $0.id == pair.tabs[next] }) else {
            return
        }
        focusPane(tab)
    }

    /// ⌥-click on a tab, in the column, across the top or on a pin (#939):
    /// that tab beside the page on screen, as its menu's Open in Split View
    /// does, with no setting, since nothing else answers a modifier click
    /// on a tab. On the page on screen alone, an empty page beside it, as
    /// ⌥⌘N. On a half of the pair on screen, that half out of the pair and
    /// the other page left on screen, as Zen's Alt-click takes a tab out.
    /// A tab that can't go beside it (a private tab beside one that isn't,
    /// the bench's) is chosen as a plain click chooses it.
    func optionClick(_ tab: Tab) {
        clearTabSelection()
        guard prefs.splitView, let current = active, tabs.contains(where: { $0.id == tab.id }) else {
            return select(
                tab,
                taking: true
            )
        }
        if let pair = activeSplit, pair.contains(tab.id) {
            let other = pair.partner(of: tab.id).flatMap { id in tabs.first { $0.id == id } }
            leaveSplit(tab)
            if let other {
                select(other)
            }
            return
        }
        guard tab.id == current.id || canJoin(tab, beside: current) else {
            return select(tab, taking: true)
        }
        openInSplit(tab)
    }

    /// A tab's menu › Open in Split View: that tab beside the page on
    /// screen. Asked of the page on screen itself, an empty page beside it.
    func openInSplit(_ tab: Tab) {
        guard prefs.splitView, let current = active else {
            return
        }
        if tab.id == current.id {
            return startSplit()
        }
        guard split(for: tab)?.contains(current.id) != true else {
            return focusPane(tab)
        }
        guard canJoin(tab, beside: current) else {
            return
        }
        pair(tab, with: current, onLeft: false)
    }

    /// The tabs picked in the column (⌘- or ⇧-click) that are shown, in the
    /// column's order.
    var pickedTabs: [Tab] {
        selectableTabs.filter { selectedTabIDs.contains($0.id) }
    }

    /// What Tab › Pin Tab and Pin Tab as Row (and their keys) pin: the tab
    /// in front, or, when it is one of several picked tabs that can all be
    /// pinned, every one of them, as their right-click menu does (#1692).
    func pinTargets() -> [Tab] {
        guard let tab = active else {
            return []
        }
        guard tab.pin == nil, isPickedAmongOthers(tab) else {
            return [tab]
        }
        let picked = pickedTabs
        return picked.allSatisfy({ $0.pin == nil && $0.isWeb && !$0.shy }) ? picked : [tab]
    }

    /// One of several picked: a press on it waits for the release, as a
    /// click, rather than bringing it forward as the button goes down (see
    /// TabPress), which would drop the others before the drag could take them.
    func isPickedAmongOthers(_ tab: Tab) -> Bool {
        selectedTabIDs.contains(tab.id) && visibleSelectedTabCount > 1
    }

    /// What a drag carries: the tab and its pair, or, when it is one of
    /// several picked, every picked tab of its kind with their pairs, in the
    /// row's order. A pin carried leaves the picked tabs where they are, and
    /// a tab leaves the pins; the picked pins of the other shape (square or
    /// row) stay too, as the shapes don't mix (see joins).
    func carried(with tab: Tab) -> [Tab] {
        let picked = pickedTabs
        guard picked.count > 1, picked.contains(where: { $0.id == tab.id }) else {
            return split(for: tab).map { pair in tabs.filter { pair.contains($0.id) } } ?? [tab]
        }
        let ids = Set(
            picked.filter { $0.pin == nil ? tab.pin == nil : tab.pin != nil && $0.listed == tab.listed }
                .flatMap { split(for: $0)?.tabs ?? [$0.id] }
        )
        return tabs.filter { ids.contains($0.id) }
    }

    /// The tabs picked are already the pages of one split, all of them.
    var pickedTabsArePaired: Bool {
        let picked = pickedTabs
        guard picked.count >= 2, let pair = split(for: picked[0]) else {
            return false
        }
        return picked.allSatisfy { pair.contains($0.id) }
    }

    /// Two to four tabs picked that can go side by side: what Open 2 Tabs
    /// (3, 4) in Split View and ⌥⌘N put together. More than a split holds
    /// can't be, so the menu's item is off then and ⌥⌘N does what it does
    /// without a selection.
    var pickedSplit: [Tab]? {
        let picked = pickedTabs
        guard prefs.splitView,
              (2...TabSplit.most).contains(picked.count),
              !pickedTabsArePaired,
              picked.dropFirst().allSatisfy({ canSplit($0, with: picked[0]) }) else {
            return nil
        }
        return picked
    }

    /// Exactly two picked, of `pickedSplit`.
    var pickedPair: (left: Tab, right: Tab)? {
        guard let picked = pickedSplit, picked.count == 2 else {
            return nil
        }
        return (picked[0], picked[1])
    }

    /// The two picked tabs side by side, the first in the column on the
    /// left. Both keep their pages (nothing loads again); either one in
    /// another pair leaves it first, as a drag onto a page's edge does; a
    /// pin stays a pin and its page goes in as a tab (see splittable). The
    /// pair lands where the left one was — where the right one was when the
    /// left is a pin — and the tab asked from has the keys. The selection
    /// is done with.
    func pairPickedTabs(focus asked: Tab? = nil) {
        guard let picked = pickedSplit else {
            return
        }
        undoableMove(.split) {
            let (left, right) = (picked[0], picked[1])
            clearTabSelection()
            if left.pin != nil && right.pin == nil {
                pair(left, with: right, onLeft: true, joining: false)
            } else {
                pair(right, with: left, onLeft: false, joining: false)
            }
            // The third and fourth after them, in the column's order, each
            // beside the last page of the split (a pin as its page, let go of).
            for tab in picked.dropFirst(2) {
                guard let made = split(for: right) ?? split(for: left),
                      let last = tabs.first(where: { $0.id == made.right }) else {
                    break
                }
                pair(tab, with: last, onLeft: false)
            }
            if let asked, let made = split(for: asked), activeSplit?.id == made.id {
                focusPane(asked)
            }
        }
    }

    /// The divider's menu › Swap Pages.
    /// Of three or four, the order turned round.
    func swapSplit() {
        guard let pair = activeSplit, let index = splits.firstIndex(where: { $0.id == pair.id }) else {
            return
        }
        let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
        guard members.count == pair.tabs.count,
              let start = tabs.firstIndex(where: { $0.id == pair.left }) else {
            return
        }
        splits[index].reverse()
        var row = tabs.filter { !pair.contains($0.id) }
        row.insert(contentsOf: members.reversed(), at: min(start, row.count))
        tabs = row
        rememberSession()
    }

    /// A page one place left or right in its split, its share going with
    /// it (SplitControls.swift). Of a pair, the same as Swap Pages; of three
    /// or four, only it and its neighbour change places. The column follows,
    /// as it does a swap.
    func moveInSplit(_ tab: Tab, by step: Int) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else {
            return
        }
        var pair = splits[index]
        guard let at = pair.tabs.firstIndex(of: tab.id), pair.tabs.indices.contains(at + step) else {
            return
        }
        let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
        guard members.count == pair.tabs.count,
              let start = tabs.firstIndex(where: { pair.contains($0.id) }) else {
            return
        }
        pair.tabs.swapAt(at, at + step)
        // Side by side, its share goes with it; stacked, the places keep
        // theirs and the pages change places in them.
        if pair.isFlat, pair.sizes.indices.contains(at), pair.sizes.indices.contains(at + step) {
            pair.sizes.swapAt(
                at,
                at + step
            )
        }
        splits[index] = pair
        let moved = pair.tabs.compactMap { id in members.first { $0.id == id } }
        var row = tabs.filter { !pair.contains($0.id) }
        row.insert(contentsOf: moved, at: min(start, row.count))
        tabs = row
        rememberSession()
    }

    /// The divider's menu › Even Out, or a double-click on it. One step for
    /// ⌘Z, as a divider dragged.
    func evenSplit() {
        guard let pair = activeSplit, let index = splits.firstIndex(where: { $0.id == pair.id }) else {
            return
        }
        var even = pair
        even.makeEven()
        guard even != pair else {
            return
        }
        undoableMove(.resize) { splits[index] = even }
        rememberSession()
    }

    /// The divider's menu › Close Both. Remembered as one, as Close Tabs
    /// Below is, so one ⇧⌘T brings both back as the pair they were (see
    /// reopen(batch:)); closed one by one, ⇧⌘T brought back one page alone,
    /// and a second the other, apart.
    func closeSplit() {
        guard let pair = activeSplit else {
            return
        }
        let members = pair.tabs.compactMap { id in tabs.first { $0.id == id } }
        closingTogether(.tabs) { _ in
            for tab in members {
                close(tab)
            }
        }
    }

    /// An empty page of a pair given an open tab: the tab takes its place,
    /// and the empty one goes. Chosen from the list the empty page shows.
    func fill(_ blank: Tab, with tab: Tab) {
        guard let pair = split(for: blank),
              blank.isBlank,
              tab.id != blank.id,
              !pair.contains(tab.id),
              !tab.bench,
              tab.shy == blank.shy,
              let at = tabs.firstIndex(where: { $0.id == blank.id }) else {
            return
        }
        let tab = splittable(tab)
        leaveSplit(tab)
        let oldGroup = tab.groupID
        tab.groupID = blank.groupID
        var row = tabs.filter { $0.id != tab.id }
        let place = row.firstIndex(where: { $0.id == blank.id }) ?? min(at, row.count)
        row[place] = tab
        replaceSplitMember(blank.id, with: tab.id)
        tabs = row
        removeEmptyGroup(oldGroup)
        blank.close()
        activeID = tab.id
        editing = false
        typed = ""
        if !tab.wake() {
            tab.revive()
        }
        rememberSession()
    }

    /// The next page, round from the last to the first: of two, the other.
    func focusOtherPane() {
        guard let pair = activeSplit,
              let id = activeID,
              let at = pair.tabs.firstIndex(of: id),
              let other = tabs.first(where: { $0.id == pair.tabs[(at + 1) % pair.tabs.count] }) else {
            return
        }
        focusPane(other)
    }

    func moveDisplayedTab(_ tab: Tab, to index: Int) {
        let shown = displayedTabs
        guard shown.indices.contains(index),
              let representative = split(for: tab)?.left ?? (tabs.contains(where: { $0.id == tab.id }) ? tab.id : nil),
              let from = shown.firstIndex(where: { $0.id == representative }),
              from != index else {
            return
        }
        let moving = carried(with: tab)
        let ids = Set(moving.map(\.id))
        // The block lands beside the tab nearest the drop that stays put:
        // with several picked, the place dropped on may be one of their own.
        let passed = from < index ? Array(shown[(from + 1)...index].reversed()) : Array(shown[index..<from])
        guard let anchor = passed.first(where: { !ids.contains($0.id) }),
              moving.allSatisfy({ ($0.pin == nil) == (anchor.pin == nil) }),
              joins(tab, kindOf: anchor) else {
            return
        }
        var row = tabs.filter { !ids.contains($0.id) }
        guard let target = row.firstIndex(where: { $0.id == anchor.id }) else {
            return
        }
        let targetSize = split(for: anchor)?.tabs.count ?? 1
        row.insert(contentsOf: moving, at: from < index ? target + targetSize : target)
        // Picked tabs from other groups join the carried tab's, or setting
        // the row would put each back in its own (see arrangeGroupedTabs).
        let regrouped = prefs.usesTabGroups && tab.pin == nil
        let previous = regrouped ? Set(moving.compactMap(\.groupID)) : []
        if regrouped {
            for member in moving {
                member.groupID = tab.groupID
            }
        }
        tabs = row
        for id in previous where id != tab.groupID {
            removeEmptyGroup(id)
        }
        rememberSession()
    }

    /// Whether a pin carried onto another may land there. With the rows
    /// shown, a square goes among squares and a row among rows; the menu
    /// moves one between them. With them off every pin is drawn a square,
    /// so one carried across the hidden line becomes the kind it landed
    /// among, which keeps the squares ahead of the rows (see settlePin).
    private func joins(_ tab: Tab, kindOf anchor: Tab) -> Bool {
        guard tab.pin != nil, anchor.pin != nil, tab.listed != anchor.listed else {
            return true
        }
        if prefs.showsPinRows {
            return false
        }
        // A split pinned whole stays the kind it is, all its pages together.
        if pinnedPair(of: tab) != nil || pinnedPair(of: anchor) != nil {
            return false
        }
        tab.listed = anchor.listed
        return true
    }

    func dropTabIntoStrip(_ tab: Tab, before target: Tab?) {
        guard let sourceIndex = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        if let target {
            guard target.id != tab.id,
                  let targetIndex = tabs.firstIndex(where: { $0.id == target.id }),
                  split(for: tab)?.contains(target.id) != true,
                  (tab.pin == nil) == (target.pin == nil),
                  joins(tab, kindOf: target) else {
                return
            }
            let targetStart = split(for: target)
                .flatMap { pair in tabs.firstIndex { $0.id == pair.left } } ?? targetIndex
            leaveSplit(tab)
            let previousGroup = tab.groupID
            tab.groupID = target.groupID
            var row = tabs.filter { $0.id != tab.id }
            row.insert(tab, at: sourceIndex < targetStart ? targetStart - 1 : targetStart)
            tabs = row
            removeEmptyGroup(previousGroup)
        } else {
            leaveSplit(tab)
            var row = tabs
            row.remove(at: sourceIndex)
            row.insert(
                tab,
                at: tab.pin == nil ? row.count : row.filter { $0.pin != nil && (tab.listed || !$0.listed) }.count
            )
            tabs = row
        }
        rememberSession()
    }

    /// ⌘T, the + button and the menu. With the floating field turned on and
    /// a page in front, the field comes up over that page instead of a blank
    /// tab: the tab is made by Return, not by asking for one. Anywhere else
    /// — a blank tab already in front, an extension's new tab page you
    /// chose, or one still to be asked about, whose page needs the tab to
    /// show in — it is an ordinary new tab. From a private tab the field
    /// still comes up for one to be asked about: a private new tab never
    /// asks.
    ///
    /// With Settings › Tabs › New tabs are private, a new tab asked for by
    /// hand is private: ⌘T and the + buttons come here, a double-click on
    /// the row and the command list go to newTabByHand(), ⌘N to
    /// Browsers.newWindow(). New Tab in Group passes `mayBePrivate: false`,
    /// as a private tab can't be in a group. newTab() itself stays regular:
    /// it also makes the blank left when a window's last tab closes.
    func launch(mayBePrivate: Bool = true) {
        // The floating field's Return would open a regular tab, so from a
        // regular tab ⌘T opens a private one straight away.
        if mayBePrivate, prefs.newTabsArePrivate, !launching, active?.shy != true {
            launchPrivate()
            return
        }
        comeBackIfShut()
        // Again while it is up: put away, as the key that raised it, the way
        // Spotlight's does. What was typed waits for the next ⌘T (see
        // dismiss()). It used to stay up with what was typed cleared.
        if launching {
            putAway()
            return
        }
        guard prefs.floatingNewTab, let tab = active, !tab.isBlank, !peekInFront else {
            newTab()
            return
        }
        if #available(macOS 15.4, *),
           Extensions.of(profileID)
               .newTabPage != nil || (!tab.shy && Extensions.of(profileID).newTabUnaskedAsker != nil) {
            newTab()
            return
        }
        // From ⌘K or ⌘L the words already typed come along, only where they
        // go changes; or else the words a ⌘T put away was left with, selected
        // whole when the field takes the keys, so typing over them costs nothing.
        let words = wordsToCarry ?? launchDraft
        launchDraft = ""
        // Over the page, even from the address line's field (#1374).
        inlineEdit = false
        reviewing = false
        cancelTabEdit()
        summoning = false
        siteChip = nil
        editing = true
        launching = true
        // After launching, so the list it works out is ⌘T's (see guess()).
        typed = words
        focusRequest += 1
    }

    /// ⌘T from a regular tab with New tabs are private: a private tab, in
    /// this window or the private one.
    private func launchPrivate() {
        // Words typed into ⌘K or ⌘L move to the new tab, as they would into
        // ⌘T's floating field.
        let words = wordsToCarry ?? launchDraft
        launchDraft = ""
        if summoning || editing, active?.isBlank == false {
            putAway()
        }
        // An empty regular tab in front is replaced, not kept beside the
        // private one: ⌘T never leaves two empty tabs.
        let emptyInFront = active.flatMap { isIdleBlank($0) ? $0 : nil }
        let tab = newShyTab()
        let holder = tabs.contains { $0.id == tab.id } ? self : Browsers.holding(tab)
        if let emptyInFront, holder === self, emptyInFront.id != tab.id {
            close(emptyInFront)
        }
        if !words.isEmpty, let holder {
            holder.typed = words
            tab.draft = words
        }
    }

    /// What was typed into ⌘T's field when it was put away without opening
    /// anything: Escape, a click outside, ⌘W or ⌘T again.
    private var launchDraft = ""

    /// The words in the field now up, for another of its keys to carry on
    /// with: ⌘T, ⌘L and ⌘K change where Return goes, not what was typed.
    /// Never the page's own address, which ⌘L put there and nobody typed.
    private var wordsToCarry: String? {
        guard fieldShowing,
              !typed.trimmingCharacters(in: .whitespaces).isEmpty,
              summoning || launching || typed != shownAddress(inPeek: editingPeek)
        else {
            return nil
        }
        return typed
    }

    /// The address ⌘L brings up. Never a name and password written into it:
    /// they would be on screen, and in whatever you copy from there.
    private func addressForField(inPeek: Bool) -> URL? {
        let url = inPeek ? peekTab?.shownURL : active?.shownURL
        return url.flatMap(Address.withoutCredentials)
    }

    private func shownAddress(inPeek: Bool) -> String {
        addressForField(inPeek: inPeek).map { Address.displayed($0) } ?? ""
    }

    func copiedFieldAddress(_ text: String, selection: NSRange) -> String? {
        guard editing,
              !launching,
              !summoning,
              selection.location == 0,
              selection.length == text.utf16.count,
              let page = addressForField(inPeek: editingPeek),
              text != page.absoluteString,
              text == Address.displayed(page)
        else {
            return nil
        }
        return page.absoluteString
    }

    /// The field raised over a page put away whole, whichever key raised
    /// it, by that key pressed again. A blank tab's field is the tab, and
    /// stays.
    private func putAway() {
        if launching {
            dismiss()
            return
        }
        summoning = false
        cycling = false
        guard active?.isBlank == false else {
            return
        }
        editing = false
        typed = ""
    }

    @discardableResult
    func newTab() -> Tab {
        if websitePopup {
            return active?.shy == true ? tabDestination.newShyTab() : tabDestination.newTab()
        }
        // On a private tab, a new one is private too: ⌘T from a page that
        // keeps nothing and landing on one that keeps everything is how a
        // private search ends up in the history.
        if privateWindow || active?.shy == true {
            return newShyTab()
        }
        // An extension's new tab page, if one asked and you said yes. One
        // added since that also asks is still asked, over the page it would
        // take the place of: which one has new tabs stays yours to say.
        if #available(macOS 15.4, *), let page = Extensions.of(profileID).newTabPage {
            let tab = open(page, foreground: true)
            summoning = false
            // The keys go to the address field, empty, over the extension's
            // page, as Chrome and Safari give a new tab's to theirs (#1627),
            // unless that page focused a box of its own last time.
            typed = ""
            if coverExtensionNewTab(tab) {
                editing = true
                focusRequest += 1
            } else {
                editing = false
            }
            rememberSession()
            Extensions.of(profileID).offerNewTabPage(into: tab)
            return tab
        }
        // Reuse an empty tab at the chosen position: repeated ⌘T must not
        // leave a row of identical empty tabs. Never one in a group: ⌘T's
        // tab is in none, and an empty tab left in a group took the page
        // typed next into it (#1151). Never one with words typed in it
        // either: ⌘T there cleared them, and opened nothing (#1945); they
        // stay in it, and the new tab is another. With Settings › Tabs ›
        // ⌘T always opens another tab, none is reused, as in Safari.
        if !prefs.newTabEveryTime,
           let blank = tabs.last(where: {
               $0.isBlank && !$0.bench && !$0.shy && split(for: $0) == nil
                   && !(prefs.usesTabGroups && group(of: $0) != nil) && !holdsWords($0)
           }) {
            placeBlank(blank)
            if activeID != blank.id {
                keepDraft()
                leaving()
            }
            activeID = blank.id
            summoning = false
            typed = ""
            blank.draft = ""
            editing = false
            focusRequest += 1
            rememberSession()
            // Asked here too: the blank a window opens with is the one the
            // first ⌘T after adding an extension lands on.
            if #available(macOS 15.4, *) {
                Extensions.of(profileID).offerNewTabPage(into: blank)
            }
            return blank
        }
        keepDraft()
        let tab = Tab(configuration: Web.configuration(space: spaceID))
        prepare(tab)
        tabs.insert(tab, at: placeForNewTab())
        leaving()
        activeID = tab.id
        summoning = false
        typed = ""
        editing = false
        focusRequest += 1
        rememberSession()
        if #available(macOS 15.4, *) {
            Extensions.of(profileID).offerNewTabPage(into: tab)
        }
        return tab
    }

    /// The blank in front keeps what was typed in it, for when it is gone
    /// back to, as select() keeps it.
    private func keepDraft() {
        if !summoning, let here = active, here.isBlank {
            here.draft = typed
        }
    }

    /// A new tab with words typed in it: the field's, for the one in front
    /// (not ⌘K's, which were for finding a tab), its draft for the others.
    private func holdsWords(_ tab: Tab) -> Bool {
        guard tab.id == activeID else {
            return !tab.draft.isEmpty
        }
        return !summoning && !typed.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Escape, with Settings › Keyboard & Mouse › Escape stops a page that is
    /// loading on, once nothing else wanted it: the page in front stops, as
    /// the ✕ in place of reload does (#1950; idea 1636). A page done loading
    /// keeps Escape for itself.
    /// Where Escape on a new tab never sent anywhere goes back to: the tab
    /// touched last, of those still open. Not a pin holding no page: put
    /// down with ⌘W, or not opened since launch, it is closed as far as you
    /// can tell, and Escape woke it (#2141). Nil keeps the new tab.
    static func escapeBack(from blank: Tab, among tabs: [Tab]) -> Tab? {
        tabs.filter { $0.id != blank.id && !($0.pin != nil && $0.asleep) }
            .max { $0.touched < $1.touched }
    }

    func escapeStops() -> Bool {
        guard prefs.escapeStopsLoading, let tab = active, tab.isWeb, tab.loading else {
            return false
        }
        tab.stop()
        return true
    }

    /// The extension's new tab page ⌘T just opened, until it has loaded,
    /// and whose page it is. `trusted`: opened with no field over it, as the
    /// page focused a box of its own the last time (see coverExtensionNewTab).
    private struct OwnBoxWatch {
        let tab: Tab.ID
        let extensionID: String
        let trusted: Bool
    }
    private var ownBoxWatch: OwnBoxWatch?

    /// The extension's new tab page focused a box of its own as it loaded
    /// the last time it was opened, so the next ⌘T leaves the field down
    /// and the page takes the keys at once, rather than the field coming up
    /// and going away again a moment later.
    static func ownBoxKey(_ extensionID: String) -> String {
        "extensions.newtab.ownbox.\(extensionID)"
    }

    /// Sets the watch on the extension's new tab page ⌘T just opened, and
    /// says whether the field should come up over it: true unless that
    /// extension's page focused a box of its own last time.
    private func coverExtensionNewTab(_ tab: Tab) -> Bool {
        guard #available(macOS 15.4, *), let id = Extensions.of(profileID).newTabPageID else {
            ownBoxWatch = nil
            return true
        }
        let trusted = Extensions.of(profileID).defaults.bool(forKey: Browser.ownBoxKey(id))
        ownBoxWatch = OwnBoxWatch(tab: tab.id, extensionID: id, trusted: trusted)
        return !trusted
    }

    /// An extension's new tab page with a search box of its own, focused as
    /// it loads (`autofocus`, or `focus()` from its script): the field over
    /// it is put away, so what you type goes into the page's box, as before
    /// 1.0.22. A page that focuses nothing keeps the field (#1627). Only
    /// while the field is still up, empty, over that same tab: a key already
    /// typed into the field, or another tab, and nothing changes. Asked as
    /// it finishes loading and twice more within a second, for a page whose
    /// script focuses its box a moment later.
    ///
    /// What it finds is kept for that extension: the next ⌘T opens its page
    /// with no field at all (`trusted`). If that page then focuses nothing,
    /// the field comes up after all, and is kept up the time after.
    private func watchOwnBox(_ tab: Tab, tries: Int = 3) {
        guard #available(macOS 15.4, *),
              let watch = ownBoxWatch,
              watch.tab == tab.id,
              stillWatching(watch),
              let web = tab.built
        else {
            ownBoxWatch = nil
            return
        }
        web.evaluateInSearch(Browser.ownBox) { [weak self, weak tab] value in
            MainActor.assumeIsolated {
                guard let self, let tab, let watch = self.ownBoxWatch, watch.tab == tab.id, self.stillWatching(watch)
                else {
                    return
                }
                if value as? Bool == true {
                    self.ownBoxWatch = nil
                    Extensions.of(self.profileID).defaults.set(true, forKey: Browser.ownBoxKey(watch.extensionID))
                    if !watch.trusted {
                        self.editing = false
                    }
                } else if tries > 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self, weak tab] in
                        guard let self, let tab else {
                            return
                        }
                        self.watchOwnBox(tab, tries: tries - 1)
                    }
                } else {
                    self.ownBoxWatch = nil
                    guard watch.trusted else {
                        return
                    }
                    // Kept down for a box the page no longer focuses: the
                    // field comes up after all, and next time from the start.
                    Extensions.of(self.profileID).defaults.removeObject(forKey: Browser.ownBoxKey(watch.extensionID))
                    self.typed = ""
                    self.editing = true
                    self.focusRequest += 1
                }
            }
        }
    }

    /// The tab is still in front and nothing has changed since ⌘T: the
    /// field still up and empty over it, or, kept down, still down.
    private func stillWatching(_ watch: OwnBoxWatch) -> Bool {
        activeID == watch.tab && typed.isEmpty && editing != watch.trusted
    }

    /// Whether the page's focus is in a box you type into: a text field,
    /// a text area or an editable element, looked for through shadow roots.
    static let ownBox = """
    (function () {
      var el = document.activeElement;
      for (var i = 0; el && el.shadowRoot && el.shadowRoot.activeElement && i < 32; i++) el = el.shadowRoot.activeElement;
      if (!el || el === document.body || el === document.documentElement) return false;
      if (el.disabled || el.readOnly) return false;
      if (el.isContentEditable || el.tagName === 'TEXTAREA') return true;
      if (el.tagName !== 'INPUT') return false;
      return ['', 'text', 'search', 'url', 'email', 'tel', 'number'].indexOf((el.getAttribute('type') || '').toLowerCase()) >= 0;
    })()
    """

    /// New Tab in Group, from a group's heading, as Chrome's: a new tab at
    /// the group's end, in front. With the floating field on, over a page,
    /// the field comes up instead and the tab Return makes goes there (see
    /// open's `loose`). Never private: a private tab is in no group.
    func newTab(inGroup id: UUID, allowFloating: Bool = true) {
        if privateWindow {
            newShyTab()
            return
        }
        guard prefs.usesTabGroups,
              !websitePopup,
              let index = tabGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        if allowFloating, let here = active, !here.shy, prefs.floatingNewTab, !here.isBlank, !peekInFront {
            var extensionPage = false
            if #available(macOS 15.4, *) {
                extensionPage = Extensions.of(profileID).newTabPage != nil || Extensions.of(profileID)
                    .newTabUnaskedAsker != nil
            }
            if !extensionPage {
                // Never private: a private tab is in no group.
                if !launching {
                    launch(mayBePrivate: false)
                }
                if launching {
                    launchGroup = id
                    return
                }
            }
        }
        tabGroups[index].collapsed = false
        let tab: Tab
        if #available(macOS 15.4, *), let page = Extensions.of(profileID).newTabPage {
            tab = open(page, foreground: true)
            tab.groupID = id
            let row = tabs.filter { $0.id != tab.id }
            var placed = row
            placed.insert(tab, at: endOfGroup(id, in: row))
            tabs = placed
            // The field over the extension's page takes the keys (#1627),
            // unless that page focused a box of its own last time.
            editing = coverExtensionNewTab(tab)
        } else {
            tab = Tab(configuration: Web.configuration(space: spaceID))
            prepare(tab)
            tab.groupID = id
            tabs.insert(tab, at: endOfGroup(id, in: tabs))
            leaving()
            activeID = tab.id
            editing = false
        }
        summoning = false
        typed = ""
        focusRequest += 1
        writeSession(now: true)
        if #available(macOS 15.4, *) {
            Extensions.of(profileID).offerNewTabPage(into: tab)
        }
    }

    /// Just after a group's last tab in `row`, a pair's later page included.
    private func endOfGroup(_ id: UUID, in row: [Tab]) -> Int {
        row.lastIndex { $0.pin == nil && $0.groupID == id }.map { $0 + 1 }
            ?? row.firstIndex { $0.pin == nil } ?? row.count
    }

    /// A new tab given an extension's new tab page, whether blank or showing
    /// another extension's: the page needs a view built from that
    /// extension's configuration, so it is a new tab in the old one's place.
    func replaceNewTab(_ tab: Tab, with url: URL) {
        guard !privateWindow else {
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        let url = Browser.page(url)
        let page = Tab(
            configuration: Browser.extensionConfiguration(for: url, profileID: profileID) ?? Web
                .configuration(space: spaceID)
        )
        prepare(page)
        page.groupID = tab.groupID
        replaceSplitMember(tab.id, with: page.id)
        tabs[index] = page
        page.go(to: url)
        if activeID == tab.id {
            activeID = page.id
            editing = false
        }
    }

    func select(_ tab: Tab, floatPrevious: Bool = true, unfoldGroup: Bool = true, taking: Bool = false) {
        // Picked, `taking`, its page awake in another window, with Move the
        // page to the window you're using on: that page comes here, and is
        // the one picked. Only a pick (its row, the keys, Bring here, Move to
        // Window), not a tab landed on: the neighbour of one closed, one
        // restored, another window's row changing. Two windows landing on
        // the same tab would take its page from each other, and a page
        // would go to a window you aren't using.
        if taking, let live = takeLivePage(for: tab) {
            return select(live, floatPrevious: floatPrevious, unfoldGroup: unfoldGroup)
        }
        // Picked again here, its page gone to another window that has let
        // it sleep since: woken here, as any sleeping tab picked is.
        if taking, tab.away, tab.id == activeID {
            catchUp(tab)
            if !tab.wake() {
                tab.revive()
            }
            return
        }
        // Paused from the player and gone to: the pause is the page's now,
        // to play from its own button (Player.swift).
        if tab.stilled {
            tab.handPause()
        }
        if let pair = split(for: tab), activeSplit?.id == pair.id, activeID != tab.id {
            focusPane(tab)
            return
        }
        // A folded group opens for the tab you go to in it. With groups off,
        // they are kept as they were and nothing about them is saved.
        if unfoldGroup,
           prefs.usesTabGroups,
           let id = tab.groupID,
           let index = tabGroups.firstIndex(where: { $0.id == id }),
           tabGroups[index].collapsed {
            tabGroups[index].collapsed = false
            writeSession(now: true)
        }
        // A peek is over the tab it was opened from; another tab puts it
        // away, or, with Peek stays with its tab on, hides it until that tab
        // is back (see peekInFront). Not one over the tab picked, come with
        // its page from another window (Twins.takeLivePage).
        if peekTab != nil, tab.id != activeID, peekFrom != tab.id, !prefs.peekStays {
            closePeek()
        }
        // Before ⌘K is put away below: its words were for finding a tab, not
        // a draft for the blank one it was pressed on.
        if tab.id != activeID, !summoning, let here = active, here.isBlank {
            here.draft = typed
        }
        cancelTabEdit()
        summoning = false
        suggesting = nil
        // Back on a tab with the caret still in a box, the list may come again.
        looked = nil
        guard tab.id != activeID else {
            return
        }
        // The AI panel is about the page it was opened on.
        if assisting != nil {
            closeAssistant()
        }
        // An extension's panel opened for one tab goes and comes with it.
        sidePanelFollows(tab)
        // Coming back to the tab whose video is out brings it home first, so
        // it is never lifted and landed in the same breath.
        if floating == tab.id {
            land()
        }
        if pictured == tab.id {
            unpicture(tab)
        }
        if floatPrevious {
            leaving()
        }
        // Landed on, not picked, its page awake in another window: it stays
        // there, and this tab says so (Twins.showsAway).
        let away = !taking && showsAway(tab)
        // Asleep here and read in another window since: it wakes where that
        // window is (see Twins.swift).
        if !away {
            catchUp(tab)
        }
        activeID = tab.id
        tab.touch()
        // A tab brought back from last time, or waking from ⌘W while pinned,
        // opens the moment you look at it — and only if there was nothing to
        // wake is this the other case, one whose page quietly died while you
        // were elsewhere, which revive() checks for on its own.
        if !away, !tab.wake() {
            tab.revive()
        }
        // Show the page now rather than after SwiftUI's update (see PaneStage.show(now:)).
        if activeSplit == nil, let window {
            PaneStage.stages.object(forKey: window)?.show(now: tab)
        }
        if let pair = activeSplit {
            for other in tabs where pair.contains(other.id) && other.id != tab.id {
                if !other.isBlank, !showsAway(other), !other.wake() {
                    other.revive()
                }
            }
        }
        rememberSession()
        editing = false
        typed = tab.isBlank ? tab.draft : ""
        if tab.isBlank {
            focusRequest += 1
        }
    }

    /// ⌘W closes what is in front: a peek, then a card over the page (What's
    /// New), then the tabs picked in the column, or else the tab. Settings,
    /// History and the rest are tabs of their own, as in Chrome, and ⌘W on
    /// one closes it. Escape puts things away in the same order, so the two
    /// keys agree on what is in front.
    func closeFront() {
        // The Mission Control over the peeks is what is in front: ⌘W puts the
        // view away and leaves the peeks where they were.
        if peekMission {
            closePeekMission()
            return
        }
        // The floating new tab is the thing in front: ⌘W takes it away and
        // leaves the page under it.
        if launching {
            dismiss()
            return
        }
        // So is the field ⌘L or ⌘K raised over a page. It looks the same
        // whichever key raised it, and ⌘W closed the page under it unless
        // ⌘T had: a hand that learned ⌘W on one lost a tab to the other two.
        // A blank tab's field is the tab itself, and goes with it as before.
        // With Settings › Tabs › ⌘W closes the tab under the address field,
        // the page goes with its field, as in Safari (#1840).
        if editing, let tab = active, !tab.isBlank {
            summoning = false
            cycling = false
            editing = false
            typed = ""
            if !prefs.closeUnderField {
                return
            }
        }
        if peekInFront {
            dismissPeek()
        } else if closePanel() {
            return
        } else if !pickedTabs.isEmpty {
            closePickedTabs()
        } else if let tab = active {
            closeTab(tab)
        }
    }

    /// Close Tab as the keys ask for it: ⌘W and the Tab menu's Close Tab. The
    /// cross, a middle click and the row's menu close for real (idea 1412).
    /// Unless asked to close grouped tabs in one press, this puts their
    /// pages away as Arc keeps a folder's tabs (idea 398).
    func closeTab(_ tab: Tab) {
        if putsAway(tab) {
            putAway(tab)
        } else {
            close(tab)
        }
    }

    /// The window or space that held an unsaved file was removed indirectly.
    func keepMarkdown(_ document: MarkdownDocument, editor: MarkdownEditor?, shy: Bool) {
        let tab = Tab(shy: shy, configuration: Web.configuration(shy: shy, space: spaceID))
        prepare(tab)
        tab.takeMarkdown(document, editor: editor)
        tabs.append(tab)
        select(tab)
        announce("Kept \(document.url.lastPathComponent) open — it has unsaved changes")
    }

    /// ⌘T or ⇧⌘N with every window closed: the menus act on the window
    /// closed last, kept with the app running (#327), and its new tab sat
    /// there unseen until a click on the Dock icon brought the window back.
    /// The window comes back first, as ⌘N brings it (idea 1183).
    ///
    /// The same with the window put away in the Dock: ⌘T went to it there,
    /// its new tab made and its field raised where nothing could be seen,
    /// while ⌘N, ⇧⌘N and ⇧⌘T all brought a window (#2444). Taken out of the
    /// Dock, as Safari does, rather than a second window made beside it.
    private func comeBackIfShut() {
        if shut, !isPopup, !tucked {
            Browsers.show(self)
        } else if !isPopup, let window, window.isMiniaturized {
            window.deminiaturize(nil)
        }
    }

    /// Put Away is offered for a grouped tab with a page to come back to,
    /// even when Close Tab removes the row.
    func canPutAway(_ tab: Tab) -> Bool {
        prefs.usesTabGroups && group(of: tab) != nil && !tab.asleep && !tab.isBlank && !tab.bench
            && tab.address != nil
    }

    /// Going back to the page just put away and pressing ⌘W again closes it
    /// even with the setting off (idea 1189).
    private func putsAway(_ tab: Tab) -> Bool {
        !prefs.closesGroupedTabs && canPutAway(tab)
            && !(tab.putAwayAt.map { Browser.samePage($0, tab.address) } ?? false)
    }

    /// Whether Close Tab from a tab's menu would do anything. A loose or
    /// grouped tab always closes; a pin is only put down (see `close(_:)`), so
    /// once it — and its pinned split partner, if any — is already asleep and at
    /// its resting address, there is nothing left to put down (#1914, #1050).
    func canClose(_ tab: Tab) -> Bool {
        guard tab.pin != nil else {
            return true
        }
        let members = pinnedPair(of: tab)
            .map { pair in tabs.filter { pair.contains($0.id) } }
            ?? [tab]
        return members.contains { each in
            if !each.asleep {
                return true
            }
            guard prefs.pinsGoHome || prefs.pinsPeek, let home = each.home else {
                return false
            }
            return !Browser.samePage(home, each.address)
        }
    }

    /// A grouped tab's page let go where it stands, as a pin is put down:
    /// out of its pair, if it was in one, the row left in the group, and you
    /// on whatever you were looking at before. It comes back at the address
    /// it had: a tab in a group keeps no page of its own to go home to, as a
    /// pin does, so this is where it was, not where it was when grouped.
    func putAway(_ tab: Tab) {
        guard tabs.contains(where: { $0.id == tab.id }) else {
            return
        }
        guard tab.reviewMarkdownChanges() else {
            return
        }
        // Its page goes, and its peek, hidden or not, with it.
        closePeek(for: tab)
        leaveSplit(tab)
        heldDialogs.removeValue(forKey: tab.id)?.forEach { $0.dismiss() }
        dropQuestions(for: tab.id)
        dropCertificateAsks(for: tab.id)
        forgetCertificates(for: tab.id)
        if floating == tab.id {
            land(covering: false)
        }
        if pictured == tab.id {
            pictured = nil
        }
        tab.putAwayAt = tab.address
        tab.rest()
        if activeID == tab.id {
            leave(tab)
        }
        writeSession(now: true)
    }

    /// Off a pin or a grouped tab just put away, onto the tab looked at last.
    /// Ordinary tabs first. Falling back to the most recent tab of any kind
    /// meant closing one pin landed you on another pin, and ⌘W bounced
    /// between the two instead of getting you out of them. With Settings ›
    /// Tabs › Closing a tab goes back to the one before, the tab viewed
    /// before this one, pin or not, as closing any other tab goes back: two
    /// pins open, closing one landed on a new tab rather than the other pin
    /// (idea 1063). Never one put down: that is the bounce. Put Tab to Sleep
    /// leaves the tab in front the same way (Sleep.swift).
    func leave(_ tab: Tab) {
        let others = tabs.filter { $0.id != tab.id && !$0.asleep }
        if prefs.closeGoesBack,
           let id = tabSwitcher.lastLeft(among: Set(others.filter(standsInRow).map(\.id)), other: tab.id),
           let back = others.first(where: { $0.id == id }) {
            select(back)
            return
        }
        let loose = others.filter { $0.pin == nil }
        if let back = (loose.isEmpty ? others : loose).max(by: { $0.touched < $1.touched }) {
            select(back)
        } else {
            let fresh = newTab()
            fresh.leftByLastClose = prefs.floatingNewTab && fresh.isBlank
        }
    }

    /// ⇧⌘W: the whole window, its tabs with it, as the red button closes it.
    func closeWindow() {
        if toLittle("file.closeWindow") {
            return
        }
        window?.performClose(nil)
    }

    /// The panel over the page put away, if one is up — for ⌘W and Escape
    /// both. Whether there was one.
    func closePanel() -> Bool {
        // Settings, History and the rest are tabs now (InternalPages.swift):
        // ⌘W closes them as it closes any tab, and Escape leaves them be.
        if newsShowing {
            newsShowing = false
        } else if iphoneAsking {
            iphoneAsking = false
        } else {
            return false
        }
        return true
    }

    /// ⌘W, or the cross on the tab. Closing the last one leaves a blank tab
    /// behind; closing that blank tab closes the window.
    /// Settings › Tabs › Swipe back closes a tab a link opened: on a tab a
    /// page opened (a target="_blank" link, window.open), back from the page
    /// it opened on is back to before it existed, so a swipe there closes it
    /// and lands on the tab viewed before, as a small window's swipe closes
    /// the window (see PageView.leave). Not on a pin, a sized pop-up, a
    /// coding agent's tab, or a page in another kind of window, whose own
    /// leave, if any, is set by that window. Set each time the tab is
    /// prepared, so a tab moved to another window closes in that one.
    func armSwipeClose(_ tab: Tab) {
        // A small window's page: the window sets its own (Little.swift).
        guard LittleWindow.holding(tab.id) == nil else {
            return
        }
        guard prefs.swipeBackCloses,
              !websitePopup,
              !isPopup,
              tab.opener != nil,
              tab.pin == nil,
              !tab.popup,
              !tab.agent,
              !tab.bench
        else {
            tab.leave = nil
            return
        }
        tab.leave = { [weak self, weak tab] in
            guard let self, let tab, tab.pin == nil, tabs.contains(where: { $0 === tab }) else {
                return
            }
            close(tab, goingBack: true)
        }
    }

    /// The switch flipped: every tab already open follows it.
    private func armSwipeCloseEverywhere() {
        for tab in tabs {
            armSwipeClose(tab)
        }
        for state in parked.values {
            for tab in state.tabs {
                armSwipeClose(tab)
            }
        }
    }

    /// `goingBack`: lands on the tab viewed before this one whatever Settings
    /// says, as a swipe back that closes a link's tab means to.
    func close(_ tab: Tab, goingBack: Bool = false) {
        guard tab.reviewMarkdownChanges() else {
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        if privateWindow && tabs.count == 1 {
            window?.close()
            return
        }
        // Its peek, hidden or not, goes with it.
        closePeek(for: tab)
        let pair = split(for: tab)
        let partner = pair.flatMap { pair in tabs.first { $0.id == pair.partner(of: tab.id) } }
        // A pin pinned with its pair stays in it (see pin): the pair is
        // put down whole, below.
        let together = pinnedPair(of: tab)
        if together == nil {
            leaveSplit(tab)
        }
        heldDialogs.removeValue(forKey: tab.id)?.forEach { $0.dismiss() }
        dropQuestions(for: tab.id)
        dropCertificateAsks(for: tab.id)
        forgetCertificates(for: tab.id)

        // A tab whose page is out in the little window takes the window with
        // it. Left alone, the window would go on holding a page belonging to a
        // tab that no longer exists.
        if floating == tab.id {
            land(covering: false)
        }
        if pictured == tab.id {
            pictured = nil
        }

        // A pinned tab is not closed by ⌘W — it is put down. The letter keeps
        // its place and the page is let go. If it was on screen, you land on
        // whatever you were looking at before. Only Unpin takes it out of the row.
        if tab.pin != nil {
            // Put down is also gone home with Settings › Tabs › Pins stay on
            // their site, as Arc's pins are: the pin wakes on the page it was
            // pinned at, not wherever its links had taken it.
            let going = together.map { pair in tabs.filter { pair.contains($0.id) } } ?? [tab]
            let activePin = going.first { $0.id == activeID }
            for each in going {
                let home = prefs.pinsGoHome || prefs.pinsPeek ? each.home : nil
                // A pin on an extension's page has that extension's
                // configuration, and a website stays blank in a web view
                // created with it. If the pin goes back to a website, give it
                // the normal configuration for its next web view.
                // (The opposite case is Tab.useExtensionConfiguration.)
                let here = each.built?.url ?? each.address
                let leavesExtension = here.flatMap(Browser.extensionHost(of:)) != nil
                    && home.map { Browser.extensionHost(of: $0) == nil } == true
                each.rest(at: home, websiteConfiguration: leavesExtension ? websiteConfiguration(for: each) : nil)
            }
            if let activePin {
                leave(activePin)
            }
            writeSession(now: true)
            return
        }

        // A panel of its own goes with it, kept behind or up (idea 643).
        if case .page(_, _, let bound?) = sidePanel, bound == tab.id {
            closeSidePanel()
        } else {
            SidePanelPages.shared.unbind(tab.id, in: self)
        }

        if tabs.count == 1 {
            if tab.isBlank {
                closeEmptyWindow(tab)
            } else if closesWindow(withPage: tab) {
                // Settings › Tabs › Close the window with its last page
                // (#1839): the window goes with its page, kept for ⇧⌘T as
                // any window closed is.
                window?.performClose(nil)
            } else {
                let fresh = Tab(configuration: Web.configuration(space: spaceID))
                fresh.leftByLastClose = prefs.floatingNewTab
                remember(tab, at: 0)
                tab.close()
                adopt(fresh)
                tabs = [fresh]
                activeID = fresh.id
                typed = ""
                removeEmptyGroup(tab.groupID)
            }
            return
        }

        // The last tab that isn't a pin, on screen, with only pins left
        // beside it: with Settings › Tabs › Leave a new tab when the last
        // tab closes, the same as the only tab. Landing on its neighbour
        // takes you into a pin you had not asked for, and wakes it if it was
        // asleep. The pins stay where they are; a new tab takes this one's
        // place. Off, the neighbour is picked as before (#537).
        //
        // Tabs in groups are kept as pins are, as Arc keeps its folders: the
        // last loose tab closed beside them leaves a new tab too, switch or
        // no switch. Its neighbour was a page out of a folder, the folder
        // opened for it, and ⌘T then floated its field over that page
        // rather than giving a new tab. An empty tab closed
        // there stays: it is already the new tab closing it would leave, and
        // the window, holding the groups, stays open.
        let kept: (Tab) -> Bool = { $0.pin != nil || self.group(of: $0) != nil }
        let besideGroups = tabs.contains { $0.id != tab.id && $0.pin == nil && self.group(of: $0) != nil }
        // An empty tab closed beside a pin still open (⌘T over the pin, then
        // ⌘W) goes back to that pin, as before, rather than closing the window:
        // it isn't a page, and the pin is where you were (#1577). Closing the
        // last real page still leaves a new tab, and with only pins put down
        // beside it, it closes the window below (#1480). With Settings › Tabs
        // › Closing a tab goes back to the one before, a page closed goes
        // back to the pin still open that was viewed before it, as any
        // other tab closed goes back (#1767).
        let onlyPinsBeside = !tabs.contains { $0.id != tab.id && $0.pin == nil }
        let cameFromPin = prefs.closeGoesBack && tabBefore(tab, awake: true)?.pin != nil
        // Pins a window leaves out are not there to go back to: its last
        // page leaves a new tab, and its last new tab closes it, as the
        // only tab of a window does (see Pinless.swift).
        let backToPin = (tab.isBlank || cameFromPin) && !besideGroups && onlyPinsBeside && !hidesPins
            && tabs.contains { $0.id != tab.id && $0.pin != nil && !$0.asleep }
        let onlyPins = (prefs.newTabAfterLast || hidesPins) && !backToPin && onlyPinsBeside
        let onlyKept = besideGroups && !kept(tab) && !tabs.contains { $0.id != tab.id && !kept($0) }
        if activeID == tab.id, onlyPins || onlyKept {
            if tab.isBlank {
                if besideGroups {
                    keepEmpty(tab)
                } else {
                    closeEmptyWindow(tab)
                }
                return
            }
            if hidesPins, !besideGroups, closesWindow(withPage: tab) {
                window?.performClose(nil)
                return
            }
            let fresh = Tab(configuration: Web.configuration(space: spaceID))
            fresh.leftByLastClose = prefs.floatingNewTab
            prepare(fresh)
            remember(tab, at: index, partner: partner?.id, onLeft: pair?.isBefore(tab.id, partner?.id) ?? false)
            tab.close()
            tabs[index] = fresh
            activeID = fresh.id
            typed = ""
            removeEmptyGroup(tab.groupID)
            rememberSession()
            return
        }

        // The new tab left by putting the last pin down (see leave), closed
        // with nothing beside it but pins already put down: landing on one
        // woke the pin just put down, and ⌘W went pin, new tab, pin, new tab
        // for ever (#1480). It closes the window, as the only tab does.
        // A pin still open is gone back to, as before: ⌘T then ⌘W over it.
        if activeID == tab.id,
           tab.isBlank,
           !besideGroups,
           !tabs.contains(where: { $0.id != tab.id && ($0.pin == nil || !$0.asleep) }) {
            closeEmptyWindow(tab)
            return
        }

        remember(tab, at: index, partner: partner?.id, onLeft: pair?.isBefore(tab.id, partner?.id) ?? false)
        tab.close()
        tabs.remove(at: index)
        removeEmptyGroup(tab.groupID)
        if activeID == tab.id {
            // The neighbour on the right, or the last one if there is no
            // right — through select(), same as everywhere else you land on
            // a tab, so one that was never built yet actually wakes up
            // instead of sitting there blank until a manual reload. Asked
            // for, the tab viewed before this one comes first, as ⌃Tab
            // would take you there. Search's own pages go back whatever the
            // switch says: History or Settings is called up over what you
            // were doing, as their cards were before 1.0.7. Closing one
            // shouldn't leave you on its neighbour, or on the last tab when
            // ⌘Y brought forward a History tab kept at the end of the row.
            // A page a link just opened in front goes back to the page it
            // came from too, while that is still the tab you were on before
            // it: it was opened at the end of the row, and its neighbour
            // there is a tab you weren't reading.
            let back = tabBefore(tab, awake: true)
            let before = goingBack || prefs.closeGoesBack || tab.page != nil ? back
                : back.flatMap { $0.id == tab.opener ? $0 : nil }
            // The empty tab closed beside a pin still open: that pin, the one
            // viewed last if it is one, never a pin put down (see backToPin).
            let openPin = backToPin
                ?
                (back.flatMap { $0.pin != nil && !$0.asleep ? $0 : nil } ?? tabs
                    .first { $0.pin != nil && !$0.asleep })
                : nil
            let neighbour = tabs[min(index, tabs.count - 1)]
            select(
                partner ?? openPin ?? before
                    ?? (hides(neighbour) ? tabs.last { !hides($0) && standsInRow($0) } : nil) ?? neighbour
            )
        }
        rememberSession()
    }

    /// Whether closing `tab`, a page, closes its window: it is the window's
    /// only tab, no pin or group beside it, and Settings › Tabs › Close the
    /// window with its last page is on (#1839). Pins the window leaves out
    /// don't count (see Pinless.swift).
    func closesWindow(withPage tab: Tab) -> Bool {
        prefs.closesWindowWithLastPage && !prefs.keepWindowAfterLast && !isPopup
            && tabs.contains { $0 === tab } && tabs.allSatisfy { $0 === tab || hides($0) } && !tab.isBlank
    }

    /// The empty tab left where closing it would close the window: its
    /// field emptied and given the keyboard, as a new tab's.
    private func keepEmpty(_ tab: Tab) {
        typed = ""
        tab.draft = ""
        editing = false
        focusRequest += 1
    }

    /// Closing the window's last tab, an empty one, closes the window, unless
    /// Settings › Tabs › Keep the window when its last tab closes is on: then
    /// the tab stays, as in Arc, and ⇧⌘W is how the window goes (idea 1102).
    private func closeEmptyWindow(_ tab: Tab) {
        if keepsEmptyTab {
            keepEmpty(tab)
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }

    /// The window's last tab, an empty one, stays when closed: with Keep the
    /// window when its last tab closes, and in a space of a window that
    /// shows others, where ⌘W on a space's empty tab closed the window and
    /// every other space with it (#2470). ⇧⌘W still closes the window.
    var keepsEmptyTab: Bool {
        prefs.keepWindowAfterLast || (showsSpaces && spaces.count > 1)
    }

    /// Everything but this one. Pinned tabs are put down rather than removed —
    /// they are not open pages so much as places kept.
    func closeOthers(but keep: Tab) {
        select(keep)
        // The list is read once: closing walks the row and can add to it.
        let kept = split(for: keep)?.tabs ?? [keep.id]
        closeTogether(tabs.filter { !kept.contains($0.id) })
        select(keep)
    }

    /// Everything but the tabs picked in the column, and the pages paired
    /// with them, as Close Other Tabs leaves one.
    func closeOthers(but keep: [Tab]) {
        guard let first = keep.first else {
            return
        }
        let kept = Set(keep.flatMap { split(for: $0)?.tabs ?? [$0.id] })
        let front = keep.first { $0.id == activeID } ?? first
        select(front)
        closeTogether(tabs.filter { !kept.contains($0.id) })
        select(front)
    }

    /// Closes `going` as one step for ⇧⌘T, as Clear and Close Tabs Below are.
    private func closeTogether(_ going: [Tab]) {
        guard !going.isEmpty else {
            return
        }
        closingTogether(.tabs) { _ in closeGoing(going) }
    }

    /// The tabs of one bulk close, from the bottom. Read before closing:
    /// closing can add to the row, as the last tab beside pins leaves an
    /// empty one.
    private func closeGoing(_ going: [Tab]) {
        for tab in going.reversed() {
            close(tab)
        }
    }

    /// The row already follows the groups' order, including folded members.
    /// Both pages of the clicked split stay; pins keep their places too.
    func tabsBelow(_ tab: Tab) -> [Tab] {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return []
        }
        let members = split(for: tab)?.tabs ?? []
        let end = members.compactMap { id in tabs.firstIndex { $0.id == id } }.max().map { max(index, $0) } ?? index
        return tabs.dropFirst(end + 1).filter { $0.pin == nil }
    }

    /// The loose tabs above this one (to its left with tabs across the top),
    /// as tabsBelow's are below: pins stay, and so do both pages of the
    /// clicked split.
    func tabsAbove(_ tab: Tab) -> [Tab] {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return []
        }
        let members = split(for: tab)?.tabs ?? []
        let start = members.compactMap { id in tabs.firstIndex { $0.id == id } }.min().map { min(index, $0) } ?? index
        return tabs.prefix(start).filter { $0.pin == nil }
    }

    /// Close Tabs Above (Close Tabs to the Left across the top), as Close
    /// Tabs Below: one step for ⇧⌘T.
    func closeTabsAbove(_ tab: Tab) {
        let going = tabsAbove(tab)
        guard !going.isEmpty else {
            return
        }
        closingTogether(.tabs) { _ in
            if going.contains(where: { $0.id == activeID }) {
                select(tab)
            }
            closeGoing(going)
        }
    }

    func closeTabsBelow(_ tab: Tab) {
        let going = tabsBelow(tab)
        guard !going.isEmpty else {
            return
        }
        closingTogether(.tabs) { _ in
            // Move off a page being closed before walking the row, so its
            // neighbours do not wake only to be closed in turn.
            if going.contains(where: { $0.id == activeID }) {
                select(tab)
            }
            // Undo inserts in reverse closing order. Closing from the bottom
            // brings them back in order even if tabs above have since gone.
            closeGoing(going)
        }
    }

    /// ⌘W, or the tab menu's Close Tabs, with tabs picked in the column (⌘-
    /// or ⇧-click): each one handled as ⌘W handles it, and everything closed
    /// is remembered as one, so one ⇧⌘T brings it back. The pages on screen
    /// go last: closed first, a neighbour would wake only to be closed.
    func closePickedTabs() {
        let going = pickedTabs, onScreen = visibleTabIDs
        guard !going.isEmpty else {
            return
        }
        clearTabSelection()
        closingTogether(.tabs) { _ in
            for tab in going where !onScreen.contains(tab.id) {
                closeTab(tab)
            }
            for tab in going where onScreen.contains(tab.id) {
                closeTab(tab)
            }
        }
    }

    /// Arc's Clear, on the line above the tabs that come and go: each of
    /// them closed as ⌘W closes it, and all of it remembered as one, so a
    /// single ⇧⌘T puts every tab back. Pins stay, and so does a tab group:
    /// a section you named is one you are keeping. The page on screen goes
    /// last, once an empty tab has taken its place: closed first, a
    /// neighbour would wake only to be closed. With Clear keeps the tab
    /// you're on (off unless turned on), a first click leaves the pages on
    /// screen and the tabs picked in the column. A second click clears the
    /// remaining loose tabs (#1976, #2223).
    func clearTabs() {
        let loose = tabs.filter { $0.pin == nil && !$0.bench && group(of: $0) == nil }
        guard !loose.isEmpty else {
            return
        }
        let keeping = visibleTabIDs.union(pickedTabs.map(\.id))
        let others = loose.filter { !keeping.contains($0.id) }
        let going = prefs.clearKeepsFront && !others.isEmpty ? others : loose
        closingTogether { batch in clear(going, batch: batch) }
    }

    /// The window brought back by the Dock icon, ⌘N or a link after the
    /// last one was closed, with Settings › General › When Search opens on
    /// a New Tab page: fresh, as a launch leaves it. Pins, groups and named
    /// tabs stay; the others go together, so one ⇧⌘T brings them back,
    /// and a New Tab is in front (#2130).
    func startFreshAgain() {
        let going = tabs.filter { $0.pin == nil && $0.name == nil && !$0.bench && group(of: $0) == nil }
        if !going.isEmpty {
            closingTogether { batch in clear(going, batch: batch) }
        }
        if active?.isBlank != true {
            newTab()
        }
    }

    /// Tabs closed as one act: remembered together, so
    /// that one ⇧⌘T brings every one of them back (see reopen(batch:)), and
    /// the one you were on, if it went too, in front.
    func closingTogether(_ kind: CloseKind = .clear, _ close: (UUID) -> Void) {
        let batch = UUID(), was = activeID
        batching = (batch, kind)
        defer {
            batching = nil
            if let at = ghosts.lastIndex(where: { $0.batch == batch && $0.was == was }) {
                ghosts[at].front = true
            }
        }
        close(batch)
    }

    private func clear(_ going: [Tab], batch: UUID) {
        lastClear = (batch, nil)
        for tab in going where !visibleTabIDs.contains(tab.id) {
            close(tab)
        }
        let onScreen = going.filter { visibleTabIDs.contains($0.id) }
        // Already an empty tab in front: that is where Clear leaves you.
        guard !onScreen.isEmpty, !(onScreen.count == 1 && onScreen[0].isBlank) else {
            return
        }
        // After the others went, so it can't reuse an empty one among them.
        // It may still reuse one of yours, in a group: that one is yours to
        // keep, and only a tab Clear made is taken away again by the undo.
        let had = Set(tabs.map(\.id))
        if active?.shy == true {
            addBlankPrivateTab()
        } else {
            newTab()
        }
        lastClear = (batch, activeID.flatMap { had.contains($0) ? nil : $0 })
        for tab in onScreen where tab.id != activeID {
            close(tab)
        }
    }

    /// A link let go of over the tabs becomes a tab among them.
    func take(_ providers: [NSItemProvider]) -> Bool {
        var took = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                took = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    // A page decides what a link dragged out of it carries: never
                    // script, nor an extension's page, which would open with
                    // that extension's own powers.
                    guard let url,
                          !["javascript", "chrome-extension", "webkit-extension"]
                              .contains(url.scheme?.lowercased() ?? "")
                    else {
                        return
                    }
                    DispatchQueue.main.async { self.open(url, foreground: true) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                took = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else {
                        return
                    }
                    DispatchQueue.main.async {
                        guard let url = self.dropped(text) else {
                            return
                        }
                        self.open(url, foreground: true)
                    }
                }
            }
        }
        return took
    }

    /// Where text dropped on the tabs goes, as in Safari and Chrome: an
    /// address that looks like one opens, and any other words are searched
    /// for with the default engine. Never script or an extension's page,
    /// never a file on disk, and never what Search's own rows carry when
    /// they are dragged (a bookmark's, a space's or a tab's id), which can
    /// be let go over the tabs on their way somewhere else.
    func dropped(_ text: String) -> URL? {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty, !Self.ownDrag(words) else {
            return nil
        }
        if let url = Address.url(from: words) {
            return ["javascript", "chrome-extension", "webkit-extension"]
                .contains(url.scheme?.lowercased() ?? "") ? nil : url
        }
        return searchURL(for: words)
    }

    /// An id Search's own rows put on the pasteboard as they are dragged:
    /// a bare UUID, or one after a word and a colon ("tab:", "group:").
    nonisolated static func ownDrag(_ text: String) -> Bool {
        let id = text.split(separator: ":", maxSplits: 1).last.map(String.init) ?? text
        guard UUID(uuidString: id) != nil else {
            return false
        }
        return id == text || text.dropLast(id.count + 1).allSatisfy { $0.isLetter || $0 == "-" }
    }

    /// ⌘⇧T. Back into the row at the place it left.
    func reopen() {
        // A window closed after the last tab was: the window comes back, as
        // in Safari and Chrome (see Windows.swift).
        if let window = Browsers.lastClosedAt,
           window > (ghosts.last?.at ?? .distantPast),
           Browsers.reopenWindow() {
            return
        }
        guard let ghost = ghosts.last else {
            return
        }
        reopen(ghost)
    }

    /// Each bulk close has one place in History, however many tabs it held.
    var recentlyClosed: [Ghost] {
        var batches = Set<UUID>()
        return ghosts.reversed().filter { ghost in
            guard let batch = ghost.batch else {
                return true
            }
            return batches.insert(batch).inserted
        }
    }

    func closedTitle(for ghost: Ghost) -> String {
        guard let batch = ghost.batch else {
            return ghost.label
        }
        let count = ghosts.filter { $0.batch == batch }.count
        switch ghost.kind {
        case .group:
            return "Closed Group"
        case .clear:
            return count == 1 ? "Cleared Tab" : "\(count) Cleared Tabs"
        case .tabs:
            return count == 1 ? "Closed Tab" : "\(count) Closed Tabs"
        }
    }

    /// Whole windows closed while another stayed open, this profile's own,
    /// newest first — History's "Multiple Tabs (N)" rows (see ClosedWindows).
    var recentlyClosedWindows: [ClosedWindows.Entry] {
        ClosedWindows.all(profileID: profileID)
    }

    /// A History row's click: the window back, tabs and pins where they were.
    @MainActor func restoreClosedWindow(_ id: UUID) {
        ClosedWindows.restore(id)
    }

    /// What ⇧⌘T brings back: one bulk close, or the last tab or window.
    var reopenTitle: String {
        guard let last = ghosts.last,
              last.batch != nil,
              (Browsers.lastClosedAt ?? .distantPast) <= last.at else {
            return "Reopen Closed Tab"
        }
        return "Reopen \(closedTitle(for: last))"
    }

    /// Everything one bulk close closed, back as it was: each tab
    /// at its place, the newest closed first, so each goes into the row as
    /// it stood just before that tab left it; a closed group comes back
    /// with its first tab, named as it was. They come back asleep, as last
    /// session's tabs do, but for the one you were on, which comes back in
    /// front; the empty tab Clear left there goes, if nothing has been
    /// typed into it. Closed from somewhere else, a pin say, you stay there.
    private func reopen(batch: UUID) {
        let members = ghosts.filter { $0.batch == batch }
        ghosts.removeAll { $0.batch == batch }
        var back: [Tab.ID: Tab] = [:]
        var front: Tab?
        var regrouped = false
        for ghost in members.reversed() {
            // One of Search's own pages opened again since: it stays the one.
            if let own = InternalPage(url: ghost.url), pageTab(own.kind) != nil {
                continue
            }
            let tab = Tab(configuration: Web.configuration(space: spaceID))
            prepare(tab)
            let group = regroup(ghost)
            tab.groupID = group.id
            regrouped = regrouped || group.back
            tab.muted = ghost.muted
            tab.restore(url: ghost.url, title: ghost.title, name: ghost.name, state: ghost.keepsake?.state)
            tabs.insert(tab, at: safeInsertionIndex(ghost.index))
            if let was = ghost.was {
                back[was] = tab
            }
            if ghost.front {
                front = tab
            }
            // A pair cleared together: its other half came back just before,
            // beside it already. Made a pair again as it stands, not through
            // pair(), which would take the focus and wake both pages.
            if let id = ghost.partner, let partner = back[id], canSplit(tab, with: partner) {
                if let at = splits.firstIndex(where: { $0.contains(partner.id) }) {
                    // Three or four closed together: into the split the
                    // pages after it already made again.
                    var grown = splits[at]
                    if grown.insert(tab.id, beside: partner.id, before: ghost.onLeft),
                       Browser.holds(grown, in: tabs) {
                        splits[at] = grown
                    }
                } else {
                    let pair = TabSplit(
                        tabs: ghost.onLeft ? [tab.id, partner.id] : [partner.id, tab.id],
                        focused: tab.id
                    )
                    if Browser.holds(pair, in: tabs) {
                        splits.append(pair)
                    }
                }
            }
        }
        if regrouped {
            arrangeGroupedTabs()
        }
        if let front {
            select(front)
        }
        if let clear = lastClear,
           clear.batch == batch,
           let id = clear.blank,
           let blank = tabs.first(where: { $0.id == id }),
           blank.isBlank,
           blank.draft.isEmpty,
           activeID != id {
            close(blank)
        }
        // Only this Clear's own undo lets its empty tab go: a Close Group
        // made after it, undone first, leaves the Clear's still to undo.
        if lastClear?.batch == batch {
            lastClear = nil
        }
        rememberSession()
    }

    /// One tab or bulk close, from the History menu.
    func reopen(_ ghost: Ghost) {
        if let batch = ghost.batch {
            reopen(batch: batch)
            return
        }
        ghosts.removeAll { $0.id == ghost.id }
        // Keep one tab of each kind of Search page. If the page is already
        // open, reopening still goes there without moving the open tab.
        if let own = InternalPage(url: ghost.url) {
            if ghost.groupID != nil, pageTab(own.kind) == nil {
                let tab = show(own, restoring: ghost)
                restoreSplit(of: tab, from: ghost)
            } else {
                show(own)
            }
            return
        }
        let tab = Tab(configuration: Web.configuration(space: spaceID))
        prepare(tab)
        let group = regroup(ghost)
        tab.groupID = group.id
        tab.muted = ghost.muted
        // Named, with or without its history (restore names it as well).
        tab.name = ghost.name
        leaving()
        tabs.insert(tab, at: safeInsertionIndex(ghost.index))
        if group.back {
            arrangeGroupedTabs()
        }
        activeID = tab.id
        editing = false
        typed = ""
        // With its history, the tab wakes as one that slept: the page it
        // was on, Back and Forward, its place on the page. Without (a page
        // still arriving when it closed), from its address.
        if let keepsake = ghost.keepsake {
            tab.restore(url: ghost.url, title: ghost.title, name: ghost.name, state: keepsake.state)
        } else {
            tab.go(to: ghost.url)
        }
        // Pair it while it still sleeps, so it wakes with its history.
        restoreSplit(of: tab, from: ghost)
        _ = tab.wake()
    }

    /// Back into its split beside the page it was beside, while that page
    /// is alone or its split has room.
    private func restoreSplit(of tab: Tab, from ghost: Ghost) {
        if let id = ghost.partner,
           let partner = tabs.first(where: { $0.id == id }),
           canJoin(tab, beside: partner) {
            pair(tab, with: partner, onLeft: ghost.onLeft)
        }
    }

    /// The group a tab coming back goes into: its own, while groups are on
    /// and it is there to go into. A group that went away comes back first
    /// (closedGroups), named as it was and where it was, opened; `back` says
    /// so, for the row to be arranged around it.
    private func regroup(_ ghost: Ghost) -> (id: UUID?, back: Bool) {
        var back = false
        if prefs.usesTabGroups,
           let id = ghost.groupID,
           !tabGroups.contains(where: { $0.id == id }),
           let closed = closedGroups.removeValue(forKey: id) {
            var group = closed.group
            group.collapsed = false
            tabGroups.insert(group, at: min(closed.at, tabGroups.count))
            back = true
        }
        let id = prefs.usesTabGroups && tabGroups.contains(where: { $0.id == ghost.groupID }) ? ghost.groupID : nil
        return (id, back)
    }

    private func remember(_ tab: Tab, at index: Int, partner: Tab.ID? = nil, onLeft: Bool = false) {
        // Search's own pages have no address, only their search:// one: kept
        // by that, so ⇧⌘T after closing History brings History back rather
        // than the tab closed before it.
        guard !tab.shy, let url = tab.address ?? tab.page?.url else {
            return
        }
        // The last tab takes its group with it. Keep the group for ⇧⌘T,
        // whether this is a single close or the last tab of a bulk close.
        if let id = group(of: tab),
           tabs(in: id).count == 1,
           let at = tabGroups.firstIndex(where: { $0.id == id }) {
            closedGroups[id] = (tabGroups[at], at)
        }
        ghosts.append(Ghost(
            url: url,
            title: tab.title,
            index: index,
            groupID: tab.groupID,
            partner: partner,
            onLeft: onLeft,
            was: tab.id,
            batch: batching?.id,
            kind: batching?.kind ?? .clear,
            muted: tab.muted,
            keepsake: tab.keepsake.map(Keepsake.init),
            name: tab.name
        ))
        // ⌘Z's to undo, while it stays the last thing done. The row is read
        // once the close is through: a tab in front still to be chosen, a
        // bulk close's other tabs still to go.
        if let id = ghosts.last?.id {
            Browser.lastClose = LastClose(browser: self, ghost: id)
            Browser.lastMove = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, Browser.lastClose?.ghost == id else {
                    return
                }
                Browser.lastClose?.scene = self.closeScene
            }
        }
        // Twelve steps back, a Clear counting as one: its tabs come back
        // together or not at all, however many there were.
        var steps = Set<UUID>()
        let count = ghosts.reduce(0) { total, ghost in
            guard let batch = ghost.batch else {
                return total + 1
            }
            return steps.insert(batch).inserted ? total + 1 : total
        }
        if count > 12, let oldest = ghosts.first {
            if let batch = oldest.batch {
                ghosts.removeAll { $0.batch == batch }
            } else {
                ghosts.removeFirst()
            }
        }
        closedGroups = closedGroups.filter { id, _ in ghosts.contains { $0.groupID == id } }
    }

    /// Recently Closed is a list of where you have been, too: cleared with
    /// the history, the tabs closed since `cutoff` (nil: all of them) go
    /// from History › Recently Closed, ⇧⌘T and ⌘Z (#749). A bulk close goes
    /// whole if any of it was in the range, as it comes back whole.
    func forgetClosed(since cutoff: Date?) {
        let gone = ghosts.filter { ghost in cutoff.map { ghost.at >= $0 } ?? true }
        guard !gone.isEmpty else {
            return
        }
        let batches = Set(gone.compactMap(\.batch))
        let ids = Set(gone.map(\.id))
        ghosts.removeAll { ids.contains($0.id) || $0.batch.map(batches.contains) == true }
        if let last = Browser.lastClose, last.browser === self, !ghosts.contains(where: { $0.id == last.ghost }) {
            Browser.lastClose = nil
        }
        closedGroups = closedGroups.filter { id, _ in ghosts.contains { $0.groupID == id } }
    }

    /// Dragged from one place in the row to another.
    func move(_ tab: Tab, to index: Int) {
        guard tabs.indices.contains(index) else {
            return
        }
        let target = tabs[index]
        let representative = split(for: target)?.left ?? target.id
        guard let destination = displayedTabs.firstIndex(where: { $0.id == representative }) else {
            return
        }
        moveDisplayedTab(tab, to: destination)
    }

    /// Put a tab in another space. If its store changes, ask only when the
    /// page has unsaved form entries; the new view then opens in that space.
    func move(_ tab: Tab, toSpace id: UUID, then: (() -> Void)? = nil) {
        guard prefs.usesSpaces,
              id != spaceID,
              spaces.contains(where: { $0.id == id }),
              tabs.contains(where: { $0.id == tab.id }),
              !tab.bench,
              tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        else {
            return
        }

        let complete: () -> Void = { [weak self, weak tab] in
            guard let self, let tab, self.finishMove(tab, toSpace: id) else {
                return
            }
            then?()
        }
        guard !tab.shy, tab.store !== Spaces.store(for: id) else {
            complete()
            return
        }
        let from = spaceID
        tab.unsaved { [weak self, weak tab] unsaved in
            guard let self,
                  let tab,
                  self.spaceID == from,
                  self.tabs.contains(where: { $0.id == tab.id }),
                  let destination = self.spaces.first(where: { $0.id == id })
            else {
                return
            }
            if unsaved {
                Ask.sure(
                    "Move Tab?",
                    detail: "This page has unsaved form entries. It will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                    confirm: "Move",
                    then: complete
                )
            } else {
                complete()
            }
        }
    }

    /// Group menu › Move Group to Space: every tab of a group, in its order,
    /// into another space, where it is the same group — its name, folded or
    /// not — after that space's own groups. As Move to Space for one tab: a
    /// space with other sign-ins asks first only when a page has unsaved
    /// form entries, once for the group.
    func move(group id: UUID, toSpace target: UUID) {
        guard prefs.usesSpaces,
              target != spaceID,
              let destination = spaces.first(where: { $0.id == target }),
              let group = tabGroups.first(where: { $0.id == id })
        else {
            return
        }
        let members = tabs.filter {
            $0.groupID == id && $0.pin == nil && !$0.bench
                && $0.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        guard !members.isEmpty else {
            return
        }
        let from = spaceID
        let complete: () -> Void = { [weak self] in
            guard let self, self.spaceID == from else {
                return
            }
            self.finishGroupMove(
                group,
                members.filter { tab in self.tabs.contains { $0.id == tab.id } },
                to: destination
            )
        }
        let store = Spaces.store(for: target)
        guard members.contains(where: { !$0.shy && $0.store !== store }) else {
            return complete()
        }
        // Any page with something typed and not sent, asked once.
        var unsaved = false
        let asked = DispatchGroup()
        for tab in members where !tab.shy && tab.store !== store {
            asked.enter()
            tab.unsaved {
                if $0 {
                    unsaved = true
                }
                asked.leave()
            }
        }
        asked.notify(queue: .main) {
            guard unsaved else {
                return complete()
            }
            Ask.sure(
                "Move Group?",
                detail: "A page in this group has unsaved form entries. The group will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                confirm: "Move",
                then: complete
            )
        }
    }

    private func finishGroupMove(_ group: TabGroup, _ members: [Tab], to destination: Space) {
        guard !members.isEmpty else {
            return
        }
        // The tab on screen goes with the group: the one after the group
        // comes to the front instead, or the one before it, not each of the
        // group's tabs in turn on the way out.
        if let activeID, members.contains(where: { $0.id == activeID }) {
            let ids = Set(members.map(\.id))
            let at = tabs.firstIndex { $0.id == activeID } ?? 0
            let after = tabs[at...].first { !ids.contains($0.id) && standsInRow($0) }
            let before = tabs[..<at].last { !ids.contains($0.id) && standsInRow($0) }
            if let next = after ?? before {
                select(next, floatPrevious: false)
            }
        }
        for tab in members {
            finishMove(tab, toSpace: destination.id, group: group, quietly: true)
        }
        writeSession(now: true)
        if let row = parked[destination.id] {
            writeSession(now: true, space: destination.id, row: row)
        }
        announce("Moved \(group.name) to \(destination.name)")
    }

    /// Folder menu › Move Folder to Space: a pinned-rows folder, the folders
    /// inside it and the pins in them, into another space, where they are the
    /// same folders — names, nesting, fold — at the top after its own, the
    /// pins in their order. Pins that can't go stay here at the top of the
    /// rows, as Delete Folder leaves them. As Move Group to Space, a space
    /// with other sign-ins asks first only when a page has unsaved form
    /// entries, once for the folder.
    func move(pinFolder id: UUID, toSpace target: UUID, then: (() -> Void)? = nil) {
        guard prefs.usesSpaces,
              prefs.showsPinFolders,
              !privateWindow,
              target != spaceID,
              let destination = spaces.first(where: { $0.id == target }),
              let folder = pinFolders.first(where: { $0.id == id })
        else {
            return
        }
        let subtree = pinFolderSubtree(id)
        let members = tabs.filter { $0.pin != nil && $0.pinFolder.map(subtree.contains) == true }
        let movable = members.filter {
            takesFolder($0) && !$0.bench
                && $0.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        let from = spaceID
        let complete: () -> Void = { [weak self] in
            guard let self, self.spaceID == from else {
                return
            }
            // The folders first, so the pins arriving find theirs there.
            let carried = PinTree.carrying(id, from: self.pinFolders, onto: PinFolders.folders(target))
            PinFolders.set(target, carried.there, from: self)
            let going = movable.filter { tab in self.tabs.contains { $0.id == tab.id } }
            // The tab on screen goes with them: the nearest one staying comes
            // to the front, not each of the pins in turn on the way out.
            if let activeID = self.activeID, going.contains(where: { $0.id == activeID }) {
                let ids = Set(going.map(\.id))
                let at = self.tabs.firstIndex { $0.id == activeID } ?? 0
                let after = self.tabs[at...].first { !ids.contains($0.id) && self.standsInRow($0) }
                let before = self.tabs[..<at].last { !ids.contains($0.id) && self.standsInRow($0) }
                if let next = after ?? before {
                    self.select(next, floatPrevious: false)
                }
            }
            for tab in going {
                self.finishMove(tab, toSpace: target, quietly: true, keepingFolder: true)
            }
            for tab in members where !going.contains(where: { $0.id == tab.id }) {
                tab.pinFolder = nil
            }
            if let editing = self.editingPinFolder, subtree.contains(editing) {
                self.editingPinFolder = nil
            }
            self.objectWillChange.send()
            PinFolders.set(self.spaceID, carried.left, from: self)
            self.arrangePinFolders()
            self.writeSession(now: true)
            if let row = self.parked[target] {
                self.writeSession(now: true, space: target, row: row)
            }
            self.announce("Moved \(folder.name) to \(destination.name)")
            then?()
        }
        let store = Spaces.store(for: target)
        guard movable.contains(where: { !$0.shy && $0.store !== store }) else {
            return complete()
        }
        var unsaved = false
        let asked = DispatchGroup()
        for tab in movable where !tab.shy && tab.store !== store {
            asked.enter()
            tab.unsaved {
                if $0 {
                    unsaved = true
                }
                asked.leave()
            }
        }
        asked.notify(queue: .main) {
            guard unsaved else {
                return complete()
            }
            Ask.sure(
                "Move Folder?",
                detail: "A page in this folder has unsaved form entries. The folder will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                confirm: "Move",
                then: complete
            )
        }
    }

    /// Move to Space with several tabs picked: each goes as Move to Space
    /// takes one, and a space with other sign-ins asks first only when a
    /// page has unsaved form entries, once for all of them.
    func move(_ moving: [Tab], toSpace id: UUID, then: (() -> Void)? = nil) {
        guard prefs.usesSpaces,
              id != spaceID,
              let destination = spaces.first(where: { $0.id == id })
        else {
            return
        }
        let members = moving.filter { tab in
            tabs.contains { $0.id == tab.id } && !tab.bench && !tab.everywhere
                && tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        guard !members.isEmpty else {
            return
        }
        let from = spaceID
        let complete: () -> Void = { [weak self] in
            guard let self, self.spaceID == from else {
                return
            }
            let going = members.filter { tab in self.tabs.contains { $0.id == tab.id } }
            guard !going.isEmpty else {
                return
            }
            // The tab on screen goes too: the nearest one staying comes to
            // the front, not each of the moving tabs in turn on the way out.
            if let activeID = self.activeID, going.contains(where: { $0.id == activeID }) {
                let ids = Set(going.map(\.id))
                let at = self.tabs.firstIndex { $0.id == activeID } ?? 0
                let after = self.tabs[at...].first { !ids.contains($0.id) && self.standsInRow($0) }
                let before = self.tabs[..<at].last { !ids.contains($0.id) && self.standsInRow($0) }
                if let next = after ?? before {
                    self.select(next, floatPrevious: false)
                }
            }
            for tab in going {
                self.finishMove(tab, toSpace: id, quietly: true)
            }
            self.writeSession(now: true)
            if let row = self.parked[id] {
                self.writeSession(now: true, space: id, row: row)
            }
            self.announce("Moved \(going.count) tabs to \(destination.name)")
            then?()
        }
        let store = Spaces.store(for: id)
        guard members.contains(where: { !$0.shy && $0.store !== store }) else {
            return complete()
        }
        var unsaved = false
        let asked = DispatchGroup()
        for tab in members where !tab.shy && tab.store !== store {
            asked.enter()
            tab.unsaved {
                if $0 {
                    unsaved = true
                }
                asked.leave()
            }
        }
        asked.notify(queue: .main) {
            guard unsaved else {
                return complete()
            }
            Ask.sure(
                "Move Tabs?",
                detail: "A page among these tabs has unsaved form entries. They will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                confirm: "Move",
                then: complete
            )
        }
    }

    /// A tab carried from one space's panel to another's (SpacesSpread.swift):
    /// from the space on screen, Move to Space as it is; from any other, out
    /// of that space's row and into the other's, or onto the screen's row,
    /// reopening with the other's sign-ins where they differ, as Move to
    /// Space reopens it, and asking first only when the page has unsaved
    /// form entries. Not a pin: a pin is its space's, in its pins' list.
    func move(_ tab: Tab, from source: UUID, toSpace target: UUID, then: (() -> Void)? = nil) {
        guard prefs.usesSpaces,
              !privateWindow,
              source != target,
              tab.pin == nil,
              !tab.everywhere,
              !tab.bench,
              spaces.contains(where: { $0.id == target }),
              tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        else {
            return
        }
        if source == spaceID {
            return move(tab, toSpace: target, then: then)
        }
        guard parked[source]?.tabs.contains(where: { $0.id == tab.id }) == true,
              let destination = spaces.first(where: { $0.id == target }) else {
            return
        }
        let complete: () -> Void = { [weak self, weak tab] in
            guard let self,
                  let tab,
                  self.parked[source]?.tabs.contains(where: { $0.id == tab.id }) == true else {
                return
            }
            self.finishParkedMove(tab, from: source, to: destination)
            then?()
        }
        guard !tab.shy, tab.store !== Spaces.store(for: target) else {
            return complete()
        }
        tab.unsaved { unsaved in
            guard unsaved else {
                return complete()
            }
            Ask.sure(
                "Move Tab?",
                detail: "This page has unsaved form entries. It will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                confirm: "Move",
                then: complete
            )
        }
    }

    /// A tab's cross on a space's panel (SpacesSpread.swift): on screen,
    /// closed as the column's cross closes it; in a space off screen, taken
    /// out of that space's row, its neighbour in front there if it was, and
    /// kept for ⇧⌘T as any tab closed is. Not a pin, which is put down rather
    /// than closed, and only where it stands.
    func closeFromSpread(_ id: UUID, in space: UUID) {
        if space == spaceID {
            guard let tab = tabs.first(where: { $0.id == id }), tab.pin == nil else {
                return
            }
            return close(tab)
        }
        guard let tab = parked[space]?.tabs.first(where: { $0.id == id }),
              tab.pin == nil,
              tab.reviewMarkdownChanges(),
              var row = parked[space],
              let index = row.tabs.firstIndex(where: { $0 === tab }) else {
            return
        }
        row.tabs.remove(at: index)
        let pair = row.splits.first { $0.contains(id) }
        row.splits.removeAll { $0.contains(id) }
        if row.active == id {
            let partner = pair.flatMap { pair in row.tabs.first { $0.id == pair.partner(of: id) } }
            let after = row.tabs[index...].first { $0.pin == nil }
            let before = row.tabs[..<index].last { $0.pin == nil }
            row.active = (partner ?? after ?? before ?? row.tabs.first)?.id
        }
        parked[space] = row
        remember(tab, at: index)
        tab.close()
        writeSession(now: true, space: space, row: row)
    }

    /// The move itself, for a tab in a space not on screen: its pair, group
    /// and folder stay behind, as finishMove leaves them; the one in front
    /// there, if it was that, passes to its neighbour.
    private func finishParkedMove(
        _ tab: Tab,
        from source: UUID,
        to destination: Space,
        group: TabGroup? = nil,
        quietly: Bool = false
    ) {
        guard var from = parked[source], let index = from.tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        from.tabs.remove(at: index)
        from.splits.removeAll { $0.contains(tab.id) }
        if from.active == tab.id {
            let after = from.tabs[index...].first { $0.pin == nil }
            let before = from.tabs[..<index].last { $0.pin == nil }
            from.active = (after ?? before ?? from.tabs.first)?.id
        }
        // A group lasts as long as its tabs: left empty there, it goes.
        if let left = tab.groupID, !from.tabs.contains(where: { $0.groupID == left }) {
            from.groups = (from.groups ?? readRow(source).groups)?.filter { $0.id != left }
        }
        parked[source] = from
        // Its group stays behind, unless the whole group is going, which
        // goes along as it is (moveGroup(_:from:toSpace:)).
        tab.groupID = group?.id
        tab.pinFolder = nil
        tab.rehome(in: destination.id)
        if destination.id == spaceID {
            // Onto the row on screen, last, and not brought to the front:
            // the panels are what is being looked at.
            if let group, !tabGroups.contains(where: { $0.id == group.id }) {
                tabGroups.append(group)
            }
            prepare(tab)
            tabs.append(tab)
            if activeID == nil {
                activeID = tab.id
            }
            if !quietly {
                writeSession(now: true)
            }
        } else {
            var row = parked[destination.id] ?? loadRow(destination.id)
            if let group {
                var groups = row.groups ?? readRow(destination.id).groups ?? []
                if !groups.contains(where: { $0.id == group.id }) {
                    groups.append(group)
                }
                row.groups = groups
            }
            row.tabs.append(tab)
            if row.active == nil {
                row.active = tab.id
            }
            parked[destination.id] = row
            if !quietly {
                writeSession(now: true, space: destination.id, row: row)
            }
        }
        guard !quietly else {
            return
        }
        writeSession(now: true, space: source, row: from)
        announce("Moved to \(destination.name)")
    }

    /// A group carried from one space's panel to another's (SpacesSpread.swift):
    /// every tab of it, in its order, into the other space, where it is the
    /// same group, its name, colour and fold kept, after that space's own.
    /// From the space on screen, Move Group to Space as it is; from any other,
    /// each tab as a tab carried from there goes, asked once over unsaved form
    /// entries. One with no tabs yet (Add new Group) goes as its heading alone.
    func moveGroup(_ id: UUID, from source: UUID, toSpace target: UUID) {
        guard prefs.usesSpaces,
              prefs.usesTabGroups,
              !privateWindow,
              source != target,
              let destination = spaces.first(where: { $0.id == target }) else {
            return
        }
        let sourceGroups = source == spaceID ? tabGroups : parked[source]?.groups ?? readRow(source).groups ?? []
        guard let group = sourceGroups.first(where: { $0.id == id }) else {
            return
        }
        let row = source == spaceID ? tabs : parked[source]?.tabs ?? []
        let members = row.filter {
            $0.groupID == id && $0.pin == nil && !$0.bench && !$0.everywhere
                && $0.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }
        guard !members.isEmpty else {
            return moveEmptyGroup(group, from: source, to: target)
        }
        if source == spaceID {
            return move(group: id, toSpace: target)
        }
        let complete: () -> Void = { [weak self] in
            guard let self else {
                return
            }
            let going = members.filter { tab in self.parked[source]?.tabs.contains { $0.id == tab.id } == true }
            guard !going.isEmpty else {
                return
            }
            for tab in going {
                self.finishParkedMove(tab, from: source, to: destination, group: group, quietly: true)
            }
            if let from = self.parked[source] {
                self.writeSession(now: true, space: source, row: from)
            }
            if target == self.spaceID {
                self.writeSession(now: true)
            } else if let to = self.parked[target] {
                self.writeSession(now: true, space: target, row: to)
            }
            self.announce("Moved \(group.name) to \(destination.name)")
        }
        let store = Spaces.store(for: target)
        guard members.contains(where: { !$0.shy && $0.store !== store }) else {
            return complete()
        }
        var unsaved = false
        let asked = DispatchGroup()
        for tab in members where !tab.shy && tab.store !== store {
            asked.enter()
            tab.unsaved {
                if $0 {
                    unsaved = true
                }
                asked.leave()
            }
        }
        asked.notify(queue: .main) {
            guard unsaved else {
                return complete()
            }
            Ask.sure(
                "Move Group?",
                detail: "A page in this group has unsaved form entries. The group will reopen in “\(destination.name)” with that Space’s sign-ins, so the entries may be lost.",
                confirm: "Move",
                then: complete
            )
        }
    }

    /// A group with no tabs yet carried to another space: its heading
    /// alone, out of the one and after the other's groups. Kept, as any
    /// empty group, until a tab is in it or Search starts again.
    private func moveEmptyGroup(_ group: TabGroup, from source: UUID, to target: UUID) {
        if source == spaceID {
            tabGroups.removeAll { $0.id == group.id }
        } else {
            var row = parked[source] ?? loadRow(source)
            row.groups = (row.groups ?? readRow(source).groups ?? []).filter { $0.id != group.id }
            parked[source] = row
        }
        if target == spaceID {
            if !tabGroups.contains(where: { $0.id == group.id }) {
                tabGroups.append(group)
            }
        } else {
            var row = parked[target] ?? loadRow(target)
            var groups = row.groups ?? readRow(target).groups ?? []
            if !groups.contains(where: { $0.id == group.id }) {
                groups.append(group)
            }
            row.groups = groups
            parked[target] = row
        }
    }

    @discardableResult
    private func finishMove(
        _ tab: Tab,
        toSpace id: UUID,
        group: TabGroup? = nil,
        quietly: Bool = false,
        spacesOff: Bool = false,
        keepingFolder: Bool = false
    ) -> Bool {
        guard prefs.usesSpaces || spacesOff,
              !privateWindow,
              id != spaceID,
              let destination = spaces.first(where: { $0.id == id }),
              let index = tabs.firstIndex(where: { $0.id == tab.id })
        else {
            return false
        }
        if let web = tab.built {
            cancelDisplay(for: web)
        }
        // Its peek, hidden or not, doesn't follow it to another space.
        closePeek(for: tab)
        let partner = split(for: tab).flatMap { pair in tabs.first { $0.id == pair.partner(of: tab.id) } }
        leaveSplit(tab)

        if floating == tab.id {
            land()
        }
        if pictured == tab.id {
            pictured = nil
        }
        if editingTab == tab.id {
            cancelTabEdit()
        }
        if activeID == tab.id {
            if let partner {
                select(partner, floatPrevious: false)
            } else if tabs.count > 1 {
                select(tabs[index == tabs.count - 1 ? index - 1 : index + 1], floatPrevious: false)
            } else {
                activeID = nil
            }
        }
        tabs.remove(at: index)
        removeEmptyGroup(tab.groupID)
        if tabs.isEmpty {
            adopt(Tab(configuration: Web.configuration(space: spaceID)))
        }

        tab.rehome(in: id)
        // Its group stays behind: the space it goes to has groups of its own
        // — unless the whole group is going (Move Group to Space).
        tab.groupID = group?.id
        var row = parked[id] ?? loadRow(id)
        if let group {
            var groups = row.groups ?? readRow(id).groups ?? []
            if !groups.contains(where: { $0.id == group.id }) {
                groups.append(group)
            }
            row.groups = groups
        }
        // A pin is that space's pin from now on, in pins.json too: kept only
        // in its row, the next look at the space's pins (another window's
        // change, a change to the shared pins, or a relaunch before the space
        // was opened) found it in no list and closed it.
        // Squares ahead of rows there too (see Browser.tiered).
        // Its folder stays behind, as its group does: at the top of the rows
        // there — unless the whole folder is going (Move Folder to Space).
        if !keepingFolder {
            tab.pinFolder = nil
        }
        if tab.pin != nil, !tab.everywhere, let pin = pinDefs([tab]).first {
            let defs = Pins.defs(id).filter { $0.id != pin.id } + [pin]
            Pins.set(id, defs.filter { $0.listed != true } + defs.filter { $0.listed == true }, from: self)
        }
        let squares = row.tabs.filter { $0.pin != nil && !$0.listed }.count
        let pins = row.tabs.firstIndex { $0.pin == nil } ?? row.tabs.count
        let place = tab.pin == nil ? row.tabs.count : (tab.listed ? pins : squares)
        row.tabs.insert(tab, at: place)
        if row.active == nil {
            row.active = tab.id
        }
        parked[id] = row

        guard !quietly else {
            return true
        }
        writeSession(now: true)
        writeSession(now: true, space: id, row: row)
        announce("Moved to \(destination.name)")
        return true
    }

    /// Personal's home moved to another space while spaces are off (iCloud
    /// sync taking the first space the other devices show, idea 1457): this
    /// window, showing the old home, goes to the new one, and the tabs open
    /// here go with it, groups and all, the one in front still in front.
    /// Nothing is left behind but an empty tab, which goes with the row.
    /// Only between spaces signed in alike, so no page reopens signed out.
    func followHome(from old: UUID) {
        let home = homeSpaceID
        guard !isPopup,
              !websitePopup,
              !prefs.usesSpaces,
              spaceID == old,
              home != old,
              spaces.contains(where: { $0.id == home }),
              Spaces.store(for: home) === Spaces.store(for: old)
        else {
            return
        }
        let front = activeID
        let groups = tabGroups
        let going = tabs.filter { $0.pin == nil && !$0.bench && !($0.isBlank && $0.pending == nil) }
        for tab in going {
            finishMove(tab, toSpace: home, group: groups.first { $0.id == tab.groupID }, quietly: true, spacesOff: true)
        }
        if let front, parked[home]?.tabs.contains(where: { $0.id == front }) == true {
            parked[home]?.active = front
        }
        enter(home)
        // The old home's row, an empty tab at most now: closed, as spaces
        // turned off close the others' (leaveSpaces), and its file emptied
        // after the row enter() wrote, so nothing comes back from it.
        for tab in parked.removeValue(forKey: old)?.tabs ?? [] {
            tab.close()
        }
        writeRow(old, Session.Shape(tabs: [], active: 0), now: true)
        writeSession(now: true)
    }

    // MARK: - a tab to another window

    /// Whether Move to Window can take the tab there: another window of
    /// this profile, and the private window only for a private tab. Never
    /// out of the private window, the one place its tabs are kept.
    func acceptsMove(of tab: Tab, to destination: Browser) -> Bool {
        !privateWindow && destination !== self && !destination.isPopup && destination.profileID == profileID
            && (!destination.privateWindow || tab.shy)
    }

    /// The tab's menu: Move to New Window, or to another window. The tab
    /// goes as it is, page and all, into the other window's row after the
    /// tab it's on, in front there; into a space with other sign-ins it
    /// reopens with those, as Move to Space does. Not a pin: pins are
    /// already in every window.
    func moveToWindow(_ tab: Tab, _ target: Browser?, at point: NSPoint? = nil) {
        moveToWindow([tab], target, at: point)
    }

    /// Several tabs carried together: receive all of them before opening the
    /// new window, so one drag makes one destination and keeps their order.
    func moveToWindow(
        _ moving: [Tab],
        _ target: Browser?,
        at point: NSPoint? = nil,
        checkDraft: @MainActor (Tab, @escaping (Bool) -> Void) -> Void = { $0.unsaved($1) }
    ) {
        func canMove() -> Bool {
            guard !retired, !shut, !moving.isEmpty, moving.allSatisfy({ tab in
                tab.pin == nil && !tab.bench && tabs.contains { $0 === tab }
            }) else {
                return false
            }
            guard let target else {
                return !privateWindow && (tabs.count > 1 || moving.contains { !$0.isBlank })
            }
            return target !== self && !target.retired && !target.shut && moving.allSatisfy {
                acceptsMove(
                    of: $0,
                    to: target
                )
            }
        }
        guard canMove() else {
            return
        }

        // A new window opens in this space. In an existing window only pages
        // rebuilt with different sign-ins can lose a draft. A twin brings the
        // other window to this space instead, leaving the page here.
        let from = spaceID, to = target?.spaceID ?? spaceID
        let store = Spaces.store(for: to)
        let checking = moving.filter { tab in
            guard let target, !tab.shy, tab.store !== store, tab.built != nil else {
                return false
            }
            return !canShowTwin(tab, in: target)
        }
        guard let target, !checking.isEmpty else {
            finishWindowMove(moving, target, at: point)
            return
        }

        // Keep the whole selection in place until the pages have answered
        // and the user has agreed. Either window might have changed by then.
        func stillHere() -> Bool {
            spaceID == from && target.spaceID == to && Spaces.store(for: to) === store && canMove()
        }
        func go() {
            guard stillHere() else {
                return
            }
            finishWindowMove(moving, target, at: point)
        }
        var unsaved = false
        var left = checking.count
        for tab in checking {
            checkDraft(tab) { typed in
                if typed {
                    unsaved = true
                }
                left -= 1
                guard left == 0 else {
                    return
                }
                guard unsaved else {
                    return go()
                }
                guard stillHere() else {
                    return
                }
                Ask.sure(
                    moving.count == 1 ? "Move Tab?" : "Move Tabs?",
                    detail: "A page with unsaved form entries will reopen in “\(target.space.name)” with that Space’s sign-ins. The entries may be lost.",
                    confirm: "Move",
                    then: go
                )
            }
        }
    }

    private func finishWindowMove(_ moving: [Tab], _ target: Browser?, at point: NSPoint?) {
        let destination = target ?? Browser(record: newWindowRecord())
        for tab in moving {
            // With Same tabs in every window, it is there already: that window
            // goes to it, and this one keeps it (see Twins.swift).
            if !showTwin(tab, in: destination) {
                detach(tab)
                destination.receive(tab)
            }
        }
        if target == nil {
            // Dragged out: the new window where the tab was let go, its row
            // under the hand.
            let frame = point.map { p -> NSRect in
                let size = window?.frame.size ?? NSSize(width: 1180, height: 780)
                let placed = NSRect(x: p.x - 120, y: p.y - size.height + 20, width: size.width, height: size.height)
                // Inside the screen it lands on: let go over a page near the
                // bottom of the screen, a window this size hung off it.
                guard let screen = (NSScreen.screens.first { $0.frame.contains(p) } ?? window?.screen)?.visibleFrame
                else {
                    return placed
                }
                return Browser.keep(placed, in: screen)
            }
            Browsers.open(destination, frame: frame)
        } else {
            destination.window?.makeKeyAndOrderFront(nil)
        }
    }

    /// A tab dragged out of the row and let go outside this window: into
    /// the window it was let go over, or a new one there, as in Chrome and
    /// Safari. False when it was let go over this window, where the drag
    /// keeps its meaning, or can't leave (a pin).
    ///
    /// `tearing`: pulled down out of the row across the top, or out to the
    /// side of the column, and let go over this window's own page: a window
    /// of its own there too, as Chrome and Safari do (#734). A window that fills the screen has no outside to
    /// let go in, so before, a tab couldn't leave it by dragging at all.
    /// Another Search window in front of the page there takes it instead.
    func dragOut(_ tab: Tab, at point: NSPoint = NSEvent.mouseLocation, tearing: Bool = false) -> Bool {
        guard tab.pin == nil, !tab.bench, !privateWindow else {
            return false
        }
        let past = isPastEdge(point)
        guard past || tearing else {
            return false
        }
        // The tabs picked with it go along (#2042); a tab alone goes alone,
        // its split's other page staying here as before (carried would bring it).
        let picked = pickedTabs
        let moving = picked.count > 1 && picked.contains(where: { $0.id == tab.id })
            ? carried(with: tab).filter { $0.pin == nil && !$0.bench } : [tab]
        guard !moving.isEmpty else {
            return false
        }
        let takes = { (destination: Browser) in moving.allSatisfy { self.acceptsMove(of: $0, to: destination) } }
        // A window that can't take them is passed over, as a popup is. Over
        // this one, only a window in front of it at that point counts.
        let over: Browser?
        if past {
            over = Browsers.all.first { $0.isOpen && takes($0) && $0.window?.frame.contains(point) == true }
        } else {
            over = Browser.front(
                at: point,
                among: Browsers.all.filter { $0.isOpen && $0.window?.frame.contains(point) == true }
            )
            .flatMap { $0 !== self && takes($0) ? $0 : nil }
        }
        guard canTearOff(moving, to: over) else {
            return false
        }
        // After the drag has let go, not inside it.
        DispatchQueue.main.async { [weak self] in self?.moveToWindow(moving, over, at: point) }
        return true
    }

    /// Whether `moving`, dragged out, can leave this window for `over`, or
    /// for a new window when nil. Into a new window, a real page can go even
    /// as the last tab, a blank tab taking its place here, as Move to New
    /// Window does (#2036); a lone blank tab stays put.
    func canTearOff(_ moving: [Tab], to over: Browser?) -> Bool {
        over != nil || tabs.count > moving.count || moving.contains { !$0.isBlank }
    }

    /// Of the windows at a point, the one in front.
    static func front(at point: NSPoint, among browsers: [Browser]) -> Browser? {
        let order = NSApp.orderedWindows
        return browsers.min { a, b in
            (a.window.flatMap { order.firstIndex(of: $0) } ?? .max) <
                (b.window.flatMap { order.firstIndex(of: $0) } ?? .max)
        }
    }

    /// A window's frame moved as little as it takes to sit inside `screen`;
    /// one larger than the screen keeps its top left corner on it.
    nonisolated static func keep(_ frame: NSRect, in screen: NSRect) -> NSRect {
        var kept = frame
        kept.origin.x = min(max(frame.minX, screen.minX), max(screen.minX, screen.maxX - frame.width))
        kept.origin.y = max(min(frame.minY, screen.maxY - frame.height), screen.minY)
        if kept.maxY > screen.maxY {
            kept.origin.y = screen.maxY - frame.height
        }
        return kept
    }

    /// Out of this window, with a little slack: a tab let go there leaves it.
    func isPastEdge(_ point: NSPoint) -> Bool {
        guard let window else {
            return false
        }
        return !window.frame.insetBy(dx: -12, dy: -12).contains(point)
    }

    /// A lifted tab's small window was closed, or the tab was kept: the
    /// space it came from forgets it. The space on screen and a parked one
    /// are written again without it. One only on disk loses the entry
    /// written for this tab, found by its mark (Session.Entry.lifted): two
    /// tabs can have the same address, and only one of them was lifted.
    func dropLifted(_ tab: Tab, from space: UUID) {
        if space == spaceID {
            writeSession(now: true)
        } else if let row = parked[space] {
            writeSession(now: true, space: space, row: row)
        } else {
            var saved = readRow(space)
            let count = saved.tabs.count
            saved.tabs.removeAll { $0.lifted == tab.id }
            // Not there, as in a space deleted since: nothing to write.
            if saved.tabs.count < count {
                writeRow(space, saved, now: true)
            }
        }
    }

    /// Whether Open in Small Window can take this tab: a page of the row,
    /// not a pin (the row's), not a private tab, and a bench tab only on a
    /// test run. The menus ask this too, so they agree with what it does.
    func liftable(_ tab: Tab) -> Bool {
        !isPopup && tab.pin == nil && !tab.shy && tab.isWeb && (!tab.bench || Store.testing)
            && tabs.contains { $0.id == tab.id }
    }

    /// A lifted tab's small window closed: ⇧⌘T brings it back, at the end
    /// of the row, as it would a tab closed there.
    func rememberLifted(_ tab: Tab) {
        remember(tab, at: tabs.count)
    }

    /// Into the small window a link from another app uses (see Little.swift):
    /// the page as it is, beside this window. Open in Search puts it back.
    /// A pin stays: it is the row's. A bench tab only on a test run.
    func openInLittleWindow(_ tab: Tab) {
        guard liftable(tab) else {
            return
        }
        // A tab asleep, or not yet woken since launch, has only its address:
        // the small window draws the page, so the page is loaded first.
        if !tab.wake() {
            tab.revive()
        }
        // Its video, in macOS's picture in picture, comes back into the page
        // first: once out of the row, nothing here could bring it back.
        if pictured == tab.id || tab.inPictureInPicture {
            unpicture(tab)
            // WebKit's answer may come after the tab has left the row.
            tab.setPictureInPicture(false)
        }
        detach(tab)
        LittleWindow.show(tab, for: self, front: !Store.testing, lifted: true)
        writeSession(now: true)
    }

    /// Out of this row, not closed: it is on its way to another window.
    private func detach(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        // Its peek, hidden or not, doesn't follow it to another window.
        closePeek(for: tab)
        if let web = tab.built {
            cancelDisplay(for: web)
        }
        let partner = split(for: tab).flatMap { pair in tabs.first { $0.id == pair.partner(of: tab.id) } }
        leaveSplit(tab)
        if floating == tab.id {
            land()
        }
        if pictured == tab.id {
            pictured = nil
        }
        if editingTab == tab.id {
            cancelTabEdit()
        }
        if activeID == tab.id {
            if let partner {
                select(partner, floatPrevious: false)
            } else if tabs.count > 1 {
                select(tabs[index == tabs.count - 1 ? index - 1 : index + 1], floatPrevious: false)
            } else {
                activeID = nil
            }
        }
        rowKeys[tab.id] = nil
        tabs.remove(at: index)
        removeEmptyGroup(tab.groupID)
        tab.groupID = nil
        if tabs.isEmpty {
            adopt(Tab(configuration: Web.configuration(space: spaceID)))
        }
        writeSession(now: true)
    }

    /// In this row, `incoming` takes `outgoing`'s place: the same tab of
    /// every window's row, its page coming to this window or going to
    /// another (Move the page to the window you're using, see
    /// Twins.takeLivePage). What hangs on the page here goes, as when it
    /// leaves by detach, but its place, its group and its split stay.
    func swap(_ outgoing: Tab, for incoming: Tab) {
        guard let index = tabs.firstIndex(where: { $0.id == outgoing.id }) else {
            return
        }
        closePeek(for: outgoing)
        if let web = outgoing.built {
            cancelDisplay(for: web)
        }
        // A question up over it here is answered no, as when it leaves a
        // pair (letGoOfTwin). One still held goes with the page
        // (handOverQuestions).
        dropQuestions(for: outgoing.id)
        dropCertificateAsks(for: outgoing.id)
        if floating == outgoing.id {
            land()
        }
        if pictured == outgoing.id {
            pictured = nil
        }
        if editingTab == outgoing.id {
            cancelTabEdit()
        }
        prepare(incoming)
        tabs[index] = incoming
        replaceSplitMember(outgoing.id, with: incoming.id)
        if activeID == outgoing.id {
            activeID = incoming.id
        }
        writeSession(now: true)
    }

    /// A tab from another window, in front here. The empty tab a new window
    /// starts with makes way for it.
    func receive(_ tab: Tab) {
        prepare(tab)
        if !tab.shy {
            tab.rehome(in: spaceID)
        }
        let blanks = tabs.filter { $0.isBlank && !$0.bench && split(for: $0) == nil }
        tabs.insert(tab, at: placeForNew())
        select(tab, floatPrevious: false)
        if tabs.count - blanks.count == 1 + pinnedCount {
            for blank in blanks {
                tabs.removeAll { $0 === blank }
                blank.close()
            }
        }
        if let active, active.id == tab.id, tab.asleep {
            _ = tab.wake()
        }
        writeSession(now: true)
    }

    /// A section can be made empty, then filled from a tab's menu.
    @discardableResult
    func addTabGroup(containing tab: Tab) -> UUID {
        let id = UUID()
        tabGroups.append(TabGroup(id: id, name: "Group \(tabGroups.count + 1)", collapsed: false))
        editingGroupID = id
        move(tab, toGroup: id)
        // A tab that can't be in a group (a pin, a private one) leaves none behind.
        removeEmptyGroup(id)
        writeSession(now: true)
        return id
    }

    func renameTabGroup(_ id: UUID, to name: String) {
        guard let index = tabGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }
        tabGroups[index].name = trimmed
        writeSession(now: true)
    }

    func toggleTabGroup(_ id: UUID) {
        guard let index = tabGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        tabGroups[index].collapsed.toggle()
        writeSession(now: true)
    }

    func setTabGroupColour(_ id: UUID, to colour: Int) {
        guard Spaces.colours.indices.contains(colour),
              let index = tabGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        let choice: Int? = colour == 0 ? nil : colour
        guard tabGroups[index].colour != choice else {
            return
        }
        tabGroups[index].colour = choice
        writeSession(now: true)
    }

    /// Fold All Groups / Unfold All Groups, in the space's menu and the View
    /// menu, as in Arc: every group of the space on screen at once, each
    /// keeping its tabs and its place. A folded group still shows the tab in
    /// front if that is one of its own, as one folded by hand does.
    func foldAllGroups(_ fold: Bool) {
        guard tabGroups.contains(where: { $0.collapsed != fold }) else {
            return
        }
        for index in tabGroups.indices where tabGroups[index].collapsed != fold {
            tabGroups[index].collapsed = fold
        }
        writeSession(now: true)
    }

    /// Whether Fold All Groups or Unfold All Groups has anything to do.
    var canFoldAllGroups: Bool {
        prefs.usesTabGroups && tabGroups.contains { !$0.collapsed }
    }
    var canUnfoldAllGroups: Bool {
        prefs.usesTabGroups && tabGroups.contains { $0.collapsed }
    }

    func removeTabGroup(_ id: UUID) {
        guard tabGroups.contains(where: { $0.id == id }) else {
            return
        }
        for tab in tabs where tab.groupID == id {
            tab.groupID = nil
        }
        tabGroups.removeAll { $0.id == id }
        arrangeGroupedTabs()
        if editingGroupID == id {
            editingGroupID = nil
        }
        writeSession(now: true)
    }

    /// Close Group, in a group's menu: the group and every tab in it, each
    /// closed as ⌘W closes it and remembered together, so one ⌘⇧T brings
    /// the group back whole (see closedGroups, reopen(batch:)). The page on screen goes last, as
    /// with Clear, so no neighbour wakes only to be closed.
    func closeTabGroup(_ id: UUID) {
        let going = tabs.filter { $0.groupID == id }
        guard tabGroups.contains(where: { $0.id == id }),
              Tab.reviewMarkdownChanges(in: going),
              let at = tabGroups.firstIndex(where: { $0.id == id }) else {
            return
        }
        closedGroups[id] = (tabGroups[at], at)
        closingTogether(.group) { _ in
            for tab in going where !visibleTabIDs.contains(tab.id) {
                close(tab)
            }
            for tab in going where visibleTabIDs.contains(tab.id) {
                close(tab)
            }
        }
        // The group goes with its last tab; an empty one goes here.
        if tabGroups.contains(where: { $0.id == id }) {
            removeTabGroup(id)
        }
        writeSession(now: true)
    }

    func move(_ tab: Tab, toGroup id: UUID?) {
        guard tabs.contains(where: { $0.id == tab.id }),
              tab.pin == nil,
              !tab.shy,
              !tab.bench,
              id == nil || tabGroups.contains(where: { $0.id == id }) else {
            return
        }
        let previousGroup = tab.groupID
        guard previousGroup != id else {
            return
        }
        // A pair is one place in the row: moved into a group or out of one,
        // both halves go, and stay a pair. Dragged apart in the row, one
        // half leaves on its own (see dropTabIntoStrip).
        let partners = split(for: tab).map { pair in tabs.filter { pair.contains($0.id) && $0.id != tab.id } } ?? []
        tab.groupID = id
        for partner in partners {
            partner.groupID = id
        }
        removeEmptyGroup(previousGroup)
        arrangeGroupedTabs()
        if let id, let index = tabGroups.firstIndex(where: { $0.id == id }) {
            tabGroups[index].collapsed = false
        }
        writeSession(now: true)
    }

    /// Insert relative to a visible member, after removing the carried item.
    /// Assign the completed row once: tabs' normalization must not see a half move.
    /// One step for ⌘Z, the tabs picked with it and all (see undoableMove).
    func move(_ tab: Tab, toGroup target: GroupDropTarget, detaching: Bool = false) {
        undoableMove { carry(tab, toGroup: target, detaching: detaching) }
    }

    private func carry(_ tab: Tab, toGroup target: GroupDropTarget, detaching: Bool) {
        guard tabs.contains(where: { $0 === tab }),
              let groupIndex = tabGroups.firstIndex(where: { $0.id == target.group }) else {
            return
        }
        let moving = detaching ? [tab] : carried(with: tab)
        guard moving.allSatisfy({ $0.pin == nil && !$0.shy && !$0.bench }) else {
            return
        }
        let ids = Set(moving.map(\.id))
        var anchor: Tab?
        if let member = target.member {
            guard let found = tabs.first(where: { $0.id == member }),
                  found.groupID == target.group,
                  found.pin == nil,
                  !found.shy,
                  !found.bench else {
                return
            }
            if ids.contains(member) {
                return
            }
            let pair = split(for: found).flatMap { pair in
                detaching && pair.contains(tab.id) ? nil : pair
            }
            let anchorID = target.after ? pair?.right : pair?.left
            anchor = anchorID.flatMap { id in tabs.first { $0.id == id } } ?? found
        }
        var row = tabs.filter { !ids.contains($0.id) }
        let insertion: Int
        if let anchor, let index = row.firstIndex(where: { $0 === anchor }) {
            insertion = index + (target.after ? 1 : 0)
        } else {
            insertion = row.lastIndex(where: { $0.groupID == target.group }).map { $0 + 1 }
                ?? row.firstIndex(where: { $0.pin == nil }) ?? row.count
        }
        let previous = Set(moving.compactMap(\.groupID))
        if detaching {
            leaveSplit(tab)
        }
        for member in moving {
            member.groupID = target.group
        }
        row.insert(contentsOf: moving, at: insertion)
        tabGroups[groupIndex].collapsed = false
        tabs = row
        for id in previous where id != target.group {
            removeEmptyGroup(id)
        }
        writeSession(now: true)
    }

    /// Carried out of its group and let go among the tabs in none (#1009):
    /// in front of `loose`, or after the last of them. What goes with it
    /// goes too, as into a group: the tabs picked with it, a pair whole. A
    /// group left empty goes, as with Remove from Group.
    func move(_ tab: Tab, outOfGroupBefore loose: Tab.ID?) {
        guard prefs.usesTabGroups, carried(with: tab).contains(where: { group(of: $0) != nil }) else {
            return
        }
        undoableMove { carry(tab, beforeLoose: loose) }
    }

    private func carry(_ tab: Tab, beforeLoose loose: Tab.ID?) {
        guard tabs.contains(where: { $0 === tab }) else {
            return
        }
        let moving = carried(with: tab)
        guard moving.allSatisfy({ $0.pin == nil && !$0.bench }) else {
            return
        }
        let ids = Set(moving.map(\.id))
        var row = tabs.filter { !ids.contains($0.id) }
        let insertion = loose.flatMap { id in
            row.firstIndex {
                $0.id == id && $0.pin == nil &&
                    (!prefs.usesTabGroups || group(of: $0) == nil)
            }
        }
        guard loose == nil || insertion != nil else {
            return
        }
        let previous = Set(moving.compactMap(\.groupID))
        if prefs.usesTabGroups {
            for member in moving {
                member.groupID = nil
            }
        }
        row.insert(contentsOf: moving, at: insertion ?? row.count)
        tabs = row
        if prefs.usesTabGroups {
            for id in previous {
                removeEmptyGroup(id)
            }
        }
        writeSession(now: true)
    }

    /// Reorder only among peers in the displayed section. The underlying
    /// tab row remains flat for keyboard shortcuts and the top strip.
    func move(_ tab: Tab, within group: UUID?, to index: Int) {
        let peers = tabs(in: group).filter(standsInRow)
        guard let from = peers.firstIndex(where: { $0.id == tab.id }),
              peers.indices.contains(index),
              from != index,
              let destination = tabs.firstIndex(where: { $0.id == peers[index].id }) else {
            return
        }
        move(tab, to: destination)
    }

    func moveTabGroup(_ id: UUID, to index: Int) {
        guard let from = tabGroups.firstIndex(where: { $0.id == id }),
              tabGroups.indices.contains(index),
              from != index else {
            return
        }
        tabGroups.move(fromOffsets: IndexSet(integer: from), toOffset: index > from ? index + 1 : index)
        arrangeGroupedTabs()
        writeSession(now: true)
    }

    func placeTab(_ tab: Tab, at destination: RowPlacement.Destination) {
        guard tabs.contains(where: { $0 === tab }), tab.pin == nil, !tab.bench else {
            return
        }
        switch destination {
        case .member(let target):
            guard prefs.usesTabGroups, tabGroups.contains(where: { $0.id == target.group }), !tab.shy else {
                return
            }
            move(tab, toGroup: target)
        case .loose(let anchor):
            undoableMove { carry(tab, beforeLoose: anchor) }
        }
    }

    /// The row in the order it is shown: the pins, each group's tabs in the
    /// groups' order, then the tabs in none. The one place that order is
    /// made, run after every change to the row (see `tabs`) and to a group.
    /// Nothing while groups are off: the row stays as you left it.
    private func arrangeGroupedTabs(_ on: Bool? = nil) {
        guard on ?? prefs.usesTabGroups else {
            return
        }
        let representatives = displayedTabs
        let pins = representatives.filter { $0.pin != nil }
        let buckets = grouping(representatives)
        let grouped = tabGroups.flatMap { buckets[$0.id] ?? [] }
        let ungrouped = buckets[nil] ?? []
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pairs = prefs
            .splitView ? Dictionary(splits.map { ($0.left, $0) }, uniquingKeysWith: { first, _ in first }) : [:]
        let order = (pins + grouped + ungrouped).flatMap { tab -> [Tab] in
            guard let pair = pairs[tab.id] else {
                return [tab]
            }
            return pair.tabs.compactMap { byID[$0] }
        }
        // Setting the row runs this again, which then finds nothing to do.
        guard !order.elementsEqual(tabs, by: { $0.id == $1.id }) else {
            return
        }
        tabs = order
    }

    /// The group a tab is shown in: none for a pin, or for a group this space
    /// doesn't have, which is shown with the loose tabs rather than lost.
    func group(of tab: Tab) -> UUID? {
        guard tab.pin == nil, let id = tab.groupID, tabGroups.contains(where: { $0.id == id }) else {
            return nil
        }
        return id
    }

    func tabs(in group: UUID?) -> [Tab] {
        grouped()[group] ?? []
    }

    /// The row by group, worked out once for as long as the row, its groups
    /// and every tab's group and pin stay as they are (Tab.membership): the
    /// column asks for each group's tabs, and with a few hundred tabs in a
    /// dozen groups each asking walked the whole row again.
    private var groupedRow: (membership: UInt64, buckets: [UUID?: [Tab]])?
    private func grouped() -> [UUID?: [Tab]] {
        if let groupedRow, groupedRow.membership == Tab.membership {
            return groupedRow.buckets
        }
        let buckets = grouping(tabs)
        groupedRow = (Tab.membership, buckets)
        return buckets
    }

    /// The loose tabs among `row`, by the group each is shown in (nil for
    /// none), in one walk of it: `group(of:)` looks through every group.
    private func grouping(_ row: [Tab]) -> [UUID?: [Tab]] {
        let known = Set(tabGroups.map(\.id))
        var buckets: [UUID?: [Tab]] = [:]
        for tab in row where tab.pin == nil {
            let id = tab.groupID.flatMap { known.contains($0) ? $0 : nil }
            buckets[id, default: []].append(tab)
        }
        return buckets
    }

    /// A folded group shows its name alone — and the tab you are on, if it
    /// is in there, so the page on screen always has its place in the row.
    func visibleTabs(in group: TabGroup) -> [Tab] {
        visible(group, among: tabs(in: group.id), off: pairedOff)
    }

    private func visible(_ group: TabGroup, among members: [Tab], off: Set<Tab.ID>) -> [Tab] {
        let shown = members.filter { !off.contains($0.id) }
        return group.collapsed ? shown.filter { $0.id == (activeSplit?.left ?? activeID) } : shown
    }

    /// A group lasts as long as its tabs: the last one gone, it goes too.
    private func removeEmptyGroup(_ id: UUID?) {
        guard let id, !tabs.contains(where: { $0.groupID == id }) else {
            return
        }
        tabGroups.removeAll { $0.id == id }
        if editingGroupID == id {
            editingGroupID = nil
        }
    }

    /// The tabs as they are on screen: with groups on, the ones folded away
    /// in a group are not among them. Tab cycling and selection ranges count
    /// these; number shortcuts also give folded groups a place of their own.
    var shownTabs: [Tab] {
        guard prefs.usesTabGroups else {
            return displayedTabs
        }
        let off = hiddenRowIDs
        let buckets = grouping(tabs)
        return tabs.filter { $0.pin != nil && !off.contains($0.id) }
            + tabGroups.flatMap { visible($0, among: buckets[$0.id] ?? [], off: off) }
            + (buckets[nil] ?? []).filter { !off.contains($0.id) }
    }

    /// Number shortcuts count a folded group once, even while its active tab
    /// is shown below its heading. Other tab navigation keeps using shownTabs.
    /// Number shortcuts and cycling count the same kinds of pins.
    var tabShortcutTargets: [(id: UUID, tab: Tab)] {
        let all = numberedTabs
        return prefs.tabKeyPins == .all && !hidesPins ? all : all.filter { countsForTabKeys($0.tab) }
    }

    /// Never a pin the window leaves out: ⌘1 would go to a page with no
    /// place on screen (see Pinless.swift).
    private func countsForTabKeys(_ tab: Tab) -> Bool {
        !hides(tab) && prefs.tabKeyPins.includes(isPin: tab.pin != nil, shownAsRow: pinnedAsRow(tab))
    }

    private var numberedTabs: [(id: UUID, tab: Tab)] {
        let row = displayedTabs
        guard prefs.usesTabGroups else {
            return row.map { ($0.id, $0) }
        }
        let off = hiddenRowIDs
        let buckets = grouping(tabs)
        // In an open group, a tab holding no page — put away, asleep, or not
        // opened since launch — is drawn dimmed as closed, so ⌘1–9 counts
        // past it, as ⌃Tab does (#1092): ⌘1 went to a group's closed tabs
        // before the open ones under them (#1159). The tab you're on still
        // counts. A folded group is one place while it holds a page, and
        // passed over like those tabs when none of its tabs does (#1186).
        let here = activeID
        let groups = tabGroups.flatMap { group -> [(id: UUID, tab: Tab)] in
            let members = (buckets[group.id] ?? []).filter { !off.contains($0.id) }
            guard group.collapsed else {
                return members.filter { !$0.asleep || $0.id == here }.map { ($0.id, $0) }
            }
            let current = active.flatMap { self.group(of: $0) == group.id ? $0 : nil }
            guard current != nil || members.contains(where: { !$0.asleep }),
                  let tab = current ?? members.max(by: { $0.touched < $1.touched }) else {
                return []
            }
            return [(group.id, tab)]
        }
        return row.filter { $0.pin != nil }.map { ($0.id, $0) }
            + groups
            + (buckets[nil] ?? []).filter { !off.contains($0.id) }.map { ($0.id, $0) }
    }

    @Published var commandHeld = false
    /// The spaces' key held (⌃, or ⌘ with ⌘1–⌘9 on the spaces), for their
    /// numbers on the space buttons (idea 1451).
    @Published var spaceKeysHeld = false

    /// Which space each of ⌃1–⌃9 goes to, by the space's id, while its key
    /// is held, with Show tab numbers on and spaces on: the switch that
    /// numbers the tabs numbers the spaces' buttons too (idea 1451). In the
    /// order the keys count (switchSpace), every profile's in one window.
    /// A number moved to another key in Settings › Shortcuts isn't shown.
    var spaceShortcutNumbers: [UUID: Int] {
        guard prefs.showsTabShortcuts, prefs.usesSpaces, spaceKeysHeld else {
            return [:]
        }
        var numbers: [UUID: Int] = [:]
        for (index, space) in everySpace.prefix(9).enumerated() {
            let id = "spaces.\(index + 1)"
            guard let key = ShortcutStore.shared.key(for: id), key == Command.named(id)?.defaultKey else {
                continue
            }
            numbers[space.id] = index + 1
        }
        return numbers
    }

    /// Only nine hints, worked out once for the window rather than by each tab.
    var tabShortcutNumbers: [UUID: Int] {
        guard prefs.showsTabShortcuts, commandHeld else {
            return [:]
        }
        let shown = tabShortcutTargets
        var numbers = Dictionary(
            uniqueKeysWithValues: shown.prefix(8).enumerated()
                .map { ($0.element.id, $0.offset + 1) }
        )
        if shown.count > 8, let last = shown.last {
            numbers[last.id] = 9
        }
        return numbers
    }

    func clearTabSelection() {
        if !selectedTabIDs.isEmpty {
            selectedTabIDs.removeAll()
        }
        selectionAnchor = nil
    }

    /// Command toggles one tab; Shift picks the visible run from the last
    /// clicked tab (or the active tab when a selection begins). With the
    /// setting on, a pin clicked with ⌘ (and no ⇧) opens a new tab or moves
    /// a wandered tab instead.
    func extendTabSelection(to tab: Tab, modifiers: NSEvent.ModifierFlags) {
        if prefs.pinCommandOpensTab, tab.pin != nil, modifiers.contains(.command), !modifiers.contains(.shift) {
            commandClickPin(tab)
            return
        }
        let shown = selectableTabs.map(\.id)
        guard let end = shown.firstIndex(of: tab.id) else {
            return
        }
        if modifiers.contains(.shift) {
            let startID = selectionAnchor ?? activeID ?? tab.id
            let start = shown.firstIndex(of: startID) ?? end
            let range = Set(shown[min(start, end)...max(start, end)])
            selectedTabIDs = modifiers.contains(.command) ? selectedTabIDs.union(range) : range
            selectionAnchor = shown[start]
        } else if modifiers.contains(.command) {
            if selectedTabIDs.isEmpty,
               let active = activeID,
               shown.contains(active) {
                selectedTabIDs.insert(active)
            }
            if !selectedTabIDs.insert(tab.id).inserted {
                selectedTabIDs.remove(tab.id)
            }
            selectionAnchor = tab.id
        }
    }

    private var selectableTabs: [Tab] {
        shownTabs.flatMap { tab in
            split(for: tab).map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? [tab]
        }
    }

    var visibleSelectedTabCount: Int {
        selectableTabs.filter { selectedTabIDs.contains($0.id) }.count
    }

    var selectedTabLinkCount: Int {
        selectedTabLinks.count
    }

    var selectedTabLinks: [String] {
        selectableTabs.compactMap { tab in
            selectedTabIDs.contains(tab.id) ? tab.address?.absoluteString : nil
        }
    }

    func copySelectedTabLinks(to board: NSPasteboard = .general) {
        let links = selectedTabLinks
        guard !links.isEmpty else {
            return
        }
        board.clearContents()
        board.setString(links.joined(separator: "\n"), forType: .string)
        announce(links.count == 1 ? "1 address copied" : "\(links.count) addresses copied")
    }

    /// ⌃Tab, ⌃⇧Tab: the next tab on screen, round to the first again. It
    /// walks the whole row from the tab you are on, so it finds its way out
    /// even when that tab is one the row doesn't show.
    /// Pins left out by the shortcut setting are passed over, even when
    /// starting from one of those pins.
    func step(_ direction: Int) {
        let shown = Set(shownTabs.filter(countsForTabKeys).map(\.id))
        guard let anchor = activeSplit?.left ?? activeID,
              shown.count > 1 || (shown.count == 1 && !shown.contains(anchor)),
              let here = tabs.firstIndex(where: { $0.id == anchor }) else {
            return
        }
        for n in 1..<tabs.count {
            let next = tabs[((here + direction * n) % tabs.count + tabs.count) % tabs.count]
            if shown.contains(next.id) {
                select(entry(next), taking: true)
                return
            }
        }
    }

    /// Where a key that picks a place in the row lands: a pair's page that
    /// had the keys last, not always its first.
    private func entry(_ tab: Tab) -> Tab {
        guard let pair = split(for: tab),
              pair.left == tab.id,
              let id = pair.focused,
              let focused = tabs.first(where: { $0.id == id }) else {
            return tab
        }
        return focused
    }

    /// ⌘1–8: a tab or folded group in that place, without unfolding it.
    /// The number of the pin you're on takes you back to the tab you were
    /// on before it, unless Settings › Tabs › Advanced › ⌘1–9 always stay on
    /// the tab is on (#2604).
    func select(index: Int) {
        let targets = tabShortcutTargets
        guard targets.indices.contains(index) else {
            return
        }
        let tab = entry(targets[index].tab)
        if prefs.pinNumberGoesBack,
           !prefs.tabNumberStays,
           tab.pin != nil,
           activeID == tab.id,
           let back = tabBefore(tab) {
            select(back, taking: true)
            return
        }
        // The number of the tab you're on, its video full screen elsewhere:
        // the video front, as a click on its row (FullScreenReturn.swift).
        if tab.id == activeID, FullScreenReturn.front(tab) {
            return
        }
        select(tab, unfoldGroup: false, taking: true)
    }

    /// The tab last left that is still in the row, other than `tab`.
    /// `awake`: never a pin put down, which closing a tab must not wake
    /// (see leave): ⌘W on a new tab went back to the pin put down before
    /// it, and ⌘W on that pin left a new tab again, for ever (#1656).
    func tabBefore(_ tab: Tab, awake: Bool = false) -> Tab? {
        let row = tabs.filter { standsInRow($0) && !hides($0) && !(awake && $0.pin != nil && $0.asleep) }
        guard let id = tabSwitcher.lastLeft(among: Set(row.map(\.id)), other: tab.id) else {
            return nil
        }
        return row.first { $0.id == id }
    }

    /// ⌃Tab: the space's tabs, the most recently used first, and the small
    /// windows beside them. Nothing changes until ⌃ is let go of
    /// (`commitTabSwitch`).
    func switchTabs(backwards: Bool) {
        guard let activeID else {
            return
        }
        tabSwitcher.partners = switcherPartners
        tabSwitcher.step(
            row: switcherRow,
            current: activeSplit?.left ?? activeID,
            backwards: backwards,
            moons: LittleWindow.stacked,
            behindFirst: prefs.switcherBehindFirst
        )
    }

    /// Previous or Next Visited Tab: one step along the trail of tabs you
    /// were on (TabJumps), at once, with no switcher. Only this space's
    /// tabs; a pin put down wakes, as a click on it would.
    func jumpTab(back: Bool) {
        let row = Dictionary(
            tabs.filter { standsInRow($0) && !hides($0) }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard let id = tabJumps.step(back: back, usable: { row[$0] != nil }), let tab = row[id] else {
            return
        }
        select(entry(tab), taking: true)
    }

    /// The row's tabs the switcher offers: not a pin put down, nor a grouped
    /// tab put away, which hold no page and are drawn dimmed in the column as
    /// closed (#1092). With `tabs.switcherLeavesOutPins` on, pinned tabs are
    /// left out (#1110). The tab you're on stays, whatever it is.
    private var switcherRow: [Tab.ID] {
        let current = activeSplit?.left ?? activeID
        let leavesOutPins = prefs.switcherLeavesOutPins || hidesPins
        return tabs.filter { tab in
            standsInRow(tab) && (!leavesOutPins || tab.pin == nil || tab.id == current)
                && (tab.id == current || !tab.asleep
                    || (tab.pin == nil && !(prefs.usesTabGroups && group(of: tab) != nil)))
        }.map(\.id)
    }

    /// A pair once, under its first page, pictured with its other one.
    var switcherPartners: [Tab.ID: Tab.ID] {
        prefs.splitView ? Dictionary(splits.map { ($0.left, $0.right) }, uniquingKeysWith: { first, _ in first }) : [:]
    }

    /// The row as the switcher's grid shows it, for a small window's
    /// switcher to show as its planet (see TabSwitcher.ordered).
    var switcherPlanet: [Tab.ID] {
        tabSwitcher.ordered(
            row: switcherRow,
            current: activeSplit?.left ?? activeID,
            behindFirst: prefs.switcherBehindFirst
        )
    }

    /// A letter pressed on a card while a switcher is up (see
    /// TabSwitcher.Action): the card's tab, or its small window, as its ⌘
    /// key would have it. `switcher` is the one the card is in, this
    /// window's or a small window's.
    func act(_ action: TabSwitcher.Action, onCard id: Tab.ID, in switcher: TabSwitcher) {
        if let little = LittleWindow.holding(id) {
            return little.act(action, in: switcher)
        }
        guard let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        // A pair is one card: what's done to it is done to both its pages.
        let partner = switcher.partners[id].flatMap { other in tabs.first { $0.id == other } }
        switch action {
        case .close:
            // A pin not on screen is put down where it is and keeps its
            // card, as ⌘W puts one down, without taking you anywhere; a tab
            // in a group can be put away the same way (closeTab).
            if tab.pin != nil || putsAway(tab), id != activeID, partner == nil {
                tab.rest()
                writeSession(now: true)
                return switcher.redraw()
            }
            switcher.remove(id)
            close(tab)
            if let partner {
                close(partner)
            }
        case .reload:
            tab.reload()
            partner?.reload()
        case .mute:
            tab.toggleMute()
            partner?.toggleMute()
            switcher.redraw()
        case .keep:
            break
        }
    }

    /// A tab picked in a small window's switcher: that tab, in this window,
    /// in front. A test run goes to the tab and puts nothing on a screen.
    func bringForward(_ id: Tab.ID) {
        guard let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        select(entry(tab), taking: true)
        guard !Store.testing, let window else {
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// A click while the switcher is up, at a point in the window's own
    /// top-left coordinates: on a card, that card; outside the panel, the
    /// switcher goes. True when the click was the switcher's. Taken before any
    /// view sees it, because ⌃ is held for as long as the switcher is up, and
    /// a ⌃-click is a right-click to AppKit, not a click the card's button
    /// can be counted on to take. From #358, by oddharsh.
    func clickTabSwitcher(at point: CGPoint) -> Bool {
        tabSwitcher.click(
            at: point,
            pick: { commitTabSwitch(picking: $0) },
            close: { [self] in act(.close, onCard: $0, in: tabSwitcher) }
        )
    }

    func commitTabSwitch(picking id: Tab.ID? = nil) {
        guard let target = tabSwitcher.finish(picking: id) else {
            return
        }
        if let tab = tabs.first(where: { $0.id == target }) {
            select(entry(tab), taking: true)
        } else {
            // A moon: its small window comes forward, and the row stays as
            // it was. Open in Search is still what moves it in.
            LittleWindow.holding(target)?.front()
        }
    }

    /// A popup has one page; links that need tabs return to its Space.
    private var tabDestination: Browser {
        guard websitePopup else {
            return self
        }
        // A private page's pop-up, with private tabs in a window of their own:
        // its tabs go there, never in among your regular ones.
        if active?.shy == true, prefs.privateTabsInSeparateWindow {
            return Browsers.privateWindow(profile: profileID) { $0 }
        }
        let destination = Browsers.ensureWindow()
        destination.switchSpace(to: spaceID)
        return destination
    }

    /// A link opened from a page lands next to the page it came from, not at
    /// the far end of the row — unless it is one of a batch, which keeps the
    /// order it came in.
    ///
    /// `link`: opened out of a page by a click (⌘-click, the middle button):
    /// after the ones that page already opened (see placeForLink).
    ///
    /// `from`: the tab it was opened out of. A private one's opens private,
    /// in the same store, as a link that asks for a new window already does.
    ///
    /// `mayWait`: opened behind the page by hand, or one of a batch of links
    /// from another app. With Settings › Tabs › Load background tabs when
    /// you go to them, such a tab keeps its address and loads nothing until
    /// it is gone to, as a tab brought back from the last session does. A
    /// tab in front always loads, and so does one an extension opens, which
    /// may be waiting on its page.
    /// `keepingHistory`: a duplicate's in-memory state, only within the
    /// same browsing store and privacy mode as the source.
    @discardableResult
    func open(
        _ url: URL,
        foreground: Bool,
        atEnd: Bool = false,
        from source: Tab? = nil,
        mayWait: Bool = false,
        link: Bool = false,
        loose: Bool = false,
        keepingHistory: Keepsake? = nil
    ) -> Tab {
        if websitePopup {
            return tabDestination.open(
                url,
                foreground: foreground,
                atEnd: atEnd,
                from: source ?? active,
                mayWait: mayWait,
                link: link,
                loose: loose,
                keepingHistory: keepingHistory
            )
        }
        // One of Search's own pages, from a link, a script or another app:
        // its own tab, one of each (see InternalPages.swift).
        if let own = InternalPage(url: url) {
            return show(own)
        }
        // An extension's own page is served only to a view built from that
        // extension's configuration.
        let url = Browser.page(url)
        // The private window holds private tabs alone: an extension's page,
        // which is never one, opens in a regular window of the profile.
        if privateWindow, Browser.extensionHost(of: url) != nil {
            return Browsers.regularWindow(profile: profileID, foreground: foreground).open(
                url,
                foreground: foreground,
                atEnd: atEnd
            )
        }
        let page = Browser.extensionConfiguration(for: url, profileID: profileID)
        // A new tab is in this window's space, with its sign-ins — not the
        // space of whichever window is in front, when this one is behind it.
        let tab = if let source, source.shy, page == nil {
            Tab(shy: true, configuration: Web.configuration(shy: true, space: spaceID, store: source.store))
        } else if privateWindow {
            Tab(shy: true, configuration: Web.configuration(shy: true, space: spaceID))
        } else {
            Tab(configuration: page ?? Web.configuration(space: spaceID))
        }
        prepare(tab)
        // A link opened from a grouped tab joins its group, only while groups
        // are on: turned off, they sleep, and nothing new goes into one.
        // `loose`: the floating new tab or ⌘K's, which is ⌘T's tab and came
        // from no page. Raised over a grouped tab it went into that group,
        // where a blank ⌘T's tab never did; it goes where that one goes.
        let joins = prefs.usesTabGroups && !loose && !tab.shy && !tab.bench
        if joins, let source {
            tab.groupID = source.groupID
        }
        // Raised by New Tab in Group: the end of that group (newTab(inGroup:)).
        let into = loose && launching && prefs.usesTabGroups && !tab.shy && !tab.bench
            ? launchGroup.flatMap { id in tabGroups.firstIndex { $0.id == id } } : nil
        if let into {
            tab.groupID = tabGroups[into].id
            tabGroups[into].collapsed = false
        }
        let apart = loose && prefs.usesTabGroups && source.map { group(of: $0) != nil } == true
        tabs.insert(
            tab,
            at: into.map { endOfGroup(tabGroups[$0].id, in: tabs) }
                ?? (atEnd ? tabs.count : link ? placeForLink(from: source) : apart ? placeForNewTab() : placeForNew())
        )
        if link, !atEnd, !foreground || frontLinksBeside {
            noteLink(tab, from: source)
        }
        if !foreground {
            openedBehindLast = tab.id
        }
        if let keepingHistory,
           page == nil,
           let source,
           source.address == url,
           tab.shy == source.shy,
           tab.store === source.store {
            tab.restore(url: url, title: source.title, state: keepingHistory.state)
            tab.wake()
        } else if mayWait, !foreground, prefs.lazyTabs, page == nil {
            tab.restore(url: url, title: "")
        } else {
            tab.go(to: url)
        }
        if foreground {
            leaving()
            activeID = tab.id
            editing = false
            typed = ""
        }
        return tab
    }

    /// An extension's page sending its own tab to a website — 1Password's
    /// "Sign in" does, when its Mac app isn't connected. The page's view was
    /// built from the extension's configuration, which WebKit keeps to that
    /// extension's own pages, so the load went nowhere and the button did
    /// nothing. The tab is swapped where it stands for an ordinary one on
    /// the site: to the eye, the page went there. The other way round too:
    /// an extension sending a website's tab to one of its own pages.
    func replace(_ tab: Tab, going url: URL) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        let page = Browser.extensionConfiguration(for: url, profileID: profileID)
        // A private window holds no extension's page: it opens in the
        // profile's regular window instead, and the private tab stays as it
        // is, on its page, in its own store.
        if page != nil, Browser.extensionPageGoesToRegularWindow(privateWindow: privateWindow) {
            Browsers.regularWindow(profile: profileID, foreground: true).open(url, foreground: true)
            return
        }
        let fresh = Tab(shy: tab.shy, bench: tab.bench, configuration: page ?? websiteConfiguration(for: tab))
        // Preserve the sign-in popup's link to the page that opened it —
        // and, since a website can now start the swap, what you made of the
        // tab: a pinned one stays pinned, a named one keeps its name.
        fresh.opener = tab.opener
        fresh.popup = tab.popup
        fresh.pin = tab.pin
        fresh.listed = tab.listed
        // And it stays the same pin. With no id of its own it would be given
        // a new one, and every other window would close its tab for the old
        // pin and make a sleeping one for the new, losing the page it had
        // there; with no home, the page it was pinned at would become
        // wherever this swap went; and a pin every space shows would be
        // written back as this space's own (see writeSession).
        fresh.pinID = tab.pinID
        fresh.home = tab.home
        fresh.everywhere = tab.everywhere
        fresh.name = tab.name
        fresh.pinTitle = tab.pinTitle
        prepare(fresh)
        fresh.groupID = tab.groupID
        let wasActive = activeID == tab.id
        replaceSplitMember(tab.id, with: fresh.id)
        tabs[index] = fresh
        fresh.go(to: url)
        if wasActive {
            activeID = fresh.id
        }
        tab.close()
        rememberSession()
    }

    /// Whether an extension's page swapped into a tab goes to a regular
    /// window instead (see replace(_:going:)): only from a private window.
    static func extensionPageGoesToRegularWindow(privateWindow: Bool) -> Bool {
        privateWindow
    }

    /// The normal configuration for `tab` to show a website in this window.
    /// A private tab stays private, and keeps its own sign-ins when it
    /// had them; an extension's page it showed was in that extension's
    /// store, so going back to the web takes a new private one.
    private func websiteConfiguration(for tab: Tab) -> WKWebViewConfiguration {
        tab.shy ? Web.configuration(shy: true, space: spaceID, store: tab.store.isPersistent ? nil : tab.store)
            : Web.configuration(space: spaceID)
    }

    /// An address from before extensions moved to chrome-extension://, as
    /// it is now; any other, as it is.
    static func page(_ url: URL) -> URL {
        if #available(macOS 15.4, *) {
            return Extensions.current(url)
        }
        return url
    }

    /// The extension an address belongs to, or nil for the web.
    static func extensionHost(of url: URL) -> String? {
        guard #available(macOS 15.4, *) else {
            return nil
        }
        let url = Extensions.current(url)
        return url.scheme == Extensions.scheme ? url.host : nil
    }

    /// The configuration for an extension's page, or nil for anything else.
    static func extensionConfiguration(for url: URL, profileID: UUID) -> WKWebViewConfiguration? {
        guard #available(macOS 15.4, *) else {
            return nil
        }
        let url = Extensions.current(url)
        guard url.scheme == Extensions.scheme else {
            return nil
        }
        guard let context = Extensions.of(profileID).controller.extensionContext(for: url),
              let configuration = context.webViewConfiguration else {
            return nil
        }
        ExtensionSandbox.attach(configuration, for: context)
        return configuration
    }

    /// A page for the bench: at the end of the row, behind whatever you are
    /// looking at, and marked as not yours. `shy`: a private one, for a test run.
    /// `agent`: a coding agent's (AgentControl), marked as such.
    @discardableResult
    func benchOpen(_ url: URL, shy: Bool = false, agent: Bool = false) -> Tab {
        // Every tab of the private window is private, a script's too.
        let shy = shy || privateWindow
        let url = Browser.page(url)
        // Its own window's store, as every tab made for a window: left to
        // Tab, it would be the space last in front's, and the bench opens
        // into a window without bringing it forward (another profile's).
        let tab = Tab(
            shy: shy,
            bench: true,
            configuration: shy ? Web.configuration(shy: true, space: spaceID) : Browser
                .extensionConfiguration(
                    for: url,
                    profileID: profileID
                ) ?? Web.configuration(space: spaceID)
        )
        tab.agent = agent
        prepare(tab)
        tabs.append(tab)
        tab.go(to: url)
        return tab
    }

    /// A link from another app. A blank tab with nothing typed in it takes
    /// the page rather than staying behind as an empty one; otherwise the
    /// page gets a tab of its own, in front.
    func arrive(_ url: URL) {
        if let active, active.isBlank, typed.isEmpty, !active.floating {
            active.go(to: url)
            editing = false
        } else {
            open(url, foreground: true)
        }
    }

    /// A bookmark, or a page from a list of them: into the tab you are on,
    /// the way every bookmarks bar has ever worked — into a new one with ⌘
    /// held, or when the one you are on is busy playing in the float.
    func visit(_ url: URL) {
        let apart = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
        if let active, !apart, !active.floating {
            active.go(to: url)
            editing = false
            typed = ""
        } else {
            open(url, foreground: true, from: active)
        }
    }

    /// A bookmark, from the bar, the Bookmarks menu or a list of them: in a
    /// tab of its own, never in place of the one you are on (Drice: opened
    /// from a pin, it took the pin's place). An empty new tab is the one
    /// exception, since nothing is lost by using it. With ⌘ it opens behind.
    /// A new tab's site tile whose page is pinned in this space: that pin,
    /// rather than the page a second time in a tab of its own (#1854). Its
    /// home address, or the page it is on now. ⌘-click still opens a tab.
    func openTile(_ url: URL, behind: Bool = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false) {
        if !behind, let pin = pinned(at: url) {
            editing = false
            typed = ""
            select(entry(pin), taking: true)
        } else if launching {
            open(url, foreground: !behind, from: active, mayWait: behind, loose: true)
        } else {
            openBookmark(url)
        }
    }

    /// The pin of this space kept for `url`, or on it.
    func pinned(at url: URL) -> Tab? {
        let pins = tabs.filter { $0.pin != nil && !$0.shy && !$0.bench && !hides($0) }
        return pins.first { $0.home.map { Browser.samePage(url, $0) } ?? false }
            ?? pins.first { Browser.samePage(url, $0.address) }
    }

    func openBookmark(_ url: URL) {
        let behind = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
        if !behind, let active, active.isBlank || active.page?.kind == .bookmarks, active.pin == nil, !active.floating {
            active.go(to: url)
            editing = false
            typed = ""
        } else {
            open(url, foreground: !behind, from: active, mayWait: behind)
        }
    }

    /// A folder's bookmarks, not those of the folders in it, each in a new
    /// tab behind this one, at the end: Open All in New Tabs, and a
    /// middle-click on a folder of the bookmarks bar (idea 959).
    func openAll(_ folder: Bookmark) {
        for url in (folder.children ?? []).compactMap({ $0.url.flatMap(URL.init(string:)) }) {
            open(url, foreground: false, atEnd: true, from: active, mayWait: true)
        }
    }

    /// A bookmark picked from the button's list or the full one. Either
    /// goes as the page starts: the list off the button used to stay open
    /// over the page it had just sent you to. A middle-click opens it in a
    /// new tab behind this one and leaves the list open for the next; with
    /// ⇧ it goes to the new tab, and the list closes.
    func pickBookmark(_ url: URL, inNewTab: Bool = false) {
        let foreground = !inNewTab || NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        if foreground {
            // From the Bookmarks tab, the bookmark opens in it, as Chrome's
            // manager does; Back comes back to the list.
            bookmarksOpen = false
        }
        if inNewTab {
            open(url, foreground: foreground, from: active, mayWait: true)
        } else {
            openBookmark(url)
        }
    }

    /// Pages in a window of their own, in this window's space, the first in
    /// front. The empty tab a new window starts with goes once they are in,
    /// as it does for a window an extension opens. Used, for one, by the
    /// bookmarks bar's Open in New Window and Open All in New Window.
    func openInNewWindow(_ urls: [URL]) {
        guard !urls.isEmpty else {
            return
        }
        let fresh = Browser(record: WindowRecord(space: spaceID))
        for (index, url) in urls.enumerated() {
            fresh.open(url, foreground: index == 0, atEnd: true, mayWait: true)
        }
        for blank in fresh.tabs where blank.isBlank && !blank.bench {
            fresh.close(blank)
        }
        Browsers.open(fresh, frame: nil)
    }

    /// A page in a new tab, paired with the one on screen as a tab's Open in
    /// Split View pairs it. Used, for one, by the bookmarks bar's Open in
    /// Split View.
    func openInSplit(_ url: URL) {
        guard prefs.splitView else {
            return
        }
        openInSplit(open(url, foreground: false, from: active))
    }

    /// A link ⌥-clicked: in a tab of its own beside the page it came from,
    /// the two as a pair, with the keys, as the link's Open Link in Split
    /// View makes it. A pair that can't be made leaves it behind, as there.
    func openLinkBeside(_ url: URL, from opener: Tab) {
        guard tabs.contains(where: { $0.id == opener.id }) else {
            return
        }
        let tab = open(url, foreground: false, from: opener, link: true)
        pair(tab, with: opener, onLeft: false)
    }

    /// A page in a tab that keeps nothing, as ⌘⇧N makes one, already on its
    /// way there. Not `open(_:foreground:)`, whose tab is private only when
    /// the one it comes from is. Used, for one, by the bookmarks bar's Open
    /// in Private Tab.
    func openShy(_ url: URL) {
        withPrivateTabDestination { $0.addPrivateTab(at: url) }
    }

    private func addPrivateTab(at url: URL) {
        let tab = Tab(shy: true, configuration: Web.configuration(shy: true, space: spaceID))
        adopt(tab)
        tab.go(to: url)
        leaving()
        activeID = tab.id
        typed = ""
        editing = false
    }

    /// Pages in a tab group of their own, under `name`. A group made from a
    /// tab's menu opens with its name ready to be typed; this one is named
    /// already, so it doesn't. Used, for one, by the bookmarks bar's Open All
    /// in Tab Group.
    @discardableResult
    func openInTabGroup(_ urls: [URL], named name: String) -> UUID? {
        guard prefs.usesTabGroups, !urls.isEmpty else {
            return nil
        }
        let opened = urls.enumerated().map { index, url in
            open(url, foreground: index == 0, atEnd: true, mayWait: true)
        }
        let id = addTabGroup(containing: opened[0])
        renameTabGroup(id, to: name)
        editingGroupID = nil
        for tab in opened.dropFirst() {
            move(tab, toGroup: id)
        }
        return id
    }

    /// A new tab from a double-click on the row or the command list, where
    /// ⌘T's floating field never comes up: private with New tabs are
    /// private (see launch()).
    @discardableResult
    func newTabByHand() -> Tab {
        prefs.newTabsArePrivate ? newShyTab() : newTab()
    }

    /// ⌘N's window with New tabs are private: a private tab in front, and
    /// the empty regular tab it opened with gone.
    func beginPrivate() {
        dropIdleBlanks(besidesPrivate: addBlankPrivateTab().id)
    }

    /// ⌘⇧N. A tab that keeps nothing — its own cookies, its own sign-ins, no
    /// history, and no place in tomorrow's session.
    @discardableResult
    func newShyTab() -> Tab {
        withPrivateTabDestination { $0.addBlankPrivateTab() }
    }

    /// Where a private tab asked for here goes: the profile's private
    /// window, with Settings › Tabs › Open private tabs in a separate window;
    /// otherwise this window's row, as it always did.
    private func withPrivateTabDestination<Result>(_ add: (Browser) -> Result) -> Result {
        if !privateWindow && prefs.privateTabsInSeparateWindow {
            return Browsers.privateWindow(profile: profileID, add)
        }
        return add(websitePopup ? tabDestination : self)
    }

    @discardableResult
    private func addBlankPrivateTab() -> Tab {
        // With every window closed, ⇧⌘N brings the closed window back, and a
        // window that held nothing but an empty tab came back with it beside
        // the private one: two tabs, the regular one first (idea 1415). Only
        // then, and only a tab nothing was typed into.
        let cameBack = shut && !isPopup && !tucked
        defer {
            if cameBack {
                dropIdleBlanks(besidesPrivate: activeID)
            }
        }
        comeBackIfShut()
        // Never two empty private tabs, as ⌘T never makes two empty ones:
        // one already open is moved to the chosen position.
        // Not one with words typed in it, nor any with ⌘T always opens
        // another tab on (see newTab()).
        if !prefs.newTabEveryTime,
           let blank = tabs
               .last(where: { $0.isBlank && $0.shy && !$0.bench && split(for: $0) == nil && !holdsWords($0) }) {
            placeBlank(blank)
            if activeID != blank.id {
                keepDraft()
                leaving()
            }
            activeID = blank.id
            summoning = false
            typed = ""
            blank.draft = ""
            editing = false
            focusRequest += 1
            return blank
        }
        keepDraft()
        let tab = Tab(shy: true, configuration: Web.configuration(shy: true, space: spaceID))
        prepare(tab)
        tabs.insert(tab, at: placeForNewTab())
        leaving()
        activeID = tab.id
        summoning = false
        typed = ""
        editing = false
        focusRequest += 1
        announce("A tab that keeps nothing")
        return tab
    }

    /// The empty regular tabs of a window that came back for a private tab
    /// and holds nothing else of the regular kind: a window opening on its
    /// private tab alone, as Safari and Chrome open theirs. A pin, a page, a
    /// grouped tab or one with words typed in it keeps them all.
    private func dropIdleBlanks(besidesPrivate id: Tab.ID?) {
        guard let id, tabs.contains(where: { $0.id == id && $0.shy }) else {
            return
        }
        let regular = tabs.filter { !$0.shy && !$0.bench }
        let idle = regular.filter(isIdleBlank)
        guard !idle.isEmpty, idle.count == regular.filter({ $0.pin == nil }).count else {
            return
        }
        for tab in idle {
            close(tab)
        }
    }

    /// An empty tab nothing was done with: no pin, no words typed, not in a
    /// split or a group. Closing it loses nothing.
    private func isIdleBlank(_ tab: Tab) -> Bool {
        tab.pin == nil && tab.isBlank && tab.draft.isEmpty && split(for: tab) == nil && group(of: tab) == nil
    }

    /// ⌘D or Duplicate in a tab's menu. The same page and its Back and Forward.
    func duplicate(_ original: Tab? = nil) {
        guard let source = original ?? active, let url = source.address else {
            return
        }
        let store = source.store
        let hasHistory = source.built.map { $0.url == url && ($0.canGoBack || $0.canGoForward) } ?? true
        // Selecting a sleeping tab can wake it or catch it up to another
        // window. Read its history first and keep it only for the same page.
        let history = hasHistory && !url.isFileURL ? source.keepsake.map(Keepsake.init) : nil
        if original != nil {
            select(source)
        }
        guard let current = source.address else {
            return
        }
        open(
            current,
            foreground: true,
            from: source,
            keepingHistory: current == url && source.store === store ? history : nil
        )
    }

    /// ⌘⇧V, when nothing is being typed. What is in the clipboard, if it is a
    /// place — or a search — in the tab you're on.
    func pasteAndGo() {
        if toLittle("tabs.pasteAndGo") {
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string),
              let url = destination(for: text.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            refusals += 1
            return
        }
        (active ?? tabs.first)?.go(to: url)
        editing = false
        typed = ""
    }

    /// File › Export as PDF…. Unlike Print, this keeps the page's screen
    /// layout and takes its whole current length. WebKit splits only a page
    /// taller than a PDF page can be (200 inches).
    func exportPDF(_ tab: Tab? = nil) {
        if tab == nil, toLittle("file.exportPDF") {
            return
        }
        askWhereToSave(tab ?? active, as: .pdf, ending: "pdf") { [weak self] tab, file in
            self?.exportPDF(tab, to: file)
        }
    }

    /// File › Save Page As…: the page with its pictures and styles in one
    /// web archive, as Safari's Save As makes it. It opens again in Search
    /// or Safari, offline too.
    func savePage(_ tab: Tab? = nil) {
        if tab == nil, toLittle("file.savePage") {
            return
        }
        askWhereToSave(tab ?? active, as: .webArchive, ending: "webarchive") { [weak self] tab, file in
            self?.savePage(tab, to: file)
        }
    }

    /// File › Open File…, as Safari's: a page, a PDF, a picture or a text
    /// file on this Mac, each in a tab of its own, as if its file:// address
    /// had been typed (idea 755). No SVG: a file: page is not given one
    /// (see Open With).
    func openFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Browser.openableFiles
        let take: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .OK, let self else {
                return
            }
            for url in panel.urls {
                open(url, foreground: true)
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: take)
        } else {
            take(panel.runModal())
        }
    }

    /// What Open File… offers.
    static let openableFiles: [UTType] =
        [.html, .webArchive, .pdf, .png, .jpeg, .gif, .webP, .heic, .tiff, .bmp, .plainText]
            + [UTType("public.xhtml")].compactMap { $0 }

    /// The save panel for a page, named after its title (or its site), in
    /// Downloads.
    private func askWhereToSave(_ tab: Tab?, as type: UTType, ending: String, then save: @escaping (Tab, URL) -> Void) {
        guard let tab, tab.isWeb, let window = tab.web.window ?? self.window else {
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        let title = tab.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = (title.isEmpty ? tab.pageAddress?.host() ?? "Page" : title)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = stem.lowercased().hasSuffix(".\(ending)") ? stem : stem + ".\(ending)"
        panel.directoryURL = downloadsFolder
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let file = panel.url else {
                return
            }
            save(tab, file)
        }
    }

    /// Keep the tab the save panel was opened for, even if another is active
    /// when it finishes. The bench passes the current tab without a panel.
    func exportPDF(_ tab: Tab, to file: URL, finished: ((Bool) -> Void)? = nil) {
        guard tab.isWeb else {
            finished?(false)
            return
        }
        // A PDF open in the tab is saved as itself, every page of it: drawn
        // again, WebKit's viewer gave only the part on screen.
        if tab.showsPDF {
            Browser.displayedPDF(in: tab) { [weak self] data in
                guard let self else {
                    finished?(false)
                    return
                }
                if let data {
                    keep(.success(data), at: file, failed: "Couldn't export page", finished: finished)
                } else {
                    drawPDF(tab, to: file, finished: finished)
                }
            }
            return
        }
        drawPDF(tab, to: file, finished: finished)
    }

    /// The page as WebKit draws it, for Export as PDF….
    private func drawPDF(_ tab: Tab, to file: URL, finished: ((Bool) -> Void)?) {
        // A page that scrolls inside a box gives the whole box, not what
        // was on screen of it (PDFUnclip, idea 1762).
        let web = tab.web
        PDFUnclip.unclip(web) { [weak self] unclipped in
            web.createPDF(configuration: WKPDFConfiguration()) { result in
                let done = {
                    guard let self else {
                        finished?(false)
                        return
                    }
                    self.keep(result, at: file, failed: "Couldn't export page", finished: finished)
                }
                if unclipped {
                    PDFUnclip.restore(web, then: done)
                } else {
                    done()
                }
            }
        }
    }

    /// The bytes of the PDF a tab shows in WebKit's own viewer, as they
    /// came. WebKit hands them over outside its public framework, so it is
    /// asked first; nil for a web page or a WebKit without it.
    static func displayedPDF(in tab: Tab, then give: @escaping (Data?) -> Void) {
        let web = tab.web
        let ask = NSSelectorFromString("_getMainResourceDataWithCompletionHandler:")
        guard tab.showsPDF, web.responds(to: ask) else {
            return give(nil)
        }
        typealias Ask = @convention(c) (AnyObject, Selector, @escaping @convention(block) (NSData?, NSError?) -> Void)
            -> Void
        let call = unsafeBitCast(web.method(for: ask), to: Ask.self)
        call(web, ask) { data, _ in
            let bytes = data.map { $0 as Data }
            // Only what really is a PDF: its first bytes say so.
            let pdf = bytes.flatMap { $0.prefix(1024).range(of: Data("%PDF".utf8)) != nil ? $0 : nil }
            DispatchQueue.main.async { give(pdf) }
        }
    }

    /// What WebKit made of a page, written where it was asked for. Off the
    /// main thread: a long page's PDF runs to tens of megabytes, and a folder
    /// on a network or in iCloud can take its time.
    private func keep(
        _ result: Result<Data, Error>,
        at file: URL,
        failed: String,
        marked: Bool = false,
        finished: ((Bool) -> Void)?
    ) {
        guard case .success(let data) = result else {
            announce(failed)
            finished?(false)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let wrote = (try? data.write(to: file, options: .atomic)) != nil
            if wrote, marked {
                Browser.markDownloaded(file)
            }
            DispatchQueue.main.async {
                if wrote {
                    self?.announce("Saved \(file.lastPathComponent)", file: file)
                } else {
                    self?.announce(failed)
                }
                finished?(wrote)
            }
        }
    }

    /// As exportPDF(_:to:finished:), for Save Page As….
    func savePage(_ tab: Tab, to file: URL, finished: ((Bool) -> Void)? = nil) {
        guard tab.isWeb else {
            finished?(false)
            return
        }
        tab.web.createWebArchiveData { [weak self] result in
            guard let self else {
                finished?(false)
                return
            }
            keep(result, at: file, failed: "Couldn't save page", marked: true, finished: finished)
        }
    }

    /// ⌘P. The system's print sheet, where a paginated PDF can also be saved.
    func printPage() {
        if toLittle("file.print") {
            return
        }
        guard let tab = active, tab.isWeb, let window = NSApp.keyWindow else {
            return
        }
        Browser.printing(tab.web).runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// The print job for a page, or for one frame of it when WebKit names
    /// one: a page's own print() in a frame prints that frame, as in Safari.
    /// The frame's printing is outside the public framework, so it is asked
    /// for first, and a WebKit without it prints the whole page.
    ///
    /// The job is left to WebKit as WebKit's own browser leaves it: a copy of
    /// the shared settings, nothing forced on it. WebKit lays the pages out,
    /// sizes its printing view and places each page itself; the fit-to-width
    /// pagination, left alignment and window-sized view this used to force
    /// on top of that were in reports of the left side cut off and Scale
    /// doing nothing (idea 1670), and the shared settings stay untouched.
    static func printing(_ web: WKWebView, frame: AnyObject? = nil) -> NSPrintOperation {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        let forFrame = NSSelectorFromString("_printOperationWithPrintInfo:forFrame:")
        let job: NSPrintOperation
        if let frame, web.responds(to: forFrame) {
            typealias Make = @convention(c) (AnyObject, Selector, NSPrintInfo, AnyObject) -> NSPrintOperation
            job = unsafeBitCast(web.method(for: forFrame), to: Make.self)(web, forFrame, info, frame)
        } else {
            job = web.printOperation(with: info)
        }
        return job
    }

    /// A space's row as its session left it, made without touching the one
    /// on screen: tabs with an address and no page yet, which cost next to
    /// nothing until one is looked at (see Spaces.swift).
    func loadRow(_ space: UUID) -> Parked {
        let saved = twinned(readRow(space), space: space)
        var restored = restoreRow(saved, space: space, groups: saved.groups ?? [])
        // As restoreSession has it: nothing in front after a fresh start, so
        // the space opens on an empty tab beside its pins (see enter); and a
        // tab whose place no longer reads falls to the first that isn't a pin.
        if saved.tabs.isEmpty && saved.active >= 0 {
            restored.setEmptySessionSelection(reusingPins: prefs.reusesSharedPins)
        } else if saved.active < 0 {
            restored.active = nil
        } else if restored.active == nil {
            restored.active = restored.tabs.first { $0.pin == nil }?.id ?? restored.tabs.first?.id
        }
        restored.groups = saved.groups
        twinsSoon()
        return restored
    }

    private func restoreRow(_ saved: Session.Shape, space: UUID, groups: [TabGroup]) -> Parked {
        var row: [Tab] = []
        var bySavedIndex: [Int: Tab] = [:]
        for (savedIndex, entry) in saved.tabs.enumerated() {
            // An empty page is never written; the first builds of Split View
            // on main wrote one for an empty half.
            guard let saved = URL(string: entry.url), entry.url != "about:blank" else {
                continue
            }
            // A tab still in its small window: written so a quit keeps it,
            // not made a second time while it is open.
            if let lifted = entry.lifted, LittleWindow.holding(lifted) != nil {
                continue
            }
            // A row read from disk is a browser or window opened afresh: with
            // pins going home, a pin comes back at the page it was pinned at,
            // wherever it had been taken since.
            let home = Browser.home(of: entry, at: saved)
            let url = prefs.pinsGoHome ? home ?? saved : saved
            let tab = Tab(space: space)
            prepare(tab)
            tab.restore(
                url: url,
                title: url == saved ? entry.title : url.host ?? "",
                name: entry.name,
                state: url == saved ? entry.keepsake?.state : nil
            )
            // Never later than now: a clock set wrong once would keep the tab forever.
            if let touched = entry.touched {
                tab.touch(at: min(touched, Date()), looked: entry.unseen != true)
            }
            tab.letGo = entry.letGo.map { min($0, Date()) }
            tab.muted = entry.muted
            tab.pin = entry.pin
            tab.pinID = entry.pin == nil ? nil : entry.pinID
            tab.twinID = entry.pin == nil ? entry.twinID : nil
            tab.listed = entry.pin != nil && entry.listed == true
            tab.home = home
            tab.groupID = entry.pin == nil && groups.contains(where: { $0.id == entry.groupID })
                ? entry.groupID : nil
            row.append(tab)
            bySavedIndex[savedIndex] = tab
        }
        let said = bySavedIndex[saved.active]?.id
        row = reconcilePins(row, space: space)
        // Pairs, whether Split View is on or not: off, they wait, as groups
        // do. Each tab in one pair at most, and only a pair that still holds.
        var restoredSplits: [TabSplit] = []
        var taken = Set<Tab.ID>()
        for saved in saved.splits {
            let members = saved.tabs.compactMap { bySavedIndex[$0] }
            guard members.count == saved.tabs.count,
                  members.count <= TabSplit.most,
                  !members.contains(where: { taken.contains($0.id) }) else {
                continue
            }
            let pair = TabSplit(
                tabs: members.map(\.id),
                axis: saved.axis,
                sizes: saved.sizes,
                focused: saved.focused.flatMap { bySavedIndex[$0]?.id },
                lanes: saved.lanes,
                across: saved.across
            )
            guard Browser.holds(pair, in: row) else {
                continue
            }
            restoredSplits.append(pair)
            taken.formUnion(pair.tabs)
        }
        restoredSplits += pinnedPairs(in: row, space: space, besides: restoredSplits)
        let active = said.flatMap { id in row.contains { $0.id == id } ? id : nil }
        return Parked(tabs: row, active: active, splits: restoredSplits)
    }

    /// Another space's row put on screen in place of this one (see
    /// Spaces.swift) — empty, for one that restores its own.
    /// `blank`: with nothing in front, an empty tab is, rather than the
    /// first of the row (see frontBlank).
    func showRow(_ row: [Tab], active: Tab.ID?, splits restored: [TabSplit] = [], blank: Bool = false) {
        splits = restored
        tabs = row
        if active == nil, blank {
            return frontBlank()
        }
        activeID = active ?? row.first?.id
    }

    private func replaceSplitMember(_ old: Tab.ID, with new: Tab.ID) {
        guard let index = splits.firstIndex(where: { $0.contains(old) }) else {
            return
        }
        splits[index].replace(old, with: new)
    }

    /// Where a new tab goes: beside the tab you are on — but never among the
    /// pins, which a new tab isn't one of: from a pin, it comes first after
    /// them. A link from another app, with a pin in front, landed between two
    /// (#219).
    func placeForNew() -> Int {
        if prefs.newTabPlace == .top {
            return pinnedCount
        }
        if prefs.newTabPlace == .end {
            return tabs.count
        }
        guard let here = tabs.firstIndex(where: { $0.id == activeID }) else {
            return tabs.count
        }
        let after = activeSplit.flatMap { pair in tabs.firstIndex { $0.id == pair.right } } ?? here
        return max(after + 1, pinnedCount)
    }

    /// Where ⌘T's tab goes, a private one, and a page a link opens in front
    /// of you: the end of the row, as always, unless the top was chosen.
    /// After current is for links opened from the tab you are on.
    func placeForFront() -> Int {
        prefs.newTabPlace == .top ? pinnedCount : tabs.count
    }

    /// Where ⌘T's tab goes, a private one and the empty one it goes back
    /// to. With Settings › Tabs › ⌘T opens after current too, where a link
    /// opened behind goes: right after the tab you're on — after its split,
    /// after the pins from a pin. ⌘T's tab is in no group, so from a grouped
    /// tab it goes where it always did. Off unless asked for: the end.
    func placeForNewTab() -> Int {
        guard prefs.newTabAfterCurrent,
              prefs.newTabPlace == .next,
              !(prefs.usesTabGroups && active.flatMap(group(of:)) != nil) else {
            return placeForFront()
        }
        return placeForNew()
    }

    /// Where a link opened behind its page goes — ⌘-click, the middle button,
    /// Open Link in New Tab — with After current: right after that page, and
    /// after the links it already opened, so a row of them reads in the order
    /// they were clicked, as in Safari, Chrome and Arc. Each went straight
    /// after the page, the last clicked first. The run ends when you go to
    /// another tab or the page goes somewhere else. Whatever the new tab
    /// position: Top and Bottom (#621) are for ⌘T and pages opened in front,
    /// and with Top a ⌘-click went to the top too, away from the page it
    /// came from — Arc keeps new tabs on top and links under their page.
    /// In a group, the run stays in it; a pair is one place.
    func placeForLink(from source: Tab?) -> Int {
        guard let source = source.flatMap({ source in tabs.first { $0.id == source.id } }) ?? active,
              let here = tabs.firstIndex(where: { $0.id == source.id }) else {
            return placeForNew()
        }
        var anchor = here
        // With links opened in front beside their page, the last of the run
        // still in the row: one of them closed on the way back to the page
        // shouldn't send the next one in front of the others.
        let lastOfRun = linkRun.flatMap { run in
            frontLinksBeside ? tabs.lastIndex { run.opened.contains($0.id) } : tabs.firstIndex { $0.id == run.last }
        }
        if let run = linkRun,
           run.opener == source.id,
           let last = lastOfRun,
           last > here,
           tabs[last].groupID == source.groupID {
            anchor = last
        }
        let after = split(for: tabs[anchor]).flatMap { pair in tabs.firstIndex { $0.id == pair.right } } ?? anchor
        return max(after + 1, pinnedCount)
    }

    /// A link just opened behind `source`: the next one goes after it.
    private func noteLink(_ tab: Tab, from source: Tab?) {
        // Every link opened behind passes here — ⌘-click, the middle button,
        // Open Link in New Tab — so ⌃Tab finds it here too. One opened in
        // front is on screen, and takes its place when it is left.
        tabSwitcher.openedBehind(tab.id)
        openedBehindLast = tab.id
        guard let source, tabs.contains(where: { $0.id == source.id }) else {
            return
        }
        let earlier = linkRun.flatMap { $0.opener == source.id ? $0.opened : nil } ?? []
        linkRun = LinkRun(opener: source.id, last: tab.id, opened: earlier.union([tab.id]))
    }

    /// Settings › Tabs › Links opened in front go beside their page, which
    /// counts only with After current: Top and Bottom are for pages opened
    /// in front (see placeForLink).
    var frontLinksBeside: Bool {
        prefs.frontLinksBeside && prefs.newTabPlace == .next
    }

    private func placeBlank(_ tab: Tab) {
        guard let from = tabs.firstIndex(where: { $0.id == tab.id }) else {
            return
        }
        let to = placeForNewTab()
        // Moving an existing tab removes its old slot before inserting it.
        move(tab, to: from < to ? to - 1 : to)
    }

    /// A tab made outside the row — a peek being kept — put in it at `index`.
    func insert(_ tab: Tab, at index: Int) {
        tabs.insert(tab, at: safeInsertionIndex(index))
        rememberSession()
    }

    private func safeInsertionIndex(_ proposed: Int) -> Int {
        let index = min(max(0, proposed), tabs.count)
        guard index < tabs.count, let pair = split(for: tabs[index]), pair.left != tabs[index].id else {
            return index
        }
        // Inside a split: after its last page.
        return (tabs.firstIndex { $0.id == pair.right }).map { $0 + 1 } ?? index + 1
    }

    private func adopt(_ tab: Tab) {
        prepare(tab)
        tabs.append(tab)
        if activeID == nil {
            activeID = tab.id
        }
    }

    /// Stepping away from a tab. A video you were watching does not stop
    /// existing because you went to look something up.
    private func leaving(spaceRequest: UUID? = nil) {
        guard prefs.floatsOnLeave, spaceFloat.pending == nil || spaceFloat.pending == spaceRequest else {
            return
        }
        // A Meet call gets Meet's own window instead (MeetPiP.switched).
        if let active, active.meetPiPArmed, MeetPiP.applies(active.built?.url) {
            return
        }
        lift(active, quietly: true, otherwise: otherPane, spaceRequest: spaceRequest)
    }

    /// A space changes its whole row at once, so remember the asynchronous
    /// request until WebKit answers, even if the row has since come back.
    var spaceFloat = SpaceFloatRequest()

    /// Whether any tab in this window currently has a video in macOS's picture
    /// in picture — either sent there by Search (`pictured`) or entered from
    /// the page itself (`tab.inPictureInPicture`).
    var hasPictureInPicture: Bool {
        hasPictureInPicture(besides: nil)
    }

    /// The same, leaving `tab` out: the tab being sent to picture in picture
    /// may already be reported there by WebKit before the script answers.
    func hasPictureInPicture(besides tab: Tab?) -> Bool {
        (pictured != nil && pictured != tab?.id)
            || (tabs + parkedTabs).contains { $0 !== tab && $0.inPictureInPicture }
    }

    func leavingSpace() {
        guard prefs.floatsOnLeave,
              !floater.showing,
              !hasPictureInPicture,
              let request = spaceFloat.begin() else {
            return
        }
        leaving(spaceRequest: request)
    }

    func returnSpaceVideo() {
        if let id = floating, visibleTabIDs.contains(id) {
            land()
        }
        if let id = pictured, visibleTabIDs.contains(id) {
            unpicture()
        }
    }

    private func finishSpaceFloat(_ request: UUID?, tab: Tab, system: Bool, frame: WKFrameInfo? = nil) -> Bool {
        guard let request else {
            return true
        }
        let current = spaceFloat.finish(request)
        guard current,
              (tabs + parkedTabs).contains(where: { $0 === tab }),
              !visibleTabIDs.contains(tab.id),
              !floater.showing,
              !hasPictureInPicture(besides: system ? tab : nil)
        else {
            tab.built?.evaluateInSearch(system ? NativePiP.off : Isolate.off, in: frame)
            if !system, frame != nil {
                tab.built?.evaluateInSearch(Isolate.off)
            }
            return false
        }
        return true
    }

    /// With a split on screen, the page beside the focused one: what floats
    /// when the focused one has nothing playing.
    private var otherPane: Tab? {
        guard let pair = activeSplit, let id = activeID else {
            return nil
        }
        return tabs.first { $0.id == pair.partner(of: id) }
    }

    /// Another app in front: the video comes along, as in Arc (Settings ›
    /// General). Only one lifted this way goes home on its own when Search
    /// comes back.
    private(set) var liftedAway = false
    private var liftedOffscreen = false
    private var windowWasParked = false
    /// Watching the window while the app is left with the window still in view.
    private var watchingAwayMove = false
    private var awayWatch: NSObjectProtocol?

    /// Whether the window is minimised, on another Space, or parked offscreen.
    static func windowAway(_ window: NSWindow?) -> Bool {
        guard let window else {
            return false
        }
        if window.isMiniaturized {
            return true
        }
        // An unordered window has no useful Space or screen geometry.
        guard window.isVisible else {
            return false
        }
        return !window.isOnActiveSpace || windowParked(window)
    }

    private static func windowParked(_ window: NSWindow) -> Bool {
        // AeroSpace can leave a one-point strip on the active Space.
        let screens = NSScreen.screens
        let frame = window.frame
        return !screens.isEmpty && !screens.contains { screen in
            let onScreen = screen.frame.intersection(frame)
            return !onScreen.isNull && onScreen.width > 1 && onScreen.height > 1
        }
    }

    func appLeft() {
        // A watch from a leave not yet come back from goes: kept, a second
        // leave left it on for good, to lift the video at any later
        // occlusion change while Search was in the background.
        stopAwayWatch()
        guard prefs.floatsAway,
              spaceFloat.pending == nil,
              Browsers.front == nil || Browsers.front === self else {
            return
        }
        // The video stays in its page while the window is still in view on
        // any screen. Window managers may move it after Search loses focus.
        if let window, window.occlusionState.contains(.visible), !Self.windowAway(window) {
            watchingAwayMove = true
            // Preserve playback in place when working on another display.
            let pointer = NSEvent.mouseLocation
            let pointerScreen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
            let windowScreen = window.screen
            if windowScreen == nil || pointerScreen == nil || windowScreen == pointerScreen {
                awayWatch = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.awayWindowOccluded() }
                }
            }
            return
        }
        liftAway(offscreen: window.map { $0.isVisible && !$0.isMiniaturized && Self.windowParked($0) } == true)
    }

    /// The window, left in view when the app was left, has gone out of sight.
    private func awayWindowOccluded() {
        guard !NSApp.isActive, let window, !window.occlusionState.contains(.visible) else {
            return
        }
        stopAwayWatch()
        liftAway(offscreen: window.isVisible && !window.isMiniaturized && Self.windowParked(window))
    }

    func windowMoved(appActive: Bool? = nil) {
        guard let window else {
            return
        }
        let active = appActive ?? NSApp.isActive
        let parked = Self.windowParked(window)
        let wasParked = windowWasParked
        windowWasParked = parked
        if !parked {
            windowVisibilityChanged(appActive: active)
        } else if !wasParked,
                  window.isVisible,
                  !window.isMiniaturized,
                  prefs.floatsAway,
                  spaceFloat.pending == nil,
                  active || watchingAwayMove || liftedAway {
            // A workspace switch can give focus to another Search window.
            stopAwayWatch()
            liftAway(offscreen: true)
        }
    }

    private func liftAway(offscreen: Bool) {
        if offscreen, liftedAway {
            liftedOffscreen = true
            return
        }
        // Search can activate and leave again while the same video is out.
        guard !floater.showing, prefs.floatStyle != .system || !hasPictureInPicture else {
            return
        }
        liftedAway = true
        liftedOffscreen = offscreen
        lift(active, quietly: true, otherwise: otherPane)
    }

    private func stopAwayWatch() {
        watchingAwayMove = false
        if let awayWatch {
            NotificationCenter.default.removeObserver(awayWatch)
        }
        awayWatch = nil
    }

    /// Back, and still on the tab it came from: into the tab again, once this
    /// window is actually on the active desktop and unminimised (#1886).
    func appBack() {
        stopAwayWatch()
        windowReturned(appActive: true)
    }

    /// This window came back onto the active desktop, became key, or left the
    /// Dock while Search is active: return an auto-lifted video that `appBack()`
    /// kept out while the window was away (#1886).
    func windowReturned(appActive: Bool? = nil) {
        let active = appActive ?? NSApp.isActive
        guard liftedAway, active, !Self.windowAway(window) else {
            return
        }
        // Activation can come from another window while this one is still covered.
        if liftedOffscreen, window?.occlusionState.contains(.visible) != true {
            return
        }
        returnLiftedAway()
    }

    func windowVisibilityChanged(appActive: Bool? = nil) {
        // A window can move back onto the display while still covered.
        guard liftedAway, window?.occlusionState.contains(.visible) == true else {
            return
        }
        windowReturned(appActive: appActive)
    }

    private func returnLiftedAway() {
        defer { liftedAway = false }
        if liftedAway, let id = floating, id == activeID {
            land()
        }
        if liftedAway, let id = pictured, id == activeID {
            unpicture()
        }
    }

    /// ⌘⇧P, for lifting one out by hand.
    func toggleFloat() {
        if toLittle("view.float") {
            return
        }
        guard spaceFloat.pending == nil else {
            return
        }
        if floater.showing {
            land()
            return
        }
        if prefs.floatStyle == .system {
            picture(active, quietly: false, toggle: true, otherwise: otherPane)
            return
        }
        lift(active, quietly: false, otherwise: otherPane)
    }

    /// The tab whose video Search last sent to macOS's picture in picture
    /// (Settings › General › The floating video), to bring back when you
    /// return to it, as Search's own window lands.
    private(set) var pictured: Tab.ID? {
        didSet {
            if pictured != oldValue {
                picturedFrame = nil
            }
        }
    }
    /// The subframe holding `pictured`, when the video lives in an iframe (#851).
    private(set) var picturedFrame: WKFrameInfo?
    /// The subframe holding `floating`, when the video lives in an iframe (#851).
    private(set) var floatingFrame: WKFrameInfo?

    /// The video playing in `tab` into picture in picture (NativePiP).
    /// `toggle`: ⇧⌘P, which also brings one back.
    private func picture(
        _ tab: Tab?,
        quietly: Bool,
        toggle: Bool = false,
        otherwise: Tab? = nil,
        spaceRequest: UUID? = nil
    ) {
        guard let tab, !tab.isBlank, !tab.asleep, tab.web.fullscreenState == .notInFullscreen else {
            if let otherwise {
                picture(otherwise, quietly: quietly, toggle: toggle, spaceRequest: spaceRequest)
            } else if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        if quietly, tab.pageAddress?.host().map(Grounded.holds) == true {
            if let otherwise {
                picture(otherwise, quietly: quietly, toggle: toggle, spaceRequest: spaceRequest)
            } else if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        let page = tab.web
        let stage = page.superview as? StageView
        stage?.keep(page)
        let held = quietly ? holdPlayers(for: tab, otherwise: otherwise) : []
        var candidates: [WKFrameInfo?] = []
        if toggle, pictured == tab.id, let activeFrame = picturedFrame {
            candidates.append(activeFrame)
        }
        candidates.append(nil)
        candidates.append(contentsOf: tab.mediaFrames.reversed().map { Optional($0) })
        let script = NativePiP.script(toggle: toggle)
        var sawRefused = false

        func finish() {
            releasePlayers(held)
            stage?.letGo(page)
        }

        func tryCandidate(_ index: Int) {
            let frame = candidates[index]
            page.evaluateInSearch(script, in: frame) { [weak self, weak tab, weak page] answer in
                MainActor.assumeIsolated {
                    guard let self else {
                        if let page {
                            stage?.letGo(page)
                        }
                        return
                    }
                    guard let tab else {
                        finish()
                        if let spaceRequest {
                            _ = self.spaceFloat.finish(spaceRequest)
                        }
                        return
                    }
                    switch answer as? String {
                    case "in":
                        if quietly, tab.pageAddress?.host().map(Grounded.holds) == true {
                            page?.evaluateInSearch(NativePiP.off, in: frame)
                            finish()
                            if let otherwise {
                                return self.picture(
                                    otherwise,
                                    quietly: quietly,
                                    toggle: toggle,
                                    spaceRequest: spaceRequest
                                )
                            }
                            if let spaceRequest {
                                _ = self.spaceFloat.finish(spaceRequest)
                            }
                            return
                        }
                        if self.finishSpaceFloat(spaceRequest, tab: tab, system: true, frame: frame) {
                            self.pictured = tab.id
                            self.picturedFrame = frame
                            if tab.built === page {
                                tab.expectPictureInPicture()
                            }
                        }
                        finish()
                    case "out":
                        if let spaceRequest {
                            _ = self.spaceFloat.finish(spaceRequest)
                        }
                        if self.pictured == tab.id {
                            self.pictured = nil
                        }
                        finish()
                    case "refused":
                        sawRefused = true
                        if index + 1 < candidates.count {
                            tryCandidate(index + 1)
                            return
                        }
                        if let spaceRequest {
                            _ = self.spaceFloat.finish(spaceRequest)
                        }
                        finish()
                        if !quietly {
                            self.announce("This page keeps its video to itself")
                        }
                    default:
                        if index + 1 < candidates.count {
                            tryCandidate(index + 1)
                            return
                        }
                        finish()
                        if sawRefused {
                            if let spaceRequest {
                                _ = self.spaceFloat.finish(spaceRequest)
                            }
                            if !quietly {
                                self.announce("This page keeps its video to itself")
                            }
                            return
                        }
                        if let otherwise {
                            return self.picture(
                                otherwise,
                                quietly: quietly,
                                toggle: toggle,
                                spaceRequest: spaceRequest
                            )
                        }
                        if let spaceRequest {
                            _ = self.spaceFloat.finish(spaceRequest)
                        }
                        if !quietly {
                            self.announce("Nothing is playing here")
                        }
                    }
                }
            }
        }
        tryCandidate(0)
    }

    /// Back into its tab, from macOS's picture in picture.
    func unpicture(_ tab: Tab? = nil) {
        if let tab {
            let frame = pictured == tab.id ? picturedFrame : nil
            if pictured == tab.id {
                pictured = nil
                picturedFrame = nil
            }
            if let frame {
                tab.built?.evaluateInSearch(NativePiP.off, in: frame)
            }
            tab.built?.evaluateInSearch(NativePiP.off)
            return
        }
        guard let id = pictured else {
            return
        }
        let frame = picturedFrame
        pictured = nil
        picturedFrame = nil
        let target = (tabs + parkedTabs).first { $0.id == id }?.built
        if let frame {
            target?.evaluateInSearch(NativePiP.off, in: frame)
        }
        target?.evaluateInSearch(NativePiP.off)
    }

    /// Clear PiP tracking when a tab's page process terminates.
    func clearPictureInPicture(for tab: Tab) {
        tab.setPictureInPicture(false)
        if pictured == tab.id {
            pictured = nil
            picturedFrame = nil
        }
    }

    /// WebKit's own report that a tab's page entered or left macOS's picture
    /// in picture — whether Search asked for it or the page's own button did.
    @objc(_webView:hasVideoInPictureInPictureDidChange:)
    func webView(_ webView: WKWebView, hasVideoInPictureInPictureDidChange hasVideo: Bool) {
        // A tab sent to a small window or a peek while its video was out
        // hears PiP end there; missed, it stayed in picture in picture for good.
        guard let tab = anyTab(for: webView)
            ?? peekPage(of: webView)
            ?? littleTab(for: webView) else {
            return
        }
        tab.setPictureInPicture(hasVideo)
        // `pictured` stays Search's own: set only when its script answers
        // "in", so a PiP from the page's own button is never taken back.
        if !hasVideo, pictured == tab.id {
            pictured = nil
            picturedFrame = nil
            if !floater.showing {
                liftedAway = false
            }
        }
    }

    /// The button at the top right of macOS's picture in picture, back to the
    /// video. WebKit puts it back into its page only once that page is seen,
    /// and the page is most often a tab behind another one, or behind another
    /// app: until someone shows it, the button did nothing. Its tab comes to
    /// the front, in its window, with Search, and the tab you were on keeps
    /// its own video where it is rather than taking the window's place.
    @objc(_webViewFullscreenMayReturnToInline:)
    func webViewFullscreenMayReturnToInline(_ webView: WKWebView) {
        guard let tab = anyTab(for: webView) else {
            return
        }
        if let space = parked.first(where: { $0.value.tabs.contains { $0 === tab } })?.key {
            switchSpace(to: space)
        }
        guard tabs.contains(where: { $0 === tab }) else {
            return
        }
        if pictured == tab.id {
            pictured = nil
            picturedFrame = nil
        }
        liftedAway = false
        select(tab, floatPrevious: false)
        Browsers.show(self)
        // The system PiP button can be clicked while another app is active.
        // Bring Search forward the same way as the floating window's button.
        guard !Store.testing else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Meet's mini window went back to its call (MeetPiPWindow.back): the
    /// call's tab in front, in its space, and Search forward, as Chrome's
    /// back-to-tab does from another app.
    func showCall(_ id: UUID) {
        guard let tab = (tabs + parkedTabs).first(where: { $0.id == id }) else {
            return
        }
        if let space = parked.first(where: { $0.value.tabs.contains { $0 === tab } })?.key {
            switchSpace(to: space)
        }
        guard tabs.contains(where: { $0 === tab }) else {
            return
        }
        select(tab, floatPrevious: false, taking: true)
        Browsers.show(self)
        guard !Store.testing else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Everything but the video goes out of the way, and the page it lives in
    /// moves house — into a small window that stays above everything.
    /// `otherwise`: the other page of a pair, tried when this one has
    /// nothing playing.
    private func lift(_ tab: Tab?, quietly: Bool, otherwise: Tab? = nil, spaceRequest: UUID? = nil) {
        // One floating video at a time: one still in Search's window from
        // before picture in picture was chosen stays the only one out.
        if prefs.floatStyle == .system {
            guard !floater.showing else {
                return
            }
            if quietly, hasPictureInPicture {
                if let spaceRequest {
                    _ = spaceFloat.finish(spaceRequest)
                }
                return
            }
            return picture(tab, quietly: quietly, otherwise: otherwise, spaceRequest: spaceRequest)
        }
        // A tab just put down with ⌘W has no page to lift a video out of, and
        // asking it would only build an empty view to ask.
        guard let tab, tab.isWeb, !tab.asleep, !floater.showing else {
            if let otherwise {
                lift(otherwise, quietly: quietly, spaceRequest: spaceRequest)
            } else if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        // A video filling the screen stays in its own space, as in Safari.
        // Its page is lent to WebKit's full-screen window, and moving it out
        // into the floating one left that window up, empty and black, to
        // come back to.
        guard tab.web.fullscreenState == .notInFullscreen else {
            if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        // On its own, only a video somebody watches (Isolate.real: heard,
        // big enough, longer than a loop, not a preview), from any site: a
        // hero background on a studio's home page plays muted, and stays.
        // Only streaming sites' did before, and players elsewhere (Video.js,
        // Plyr, a broadcaster's own) stayed behind (idea 1248). Nor from a
        // site you grounded in its site card. ⌘⇧P still lifts from anywhere.
        // And only with a video playing there, as the page says (see
        // MediaKeys.watch): leaving a paused one on YouTube took a picture
        // of the page and a look through it, 20 to 30 ms, for nothing.
        if quietly,
           tab.pageAddress?.host().map(Grounded.holds) == true
           || !(tab.playingVideo || tab.noisy) {
            if let otherwise {
                lift(otherwise, quietly: quietly, spaceRequest: spaceRequest)
            } else if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        // A picture of the page as it is, asked for in the same breath as the
        // isolation and before it: the page's process answers in the order
        // it is asked, so the picture is of the page before anything moved.
        // Isolating only once the picture is back would be a tenth of a
        // second late, and a muted video, which WebKit stops when nobody can
        // see it, might no longer be playing. The whole of the picture
        // covers the tab when the video lands, until the page has settled
        // there.
        //
        // At no more than a million and a bit pixels, the size of the page in
        // points or less: WebKit paints a picture of a page on the processor,
        // and one of the whole page at a Retina screen's size took half a
        // second (YouTube, 1412×728 points: 480 ms; 110 ms at one pixel a
        // point). The video's frame is cut from it at about the little
        // window's size anyway, and the tab's picture is up for a moment.
        let shape = tab.web.bounds.size
        let fine = tab.web.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let most = (1_200_000 * shape.width / max(shape.height, 1)).squareRoot()
        let picture = WKSnapshotConfiguration()
        picture.afterScreenUpdates = false
        picture.snapshotWidth = NSNumber(value: Double(min(shape.width, most) / fine))
        var shot: NSImage??
        var found: Any??
        var alone: NSImage??
        // Going to another tab, the stage holds on to this page, unseen,
        // until it is in the little window or has nothing to float.
        let stage = tab.web.superview as? StageView
        stage?.keep(tab.web)
        let held = quietly ? holdPlayers(for: tab, otherwise: otherwise) : []
        func all() {
            guard let shot, let found, let alone else {
                return
            }
            if let dict = found as? [String: Any], dict["floating"] as? Bool == true {
                defer { releasePlayers(held) }
                lifted(
                    tab,
                    shot: shot,
                    alone: alone,
                    found: found,
                    quietly: quietly,
                    otherwise: otherwise,
                    spaceRequest: spaceRequest
                )
                stage?.letGo(tab.web)
                return
            }
            let frames = Array(tab.mediaFrames.reversed())
            guard !frames.isEmpty else {
                defer { releasePlayers(held) }
                lifted(
                    tab,
                    shot: shot,
                    alone: alone,
                    found: found,
                    quietly: quietly,
                    otherwise: otherwise,
                    spaceRequest: spaceRequest
                )
                stage?.letGo(tab.web)
                return
            }
            let attempt = SubframeLift(
                tab: tab,
                page: tab.web,
                shot: shot,
                stage: stage,
                held: held,
                quietly: quietly,
                otherwise: otherwise,
                spaceRequest: spaceRequest
            )
            liftSubframes(frames, attempt: attempt)
        }
        tab.web.takeSnapshot(with: picture) { image, _ in
            MainActor.assumeIsolated {
                shot = .some(image)
                all()
            }
        }
        tab.web.evaluateInSearch(quietly ? Isolate.quietly : Isolate.on) { answer in
            MainActor.assumeIsolated {
                found = .some(answer)
                all()
            }
        }
        // And one of the video alone, asked for in the same breath after the
        // isolation, for the little window's still. Cut from the first, the
        // still carried whatever the page draws over the video, which the
        // little window never shows: the player's controls and gradients,
        // its watermark, captions, a dialog. The window opened on them, and
        // they vanished as the still came off (#543). Painted with the rest
        // of the page hidden, this one costs little.
        tab.web.takeSnapshot(with: picture) { image, _ in
            MainActor.assumeIsolated {
                alone = .some(image)
                all()
            }
        }
    }

    private struct SubframeLift {
        weak var tab: Tab?
        let page: PageView
        let shot: NSImage?
        let stage: StageView?
        let held: [Tab.ID]
        let quietly: Bool
        let otherwise: Tab?
        let spaceRequest: UUID?
    }

    /// Rank candidate subframes by largest playing video area when more than
    /// one subframe has played media, then isolate the winning frame (#851).
    private func liftSubframes(_ frames: [WKFrameInfo], attempt: SubframeLift) {
        if frames.count <= 1 {
            trySubframes(frames, index: 0, attempt: attempt)
            return
        }
        let probe = Isolate.videoArea(quietly: attempt.quietly)
        var areas = Array(repeating: 0.0, count: frames.count)
        var remaining = frames.count
        for (i, frame) in frames.enumerated() {
            attempt.page.evaluateInSearch(probe, in: frame) { [weak self] result in
                MainActor.assumeIsolated {
                    areas[i] = (result as? NSNumber)?.doubleValue ?? 0
                    remaining -= 1
                    guard remaining == 0 else {
                        return
                    }
                    guard let self else {
                        attempt.stage?.letGo(attempt.page)
                        return
                    }
                    let ranked = frames.indices
                        .sorted { areas[$0] > areas[$1] }
                        .map { frames[$0] }
                    self.trySubframes(ranked, index: 0, attempt: attempt)
                }
            }
        }
    }

    /// Try embedded frames in order (e.g. Google Drive's youtube.googleapis.com
    /// player, #851) when the main frame has no video.
    private func trySubframes(_ frames: [WKFrameInfo], index: Int, attempt: SubframeLift) {
        func finish() {
            releasePlayers(attempt.held)
            attempt.stage?.letGo(attempt.page)
        }
        guard let tab = attempt.tab else {
            finish()
            if let spaceRequest = attempt.spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        guard index < frames.count else {
            finish()
            lifted(
                tab,
                shot: attempt.shot,
                alone: nil,
                found: nil,
                quietly: attempt.quietly,
                otherwise: attempt.otherwise,
                spaceRequest: attempt.spaceRequest
            )
            return
        }
        let frame = frames[index]
        attempt.page.evaluateInSearch(attempt.quietly ? Isolate.quietly : Isolate.on, in: frame) { [weak self] answer in
            MainActor.assumeIsolated {
                guard let self else {
                    attempt.stage?.letGo(attempt.page)
                    return
                }
                guard let tab = attempt.tab else {
                    finish()
                    if let spaceRequest = attempt.spaceRequest {
                        _ = self.spaceFloat.finish(spaceRequest)
                    }
                    return
                }
                guard let dict = answer as? [String: Any], dict["floating"] as? Bool == true else {
                    self.trySubframes(frames, index: index + 1, attempt: attempt)
                    return
                }
                let frameURL = frame.request.url?.absoluteString ?? ""
                attempt.page.evaluateInSearch(Isolate.frameOn(url: frameURL)) { [weak self] hostAnswer in
                    MainActor.assumeIsolated {
                        guard let self else {
                            attempt.stage?.letGo(attempt.page)
                            return
                        }
                        guard let tab = attempt.tab else {
                            attempt.page.evaluateInSearch(Isolate.off, in: frame)
                            attempt.page.evaluateInSearch(Isolate.off)
                            finish()
                            if let spaceRequest = attempt.spaceRequest {
                                _ = self.spaceFloat.finish(spaceRequest)
                            }
                            return
                        }
                        guard let host = hostAnswer as? [String: Any], host["floating"] as? Bool == true else {
                            attempt.page.evaluateInSearch(Isolate.off, in: frame)
                            self.trySubframes(frames, index: index + 1, attempt: attempt)
                            return
                        }
                        finish()
                        self.lifted(
                            tab,
                            shot: attempt.shot,
                            alone: nil,
                            found: host,
                            frame: frame,
                            quietly: attempt.quietly,
                            otherwise: attempt.otherwise,
                            spaceRequest: attempt.spaceRequest
                        )
                    }
                }
            }
        }
    }

    /// The page isolated, or not, and pictured as it was before: into the
    /// little window, or on to the other page of a pair.
    private func lifted(
        _ tab: Tab,
        shot: NSImage?,
        alone: NSImage?,
        found answer: Any?,
        frame: WKFrameInfo? = nil,
        quietly: Bool,
        otherwise: Tab?,
        spaceRequest: UUID? = nil
    ) {
        guard let found = answer as? [String: Any], found["floating"] as? Bool == true else {
            if let otherwise {
                return lift(otherwise, quietly: quietly, spaceRequest: spaceRequest)
            }
            if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            if !quietly {
                announce("Nothing is playing here")
            }
            return
        }
        if quietly, tab.pageAddress?.host().map(Grounded.holds) == true {
            if let frame {
                tab.built?.evaluateInSearch(Isolate.off, in: frame)
            }
            tab.built?.evaluateInSearch(Isolate.off)
            if let otherwise {
                return lift(otherwise, quietly: quietly, spaceRequest: spaceRequest)
            }
            if let spaceRequest {
                _ = spaceFloat.finish(spaceRequest)
            }
            return
        }
        guard finishSpaceFloat(spaceRequest, tab: tab, system: false, frame: frame) else {
            return
        }
        // Out again before it had settled in its tab: the page isn't as it
        // was left yet, and the picture from the first time still is.
        var left = shot
        if landed?.tab == tab.id {
            left = landed?.picture
            landing.end()
        }
        leftAs = left.map { (tab.id, $0) }
        floating = tab.id
        floatingFrame = frame
        tab.floating = true
        ownFloater()
        let still = alone.flatMap { alone in
            Float.still(
                of: alone,
                picture: (found["alone"] as? [NSNumber] ?? []).map(\.doubleValue),
                page: (found["page"] as? [NSNumber] ?? []).map(\.doubleValue)
            )
        }
        floater.lift(tab.web, still: still)
    }

    /// The page as it was when its video went out, for covering the tab with
    /// while it lands.
    private var leftAs: (tab: Tab.ID, picture: NSImage)?
    /// The tab covered now, and with what, until its page has settled.
    private var landed: (tab: Tab.ID, picture: NSImage)?
    private let landing = Settling()

    /// Back into its tab. The stage takes the page again on its next layout,
    /// which is what the self-healing there is for.
    ///
    /// The tab shows the page as it was left until the page is that again
    /// (see Isolate.off). Put back as it comes, it showed the video alone at
    /// the little window's size, then the page around it, then the video
    /// growing into its place. `covering`: false for a tab on its way out,
    /// with nobody to see it land.
    func land(covering: Bool = true) {
        // Another window's video: that window takes it back.
        if floating == nil, let owner = Browsers.all.first(where: { $0 !== self && $0.floating != nil }) {
            return owner.land(covering: covering)
        }
        // The window closes whatever else is true. Tying that to the bookkeeping
        // is how a little window outlives the thing that opened it.
        if floater.showing {
            floater.drop()
        }
        let left = leftAs
        leftAs = nil
        let frame = floatingFrame
        floatingFrame = nil
        guard let id = floating, let tab = (tabs + parkedTabs).first(where: { $0.id == id }) else {
            return
        }
        floating = nil
        // One landing at a time: one still settling elsewhere is uncovered now.
        landing.end()
        if covering, let left, left.tab == id {
            tab.cover(with: left.picture)
            landed = left
        }
        tab.floating = false
        if let frame {
            tab.web.evaluateInSearch(Isolate.off, in: frame)
        }
        tab.web.evaluateInSearch(Isolate.off)
        guard landed != nil else {
            return
        }
        landing.watch(tab.web, within: 1.5) { [weak self, weak tab] in
            guard let self, let landed = self.landed else {
                return
            }
            self.landed = nil
            tab?.uncover(landed.picture)
        }
    }

    func prepare(_ tab: Tab) {
        tab.delegate = self
        // What this window listens to in the tab goes with the tab, not with
        // the window: kept in the window's own set, every tab closed over a
        // week of use left its sinks behind (about a kilobyte each), and a tab
        // moved to another window went on being heard by the first. A tab
        // prepared again listens once.
        tab.subscriptions.removeAll()
        armSwipeClose(tab)
        // With two pages up, the keys going to the other one — Tab walked
        // past the last field of this one — make it the focused page, so the
        // outline, ⌘L and the site card follow what is being typed into.
        tab.onKeys = { [weak self] tab in
            guard let self, let pair = activeSplit, pair.contains(tab.id), activeID != tab.id else {
                return
            }
            focusPane(tab)
        }
        tab.onLink = { [weak self] tab, address in
            guard let self, prefs.showsLinks, visibleTabIDs.contains(tab.id) else {
                return
            }
            linkStatus.show(address, over: tab.built)
        }
        tab.onPick = { [weak self] tab, veil in
            guard let self, let host = curtain.host(of: tab.address) else {
                return
            }
            let selector = veil.selector
            // A private tab writes nothing down, hidden.json included: taken
            // off this page only.
            if tab.shy {
                tab.passingVeils.append(veil)
                tab.applyVeils(curtain.css(on: host) + tab.passingCSS)
                tab.stillShows(veil.target) { [weak self, weak tab] shows in
                    guard let self, let tab, tab.passingVeils.contains(veil) else {
                        return
                    }
                    guard shows else {
                        return announce("Hidden on this page — ⌘Z puts it back")
                    }
                    tab.passingVeils.removeAll { $0 == veil }
                    tab.applyVeils(curtain.css(on: host) + tab.passingCSS)
                    announce(Self.keptOnScreen)
                }
                return
            }
            curtain.hide(veil, on: host)
            reveil(host)
            // Said once the page shows it gone, not before: a rule the page
            // outranks was announced as hidden, and listed, while the thing
            // stayed in front of you (#1270). One that didn't take is
            // neither kept nor listed.
            tab.stillShows(veil.target) { [weak self, weak tab] shows in
                guard let self, let tab else {
                    return
                }
                guard shows else {
                    return announce("Hidden — ⌘Z puts it back")
                }
                if let veil = curtain.veils(on: host).first(where: { $0.selector == selector }) {
                    curtain.restore(veil, on: host)
                }
                reveil(host)
                announce(Self.keptOnScreen)
            }
        }
        tab.onShape = { [weak self] tab, veil in
            guard let self, let host = curtain.host(of: tab.address) else {
                return
            }
            let done = veil.shape?.resized == true ? "Resized" : "Moved"
            // A private tab writes nothing down: changed on this page only.
            if tab.shy {
                guard let list = Curtain.reshaped(veil, in: tab.passingVeils) else {
                    return
                }
                tab.passingVeils = list
                tab.applyVeils(curtain.css(on: host) + tab.passingCSS)
                return announce(done + " on this page only. ⌘Z puts it back")
            }
            curtain.shape(veil, on: host)
            reveil(host)
            announce(done + ", kept for this site. ⌘Z puts it back")
        }
        tab.onPickEnd = { [weak self] tab in
            guard let self, picking === tab else {
                return
            }
            veiling = false
            picking = nil
        }
        tab.onImageMenu = { [weak self] tab, url in self?.showImageMenu(for: tab, at: url) }
        tab.onPictureItems = { [weak self] tab, url in self?.pictureItems(for: tab, at: url) ?? [] }
        tab.onImageItem = { [weak self] tab, url, copy in
            guard let self, let web = tab.built else {
                return
            }
            if copy {
                copyImage(at: url, in: tab)
            } else {
                downloadImage(at: url, from: web)
            }
        }
        tab.searchName = { [weak self] in self.map { $0.prefs.engine.name(custom: $0.prefs.customEngine) } }
        tab.onBookmark = { [weak self] tab in self?.bookmark(tab) }
        tab.groundTitle = { [weak self] tab in self?.groundTitle(tab) }
        tab.onGround = { [weak self] tab in self?.toggleGround(tab) }
        tab
            .isKept = { [weak self] tab in
                self.flatMap { browser in
                    tab.address.map(browser.bookmarks.contains)
                } ?? false
            }
        tab.onSearch = { [weak self] tab, text in
            guard let self, let url = self.searchURL(for: text) else {
                return
            }
            // From a private tab, the search is private too (see open(_:foreground:atEnd:from:)).
            self.open(url, foreground: true, from: tab)
        }
        // Go to a selected address: a new tab in front, as Search with
        // opens its search, private from a private tab.
        tab.onGoTo = { [weak self] tab, url in self?.open(url, foreground: true, from: tab) }
        tab.onOpenHistory = { [weak self] tab, url, foreground in
            _ = self?.openHistoryURL(url, from: tab, foreground: foreground)
        }
        tab.onStoreAdd = { [weak self] tab in self?.addFromStore(tab) }
        // The middle button on a link opens it beside the tab you are on, as
        // it does in every other browser (see MiddleRelay).
        // From a private tab, the new one is private too, as for ⌘-click.
        // With Settings › Keyboard & Mouse › Peek at a link on Middle-click,
        // a plain middle click peeks instead (#2613); ⇧ still opens in front.
        // A ⌘-click may start a group of its own (Group ⌘-clicked links).
        tab.onLinkClick = { [weak self] tab, url, click in
            guard let self else {
                return
            }
            if click == .middle, self.middlePeeks(url, from: tab, front: false) {
                return
            }
            self.openClicked(url, click: click, from: tab, view: tab.built)
        }
        tab.onCross = { [weak self] tab, url in self?.replace(tab, going: url) }
        tab.onFileLink = { [weak self] tab, url, blank in
            if blank {
                self?.open(url, foreground: true, from: tab)
            } else {
                tab.go(to: url)
            }
        }

        // The caret in a sign-in box: the accounts kept for this site hang
        // from the box, and go when the caret does. Nothing is filled on
        // its own — the way Safari does it, and what a person expects.
        tab.onField = { [weak self] tab, spot, passwords, name, wide, code, fill in
            self?.hang(from: tab, spot, passwords: passwords, name: name, wide: wide, code: code, fill: fill)
        }
        tab.onCodeFocus = { [weak self] tab, frame, field in
            guard let self, let web = tab.built else {
                return
            }
            let window = web.window
            let focused = !isPopup && window?.isKeyWindow == true && window?.firstResponder === web
            let target = MessageCodeTarget(
                tab: tab.id,
                active: activeID,
                document: tab.documentGeneration,
                committed: tab.committed,
                field: field,
                enabled: focused && prefs.offersMessageCodes,
                privateTab: tab.shy,
                agent: tab.agent
            )
            web.updateMessageCodeHint(target, frame: frame) { [weak self, weak tab, weak web] in
                guard let self, let tab, let web, let target else {
                    return false
                }
                return prefs.offersMessageCodes && !tab.agent && !tab.shy && activeID == tab.id &&
                    tab.built === web && web.url == target.page && tab.committed == target.page &&
                    tab.documentGeneration == target.document && tab.codeFieldID == target.field &&
                    web.hasOnlySecureContent
            }
        }

        tab.onCredentials = { [weak self] tab, login, appleOrigin, updateOnly, asksName in
            // an extension's own page isn't a site: Bitwarden's unlock pin was offered as its password.
            // Nor a sign-in a coding agent sent: it is not yours to keep.
            guard let self,
                  !login.password.isEmpty,
                  !tab.shy,
                  !tab.agent,
                  tab.address.flatMap(Browser.extensionHost(of:)) == nil,
                  passwordOffersEnabled(on: login.host)
            else {
                return
            }
            // Just filled from the Passwords app: it is kept there already.
            if tab.appleFill?.matches(host: login.host, user: login.user, password: login.password) == true {
                return
            }
            credentialOfferRevision += 1
            if appleSaveEnabled {
                var apple = login
                if asksName {
                    apple.user = ""
                }
                if let appleOrigin {
                    offerAppleSave(apple, origin: appleOrigin, tabID: tab.id, updateOnly: updateOnly)
                }
                return
            }
            guard !updateOnly else {
                return
            }
            let known = Vault.kept(for: login.host)
            let account = known.first { $0.user == login.user }
            // Nothing to ask about one that is already known. Only that
            // account's secret is read, not every one kept for the site.
            if var same = account.flatMap(Vault.login), Vault.same(same.password, login.password) {
                // Where it was last used is where it is offered from now on.
                same.clear = login.clear
                Vault.touch(same)
                return
            }
            let offer = Offer(
                login: login,
                changed: account != nil
            )
            guard offering != offer else {
                return
            }
            offering = offer
        }
        tab.onCardSent = { [weak self] tab, host, fields in
            self?.cardSent(from: tab, site: host, fields)
        }
        tab.onPickTrouble = { [weak self] _, reason in
            self?.announce("Couldn't hide that — \(reason)")
        }

        // The line at the bottom doubles as the zoom read-out: it keeps being
        // rewritten while you pinch and fades a moment after you stop.
        tab.onZoom = { [weak self] _, value in
            guard let self else {
                return
            }
            let percent = Int((value * 100).rounded())
            guard percent != zoomShown else {
                return
            }
            zoomShown = percent
            announce("\(percent)%")
        }

        // What plays, and what the player paused, for the player at the foot
        // of the sidebar (Player.swift).
        Publishers.CombineLatest(tab.$noisy.removeDuplicates(), tab.$stilled.removeDuplicates())
            .dropFirst()
            .sink { [weak self, weak tab] noisy, stilled in
                guard let self, let tab else {
                    return
                }
                heard(tab, noisy: noisy, stilled: stilled)
            }
            .store(in: &tab.subscriptions)

        // A page's title lands a beat after the page itself, and a history
        // entry that only ever holds an address is half a memory.
        // Anywhere a tab lands is worth remembering for next launch.
        tab.$address
            .dropFirst()
            .sink { [weak self] _ in self?.rememberSession() }
            .store(in: &tab.subscriptions)

        // When the front tab leaves or returns to blank, the window's chrome
        // (such as a Home background behind the sidebar) follows it (#1807).
        Publishers.CombineLatest(tab.$address.map { $0 == nil }, tab.$page.map { $0 == nil })
            .map { $0 && $1 }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self, weak tab] _ in
                guard let self, let tab, tab.id == activeID else {
                    return
                }
                objectWillChange.send()
            }
            .store(in: &tab.subscriptions)

        tab.$muted
            .dropFirst()
            .sink { [weak self] _ in self?.rememberSession() }
            .store(in: &tab.subscriptions)

        // Named or grouped here: so in the other windows, with Same tabs in
        // every window on (Twins.swift). Nothing otherwise.
        tab.$name.dropFirst().map { _ in () }
            .merge(with: tab.$groupID.dropFirst().map { _ in () })
            .sink { [weak self] in self?.twinsSoon() }
            .store(in: &tab.subscriptions)

        tab.$title
            .dropFirst()
            .sink { [weak self, weak tab] title in
                // A translated title is the page's in your words, not its own:
                // history keeps the page's (Translate.swift).
                guard let tab, !tab.shy, tab.translator == nil, let url = tab.address else {
                    return
                }
                self?.history(of: tab).retitle(url, title)
            }
            .store(in: &tab.subscriptions)
    }

    /// Put the cursor back in the field, from wherever asked.
    func askFocus() {
        focusRequest += 1
    }

    /// A key typed between ⌘T and the field taking the keys, kept for it.
    ///
    /// The field comes a turn or two of the run loop after it is asked for —
    /// later still with Split View, where it waits for the stage to say where
    /// the page is — and a hand already typing got there first: the first
    /// letter or two went to the page being left, or nowhere. Held for half
    /// a second at most, and only typing: a key with ⌘ or ⌃ is a shortcut.
    func holdKey(_ event: NSEvent) -> Bool {
        guard let asked = focusAsked,
              CACurrentMediaTime() - asked < 0.5,
              fieldShowing,
              editingTab == nil,
              event.modifierFlags.intersection([.command, .control]).isEmpty
        else {
            return false
        }
        if heldKeys.isEmpty {
            // The field never came: what was typed goes where it would have.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.heldKeys.isEmpty else {
                    return
                }
                self.focusAsked = nil
                self.letGo(in: event.window)
            }
        }
        heldKeys.append(event)
        return true
    }

    /// The field has the keys: what was held goes to it, in order.
    func fieldFocused(in window: NSWindow) {
        focusAsked = nil
        letGo(in: window)
    }

    private func letGo(in window: NSWindow?) {
        let held = heldKeys
        heldKeys = []
        // Straight to the window, which hands a key to whatever has the
        // keys: not back through the app, whose monitor would hold it again.
        for event in held {
            window?.sendEvent(event)
        }
    }

    // MARK: - guessing

    /// ⌘K again, with ⌘ still down: one step further down the list.
    func stepSummon() {
        cycling = true
        walk(1)
    }

    /// ⌘ let go of: take whatever the walk landed on.
    func landSummon() {
        summonHeld = false
        guard cycling else {
            return
        }
        cycling = false
        guard picked != nil else {
            return
        }
        submit()
    }

    /// ⌘K. Only what is open, nothing else.
    func summon() {
        let words = wordsToCarry ?? ""
        reviewing = false
        cancelTabEdit()
        launching = false
        inlineEdit = false
        summoning = true
        // Search Tabs… clicked in the menu raises it with ⌘ up, and no
        // release would come to say so: the next ⌘K walked the list.
        summonHeld = NSApp.currentEvent?.modifierFlags.contains(.command) == true
        typed = words
        editing = true
        focusRequest += 1
    }

    /// True from ⌘K raising the switcher until ⌘ is let go of; false when it
    /// was raised with ⌘ up.
    private var summonHeld = false

    /// ⌘K pressed, by its key or its menu item. With ⌘ still down from the
    /// press that raised the switcher, a step down its list, as ⌘Tab walks;
    /// pressed afresh while it is up, it is put away, as ⌘T and ⌘L put theirs.
    /// It used to walk on a fresh press too, so ⌘K, let go, ⌘K switched to
    /// the second page in the list with no list left to say so.
    func searchTabsKey() {
        if summoning, editing, summonHeld, !offers.isEmpty {
            stepSummon()
        } else if summoning, editing {
            // Back to the blank tab's own field, or the page as it was.
            if active?.isBlank == false {
                putAway()
            } else {
                dismiss()
            }
        } else {
            summon()
        }
    }

    private func guess() {
        // ⌘K asks nobody (see askEngine, at the end).
        if summoning || typed.trimmingCharacters(in: .whitespaces).isEmpty {
            suggester.stop()
            engineWords = ("", [])
            // A field emptied starts again from the history as it is now.
            if siteChip == nil {
                pastSearches = nil
            }
        }
        guard !summoning else {
            offers = openPages(matching: typed)
            // What Return does with words no open page answers to, as a row of
            // its own after the pages that do: a new tab, so the page ⌘K was
            // pressed over stays as it was (⌘L is the key for changing it).
            // Unsaid, Return took the address to that page.
            if let row = switcherFallback() {
                offers.append(row)
            }
            ending = nil
            // The most recent page is already chosen, so ⌘K then Return is the
            // whole gesture.
            picked = offers.isEmpty ? nil : 0
            return
        }

        // A site in the field: its search for what is typed after it, what
        // you searched it for before, and your engine's suggestions when the
        // site is your engine (see engineQuestion).
        if let site = siteChip {
            siteOffer = nil
            ending = nil
            picked = nil
            let words = typed.trimmingCharacters(in: .whitespaces)
            let search = site.url(for: words)
                .map { [Suggestion(key: words, title: site.name, url: $0, kind: .search)] } ?? []
            offers = search + searchedOffers(for: words, on: site)
            if !words.isEmpty {
                askEngine()
            }
            return
        }

        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else {
            offers = launching ? [.command(.openBlankTab)] : []
            if launching, prefs.recentInNewTab {
                offers += recentPlaces()
            }
            ending = nil
            picked = launching ? 0 : nil
            if launching {
                typing.pickedByTyping = true
            }
            siteOffer = nil
            return
        }
        // "red": Reddit's search, a Tab away.
        let site = prefs.searchesSites && !summoning
            ? SiteSearch
            .match(typed, learnedToo: profileID == Profile.personalID, keywords: prefs.keywords) { [history] in
                history.visits(to: $0.map(\.host))
            }
            : nil
        if siteOffer != site {
            siteOffer = site
        }

        (offers, ending) = placeOffers(for: typed)
        // The empty page of a pair is there to bring a page in, and its list
        // of open tabs goes once typing starts (SplitView's OpenTabs): the
        // open tabs that answer to what is typed come first, as in ⌘K, so
        // one past that list's six is a ↓ away rather than loaded again.
        // Only here: anywhere else ⌘K is the key for open pages.
        if let blank = active, blank.isBlank, let pair = split(for: blank) {
            let open = openPages(matching: typed).filter { offer in
                guard let id = offer.tab, let tab = tabs.first(where: { $0.id == id }) else {
                    return false
                }
                return !pair.contains(id) && !tab.bench && tab.shy == blank.shy
            }
            // A page offered as open isn't offered again as a place to load,
            // which looks the same and would open it a second time.
            let shown = Set(open.map(\.url))
            offers = open + offers.filter { $0.tab != nil || !shown.contains($0.url) }
        }
        // A row that was picked stops being the right row the moment the
        // question changes.
        picked = nil
        if launching, prefs.arcTabPopup {
            offerTabs()
        }
        if prefs.returnTakesTop, picked == nil {
            pickTop()
        }
        askEngine()
    }

    /// Settings › Browsing › Return takes the top suggestion (#1556): the
    /// place on top of the list is picked as you type, as in Arc's command
    /// bar, so Return goes to the page you can see rather than searching
    /// for the words. The field keeps what was typed, and ↑ lets go of the
    /// row, as with ⌘T's open tabs. Only a place: a search on top is what
    /// Return does already, and a command on top keeps Return as it does
    /// everywhere. An address typed out goes where it says, and one the grey
    /// ending finishes goes where the field shows.
    private func pickTop() {
        guard offers.first?.canBePickedWhileTyping(typed, ending: ending) == true else {
            return
        }
        picked = 0
        typing.pickedByTyping = true
    }

    /// ⌘T's field with Arc-style tab popup on: the open tabs, then the pins,
    /// that answer to what is typed go above the places a new tab would go,
    /// and the first of them is picked as you type, so Return goes to the
    /// page you have rather than opening it again: an open tab, else a pin,
    /// else, with none, the place from history the field completes to. The
    /// field keeps what was typed; the rest of the tab's address follows
    /// it in grey when what was typed starts it. A command on top keeps
    /// Return, as it does everywhere else.
    private func offerTabs() {
        let found = tabOffers(for: typed)
        guard !found.isEmpty else {
            return
        }
        let shown = Set(found.map { History.identity(for: $0.url) })
        let rest = offers.filter { $0.kind.isCommand || !shown.contains(History.identity(for: $0.url)) }
        let command = rest.first.map(\.kind.isCommand) ?? false
        offers = command ? [rest[0]] + found + rest.dropFirst() : found + rest
        guard !command, let first = found.first else {
            return
        }
        picked = 0
        typing.pickedByTyping = true
        // Grey after the caret only what Return now goes to: the rest of the
        // tab's address, never history's.
        let words = typed.trimmingCharacters(in: .whitespaces)
        let address = Address.pretty(first.url)
        ending = !words.isEmpty && words == typed && address.lowercased().hasPrefix(words.lowercased()) && address
            .count > words.count
            ? String(address.dropFirst(words.count)) : nil
    }

    /// The open tabs, then the pins, that answer to what is typed, the best
    /// answer first and, between equals, the one looked at last: at most
    /// three of the one and two of the other, so the list stays short. Not
    /// the tab the field was raised over, which is already in front.
    func tabOffers(for typed: String) -> [Suggestion] {
        let whole = typed.trimmingCharacters(in: .whitespaces).lowercased()
        let words = whole.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            return []
        }
        let front = activeID
        let candidates: [Tab] = tabs.filter { $0.id != front && !$0.isBlank && !$0.bench }
        let scored: [(tab: Tab, score: Int)] = candidates.map { tab in
            (tab: tab, score: Browser.relevance(of: tab, to: words, whole: whole))
        }
        let ranked = scored.filter { $0.score > 0 }.sorted { a, b in
            if a.score != b.score {
                return a.score > b.score
            }
            return a.tab.touched > b.tab.touched
        }
        let matching: [Tab] = ranked.map(\.tab)
        let open = matching.filter { $0.pin == nil }.prefix(3)
        let pins = matching.filter { $0.pin != nil }.prefix(2)
        return (open + pins).compactMap { tab in
            guard let url = tab.address else {
                return nil
            }
            return Suggestion(
                key: tab.label,
                title: Address.pretty(url),
                url: url,
                kind: .open,
                tab: tab.id,
                pinned: tab.pin != nil
            )
        }
    }

    /// How well what is typed names a tab: 3 when its name or address starts
    /// with it, 2 when every word typed starts a word of the name or a part
    /// of the address, 1 when every word is somewhere in them, 0 not at all.
    /// One letter counts only at the start of a word, or "e" would name
    /// every tab there is.
    static func relevance(of tab: Tab, to words: [String], whole: String) -> Int {
        let name = tab.label.lowercased()
        let raw = (tab.name ?? "").isEmpty ? tab.title.lowercased() : ""
        let extra = !raw.isEmpty && raw != name ? raw : ""
        let address = tab.address.map { Address.pretty($0).lowercased() } ?? ""
        if name.hasPrefix(whole) || (!extra.isEmpty && extra.hasPrefix(whole)) || address.hasPrefix(whole) {
            return 3
        }
        let text = extra.isEmpty ? (name + " " + address) : (name + " " + extra + " " + address)
        let parts = text.split { !$0.isLetter && !$0.isNumber }
        if words.allSatisfy({ word in parts.contains { $0.hasPrefix(word) } }) {
            return 2
        }
        if whole.count >= 2, words.allSatisfy({ text.contains($0) }) {
            return 1
        }
        return 0
    }

    // MARK: - the engine's suggestions

    /// Asks the engine for the words it would suggest, when Settings ›
    /// General › Suggestions from your search engine is on and these words
    /// may leave the Mac (EngineSuggest.sendable). What it said for the
    /// words before stays, those that still fit, until it answers these:
    /// rows that came and went with every key would be a list nobody could
    /// read.
    let suggester = EngineSuggester()
    /// The engine's last words, and what they answered.
    private var engineWords: (asked: String, words: [String]) = ("", [])

    /// The question this field may ask the engine, or nil when it may not:
    /// the switch off, a private tab, ⌘K, a site or a shortcut in charge,
    /// or words that look like anything but a search.
    func engineQuestion(for typed: String) -> URL? {
        guard prefs.engineSuggests,
              !summoning,
              active?.shy != true,
              EngineSuggest.sendable(typed)
        else {
            return nil
        }
        let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let site = siteChip {
            // A site in the field is asked only when it is your engine: the
            // switch says your engine, so words typed to Reddit never go to
            // Google, nor words typed to Google when DuckDuckGo is yours.
            guard Engine.bareHost(of: prefs.engine.template(custom: prefs.customEngine)) == site.host
            else {
                return nil
            }
        } else if Keyword.match(typed, in: prefs.keywords) != nil {
            return nil
        }
        return EngineSuggest.url(
            for: words,
            engine: prefs.engine,
            custom: prefs.customSuggest,
            test: EngineSuggest.testEndpoint
        )
    }

    /// Where a suggestion taken from the list goes: the site in the field,
    /// or the engine.
    private func suggestionURL(for words: String) -> URL? {
        if let site = siteChip {
            return site.url(for: words)
        }
        return searchURL(for: words)
    }

    /// Rows for what a site was searched for before: the last few before a
    /// word is typed, then those the words begin. `typedBefore` is what
    /// stands before the words in the field ("yt " for a shortcut), so a row
    /// walked to puts back the whole of what would be typed.
    private func searchedOffers(for words: String, on site: SearchSite, typedBefore: String = "") -> [Suggestion] {
        let needle = words.lowercased()
        let past = searchedBefore(on: site).filter { $0.lowercased().hasPrefix(needle) && $0.lowercased() != needle }
        return past.prefix(words.isEmpty ? 5 : 3).compactMap { word in
            site.url(for: word).map { Suggestion(key: typedBefore + word, title: "", url: $0, kind: .searched) }
        }
    }

    /// What the site in the field was searched for before, newest first:
    /// read from the history once when the site goes in, not at every key.
    /// Shortcuts on the same host can have different search templates.
    /// Never in a private tab, whose field says nothing of where you have been.
    private func searchedBefore(on site: SearchSite) -> [String] {
        guard active?.shy != true else {
            return []
        }
        if let pastSearches, pastSearches.template == site.template {
            return pastSearches.words
        }
        let host = site.host.split(separator: "/").first.map(String.init) ?? site.host
        let words = SiteSearch.pastSearches(on: site, in: history.everything(matching: host))
        pastSearches = (site.template, words)
        return words
    }
    private var pastSearches: (template: String, words: [String])?

    private func askEngine() {
        guard let question = engineQuestion(for: typed) else {
            suggester.stop()
            engineWords = ("", [])
            return
        }
        let words = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        // Until the answer: last time's words that still begin with these.
        let lower = words.lowercased()
        let places = Set(offers.map { $0.key.lowercased() })
        let still = engineWords.words.filter {
            $0.lowercased().hasPrefix(lower) && $0.lowercased() != lower && !places.contains($0.lowercased())
        }
        if !still.isEmpty {
            offers += engineOffers(still)
        }
        suggester.ask(question, words: words, profile: profileID) { [weak self] answer in
            guard let self else {
                return
            }
            // Typed on since, or the field gone: nothing to answer.
            guard self.typed.trimmingCharacters(in: .whitespacesAndNewlines) == words,
                  self.fieldShowing,
                  self.engineQuestion(for: self.typed) != nil
            else {
                return
            }
            let mine = self.offers.filter { $0.kind != .suggested }
            // A row of the engine's that the arrow keys are on stays put.
            if let picked = self.picked, picked >= mine.count {
                return
            }
            self.engineWords = (words, answer)
            let places = Set(mine.map { $0.key.lowercased() })
            self.offers = mine + self.engineOffers(answer.filter { !places.contains($0.lowercased()) })
        }
    }

    private func engineOffers(_ words: [String]) -> [Suggestion] {
        words.prefix(EngineSuggest.most).compactMap { word in
            suggestionURL(for: word).map { Suggestion(key: word, title: "", url: $0, kind: .suggested) }
        }
    }

    /// What an address field offers for what is typed in it, and the rest of
    /// the address it would complete to: ⌘L's field and the one in the tab
    /// ask the same question (#534).
    func placeOffers(for typed: String) -> (offers: [Suggestion], ending: String?) {
        // Three places and, if it can't be a place, a search. No open pages:
        // ⌘K exists for those, and mixing them in here made the list long
        // enough that reading it cost more than typing the address would have.
        //
        // Your bookmarks first, by name or address, then where you have been
        // (idea 417): a bookmark is a place you chose to keep. One place of
        // history stays if it has one, the front door the field completes
        // towards, and a page that is both is one row, the bookmark's.
        let visited = history.suggestions(for: typed, limit: 3)
        var list: [Suggestion] = []
        var seen = Set<String>()
        func add(_ place: Suggestion) {
            if list.count < 3, seen.insert(History.identity(for: place.url)).inserted {
                list.append(place)
            }
        }
        let front = visited.first.map { History.identity(for: $0.url) }
        let kept = bookmarks.places(for: typed, limit: 3)
        if prefs.bookmarksAfterHistory {
            // Settings › The ⌘T field › Bookmarks after places you've been: the best
            // two places from History, then a matching bookmark, then the rest of
            // History. A page that is both is still the bookmark's one row.
            let marked = Dictionary(
                kept.found.map { (History.identity(for: $0.url), $0) },
                uniquingKeysWith: { first, _ in first }
            )
            visited.prefix(2).forEach { add(marked[History.identity(for: $0.url)] ?? $0) }
            kept.found.forEach(add)
            visited.dropFirst(2).forEach { add(marked[History.identity(for: $0.url)] ?? $0) }
        } else {
            for place in kept.found {
                if list.count == 2,
                   let front,
                   !seen.contains(front),
                   History.identity(for: place.url) != front {
                    break
                }
                add(place)
            }
            visited.forEach(add)
        }
        // A bookmark found only through a typo: under where you have been.
        kept.slips.forEach(add)
        // Tabs open on your other devices (Sync with iCloud), as Safari
        // shows iCloud Tabs: under your own places, a page here already
        // being the same row.
        for page in ICloudSync.shared.offers(for: typed) where seen.insert(History.identity(for: page.url)).inserted {
            list.append(page)
        }
        // Last in the list, and only when what was typed cannot be a place.
        if !typed.isEmpty, Address.url(from: typed) == nil {
            if let (keyword, rest) = Keyword.match(typed, in: prefs.keywords),
               let asked = Engine.url(for: rest, template: keyword.template) {
                list.append(Suggestion(key: typed, title: keyword.name, url: asked, kind: .search))
                // A shortcut is a site put in the field, typed out: what you
                // searched it for before, as under the site's chip.
                let site = SearchSite(name: keyword.name, host: keyword.name, template: keyword.template)
                let before = String(typed.prefix(while: { !$0.isWhitespace })) + " "
                list += searchedOffers(for: rest, on: site, typedBefore: before)
            } else if let asked = searchURL(for: typed) {
                list.append(
                    Suggestion(
                        key: typed,
                        title: prefs.engine.name(custom: prefs.customEngine),
                        url: asked,
                        kind: .search
                    )
                )
            }
        }
        // First, not last: typing "settings" to reach Settings is the whole
        // point, and it would otherwise sit under a search for the word.
        let command = prefs.commandBar ? AddressCommand.matching(typed, in: self) : nil
        if let command {
            list.insert(.command(command), at: 0)
        }
        // A partial command goes last, so Return still does what it did.
        if prefs.commandBar, let near = AddressCommand.near(typed, in: self) {
            list.append(.command(near))
        }
        // The menus' commands and Settings' pages, as Arc's Command Bar has
        // them: under the rest, never the row Return takes.
        if prefs.commandBar, !list.isEmpty {
            list += AddressCommand.listed(typed, in: self).map(Suggestion.command)
        }
        // An installed extension's button, to press from the field.
        if prefs.commandBar,
           !list.isEmpty {
            list += AddressCommand.extensions(typed, in: self).map(Suggestion.command)
        }
        // Neither a page already open nor a command has an address to
        // complete towards. And with a command on top, Return runs it: a
        // grey ending in the field ("history" finishing as history.com)
        // would promise a place Return doesn't go to.
        // Towards where you have been first, as before bookmarks were here,
        // then towards a bookmark.
        let places = list.filter { $0.kind != .open && $0.kind != .elsewhere && !$0.kind.isCommand }
        let ending = command != nil ? nil
            : history.completion(
                for: typed,
                among: places.filter { $0.kind != .bookmark } + places.filter { $0.kind == .bookmark }
            )
        // Worked out from the addresses, before a search page's row is read
        // as the words it searched: the grey ending still finishes an address.
        return (readAsSearches(list, typed: typed), ending)
    }

    /// A page from history that is a search's results reads as the search
    /// it was, "naruto vs one piece" on Reddit, instead of its address
    /// (reddit.com/search/?q=naruto%20vs%20one%20piece): the words, the
    /// site's name, and the mark of a past search. It still goes to that
    /// page. One that is the search the field is already offering, your
    /// engine for exactly what was typed, isn't shown twice.
    private func readAsSearches(_ list: [Suggestion], typed: String) -> [Suggestion] {
        guard list.contains(where: { $0.kind == .visited }) else {
            return list
        }
        let engine = prefs.engine.template(custom: prefs.customEngine)
        let sites = [SearchSite(
            name: prefs.engine.name(custom: prefs.customEngine),
            host: Engine.bareHost(of: engine) ?? "",
            template: engine
        )]
            + prefs.keywords.filter { Keyword.accepts($0.template) }.map {
                SearchSite(name: $0.name, host: $0.name, template: $0.template)
            }
            + SiteSearch.builtIn
            + (profileID == Profile.personalID ? SiteSearch.learned : [])
        let asked = typed.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set<String>()
        return list.compactMap { place in
            guard place.kind == .visited,
                  let (site, words) = sites.lazy.compactMap({ site in
                      SiteSearch.words(in: place.url, searchedOn: site).map { (site, $0) }
                  }).first
            else {
                return place
            }
            if site.template == engine, words.lowercased() == asked {
                return nil
            }
            // "naruto+vs" and "naruto%20vs" are two pages but one search.
            guard seen.insert(site.template + " " + words.lowercased()).inserted else {
                return nil
            }
            return Suggestion(key: words, title: site.name, url: place.url, kind: .searched)
        }
    }

    /// ⌘K's last row: where what was typed goes when it isn't an open page.
    /// On a blank tab that tab takes it, as before; over a page, a new tab.
    private func switcherFallback() -> Suggestion? {
        let words = typed.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty, let url = destination(for: words) else {
            return nil
        }
        let isAddress = Address.file(from: words) ?? Address.url(from: words) != nil
        let here = active?.isBlank ?? true
        let title = isAddress
            ? (here ? "Open in this tab" : "Open in a new tab")
            : (here ? "Search in this tab" : "Search in a new tab")
        return Suggestion(key: words, title: title, url: url, kind: isAddress ? .known : .search)
    }

    /// A quiet line in ⌘K's list when it has no page to offer, so an empty
    /// switcher reads as an answer rather than as one still working.
    var switcherNote: String? {
        guard summoning, offers.isEmpty else {
            return nil
        }
        return typed.trimmingCharacters(in: .whitespaces).isEmpty ? "No other tabs open" : "No open tab matches"
    }

    /// ⌘T's floating field before anything is typed, with Recent places in
    /// the new tab on in Settings (off unless asked for): the last few places
    /// you went that aren't open in this window (⌘K is for those), so the
    /// likeliest new tab is an arrow key away. Only from this Mac's history,
    /// nothing asked of anybody, and nothing from a private tab, which keeps
    /// no history to offer. They follow the selected Open Blank Tab command.
    private func recentPlaces() -> [Suggestion] {
        guard active?.shy != true else {
            return []
        }
        let open = Set(tabs.compactMap { $0.address.map(History.identity(for:)) })
        return history.recent()
            .filter { !open.contains($0.key) }
            .prefix(3)
            .map { Suggestion(key: $0.address, title: $0.title, url: $0.url, kind: .visited) }
    }

    /// What is open, most recently looked at first, filtered by what has been
    /// typed. On an empty field this is the whole point of the summon: it is
    /// the tab strip, except you read it only when you ask for it. Not the
    /// tab in front, which ⌘K is pressed over — unless `front`: the address
    /// field raised from another app (Launcher.swift) is pressed over none.
    func openPages(matching typed: String, front: Bool = false) -> [Suggestion] {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return tabs
            .filter { (front || $0.id != activeID) && !$0.isBlank && !hides($0) }
            .filter { tab in
                guard !needle.isEmpty else {
                    return true
                }
                let address = tab.address.map { Address.pretty($0) } ?? ""
                let raw = (tab.name ?? "").isEmpty ? tab.title.lowercased() : ""
                return tab.label.lowercased().contains(needle) || raw.contains(needle) || address.contains(needle)
            }
            .sorted { $0.touched > $1.touched }
            .prefix(needle.isEmpty ? 6 : 3)
            .compactMap { tab in
                guard let url = tab.address else {
                    return nil
                }
                return Suggestion(
                    key: tab.label,
                    title: Address.pretty(url),
                    url: url,
                    kind: .open,
                    tab: tab.id
                )
            }
    }

    /// A row clicked in the list, taken directly rather than through the
    /// keyboard's selection. The pointer and the arrow keys are answering the
    /// same question but must not share an answer: a list that appears under a
    /// resting cursor would otherwise rewrite the field before you had moved.
    func take(_ offer: Suggestion) {
        // ⌘K's own last row, chosen with the pointer: a new tab, as Return.
        let aside = summoning && active?.isBlank == false
        summoning = false
        if case .command(let command) = offer.kind {
            command.run(on: self)
        } else if let id = offer.tab, let tab = tabs.first(where: { $0.id == id }) {
            // From the empty page of a pair, as Return takes it (submit):
            // that tab comes into the pair.
            if let blank = active,
               blank.isBlank,
               split(for: blank) != nil,
               tab.shy == blank.shy,
               split(for: tab)?.contains(blank.id) != true {
                fill(blank, with: tab)
            } else {
                select(tab, taking: true)
            }
        } else if launching || aside {
            open(offer.url, foreground: true, from: active, loose: true)
        } else {
            (active ?? tabs.first)?.go(to: offer.url)
        }
        editing = false
        typed = ""
        picked = nil
    }

    /// A backspace means the ending was not wanted. Recomputing it on the very
    /// next keystroke is right; putting it back on this one is what makes a
    /// field impossible to shorten.
    func stopCompleting() {
        ending = nil
    }

    /// Tab with a site offered: the site goes into the field as a chip, and
    /// what was typed to name it is let go. True when it did.
    func lockSiteOffer() -> Bool {
        guard prefs.searchesSites, siteChip == nil, let site = siteOffer else {
            return false
        }
        siteOffer = nil
        typed = ""
        siteChip = site
        return true
    }

    /// The arrow keys walk the list, and walking off the top lets go of it.
    func walk(_ step: Int) {
        guard !offers.isEmpty else {
            return
        }
        // A tab picked by what was typed, let go of: its address goes from
        // the grey ending too, so Return opens what was typed.
        if typing.pickedByTyping, picked == 0, step < 0 {
            ending = nil
        }
        switch picked {
        case nil:
            picked = step > 0 ? 0 : offers.count - 1
        case let here?:
            let next = here + step
            picked = (next < 0 || next >= offers.count) ? nil : next
        }
    }

    // MARK: - the address field

    func openBlankTabFromMenu() {
        if let group = launchGroup {
            newTab(inGroup: group, allowFloating: false)
        } else {
            newTab()
        }
    }

    /// The address bar kept in sight (Settings › Always show the address
    /// bar) is on screen: in the row above the page, which stays with the
    /// column folded away, or at the top of the column or before the tabs
    /// across the top while they are out. Not while a page fills the screen,
    /// nor in a column of icons, which has no room for it.
    var addressLineInSight: Bool {
        guard prefs.addressLine, !frontFillsHere else {
            return false
        }
        if prefs.toolbar {
            return true
        }
        if folded {
            return false
        }
        return !prefs.iconColumn
    }

    /// ⌘L selects the current address. With the bar on screen it gets
    /// the keys unless the floating field was chosen in Settings (#2200).
    /// A click in the bar edits there, including when it is over the page.
    func edit(inAddressLine: Bool = false, floating: Bool = false) {
        inlineEdit = !floating && (inAddressLine || (addressLineInSight && !prefs.floatingAddressOnCommand))
        // Again while it is up over the page: put away, as Escape would.
        if editing, !summoning, !launching, active?.isBlank == false {
            putAway()
            return
        }
        // From ⌘T or ⌘K, what was typed stays, for this page now.
        let words = wordsToCarry
        summoning = false
        launching = false
        // A peek in front is the page being read: its address, not the
        // one of the tab underneath (idea 691).
        let peek = words == nil && peekInFront && addressForField(inPeek: true) != nil
        typed = words ?? shownAddress(inPeek: peek)
        editing = true
        editingPeek = peek
        focusRequest += 1
    }

    func dismiss() {
        summoning = false
        cycling = false
        // The floating new tab was never a tab: nothing is left behind but
        // what was typed, for the next ⌘T to carry on with.
        if launching {
            launchDraft = typed
            launching = false
            siteChip = nil
            editing = false
            typed = ""
            return
        }
        // Esc with a site in the field: the site goes, the field stays.
        if siteChip != nil {
            siteChip = nil
            return
        }
        // Esc on the empty page of a pair: the page isn't wanted after all.
        if let tab = active, tab.isBlank, split(for: tab) != nil {
            editing = false
            typed = ""
            close(tab)
            return
        }
        // The bar's field over a blank tab (⌘L, a click there): the tab's
        // own field in the middle comes back, empty, as it was.
        if inlineEdit, active?.isBlank == true {
            editing = false
            typed = ""
            focusRequest += 1
            return
        }
        // A blank tab has nothing behind the field to go back to.
        guard active?.isBlank == false else {
            return
        }
        editing = false
        typed = ""
    }

    /// Shift-Return, once Settings › Browsing › Shift-Return searches with
    /// has an engine (#848): exactly what was typed, searched there. The
    /// row picked, the ending offered, a site in the field and a site
    /// shortcut are all passed over — the words go as they are, the way a
    /// search for an address someone typed would. False, with none chosen,
    /// leaves the key to Return.
    @discardableResult
    func submitToShiftEngine() -> Bool {
        guard let engine = prefs.shiftEngine else {
            return false
        }
        guard let url = Engine.url(for: typed, template: engine.template(custom: prefs.shiftCustom)) else {
            refusals += 1
            return true
        }
        summoning = false
        siteChip = nil
        picked = nil
        if launching {
            // The floating new tab, as Return: a tab of its own.
            open(url, foreground: true, from: active, loose: true)
        } else {
            (active ?? tabs.first)?.go(to: url)
        }
        editing = false
        typed = ""
        return true
    }

    /// Return. A row picked from the list wins; otherwise what the field was
    /// finishing for you wins; otherwise what you actually typed. If none of
    /// those is a place, nothing happens and the field says so.
    ///
    /// `aside`: ⌘Return, as in Safari. The place opens in a new tab and the
    /// tab you were on is left as it was, behind it unless `front` (⇧⌘Return)
    /// asks to go there.
    func submit(aside: Bool = false, front: Bool = false) {
        // ⌘Return in ⌘T's floating field: exactly what is in the field, in a
        // tab of its own as Return would, no row of the list and no grey
        // ending taken (#2308). An ending accepted with Tab is in the field.
        if aside, launching, !summoning, siteChip == nil {
            let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let url = destination(for: text) else {
                refusals += 1
                return
            }
            picked = nil
            if let page = InternalPage(url: url) {
                show(page)
                return
            }
            let address = Address.url(from: text) != nil
            goFromField(
                to: url,
                fromSwitcher: false,
                aside: false,
                front: true,
                typedAddress: address,
                guessed: address && !text.contains("://")
            )
            return
        }
        // Words given to ⌘K over a page go to a new tab (see switcherFallback).
        let fromSwitcher = summoning && active?.isBlank == false
        // A page already open is switched to, not opened again.
        if let picked,
           offers.indices.contains(picked),
           let id = offers[picked].tab,
           let tab = tabs.first(where: { $0.id == id }) {
            summoning = false
            // From the empty page of a pair: that tab comes into the pair.
            if let blank = active,
               blank.isBlank,
               split(for: blank) != nil,
               !aside,
               tab.shy == blank.shy,
               split(for: tab)?.contains(blank.id) != true {
                fill(blank, with: tab)
                return
            }
            select(tab, taking: true)
            editing = false
            typed = ""
            return
        }

        // The switcher proposes nothing but pages you have open. It still has
        // to accept an address typed into it, though — the two fields look
        // alike, and a Return that quietly does nothing is the worst answer
        // either of them could give.
        if summoning {
            summoning = false
            guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else {
                editing = false
                return
            }
        }

        // The row the arrow keys chose, or else the top one: a command is
        // only ever on top, and there it is what Return does. Walked past,
        // Return goes where it always went.
        let chosen = (picked.flatMap { offers.indices.contains($0) ? offers[$0] : nil }) ?? offers.first
        if case .command(let command) = chosen?.kind {
            if command == .openBlankTab, aside {
                return
            }
            command.run(on: self)
            editing = false
            typed = ""
            picked = nil
            return
        }

        // vnc://, ssh://, an app's own link: typed for the app that opens
        // it, as Safari does (#1473), not searched for.
        if picked == nil, ending == nil, siteChip == nil, let url = Address.otherApp(from: typed) {
            if Store.testing {
                Browser.handedOff.append("\(url.scheme ?? ""): typed")
            } else {
                NSWorkspace.shared.open(url)
            }
            editing = false
            typed = ""
            return
        }

        let target: URL?
        if let picked, offers.indices.contains(picked) {
            target = offers[picked].url
        } else if ending != nil {
            target = History.finishedPlace(completed, among: offers) ?? Address.url(from: completed)
        } else {
            target = destination(for: typed)
        }

        guard let url = target else {
            refusals += 1
            return
        }
        // search://settings and the rest: the page's own tab, one of each.
        if let page = InternalPage(url: url) {
            show(page)
            picked = nil
            return
        }
        // An address typed (or finished from what was typed), not a search:
        // kept under the name it was typed by if the site sends you elsewhere.
        let typedAddress = picked == nil && (ending != nil || Address.url(from: typed) != nil)
        // Typed as it is, with no scheme, and nothing picked or finished
        // from the list: the field's guess at an address, not one you
        // confirmed. If it can't be found, it isn't tried again by itself
        // unless you have been there before (DNSRetry).
        let guessed = picked == nil && ending == nil && siteChip == nil
            && !typed.contains("://") && Address.url(from: typed) != nil
        goFromField(
            to: url,
            fromSwitcher: fromSwitcher,
            aside: aside,
            front: front,
            typedAddress: typedAddress,
            guessed: guessed
        )
    }

    /// An explicit address skips draft completion, commands and site searches,
    /// but goes where Return would send an address from this field.
    func submit(address: URL) {
        let fromSwitcher = summoning && active?.isBlank == false
        summoning = false
        goFromField(to: address, fromSwitcher: fromSwitcher, aside: false, front: false, typedAddress: true)
    }

    private func goFromField(
        to url: URL,
        fromSwitcher: Bool,
        aside: Bool,
        front: Bool,
        typedAddress: Bool,
        guessed: Bool = false
    ) {
        var going: Tab?
        if launching || fromSwitcher, !aside {
            // The floating new tab: what was typed gets a tab of its own, and
            // the page the field was raised over stays as it was. The same for
            // ⌘K, whose field looks no different.
            going = open(url, foreground: true, from: active, loose: true)
        } else if aside {
            // Opened behind the page by hand, as a ⌘-clicked link is: it may
            // wait to load (Settings › Tabs › Load background tabs…).
            going = open(url, foreground: front, from: active, mayWait: true)
        } else if editingPeek, peekInFront, let peek = peekTab {
            peek.go(to: url)
        } else {
            going = active ?? tabs.first
            going?.go(to: url)
        }
        if let going {
            going.typedAddress = typedAddress && !going.shy && !going.bench ? (url, Date(), nil) : nil
        }
        if guessed, let going {
            going.dnsRetry.typedGuess(url)
        }
        going?.httpsGuess = guessed && url.scheme == "https" ? url : nil
        editing = false
        typed = ""
    }

    // MARK: - the page

    func zoom(by factor: CGFloat) {
        if prefs.spreadPages, spacesSpread, spreadShows != .spaces {
            magnifySpread(by: factor)
            return
        }
        active?.magnify(by: factor)
    }

    func resetZoom() {
        if prefs.spreadPages, spacesSpread, spreadShows != .spaces {
            magnifySpread(to: 1)
            return
        }
        active?.resetZoom()
    }

    var handlesOwnPageZoom: Bool {
        if prefs.spreadPages, spacesSpread, spreadShows != .spaces {
            return true
        }
        return active?.page != nil
    }

    private func magnifySpread(by factor: CGFloat) {
        magnifySpread(to: spreadZoom * factor)
    }

    private func magnifySpread(to value: CGFloat) {
        let wanted = min(3, max(0.4, value))
        guard abs(wanted - spreadZoom) > 0.004 else {
            return
        }
        spreadZoom = wanted
        announce("\(Int((wanted * 100).rounded()))%")
    }

    /// ⌘⇧R. The article, and nothing that was arranged around it.
    // MARK: - dark pages

    /// Whether ⇧⌘D has anything to do: on, not paused, and the frame dark,
    /// since a light frame darkens nothing.
    var canDusk: Bool {
        canDusk(active)
    }

    /// The same for a given tab: the site card's, which in Split View can be
    /// the page beside the one with the keys.
    func canDusk(_ tab: Tab?) -> Bool {
        prefs.darkensPages && !Dusk.shared.paused && Dusk.frameIsDark
            && Dusk.host(of: tab?.pageAddress) != nil
    }

    /// ⇧⌘D: the site you're on, darkened or left as it is, the other way
    /// from now. Kept for the site; in a private tab, for this page alone.
    func toggleDusk() {
        if toLittle("view.dusk") {
            return
        }
        guard canDusk, let tab = active else {
            return
        }
        dusk(!tab.dusked, tab)
    }

    func dusk(_ on: Bool, _ tab: Tab) {
        guard let host = Dusk.host(of: tab.pageAddress) else {
            return
        }
        if tab.shy {
            tab.built?.evaluateInSearch(Dusk.shared.forced(for: host, on))
        } else {
            Dusk.shared.choose(on, for: host, native: tab.duskNative)
        }
    }

    /// ⌥⇧⌘D: every page as its site made it, until pressed again or Search
    /// quits. For showing someone a site the way they see it.
    func pauseDusk() {
        guard prefs.darkensPages else {
            return
        }
        Dusk.shared.pause(!Dusk.shared.paused)
        announce(Dusk.shared.paused ? "Pages as their sites made them, until ⌥⇧⌘D" : "Light pages darkened again")
    }

    /// The darkening as it now stands, into every tab's next page and the
    /// page each is showing: taken over, let go, or, for a site not known
    /// yet, looked at.
    private func redusk() {
        for tab in tabs + parkedTabs + shownApart {
            tab.arm(hiding: curtain.css(on: curtain.host(of: tab.address)))
            guard let web = tab.built else {
                continue
            }
            let host = Dusk.host(of: tab.pageAddress)
            if Dusk.shared.unsure(host) {
                // ⇧⌘D taken back on a site dark by itself: the choice is
                // forgotten, so the site is "unsure" again, and duskLook
                // passes a darkened tab by. Let go here, or it stayed dark
                // (#2617).
                if Dusk.letsGoUnsure(dusked: tab.dusked, shy: tab.shy, native: tab.duskNative) {
                    web.evaluateInSearch(Dusk.letGo)
                } else {
                    duskLook(tab)
                }
            } else {
                web.evaluateInSearch(Dusk.shared.update(for: host))
            }
        }
    }

    /// Pages this browser looks after that are no tab of its own: the peek,
    /// and small windows' (Little.swift). Left out, a site not known yet
    /// was never looked at in them, and stayed light (#2368).
    var shownApart: [Tab] {
        let littles = LittleWindow.all.map(\.tab).filter { $0.built?.navigationDelegate === self }
        return (allPeekPages + littles).filter { tab in !tabs.contains { $0 === tab } }
    }

    /// A page on a site not known to be light, looked at from outside as it
    /// is drawn (see Dusk.look). Light, and it is darkened now, and every
    /// page of the site after it from its first frame; dark, and it is left
    /// with nothing in it.
    /// `then` once it has its answer, and the page is darkened if it is going
    /// to be; at once if there is nothing to look at.
    func duskLook(_ tab: Tab, then: (() -> Void)? = nil) {
        guard let web = tab.built,
              let url = web.url,
              let host = Dusk.host(of: url),
              Dusk.shared.unsure(host),
              !tab.dusked
        else {
            then?()
            return
        }
        Dusk.look(at: web) { [weak self, weak tab] dark in
            MainActor.assumeIsolated {
                guard let self, let tab, let dark, tab.built === web, web.url == url, Dusk.shared.unsure(host) else {
                    then?()
                    return
                }
                tab.duskNative = dark
                // A private tab remembers nothing, not even this.
                if !tab.shy {
                    Dusk.shared.saw(host, dark: dark)
                }
                guard !dark, let script = Dusk.shared.script(for: host, light: true) else {
                    then?()
                    return
                }
                web.evaluateInSearch(script) { _ in then?() }
                tab.arm(hiding: self.curtain.css(on: self.curtain.host(of: tab.address)))
            }
        }
    }

    func toggleReader() {
        if toLittle("view.reader") {
            return
        }
        guard let tab = active else {
            return
        }
        tab.toggleReader { [weak self] worked in
            guard !worked else {
                return
            }
            self?.announce("Nothing to read on this page")
        }
    }

    func reloadTargets(fromOrigin: Bool = false) -> [Tab] {
        if peekInFront, let peekTab {
            return [peekTab]
        }
        if !fromOrigin, !selectedTabIDs.isEmpty {
            let picked = pickedTabs
            if !picked.isEmpty {
                return picked
            }
        }
        return active.map { [$0] } ?? []
    }

    func reload(fromOrigin: Bool = false) {
        for tab in reloadTargets(fromOrigin: fromOrigin) {
            tab.reload(fromOrigin: fromOrigin)
        }
    }

    private var siteDataReloadTab: Tab? {
        littleInFront?.tab ?? (peekInFront ? peekTab : active)
    }

    /// A small window with the keys: the menus' page commands are its page's,
    /// not the tab of this window behind it (#2548, LittleWindow.run).
    var littleInFront: LittleWindow? {
        LittleWindow.owning(NSApp.keyWindow)
    }

    /// Hands a page command to the small window in front, if one is.
    private func toLittle(_ id: String) -> Bool {
        guard let little = littleInFront else {
            return false
        }
        little.run(id)
        return true
    }

    var canClearSiteAndReload: Bool {
        SiteDataReload.site(at: siteDataReloadTab?.siteDataReloadAddress) != nil
    }
    func clearSiteAndReload() {
        siteDataReloadTab?.clearSiteAndReload()
    }

    func back() {
        active?.back()
    }
    func forward() {
        active?.forward()
    }

    /// Back / Forward toolbar button click: ⌘-click opens the previous or next
    /// page in a new tab (behind unless ⇧ is held, matching ⌘-clicked links);
    /// a plain click navigates in place (#1924).
    func backClick(from tab: Tab? = nil, modifiers: NSEvent.ModifierFlags? = nil) {
        let flags = modifiers ?? NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if flags.contains(.command) {
            _ = openHistoryStep(back: true, from: tab, foreground: flags.contains(.shift))
        } else {
            back()
        }
    }

    func forwardClick(from tab: Tab? = nil, modifiers: NSEvent.ModifierFlags? = nil) {
        let flags = modifiers ?? NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        if flags.contains(.command) {
            _ = openHistoryStep(back: false, from: tab, foreground: flags.contains(.shift))
        } else {
            forward()
        }
    }

    /// Opens the previous or next history page in a new tab beside `tab` (#1924).
    @discardableResult
    func openHistoryStep(back: Bool, from tab: Tab? = nil, foreground: Bool = false) -> Tab? {
        guard let tab = tab ?? active, let url = tab.stepURL(back: back) else {
            return nil
        }
        return openHistoryURL(url, from: tab, foreground: foreground)
    }

    @discardableResult
    func openHistoryURL(_ url: URL, from tab: Tab? = nil, foreground: Bool = false) -> Tab {
        let source = tab ?? active
        let opened = open(url, foreground: foreground, from: source, mayWait: !foreground, link: true)
        sayOpenedBehind(foreground)
        return opened
    }
}

// MARK: - WebKit

extension Browser: WKNavigationDelegate, WKUIDelegate {
    /// Every navigation is decided in `decide` below; this form of the
    /// question also hands over the page's preferences, the only place a
    /// site allowed to play sound by itself can say so (see Autoplay). Only
    /// a page that is allowed to load, in the tab's own frame, is touched.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        decide(webView, action) { [weak self] policy in
            if policy == .allow, action.targetFrame?.isMainFrame == true, let page = webView as? PageView {
                page.startsNewPage = action.navigationType != .backForward && action.navigationType != .reload
            }
            // Revoke before WebKit can run the old document's unload handlers.
            // A nil target is a new window, not this tab leaving its document,
            // and a jump to a #fragment of the same page keeps it: the click
            // is still the page's (see PopupGesture.leavesDocument).
            if policy == .allow,
               action.targetFrame?.isMainFrame == true,
               PopupGesture.leavesDocument(
                   to: action.request.url,
                   from: webView.url,
                   reload: action.navigationType == .reload,
                   method: action.request.httpMethod
               ) {
                self?.popupTab(for: webView)?.popupGesture.clear()
            }
            // Where the tab's own frame is going, and how: a site that
            // can't be found is tried again only for a plain GET (DNSRetry).
            if policy == .allow,
               action.targetFrame?.isMainFrame == true,
               let url = action.request.url,
               let tab = self?.tab(for: webView) ?? self?.littleTab(for: webView) {
                tab.dnsRetry.going(
                    to: url,
                    method: action.request.httpMethod,
                    form: [.formSubmitted, .formResubmitted].contains(action.navigationType)
                )
                // The typed guess is only for its own load: a link, a form
                // or another site started in the meantime never falls back
                // to http:// on its behalf (HTTPSGuess, #2618).
                if let guess = tab.httpsGuess,
                   action.navigationType != .other || action.request.httpMethod?.uppercased() ?? "GET" != "GET"
                   || url.scheme?.lowercased() != "https" || url.host()?.lowercased() != guess.host()?.lowercased()
                   || url.port != guess.port {
                    tab.httpsGuess = nil
                }
                if DNSRetry.failsForTest(url) {
                    decisionHandler(.cancel, preferences)
                    self?.failForTest(webView, url)
                    return
                }
            }
            if policy == .allow, action.targetFrame?.isMainFrame ?? true, let url = action.request.url {
                let shy = self?.tab(for: webView)?.shy == true || !webView.configuration.websiteDataStore.isPersistent
                Autoplay.apply(
                    to: preferences,
                    for: url,
                    shy: shy,
                    made: webView.configuration.mediaTypesRequiringUserActionForPlayback
                )
                PrivacySignal.apply(to: preferences, shy: shy)
                HTTPSFirst.apply(to: preferences, for: url)
            }
            decisionHandler(Browser.staying(policy), preferences)
        }
    }

    /// WebKit's allow, kept in Search (#2159): a plain `.allow` lets WebKit
    /// hand a page whose site has an app of its own — a web app added to the
    /// Dock from Safari — to that app, without asking, even on a redirect.
    /// A page the window let load stays in it, as in Safari, Chrome and Arc;
    /// a link from another app still goes wherever macOS sends it. WebKit's
    /// _WKNavigationActionPolicyAllowWithoutTryingAppLink, the one after
    /// `.download`; any other answer is passed on as it was.
    nonisolated static func staying(_ policy: WKNavigationActionPolicy) -> WKNavigationActionPolicy {
        guard policy == .allow else {
            return policy
        }
        return WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.download.rawValue + 1) ?? policy
    }

    /// Links the window has no business showing — mail, calls, an app's own
    /// scheme — are handed to whoever does own them.
    private func decide(
        _ webView: WKWebView,
        _ action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // A coding agent's tab stays on the web: no file to download, none of
        // Search's own pages, no file:// and no link handed to another app,
        // whoever asked — the agent, the page, or a link it clicked.
        if tab(for: webView)?.agent == true,
           action.shouldPerformDownload || !(action.request.url.map(AgentRules.mayLoad) ?? true) {
            AgentControl.log.notice("a page in an agent's tab was kept from going somewhere")
            decisionHandler(.cancel)
            return
        }
        // "Download Image" from the page's own context menu and a link with
        // the `download` attribute arrive as an ordinary-looking action with
        // this one flag set. ("Download Linked File" doesn't come this way:
        // see contextMenuDidCreateDownload below.) Answered
        // with `.allow`, as anything else here was, WebKit tries to load it
        // as if it were the next page — nowhere for that to go, so nothing
        // happens and nothing says why. `.download` is what turns it into
        // the `WKDownload` that `didBecome download:` below already knows
        // what to do with.
        guard !action.shouldPerformDownload else {
            decisionHandler(.download)
            return
        }
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }

        // A sign-in sent by the page's own script, which the page's side of
        // Forms.swift never hears about: no submit event, no button. The
        // policy question still comes, while the boxes are still filled.
        if action.navigationType == .formSubmitted,
           action.sourceFrame.isMainFrame,
           action.targetFrame?.isMainFrame == true {
            tab(for: webView)?.formSent()
        }

        // An extension's OAuth sign-in coming back: the address is the
        // answer, handed to the extension, and never loaded.
        if ExtensionAuth.intercept(
            url,
            mainFrame: action.targetFrame?.isMainFrame == true,
            browser: self,
            from: webView
        )
            || ExtensionAuth.handOver(
                url,
                mainFrame: action.targetFrame?.isMainFrame == true,
                browser: self,
                from: webView
            )
            || AISignIn.intercept(
                url,
                mainFrame: action.targetFrame?.isMainFrame == true,
                in: tab(for: webView),
                browser: self
            ) {
            decisionHandler(.cancel)
            return
        }

        // 0.0.0.0, as a dev server prints it: this Mac, as localhost (see
        // Address.reachable). Bare youtube.com goes straight to www.youtube.com
        // (see Address.canonical). Only the page itself; a frame goes nowhere.
        if action.targetFrame?.isMainFrame == true,
           let rewritten = Address.reachable(url)
           ?? ((action.request.httpMethod ?? "GET").uppercased() == "GET" ? Address.canonical(url) : nil) {
            decisionHandler(.cancel)
            webView.load(URLRequest(url: rewritten))
            return
        }

        // An extension's rule sending a site to one of its pages (Norma's
        // block page): that page needs another view too.
        if #available(macOS 15.4, *), routeRuleRedirect(action, from: webView) {
            decisionHandler(.cancel)
            return
        }

        // A website returning to a public extension page needs another view.
        if #available(macOS 15.4, *), routeExtensionReturn(action, from: webView) {
            decisionHandler(.cancel)
            return
        }

        // An extension's page sending its own tab to a website (see
        // replace(_:going:)).
        if #available(macOS 15.4, *),
           ["http", "https"].contains(scheme),
           action.targetFrame?.isMainFrame ?? true,
           webView.url?.scheme == Extensions.scheme,
           let tab = tab(for: webView) {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.replace(tab, going: url) }
            return
        }

        // ⌘-click opens beside this tab and leaves you where you are; ⌘⇧-click
        // takes you with it.
        //
        // The middle button is not judged here. WebKit hands the browser a
        // navigation action for a ⌘-click and none at all for a middle one,
        // and where it does report a button it answers with a mask — 1 left,
        // 2 right, 4 middle — so a check for 2 here would have meant the right
        // button, not the middle (see MiddleRelay, which is where the middle
        // button is answered).
        //
        // Should a WebKit ever hand one over for the middle button after all,
        // it is cancelled: MiddleRelay has already opened the link in a tab of
        // its own, and letting this one through would take the page there too.
        if action.navigationType == .linkActivated, action.buttonNumber == 4 {
            decisionHandler(.cancel)
            return
        }
        // The chosen modified click: a peek at the link, over this
        // page (see Peek.swift). Over the peek in front too, as another
        // peek: the link goes on top of the one being read rather than in a
        // tab the peek would cover.
        if prefs.peeksLinks,
           action.navigationType == .linkActivated,
           ["http", "https"].contains(scheme),
           prefs.peekClick.modified,
           action.modifierFlags.intersection([.shift, .command, .option, .control]) == prefs.peekClick.flags,
           let from = tab(for: webView) ?? peekPage(of: webView),
           from === peekTab || !peekInFront {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.peek(url, from: from) }
            return
        }
        // ⌥ alone on a link, with Settings › Keyboard & Mouse saying so: the
        // link beside this page, as its menu's Open Link in Split View puts
        // it. Off, it goes on as a plain click, as before (Safari downloads
        // it). ⌥ with ⇧ or ⌘ is a peek's or a ⌘-click's, never this. Only
        // from a tab in the row, as a peek is.
        if prefs.optionClickSplits,
           prefs.splitView,
           action.navigationType == .linkActivated,
           ["http", "https"].contains(scheme),
           action.modifierFlags.intersection([.shift, .command, .option, .control]) == .option,
           let from = tab(for: webView),
           !peekInFront {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.openLinkBeside(url, from: from) }
            return
        }
        // A plain click in a pin, with Settings › Spaces & Pins › Links from
        // pinned tabs open in a new tab on: the page in a tab of its own
        // among the loose ones, and the pin stays where it is (idea 1039).
        // Before the peek: asked for, it takes links elsewhere too.
        if prefs.pinLinksOpenTabs,
           action.navigationType == .linkActivated,
           action.targetFrame?.isMainFrame == true,
           action.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let from = tab(for: webView),
           from.pin != nil,
           Browser.pinWay(
               url,
               from: webView.url,
               newWindow: false,
               pinsPeek: prefs.pinsPeek,
               linksNewTab: true
           ) == .tab {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.sendToSpace(url, from: from) else {
                    return
                }
                self.open(url, foreground: true, from: from, mayWait: true, link: true)
            }
            return
        }
        // A plain click in a pin, on a link to another site: a peek too, when
        // Settings says so (see peeksFromPin). Links into the page's frames
        // are the page's own business. A link the site sends out by way of
        // itself, as Google's results go by google.com/goto, is asked about
        // again at the redirect, still as a click — by then webView.url is
        // already where it is going, so the page it was on is the one in the
        // history.
        if action.navigationType == .linkActivated,
           action.targetFrame?.isMainFrame == true,
           action.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let from = tab(for: webView),
           peeksFromPin(url, in: from, on: webView.backForwardList.currentItem?.url) {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.peek(url, from: from) }
            return
        }
        if action.navigationType == .other,
           action.targetFrame?.isMainFrame == true,
           let from = tab(for: webView),
           followsPeek(url, in: from) {
            decisionHandler(.cancel)
            return
        }
        // From popupTab, not tab(for:): a peek or a small window is not in
        // the row, and a link from a private one must open private too.
        if action.navigationType == .linkActivated,
           ["http", "https"].contains(scheme),
           action.modifierFlags.contains(.command) {
            openClicked(
                url,
                click: action.modifierFlags.contains(.shift) ? .shiftCommand : .command,
                from: popupTab(for: webView),
                view: webView
            )
            decisionHandler(.cancel)
            return
        }

        // The next document gets this site's stylesheet of hidden things,
        // decided here because here is the last moment before it loads.
        // A peek's or a small window's page as well, which is in no row:
        // tab(for:) left it without them, and without the blocker's say
        // for the site, until something else re-armed it (idea 1142).
        if action.targetFrame?.isMainFrame ?? true, let tab = popupTab(for: webView) {
            let host = curtain.host(of: url)
            tab.arm(hiding: curtain.css(on: host), to: url)
            // And the blocker, on or off for where it is going.
            Shield.shared.tune(tab.contentController ?? webView.configuration.userContentController, for: host)
            // The frames that were told about the last page's darkening go
            // with it.
            tab.duskFrames.removeAll()
            // And the frames that played, and the count to the media keys.
            tab.leaving()
        }

        // chrome-extension: an extension's own pages — options, a side
        // panel, a tab it opened. WebKit serves them; nothing else here does.
        if ["http", "https", "file", "about", "data", "blob", "chrome-extension", "webkit-extension"].contains(scheme) {
            decisionHandler(.allow)
        } else if #available(macOS 15.4, *),
                  scheme == ExtensionSandbox.scheme,
                  action.targetFrame?.isMainFrame == false {
            // An extension page's frame on one of its sandbox pages: served
            // by ExtensionSandbox, which only extension pages' views carry.
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            handOff(url, scheme: scheme, action: action, from: webView)
        }
    }

    /// Unlike tabs.update(), a website's navigation must be checked against
    /// web_accessible_resources before using an extension view.
    @available(macOS 15.4, *)
    private func routeExtensionReturn(_ action: WKNavigationAction, from webView: WKWebView) -> Bool {
        guard let tab = tab(for: webView) else {
            return false
        }
        let source = tab.extensionReturn.source(for: action)
        guard let requested = action.request.url else {
            return false
        }
        let target = Extensions.current(requested)
        guard target.scheme == Extensions.scheme, let source else {
            return false
        }
        return handOverExtensionReturn(target, source: source, from: webView, tab: tab)
    }

    /// WebKit marks the navigation it starts for a content rule's redirect
    /// (`_isContentExtensionRedirect`); a page can't. What a page could reach
    /// is still all it gets: the file must be one the extension exposes to
    /// the site the tab was going to, as Chrome requires of a redirect to an
    /// extension's file.
    @available(macOS 15.4, *)
    private func routeRuleRedirect(_ action: WKNavigationAction, from webView: WKWebView) -> Bool {
        guard action.targetFrame?.isMainFrame == true,
              action.responds(to: NSSelectorFromString("_isContentExtensionRedirect")),
              (action.value(forKey: "_isContentExtensionRedirect") as? Bool) == true,
              let tab = tab(for: webView),
              let requested = action.request.url
        else {
            return false
        }
        let source = tab.extensionReturn.ruleSource(for: action)
        let target = Extensions.current(ExtensionRedirectPolicy.ruleTarget(requested))
        guard target.scheme == Extensions.scheme, let source else {
            return false
        }
        return handOverExtensionReturn(target, source: source, from: webView, tab: tab, fromRule: true)
    }

    @available(macOS 15.4, *)
    private func handOverExtensionReturn(
        _ target: URL,
        source: URL,
        from webView: WKWebView,
        tab: Tab,
        fromRule: Bool = false
    ) -> Bool {
        guard !tab.shy,
              let context = Extensions.of(profileID).controller.extensionContext(for: target),
              context.isLoaded,
              context.webViewConfiguration != nil,
              ExtensionRedirectPolicy.allows(
                  target: target,
                  sourceOrigin: source,
                  manifest: context.webExtension.manifest,
                  fromRule: fromRule
              )
        else {
            return false
        }
        let revision = tab.extensionReturn.revision
        DispatchQueue.main.async { [weak self, weak tab, weak webView] in
            guard let self,
                  let tab,
                  let webView,
                  self.tab(for: webView)?.id == tab.id,
                  tab.extensionReturn.revision == revision else {
                return
            }
            self.replace(tab, going: target)
        }
        return true
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if let page = webView as? PageView {
            page.documentIn = false
            page.pendingPage = page.startsNewPage ? navigation : nil
        }
        cancelDisplay(for: webView)
        // What the page behind asked and is still waiting to ask goes with
        // the page: shown later, it would pass for the next page's question.
        if let tab = anyTab(for: webView) ?? peekPage(of: webView) {
            tab.clearPullRequestStatus()
            heldDialogs.removeValue(forKey: tab.id)?.forEach { $0.dismiss() }
        }
        guard let navigation else {
            return
        }
        guard let tab = tab(for: webView) else {
            return
        }
        tab.extensionReturn.started(navigation, at: webView.url)
        // The first navigation after the address was sent is the one it
        // started. Not matched by URL: WebKit writes "https://x.com" as
        // "https://x.com/", and Search itself may send a bare youtube.com
        // to www., so the typed address and webView.url seldom agree.
        if let typed = tab.typedAddress {
            tab.typedAddress = typed.navigation == nil ? (typed.url, typed.at, navigation) : nil
        }
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        SessionCookies.activity(in: webView.configuration.websiteDataStore)
        guard let navigation, let tab = tab(for: webView) else {
            return
        }
        let redirect = tab.extensionReturn.redirected(navigation, to: webView.url)
        guard let redirect,
              #available(macOS 15.4, *),
              handOverExtensionReturn(
                  Extensions.current(redirect.target),
                  source: redirect.source,
                  from: webView,
                  tab: tab
              )
        else {
            return
        }
        webView.stopLoading()
    }

    /// An address for another app — mail, a call, a meeting. The page itself
    /// may ask, or a frame of the page's own site — Zoom's, Teams' and
    /// Slack's "open the app" pages load it into a frame of their own from a
    /// script — or a click inside any frame. A frame from another site that
    /// asks on its own (an advertisement, say) is ignored. And the other app
    /// opens only once you have said so, as in Safari — except a mail or
    /// phone link you just clicked on, which is exactly what it says.
    private func handOff(_ url: URL, scheme: String, action: WKNavigationAction, from webView: WKWebView) {
        let clicked = action.navigationType == .linkActivated
        let source: WKFrameInfo? = action.sourceFrame
        let top = webView.url?.host()?.lowercased() ?? ""
        let asker = source?.securityOrigin.host.lowercased() ?? ""
        let ownSite = source?.isMainFrame == true
            || (!top.isEmpty && !asker.isEmpty && Vault.registrable(asker) == Vault.registrable(top))
        // No target frame is a new window asked for: the frame asking is
        // judged, as for any other frame. A frame of another site that was
        // just clicked in is asking for you: SharePoint's Excel and Word, in
        // a frame of officeapps.live.com, hand "Open in Desktop App" over
        // from a script a moment after the click, and it was dropped without
        // a word (idea 1215). Safari asks; so does Search now.
        let clickedIn = source.map { frame in
            popupTab(for: webView)?.popupGesture.takeHandOff(origin: PopupGesture.origin(frame)) ?? false
        } ?? false
        guard action.targetFrame?.isMainFrame ?? false || clicked || ownSite || clickedIn else {
            if Store.testing {
                Browser.handedOff.append("\(scheme): ignored")
            }
            return
        }
        // An email link, with a webmail chosen (Settings › General): its
        // compose page beside the page, clicked, or once you've said so when
        // the page's script asked (see Webmail.swift).
        if scheme == "mailto", let compose = Mail.compose(for: url) {
            let source = tab(for: webView)
            if clicked {
                openCompose(compose, beside: source)
            } else if Store.testing {
                Browser.handedOff.append("\(scheme): asked")
            } else {
                let name = Mail.webmail.title
                ask(from: webView, show: {
                    let alert = NSAlert()
                    alert.messageText = "Write an email in \u{201C}\(name)\u{201D}?"
                    alert.informativeText = "\(webView.url?.host() ?? "This page") wants to start an email."
                    alert.addButton(withTitle: "Write")
                    alert.addButton(withTitle: "Cancel")
                    Dialogs.show(alert, over: webView) { [weak self, weak source] answer in
                        guard answer == .alertFirstButtonReturn else {
                            return
                        }
                        self?.openCompose(compose, beside: source)
                    }
                }, drop: {})
            }
            return
        }
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: url) else {
            if Store.testing {
                Browser.handedOff.append("\(scheme): no app")
            }
            return
        }
        // The site and the app, for Always allow (AppSites.swift): a web
        // page's registrable domain, and the app's bundle id. Either missing,
        // the question is asked as before, with no box.
        let page = popupTab(for: webView)
        // Private: the tab's, or a page in a store written nowhere. A private
        // page with no tab to hold the choice is never offered the box.
        let shy = page?.shy == true || !webView.configuration.websiteDataStore.isPersistent
        let site = shy && page == nil ? nil
            : AppSites.site(
                top: webView.url,
                frameScheme: source?.securityOrigin.protocol,
                frameHost: source?.securityOrigin.host
            )
        let appID = AppSites.id(of: app)
        if appAllowed(appID, site: site, in: page) {
            if Store.testing {
                Browser.handedOff.append("\(scheme): allowed")
            } else {
                NSWorkspace.shared.open(url)
            }
            return
        }
        // A test run can't show the question (see Dialogs): it says it would.
        if Store.testing {
            Browser.handedOff.append("\(scheme): asked")
            return
        }
        if clicked, ["mailto", "tel"].contains(scheme) {
            // Never back to Search, made the Mac's email app with no webmail
            // chosen: the next app that takes email links.
            if scheme == "mailto" {
                Mail.handToSystem(url)
            } else {
                NSWorkspace.shared.open(url)
            }
            return
        }
        let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
        // Over its own tab only, as a page's own questions are (see ask).
        ask(from: webView, show: {
            let alert = NSAlert()
            alert.messageText = "Open \u{201C}\(name)\u{201D}?"
            alert.informativeText = "\(webView.url?.host() ?? "This page") wants to open \(name)."
            alert.addButton(withTitle: "Open")
            alert.addButton(withTitle: "Cancel")
            // The box, only where there is a pair to keep. Unticked each
            // time: a yes for this link is not a yes for every one after.
            let offered = site.flatMap { site in appID.map { (site, $0) } }
            if case let (site, _)? = offered {
                alert.showsSuppressionButton = true
                alert.suppressionButton?.title = AppSites.offer(site: site, app: name, shy: shy)
                alert.suppressionButton?.state = .off
            }
            Dialogs.show(alert, over: webView) { answer in
                guard answer == .alertFirstButtonReturn else {
                    return
                }
                if case let (site, appID)? = offered, alert.suppressionButton?.state == .on {
                    self.allowApp(appID, site: site, in: page, shy: shy)
                }
                NSWorkspace.shared.open(url)
            }
        }, drop: {})
    }

    /// A link that asks for a new window gets a new tab. The configuration
    /// WebKit hands over has to be the one the new view is built with, or the
    /// opener and the opened can't talk to each other.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let opener = popupTab(for: webView) else {
            return nil
        }
        // Google Meet's own little window, which its page asked for just
        // now, on a click or Search's tab switch: a floating panel, not a
        // tab (see MeetPiP.swift).
        switch MeetPiP.take(
            for: opener,
            from: webView,
            action: action,
            features: windowFeatures,
            configuration: configuration,
            browser: self
        ) {
        case .open(let pip):
            return pip
        case .refuse:
            return nil
        case .pass:
            break
        }
        let clicked = opener.popupGesture.take(
            origin: PopupGesture.origin(action.sourceFrame),
            mainFrame: action.sourceFrame.isMainFrame
        )
        if !clicked {
            // A second window for a click that already had its one: the
            // duplicate one click must not make, said nowhere.
            if opener.popupGesture.spent() {
                return nil
            }
            // No click just before: refused, and the tab says so (see
            // BlockedPopups.swift), unless you allowed pop-ups from this site
            // and it is the site's own page or frame asking.
            guard popupsAllowed(opener, from: action.sourceFrame, top: opener.committed ?? webView.url) else {
                opener.noteBlocked(action.request.url)
                return nil
            }
        }
        let from = opener.id
        // The link menu's Open Link in New Tab, asked for in the last second.
        // Read once: reading it takes it.
        // A window the page opens for a press of the middle button, as Google
        // Drive's folders do, goes behind too, as a middle-clicked link's tab
        // does and as Chrome puts it; ⇧ as well brings it forward (#1243).
        // So does one for a press with ⌘ held — a palette's ⌘↵, a
        // row's ⌘-click — as a ⌘-clicked link's does (#1888).
        // WebKit hands these over with no modifier flags; the press said.
        let behind = (webView as? PageView)?.takeBehind() == true
            || (clicked && opener.popupGesture.behind && !action.modifierFlags.contains(.shift))
        // Its Open Link in Split View, the same way.
        let beside = (webView as? PageView)?.takeBeside() == true
        // Its Open Link in Private Tab: not this configuration, which holds
        // the opener's store, but a private tab of its own, as the bookmarks
        // bar's Open in Private Tab makes one. No opener: nothing of this
        // page's reaches it.
        if (webView as? PageView)?.takePrivate() == true {
            if let url = action.request.url {
                DispatchQueue.main.async { [weak self] in self?.openShy(url) }
            }
            return nil
        }
        let popup = windowFeatures.width != nil || windowFeatures.height != nil
            || windowFeatures.toolbarsVisibility?.boolValue == false
        // A pop-under: a tab for another site, opened by a press of the
        // mouse that wasn't on a link to it (see PopUnders.swift). Not for
        // a link menu's choice, nor a page you allowed pop-ups from, nor
        // where the blocker is off.
        if clicked,
           PopUnders.on(for: opener.committed ?? webView.url),
           !behind,
           !beside,
           opener.popupGesture.pointer,
           PopUnders.refuses(
               target: action.request.url,
               page: opener.committed ?? webView.url,
               frameScheme: action.sourceFrame.securityOrigin.protocol,
               frameHost: action.sourceFrame.securityOrigin.host,
               link: opener.popupGesture.link,
               sized: popup
           ),
           !popupsAllowed(opener, from: action.sourceFrame, top: opener.committed ?? webView.url) {
            opener.noteBlocked(action.request.url)
            return nil
        }
        // A link clicked open in a new tab, to a site Settings sends to
        // another space: there instead, without its opener, which is in
        // another space's store anyway (see SpaceRoutes.swift). A window
        // the page opens from a script, or sizes, keeps its opener here.
        if clicked,
           !beside,
           !popup,
           action.navigationType == .linkActivated,
           (action.request.httpMethod ?? "GET").uppercased() == "GET",
           let url = action.request.url,
           sendToSpace(url, from: opener) {
            return nil
        }
        // The link menu's Open Link in New Tab or Split View on a small
        // window's page: a tab in the space chosen for that window, as a
        // ⌘-click's (see openClicked). Its other new windows are small
        // windows, below.
        if behind || beside, let url = action.request.url, sendToChosenSpace(url, from: opener) {
            return nil
        }
        // WebKit's copy of the opener's configuration still holds the
        // opener's user content controller — its scripts and its message
        // handlers. Shared, the new tab claimed the opener's handlers as its
        // own, and closing or sleeping it took them off the opener's page:
        // right-click on a picture on X, after following a link out of it,
        // did nothing at all. Each tab gets a controller of its own.
        configuration.userContentController = WKUserContentController()
        // The opener's copy is what its view was made with, maybe before
        // Settings › Videos wait for a click last moved.
        configuration.mediaTypesRequiringUserActionForPlayback = Web.playback
        // A coding agent's page opening another: a tab of the agent's own,
        // at the end of the row and behind, never one of yours or a window
        // in front of what you are looking at.
        if opener.agent {
            let tab = Tab(bench: true, configuration: configuration)
            tab.agent = true
            tab.opener = from
            if clicked {
                opener.popupGesture.opened(tab.id)
            }
            prepare(tab)
            tabs.append(tab)
            if let url = action.request.url {
                tab.setAddressOptimistically(url)
            }
            AgentControl.shared.adopted(tab, from: opener)
            return tab.web
        }
        // A new window the peek in front asks for on a click — a
        // target="_blank" link, or window.open from the click — opens as
        // another peek over it, rather than a tab the peek would cover
        // (see showPeek). Only the peek in front, and only on a plain click:
        // a modified click or the link menu's Open Link in New Tab asks for
        // a tab and goes on below, and a window the page sizes or opens by
        // itself does too.
        if clicked,
           !behind,
           !beside,
           !popup,
           peekInFront,
           opener === peekTab,
           [.linkActivated, .other].contains(action.navigationType),
           action.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           !opener.popupGesture.held,
           let url = action.request.url,
           Browser.peekable(url) {
            let page = peekWindow(configuration, from: opener, going: url)
            opener.popupGesture.opened(page.id)
            return page.web
        }
        // A new window a pin's page asked for on a click — a target="_blank"
        // link, or window.open from the click, as Gmail's links and many
        // sites' do, often by way of a redirect on their own site — opens in
        // the peek rather than the row (see peekWindow). Only on a click:
        // a window the page opens by itself, even from a site allowed
        // pop-ups, takes the tab path as before. A window sized by the page,
        // "Sign in with…", is left alone, as is a modified click, and so is
        // anything that isn't a web page (about:blank, data:, blob:).
        // With Links from pinned tabs open in a new tab on, never: it goes
        // on to the tab below, as X's links out of a pin now do (pinWay).
        if clicked,
           !behind,
           !beside,
           !popup,
           !peekInFront,
           opener.pin != nil,
           [.linkActivated, .other].contains(action.navigationType),
           action.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           !opener.popupGesture.held, // a ⌘ or ⇧ press, whose flags WebKit drops (#1888)
           let url = action.request.url,
           Browser.pinWay(
               url,
               from: nil,
               newWindow: true,
               pinsPeek: prefs.pinsPeek,
               linksNewTab: prefs.pinLinksOpenTabs
           ) == .peek {
            let page = peekWindow(configuration, from: opener, going: url)
            opener.popupGesture.opened(page.id)
            return page.web
        }
        // A plain click on a target="_blank" link in a small window's page:
        // on in the same small window, as its own links go, not another
        // small window a step down from it — a few clicks made a stack of
        // them (#1041 made these small windows rather than tabs). Back
        // returns to the page it came from. A window the page opens from a
        // script, or sizes, or a modified click, still gets one of its own
        // below: it may need its opener, as a sign-in does.
        if clicked,
           !behind,
           !beside,
           !popup,
           action.navigationType == .linkActivated,
           action.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           !opener.popupGesture.held,
           (action.request.httpMethod ?? "GET").uppercased() == "GET",
           let url = action.request.url,
           ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           LittleWindow.holding(opener.id) != nil {
            DispatchQueue.main.async { opener.go(to: url) }
            return nil
        }
        let tab = Tab(shy: opener.shy, configuration: configuration)
        tab.popup = popup
        tab.opener = from
        if clicked {
            opener.popupGesture.opened(tab.id)
        }
        // A small window's page opening another (X's links out, by way of
        // t.co): a small window of its own, a step down from this one, not a
        // tab in the browser's window, which came forward over it (#1041).
        // A window the page sizes still opens as Settings says below.
        if !behind,
           !beside,
           !(prefs.popupWindows && (windowFeatures.width != nil || windowFeatures.height != nil)),
           let little = LittleWindow.holding(opener.id) {
            prepare(tab)
            if let url = action.request.url {
                tab.setAddressOptimistically(url)
            }
            // With the opener's sign-ins, so kept in the opener's space.
            LittleWindow.show(tab, for: self, space: little.chosenSpace)
            return tab.web
        }
        if prefs.popupWindows, windowFeatures.width != nil || windowFeatures.height != nil {
            let sourceSpace = parked.first { $0.value.tabs.contains { $0 === opener } }?.key ?? spaceID
            let popup = Browser(record: WindowRecord(space: sourceSpace), websitePopup: true)
            popup.prepare(tab)
            popup.tabs = [tab]
            popup.activeID = tab.id
            if let url = action.request.url {
                tab.setAddressOptimistically(url)
            }
            let screen = (webView.window?.screen ?? NSScreen.main)?.visibleFrame
            let frame = screen.map {
                Browsers.popupFrame(
                    width: windowFeatures.width?.doubleValue,
                    height: windowFeatures.height?.doubleValue,
                    on: $0
                )
            }
            Browsers.open(popup, frame: frame)
            return tab.web
        }
        // The link menu's Open Link in New Tab: behind this tab, where a
        // ⌘-click's goes (see open(_:foreground:)).
        let destination = tabDestination
        destination.prepare(tab)
        if behind || beside {
            if prefs.usesTabGroups, !tab.shy, !tab.bench {
                tab.groupID = opener.groupID
            }
            destination.tabs.insert(tab, at: destination.placeForLink(from: opener))
            destination.noteLink(tab, from: opener)
            // Open Link in Split View: beside the page it came from, the two
            // as a pair, with the keys, as a peek kept beside is. Paired while
            // it is still blank, so the pair wakes nothing WebKit is about to
            // load into it. A pair that can't be made, or a link out of a
            // site's own pop-up window, whose tab opens in another window,
            // leaves it behind.
            if beside, destination === self {
                pair(tab, with: opener, onLeft: false)
            }
        } else if clicked, destination === self, frontLinksBeside {
            // Settings › Tabs › Links opened in front go beside their page:
            // where a ⌘-click's goes, after the ones the page already opened,
            // in click order, its group and its pair kept. A window the page
            // opens with no click goes to the end, as before.
            if let run = linkRun {
                runBeforeScript = (tab.id, run)
            }
            if prefs.usesTabGroups, !tab.shy, !tab.bench {
                tab.groupID = opener.groupID
            }
            tabs.insert(tab, at: placeForLink(from: opener))
            noteLink(tab, from: opener)
            activeID = tab.id
            editing = false
        } else {
            // From a grouped tab it joins the group, as a link opened behind
            // does: Settings says a link from a group stays in it, and it
            // landed outside, at the end of the row. Still where a page
            // opened in front goes, only inside the group — arrangeGroupedTabs
            // keeps the row in group order, so the end of the row is the end
            // of the group.
            if prefs.usesTabGroups, !tab.shy, !tab.bench, destination === self, let group = group(of: opener) {
                tab.groupID = group
                if let index = tabGroups.firstIndex(where: { $0.id == group }), tabGroups[index].collapsed {
                    tabGroups[index].collapsed = false
                }
            }
            destination.tabs.insert(tab, at: destination.placeForFront())
            if clicked, let run = destination.linkRun {
                destination.runBeforeScript = (tab.id, run)
            }
            destination.activeID = tab.id
            destination.editing = false
        }
        // Returning the view is what makes it the target. WebKit loads the
        // request into it itself when the action carries one.
        if let url = action.request.url {
            tab.setAddressOptimistically(url)
        }
        return tab.web
    }

    /// A link clicked open in a tab by Search itself (⌘-click, the middle
    /// button): one click, one tab. When the page's own script already
    /// opened a window for that click, it is the tab — put where the click
    /// asked, behind unless ⇧ was held — and no second one opens. Otherwise
    /// the click is spent, and a window.open after it gets nothing.
    /// A middle click on a link, with Peek at a link set to Middle-click:
    /// a peek over the page, as the chosen modified click gives one, from a
    /// tab in the row or the peek in front. ⇧ with it keeps opening a tab
    /// in front. False when it isn't a peek's, for the tab path to take it.
    func middlePeeks(_ url: URL, from tab: Tab, front: Bool) -> Bool {
        guard prefs.peeksLinks,
              prefs.peekClick == .middle,
              !front,
              Self.peekable(url),
              tabs.contains(where: { $0 === tab }) || isFrontPeek(tab),
              tab === peekTab || !peekInFront else {
            return false
        }
        peek(url, from: tab)
        return true
    }

    private func openClicked(_ url: URL, click: Tab.LinkClick, from source: Tab?, view: WKWebView?) {
        let foreground = click == .shiftCommand
        let opener = view.flatMap { popupTab(for: $0) }
        if let made = opener?.popupGesture.claim(),
           let tab = Browsers.all.lazy.flatMap(\.tabs).first(where: { $0.id == made }) {
            let run = runBeforeScript?.tab == made ? runBeforeScript?.run : nil
            runBeforeScript = nil
            if !foreground, activeID == tab.id, let source, tabs.contains(where: { $0.id == source.id }) {
                activeID = source.id
            }
            // The script's tab went where a page opened in front goes; it is
            // the ⌘-click's, so it goes where the ⌘-click's would have.
            if let source,
               tabs.contains(where: { $0.id == source.id }),
               source.id != tab.id,
               split(for: tab) == nil,
               let at = tabs.firstIndex(where: { $0.id == tab.id }) {
                if frontLinksBeside {
                    // It already went beside the page as a click's, and
                    // counted in the run: the run as it was before it.
                    linkRun = run?.opener == source.id ? run : nil
                } else if !foreground, run?.opener == source.id {
                    linkRun = run
                }
                tabs.remove(at: at)
                if prefs.usesTabGroups, !tab.shy, !tab.bench {
                    tab.groupID = source.groupID
                }
                tabs.insert(tab, at: placeForLink(from: source))
                if !foreground || frontLinksBeside {
                    noteLink(tab, from: source)
                }
                if click != .middle {
                    groupCommandLink(tab, from: source)
                }
            }
            sayOpenedBehind(foreground)
            return
        }
        // To a site Settings sends to another space: there, in front.
        if sendToSpace(url, from: source) {
            return
        }
        // From a small window's page, to the space chosen for it.
        if sendToChosenSpace(url, from: source) {
            return
        }
        let tab = open(url, foreground: foreground, from: source, mayWait: true, link: true)
        if click != .middle {
            groupCommandLink(tab, from: source)
        }
        sayOpenedBehind(foreground)
    }

    /// Only the first link needs a group. Wait for both tabs to be here:
    /// a space rule can send the link elsewhere and a peek has no row.
    private func groupCommandLink(_ link: Tab, from source: Tab?) {
        guard prefs.groupsCommandLinks,
              prefs.usesTabGroups,
              let source,
              source.groupID == nil,
              source.pin == nil,
              !source.shy,
              !source.bench,
              link.groupID == nil,
              link.pin == nil,
              !link.shy,
              !link.bench,
              tabs.contains(where: { $0 === source }),
              tabs.contains(where: { $0 === link }) else {
            return
        }
        let name = source.pageAddress?.host().map(Address.withoutWWW) ?? "Group \(tabGroups.count + 1)"
        let group = TabGroup(id: UUID(), name: name, collapsed: false)
        tabGroups.append(group)
        // One move puts the row back in order and takes the whole split.
        link.groupID = group.id
        move(source, toGroup: group.id)
    }

    /// With the column folded away, a link opened behind the page had
    /// nothing on screen to show for it, and the click looked like it had
    /// done nothing (#1773): the window's line says so, as Arc's does. With
    /// the column or the strip out, its new row is the sign; in a small
    /// window the tab goes to another window, which says nothing here.
    /// A click on the line goes to the tab, as Arc's does (#1897).
    private func sayOpenedBehind(_ foreground: Bool) {
        guard !foreground, folded, !isPopup, prefs.saysOpenedBehind else {
            return
        }
        announce(
            "Opened in a new tab",
            tab: openedBehindLast.flatMap { id in tabs.contains { $0.id == id } ? id : nil }
        )
    }

    /// The line's tab, from a click on the line; the line goes with it.
    func goToAnnouncedTab() {
        guard let id = announcedTab, let tab = tabs.first(where: { $0.id == id }) else {
            return
        }
        hush?.cancel()
        withAnimation(Browser.lineMotion) {
            announcement = nil
            announcedFile = nil
            announcedTab = nil
        }
        select(tab)
    }

    /// Anything the window can't show is something to keep instead.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if response.isForMainFrame {
            DevToolsPackages.heard(response.response, for: webView)
            if let tab = anyTab(for: webView) {
                tab.remoteMarkdownResponse = nil
                if prefs.localMarkdown,
                   !tab.agent,
                   let http = response.response as? HTTPURLResponse,
                   RemoteMarkdown.accepts(http) {
                    tab.remoteMarkdownResponse = http
                }
            }
        }
        // An answer with nothing in it, no address and no type: WebKit hands
        // one over when a page that came past the site's service worker is
        // moved to a new process as it arrives. youtube.com does it on
        // macOS 27.0.1 when its worker has gone to sleep. Nothing WebKit can
        // show, so it was kept as a file, and the page landed in Downloads
        // as www.youtube.com.html instead of in the tab. Asked for again, the
        // page comes through; only once, so one that keeps answering like
        // this is stopped rather than loaded for ever.
        if response.isForMainFrame, response.response.url == nil {
            decisionHandler(.cancel)
            let id = ObjectIdentifier(webView)
            if let url = webView.url, emptyAnswerRetried[id] != url {
                emptyAnswerRetried[id] = url
                webView.load(URLRequest(url: url))
            }
            return
        }
        // A redirect (3xx) has nowhere to be shown and carries no content of
        // its own, but must be followed rather than downloaded — even if its
        // headers say `application/binary` or `application/octet-stream`, as
        // youtube.com and some servers do on their redirects.
        if let http = response.response as? HTTPURLResponse, (300...399).contains(http.statusCode) {
            decisionHandler(.allow)
            return
        }
        // A server that says "attachment" means a file to keep, even one
        // WebKit could show. Gmail's download button loads the attachment
        // into a hidden frame and counts on exactly that: a PDF shown there
        // instead was the button doing nothing at all.
        if let http = response.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") {
            decisionHandler(.download)
            return
        }
        // Navigation inside a page: wait for WebKit to grant the file load.
        // A URL merely requested by a frame isn't permission to read a file.
        if response.isForMainFrame,
           let url = response.response.url,
           url.isFileURL,
           let tab = tab(for: webView),
           tab.canOpenMarkdown(url) {
            decisionHandler(.cancel)
            tab.go(to: url)
            return
        }
        // A text file already on this Mac that WebKit has no type for — a
        // hosts file, a .yaml, a Dockerfile — is shown as text, as in Safari
        // and Chrome, rather than copied into Downloads (#525). And one it
        // does show as text is read as UTF-8: WebKit took a file's text for
        // Windows-1252, and every accent in it came out as two letters.
        // Read off the main thread, a file on a slow share included; the
        // decision waits for it, and the window doesn't.
        let plain = response.response.mimeType?.lowercased() == "text/plain"
        if !response.canShowMIMEType || plain,
           response.isForMainFrame,
           let url = response.response.url,
           url.isFileURL {
            let showable = response.canShowMIMEType
            Task.detached(priority: .userInitiated) {
                let text = LocalText.contents(of: url)
                await MainActor.run {
                    guard let text else {
                        decisionHandler(showable ? .allow : .download)
                        return
                    }
                    decisionHandler(.cancel)
                    webView.load(text, mimeType: "text/plain", characterEncodingName: "utf-8", baseURL: url)
                }
            }
            return
        }
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(
        _ webView: WKWebView,
        navigationAction: WKNavigationAction,
        didBecome download: WKDownload
    ) {
        if tab(for: webView)?.agent == true {
            return refuseAgentDownload(download)
        }
        keep(download, from: webView)
        dropEmpty(webView)
    }

    func webView(
        _ webView: WKWebView,
        navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        if tab(for: webView)?.agent == true {
            return refuseAgentDownload(download)
        }
        keep(download, from: webView)
        dropEmpty(webView)
    }

    /// A coding agent downloads nothing: what its page sends is dropped
    /// before a byte of it is kept anywhere.
    private func refuseAgentDownload(_ download: WKDownload) {
        AgentControl.log.notice("a download in an agent's tab was refused")
        download.cancel { _ in }
    }

    /// Download Linked File in the right-click menu. WebKit starts the
    /// download and hands it to a delegate that answers this name, outside
    /// the public framework; unanswered, the file was fetched and went nowhere.
    @objc(_webView:contextMenuDidCreateDownload:)
    func webView(_ webView: WKWebView, contextMenuDidCreateDownload download: WKDownload) {
        keep(download, from: webView)
    }

    /// A tab that has shown nothing, and whose first page turned out to be a
    /// file: a download link that opens in a new tab, as a course site's
    /// attachments do. The file goes on arriving without it. Kept, the tab
    /// held the file's address, came back with the session, and downloaded
    /// the file again each time it was opened. It forgets the address; and
    /// when a page's link opened it, it closes, as in Safari and Chrome, and
    /// you are back on that page. A tab you opened yourself stays, as a new
    /// tab, and so does a window's only tab: closing it would close the
    /// window.
    private func dropEmpty(_ webView: WKWebView) {
        // Judged by WebKit's own list too: a tab with any page behind it,
        // however its address was kept, is never one opened for a file.
        guard let tab = tab(for: webView),
              tab.committed == nil,
              tab.pin == nil,
              webView.backForwardList.currentItem == nil else {
            return
        }
        // Without its address, it is not offered back by ⇧⌘T either.
        tab.forget()
        guard let opener = tab.opener, tabs.count > 1 else {
            return
        }
        if tab.id == activeID, let home = tabs.first(where: { $0.id == opener }) {
            select(home)
        }
        close(tab)
    }

    /// Every download this window has going, heard from until it ends — and
    /// counted, so a tab still sending one to disk is never put to sleep.
    func keep(
        _ download: WKDownload,
        from suppliedWebView: WKWebView? = nil,
        continuing entry: FetchEntry? = nil,
        operationID: UUID? = nil,
        helper: WKWebView? = nil
    ) {
        let webView = suppliedWebView ?? download.webView
        // Find privacy before publishing the entry. A private transfer is
        // still tracked internally so its delegate and Finder progress clean
        // up correctly, but it never enters the shared Downloads panel.
        let isPrivate = entry == nil && webView.map {
            !$0.configuration.websiteDataStore.isPersistent || anyTab(for: $0)?.shy == true
        } == true
        download.delegate = self
        if !downloading.contains(where: { $0 === download }) {
            downloading.append(download)
        }
        if isPrivate {
            unlisted.insert(ObjectIdentifier(download))
        } else {
            unlisted.remove(ObjectIdentifier(download))
        }
        guard fetches.start(
            download,
            owner: self,
            webView: webView,
            listed: !isPrivate,
            entry: entry,
            operationID: operationID,
            helper: helper
        ) else {
            relinquish(download)
            download.cancel { _ in }
            return
        }
        if entry == nil {
            launchFlight(for: download)
        }
        // A true resume may continue the preserved target without asking its
        // delegate for a destination again. Publish Finder progress as soon
        // as the resumed WKDownload is attached; `going` coalesces a later
        // destination callback for the same URL.
        if entry != nil, let destination = entry?.destination {
            fetches.going(download, to: destination, cancel: finderCancellation(for: download))
        }
    }

    /// Pause an active download. WebKit's cancellation callback is the
    /// authoritative source of resume data and also owns cleanup if no
    /// delegate failure callback arrives.
    func pauseDownload(_ entry: FetchEntry) {
        guard entry.canPause, let operation = fetches.beginStop(entry, action: .pause) else {
            return
        }
        stopDownload(operation)
    }

    func resumeDownload(_ entry: FetchEntry) {
        guard let operation = fetches.beginResume(entry), let data = operation.resumeData else {
            return
        }
        operation.webView.resumeDownload(fromResumeData: data) { download in
            self.continueDownload(download, operation)
        }
    }

    /// From the start, to the folder it went to, under the name it was asked
    /// for: numbered afresh, " 2" and on, past whatever is there now, the
    /// last attempt's half-written file let go first.
    func retryDownload(_ entry: FetchEntry) {
        let folder = entry.destination?.deletingLastPathComponent() ?? downloadsFolder
        guard let operation = fetches.beginRetry(entry, destination: { Self.free(entry.retryName, in: folder) }),
              let request = operation.request else {
            return
        }
        operation.webView.startDownload(using: request) { download in
            self.continueDownload(download, operation)
        }
    }

    private func continueDownload(_ download: WKDownload, _ operation: Fetches.StartOperation) {
        guard fetches.accepts(operation) else {
            download.cancel { _ in }
            return
        }
        keep(
            download,
            from: operation.webView,
            continuing: operation.entry,
            operationID: operation.operationID,
            helper: operation.helper ? operation.webView : nil
        )
    }

    /// Active rows stop; paused and failed rows are removed and release their
    /// in-memory resume data and the store they were asked with.
    func cancelDownload(_ entry: FetchEntry) {
        switch entry.state {
        case .downloading:
            guard let operation = fetches.beginStop(entry, action: .cancel) else {
                return
            }
            stopDownload(operation)
        case .pausing:
            _ = fetches.upgradeStopToCancel(entry)
        case .resuming:
            fetches.removeStarting(entry)
        case .paused, .failed:
            fetches.removeStopped(entry)
        }
    }

    /// A space deleted: its downloads go with it, whatever they were doing,
    /// as Cancel or Remove would take them, and with them the store they
    /// kept and any view made to ask with it. Its cookies can then be
    /// erased, and nothing is asked with them again.
    func forgetDownloads(of store: WKWebsiteDataStore) {
        for entry in fetches.entries where entry.store === store {
            cancelDownload(entry)
        }
    }

    private func stopDownload(_ operation: Fetches.StopOperation) {
        let fetches = self.fetches
        operation.download.cancel { resumeData in
            DispatchQueue.main.async {
                guard let ended = fetches.stopped(operation, resumeData: resumeData) else {
                    return
                }
                ended.owner.relinquish(operation.download)
            }
        }
    }

    /// Called for both delegate completion and WKDownload.cancel completion;
    /// idempotence handles WebKit choosing either callback order.
    func relinquish(_ download: WKDownload) {
        downloading.removeAll { $0 === download }
        unlisted.remove(ObjectIdentifier(download))
    }

    private func finderCancelled(_ download: WKDownload) {
        guard let operation = fetches.beginFinderStop(download) else {
            return
        }
        stopDownload(operation)
    }

    private func finderCancellation(for download: WKDownload) -> @Sendable () -> Void {
        { [weak self, weak download] in
            DispatchQueue.main.async {
                guard let self, let download else {
                    return
                }
                self.finderCancelled(download)
            }
        }
    }

    /// Without this WebKit refuses every request out of hand, and a page that
    /// asks for the camera simply never gets an answer.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        askedForCapture(webView, origin: origin, frame: frame, type: type, decisionHandler: decisionHandler)
    }

    /// The camera or microphone, for a tab's page or an extension's popup.
    ///
    /// Remembered for the origin that asked — http://site and https://site,
    /// or another port, are other sites — and never for a private tab, which
    /// leaves nothing behind. An extension's page asking — its popup, or a
    /// frame of its own inside a website (a recorder's camera bubble) — is
    /// named as the extension and remembered for it, never for the site it
    /// sits in: allowing the bubble must not give the site the camera.
    func askedForCapture(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        // A coding agent's tab never sees or hears you, whatever a site was
        // allowed before: a grant you gave the site was given to you.
        if tab(for: webView)?.agent == true {
            return decisionHandler(.deny)
        }
        // Asked while the tab has the camera or the microphone paused: it
        // waits until they are resumed there, then is asked as now.
        if let tab = tab(for: webView), tab.holdWhilePaused(again: { [weak self, weak webView] in
            guard let self, let webView else {
                return decisionHandler(.deny)
            }
            self.askedForCapture(webView, origin: origin, frame: frame, type: type, decisionHandler: decisionHandler)
        }, drop: { decisionHandler(.deny) }) {
            return
        }
        // An extension capturing, however it went about it: the pill says so.
        if #available(macOS 15.4, *) {
            ExtensionCapture.shared.watchCapture(webView, frame: frame)
        }
        let asker = frame.securityOrigin
        let host: String
        let site: String
        if Browser.extensionScheme(asker.protocol) {
            host = Browser.extensionName(asker.host)
            site = "\(asker.protocol.lowercased())://\(asker.host.lowercased())"
        } else {
            host = origin.host.isEmpty ? (tab(for: webView)?.address?.host() ?? "This page") : origin.host
            site = origin.host
                .isEmpty ? host : "\(origin.protocol)://\(origin.host)" + (origin.port == 0 ? "" : ":\(origin.port)")
        }
        let key = "\(site)|\(type.rawValue)"
        let shy = !webView.configuration.websiteDataStore.isPersistent || (popupTab(for: webView)?.shy ?? false)

        if !shy, type == .cameraAndMicrophone {
            if CaptureChoices.combinedBlocked(origin: site) {
                return decisionHandler(.deny)
            }
            if CaptureChoices.combinedAllowed(origin: site) {
                return decisionHandler(.grant)
            }
        } else if !shy,
                  let kind = type == .camera ? CaptureChoices.Kind.camera : type == .microphone ? .microphone : nil,
                  let remembered = CaptureChoices.mediaDecision(kind, origin: site) {
            return decisionHandler(remembered ? .grant : .deny)
        }
        // Asked over its own page only, as a page's other questions are (see
        // ask): a tab behind, or the other page of a pair, waits until you go
        // to it, and is asked then — never over the page you are on.
        var wants = Browser.name(for: type)
        if !shy, type == .cameraAndMicrophone {
            if CaptureChoices.mediaDecision(.camera, origin: site) == true {
                wants = "microphone"
            } else if CaptureChoices.mediaDecision(.microphone, origin: site) == true {
                wants = "camera"
            }
        }
        let revision = CaptureChoices.revision(for: "capture." + key)
        // Once answered, pages of the site asking navigator.permissions hear
        // of it (a 'change' event), as in Chrome: Meet's camera and
        // microphone buttons go by that.
        let decisionHandler: (WKPermissionDecision) -> Void = { decision in
            decisionHandler(decision)
            if !shy, !Browser.extensionScheme(asker.protocol) {
                Browser.capturePermissionChanged(type, origin: origin)
            }
        }
        ask(from: webView, show: { [weak self] in
            guard let self else {
                return decisionHandler(.deny)
            }
            guard shy || revision == CaptureChoices.revision(for: "capture." + key)
            else {
                return decisionHandler(.deny)
            }
            // One question at a time. A second page asking while the first is
            // still waiting is refused rather than queued behind it.
            guard !permissionBusy else {
                return decisionHandler(.deny)
            }
            decide = decisionHandler
            // A peek's own page, which isn't in the row: its question goes
            // when it does, or when it is hidden (see followPeek).
            decideTab = tab(for: webView) ?? peekPage(of: webView)
            askedAbout = shy ? "" : key
            askedRevision = shy ? nil : revision
            asking = CaptureAsk(host: host, wants: wants)
        }, drop: { decisionHandler(.deny) })
    }

    /// navigator.permissions.query({name: 'camera' | 'microphone'}): denied
    /// when Search would refuse the site, prompt otherwise — a site Search
    /// lets straight in included, except on Meet's page (below). WebKit itself says "granted" once the page
    /// has been given that device, and never tells a page "denied" it hasn't
    /// been refused in.
    ///
    /// Not "granted" from the remembered choice alone: WebKit names the
    /// cameras and microphones (enumerateDevices' deviceId and label) only
    /// after a grant in the page, and a page told "granted" — Google Meet,
    /// told it is Chrome — took the blank list for no camera and no
    /// microphone at all, every time the call's page was opened afresh. On
    /// "prompt" it asks, Search lets it straight in, and the names follow
    /// (idea 1440). Any other permission: prompt, as before.
    @objc(_webView:queryPermission:forOrigin:completionHandler:)
    func webView(
        _ webView: WKWebView,
        queryPermission name: String,
        forOrigin origin: WKSecurityOrigin,
        completionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        // An extension's own page in a tab: what was answered for the
        // extension (#2122) — "prompt" in a coding agent's tab or a private
        // popup, where askedForCapture neither grants nor remembers.
        if Browser.extensionScheme(origin.protocol) {
            guard tab(for: webView)?.agent != true,
                  !(popupTab(for: webView)?.shy ?? false) else {
                return completionHandler(.prompt)
            }
            return completionHandler(Browser.extensionPermission(name, origin: origin, in: webView))
        }
        let kind: CaptureChoices.Kind? = name == "camera" ? .camera : name == "microphone" ? .microphone : nil
        guard let kind,
              !origin.host.isEmpty,
              !Browser.extensionScheme(origin.protocol),
              tab(for: webView)?.agent != true,
              webView.configuration.websiteDataStore.isPersistent,
              !(popupTab(for: webView)?.shy ?? false)
        else {
            return completionHandler(.prompt)
        }
        let site = "\(origin.protocol)://\(origin.host)" + (origin.port == 0 ? "" : ":\(origin.port)")
        switch CaptureChoices.mediaDecision(kind, origin: site) {
        case false?:
            completionHandler(.deny)
        // Granted on Meet's page, told it is Chrome: on "prompt" it waited
        // for a click on each of its buttons before it looked for the
        // camera and microphone, at every call (#1905, idea 1595). Its page
        // has the devices named before Meet lists them (MeetPiP.page).
        // Anywhere else, "prompt": WebKit names no device before the page
        // has one, and a blank list read as none (idea 1440).
        // Meet's own origin only, in Meet's tab: a frame of another site
        // inside Meet's page hears "prompt" as it would anywhere else.
        case true?:
            completionHandler(MeetPiP.grants(page: webView.url, asker: site) ? .grant : .prompt)
        case nil:
            completionHandler(.prompt)
        }
    }

    /// navigator.permissions.query for the camera or microphone from an
    /// extension's own page (its popup, side panel, a tab of its own or a
    /// recording offscreen document): what was answered for the extension,
    /// which askedForCapture keeps under its scheme://id and lets its next
    /// getUserMedia straight in by. It heard "prompt" for ever, so an
    /// extension that waits for "granted" (Shani's popup) asked again at
    /// every open (#2122). The device-name worry of idea 1440 is a site's:
    /// told "granted", an extension's page is let straight in as soon as it
    /// asks, and the names come with that. A private window's, or any other
    /// permission: "prompt", as before.
    static func extensionPermission(
        _ name: String,
        origin: WKSecurityOrigin,
        in webView: WKWebView
    ) -> WKPermissionDecision {
        extensionPermission(
            name,
            scheme: origin.protocol,
            host: origin.host,
            persistent: webView.configuration.websiteDataStore.isPersistent
        )
    }

    static func extensionPermission(
        _ name: String,
        scheme: String,
        host: String,
        persistent: Bool,
        settings: UserDefaults = Store.settings
    ) -> WKPermissionDecision {
        let kind: CaptureChoices.Kind? = name == "camera" ? .camera : name == "microphone" ? .microphone : nil
        guard let kind, persistent, extensionScheme(scheme), !host.isEmpty else {
            return .prompt
        }
        switch CaptureChoices.mediaDecision(
            kind,
            origin: "\(scheme.lowercased())://\(host.lowercased())",
            in: settings
        ) {
        case true?:
            return .grant
        case false?:
            return .deny
        case nil:
            return .prompt
        }
    }

    /// Tells the pages of `origin` that what navigator.permissions says of
    /// the camera or microphone may have changed: WebKit asks again
    /// (queryPermission above) and fires 'change' where it did.
    static func capturePermissionChanged(_ type: WKMediaCaptureType, origin: WKSecurityOrigin) {
        let selector = NSSelectorFromString("_permissionChanged:forOrigin:")
        let web: AnyObject = WKWebView.self
        guard web.responds(to: selector) else {
            return
        }
        let names: [String] = type == .camera ? ["camera"] : type == .microphone ? ["microphone"] : [
            "camera",
            "microphone",
        ]
        for name in names {
            _ = web.perform(selector, with: name as NSString, with: origin)
        }
    }

    /// WebKit's private delegate lets Search ask before opening the system picker.
    /// Extension pages use separate delegates.
    ///
    /// A peek asks too, over itself, as it does for the camera: a Meet link
    /// from a pinned Calendar or Gmail opens in one, and its call was
    /// refused without a word, so Meet sent you looking for a setting.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func askedToShareScreen(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        systemAudio: Bool,
        decisionHandler: @escaping (Int) -> Void
    ) {
        if tab(for: webView)?.agent == true {
            return decisionHandler(0)
        }
        let peek = peekPage(of: webView)
        guard decideDisplay == nil,
              decide == nil,
              let tab = (tabs + parkedTabs).first(where: { $0.built === webView }) ?? peek
        else {
            return decisionHandler(0)
        }
        let request = UUID()
        displayRequest = request
        displayTab = tab
        decideDisplay = decisionHandler
        let asker = frame.securityOrigin
        let host = origin.host.isEmpty ? (tab.address?.host() ?? "This page") : origin.host
        let named = Browser.extensionScheme(asker.protocol) ? Browser.extensionName(asker.host) : host
        // Recheck ownership when a background tab's question is shown.
        displayHeld = ask(from: webView, show: { [weak self, weak webView] in
            guard let self, displayRequest == request else {
                return
            }
            let onScreen = activeID == tab.id || (peekTab === tab && peekInFront)
            guard let webView, onScreen, tab.built === webView, decide == nil else {
                return cancelDisplay()
            }
            asking = CaptureAsk(host: named, wants: "screen", screen: true, sound: systemAudio)
        }, drop: { [weak self] in
            guard let self, displayRequest == request else {
                return
            }
            cancelDisplay()
        })
    }

    /// An extension's own scheme, today's or the one it had before.
    static func extensionScheme(_ scheme: String) -> Bool {
        ["chrome-extension", "webkit-extension"].contains(scheme.lowercased())
    }

    /// An extension by the name it shows, for a question it asks.
    static func extensionName(_ id: String) -> String {
        if #available(macOS 15.4, *),
           let found = Extensions.front.installed.first(where: { $0.id.lowercased() == id.lowercased() }) {
            return found.name
        }
        return "An extension"
    }

    /// A page asking where you are. WebKit asks this through a delegate
    /// method that isn't public on the Mac; unanswered, every page is refused.
    ///
    /// Only the page on screen, and only for itself: the tab in front, and
    /// the page's own origin or a frame of that same origin. WebKit already
    /// keeps frames from elsewhere out unless the page lets them in
    /// (allow="geolocation"); here they don't get to borrow the page's
    /// answer at all. Remembered per origin, as the camera is, and never for
    /// a private tab.
    @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
    func askedForLocation(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if tab(for: webView)?.agent == true {
            return decisionHandler(.deny)
        }
        let give: (WKPermissionDecision) -> Void = { decision in
            guard Store.testing else {
                return decisionHandler(decision)
            }
            Browser.locationAnswered = decision == .grant ? "granted" : "denied"
            decisionHandler(.deny)
        }
        // WebKit names the page's origin for a frame it let in, whoever the
        // frame is: the frame's own is what counts.
        let site = Browser.origin(origin.protocol, origin.host, origin.port)
        let asker = frame.securityOrigin
        guard let tab = tab(for: webView),
              tab.id == activeID,
              !origin.host.isEmpty,
              let page = webView.url,
              let scheme = page.scheme,
              let host = page.host(),
              site == Browser.origin(scheme, host, page.port ?? 0),
              Browser.origin(asker.protocol, asker.host, asker.port) == site
        else {
            return give(.deny)
        }
        let key = "\(site)|location"
        if !tab.shy, let remembered = Store.settings.object(forKey: "capture." + key) as? Bool {
            return give(remembered ? .grant : .deny)
        }
        // One question at a time, as for the camera.
        guard !permissionBusy else {
            return give(.deny)
        }
        decide = give
        decideTab = tab
        askedAbout = tab.shy ? "" : key
        askedRevision = tab.shy ? nil : CaptureChoices.revision(for: "capture." + key)
        let named = Browser.extensionScheme(origin.protocol) ? Browser.extensionName(origin.host) : origin.host
        asking = CaptureAsk(host: named, wants: "location", once: true, keeps: !tab.shy)
    }

    /// A page asking to send notifications. Asked over its own page, as the
    /// camera is, and only for the page's own origin; kept per origin under
    /// the same "capture." keys, so Forget choices takes it back. A private
    /// tab, or Settings › Privacy's switch off, is refused without a card.
    @objc(_webView:requestNotificationPermissionForSecurityOrigin:decisionHandler:)
    func askedForNotifications(
        _ webView: WKWebView,
        origin: WKSecurityOrigin,
        decisionHandler: @escaping (Bool) -> Void
    ) {
        if tab(for: webView)?.agent == true {
            return decisionHandler(false)
        }
        let site = Browser.origin(origin.protocol, origin.host, origin.port)
        guard prefs.siteNotifications,
              let tab = tab(for: webView),
              !tab.shy,
              webView.configuration.websiteDataStore.isPersistent,
              !origin.host.isEmpty,
              let page = webView.url,
              let scheme = page.scheme,
              let host = page.host(),
              Browser.origin(scheme, host, page.port ?? 0) == site
        else {
            return decisionHandler(false)
        }
        if let remembered = SiteNotifications.choices[site] {
            return decisionHandler(remembered)
        }
        let revision = CaptureChoices.revision(for: "capture.\(site)|notifications")
        ask(from: webView, show: { [weak self] in
            guard let self else {
                return decisionHandler(false)
            }
            guard revision == CaptureChoices.revision(for: "capture.\(site)|notifications")
            else {
                return decisionHandler(false)
            }
            guard !permissionBusy else {
                return decisionHandler(false)
            }
            decide = { decision in
                if decision == .grant {
                    SiteNotifications.shared.authorize()
                }
                decisionHandler(decision == .grant)
            }
            decideTab = tab
            askedAbout = "\(site)|notifications"
            askedRevision = revision
            asking = CaptureAsk(host: origin.host, wants: "notifications")
        }, drop: { decisionHandler(false) })
    }

    /// A site framed in another asking for its own cookies and website
    /// data there (document.requestStorageAccess, after a click in the
    /// frame): Teams' Shared tab is SharePoint's page in a frame, and
    /// without its sign-in it says the browser won't let it show. Prevent
    /// cross-site tracking keeps a framed site's cookies from it; WebKit
    /// lets it have them on asking only once it has been visited as a site
    /// of its own, and then asks the app, through a delegate method that
    /// isn't public. Unanswered, the page's request never settled at all
    /// (idea 745). Asked over its own page as the camera is, as Safari asks;
    /// WebKit keeps a yes for that pair of sites itself, so nothing is kept
    /// here, and Prevent cross-site tracking stays as it is for every other
    /// site and frame. A coding agent's tab is refused.
    @objc(_webView:requestStorageAccessPanelForDomain:underCurrentDomain:completionHandler:)
    func askedForStorageAccess(
        _ webView: WKWebView,
        domain: String,
        under current: String,
        completionHandler: @escaping (Bool) -> Void
    ) {
        // Only a page of this window's own: a tab, in this space or another,
        // or its peek. A small window's page (Little.swift) has this window
        // as its delegate but no card of its own, and its question would come
        // up over this window and outlive it: refused.
        func owner() -> Tab? {
            anyTab(for: webView) ?? peekPage(of: webView)
        }
        guard let asker = owner(), !asker.agent else {
            return completionHandler(false)
        }
        guard !domain.isEmpty, !current.isEmpty, domain != current else {
            return completionHandler(false)
        }
        ask(from: webView, show: { [weak self, weak webView] in
            guard let self,
                  !permissionBusy,
                  let webView,
                  let tab = owner(),
                  !tab.agent,
                  // Still the site that asked: a question held for a tab
                  // behind is asked when you go to it, and the tab may have
                  // gone elsewhere meanwhile.
                  let host = webView.url?.host()?.lowercased(),
                  host == current.lowercased() || host.hasSuffix("." + current.lowercased())
            else {
                return completionHandler(false)
            }
            decide = { completionHandler($0 == .grant) }
            decideTab = tab
            askedAbout = ""
            askedRevision = nil
            asking = CaptureAsk(host: domain, wants: "cookies", under: current)
        }, drop: { completionHandler(false) })
    }

    /// "scheme://host[:port]", the way an origin is kept for its answers.
    static func origin(_ scheme: String, _ host: String, _ port: Int) -> String {
        let scheme = scheme.lowercased(), host = host.lowercased()
        let standard = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        return "\(scheme)://\(host)" + (port == 0 || standard ? "" : ":\(port)")
    }

    private static func name(for type: WKMediaCaptureType) -> String {
        switch type {
        case .camera:
            return "camera"
        case .microphone:
            return "microphone"
        case .cameraAndMicrophone:
            return "camera and microphone"
        @unknown default:
            return "camera and microphone"
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let page = tab(for: webView)
        page?.extensionReturn.finished(navigation)
        _ = page?.finishTypedAddress(navigation)
        fail(webView, error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if let view = webView as? PageView, view.pendingPage === navigation {
            view.pendingPage = nil
        }
        let page = tab(for: webView)
        page?.extensionReturn.finished(navigation)
        _ = page?.finishTypedAddress(navigation)
        fail(webView, error, provisional: true)
    }

    /// A page asking to close itself.
    ///
    /// Signing in with Google — or with anything using OAuth — happens in a
    /// window the page opens, and that window calls close() when it is done.
    /// With nobody listening for it, what is left behind is a tab holding the
    /// blank page the flow ended on: nothing to look at, and nothing for
    /// reload to fetch, because there is no longer an address to fetch.
    func webViewDidClose(_ webView: WKWebView) {
        // A peek's page, in no row: closing it puts that peek away. In
        // front, the one under comes forward; under it, or in a stack
        // waiting on its tab, it goes and the stack closes over it.
        if let page = peekPage(of: webView) {
            removePeekPage(page)
            return
        }
        guard let tab = tab(for: webView) else {
            // A small window's page, in no row: its window goes, as a pop-up
            // window's does, and closing it closes the page, so its opener
            // sees it closed (#1145). Left alone, the window stayed on the
            // blank page a sign-in ended on.
            if let page = littleTab(for: webView), let little = LittleWindow.holding(page.id) {
                little.close()
            }
            return
        }
        // A popup window is the one page it opened: when that
        // page closes itself (a sign-in, once done), the
        // window goes too, as in Chrome, instead of staying on a blank tab.
        if isPopup, tabs.count == 1 {
            window?.close()
            return
        }
        // A tab you opened yourself is not the page's to close. WebKit lets
        // a page close any tab whose history is one page long, and a sign-in
        // that comes back by redirects leaves exactly that: everyday.app's
        // Sign in with Apple lands on a page that calls close() whether or
        // not a script opened it, and the tab went before the page had kept
        // the sign-in or gone on to the app (#1251). Only a tab a page
        // opened (it has an opener) closes itself.
        guard tab.opener != nil else {
            return
        }
        // Back to whoever opened it, so you land where you started the sign-in
        // rather than wherever the row happens to put you.
        if let opener = tab.opener, let home = tabs.first(where: { $0.id == opener }) {
            select(home)
        }
        tab.pin = nil
        close(tab)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let view = webView as? PageView, view.pendingPage === navigation {
            view.pendingPage = nil
        }
        SessionCookies.activity(in: webView.configuration.websiteDataStore)
        // Another page now: what the one before was asked goes with it.
        // (Not at the start of a load: WebKit opens the connection before
        // that, and its certificate question would be taken down under you.)
        if let tab = certificateTab(for: webView) {
            dropCertificateAsks(for: tab.id)
        }
        // A page arrived: the typed guess is spent (HTTPSGuess).
        anyTab(for: webView)?.httpsGuess = nil
        if websitePopup {
            cancelCapture()
        }
        popupTab(for: webView)?.popupGesture.clear()
        guard let tab = tab(for: webView) else {
            // A page that arrived in a tab of another space, a link's still
            // loading as you went there: the tab's page is this one all the
            // same. Left without its address, its first download later took
            // it for a tab opened just for the file, and closed it.
            parkedTabs.first { $0.built === webView }?.didCommit()
            // A small window's page came: what failed before it is over.
            littleTab(for: webView)?.failure = nil
            // A peek or a small window opens at the size the site has, or
            // the one in Settings, as a tab does: neither is in the row,
            // and both opened at 100% (#691).
            if let page = peekPage(of: webView) ?? littleTab(for: webView) {
                // Passkeys check the committed page, including here where
                // the tab has no row yet (#1263).
                page.didCommit()
                page.applyRememberedZoom()
            }
            return
        }
        tab.didCommit()
        // A page arriving while the sign-in bar is up: the sign-in page itself,
        // or the first page after it. One look, a moment later (CaptivePortal).
        CaptivePortal.shared.learn(from: webView.url, in: tab.id)
        if CaptivePortal.shared.portalURL != nil {
            CaptivePortal.shared.checkSoon()
        }
        // Dark pages: a view that has drawn before, now on a site not
        // measured yet (a link followed from a results page), is held unseen
        // again until its first frame has been looked at, as a new view is.
        // Left showing, a light page stayed white until it had finished
        // loading, half a second and more. No darkening came into this
        // document, so it isn't darkened.
        if Dusk.shared.unsure(Dusk.host(of: webView.url)), let page = webView as? PageView, !page.unpainted {
            if tab.dusked {
                tab.dusked = false
                Dusk.shared.heard()
            }
            page.holdForFirstFrame()
        }
        // A new document has a picker of its own, asleep: pointing ends with
        // the page it was in. Left on, the hint stayed up over a page that
        // took no picks, and the next ⇧⌘H put away what seemed not there.
        if picking === tab {
            stopHiding()
        }
        // A page that went somewhere else starts a new run of links.
        if linkRun?.opener == tab.id {
            linkRun = nil
        }
        tab.extensionReturn.finished(navigation)
        if tab.id == activeID {
            invalidateFindPage(retryOnActiveTab: false)
            linkStatus.dismiss()
        }
        tab.failure = nil
        tab.typing = false
        // Whatever you last set this site to, before it draws a single frame
        // at the wrong size.
        tab.applyRememberedZoom()
        // A tab waking from sleep: the new document is in, and a moment
        // after it is on screen the picture of the old one can go. Its first
        // frame takes it off sooner (see Tab.build); this is for the page
        // that has none, or whose first frame comes later than this.
        tab.uncover(after: 0.45)
    }

    /// Where the window is, for a page asking `window.outerWidth`,
    /// `outerHeight`, `screenX` and `screenY`. Unanswered, WebKit tells it a
    /// window of no size at the bottom of the screen, and Google Docs, on a
    /// Safari before 26.4, takes `outerWidth / innerWidth` for the browser's
    /// zoom: from 0 it took the smallest it knows, a quarter, and drew the
    /// document at a quarter of the screen's sharpness (#666). Safari answers
    /// with its window. This answers with the window as tall as it is, but
    /// only as wide as the page: the column beside a page is no chrome of
    /// Safari's, and with it counted `outerWidth - innerWidth` passed 160,
    /// which Discord reads as DevTools docked open and signs you out (#916).
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    func webView(_ webView: WKWebView, getWindowFrameWithCompletionHandler done: @escaping (CGRect) -> Void) {
        done(windowFrame(for: webView))
    }

    /// The window a page reads as its own: the one it is in, or, a tab's page
    /// kept out of it behind the tab in front, this browser's. A page that
    /// loads there still has the width it was shown at, and Docs would take
    /// that over nothing, and keep the quarter for as long as the page lives.
    func windowFrame(for webView: WKWebView) -> CGRect {
        let shown: WKWebView? = webView.window != nil ? webView
            : (active?.web.window != nil ? active?.web : nil)
        guard let shown, let frame = shown.window?.frame else {
            return window?.frame ?? .zero
        }
        // The page's own width, at its own place across; the window's height
        // and place down, as the bars over a page are the browser's chrome.
        let page = shown.convert(shown.bounds, to: nil)
        guard page.width > 0 else {
            return frame
        }
        return CGRect(x: frame.minX + page.minX, y: frame.minY, width: page.width, height: frame.height)
    }

    /// The page has drawn something: a view kept out of sight until now, so
    /// as not to show the white it starts as, comes in. WebKit calls this only
    /// on a view asked to — see `PageView.holdForFirstFrame()`.
    @objc(_webView:renderingProgressDidChange:)
    func webView(_ webView: WKWebView, renderingProgressDidChange events: UInt) {
        guard events & PageView.firstFrame != 0 else {
            return
        }
        // Dark pages: a page's first frame is what it looks like, and it is
        // shown once it has been looked at (PageView.showFirstFrame(after:)).
        // The peek's and a small window's too, which are no tab of the row's.
        let tab = popupTab(for: webView)
        let look: (@escaping () -> Void) -> Void = { [weak self] done in
            guard let self, let tab else {
                return done()
            }
            self.duskLook(tab, then: done)
        }
        if let page = webView as? PageView {
            page.showFirstFrame(after: look)
        } else {
            look {}
        }
    }

    /// The document is in, DOMContentLoaded (PageView.documentIn). WebKit
    /// tells a navigation delegate that has this method.
    @objc(_webView:navigationDidFinishDocumentLoad:)
    func webView(_ webView: WKWebView, navigationDidFinishDocumentLoad navigation: WKNavigation?) {
        (webView as? PageView)?.documentIn = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A page with nothing to lay out never has a first frame. Done is
        // done, and it is shown.
        (webView as? PageView)?.showFirstFrame()
        SessionCookies.pageFinished(in: webView.configuration.websiteDataStore)
        // A peek's or a small window's page, looked at again once it is in,
        // as a tab's is below; the rest is for the row's tabs only.
        if anyTab(for: webView) == nil, let shown = popupTab(for: webView) {
            duskLook(shown)
        }
        guard let tab = anyTab(for: webView), let url = tab.address else {
            return
        }
        if let response = tab.remoteMarkdownResponse {
            tab.remoteMarkdownResponse = nil
            Task {
                await RemoteMarkdown.display(in: webView, response: response)
            }
        }
        tab.readPullRequestStatus(enabled: prefs.showsPullRequestStatus)
        if ownBoxWatch?.tab == tab.id {
            watchOwnBox(tab)
        }
        let typed = tab.finishTypedAddress(navigation)
        tab.uncover()
        // And again once it has all come in, for a page that drew its look
        // late, or never had a first frame to say so.
        duskLook(tab)
        // The find bar still open over a page that has just come in: look
        // for the same words on it.
        if tab.id == activeID,
           finding,
           findSpec == nil,
           !needle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            look(forward: true)
        }
        tellStore(tab)
        // A page that arrived after a password went out: did the sign-in take?
        tab.settleSignIn()
        // A page in a language you always translate, or one that slept
        // translated (Translate.swift). Nothing at all while it's off.
        tab.translateIfWanted()
        // The icon is asked for whether or not the tab is showing one: it may
        // be turned on a moment later, and a tab that then has to wait for a
        // fetch looks broken.
        Favicons.shared.fetch(for: tab)
        guard !tab.shy, !tab.bench else {
            return
        }
        history(of: tab).record(url, title: tab.title)
        // An address you typed that sent you to another site — twitter.com
        // to x.com — is kept too, as Chrome keeps it, so its first letters
        // finish it next time: otherwise only the site it went to was ever
        // in History, and "tw" never became twitter.com again.
        if let typed, History.stripped(typed.host() ?? "") != History.stripped(url.host() ?? "") {
            history(of: tab).record(typed, title: tab.title)
        }
        // A site's home page that says where its search is (OpenSearch):
        // with Search a site on, it joins the list (see SiteSearch.learn).
        if prefs.searchesSites,
           profileID == Profile.personalID,
           url.scheme == "https",
           url.path.isEmpty || url.path == "/" {
            webView.evaluateInSearch(SiteSearch.lookup) { value in
                guard let text = value as? String, let description = URL(string: text) else {
                    return
                }
                MainActor.assumeIsolated { SiteSearch.learn(from: url, description: description) }
            }
        }
    }

    private func fail(_ webView: WKWebView, _ error: Error, provisional: Bool = false) {
        // A peek and a small window keep no row in this browser; their
        // pages still say what happened in place of the page (Peek.swift).
        let tab = tab(for: webView) ?? littleTab(for: webView) ?? peekPage(of: webView)
        tab?.uncover()
        let nsError = error as NSError
        let code = nsError.code
        // Cancelled is not a failure: it's what a redirect, a stopped load, or
        // a second Return in quick succession looks like from here.
        guard code != NSURLErrorCancelled else {
            return
        }
        // Nor is a page that turned into a download: WebKit ends that
        // navigation with "frame load interrupted" (102) while the file goes
        // on arriving. Answered as a failure, it covered the page with "The
        // page didn't load" over a download that had worked — clicked again,
        // it downloaded again.
        guard !(nsError.domain == "WebKitErrorDomain" && code == 102) else {
            return
        }
        // Nor is a video or sound file opened as a page: WebKit's own player
        // takes it over and ends the load with "plug-in handled load" (204),
        // as in Safari, while the video plays. Answered as a failure, it
        // covered the playing video with "The page didn't load".
        guard !(nsError.domain == "WebKitErrorDomain" && code == 204) else {
            return
        }
        // A load that died the way a sign-in network's do (held, dropped, or
        // answered with a certificate that isn't the site's): worth one look
        // at whether the Wi-Fi wants a sign-in (CaptivePortal; nothing when off).
        if nsError.domain == NSURLErrorDomain, CaptivePortal.looksLikeGateway(code) {
            CaptivePortal.shared.checkNow()
        }
        // A page that never arrived: the tab says where it was going, as
        // WebKit's error has it (idea 1080), before the failure goes up.
        if provisional {
            tab?.failed(at: nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
        }
        // A site that couldn't be found may be there a moment later: tried
        // again by itself, as Chrome does, and said honestly (DNSRetry).
        if let tab,
           DNSRetryPolicy.isLookupFailure(code),
           let failing = (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? tab.failedAt {
            let history = history(of: tab)
            tab.failure = tab.dnsRetry.failed(failing) { host in
                (history.visits(to: [host])[host] ?? 0) > 0
            }
            return
        }
        tab?.dnsRetry.stop()
        // Typed with no scheme and sent to https:// by the field: a site
        // with nothing working there is tried over http:// once, as a link
        // to it would be with Try HTTPS first, rather than stopping at
        // "isn't secure" or "refused" (#2618).
        if provisional, let tab, let guess = tab.httpsGuess {
            tab.httpsGuess = nil
            if let plain = HTTPSGuess.fallback(
                failing: nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL,
                guess: guess,
                domain: nsError.domain,
                code: code
            ) {
                tab.go(to: plain)
                return
            }
        }
        // A page that arrived and lost its connection before the last of
        // its document came: WebKit has shown and run what did come, and
        // ends the load with didFail (-1005 for a dropped connection). A
        // page with something on it stays, as in Safari and Chrome; covered
        // with "No connection.", a YouTube page went on playing under it
        // until a reload (several videos opened in new tabs at once).
        if !provisional, let tab, let web = tab.built, web === webView {
            let document = tab.documentGeneration
            let said = message(for: code)
            web.evaluateInSearch(CutShort.script) { [weak tab] value in
                guard let tab, tab.built === web, tab.documentGeneration == document, tab.failure == nil else {
                    return
                }
                if !CutShort.keepsPage(value) {
                    tab.failure = said
                }
            }
            return
        }
        tab?.failure = message(for: code)
    }

    /// A load the test asked to fail on its lookup (DNSRetry.testFailures):
    /// refused, then failed as WebKit would have failed it.
    private func failForTest(_ webView: WKWebView, _ url: URL) {
        DispatchQueue.main.async { [weak self, weak webView] in
            guard let self, let webView else {
                return
            }
            let error = NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorCannotFindHost,
                userInfo: [NSURLErrorFailingURLErrorKey: url]
            )
            self.fail(webView, error, provisional: true)
        }
    }

    private func message(for code: Int) -> String {
        switch code {
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return DNSRetryPolicy.gaveUp
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return "No connection."
        case NSURLErrorTimedOut:
            return "The site took too long to answer."
        case NSURLErrorCannotConnectToHost:
            return "The site refused the connection."
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
            return "The connection isn't secure."
        default:
            return "The page didn't load."
        }
    }

    func tab(for webView: WKWebView) -> Tab? {
        tabs.first { $0.built === webView }
    }

    /// A small window's tab (see Little.swift). This browser looks after its
    /// pages without it being one of its tabs, so tab(for:) never finds it,
    /// and a link that failed to load there left the window blank.
    private func littleTab(for webView: WKWebView) -> Tab? {
        LittleWindow.all.first { $0.tab.built === webView }?.tab
    }

    /// Popups belong to the view that received the gesture, including pages
    /// in a Peek or Little window that have no row in this browser yet.
    func popupTab(for webView: WKWebView) -> Tab? {
        guard webView.navigationDelegate === self else {
            return nil
        }
        return anyTab(for: webView)
            ?? peekPage(of: webView)
            ?? littleTab(for: webView)
    }

    /// The tab a page belongs to, in the space on screen or another: a page
    /// still loading when you went to another space finishes there, and
    /// still goes into History with its icon.
    func anyTab(for webView: WKWebView) -> Tab? {
        tab(for: webView) ?? parkedTabs.first { $0.built === webView }
    }
}

// MARK: - keeping files

extension Browser: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        if let twice = twice(download) {
            return answerTwice(twice, download: download) { [weak self] again in
                guard let self else {
                    return completionHandler(nil)
                }
                if again {
                    self.place(
                        download,
                        response: response,
                        suggestedFilename: suggestedFilename,
                        completionHandler: completionHandler
                    )
                } else {
                    self.dropBeforePlacing(download)
                    completionHandler(nil)
                }
            }
        }
        place(download, response: response, suggestedFilename: suggestedFilename, completionHandler: completionHandler)
    }

    /// A file asked for again (idea 512, #829), before anything is written:
    /// only a new download, listed (never a private one), asked for plainly
    /// (a form's answer may be another file at the same address), with
    /// Settings' warning on and the save sheet off: that sheet already asks.
    private func twice(_ download: WKDownload) -> Fetches.Twice? {
        guard prefs.warnsDownloadingTwice,
              !prefs.asksWhereToSave,
              !unlisted.contains(ObjectIdentifier(download)),
              fetches.destination(for: download) == nil,
              let entry = fetches.entry(for: download),
              let request = download.originalRequest ?? entry.request,
              FetchEntry.replayable(request)
        else {
            return nil
        }
        return Fetches.twice(
            of: request.url,
            profile: profileID,
            besides: entry,
            entries: fetches.entries,
            kept: loot.kept
        )
    }

    /// The probe's answer to the question, a test run having none to show:
    /// "again", "finder" or nothing (cancelled). Never set in the app.
    static var twiceAnswerForTest: String?

    /// Still coming in: Downloads, that row lit, and no second one. Already
    /// here: asked, over the page that asked for it. `go` is told whether
    /// to download it after all.
    private func answerTwice(_ twice: Fetches.Twice, download: WKDownload, go: @escaping (Bool) -> Void) {
        switch twice {
        case let .underWay(going):
            go(false)
            showDownloads()
            going.spotlit = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak going] in going?.spotlit = false }
            announce("Already downloading \(going.name)")
        case let .kept(keep):
            guard let webView = fetches.entry(for: download)?.webView ?? download.webView else {
                return go(true)
            }
            let alert = NSAlert()
            alert.messageText = "Download \u{201C}\(keep.name)\u{201D} again?"
            alert.informativeText = "It's already in \(keep.url.deletingLastPathComponent().lastPathComponent), downloaded \(keep.date.formatted(.relative(presentation: .named)))."
            alert.addButton(withTitle: "Download Again")
            alert.addButton(withTitle: "Show in Finder")
            alert.addButton(withTitle: "Cancel")
            if Store.testing, let answer = Browser.twiceAnswerForTest {
                Dialogs.askedInTest.append(alert.messageText)
                if answer == "finder" {
                    Browser.revealedForTest.append(keep.path)
                }
                return go(answer == "again")
            }
            Dialogs.show(alert, over: webView) { [weak self] answer in
                if answer == .alertSecondButtonReturn {
                    self?.loot.reveal(keep)
                }
                go(answer == .alertFirstButtonReturn)
            }
        }
    }

    /// Files Show in Finder would have shown, on a test run.
    static var revealedForTest: [String] = []

    /// A download let go before it had anywhere to go: no row left, nothing
    /// written, the button's circle settled.
    private func dropBeforePlacing(_ download: WKDownload) {
        forgetAsked(download)
        if let ended = fetches.destinationCancelled(download) {
            ended.owner.relinquish(download)
        } else {
            relinquish(download)
        }
    }

    private func place(
        _ download: WKDownload,
        response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let asked = Browser.takeName(&namedDownloads, asked: download.originalRequest?.url, answered: response.url)
        let chosen = fetches.destination(for: download)
        let name = Browser.fileName(asked ?? suggestedFilename)
        let folders = asked.map(Browser.downloadFolders) ?? []
        let listed = !unlisted.contains(ObjectIdentifier(download))
        var file = chosen ?? (folders.isEmpty || prefs.asksWhereToSave
            ? whereToSave(name, listed: listed) : saveInside(folders, name))
        // A downloads folder Search can't write to — gone, read-only, or one
        // macOS keeps it out of (Privacy & Security › Files and Folders) —
        // failed as "Cannot create file" at zero KB. Asked where instead, as
        // with Ask where to save on: a folder picked there is one it may use.
        var askedInstead = false
        if chosen == nil,
           !prefs.asksWhereToSave,
           let to = file,
           !(Browser.checksFolderForTest ?? Browser.canWrite)(to.deletingLastPathComponent()) {
            file = askWhere(name)
            askedInstead = true
            if let file {
                keepDownloadsFolder(file.deletingLastPathComponent(), for: to.deletingLastPathComponent())
            }
        }
        guard let file else {
            dropBeforePlacing(download)
            completionHandler(nil)
            return
        }
        fetches.going(download, to: file, cancel: finderCancellation(for: download))
        // A retry is numbered afresh from the name asked for, or the one you
        // gave it: never from "report 2.pdf", whose own " 2" is not its name.
        if chosen ==
            nil {
            fetches.entry(for: download)?.retryName = prefs.asksWhereToSave || askedInstead ? file
                .lastPathComponent : name
        }
        if chosen == nil {
            fetches.entry(for: download)?.inDefaultFolder = !prefs.asksWhereToSave && !askedInstead
        }
        completionHandler(file)
        announce("Downloading \(file.lastPathComponent)")
    }

    // The name an extension's downloads.download asked for is kept
    // under the address it asked for, and a redirect answers from another,
    // so the asked one goes first.
    static func takeName(_ named: inout [URL: String], asked: URL?, answered: URL?) -> String? {
        asked.flatMap { named.removeValue(forKey: $0) } ?? answered.flatMap { named.removeValue(forKey: $0) }
    }

    // An extension's download that failed for good or whose save was
    // cancelled lets go of what it was kept under; for a blob save that key
    // is a data: address holding the whole file.
    private func forgetAsked(_ download: WKDownload) {
        guard let asked = download.originalRequest?.url else {
            return
        }
        namedDownloads[asked] = nil
        if #available(macOS 15.4, *) {
            Extensions.of(profileID).askedDownloads[asked] = nil
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        let entry = fetches.entry(for: download)
        let source = download.originalRequest?.url ?? entry?.request?.url
        let file = download.progress.fileURL ?? entry?.destination
        let listed = !unlisted.contains(ObjectIdentifier(download))
        let ended = fetches.finish(download, file: file)
        (ended?.owner ?? self).relinquish(download)
        guard ended != nil else {
            return
        }
        guard let file else {
            announce("Download finished")
            return
        }
        // Where it came from goes with it only where the list keeps it too:
        // never a private page's, nor one whose history was cleared.
        Browser.markDownloaded(file, from: listed && entry?.addressForgotten != true ? source : nil)
        guard listed else {
            announce("Saved \(file.lastPathComponent)")
            return
        }
        if #available(macOS 15.4, *),
           let asked = source,
           let id = Extensions.of(profileID).askedDownloads.removeValue(forKey: asked) {
            Extensions.of(profileID).ownDownloads[id, default: []].insert(file.path)
        }
        saved(file, from: source, keepsAddress: entry?.addressForgotten != true)
    }

    /// The download button in the bar WebKit draws over a PDF. WebKit has the
    /// file already and hands it over whole — to a delegate that answers
    /// this name, outside the public framework, and to nobody otherwise: the
    /// button did nothing at all.
    @objc(_webView:saveDataToFile:suggestedFilename:mimeType:originatingURL:)
    func webView(
        _ webView: WKWebView,
        saveDataToFile data: Data?,
        suggestedFilename: String?,
        mimeType: String?,
        originatingURL: URL?
    ) {
        let listed = webView.configuration.websiteDataStore.isPersistent && anyTab(for: webView)?.shy != true
        guard let data, let file = whereToSave(suggestedFilename ?? "", listed: listed) else {
            return
        }
        do {
            try data.write(to: file)
            Browser.markDownloaded(file)
            // A private page's file is named once and listed nowhere, as in
            // `downloadDidFinish`: the list is written to disk and outlives it.
            if listed {
                saved(file, from: originatingURL)
            } else {
                announce("Saved \(file.lastPathComponent)")
            }
        } catch {
            announce("Download failed")
        }
    }

    /// A page's own print(): the Print… item in a page's own menu, or ⌘P in
    /// an editor that keeps the key for itself (the page has it first, see
    /// `pageFirst`). WebKit hands it to a delegate that answers this name,
    /// outside the public framework, and to nobody otherwise: the button did
    /// nothing at all, and neither did ⌘P.
    ///
    /// The page waits while the sheet is up, as it does in Safari: WebKit
    /// holds its script until `done`, and draws the pages meanwhile. Only the
    /// tab in front of the window you are in may ask, one sheet at a time: a
    /// tab behind, or another window's, is answered with nothing, as Safari
    /// does. And a site that asks again each time the sheet is cancelled
    /// asks no more after the second cancel within ten seconds, until the
    /// tab goes to another site (see PrintSheet).
    @objc(_webView:printFrame:pdfFirstPageSize:completionHandler:)
    func webView(
        _ webView: WKWebView,
        printFrame frame: NSObject,
        pdfFirstPageSize: CGSize,
        completionHandler done: @escaping () -> Void
    ) {
        guard let window = webView.window,
              window.isKeyWindow,
              window.attachedSheet == nil,
              let tab = anyTab(for: webView),
              tab.id == activeID,
              !tab.isBlank,
              PrintSheet.allows(tab)
        else {
            done()
            return
        }
        let sheet = PrintSheet(tab) { done() }
        Browser.printing(webView, frame: frame).runModal(
            for: window,
            delegate: sheet,
            didRun: #selector(PrintSheet.printOperationDidRun(_:success:contextInfo:)),
            contextInfo: Unmanaged.passRetained(sheet).toOpaque()
        )
    }

    /// Where a file goes: the downloads folder, or wherever you say when
    /// Settings says to ask. Nil when the question was cancelled. The name
    /// comes from the page, so only its last part is taken: never a path
    /// out of the folder.
    private func whereToSave(_ name: String, listed: Bool) -> URL? {
        let name = Browser.fileName(name)
        guard prefs.asksWhereToSave else {
            return Browser.free(name, in: downloadsFolder)
        }
        let scope = listed ? Preferences
            .DownloadScope(profile: profileID, space: prefs.usesSpaces ? spaceID : nil) : nil
        let base = downloadsFolder
        let folder = prefs.downloadPanelFolder(for: scope, defaultFolder: base)
        guard let file = askWhere(name, in: folder) else {
            return nil
        }
        prefs.rememberDownload(file, for: scope, defaultFolder: base)
        return file
    }

    /// Tests stand in for macOS's Files and Folders privacy, under which
    /// Search's own check passes while WebKit's write fails (idea 1324), and
    /// for the save panel's answer: no panel comes up in a test.
    static var checksFolderForTest: ((URL) -> Bool)?
    /// Downloads refused while the question after a refusal is up.
    private static var waitingAfterRefusal: [(Browser, FetchEntry)]?
    static var picksForTest: ((String) -> URL?)?
    /// Running under XCTest: a modal save panel there would block the whole
    /// run (and could come up on someone's screen), so with no pick set the
    /// question counts as cancelled. Never true in the app.
    private static let underTests = NSClassFromString("XCTestCase") != nil

    /// Recovery from a write refusal always starts at the configured folder.
    private func askWhere(_ name: String, in folder: URL? = nil) -> URL? {
        let name = Browser.fileName(name)
        if let pick = Browser.picksForTest {
            return pick(name)
        }
        if Browser.underTests {
            return nil
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.directoryURL = folder ?? downloadsFolder
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let file = panel.url else {
            return nil
        }
        return Browser.clearing(file)
    }

    /// A file picked in the save panel over one already there: the panel
    /// asked, and Replace was the answer. WebKit refuses to write over a
    /// file, so the download failed at once and a retry came back as
    /// "Photo 1 2.jpg" beside the old one (#1598). The old file goes to the
    /// Trash first, where it can still be found; if it can't go, the new one
    /// takes a free name beside it instead of failing.
    nonisolated static func clearing(
        _ file: URL,
        remove: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) -> URL {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return file
        }
        if (try? remove(file)) != nil, !FileManager.default.fileExists(atPath: file.path) {
            return file
        }
        return free(file.lastPathComponent, in: file.deletingLastPathComponent())
    }

    /// The folders in a name an extension asked for ("photos/2026/a.jpg"),
    /// as Chrome's downloads.download makes them inside Downloads. Nothing
    /// that could climb out: an absolute path, "..", "." or an empty part
    /// leaves no folders, and the file lands in Downloads itself.
    nonisolated static func downloadFolders(_ name: String) -> [String] {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count > 1, !name.hasPrefix("/"), !name.hasPrefix("~") else {
            return []
        }
        let folders = Array(parts.dropLast())
        guard folders.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains(":") }) else {
            return []
        }
        return folders
    }

    /// In those folders under Downloads, made if missing; Downloads itself
    /// if they can't be.
    private func saveInside(_ folders: [String], _ name: String) -> URL? {
        let folder = folders.reduce(downloadsFolder) { $0.appendingPathComponent($1, isDirectory: true) }
        guard folder.standardizedFileURL.path.hasPrefix(downloadsFolder.standardizedFileURL.path + "/"),
              (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
        else {
            return Browser.free(name, in: downloadsFolder)
        }
        return Browser.free(name, in: folder)
    }

    private static func fileName(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent
        return ["", ".", "..", "/"].contains(last) ? "download" : last
    }

    /// A file written here from a page (the PDF bar's download, Save Page
    /// As…) marked as downloaded: macOS checks it when it is first opened,
    /// as any other. No address goes with it, so a private page's says no
    /// more than an ordinary one's.
    ///
    /// A download's too, with `source`: WebKit marks it, but with no app's
    /// name and as a sandboxed app's file, so macOS said "created by the app
    /// (null)" on opening it, and Get Info had no Where from (#1731). Its
    /// mark is kept, given Search's name and a web download's kind, and the
    /// address goes in Where from. Not in the mark itself: macOS keeps no
    /// address handed to it there.
    nonisolated static func markDownloaded(_ file: URL, from source: URL? = nil) {
        var file = file
        var properties = (try? file.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties ?? [:]
        properties[kLSQuarantineAgentNameKey as String] = "Search"
        properties[kLSQuarantineTypeKey as String] = kLSQuarantineTypeWebDownload as String
        var values = URLResourceValues()
        values.quarantineProperties = properties
        try? file.setResourceValues(values)
        guard let address = Keep.address(of: source),
              let list = try? PropertyListSerialization.data(fromPropertyList: [address], format: .binary, options: 0)
        else {
            return
        }
        file.withUnsafeFileSystemRepresentation { path in
            guard let path else {
                return
            }
            _ = list.withUnsafeBytes {
                setxattr(
                    path,
                    "com.apple.metadata:kMDItemWhereFroms",
                    $0.baseAddress,
                    list.count,
                    0,
                    0
                )
            }
        }
    }

    private func saved(_ file: URL, from source: URL?, keepsAddress: Bool = true) {
        loot.add(Keep(
            name: file.lastPathComponent,
            from: source?.host() ?? "",
            path: file.path,
            date: Date(),
            address: keepsAddress ? Keep.address(of: source) : nil
        ))
        announce("Saved \(file.lastPathComponent)", file: file)
    }

    func download(
        _ download: WKDownload,
        didFailWithError error: Error,
        resumeData: Data?
    ) {
        // One that can be resumed is still the extension's.
        if resumeData == nil {
            forgetAsked(download)
        }
        let entry = fetches.entry(for: download)
        guard let ended = fetches.fail(download, error: error, resumeData: resumeData) else {
            return
        }
        ended.owner.relinquish(download)
        if let entry, Browser.movesAfterRefusal(entry, error) {
            entry.askedAfterRefusal = true
            DispatchQueue.main.async { [weak self] in self?.moveAfterRefusal(entry) }
            return
        }
        if ended.announceFailure {
            announce("Download failed")
        }
    }

    /// A download the downloads folder refused before a byte was written
    /// (idea 1324): macOS can keep WebKit out of Downloads — "Don't Allow"
    /// at its prompt — though the check before it passed, and every download
    /// then failed at once with "Cannot create file". Asked where instead,
    /// once, as idea 860 meant to.
    static func movesAfterRefusal(_ entry: FetchEntry, _ error: Error) -> Bool {
        entry.inDefaultFolder && !entry.askedAfterRefusal && entry.completedBytes == 0
            && entry.canRetry && FetchEntry.refusedByFolder(error)
    }

    /// Into the folder picked after a refusal, the same file name asked for;
    /// that folder is kept as the downloads folder, so the next ones go there
    /// and the others that failed with it follow without asking again.
    private func moveAfterRefusal(_ entry: FetchEntry) {
        guard entry.state == .failed, let refused = entry.destination?.deletingLastPathComponent() else {
            return
        }
        let target: URL
        if downloadsFolder.standardizedFileURL != refused.standardizedFileURL, Browser.canWrite(in: downloadsFolder) {
            // Not a name another download is about to write: refused together,
            // they all come here at once, before any file is made.
            let taken = Set(
                fetches.entries
                    .compactMap { $0 === entry ? nil : $0.destination?.standardizedFileURL.path }
            )
            var name = entry.retryName
            var file = Self.free(name, in: downloadsFolder)
            var n = 2
            while taken.contains(file.standardizedFileURL.path) {
                let stem = (entry.retryName as NSString).deletingPathExtension
                let ext = (entry.retryName as NSString).pathExtension
                name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
                file = Self.free(name, in: downloadsFolder)
                n += 1
            }
            target = file
        } else {
            // One question at a time: those that fail while it is up wait
            // for its answer, and follow the folder picked.
            if Browser.waitingAfterRefusal != nil {
                Browser.waitingAfterRefusal?.append((self, entry))
                return
            }
            Browser.waitingAfterRefusal = []
            let picked = askWhere(entry.retryName)
            let waiting = Browser.waitingAfterRefusal ?? []
            Browser.waitingAfterRefusal = nil
            guard let picked else {
                announce("Download failed")
                return
            }
            keepDownloadsFolder(picked.deletingLastPathComponent(), for: refused)
            target = picked
            defer {
                for (browser, other) in waiting {
                    browser.moveAfterRefusal(other)
                }
            }
        }
        entry.retryName = target.lastPathComponent
        guard let operation = fetches.beginRetry(entry, destination: { target }),
              let request = operation.request else {
            return
        }
        operation.webView.startDownload(using: request) { download in
            self.continueDownload(download, operation)
        }
    }

    /// The folder you picked in place of one that refused, kept where the
    /// refused one was set: the space's own, the profile's, or Settings'
    /// downloads folder.
    private func keepDownloadsFolder(_ folder: URL, for refused: URL) {
        guard folder.standardizedFileURL != refused.standardizedFileURL,
              downloadsFolder.standardizedFileURL == refused.standardizedFileURL else {
            return
        }
        if prefs.usesSpaces, space.downloads != nil {
            setSpaceDownloads(space.id, to: folder)
        } else if Profiles.shared.profile(profileID).downloads != nil {
            Profiles.shared.setDownloads(profileID, to: folder)
        } else {
            prefs.downloads = folder
        }
    }

    /// Whether a file can be made in `folder`, made first if missing: tried
    /// for real with an empty file taken away at once, since a folder macOS
    /// keeps the app out of can look writable to every other question.
    nonisolated static func canWrite(in folder: URL) -> Bool {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let probe = folder.appendingPathComponent(".search-\(UUID().uuidString)")
        guard files.createFile(atPath: probe.path, contents: nil) else {
            return false
        }
        try? files.removeItem(at: probe)
        return true
    }

    /// WebKit refuses to write over a file that is already there, so the name
    /// gains a number rather than the download quietly failing.
    nonisolated static func free(_ name: String, in folder: URL) -> URL {
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
            candidate = folder.appendingPathComponent(next)
            n += 1
        }
        return candidate
    }
}

/// What a page's print() is waiting on: told when the sheet has gone,
/// printed or cancelled, so WebKit can let the page's script go on. The
/// sheet's context keeps it alive until then.
@MainActor
final class PrintSheet: NSObject {
    private let done: () -> Void
    private let cancellations: Cancellations

    init(_ tab: Tab, _ done: @escaping () -> Void) {
        let cancellations = tab.printCancellations ?? Cancellations(site: Self.site(of: tab))
        tab.printCancellations = cancellations
        self.cancellations = cancellations
        self.done = done
    }

    /// The sheets a page's print() had cancelled, by tab, on the site it
    /// was on: its origin, not its address, which the page itself can
    /// change with history.pushState between two print()s. Two cancels
    /// within ten seconds and the site asks no more, until the tab goes to
    /// another site or closes.
    final class Cancellations {
        let site: String?
        var when: [Date] = []
        init(site: String?) {
            self.site = site
        }
    }

    /// Forget the old origin even if the next site never prints. A late
    /// completion then only affects the sheet's detached state.
    static func didCommit(_ tab: Tab) {
        if let seen = tab.printCancellations, seen.site != site(of: tab) {
            tab.printCancellations = nil
        }
    }

    private static func site(of tab: Tab) -> String? {
        guard let page = tab.committed else {
            return nil
        }
        return "\(page.scheme ?? "")://\(page.host() ?? ""):\(page.port.map(String.init) ?? "")"
    }

    /// Whether this tab's site may bring the sheet up again.
    static func allows(_ tab: Tab) -> Bool {
        (tab.printCancellations?.when.count ?? 0) < 2
    }

    @objc func printOperationDidRun(
        _ operation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        if let contextInfo {
            Unmanaged<PrintSheet>.fromOpaque(contextInfo).release()
        }
        if !success {
            let now = Date()
            cancellations.when = cancellations.when.filter { now.timeIntervalSince($0) < 10 } + [now]
        }
        done()
    }
}

// MARK: - Search's own pages, in tabs (see InternalPages.swift)

extension Browser {
    /// The tab in this window's row showing that kind of page, if any.
    func pageTab(_ kind: InternalPage.Kind) -> Tab? {
        tabs.first { $0.page?.kind == kind }
    }

    /// ⌘, ⌘Y ⇧⌘J and the menus: the page's tab, brought forward if it is
    /// open, made otherwise. An empty tab in front becomes the page rather
    /// than being left behind it; a private one doesn't — these pages are
    /// never private, as Chrome's settings never open in an incognito
    /// window — and the page opens beside it. A grouped page reopened with
    /// ⇧⌘T returns to its old place instead of taking an empty tab's.
    @discardableResult
    func show(_ page: InternalPage, restoring ghost: Ghost? = nil) -> Tab {
        // A pop-up window holds its one page: Search's own open beside it.
        // Nor does the private window: Search's pages are in a regular one.
        if privateWindow {
            return Browsers.regularWindow(profile: profileID, foreground: true).show(page)
        }
        if websitePopup {
            return tabDestination.show(page)
        }
        if page.kind == .settings, let detail = page.detail, let section = SettingsPanel.Page.named(detail) {
            settingsPage = section
        }
        if page.kind == .passwords {
            relist()
        }
        if page.kind == .history, pageTab(.history) == nil {
            recallMode = .history
        }
        let tab: Tab
        if let open = pageTab(page.kind) {
            tab = open
            // Asked for another section, or another browser to bring
            // things from: the open tab moves there, without a step back.
            if page.detail != nil, open.page != page {
                if page.kind == .settings {
                    settingsQueries.removeValue(forKey: open.id)
                }
                open.show(page, stepping: false)
                objectWillChange.send()
            }
        } else {
            if ghost == nil,
               let blank = active,
               blank.isBlank,
               !blank.shy,
               !blank.bench,
               blank.pin == nil,
               blank.draft.isEmpty,
               typed.isEmpty {
                tab = blank
            } else {
                tab = Tab(configuration: Web.configuration(space: spaceID))
                prepare(tab)
                if let ghost {
                    let group = regroup(ghost)
                    tab.groupID = group.id
                    tab.name = ghost.name
                    tabs.insert(tab, at: safeInsertionIndex(ghost.index))
                    if group.back {
                        arrangeGroupedTabs()
                    }
                } else {
                    tabs.insert(tab, at: placeForNew())
                }
            }
            tab.show(page)
        }
        if launching {
            dismiss()
        }
        summoning = false
        editing = false
        typed = ""
        if activeID != tab.id {
            select(tab)
        }
        writeSessionSoon()
        return tab
    }

    /// From one of these pages to another — Settings' "Passwords…", Bring
    /// Things Over's "Show bookmarks": the same tab goes there, and Back
    /// comes back, as a link would. Unless that page is already open in a
    /// tab of its own, which is then the one shown.
    func lead(to page: InternalPage) {
        guard let here = active, here.page != nil, pageTab(page.kind) == nil else {
            show(page)
            return
        }
        if page.kind == .settings, let detail = page.detail, let section = SettingsPanel.Page.named(detail) {
            settingsPage = section
        }
        // As show(_:) does: the list read before the page is drawn.
        if page.kind == .passwords {
            relist()
        }
        here.show(page)
        writeSessionSoon()
    }

    /// The page's tab closed, as ⌘W would close it. For the bench, and the
    /// last few callers that put a panel away.
    func putAway(_ kind: InternalPage.Kind) {
        guard let tab = pageTab(kind) else {
            return
        }
        close(tab)
    }

    /// Settings moved to another of its sections: the tab's address says
    /// so, and comes back there after a relaunch.
    func settingsMoved(to section: SettingsPanel.Page) {
        guard let tab = pageTab(.settings), tab.page?.detail != section.rawValue else {
            return
        }
        tab.show(InternalPage(.settings, section.rawValue), stepping: false)
        writeSessionSoon()
    }
}
