import SwiftUI

// Every space's column at once, side by side beside the column, from a button
// at its foot (Preferences.spreadDoor). Each space keeps its own colour, so
// the panels read as the columns they stand for; a gap between each lets the
// window's ground through. A click on a tab goes to it, in its space, and
// puts them away; a click on a space's name goes to that space.

/// The button at the column's foot: the spaces laid out, or put away.
struct SpreadDoor: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    init(browser: Browser) {
        self.browser = browser
        self.prefs = browser.prefs
    }

    var body: some View {
        if browser.showsSpaces && prefs.showsSpreadDoor {
            Door(icon: "rectangle.split.3x1", on: browser.spacesSpread,
                 help: browser.spacesSpread ? "Put the spaces away" : "Every space side by side") {
                browser.toggleSpacesSpread()
            }
            .accessibilityLabel("Every space side by side")
        }
    }
}

/// What the room beside the tray shows: every space's panel, or one of
/// Search's own pages, alone, in a single panel where theirs were.
enum SpreadPlace: Equatable {
    case spaces, bookmarks, downloads, settings, history, archive

    /// The least the page's panel is drawn: Settings can't be narrower than
    /// about 540 points (InternalPageView), the lists read well from 420.
    var least: CGFloat {
        switch self {
        case .spaces: return 0
        case .bookmarks: return 460
        case .downloads: return 420
        case .settings: return 600
        case .history: return 480
        case .archive: return 460
        }
    }
}

extension Browser {
    /// One of the tray's places beside it: the spaces, or a page of
    /// Search's own in their room.
    func showInSpread(_ place: SpreadPlace) {
        guard spreadShows != place else { return }
        // History comes up on its list, not its clearing controls, as a
        // History tab opening afresh does (Browser.show).
        if place == .history { recallMode = .history }
        withAnimation(Motion.glide) { spreadShows = place }
    }

    /// Settings, Bookmarks, Downloads, History or Archived Tabs asked for (the menus, their keys,
    /// the buttons) while the spaces are out: shown beside the tray rather
    /// than in a tab behind them. False when they aren't out.
    func takenBySpread(_ place: SpreadPlace) -> Bool {
        guard prefs.spreadPages, spacesSpread, !spreadClosing else { return false }
        showInSpread(place)
        return true
    }

    /// The page put away while it is beside the tray: the spaces back.
    func leaveSpread(_ place: SpreadPlace) {
        if spacesSpread, spreadShows == place { showInSpread(.spaces) }
    }

    /// The button at the foot, Escape, and the tray's own button. Out, the
    /// panels drop into place and fan out (SpacesSpread.Phase); put away,
    /// the same backwards. Pressed again while they go, they come back.
    func toggleSpacesSpread() {
        if !spacesSpread {
            spreadClosing = false
            spreadShows = .spaces
            withAnimation(Motion.glide) { spacesSpread = true }
        } else if spreadClosing {
            spreadClosing = false
        } else {
            closeSpacesSpread()
        }
    }

    /// The panels put away: slid back under the first and lifted off, the
    /// page given its room as they go (finishClosingSpread). At once with
    /// Reduce Motion.
    func closeSpacesSpread() {
        guard spacesSpread, !spreadClosing else { return }
        if Motion.reduced { return finishClosingSpread() }
        spreadClosing = true
    }

    /// The panels gone: the page has its room back. Let go of first, so the
    /// panels, hearing the end of their going, don't take it for a change of
    /// mind and come back out on their way off.
    func finishClosingSpread() {
        withAnimation(Motion.glide) { spacesSpread = false }
        spreadClosing = false
        spreadShows = .spaces
    }

    /// Tab `id` of space `space` in front, and the spaces put away. Its
    /// space taken at once, not slid in: the panels already showed where it
    /// lies.
    func openFromSpread(_ id: UUID, in space: UUID) {
        closeSpacesSpread()
        if space != spaceID { switchSpace(to: space) }
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        select(tab, floatPrevious: false, taking: true)
    }

    /// A space's tabs as its panel shows them: the column's own for the
    /// space on screen; for any other, as it will come in (arrivingRow), so
    /// with the same tab used across spaces a pin every space shows is the
    /// page that is open, and a click on it names the tab the space brings.
    func spreadRow(_ space: UUID) -> Parked {
        space == spaceID
            ? Parked(tabs: tabs, active: activeID, splits: splits, groups: tabGroups)
            : arrivingRow(space)
    }

    /// Space `id` to where space `target` is, in the panels: within its own
    /// profile only, as the space's menu moves it.
    func moveSpaceInSpread(_ id: UUID, onto target: UUID) {
        guard id != target, let to = spaces.firstIndex(where: { $0.id == target }),
              let moved = spaces.first(where: { $0.id == id }),
              spaces[to].profileID == moved.profileID else { return }
        moveSpace(id, to: to)
    }

    /// Tab `id` carried over tab `target` on space `space`'s own panel, to
    /// take its place: on screen as the column moves a tab dragged along it
    /// (Browser.move(_:to:)), the tabs picked with it and its group's rules
    /// and all; in a space off screen, in its row, written to its file.
    /// Never past a pin, nor a pin moved.
    func reorderInSpread(_ id: UUID, onto target: UUID, in space: UUID) {
        guard id != target else { return }
        if space == spaceID {
            guard let tab = tabs.first(where: { $0.id == id }), let to = tabs.firstIndex(where: { $0.id == target }),
                  tab.pin == nil, tabs[to].pin == nil else { return }
            // Over a tab of another group, or of none: into its group, or
            // out of its own, as the column carries it.
            let here = group(of: tab), there = group(of: tabs[to])
            if here == there { return move(tab, to: to) }
            if let there { return move(tab, toGroup: GroupDropTarget(group: there, member: target)) }
            return move(tab, outOfGroupBefore: target)
        }
        guard let row = parked[space], let from = row.tabs.firstIndex(where: { $0.id == id }),
              let to = row.tabs.firstIndex(where: { $0.id == target }),
              row.tabs[from].pin == nil, row.tabs[to].pin == nil else { return }
        changeParked(space) { row, groups in
            let known = Set(groups.map(\.id))
            let tab = row.tabs[from]
            let previous = tab.groupID
            let joined = row.tabs[to].groupID.flatMap { known.contains($0) ? $0 : nil }
            tab.groupID = joined
            row.tabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            if let previous, previous != joined, !row.tabs.contains(where: { $0.groupID == previous }) {
                groups.removeAll { $0.id == previous }
            }
        }
    }

    // MARK: groups on the panels

    /// A space's groups as its panel draws them: the column's for the space
    /// on screen, its row's, or its file's, for any other.
    func spreadGroups(_ space: UUID) -> [TabGroup] {
        guard prefs.usesTabGroups else { return [] }
        if space == spaceID { return tabGroups }
        return parked[space]?.groups ?? readRow(space).groups ?? []
    }

    /// The group tab `id` is drawn in on space `space`'s panel, if any.
    func spreadGroupOf(_ id: UUID, in space: UUID) -> UUID? {
        let row = space == spaceID ? tabs : parked[space]?.tabs ?? []
        guard let tab = row.first(where: { $0.id == id }), tab.pin == nil, let group = tab.groupID,
              spreadGroups(space).contains(where: { $0.id == group }) else { return nil }
        return group
    }

    /// A change to the groups of a space off screen, kept in its row and
    /// written to its file, as the column's own changes are written.
    private func changeParked(_ space: UUID, _ change: (inout Parked, inout [TabGroup]) -> Void) {
        // `parked` isn't published: its panel is drawn anew from here, for
        // a change no drag on the panel stirs it to (its tab's menu).
        objectWillChange.send()
        var row = parked[space] ?? loadRow(space)
        var groups = row.groups ?? readRow(space).groups ?? []
        change(&row, &groups)
        row.groups = groups
        parked[space] = row
        writeSession(now: true, space: space, row: row)
    }

    /// Add new Group, on a panel: an empty group after the space's others,
    /// named as the column names a new one, for tabs to be carried into.
    /// As any group, it lasts as long as its tabs: one still empty when
    /// Search starts again isn't kept (see restoreSession).
    @discardableResult
    func addGroupInSpread(_ space: UUID) -> UUID? {
        guard prefs.usesTabGroups, !privateWindow, spaces.contains(where: { $0.id == space }) else { return nil }
        let id = UUID()
        if space == spaceID {
            tabGroups.append(TabGroup(id: id, name: "Group \(tabGroups.count + 1)", collapsed: false))
            writeSession(now: true)
        } else {
            changeParked(space) { _, groups in
                groups.append(TabGroup(id: id, name: "Group \(groups.count + 1)", collapsed: false))
            }
        }
        return id
    }

    /// A group's name typed in its heading on a panel, as Rename Group keeps
    /// it; blank changes nothing.
    func renameGroupInSpread(_ id: UUID, in space: UUID, to typed: String) {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if space == spaceID { return renameTabGroup(id, to: name) }
        changeParked(space) { _, groups in
            if let at = groups.firstIndex(where: { $0.id == id }) { groups[at].name = name }
        }
    }

    /// Group `id` carried along its own panel over group `target`, to take
    /// its place: on screen as the column moves a group (moveTabGroup), its
    /// tabs following; off screen in the space's groups, written to its file.
    func reorderGroupInSpread(_ id: UUID, onto target: UUID, in space: UUID) {
        guard id != target, prefs.usesTabGroups else { return }
        if space == spaceID {
            guard tabGroups.contains(where: { $0.id == id }), let to = tabGroups.firstIndex(where: { $0.id == target }) else { return }
            return moveTabGroup(id, to: to)
        }
        changeParked(space) { _, groups in
            guard let from = groups.firstIndex(where: { $0.id == id }),
                  let to = groups.firstIndex(where: { $0.id == target }) else { return }
            groups.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    /// A group's heading clicked on a panel: folded or opened, as in the column.
    func toggleGroupInSpread(_ id: UUID, in space: UUID) {
        if space == spaceID { return toggleTabGroup(id) }
        changeParked(space) { _, groups in
            if let at = groups.firstIndex(where: { $0.id == id }) { groups[at].collapsed.toggle() }
        }
    }

    /// Tab `id` from space `source`'s panel into group `group` of space
    /// `target`, ahead of its tab `member` or after its last: first into
    /// that space, as a tab carried to its panel goes, then into the group.
    /// On screen as the column carries a tab into a group (move(_:toGroup:)),
    /// a pair whole and the tabs picked with it; off screen in its row. The
    /// group opens to take it, and one it leaves empty goes.
    func groupFromSpread(_ id: UUID, from source: UUID, into group: UUID, in target: UUID, before member: UUID? = nil) {
        guard prefs.usesTabGroups else { return }
        if source != target {
            let row = source == spaceID ? tabs : parked[source]?.tabs ?? []
            guard let tab = row.first(where: { $0.id == id }) else { return }
            move(tab, from: source, toSpace: target, follow: false) { [weak self] in
                self?.groupFromSpread(id, from: target, into: group, in: target, before: member)
            }
            return
        }
        if target == spaceID {
            guard let tab = tabs.first(where: { $0.id == id }), tabGroups.contains(where: { $0.id == group }) else { return }
            let inside = member.flatMap { m in tabs.first { $0.id == m && $0.groupID == group } }
            move(tab, toGroup: GroupDropTarget(group: group, member: inside?.id))
            return
        }
        changeParked(target) { row, groups in
            guard let at = groups.firstIndex(where: { $0.id == group }),
                  let tab = row.tabs.first(where: { $0.id == id }), tab.pin == nil else { return }
            let previous = tab.groupID
            let pair = row.splits.first { $0.contains(id) }
            let moving = row.tabs.filter { $0.id == id || (pair?.contains($0.id) ?? false) }
            let ids = Set(moving.map(\.id))
            for each in moving { each.groupID = group }
            var rest = row.tabs.filter { !ids.contains($0.id) }
            let place = member.flatMap { m in rest.firstIndex { $0.id == m && $0.groupID == group } }
                ?? rest.lastIndex { $0.groupID == group }.map { $0 + 1 }
                ?? rest.firstIndex { $0.pin == nil } ?? rest.count
            rest.insert(contentsOf: moving, at: place)
            row.tabs = rest
            groups[at].collapsed = false
            if let previous, previous != group, !rest.contains(where: { $0.groupID == previous }) {
                groups.removeAll { $0.id == previous }
            }
        }
    }

    /// Tab `id`, carried from space `source`'s panel and let go on space
    /// `target`'s: moved there as Move to Space moves it (see
    /// Browser.move(_:from:toSpace:)), the panels staying out.
    func moveFromSpread(_ id: UUID, from source: UUID, to target: UUID) {
        let row = source == spaceID ? tabs : parked[source]?.tabs ?? []
        guard let tab = row.first(where: { $0.id == id }) else { return }
        move(tab, from: source, toSpace: target, follow: false)
    }

    /// A panel's name typed in its place (a double-click on it), kept as
    /// the space menu's Rename Space… keeps it: in spaces.json, for every
    /// window, and for sync and iCloud. Nothing, or only spaces, changes nothing.
    func renameFromSpread(_ id: UUID, to typed: String) {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, spaces.first(where: { $0.id == id })?.name != name else { return }
        renameSpace(id, to: name)
    }

    /// Space `space` on screen, as its button would take it, and the spaces
    /// put away.
    func goFromSpread(to space: UUID) {
        closeSpacesSpread()
        if space != spaceID { switchSpace(to: space) }
    }

    // MARK: a tab's menu on the panels

    /// Tab `id` as space `space`'s panel draws it.
    func spreadTab(_ id: UUID, in space: UUID) -> Tab? {
        spreadRow(space).tabs.first { $0.id == id }
    }

    /// What the tab's menu does only in the column (Duplicate, Site
    /// Information…, the side panel, a small window): the spaces put away,
    /// its space taken, as a click on it would, then `act` on it there.
    func inColumnFromSpread(_ id: UUID, in space: UUID, then act: (Tab) -> Void) {
        closeSpacesSpread()
        if space != spaceID { switchSpace(to: space) }
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        act(tab)
    }

    /// Pin or Pin as Row from a panel: at once on the space on screen, the
    /// panels staying out; another space's tab is pinned there, gone to.
    func pinFromSpread(_ id: UUID, in space: UUID, listed: Bool) {
        if space == spaceID {
            guard let tab = tabs.first(where: { $0.id == id }) else { return }
            return pin(tab, listed: listed)
        }
        inColumnFromSpread(id, in: space) { pin($0, listed: listed) }
    }

    /// Rename from a panel: the name asked for in the small sheet a pinned
    /// square's Rename uses, the panels staying out, and kept with the
    /// tab's space, on screen or not.
    func renameTabFromSpread(_ id: UUID, in space: UUID) {
        guard let tab = spreadTab(id, in: space) else { return }
        let shown = tab.label
        Ask.name("Rename Tab", detail: "Without a name, the tab shows its page's title.",
                 placeholder: tab.title, initial: shown, confirm: "Rename", empty: true) { [weak self, weak tab] typed in
            guard let self else { return }
            // Rename pressed on the title as it came: still no name.
            if tab?.name == nil, typed == shown.trimmingCharacters(in: .whitespacesAndNewlines) { return }
            let name: String? = typed.isEmpty ? nil : typed
            if space == self.spaceID {
                guard let live = self.tabs.first(where: { $0.id == id }) else { return }
                live.name = name
                self.writeSession(now: true)
            } else {
                self.changeParked(space) { row, _ in
                    row.tabs.first { $0.id == id }?.name = name
                }
            }
        }
    }

    /// Move to Group › New Group from a panel: a group made in the tab's
    /// space, and the tab carried into it.
    func newGroupFromSpread(_ id: UUID, in space: UUID) {
        guard let group = addGroupInSpread(space) else { return }
        groupFromSpread(id, from: space, into: group, in: space)
    }

    /// Move to Group › Remove from Group from a panel: out of its group, a
    /// group it leaves empty gone, as the column takes a tab out of one.
    func ungroupFromSpread(_ id: UUID, in space: UUID) {
        if space == spaceID {
            guard let tab = tabs.first(where: { $0.id == id }) else { return }
            return move([tab], toGroup: nil)
        }
        changeParked(space) { row, groups in
            guard let tab = row.tabs.first(where: { $0.id == id }), let previous = tab.groupID else { return }
            tab.groupID = nil
            if !row.tabs.contains(where: { $0.groupID == previous }) {
                groups.removeAll { $0.id == previous }
            }
        }
    }
}

/// The tray down the window's edge, then the panels, one per space, all
/// alike, in an order a panel dragged among them changes. Over the column, which
/// is one of the panels while they are out.
struct SpacesSpread: View {
    @ObservedObject var browser: Browser
    /// The panel being dragged to another place, while it is.
    @State private var dragging: UUID?
    /// A tab being carried to another space's panel, while it is.
    @State private var carried: CarriedTab?
    /// The panel a carried tab is over, outlined to say it goes there.
    @State private var over: UUID?
    /// The group heading a carried tab is over, lit to say it goes in.
    @State private var overGroup: UUID?
    /// Where the panels are in coming out or going away (Phase).
    @State private var phase: Phase = .hidden
    /// How far the panels run past the room's two edges, as they scroll.
    @State private var hidden = Hidden()
    var onRight = false
    /// At least the column's width, so none of it shows past the panels.
    var least: CGFloat = 0
    /// The page's card beside them: its corners, and how far its top and
    /// foot are from the window's, so the panel at the far edge runs on
    /// under its rounded corners rather than stopping square (PeekMask).
    var page = PageCard()

    static let panelWidth: CGFloat = 200
    static let gap: CGFloat = 10
    /// How the panels come out, and go back the same way:
    /// - hidden: stacked under the first, a little larger, lifted on a
    ///   shadow, and clear;
    /// - dropped: zoomed out and sunk into place, still stacked;
    /// - out: fanned out, each to its own place.
    enum Phase { case hidden, dropped, out }

    /// How long the stack takes to sink into place, or lift off.
    static let drop: Double = 0.14
    /// How large the stack is before it sinks.
    static let raised: CGFloat = 1.06
    /// How long each panel's slide takes, per place from the first: the
    /// first one this long, the second twice, the third three times.
    static let slide: Double = 0.1
    /// How much later each panel sets off than the one before it.
    static let lag: Double = 0.05
    /// Going away is this much quicker than coming out: every time halved.
    static let goingPace: Double = 0.5

    /// The time to scale coming out (1) or going away (goingPace) by.
    static func pace(_ going: Bool) -> Double { going ? goingPace : 1 }

    /// The longest slide of `count` panels, its start lag included.
    static func slideTime(_ count: Int, going: Bool = false) -> Double {
        (lag * Double(max(0, count - 1)) + slide * Double(max(1, count))) * pace(going)
    }
    /// The page kept beside them however many spaces there are: past it,
    /// the panels scroll.
    static let pageLeast: CGFloat = 320
    /// The share of the window the page keeps beside them, at the least:
    /// on a small screen with many spaces, the panels scroll rather than
    /// squeeze the page out.
    static let pageShare: CGFloat = 0.5

    /// How wide the tray and the panels are drawn, in a window `across`
    /// wide: what the page gives up to them while they are out
    /// (ContentView.columnRoom), and so shrinks to fit beside them.
    /// With a page of Search's own shown (`place`), its one panel takes the
    /// spaces' room, or its own least if that is more.
    /// The spaces' panels that don't all fit stop half way through one, so
    /// the half panel at the far edge, in shadow, says there are more.
    static func width(_ count: Int, least: CGFloat, across: CGFloat, place: SpreadPlace = .spaces) -> CGFloat {
        let step = panelWidth + gap
        let spaces = CGFloat(count) * step
        let room = place == .spaces ? spaces : max(spaces, place.least + gap)
        let whole = SpreadTray.width + room
        guard across > 0 else { return max(least, whole) }
        let most = across - max(pageLeast, (across * pageShare).rounded())
        guard whole > most else { return max(least, whole) }
        guard place == .spaces else { return max(least, most) }
        // As many whole panels as leave room for half of one more, and that half.
        let shown = max(1, ((most - SpreadTray.width - panelWidth / 2) / step).rounded(.down))
        let peeking = SpreadTray.width + shown * step + panelWidth / 2
        return max(least, min(peeking, most))
    }

    var body: some View {
        HStack(spacing: 0) {
            if onRight {
                room
                SpreadTray(browser: browser, onRight: onRight)
            } else {
                SpreadTray(browser: browser, onRight: onRight)
                room
            }
        }
        .frame(minWidth: least, maxHeight: .infinity, alignment: onRight ? .trailing : .leading)
        // The window's ground under them, washed in the space's colour as
        // the column and the gaps around the page are (ContentView), so the
        // tray, the gaps and the window's edge all wear it.
        .background {
            ZStack {
                Palette.frame
                if !browser.glassy && !browser.homeBehindChrome { SpaceWash(look: browser.wash) }
            }
        }
        .opacity(phase == .hidden ? 0 : 1)
        .onExitCommand { browser.toggleSpacesSpread() }
        // First drawn stacked and lifted, then dropped and fanned out a turn
        // later, so that is where they are seen to come from. At once with
        // Reduce Motion.
        .onAppear {
            if Motion.reduced { phase = .out } else { DispatchQueue.main.async { comeOut() } }
        }
        .onChange(of: browser.spreadClosing) { _, closing in
            // Back out only if still wanted: pressed again while going.
            if closing { goAway() } else if browser.spacesSpread { comeOut() }
        }
    }

    /// Sunk into place, then fanned out.
    private func comeOut() {
        withAnimation(.easeOut(duration: SpacesSpread.drop)) { phase = .dropped }
        DispatchQueue.main.asyncAfter(deadline: .now() + SpacesSpread.drop) {
            guard !browser.spreadClosing else { return }
            phase = .out
        }
    }

    /// The same backwards: slid back under the first, the furthest setting
    /// off first, then lifted off, and only then let go.
    private func goAway() {
        phase = .dropped
        let lift = SpacesSpread.drop * SpacesSpread.goingPace
        DispatchQueue.main.asyncAfter(deadline: .now() + SpacesSpread.slideTime(browser.spaces.count, going: true)) {
            guard browser.spreadClosing else { return }
            withAnimation(.easeIn(duration: lift)) { phase = .hidden }
            DispatchQueue.main.asyncAfter(deadline: .now() + lift) {
                guard browser.spreadClosing else { return }
                browser.finishClosingSpread()
            }
        }
    }

    /// Beside the tray: every space's panel, or the page picked in the tray.
    @ViewBuilder private var room: some View {
        if browser.spreadShows == .spaces || !browser.prefs.spreadPages {
            panels
                .transition(.opacity)
        } else {
            SpreadPagePanel(browser: browser, place: browser.spreadShows)
                .padding(.trailing, SpacesSpread.gap)
                .padding(.leading, onRight ? SpacesSpread.gap : 0)
                .padding(.vertical, Metrics.cardGap)
                .opacity(phase == .out ? 1 : 0)
                .transition(.opacity)
        }
    }

    private var panels: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: SpacesSpread.gap) {
                ForEach(Array(browser.spaces.enumerated()), id: \.element.id) { index, space in
                    SpreadPanel(browser: browser, space: space, over: over == space.id && carried?.from != space.id,
                                carriedTab: carried?.tab,
                                carry: { tab in
                                    dragging = nil
                                    carried = CarriedTab(tab: tab, from: space.id)
                                },
                                carryGroup: { group in
                                    dragging = nil
                                    carried = CarriedTab(tab: group, from: space.id, group: true)
                                },
                                overGroup: overGroup,
                                dropOnTab: { tab in
                                    SpreadDrop(browser: browser, target: space.id, onTab: tab, dragging: $dragging,
                                               carried: $carried, over: $over, overGroup: $overGroup)
                                },
                                dropOnGroup: { group in
                                    SpreadDrop(browser: browser, target: space.id, onGroup: group, dragging: $dragging,
                                               carried: $carried, over: $over, overGroup: $overGroup)
                                })
                        .frame(width: SpacesSpread.panelWidth)
                        .frame(maxHeight: .infinity)
                        // Out from under the first as they are shown: the one
                        // nearest the tray first, each after it a step later.
                        .modifier(StaggerOut(step: onRight ? browser.spaces.count - 1 - index : index,
                                             count: browser.spaces.count, phase: phase,
                                             closing: browser.spreadClosing, onRight: onRight))
                        // Where it was taken from, faint while it is carried.
                        .opacity(dragging == space.id ? 0.4 : 1)
                        .onDrag {
                            carried = nil
                            dragging = space.id
                            return NSItemProvider(object: space.id.uuidString as NSString)
                        }
                        .onDrop(of: [.text], delegate: SpreadDrop(browser: browser, target: space.id, dragging: $dragging,
                                                                  carried: $carried, over: $over, overGroup: $overGroup))
                }
            }
            .padding(.trailing, SpacesSpread.gap)
            .padding(.leading, onRight ? SpacesSpread.gap : 0)
            // Scrolled to its end, the last panel clear of the page's corner.
            .padding(onRight ? .leading : .trailing, page.corner)
            // Where the row is in the room, as it scrolls (Hidden). Read
            // where it is, not passed up as a preference: those don't come
            // out of the scroll view.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SpacesSpread.room)) } action: { hidden.row = $0 }
        }
        .coordinateSpace(name: SpacesSpread.room)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { hidden.room = $0 }
        .defaultScrollAnchor(onRight ? .trailing : .leading)
        // The tray's shadow on the panels gone under it, and the shade on
        // the half panel at the far edge, saying there are more past it.
        .overlay { edgeShades.allowsHitTesting(false) }
        // Run on under the page's card as far as its corner, but seen there
        // only outside its rounded corners, and taking no clicks there: the
        // card's corner lies over the panel, not beside it.
        .mask { PeekMask(page: inRoom, onRight: onRight) }
        .contentShape(PeekMask(page: inRoom, onRight: onRight))
        .padding(onRight ? .leading : .trailing, -page.corner)
        // Only as tall as the panels: the shades, and the edges they slide
        // under, stop where they do, the window's ground above and below.
        .padding(.vertical, Metrics.cardGap)
        // Let go anywhere else among them: nothing more moves.
        .onDrop(of: [.text], delegate: SpreadDrop(browser: browser, target: nil, dragging: $dragging,
                                                  carried: $carried, over: $over, overGroup: $overGroup))
    }

    /// The page's card as the room sees it: from the panels' top, not the window's.
    private var inRoom: PageCard {
        PageCard(corner: page.corner, top: max(0, page.top - Metrics.cardGap),
                 bottom: max(0, page.bottom - Metrics.cardGap))
    }

    static let room = "SpacesSpread.room"
    /// How wide the tray's shadow falls on the panels under it.
    static let trayShadow: CGFloat = 16
    /// How far into the room from the far edge the shade reaches: over the
    /// half panel left showing there, and a little past.
    static let farShade: CGFloat = panelWidth * 0.4

    /// The two shades, each only while there are panels past its edge, and
    /// only once they are out: the tray's on its side, the far one on the other.
    private var edgeShades: some View {
        let out = phase == .out
        let underTray = out && (onRight ? hidden.pastTrailing : hidden.pastLeading) > 1
        let beyond = out && (onRight ? hidden.pastLeading : hidden.pastTrailing) > 1
        let trayEdge: Alignment = onRight ? .trailing : .leading
        let farEdge: Alignment = onRight ? .leading : .trailing
        return ZStack {
            LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0)],
                           startPoint: onRight ? .trailing : .leading, endPoint: onRight ? .leading : .trailing)
                .frame(width: SpacesSpread.trayShadow)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trayEdge)
                .opacity(underTray ? 1 : 0)
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                   .init(color: .black.opacity(0.18), location: 0.55),
                                   .init(color: .black.opacity(0.28), location: 1)],
                           startPoint: onRight ? .trailing : .leading, endPoint: onRight ? .leading : .trailing)
                // On under the page's corners too, where the panel shows.
                .frame(width: SpacesSpread.farShade + page.corner)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: farEdge)
                .opacity(beyond ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.18), value: underTray)
        .animation(.easeOut(duration: 0.18), value: beyond)
    }
}

/// The page's card as the panels see it: its corner, and how far its top
/// and foot lie from the window's. No corner, no card: the page meets the
/// panels square.
struct PageCard: Equatable {
    var corner: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
}

/// The panels' room, and past its far edge, the slivers outside the page's
/// rounded corners: there the panel at the edge shows on under the corner.
private struct PeekMask: Shape {
    let page: PageCard
    let onRight: Bool

    /// `rect` runs `page.corner` past the room, under the card: that strip
    /// is seen only outside the card's rounded corners.
    func path(in rect: CGRect) -> Path {
        let c = min(page.corner, rect.width)
        let room = CGRect(x: onRight ? rect.minX + c : rect.minX, y: rect.minY,
                          width: rect.width - c, height: rect.height)
        guard c > 0 else { return Path(room) }
        let far: CGFloat = 10_000
        let strip = CGRect(x: onRight ? rect.minX : rect.maxX - c, y: rect.minY, width: c, height: rect.height)
        let card = CGRect(x: onRight ? rect.minX + c - far : rect.maxX - c, y: rect.minY + page.top,
                          width: far, height: max(0, rect.height - page.top - page.bottom))
        // Round at the top too, the rows in the card or not (CardClip).
        let outline = RoundedRectangle(cornerRadius: page.corner, style: .continuous).path(in: card)
        return Path(room).union(Path(strip).subtracting(outline))
    }
}

/// How far the panels' row runs past each edge of the room they scroll in.
private struct Hidden: Equatable {
    var row: CGRect = .zero
    var room: CGFloat = 0
    var pastLeading: CGFloat { max(0, -row.minX) }
    var pastTrailing: CGFloat { max(0, row.maxX - room) }
}

/// A panel carried over another: the two change places as it comes, and
/// the order stays where it is let go. Each step is a move of the space's
/// own (Browser.moveSpace): written to spaces.json as the user's order, and
/// so to sync and iCloud, as the space's Move Left and Move Right are.
/// A tab picked up out of a space's panel, or a group by its heading
/// (`group`, its id in `tab`), and the space it is in.
private struct CarriedTab: Equatable {
    let tab: UUID
    let from: UUID
    var group = false
}

/// A panel coming out from under the first as the panels are shown: drawn
/// where the first is, beneath it, the further from it the deeper, a little
/// larger and lifted, then sunk into place with the rest (Phase.dropped),
/// then slid to its own place, `step` lags after the first sets off and
/// taking `step + 1` slides to get there, so they fan out one by one. Going
/// away, the same backwards, the furthest setting off first.
private struct StaggerOut: ViewModifier {
    let step: Int
    let count: Int
    let phase: SpacesSpread.Phase
    let closing: Bool
    let onRight: Bool

    func body(content: Content) -> some View {
        let away = CGFloat(step) * (SpacesSpread.panelWidth + SpacesSpread.gap)
        let lifted = phase == .hidden
        let pace = SpacesSpread.pace(closing)
        let wait = Double(closing ? count - 1 - step : step) * SpacesSpread.lag * pace
        content
            .scaleEffect(lifted ? SpacesSpread.raised : 1)
            .shadow(color: .black.opacity(lifted ? 0.16 : 0), radius: lifted ? 18 : 0, y: lifted ? 10 : 0)
            .offset(x: phase == .out ? 0 : (onRight ? away : -away))
            .zIndex(-Double(step))
            .animation(Motion.reduced ? nil
                       : .timingCurve(0.2, 0.8, 0.2, 1, duration: SpacesSpread.slide * Double(step + 1) * pace).delay(wait),
                       value: phase == .out)
    }
}

/// A panel carried over another moves its space there as it comes; a tab
/// carried onto another space's panel goes into that space as it is let go
/// (Browser.move(_:from:toSpace:)); a tab carried over the others of its own
/// panel takes each one's place as it comes (Browser.reorderInSpread).
/// Let go between the panels, a tab stays where it was.
private struct SpreadDrop: DropDelegate {
    let browser: Browser
    /// The panel under the pointer; nil for the ground between them.
    let target: UUID?
    /// The tab under the pointer on that panel, if it is over one.
    var onTab: UUID? = nil
    /// The group heading under the pointer on that panel, if it is over one.
    var onGroup: UUID? = nil
    @Binding var dragging: UUID?
    @Binding var carried: CarriedTab?
    @Binding var over: UUID?
    @Binding var overGroup: UUID?

    func dropEntered(info: DropInfo) {
        if let carried {
            // A group goes to another panel as a whole, wherever on it; along
            // its own, over another group's heading or tabs, it takes that
            // group's place as it comes.
            if carried.group {
                if let target, carried.from == target {
                    let other = onGroup ?? onTab.flatMap { browser.spreadGroupOf($0, in: target) }
                    if let other, other != carried.tab {
                        withAnimation(Motion.settle) { browser.reorderGroupInSpread(carried.tab, onto: other, in: target) }
                    }
                } else {
                    withAnimation(Motion.quick) { over = target }
                }
                return
            }
            if let onGroup {
                withAnimation(Motion.quick) {
                    overGroup = onGroup
                    over = carried.from == target ? nil : target
                }
            } else if let onTab, carried.from == target {
                withAnimation(Motion.settle) { browser.reorderInSpread(carried.tab, onto: onTab, in: carried.from) }
            } else {
                withAnimation(Motion.quick) { over = target }
            }
            return
        }
        guard let dragging, let target else { return }
        withAnimation(Motion.settle) { browser.moveSpaceInSpread(dragging, onto: target) }
    }

    func dropExited(info: DropInfo) {
        if let onGroup, overGroup == onGroup { withAnimation(Motion.quick) { overGroup = nil } }
        // Off a tab or a heading, the pointer is still on its panel, which keeps it.
        if onTab == nil, onGroup == nil, over == target { withAnimation(Motion.quick) { over = nil } }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let carried else { return DropProposal(operation: .move) }
        let nowhere = target == nil || (target == carried.from && onTab == nil && onGroup == nil)
        return DropProposal(operation: nowhere ? .forbidden : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            dragging = nil
            carried = nil
            over = nil
            overGroup = nil
        }
        guard let carried else { return dragging != nil }
        guard let target else { return false }
        // A group onto another space's panel: the whole of it there.
        if carried.group {
            // Along its own panel it has already taken its place.
            guard target != carried.from else { return onTab != nil || onGroup != nil }
            withAnimation(Motion.settle) { browser.moveGroup(carried.tab, from: carried.from, toSpace: target) }
            return true
        }
        // Onto a group's heading, on any panel: into the group.
        if let onGroup {
            withAnimation(Motion.settle) { browser.groupFromSpread(carried.tab, from: carried.from, into: onGroup, in: target) }
            return true
        }
        // Over its own panel's tabs it has already taken its place.
        if carried.from == target { return onTab != nil }
        // Onto a tab in a group on another panel: into that group, there.
        if let onTab, let group = browser.spreadGroupOf(onTab, in: target) {
            withAnimation(Motion.settle) {
                browser.groupFromSpread(carried.tab, from: carried.from, into: group, in: target, before: onTab)
            }
            return true
        }
        withAnimation(Motion.settle) { browser.moveFromSpread(carried.tab, from: carried.from, to: target) }
        return true
    }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil || carried != nil }
}

/// The browser's own places, down the window's edge beside the panels, each
/// a large icon with its name: top to bottom, under the window's buttons.
/// At its foot, where the column has it, the button that puts the panels away.
private struct SpreadTray: View {
    @ObservedObject var browser: Browser
    /// The column down the window's right edge: the tray there too.
    var onRight = false

    static let width: CGFloat = 84

    var body: some View {
        VStack(spacing: 4) {
            if browser.prefs.spreadPages {
                // Each shows its place beside the tray, in the panels' room;
                // the one shown is picked (#1958).
                TrayButton(icon: "square.on.square", label: "Spaces", on: shows(.spaces)) { browser.showInSpread(.spaces) }
                TrayButton(icon: "bookmark", label: "Bookmarks", on: shows(.bookmarks)) { browser.showInSpread(.bookmarks) }
                TrayButton(icon: "arrow.down.circle", label: "Downloads", on: shows(.downloads)) { browser.showInSpread(.downloads) }
                TrayButton(icon: "gearshape", label: "Settings", on: shows(.settings)) { browser.showInSpread(.settings) }
                TrayButton(icon: "clock", label: "History", on: shows(.history)) { browser.showInSpread(.history) }
                TrayButton(icon: "archivebox", label: "Archive", on: shows(.archive)) { browser.showInSpread(.archive) }
            } else {
                // The panels are the spaces, so it is the one picked; a click
                // is the spaces' menu, as the space's button at the foot gives.
                TrayButton(icon: "square.on.square", label: "Spaces", on: true) { SpaceMenu.show(for: browser) }
                TrayButton(icon: "bookmark", label: "Bookmarks") { open(.bookmarks) }
                TrayButton(icon: "arrow.down.circle", label: "Downloads") { open(.downloads) }
                TrayButton(icon: "gearshape", label: "Settings") { open(.settings) }
                TrayButton(icon: "clock", label: "History") { open(.history) }
                TrayButton(icon: "archivebox", label: "Archive") { open(.archive) }
            }
            Spacer(minLength: 0)
            Door(icon: "rectangle.split.3x1", on: true, help: "Put the spaces away") {
                browser.toggleSpacesSpread()
            }
            .accessibilityLabel("Put the spaces away")
            // Where the column's foot has it, 10 in from the window's edge
            // and 10 up, not centred in the tray: the button stays put as
            // the panels come and go.
            .frame(maxWidth: .infinity, alignment: onRight ? .trailing : .leading)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        // Clear of the window's buttons, which stay in the corner above.
        .padding(.top, browser.fullScreen ? Metrics.cardGap : Metrics.strip + 6)
        .frame(width: SpreadTray.width)
        .frame(maxHeight: .infinity)
    }

    private func shows(_ place: SpreadPlace) -> Bool { browser.spreadShows == place }

    /// Without Bookmarks, Downloads and Settings beside the spaces: one of
    /// Search's own pages, in a tab, and the panels put away to show it.
    private func open(_ kind: InternalPage.Kind) {
        browser.closeSpacesSpread()
        _ = browser.show(InternalPage(kind))
    }
}

/// A place in the tray: a large icon, its name under it.
private struct TrayButton: View {
    let icon: String
    let label: String
    var on = false
    let act: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on || hovering ? Palette.ink : Palette.ink.opacity(0.65))
            .frame(width: SpreadTray.width - 16, height: 56)
            .background {
                // Picked: a soft white card on the tray's grey, as a
                // segmented control's chosen segment; hovered, a wash.
                if on {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.ground.opacity(scheme == .dark ? 0.9 : 0.95))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 0.5))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.06), radius: 1.5, y: 0.5)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.hover)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Bookmarks, Downloads or Settings in the panels' room: one panel, the
/// page as its tab would draw it, on the page's own ground.
private struct SpreadPagePanel: View {
    @ObservedObject var browser: Browser
    let place: SpreadPlace

    var body: some View {
        content
            .ownPageScale(browser.spreadZoom)
            .environment(\.asTab, true)
            // In English, as the words are (InternalPageView).
            .environment(\.locale, Locale(languageCode: .english, languageRegion: Locale.current.region))
            // Its own state for each: Bookmarks' search doesn't follow you
            // into Downloads.
            .id(place)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.ground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .onAppear { OwnPageWheel.began() }
            .onDisappear { OwnPageWheel.ended() }
    }

    @ViewBuilder private var content: some View {
        switch place {
        case .spaces:
            EmptyView()
        case .bookmarks:
            BookmarksPanel(browser: browser, bookmarks: browser.bookmarks)
        case .downloads:
            DownloadsPanel(browser: browser, loot: browser.loot, close: { browser.showInSpread(.spaces) })
        case .settings:
            SettingsPanel(browser: browser, prefs: browser.prefs, asked: browser.settingsPage.rawValue)
        case .history:
            HistoryPanel(browser: browser)
        case .archive:
            ArchivePanel(browser: browser, archive: browser.archive)
        }
    }
}

/// One space as a column of its own: its name at the top, then its tabs,
/// the one in front on a wash, all on its own colour.
private struct SpreadPanel: View {
    @ObservedObject var browser: Browser
    let space: Space
    /// A tab carried from another panel is over this one.
    var over = false
    /// The tab being carried, faint where it is while it is.
    var carriedTab: UUID? = nil
    /// One of its tabs picked up, to be carried to another space.
    var carry: (UUID) -> Void = { _ in }
    /// One of its groups picked up by its heading, to go to another space.
    var carryGroup: (UUID) -> Void = { _ in }
    /// The group heading a carried tab is over, on any panel.
    var overGroup: UUID? = nil
    /// What a tab of its own does with something carried over it.
    var dropOnTab: (UUID) -> SpreadDrop? = { _ in nil }
    /// What a group heading of its own does with something carried over it.
    var dropOnGroup: (UUID) -> SpreadDrop? = { _ in nil }
    @State private var hoveringName = false
    /// Under the pointer: Add new Group shows.
    @State private var hoveringPanel = false
    /// The group whose name is being typed, new or double-clicked.
    @State private var renamingGroup: UUID?
    /// The name being typed, after a double-click on it; nil otherwise.
    @State private var draft: String?
    @FocusState private var typing: Bool
    /// A single click's go to the space, held for the double-click's time,
    /// so the second click of a double-click can take it back.
    @State private var going: DispatchWorkItem?

    /// Its tabs (Browser.spreadRow). Blank tabs are left out: there is
    /// nothing to go back to.
    private var row: Parked { browser.spreadRow(space.id) }

    var body: some View {
        let row = self.row
        let tabs = row.tabs.filter { !$0.isBlank }
        VStack(alignment: .leading, spacing: 6) {
            if draft != nil {
                nameField
            } else {
                nameButton
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    // As the column has them: pins, each group under its
                    // heading, then the tabs in none.
                    let groups = browser.spreadGroups(space.id)
                    let known = Set(groups.map(\.id))
                    let front = row.splits.first { pair in row.active.map(pair.contains) ?? false }?.left ?? row.active
                    ForEach(tabs.filter { $0.pin != nil }, id: \.id) { tab in tabRow(tab, active: row.active) }
                    ForEach(groups) { group in
                        let members = tabs.filter { $0.pin == nil && $0.groupID == group.id }
                        // Picked up by its heading, the group is carried whole,
                        // faint where it is while it is.
                        let away = carriedTab == group.id
                        SpreadGroupHeading(group: group, count: members.count, over: overGroup == group.id,
                                           renaming: $renamingGroup,
                                           toggle: { browser.toggleGroupInSpread(group.id, in: space.id) },
                                           rename: { browser.renameGroupInSpread(group.id, in: space.id, to: $0) })
                            .opacity(away ? 0.4 : 1)
                            .onDrag {
                                carryGroup(group.id)
                                return NSItemProvider(object: "group:\(group.id.uuidString)" as NSString)
                            }
                            .modifier(GroupDrop(drop: dropOnGroup(group.id)))
                        // Folded, only the tab in front, if it is one of them.
                        ForEach(group.collapsed ? members.filter { $0.id == front } : members, id: \.id) { tab in
                            tabRow(tab, active: row.active)
                                .padding(.leading, 12)
                                .opacity(away ? 0.4 : 1)
                        }
                    }
                    ForEach(tabs.filter { $0.pin == nil && !($0.groupID.map(known.contains) ?? false) }, id: \.id) { tab in
                        tabRow(tab, active: row.active)
                    }
                    if tabs.isEmpty && groups.isEmpty {
                        Text("No tabs")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                            .padding(.horizontal, 8)
                            .padding(.top, 4)
                    }
                    if browser.prefs.usesTabGroups, !browser.privateWindow {
                        addGroup
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.ground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill((space.tint ?? Palette.ink).opacity(space.tint == nil ? 0.03 : 0.16))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(over ? (space.tint ?? Palette.ink).opacity(0.8)
                              : space.id == browser.spaceID ? (space.tint ?? Palette.ink).opacity(0.35) : Palette.hairline,
                              lineWidth: over ? 2 : 1)
        )
        .onHover { hoveringPanel = $0 }
        .contextMenu { spaceActions }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(space.name)
    }
}

extension SpreadPanel {
    /// A tab's row on the panel: picked up and let go on as the panels
    /// allow, but a pin, which stays its space's and where it is.
    func tabRow(_ tab: Tab, active: UUID?) -> some View {
        // Its menu outermost, over the drag and drop that would otherwise
        // take the right-click.
        carriedRow(tab, active: active)
            .contextMenu { SpreadTabMenu(browser: browser, tab: tab, space: space) }
    }

    @ViewBuilder
    private func carriedRow(_ tab: Tab, active: UUID?) -> some View {
        let line = SpreadRow(tab: tab, live: tab.id == active,
                             close: tab.pin == nil ? { browser.closeFromSpread(tab.id, in: space.id) } : nil) {
            browser.openFromSpread(tab.id, in: space.id)
        }
        if tab.pin == nil, !tab.everywhere, let drop = dropOnTab(tab.id) {
            line.opacity(carriedTab == tab.id ? 0.4 : 1)
                .onDrag {
                    carry(tab.id)
                    return NSItemProvider(object: "tab:\(tab.id.uuidString)" as NSString)
                }
                .onDrop(of: [.text], delegate: drop)
        } else {
            line
        }
    }

    /// Add new Group, after the last tab or group: there to be clicked
    /// while the pointer is on the panel, its room kept when it isn't so
    /// nothing moves as it comes. A new group's name is ready to be typed,
    /// as the column's New Group's is.
    var addGroup: some View {
        Button {
            if let id = browser.addGroupInSpread(space.id) { renamingGroup = id }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 15)
                Text("Add new Group")
                    .font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(hoveringPanel ? 1 : 0)
        .allowsHitTesting(hoveringPanel)
        .animation(Motion.quick, value: hoveringPanel)
        .help("A new group, for tabs to be dragged into")
    }

    /// The space's icon and name: a click on either goes there; a
    /// double-click on the icon picks another, on the name renames it.
    private var nameButton: some View {
        HStack(spacing: 6) {
            Button { click(double: pickIcon) } label: {
                icon
                    .frame(width: 18, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Double-click to pick another icon")
            .accessibilityLabel("\(space.name)’s icon")
            .accessibilityAction(named: "Pick Icon") { pickIcon() }
            Button { click(double: rename) } label: {
                HStack(spacing: 6) {
                    Text(space.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    here
                }
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Go to \(space.name) — double-click to rename it")
            .accessibilityAction(named: "Rename") { rename() }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(hoveringName ? Palette.hover.opacity(0.6) : .clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onHover { hoveringName = $0 }
        .contextMenu { spaceActions }
    }

    /// A right-click on the panel's heading, or where it has no tab of its
    /// own: this space's, whichever space you are in.
    @ViewBuilder private var spaceActions: some View {
        Button("Rename…") { rename() }
        Button("Pick Icon…") { pickIcon() }
        Divider()
        Button("Convert “\(space.name)” to Folder…") { browser.askFolderFromSpace(space.id) }
    }

    /// A click on the heading: a double-click does `double`; a single one
    /// goes to the space, held for the double-click's time in case a second
    /// click comes and takes it back.
    private func click(double: () -> Void) {
        going?.cancel()
        going = nil
        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
            double()
        } else {
            let go = DispatchWorkItem { [browser, id = space.id] in browser.goFromSpread(to: id) }
            going = go
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: go)
        }
    }

    private func rename() {
        draft = space.name
        typing = true
    }

    /// The icons the space menu's Icon offers, under the pointer, this
    /// space's own ticked: one picked is kept as the menu keeps it.
    private func pickIcon() {
        SpaceMenu.showIcons(for: space, in: browser)
    }

    /// The name as it is typed: Return or a click elsewhere keeps it,
    /// Escape leaves the name as it was.
    private var nameField: some View {
        HStack(spacing: 6) {
            icon
            TextField("Name", text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .focused($typing)
                .onSubmit(keep)
                .onExitCommand { draft = nil }
                .onChange(of: typing) { _, now in if !now { keep() } }
                .accessibilityLabel("Space name")
            here
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder((space.tint ?? Palette.ink).opacity(0.45), lineWidth: 1))
        .onAppear { typing = true }
    }

    private var icon: some View {
        Image(systemName: space.symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(space.tint ?? Palette.ink)
    }

    @ViewBuilder private var here: some View {
        if space.id == browser.spaceID {
            Text("Here")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
    }

    /// The name typed, kept once, as Rename Space… keeps it.
    private func keep() {
        guard let typed = draft else { return }
        draft = nil
        browser.renameFromSpread(space.id, to: typed)
    }
}

/// A group's heading on a panel: a click folds or opens it, as in the column;
/// a double-click names it, as a new one is named the moment it is made.
/// Return or a click elsewhere keeps the name, Escape leaves it.
private struct SpreadGroupHeading: View {
    let group: TabGroup
    let count: Int
    /// A tab carried onto it, to go in.
    var over = false
    @Binding var renaming: UUID?
    let toggle: () -> Void
    let rename: (String) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool
    @State private var hovering = false

    private var tint: Color? {
        group.colour.flatMap { Spaces.colours.indices.contains($0) && $0 > 0 ? Spaces.colours[$0] : nil }
    }

    var body: some View {
        Group {
            if renaming == group.id {
                line {
                    TextField("Group name", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .focused($typing)
                        .onSubmit(keep)
                        .onExitCommand { renaming = nil }
                        .onChange(of: typing) { _, now in if !now { keep() } }
                        .onAppear {
                            draft = group.name
                            typing = true
                        }
                        .accessibilityLabel("Group name")
                }
                .background(Palette.ground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                Button {
                    // The first click of a double-click folds it; the second
                    // opens it again, as it was, and names it.
                    toggle()
                    if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { renaming = group.id }
                } label: {
                    line {
                        Text(group.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.ink.opacity(0.8))
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(group.collapsed ? "Open \(group.name) — double-click to rename it" : "Fold \(group.name) — double-click to rename it")
                .accessibilityLabel(group.name)
                .accessibilityValue(group.collapsed ? "Folded" : "Open")
                .accessibilityAction(named: "Rename") { renaming = group.id }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(over ? (tint ?? Palette.ink).opacity(0.14) : hovering ? Palette.hover.opacity(0.6) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder((tint ?? Palette.ink).opacity(over ? 0.6 : renaming == group.id ? 0.35 : 0), lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: group.collapsed)
    }

    private func line<Name: View>(@ViewBuilder _ name: () -> Name) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .rotationEffect(.degrees(group.collapsed ? 0 : 90))
                .foregroundStyle(tint ?? Palette.muted)
                .frame(width: 15)
            name()
            Spacer(minLength: 0)
            if group.collapsed, count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
    }

    private func keep() {
        guard renaming == group.id else { return }
        renaming = nil
        rename(draft)
    }
}

/// A heading's drop, where there is one to take.
private struct GroupDrop: ViewModifier {
    let drop: SpreadDrop?
    func body(content: Content) -> some View {
        if let drop { content.onDrop(of: [.text], delegate: drop) } else { content }
    }
}

/// A tab in a space's panel: its icon and title, as in the column.
private struct SpreadRow: View {
    @ObservedObject var tab: Tab
    let live: Bool
    /// Its cross, shown under the pointer as the column's is; nil for a pin.
    var close: (() -> Void)? = nil
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Mark(icon: tab.icon, letter: tab.monogram, size: 15)
                Text(tab.label)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                // Room for the cross, so a long title stops short of it.
                if close != nil, hovering { Color.clear.frame(width: 15) }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(live ? Palette.ground.opacity(0.85) : hovering ? Palette.hover.opacity(0.6) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The cross, as the column draws it: under the pointer only.
        .overlay(alignment: .trailing) {
            if let close, hovering {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 15, height: 15)
                        .background(Palette.ink.opacity(0.07), in: Circle())
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 1)
                .help("Close Tab")
                .accessibilityLabel("Close \(tab.label)")
                .transition(.opacity)
            }
        }
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help(tab.label)
        .accessibilityAddTraits(live ? .isSelected : [])
        .accessibilityAction(named: "Close Tab") { close?() }
    }
}

/// A tab's right-click menu on a panel: the column's (TabBar's singleMenu)
/// less what has no meaning out here — Split View, another window, and the
/// closing (the row's cross closes it; the others are the column's order).
/// Each acts on the panel's space, on screen or not: what only the column
/// can do goes there first (Browser.inColumnFromSpread).
private struct SpreadTabMenu: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let space: Space

    var body: some View {
        let id = tab.id, here = space.id
        if browser.prefs.usesTabGroups && tab.pin == nil && !tab.shy && !tab.bench {
            let groups = browser.spreadGroups(here)
            Menu("Move to Group") {
                Button("New Group") { browser.newGroupFromSpread(id, in: here) }
                if !groups.isEmpty { Divider() }
                ForEach(groups) { group in
                    Button(group.name) { browser.groupFromSpread(id, from: here, into: group.id, in: here) }
                        .disabled(tab.groupID == group.id)
                }
                if tab.groupID != nil {
                    Divider()
                    Button("Remove from Group") { browser.ungroupFromSpread(id, in: here) }
                }
            }
        }
        if tab.pin == nil {
            Button("Pin") { browser.pinFromSpread(id, in: here, listed: false) }
                .disabled(!tab.isWeb || tab.shy)
            if browser.prefs.showsPinRows {
                Button("Pin as Row") { browser.pinFromSpread(id, in: here, listed: true) }
                    .disabled(!tab.isWeb || tab.shy)
            }
        }
        if browser.showsSpaces, !tab.bench, !tab.everywhere,
           tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil {
            Menu("Move to Space") {
                ForEach(browser.spaces.filter { $0.id != here }) { other in
                    Button {
                        browser.moveFromSpread(id, from: here, to: other.id)
                    } label: {
                        Label(other.name, systemImage: other.symbol)
                    }
                }
                if browser.spaces.count > 1 { Divider() }
                Button("New Space…") {
                    browser.askForSpace { made in browser.moveFromSpread(id, from: here, to: made.id) }
                }
            }
            .help("Pages moved to a Space with different sign-ins reopen there.")
        }
        // Settings › Spaces & Pins › Send links to a space: to the panel's
        // space, which may not be the one on screen.
        if browser.prefs.usesSpaces, browser.prefs.sendsLinksToSpaces, !tab.shy, !tab.bench,
           let site = tab.address.flatMap(SpaceRoutes.site(of:)) {
            if browser.prefs.spaceRoutes.contains(SpaceRoute(site: site, space: here)) {
                Button("Stop Opening \(site) in \(space.name)") { SpaceRoutes.remove(site) }
            } else {
                Button("Always Open \(site) in \(space.name)") { SpaceRoutes.set(site, to: here) }
            }
        }
        if tab.pin == nil, !tab.bench, browser.prefs.littleLinks {
            Button("Open in Small Window") {
                browser.inColumnFromSpread(id, in: here) { browser.openInLittleWindow($0) }
            }
            .disabled(browser.isPopup || tab.shy || !tab.isWeb)
        }
        Divider()
        Button("Rename") { browser.renameTabFromSpread(id, in: here) }
        Button("Duplicate") {
            browser.inColumnFromSpread(id, in: here) { found in
                browser.select(found)
                browser.duplicate()
            }
        }
        .disabled(!tab.isWeb)
        if browser.prefs.bookmarksFromMenu {
            Button(tab.address.map(browser.bookmarks.contains) == true ? "Edit Bookmark\u{2026}" : "Bookmark This Tab") {
                // Its card hangs in the column: the panels put away for it.
                browser.closeSpacesSpread()
                browser.bookmark(tab)
            }
            .disabled(!tab.isWeb || tab.address == nil)
        }
        Button("Site Information…") {
            browser.inColumnFromSpread(id, in: here) { browser.showSiteInformation($0) }
        }
        .disabled(!Browser.offersSiteInformation(tab))
        Button("Copy Address") { browser.copyAddress(of: tab) }
            .disabled(!tab.isWeb)
        Button("Copy as Markdown Link") { browser.copyMarkdownLink(of: tab) }
            .disabled(!tab.isWeb)
        Button("Copy Clean Link") { browser.copyCleanLink(of: tab) }
            .disabled(!tab.isWeb)
        Button("Share…") { browser.share(tab, atPointer: true) }
            .disabled(!tab.isWeb || tab.address == nil)
        if browser.prefs.sitesInPanel {
            // Signed in as the space on screen is: the tab's own taken first.
            Button("Open in Side Panel") {
                browser.inColumnFromSpread(id, in: here) { browser.openInSidePanel($0) }
            }
            .disabled(!tab.isWeb || tab.shy)
        }
        Button(tab.muted ? "Unmute Tab" : "Mute Tab") { tab.toggleMute() }
        Button("Put to Sleep") { browser.sleepByHand(tab) }
            .disabled(browser.awake(because: tab, byHand: true) != nil)
    }
}
