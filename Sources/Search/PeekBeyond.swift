import Foundation

// With profiles in one window, a swipe past the window's first or last space
// goes on to another profile's space (OneWindow.swift). The map the fingers
// move along (SideBar.others) held only this window's own spaces, so while
// they moved the column beside showed nothing: the other profile's rows came
// in only once the fingers let go and its window took this one's place. With
// one space to each profile, every swipe was like that.
//
// Now that space's rows are drawn there too, as another space of this
// profile's would be: from that profile's window as it stands, if it has one
// already, or else from the space's file. Drawn only: nothing is woken or
// loaded, and the tabs read from a file have no page and go with the drawing.

/// Another profile's space beside this window's first or last one, as the
/// swipe draws it.
struct BeyondPage {
    let space: Space
    let profile: UUID
    let row: Parked
    /// Read from that profile's window, which changes as it is used: read
    /// again at the next stroke. One from a file is kept as it was read.
    let live: Bool

    /// What the drawing depends on, to draw the map again only when it changed.
    var drawn: [AnyHashable] {
        [space.id, space.colour, row.active.map(AnyHashable.init), live] + row.tabs.map { AnyHashable($0.id) }
    }
}

extension Browser {
    /// The page `step`'s way past this window's spaces (-1 before the
    /// first, 1 after the last), when another profile's space is there.
    func beyondPage(_ step: Int) -> BeyondPage? {
        guard let page = beyond[step], page.space.id == spaceBeyond(step) else { return nil }
        return page
    }

    /// The rows past this window's first and last space, read again where
    /// they could have changed, and the map drawn again if they did. Called
    /// as a stroke begins: reading a file then is a few milliseconds, before
    /// the stroke has gone the few points that tell which way it goes.
    func lookBeyond() {
        var found: [Int: BeyondPage] = [:]
        for step in [-1, 1] {
            guard let profile = profileBeyond(step) else { continue }
            let theirs = Spaces.read(profile: profile)
            guard let space = step > 0 ? theirs.first : theirs.last else { continue }
            if let window = OneWindow.siblings(of: self).first(where: { $0.profileID == profile }) {
                let row = window.spaceID == space.id
                    ? Parked(tabs: window.tabs, active: window.activeID, splits: window.splits, groups: window.tabGroups)
                    : window.parked[space.id]
                if let row {
                    found[step] = BeyondPage(space: space, profile: profile, row: row, live: true)
                    continue
                }
            }
            if let kept = beyond[step], !kept.live, kept.space.id == space.id {
                found[step] = BeyondPage(space: space, profile: profile, row: kept.row, live: false)
            } else {
                found[step] = BeyondPage(space: space, profile: profile, row: Self.drawnRow(space.id, profile: profile, prefs: prefs), live: false)
            }
        }
        let changed = [-1, 1].contains { (beyond[$0]?.drawn ?? []) != (found[$0]?.drawn ?? []) }
        beyond = found
        if changed { mapDrawn.value += 1 }
    }

    /// A space's row as its file left it, for drawing alone: its pins as
    /// pins.json has them and its tabs as its session does, in the order
    /// the column draws them. Unlike loadRow nothing here is this window's:
    /// no tab is given to it, and nothing is matched up with its own pins.
    static func drawnRow(_ space: UUID, profile: UUID, prefs: Preferences) -> Parked {
        let saved = Session.read(space: space)
        var bySaved: [Int: Tab] = [:]
        var pins: [Tab] = []
        let showing = prefs.showsSharedPins
        let shared = showing ? Pins.shared(profile) : []
        let sharedIDs = Set(shared.map(\.id))
        for def in Pins.row(own: Pins.defs(space), shared: shared, showing: showing) {
            let at = saved.tabs.firstIndex { $0.pinID == def.id }
            let entry = at.map { saved.tabs[$0] }
            let home = URL(string: def.home)
            let url = prefs.pinsGoHome ? home : entry.flatMap { URL(string: $0.url) } ?? home
            guard let url else { continue }
            let tab = Tab(space: space)
            tab.restore(url: url, title: entry?.title ?? def.title, name: def.name)
            tab.pinID = def.id
            tab.everywhere = sharedIDs.contains(def.id)
            tab.pin = def.letter
            if def.titled == true { tab.pinTitle = def.title }
            tab.listed = def.listed == true
            tab.pinFolder = def.folder
            tab.home = home
            if let at { bySaved[at] = tab }
            pins.append(tab)
        }
        let groups = saved.groups ?? []
        var loose: [Tab] = []
        for (at, entry) in saved.tabs.enumerated() where entry.pin == nil {
            guard let url = URL(string: entry.url), entry.url != "about:blank" else { continue }
            let tab = Tab(space: space)
            tab.restore(url: url, title: entry.title, name: entry.name)
            tab.groupID = groups.contains { $0.id == entry.groupID } ? entry.groupID : nil
            bySaved[at] = tab
            loose.append(tab)
        }
        let tiered = Browser.tiered(pins) + loose
        let row = prefs.pinFolders ? Browser.arrangedPins(tiered, folders: PinFolders.folders(space)) : tiered
        var splits: [TabSplit] = []
        var taken = Set<Tab.ID>()
        for pair in saved.splits {
            let members = pair.tabs.compactMap { bySaved[$0] }
            guard members.count == pair.tabs.count, members.count <= TabSplit.most,
                  !members.contains(where: { taken.contains($0.id) }) else { continue }
            let split = TabSplit(tabs: members.map(\.id), axis: pair.axis, sizes: pair.sizes,
                                 focused: pair.focused.flatMap { bySaved[$0]?.id })
            guard Browser.holds(split, in: row) else { continue }
            splits.append(split)
            taken.formUnion(split.tabs)
        }
        let active = bySaved[saved.active]?.id ?? row.first { $0.pin == nil }?.id
        return Parked(tabs: row, active: active, splits: splits, groups: saved.groups)
    }
}
