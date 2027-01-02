import Foundation

// Pinned tabs are the same in every window: pinned, unpinned, moved,
// relettered or renamed in one, so they are in the others. Each window holds
// its own tab for each pin — its own page, wherever you took it — and only
// what makes the pin a pin is shared: its letter, its name, the page it was
// pinned at, its place among the pins. Per space, as the pins always were.
// With Same tabs in every window › Move the page to the window you're
// using, a pin's page is one for every window on its space instead, and
// goes to the window it's picked in (Twins.peers, Twins.takeLivePage).
//
// pins.json holds them. The oldest window's session file keeps its pins as
// it always did, so 1.0.3 finds them there; the first launch of 1.0.4 takes
// them from there.
//
// Beside the spaces' pins, the ones every space shows first, while Settings ›
// Tabs › Pins in every space is on: Arc's favourites, above every space.
// pins.json keeps them under "shared", which 1.0.4 reads as no space and
// passes over; another profile's (see Profiles.swift) under "shared:<id>".

struct PinDef: Codable, Equatable {
    var id: UUID
    var letter: String
    /// The page it was pinned at (see Browser.goHome).
    var home: String
    var title: String
    var name: String?
    /// A row, not a square (see Tab.listed). Nil rather than false, so a
    /// pins file with no rows in it is written as it always was.
    var listed: Bool? = nil
    /// The folder among the pinned rows that holds it (see PinFolders.swift),
    /// nil at the top of them. Written only when it is in one, so the file
    /// is unchanged for anyone with no folders.
    var folder: UUID? = nil
    /// The Split View it was pinned in, with the other pins that share it
    /// (see Browser.pin). Written only for those, so the file is
    /// unchanged for anyone who never pins one.
    var pair: UUID? = nil
    /// The title is the pin's own (Tab.pinTitle): kept wherever the pin
    /// goes, never the title of the last page it showed, as every pin's
    /// was until idea 937. Nil for a pin written before, whose title is
    /// taken once more from its pinned page, then kept.
    var titled: Bool? = nil
    /// The pinned Split View's layout, its pages stacked as well as side by
    /// side (TabSplit.lanes), on its first pin only and only for those: a
    /// row of pages is drawn from the pins alone, as it always was. One kept
    /// in every space has it however its pages lie, its sizes with it, for
    /// every space to make it from (#2663).
    var shape: PairShape? = nil
}

/// A pinned split's layout (see TabSplit): the way its lanes go, how many
/// pages each holds, and their shares.
struct PairShape: Codable, Equatable {
    var axis: TabSplit.Axis
    var lanes: [Int]
    var sizes: [Double]
    var across: [Double]
}

@MainActor
enum Pins {
    /// Pins by space, in their order.
    private(set) static var bySpace: [UUID: [PinDef]] = [:]
    /// The pins every space of a profile shows before its own (see
    /// Browser.reconcilePins), by profile.
    private static var sharedBy: [UUID: [PinDef]] = [:]
    private static var loaded = false

    /// A space's pins changed in one window; the others follow.
    static let changed = Notification.Name("SearchPinsChanged")

    /// Where pins.json keeps the shared pins, beside the spaces' ids.
    nonisolated static let sharedKey = "shared"

    private static var file: URL { Store.file("pins.json") }

    static func defs(_ space: UUID) -> [PinDef] {
        load()
        return bySpace[space] ?? []
    }

    /// The pins pins.json itself says a space has: what a launch would find.
    static func onDisk(_ space: UUID) -> [UUID] {
        ((try? Data(contentsOf: file)).flatMap(decode)?.bySpace[space] ?? []).map(\.id)
    }

    /// The pins every space of a profile shows, in their order.
    static func shared(_ profile: UUID) -> [PinDef] {
        load()
        return sharedBy[profile] ?? []
    }

    /// Read once. Before there is a pins.json, the pins are the oldest
    /// window's, from its session files — every space's.
    static func load() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: file), let saved = decode(data) {
            bySpace = saved.bySpace
            sharedBy = sharedLists(data)
            return
        }
        // A pins.json that is there but doesn't read, or one gone while
        // copies of it are kept (idea 1458): rebuilt from the session files,
        // it lost every folder, pair and shared pin, and was written over
        // the one that didn't read. Set aside, and the newest copy that
        // reads brought back instead.
        if FileManager.default.fileExists(atPath: file.path) || !Backups.copies(of: file.lastPathComponent).isEmpty,
           let data = Store.recover(file, reads: { decode($0) != nil }), let saved = decode(data) {
            bySpace = saved.bySpace
            sharedBy = sharedLists(data)
            return
        }
        for space in Spaces.read() {
            let defs = Session.read(space: space.id).tabs.compactMap { entry -> PinDef? in
                guard let letter = entry.pin else { return nil }
                return PinDef(id: entry.pinID ?? UUID(), letter: letter, home: entry.home ?? entry.url,
                              title: entry.title, name: entry.name)
            }
            if !defs.isEmpty { bySpace[space.id] = defs }
        }
        save()
    }

    /// A window's pins for a space, as they now are: kept, written, and
    /// passed to the other windows when they differ from what was there.
    static func set(_ space: UUID, _ defs: [PinDef], from browser: Browser) {
        load()
        let old = bySpace[space] ?? []
        guard old != defs else { return }
        bySpace[space] = defs.isEmpty ? nil : defs
        // Unpinning, moving to another space, or becoming a square can
        // remove an anchor without a row drag.
        let folders = PinFolders.folders(space)
        if folders.contains(where: { $0.afterPin != nil }) {
            let removed = Set(old.lazy.filter { $0.listed == true }.map(\.id))
                .subtracting(defs.lazy.filter { $0.listed == true }.map(\.id))
            if !removed.isEmpty {
                PinFolders.set(space, PinTree.leaving(removed, in: old, folders: folders), from: browser)
            }
        }
        save()
        NotificationCenter.default.post(name: changed, object: browser, userInfo: ["space": space])
    }

    /// The shared pins as they now are, passed to the other windows, which
    /// take them into every space they hold. True when they changed.
    @discardableResult
    static func setShared(_ defs: [PinDef], from browser: Browser) -> Bool {
        load()
        let profile = browser.profileID
        guard (sharedBy[profile] ?? []) != defs else { return false }
        sharedBy[profile] = defs.isEmpty ? nil : defs
        save()
        NotificationCenter.default.post(name: changed, object: browser, userInfo: ["shared": true, "profile": profile])
        return true
    }

    /// Pins as another Mac left them (see Sync.swift): each of `spaces`
    /// given its list and the profile its shared one, and every window
    /// told of what changed, as when another window changes them.
    static func adopt(_ defs: [UUID: [PinDef]], in spaces: [UUID], shared: [PinDef], profile: UUID) {
        load()
        var changed: [UUID] = []
        for space in spaces where (bySpace[space] ?? []) != (defs[space] ?? []) {
            bySpace[space] = defs[space].flatMap { $0.isEmpty ? nil : $0 }
            changed.append(space)
        }
        let sharedChanged = (sharedBy[profile] ?? []) != shared
        if sharedChanged { sharedBy[profile] = shared.isEmpty ? nil : shared }
        guard !changed.isEmpty || sharedChanged else { return }
        save()
        for space in changed {
            NotificationCenter.default.post(name: Pins.changed, object: nil, userInfo: ["space": space])
        }
        if sharedChanged {
            NotificationCenter.default.post(name: Pins.changed, object: nil, userInfo: ["shared": true, "profile": profile])
        }
    }

    /// A profile deleted: the pins its spaces all showed go with it.
    static func forgetShared(of profile: UUID) {
        load()
        guard sharedBy.removeValue(forKey: profile) != nil else { return }
        save()
    }

    /// A space deleted: its pins go with it.
    static func forget(_ space: UUID) {
        PinFolders.forget(space)
        guard bySpace.removeValue(forKey: space) != nil else { return }
        save()
    }

    private static func save() {
        let bySpace = bySpace, all = sharedBy
        Disk.write(file) {
            encode(bySpace: bySpace, shared: all[Profile.personalID] ?? [],
                   others: all.filter { $0.key != Profile.personalID })
        }
    }

    // MARK: - the two lists, worked out

    /// A space's own pin, shown by every space from now on: at the end of
    /// the shared ones.
    nonisolated static func share(_ id: UUID, own: [PinDef], shared: [PinDef]) -> (own: [PinDef], shared: [PinDef]) {
        guard var pin = own.first(where: { $0.id == id }) else { return (own, shared) }
        // Folders are a space's own: a pin every space shows is in none.
        pin.folder = nil
        return (own.filter { $0.id != id }, shared + [pin])
    }

    /// A shared pin kept by one space only: first among its own.
    nonisolated static func unshare(_ id: UUID, own: [PinDef], shared: [PinDef]) -> (own: [PinDef], shared: [PinDef]) {
        guard let pin = shared.first(where: { $0.id == id }) else { return (own, shared) }
        return ([pin] + own, shared.filter { $0.id != id })
    }

    /// A row's pins, as the row has them, into the space's own and the
    /// shared ones, each in the row's order.
    nonisolated static func split(_ defs: [PinDef], shared ids: Set<UUID>) -> (own: [PinDef], shared: [PinDef]) {
        (defs.filter { !ids.contains($0.id) }, defs.filter { ids.contains($0.id) })
    }

    /// What a space's row holds: the shared pins, then its own, while the
    /// shared ones show; its own alone otherwise.
    nonisolated static func row(own: [PinDef], shared: [PinDef], showing: Bool) -> [PinDef] {
        guard showing else { return own }
        let sharedIDs = Set(shared.map(\.id))
        return shared + own.filter { !sharedIDs.contains($0.id) }
    }

    /// What a row's shared pins say the shared list now is: nothing while
    /// they don't show, and nothing from a row that holds none — a row not
    /// yet given them, the switch just turned on, must not wipe them.
    /// Taking the last one out goes through unpin and keepHere, which set
    /// the list themselves.
    nonisolated static func sharedToWrite(_ rowShared: [PinDef], showing: Bool) -> [PinDef]? {
        showing && !rowShared.isEmpty ? rowShared : nil
    }

    nonisolated static func decode(_ data: Data) -> (bySpace: [UUID: [PinDef]], shared: [PinDef])? {
        guard let saved = try? JSONDecoder().decode([String: [PinDef]].self, from: data) else { return nil }
        var bySpace: [UUID: [PinDef]] = [:]
        for (key, defs) in saved {
            if let space = UUID(uuidString: key) { bySpace[space] = defs }
        }
        return (bySpace, saved[sharedKey] ?? [])
    }

    /// Every profile's shared pins, Personal's under "shared".
    nonisolated static func sharedLists(_ data: Data) -> [UUID: [PinDef]] {
        guard let saved = try? JSONDecoder().decode([String: [PinDef]].self, from: data) else { return [:] }
        var out: [UUID: [PinDef]] = [:]
        for (key, defs) in saved where !defs.isEmpty {
            if key == sharedKey { out[Profile.personalID] = defs }
            else if key.hasPrefix(sharedKey + ":"), let id = UUID(uuidString: String(key.dropFirst(sharedKey.count + 1))) { out[id] = defs }
        }
        return out
    }

    /// No shared pins, no "shared" key: the file stays what it was for
    /// anyone who never turns them on.
    nonisolated static func encode(bySpace: [UUID: [PinDef]], shared: [PinDef], others: [UUID: [PinDef]] = [:]) -> Data? {
        var out: [String: [PinDef]] = [:]
        for (space, defs) in bySpace { out[space.uuidString] = defs }
        if !shared.isEmpty { out[sharedKey] = shared }
        for (profile, defs) in others where !defs.isEmpty { out[sharedKey + ":" + profile.uuidString] = defs }
        return try? JSONEncoder().encode(out)
    }
}
