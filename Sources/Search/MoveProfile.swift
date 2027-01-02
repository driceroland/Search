import SwiftUI

// A space, or tabs, moved to another profile (ideas 2022 and 2463).
//
// A profile's sign-ins, site data, history and bookmarks are its own, and
// none of them go along: what goes is what is written down about a page (its
// address, title, name, pin, group), never the page. Nothing of a tab that
// was made in the old profile is handed over: its view holds the old store
// for good, and its history and session storage can hold sign-ins too. The
// tabs are closed here and made anew there, in the other profile's store.
//
// A moved space is a new space, with a new id, in the other profile, and the
// old one is then deleted as Delete Space deletes it. Kept under its id:
//  - its WebKit store, if it had one of its own, would bring this profile's
//    shared sign-ins (SharedSignIns) into the other profile;
//  - Sync keeps each profile's spaces in a list of its own, and another Mac
//    reads the lists one after the other, in any order. For a while the same
//    id would be in two profiles there, and an older Search deleting it from
//    the one forgets its pins for both, and syncs that back here;
//  - the first space could never go: its id is Personal's.
//
// What keeps a quit halfway harmless: everything is written there first, and
// spaces.json, which says which spaces there are, is one file put in place
// whole. Before it, the space is where it was; after it, it has moved.

extension Browser {
    /// The other profiles and their spaces, for the menus that move things
    /// there. None with a single profile, in a private window or a popup, or
    /// with spaces off.
    var spacesElsewhere: [(profile: Profile, spaces: [Space])] {
        guard showsSpaces, regularWindow, Profiles.shared.several else { return [] }
        return Profiles.shared.list.filter { $0.id != profileID }
            .map { ($0, Spaces.cached(profile: $0.id)) }
    }

    // MARK: - a space

    /// Any space but the last of its profile, which keeps one.
    func canMoveToProfile(_ id: UUID) -> Bool {
        prefs.usesSpaces && regularWindow && !retired && Profiles.shared.several && canDeleteSpace(id)
    }

    /// The space's menu › Move to Profile: what follows is said first.
    func askMove(space id: UUID, toProfile target: UUID) {
        guard canMoveToProfile(id), target != profileID,
              let space = spaces.first(where: { $0.id == id }),
              let profile = Profiles.shared.list.first(where: { $0.id == target }) else { return }
        let own = Spaces.ownsStore(id)
        let pages = Browsers.all.filter { $0.profileID == profileID && !$0.isPopup }
            .flatMap { $0.spaceID == id ? $0.tabs : $0.parked[id]?.tabs ?? [] }
        Browser.unsaved(among: pages) { [weak self] unsaved in
            Ask.sure("Move “\(space.name)” to “\(profile.name)”?",
                     detail: Browser.spaceMoveDetail(
                        from: Profiles.shared.profile(self?.profileID ?? Profile.personalID).name,
                        profile: profile.name, own: own, unsaved: unsaved,
                        iCloud: ICloudSync.shared.on && (self?.profileID == Profile.personalID),
                        folder: Sync.shared.on),
                     confirm: "Move", returnCancels: own) { [weak self] in
                self?.move(space: id, toProfile: target)
            }
        }
    }

    nonisolated static func spaceMoveDetail(from: String, profile: String, own: Bool, unsaved: Bool, iCloud: Bool, folder: Bool) -> String {
        var said = own
            ? "You'll be signed out of every site in this space: its sign-ins are erased, and that can't be undone. Its tabs, pins and history move."
            : "Its tabs and pins move and use the sign-ins of “\(profile)”, so you may need to sign in again. Your sign-ins, history and bookmarks stay in “\(from)”."
        if unsaved { said += " Text you typed in a page and didn't send may be lost." }
        // Only Personal goes to iCloud: out of it, the space is deleted there.
        if iCloud {
            said += " The space is deleted from your iPhone and other Macs: only “\(from)” syncs with iCloud."
        } else if folder {
            // Another Mac without that profile has nowhere to show it.
            said += " On your other Macs it closes, and comes back only where there is a “\(profile)” profile synced from this Mac."
        }
        return said
    }

    /// The space `id` in profile `target`, after its own spaces: its look,
    /// tabs, groups, splits, pins and folders. Answers its id there, nil
    /// when nothing moved.
    @discardableResult
    func move(space id: UUID, toProfile target: UUID) -> UUID? {
        guard canMoveToProfile(id), target != profileID,
              Profiles.shared.list.contains(where: { $0.id == target }),
              let was = Spaces.read(profile: profileID).first(where: { $0.id == id }) else { return nil }
        let own = Spaces.ownsStore(id)
        let home = homeSpaceID
        guard let next = Spaces.read(profile: profileID).first(where: { $0.id != id })?.id else { return nil }

        // No window is left on it. Its row is parked as it goes, which is
        // where it is read from below.
        let windows = Browsers.all.filter { $0.profileID == profileID && $0.regularWindow && !$0.retired }
        for window in windows where window.spaceID == id { window.enter(id == home ? next : home) }
        guard windows.allSatisfy({ $0.spaceID != id }) else { return nil }

        // 1. All of it written under the new id, which nothing shows yet.
        var made = was
        made.id = UUID()
        made.profile = target == Profile.personalID ? nil : target
        // Said outright: nil is taken for one or the other by where it is.
        made.sharesSignIns = !own
        let pins = Pins.defs(id)
        // The profile's own files first, then what other windows add.
        let files = windows.first(where: \.usesFiles)
        var row = files?.shape(of: id) ?? Session.read(space: id)
        for window in windows where window !== files { row.take(loose: window.shape(of: id)) }
        Session.write(now: true, space: made.id, row.leaving(pins: Set(pins.map(\.id))))
        PinFolders.set(made.id, PinFolders.folders(id), from: self)
        Pins.set(made.id, pins, from: self)
        let history = !own || Spaces.copyHistoryOfItsOwn(from: id, to: made.id)
        Disk.drain()
        // Read back from the files, not from memory: a full disk says nothing.
        guard history, Session.holds(made.id), Session.read(space: made.id).tabs.count == row.leaving(pins: Set(pins.map(\.id))).tabs.count,
              Pins.onDisk(made.id) == pins.map(\.id),
              PinFolders.onDisk(made.id) == PinFolders.folders(made.id).map(\.id),
              PinFolders.folders(made.id).count == PinFolders.folders(id).count else {
            forgetCopy(made.id)
            announce("“\(was.name)” couldn't be moved")
            return nil
        }

        // 2. The one write that moves it. Its profile's home goes first to a
        // space that stays, as Delete Space does, with the sign-ins it had.
        var all = Spaces.read()
        if id == home {
            // Both said outright: unsaid, which one shares the profile's
            // sign-ins goes by which is the home, and a quit before the
            // write below would sign this one out.
            let (ownNext, ownHome) = (Spaces.ownsStore(next), own)
            for at in all.indices where all[at].sharesSignIns == nil {
                if all[at].id == next { all[at].sharesSignIns = !ownNext }
                if all[at].id == id { all[at].sharesSignIns = !ownHome }
            }
            Spaces.write(all)
            Profiles.shared.rehome(profileID, to: next)
            guard Profiles.read().first(where: { $0.id == profileID })?.home == next else {
                Profiles.shared.rehome(profileID, to: home)
                forgetCopy(made.id)
                announce("“\(was.name)” couldn't be moved")
                return nil
            }
        }
        if own { Spaces.willErase(id) }
        Spaces.write(all.filter { $0.id != id } + [made])
        guard Spaces.read().contains(where: { $0.id == made.id }) else {
            if id == home { Profiles.shared.rehome(profileID, to: home) }
            Spaces.write(all)
            // Back in the list: no longer to be erased.
            Spaces.sweep()
            forgetCopy(made.id)
            announce("“\(was.name)” couldn't be moved")
            return nil
        }

        // 3. The old one goes, as Delete Space has it (deleteSpace).
        for window in windows {
            window.keepPrivateTabs(of: id)
            window.forget(space: id)
        }
        if id == Space.firstID {
            Session.write(now: true, space: id, Session.Shape(tabs: [], active: 0))
        } else {
            Session.erase(space: id, .byYou)
        }
        Pins.forget(id)
        Twins.forget(id)
        SidePanelPages.shared.forgetKept()
        if own { Spaces.erase(id) }
        // A site sent to this space is still sent to it.
        if prefs.spaceRoutes.contains(where: { $0.space == id }) {
            prefs.spaceRoutes = prefs.spaceRoutes.map { route in
                route.space == id ? SpaceRoute(site: route.site, space: made.id) : route
            }
        }
        if prefs.spaceForOtherLinks == id { prefs.spaceForOtherLinks = made.id }
        announce("Moved “\(was.name)” to \(Profiles.shared.profile(target).name)")
        return made.id
    }

    /// A space's row in this window, on screen, parked or saved. Private
    /// tabs are never in it (kept).
    private func shape(of id: UUID) -> Session.Shape {
        guard let row = parked[id] else { return readRow(id) }
        return session(row.tabs, active: row.active, groups: row.groups ?? readRow(id).groups, splits: row.splits)
    }

    /// What was written for a move that didn't happen.
    private func forgetCopy(_ id: UUID) {
        Session.erase(space: id, .byYou)
        Pins.forget(id)
        Spaces.forgetHistoryOfItsOwn(id)
    }

    /// Private tabs never change profile, and are written nowhere: those of
    /// a space on its way out stay in this window, in the space on screen.
    private func keepPrivateTabs(of id: UUID) {
        guard var row = parked[id], row.tabs.contains(where: \.shy) else { return }
        let stay = row.tabs.filter(\.shy)
        let ids = Set(stay.map(\.id))
        row.tabs.removeAll { ids.contains($0.id) }
        row.splits.removeAll { $0.tabs.contains(where: ids.contains) }
        parked[id] = row
        for tab in stay { tab.groupID = nil }
        join(stay)
    }

    // MARK: - tabs

    /// Whether a tab can go to another profile: a page that is written down
    /// (so never a private one), and not a pin every space here shows.
    func canLeaveProfile(_ tab: Tab) -> Bool {
        regularWindow && !tab.shy && !tab.everywhere && kept(tab)
            && tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
    }

    /// Tabs of the space on screen into a space of another profile, or all
    /// of a group, still a group there. Said first, always: they reopen with
    /// other sign-ins.
    func askMove(_ moving: [Tab], group: TabGroup? = nil, toSpace id: UUID, ofProfile target: UUID) {
        let going = moving.filter { tab in tabs.contains { $0 === tab } && canLeaveProfile(tab) }
        guard !going.isEmpty, target != profileID,
              let space = Spaces.known[id], space.profileID == target,
              let profile = Profiles.shared.list.first(where: { $0.id == target }) else { return }
        let from = spaceID
        let what = group.map { "“\($0.name)”" } ?? (going.count == 1 ? "Tab" : "\(going.count) Tabs")
        let it = group == nil && going.count == 1 ? "It opens" : "They open"
        Browser.unsaved(among: going) { [weak self] unsaved in
            Ask.sure("Move \(what) to “\(space.name)”?",
                     detail: "\(it) again in the “\(profile.name)” profile, with its sign-ins, so you may need to sign in again."
                        + (unsaved ? " Text typed in a page and not sent may be lost." : ""),
                     confirm: "Move") { [weak self] in
                guard let self, self.spaceID == from else { return }
                self.move(going, group: group, toSpace: id, ofProfile: target)
            }
        }
    }

    /// The move itself. Written there before anything is closed here: a quit
    /// in between leaves a tab in both, never in neither.
    @discardableResult
    func move(_ moving: [Tab], group: TabGroup? = nil, toSpace id: UUID, ofProfile target: UUID) -> Bool {
        let going = tabs.filter { tab in moving.contains { $0 === tab } && canLeaveProfile(tab) }
        guard !going.isEmpty, target != profileID, let space = Spaces.known[id], space.profileID == target else { return false }
        // Only the whole of a group goes as one.
        let (row, pins) = carried(going, group: group)
        guard row.tabs.count == going.count else { return false }
        Pins.load()
        if let there = Browsers.all.first(where: { $0.profileID == target && $0.usesFiles && !$0.retired }) {
            there.take(row, pins: pins, into: id)
        } else {
            // No window of that profile: into its files, as an import does.
            var saved = Session.read(space: id)
            let loose = row.only { $0.pin == nil }
            saved.take(loose: loose)
            let at = saved.tabs.firstIndex { $0.pin == nil } ?? saved.tabs.count
            saved.insert(row.tabs.filter { $0.pin != nil }, at: at)
            addPins(pins, to: id)
            Disk.drain()
            Session.write(now: true, space: id, saved)
        }
        Disk.drain()
        // Read back from the files: what isn't there stays open here too.
        let there = Session.read(space: id).tabs, kept = Set(there.map(\.url)), pinned = Set(Pins.onDisk(id))
        guard row.tabs.allSatisfy({ kept.contains($0.url) }), pins.allSatisfy({ pinned.contains($0.id) }) else {
            announce("Couldn't save to \(space.name): kept here too")
            return false
        }
        letGo(going)
        clearTabSelection()
        writeSession(now: true)
        announce(going.count == 1 ? "Moved to \(space.name)" : "Moved \(going.count) tabs to \(space.name)")
        return true
    }

    /// Pins after a space's own, squares before rows (Browser.tiered).
    private func addPins(_ pins: [PinDef], to space: UUID) {
        guard !pins.isEmpty else { return }
        let coming = Set(pins.map(\.id))
        let defs = Pins.defs(space).filter { !coming.contains($0.id) } + pins
        Pins.set(space, defs.filter { $0.listed != true } + defs.filter { $0.listed == true }, from: self)
    }

    /// Tabs arriving from another profile, in this window of theirs: made
    /// here, asleep, with this profile's store.
    private func take(_ row: Session.Shape, pins: [PinDef], into space: UUID) {
        var here = space == spaceID ? Parked(tabs: tabs, active: activeID, splits: splits, groups: tabGroups)
            : parked[space] ?? loadRow(space)
        for group in row.groups ?? [] where here.groups?.contains(where: { $0.id == group.id }) != true {
            here.groups = (here.groups ?? readRow(space).groups ?? []) + [group]
        }
        let made = row.tabs.filter { $0.pin == nil }.compactMap { entry -> Tab? in
            guard let url = URL(string: entry.url) else { return nil }
            let tab = Tab(space: space)
            prepare(tab)
            tab.restore(url: url, title: entry.title, name: entry.name)
            if let touched = entry.touched { tab.touch(at: min(touched, Date())) }
            tab.muted = entry.muted
            tab.groupID = entry.groupID
            return tab
        }
        if space == spaceID {
            if let groups = here.groups, groups != tabGroups { tabGroups = groups }
            join(made)
        } else {
            here.tabs += made
            if here.active == nil { here.active = made.first?.id }
            parked[space] = here
        }
        // Its pins by the list every window reads, this one's row with it.
        if !pins.isEmpty {
            addPins(pins, to: space)
            pinsChanged(in: space)
            // At the page each was on, not only the one it was pinned at.
            let now = space == spaceID ? tabs : parked[space]?.tabs ?? []
            for entry in row.tabs where entry.pin != nil {
                guard let pin = now.first(where: { $0.pinID == entry.pinID }), let url = URL(string: entry.url),
                      pin.pending ?? pin.address != url else { continue }
                pin.restore(url: url, title: entry.title, name: entry.name)
            }
        }
        if space == spaceID {
            writeSession(now: true)
        } else if let row = parked[space] {
            writeSession(now: true, space: space, row: row)
        }
    }

    /// Whether any page has something typed and not sent.
    static func unsaved(among tabs: [Tab], _ done: @escaping (Bool) -> Void) {
        var unsaved = false
        let asked = DispatchGroup()
        for tab in tabs where !tab.shy {
            asked.enter()
            tab.unsaved { if $0 { unsaved = true }; asked.leave() }
        }
        asked.notify(queue: .main) { done(unsaved) }
    }
}

extension Session.Shape {
    /// The entries `keeps` says, the one in front and the splits still whole.
    func only(_ keeps: (Session.Entry) -> Bool) -> Session.Shape {
        var places: [Int: Int] = [:]
        var left: [Session.Entry] = []
        for (index, entry) in tabs.enumerated() where keeps(entry) {
            places[index] = left.count
            left.append(entry)
        }
        let splits = splits.compactMap { split -> Session.Split? in
            let moved = split.tabs.compactMap { places[$0] }
            guard moved.count == split.tabs.count else { return nil }
            var split = split
            split.tabs = moved
            split.focused = split.focused.flatMap { places[$0] }
            return split
        }
        return Session.Shape(tabs: left, active: places[active] ?? -1, groups: groups, splits: splits)
    }

    /// As another profile takes it: of its pins only `pins`, the space's own
    /// (one every space here shows stays here), and nothing that ties a tab
    /// to this profile's windows or to a page already open.
    func leaving(pins: Set<UUID>) -> Session.Shape {
        // A tab in a small window stays there, in the profile it is open in.
        var row = only { $0.lifted == nil && ($0.pin == nil || $0.pinID.map(pins.contains) == true) }
        for index in row.tabs.indices {
            row.tabs[index].keepsake = nil
            row.tabs[index].twinID = nil
        }
        return row
    }

    /// Another row's tabs after this one's, its groups and splits with them:
    /// not its pins, which every window shares, nor a tab already here
    /// (Same tabs in every window).
    mutating func take(loose other: Session.Shape) {
        let here = Set(tabs.compactMap(\.twinID))
        let more = other.only { $0.pin == nil && $0.lifted == nil && $0.twinID.map(here.contains) != true }
        let at = tabs.count
        tabs += more.tabs
        let coming = (more.groups ?? []).filter { group in
            more.tabs.contains { $0.groupID == group.id } && groups?.contains { $0.id == group.id } != true
        }
        if !coming.isEmpty { groups = (groups ?? []) + coming }
        splits += more.splits.map { split in
            var split = split
            split.tabs = split.tabs.map { $0 + at }
            split.focused = split.focused.map { $0 + at }
            return split
        }
        // An empty row says its first tab is in front; there was none.
        if at == 0 { active = more.active }
    }

    /// Entries put in at a place, what points past it moved along.
    mutating func insert(_ entries: [Session.Entry], at index: Int) {
        guard !entries.isEmpty else { return }
        tabs.insert(contentsOf: entries, at: index)
        if active >= index { active += entries.count }
        for at in splits.indices {
            splits[at].tabs = splits[at].tabs.map { $0 >= index ? $0 + entries.count : $0 }
            splits[at].focused = splits[at].focused.map { $0 >= index ? $0 + entries.count : $0 }
        }
    }
}

/// In a Move to Space menu, after this profile's spaces: each other
/// profile's, under its name. Nothing with a single profile.
struct SpacesElsewhere: View {
    let browser: Browser
    /// The space, and its profile.
    let move: (UUID, UUID) -> Void

    var body: some View {
        ForEach(browser.spacesElsewhere, id: \.profile.id) { there in
            Section(there.profile.name) {
                ForEach(there.spaces) { space in
                    Button { move(space.id, there.profile.id) } label: {
                        Label(space.name + "…", systemImage: space.symbol)
                    }
                }
            }
        }
    }
}
