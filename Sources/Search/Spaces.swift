import SwiftUI
import WebKit

// Spaces: separate sets of tabs in the one window, each with its own
// cookies and sign-ins, and a downloads folder of its own if you like.
//
// Off unless turned on in Settings › Tabs. Until then there is one space,
// the first, and nothing about it shows: its tabs are the session there
// has always been and its sites use the store there has always been, so
// turning spaces on signs nobody out.
//
// A space's sites live in its profile's WebKit store, or one of its own
// made by identifier; history and bookmarks are its profile's (see
// Profiles.swift). Passwords and settings are shared by every space.
// Extensions can be kept separate by profile. Switching swaps the row of tabs:
// the ones left behind are parked, still playing, and they sleep
// after half an hour as any tab does, pins included unless their site may
// send notifications (Sleep.swift). ⌃1–⌃9 switch, as in Arc.

struct Space: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    /// Which of `Spaces.colours` its icon wears, so a glance at the dot
    /// says which space this is. 0 is none, the grey every space had: the
    /// field dates from before icons, and every list from then reads 0.
    var colour: Int
    /// Its icon, one of `Spaces.icons`.
    var icon: String?
    /// Signed in wherever the first space is — the same cookies and
    /// sign-ins, only the tabs its own — rather than a store of its own.
    /// Chosen when it is made, and changed from its menu; nil, for a space
    /// from before the choice, is a store of its own.
    var sharesSignIns: Bool?
    /// Where this space's downloads go; nil for the folder in Settings.
    var downloads: String?
    /// The profile it belongs to (see Profiles.swift); nil for Personal,
    /// which every space from before profiles is in.
    var profile: UUID?
    /// Two or three colours in place of the one (see SpaceGradient.swift);
    /// nil, as every space from before has, for the colour alone. Its
    /// colour is kept beside it, and comes back when it is removed.
    var gradient: SpaceGradient? = nil
    /// How strongly its colour or gradient washes the chrome (see
    /// SpaceStrength); nil, as every space from before has, for Subtle.
    var strength: SpaceStrength? = nil
    /// Whether its bookmarks and pins are folded away under its heading
    /// (SpaceHeading); nil, as every space from before has, for open. Kept
    /// on this Mac, never synced: each Mac folds its own column.
    var collapsed: Bool? = nil

    var profileID: UUID { profile ?? Profile.personalID }

    /// The first space: the session and the store there were before spaces.
    static let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
    var isFirst: Bool { id == Space.firstID }
    static func first() -> Space { Space(id: firstID, name: "Personal", colour: 0) }

    /// The icon it shows: its own, or a house for the first and a
    /// briefcase for any other that has none yet.
    var symbol: String { icon.flatMap { Spaces.icons.contains($0) ? $0 : nil } ?? (isFirst ? "house" : "briefcase") }

    /// Its colour, or nil for none — an index out of range from a newer
    /// Search included. With a gradient, the gradient's first colour.
    var tint: Color? {
        if let gradient, gradient.usable { return gradient.lead }
        return colour > 0 && Spaces.colours.indices.contains(colour) ? Spaces.colours[colour] : nil
    }
}

enum Spaces {
    /// A handful, picked to read on the light ground and the dark one
    /// alike. The first stands for none and is never drawn.
    static let colours: [Color] = [
        Color(red: 0.45, green: 0.47, blue: 0.52), // none
        Color(red: 0.26, green: 0.52, blue: 0.96), // blue
        Color(red: 0.20, green: 0.66, blue: 0.45), // green
        Color(red: 0.96, green: 0.62, blue: 0.20), // orange
        Color(red: 0.90, green: 0.33, blue: 0.40), // red
        Color(red: 0.62, green: 0.40, blue: 0.90), // violet
    ]
    static let colourNames = ["None", "Blue", "Green", "Orange", "Red", "Violet"]

    /// How much of a space's colour the chrome behind the tabs wears: the
    /// column, the strip, the bookmarks bar and the ground around the page's
    /// card, never the page. Faint, as Arc's space themes are: enough to
    /// tell at the edge of the eye which space this is, not so much that a
    /// tab's grey or a title's ink reads any differently. The dark ground
    /// swallows more of a colour, so it takes a little more.
    static let washLight = 0.07
    static let washDark = 0.11

    /// The wash for colour COLOUR, or nil for none: no colour, or an index
    /// out of range from a newer Search. Nil draws nothing at all, so a
    /// space without a colour looks exactly as every space did before.
    static func wash(_ colour: Int?, dark: Bool) -> Double? {
        guard let colour, colour > 0, colours.indices.contains(colour) else { return nil }
        return dark ? washDark : washLight
    }

    /// Colour COLOUR as STRENGTH washes with it (SpaceStrength.tone): the
    /// colour itself at Subtle, so that wash is exactly as it always was.
    static func toned(_ colour: Int, _ strength: SpaceStrength, dark: Bool) -> Color {
        guard strength != .subtle, colours.indices.contains(colour),
              let c = NSColor(colours[colour]).usingColorSpace(.sRGB) else { return colours.indices.contains(colour) ? colours[colour] : .clear }
        let (r, g, b) = strength.tone(OKLab(r: c.redComponent, g: c.greenComponent, b: c.blueComponent), dark: dark).srgb
        return Color(.sRGB, red: r, green: g, blue: b)
    }

    /// The icons a space can wear: Apple's own symbols, drawn in one weight
    /// and one grey, grouped as work, thinking, leisure and life.
    static let icons = [
        "briefcase", "building.2", "desktopcomputer", "laptopcomputer", "chevron.left.forwardslash.chevron.right", "terminal",
        "sparkles", "brain.head.profile", "lightbulb", "gamecontroller", "beach.umbrella", "cup.and.saucer",
        "music.note", "film", "paintpalette", "camera", "house", "book",
        "graduationcap", "cart", "airplane", "dumbbell", "leaf", "heart",
    ]
    static let iconNames = [
        "Work", "Office", "Desktop", "Laptop", "Code", "Terminal",
        "AI", "Thinking", "Ideas", "Games", "Leisure", "Café",
        "Music", "Film", "Art", "Photos", "Home", "Reading",
        "Studies", "Shopping", "Travel", "Sport", "Nature", "Personal",
    ]

    private static var file: URL { Store.file("spaces.json") }

    /// Every space of every profile, in the order the user arranged them —
    /// made on the spot if there is no list yet. The first space is the
    /// profile's home, not necessarily the leftmost one: it can be moved.
    static func read() -> [Space] {
        let saved = saved()
        guard !saved.isEmpty else { return [Space.first()] }
        var foundHome = false
        var spaces = saved.compactMap { space -> Space? in
            var space = space
            if space.isFirst {
                // Keep the old reader's repair of a damaged list, without
                // moving the first home entry away from its chosen place.
                guard !foundHome else { return nil }
                foundHome = true
                space.profile = nil
            }
            return space
        }
        // The first space is the store and session there were before
        // spaces. A file without it still has to leave that home reachable,
        // once the profile's other spaces are restored — unless it was
        // deleted, and Personal's home is another space of the list now.
        let home = home(of: Profile.personalID)
        if !spaces.contains(where: \.isFirst), home == Space.firstID || !spaces.contains(where: { $0.id == home }) {
            spaces.insert(Space.first(), at: 0)
        }
        if keepsOrder(in: saved) { return spaces }
        return spaces.filter(\.isFirst) + spaces.filter { !$0.isFirst }
    }

    /// One profile's spaces in their saved order: what a window of that
    /// profile shows, and all it shows.
    static func read(profile: UUID) -> [Space] {
        let saved = saved()
        let mine = read().filter { $0.profileID == profile }
        guard !keepsOrder(in: saved) else { return mine }
        let home = home(of: profile, or: mine.first?.id)
        return mine.filter { $0.id == home } + mine.filter { $0.id != home }
    }

    /// read(profile:) as it last came back, until the list is next written:
    /// for the row of every profile's spaces (Browser.buttonSpaces), drawn
    /// far more often than the file changes.
    @MainActor private static var readByProfile: [UUID: [Space]] = [:]

    @MainActor static func cached(profile: UUID) -> [Space] {
        if let list = readByProfile[profile] { return list }
        let list = read(profile: profile)
        readByProfile[profile] = list
        return list
    }

    /// A profile made, deleted or given another home: its spaces may come
    /// in another order, with nothing written to the list itself.
    @MainActor static func forgetCached() { readByProfile = [:] }

    /// spaces.json as it is. One that is there but doesn't read is not no
    /// spaces (idea 1458): read as none, every space but the first was gone
    /// from every window, the next write of the list made that so for
    /// good, and sync carried it to every device. It is set aside and the
    /// newest copy kept that reads (Backups) put back in its place.
    private static func saved() -> [Space] {
        guard let data = Store.bytes(of: file) else { return [] }
        if let list = try? JSONDecoder().decode([Space].self, from: data) { return list }
        let kept = Store.recover(file) { (try? JSONDecoder().decode([Space].self, from: $0)) != nil }
        return kept.flatMap { try? JSONDecoder().decode([Space].self, from: $0) } ?? []
    }

    /// Whether a spaces.json carries the user's order. A move made now marks
    /// it. A move made by an older Search is also recognised: within each
    /// profile's block, its home away from the front could only have been
    /// written by that move. Older untouched files still read home first.
    private static func keepsOrder(in spaces: [Space]) -> Bool {
        if Store.settings.bool(forKey: "spaces.orderKept") { return true }
        for profile in Set(spaces.map(\.profileID)) {
            let block = spaces.filter { $0.profileID == profile }
            guard let first = block.first else { continue }
            let home = home(of: profile, or: first.id)
            if first.id != home { return true }
        }
        return false
    }

    /// A profile's home as profiles.json has it: for Personal the first
    /// space, unless that was deleted (see Browser.deleteSpace).
    static func home(of profile: UUID, or other: UUID? = nil) -> UUID {
        Profiles.read().first { $0.id == profile }?.home
            ?? (profile == Profile.personalID ? Space.firstID : other ?? Space.firstID)
    }

    /// The whole list, every profile's spaces.
    static func write(_ spaces: [Space]) {
        guard let data = try? JSONEncoder().encode(spaces) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        Backups.before(replacing: file, with: data.count)
        if (try? data.write(to: file, options: .atomic)) != nil { Backups.wrote(file, data) }
        MainActor.assumeIsolated {
            known = Dictionary(spaces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            readByProfile = [:]
        }
        // Every window's list follows (see Browser.init).
        NotificationCenter.default.post(name: changed, object: spaces)
    }

    /// One profile's spaces as a window now has them, in their order: the
    /// other profiles' are kept as the file has them.
    static func write(_ spaces: [Space], profile: UUID) {
        let mine = spaces.map { space -> Space in
            var space = space
            space.profile = profile == Profile.personalID ? nil : profile
            return space
        }
        write(read().filter { $0.profileID != profile } + mine)
    }

    /// The list of spaces changed, in one window or another.
    static let changed = Notification.Name("SearchSpacesChanged")

    /// The space new tabs are made in: the one on screen.
    @MainActor static var current = Space.firstID

    /// Each space's store, made once: WebKit shares processes between views
    /// that ask for the same store object.
    @MainActor private static var stores: [UUID: WKWebsiteDataStore] = [:]
    /// Every space of every profile by its id, as the file last had them:
    /// which profile each is in, and whether it shares that profile's store.
    @MainActor static var known: [UUID: Space] = Dictionary(read().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    /// The profile a space is in: Personal for one that isn't known.
    @MainActor static func profile(of id: UUID) -> UUID { known[id]?.profileID ?? Profile.personalID }

    /// The store a space's tabs use: its profile's — Personal's being the
    /// store there always was — for the first space of each profile and any
    /// space made signed in with the others; a store of its own otherwise.
    @MainActor static func store(for id: UUID) -> WKWebsiteDataStore {
        guard ownsStore(id) else { return Profiles.store(profile(of: id)) }
        return storeOfItsOwn(id)
    }

    /// The store a signed-out space keeps, made once: the same one comes
    /// back if the space is signed out again after being signed in.
    @MainActor static func storeOfItsOwn(_ id: UUID) -> WKWebsiteDataStore {
        if let made = stores[id] { return made }
        let made = WKWebsiteDataStore(forIdentifier: id)
        if Store.keepsSignIns { Store.followSignIns(made) } else { Store.followCookies(made) }
        BrowserProxy.shared.attach(made, profile: profile(of: id))
        stores[id] = made
        return made
    }

    /// A space signed back in with the others: what it kept alone is gone,
    /// its cookies, sign-ins, storage and caches emptied, and the store kept
    /// for a later sign-out rather than removed — WebKit won't remove one
    /// this run may still hold. Downloads that used it go, as Delete's do.
    @MainActor static func wipeStoreOfItsOwn(_ id: UUID) {
        let store = storeOfItsOwn(id)
        SessionCookies.forget(identifier: id)
        SharedSignIns.forget(identifier: id)
        Browsers.all.first?.forgetDownloads(of: store)
        let everything = WKWebsiteDataStore.allWebsiteDataTypes()
        store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
        }
    }

    /// Whether a space is signed out of the others, with a store of its own:
    /// any but the first space of a profile and the ones made signed in with
    /// it. A space that became the home when the first was deleted keeps the
    /// store it had: one of its own is marked so (sharesSignIns false).
    @MainActor static func ownsStore(_ id: UUID) -> Bool {
        let space = known[id]
        let profile = space?.profileID ?? Profile.personalID
        return !(id == Space.firstID || space?.sharesSignIns == true
            || (profile != Profile.personalID && Profiles.shared.profile(profile).home == id && space?.sharesSignIns == nil))
    }

    /// The space whose own store this is, if it is one.
    @MainActor static func owner(of store: WKWebsiteDataStore) -> UUID? {
        stores.first { $0.value === store }?.key
    }

    /// The stores of a profile's spaces signed out of the others, made so
    /// far: the ones a shared site's cookies are copied into. A store never
    /// opened this run isn't made here; it is seeded when its first page
    /// loads (SharedSignIns.beforeLoad).
    @MainActor static func ownStores(of profile: UUID) -> [(id: UUID, store: WKWebsiteDataStore)] {
        stores.compactMap { id, store in
            guard known[id]?.profileID == profile, ownsStore(id) else { return nil }
            return (id, store)
        }
    }

    @MainActor private static var histories: [UUID: History] = [:]

    /// Where a space's pages are remembered: its profile's history, or for
    /// a space signed out of the others, a history of its own, so what is
    /// visited there never comes up in another space's suggestions (#758).
    @MainActor static func history(for id: UUID) -> History {
        guard ownsStore(id) else { return Profiles.history(profile(of: id)) }
        if let made = histories[id] { return made }
        let made = History(file: historyFile(id))
        histories[id] = made
        return made
    }

    /// Once, the first launch since 1.0.16 gave each signed-out space a
    /// history of its own (#1166): what its profile's history held, copied
    /// into each signed-out space there is now. Before, every space saw it
    /// all, and since, those spaces started empty (#1325). Only the shared
    /// history is copied, into them: what a signed-out space visited alone
    /// never goes anywhere else. Spaces made after this start empty.
    @MainActor static func seedHistories() {
        guard !Store.settings.bool(forKey: "history.spacesSeeded") else { return }
        Store.settings.set(true, forKey: "history.spacesSeeded")
        for space in read() where ownsStore(space.id) {
            history(for: space.id).takeAll(from: Profiles.history(space.profileID))
        }
    }

    /// Every history a profile's spaces write to: its own, then each
    /// signed-out space's.
    @MainActor static func histories(of profile: UUID) -> [History] {
        [Profiles.history(profile)] + read(profile: profile).filter { ownsStore($0.id) }.map { history(for: $0.id) }
    }

    /// Quitting: every space's own history made so far, written now.
    @MainActor static func flushHistories() {
        for history in histories.values { history.flush() }
    }

    private static func historyFile(_ id: UUID) -> String { "history-space-\(id.uuidString).json" }

    /// The shared store and every space's own made so far. Not a private
    /// tab's: each has a store of its own, out of this list on purpose, so
    /// tracking prevention stays on there whatever the switch says.
    @MainActor static var everyStore: [WKWebsiteDataStore] {
        [Store.websites] + Profiles.madeStores + stores.values
    }

    /// The stores one profile's tabs use: its own and its spaces' own.
    @MainActor static func stores(of profile: UUID) -> [WKWebsiteDataStore] {
        var found: [WKWebsiteDataStore] = [Profiles.store(profile)]
        for space in read(profile: profile) {
            let store = store(for: space.id)
            if !found.contains(where: { $0 === store }) { found.append(store) }
        }
        return found
    }

    /// A space's store and everything in it, gone. What it holds — cookies,
    /// sign-ins, storage, caches — is emptied at once. The store itself
    /// WebKit won't remove while this run still holds on to it, however
    /// closed its tabs, so it is written down and removed at the next
    /// launch if the tries in between don't manage.
    @MainActor static func erase(_ id: UUID) {
        guard id != Space.firstID else { return }
        // And once more a moment later, for what its closing tabs were
        // still writing — the cache of the page on screen, for one.
        let store = store(for: id)
        // The space's downloads would have kept its store, and asked with
        // its cookies again: they go with it.
        stores[id] = nil
        eraseStore(store, id: id)
        // Its history goes with its cookies, opened this run or not.
        forgetHistoryOfItsOwn(id)
    }

    /// A space signed back in with the others, or deleted: the history it
    /// kept alone is emptied and its file removed, so what was visited
    /// signed out never comes up again.
    @MainActor static func forgetHistoryOfItsOwn(_ id: UUID) {
        if let history = histories.removeValue(forKey: id) {
            history.retire()
        } else {
            Disk.remove(Store.file(historyFile(id)))
        }
    }

    /// The history a signed-out space keeps alone, for the same space under
    /// the id it has in another profile (MoveProfile.swift): the file, as it
    /// now is, before anything there reads it.
    /// False when there is one and it couldn't be copied.
    @MainActor static func copyHistoryOfItsOwn(from id: UUID, to other: UUID) -> Bool {
        histories[id]?.flush()
        Disk.drain()
        let from = Store.file(historyFile(id))
        guard FileManager.default.fileExists(atPath: from.path) else { return true }
        return (try? FileManager.default.copyItem(at: from, to: Store.file(historyFile(other)))) != nil
    }

    /// A space about to go, said before the write that takes it out of the
    /// list: a quit right after that write still has what it kept alone
    /// erased, at the next launch. One still in the list then stays (sweep).
    @MainActor static func willErase(_ id: UUID) {
        let pending = Set(Store.settings.stringArray(forKey: "spaces.erasing") ?? []).union([id.uuidString])
        Store.settings.set(pending.sorted(), forKey: "spaces.erasing")
    }

    /// At launch, for a run that ended between the two: a deleted space's
    /// saved session cookies, history, tabs and pins, then its store.
    @MainActor static func finishErasing() {
        for id in (Store.settings.stringArray(forKey: "spaces.erasing") ?? []).compactMap(UUID.init) where known[id] == nil {
            SessionCookies.forget(identifier: id)
            forgetHistoryOfItsOwn(id)
            Session.erase(space: id, .byYou)
            Pins.forget(id)
        }
        sweep()
    }

    /// A store made by identifier, emptied now and removed once WebKit lets
    /// it go: a space's own, or a profile's (see Profiles.delete).
    /// `store`: nil for one never opened this run, removed by its id alone.
    @MainActor static func eraseStore(_ store: WKWebsiteDataStore?, id: UUID) {
        // The side panel's website kept behind may be signed in there: it
        // would hold the store, and could write to it again. Here for a
        // space deleted on another Mac too, with no window showing it.
        SidePanelPages.shared.forgetKept()
        // Its saved session cookies, by id: the store may never have been opened.
        SessionCookies.forget(identifier: id)
        SharedSignIns.forget(identifier: id)
        if let store {
            guard store !== Store.websites else { return }
            Browsers.all.first?.forgetDownloads(of: store)
            let everything = WKWebsiteDataStore.allWebsiteDataTypes()
            store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                store.removeData(ofTypes: everything, modifiedSince: .distantPast) {}
            }
        }
        willErase(id)
        sweep()
        for delay in [3.0, 15.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { sweep() }
        }
    }

    /// Every store of a deleted space that is still there, tried again.
    @MainActor static func sweep() {
        var pending = Store.settings.stringArray(forKey: "spaces.erasing") ?? []
        // Never a space that is there: one whose move didn't happen, or that
        // another Mac brought back.
        let back = pending.filter { UUID(uuidString: $0).map { known[$0] != nil } == true }
        if !back.isEmpty {
            pending.removeAll(where: back.contains)
            Store.settings.set(pending, forKey: "spaces.erasing")
        }
        guard !pending.isEmpty else { return }
        // WebKit's removal answers on its main run loop, which only its own
        // objects set up: asked first thing in a run — a deleted profile's
        // store never opened, or what the last run left at launch — it
        // crashed the app (EXC_BAD_ACCESS in RunLoop::dispatch). A store
        // kept in memory only sets it up, and writes nothing.
        _ = WKWebsiteDataStore.nonPersistent()
        for text in pending {
            guard let id = UUID(uuidString: text) else { continue }
            Task { @MainActor in
                do { try await WKWebsiteDataStore.remove(forIdentifier: id) } catch {
                    // Gone already is as good as removed; anything else is
                    // tried again later.
                    let left = await WKWebsiteDataStore.allDataStoreIdentifiers
                    guard !left.contains(id) else { return }
                }
                let now = (Store.settings.stringArray(forKey: "spaces.erasing") ?? []).filter { $0 != text }
                Store.settings.set(now, forKey: "spaces.erasing")
            }
        }
    }
}

/// A space's row of tabs while another space is on screen.
struct Parked {
    var tabs: [Tab]
    var active: Tab.ID? { didSet { inferredSelection = false } }
    var splits: [TabSplit] = []
    /// Its groups, as its file has them: kept here so that writing the row,
    /// or coming back to the space, doesn't read and decode the file again
    /// on the main thread. Nil when unknown, for the file to say.
    var groups: [TabGroup]? = nil

    /// An empty session preloaded before its first visit has no user selection.
    private(set) var inferredSelection = false

    @MainActor mutating func setEmptySessionSelection(reusingPins: Bool) {
        active = reusingPins ? nil : (tabs.first { $0.pin == nil } ?? tabs.first)?.id
        inferredSelection = true
    }

    mutating func replaceTab(at index: Int, with tab: Tab) {
        let old = tabs[index].id
        tabs[index] = tab
        if active == old {
            let inferred = inferredSelection
            active = tab.id
            inferredSelection = inferred
        }
        for i in splits.indices where splits[i].contains(old) {
            splits[i].replace(old, with: tab.id)
        }
    }

    /// The row as it is drawn while it passes during a swipe between spaces,
    /// the same way it is drawn on screen: each group under its heading,
    /// folded or not as it was left — a folded one shows only the tab in
    /// front, if that is in it — then the loose tabs. Drawn flat, every tab
    /// in a folded group came out for the length of the swipe and went back
    /// in as the space landed. A pair's other half isn't a row of its own.
    @MainActor func drawn(groupsOn: Bool, splitView: Bool) -> (groups: [DrawnGroup], loose: [Tab]) {
        let stands: (Tab) -> Bool = { tab in
            !splitView || !splits.contains { $0.tabs.contains(tab.id) && $0.left != tab.id }
        }
        let front = splits.first { pair in active.map(pair.tabs.contains) ?? false }?.left ?? active
        let kept = groupsOn ? (groups ?? []) : []
        // One walk of the row, each tab into its group or among the loose:
        // walked once for each group, a long row in many groups was walked
        // a dozen times every time the map was drawn.
        let keptIDs = Set(kept.map(\.id))
        var members: [UUID: [Tab]] = [:]
        var loose: [Tab] = []
        for tab in tabs where tab.pin == nil && stands(tab) {
            if tab.id == active, tab.isFloatingPlaceholder, !splits.contains(where: { $0.contains(tab.id) }) { continue }
            if let id = tab.groupID, keptIDs.contains(id) {
                members[id, default: []].append(tab)
            } else {
                loose.append(tab)
            }
        }
        var shown: [DrawnGroup] = []
        for group in kept {
            // A group lasts as long as its tabs (see removeEmptyGroup).
            guard let inside = members[group.id], !inside.isEmpty else { continue }
            shown.append(DrawnGroup(group: group, tabs: group.collapsed ? inside.filter { $0.id == front } : inside))
        }
        return (shown, loose)
    }

    /// One group of a row drawn off screen, and the tabs it shows.
    struct DrawnGroup: Identifiable {
        let group: TabGroup
        let tabs: [Tab]
        var id: UUID { group.id }
    }
}

extension Browser {
    var space: Space { spaces.first { $0.id == spaceID } ?? spaces[0] }

    /// What the chrome is washed with (see Spaces.wash): the space on
    /// screen's colour or gradient, so it follows a swipe, ⌃1–⌃9 and the
    /// profile shown. None with spaces off, and while a new one is being
    /// made, as the dot has.
    var wash: SpaceLook? {
        showsSpaces && !makingSpace ? washSpace.look : nil
    }

    /// A space painted Bold: the column, the tab bar and the bookmarks bar
    /// on its colour take Greys.bold, not just the column's own greys.
    var boldGround: Bool { wash != nil && washStrength == .bold && !glassy }

    /// How strongly the wash is drawn: the space on screen's strength.
    var washStrength: SpaceStrength { wash == nil ? .subtle : washSpace.washStrength }

    /// The space the wash is of: the one a click is taking you to, already,
    /// or the one on screen. Waiting for the switch itself, the old colour
    /// stayed through the slide and the pause after it.
    /// Another profile's space too, on the way to it (SpaceSwipe.leave).
    var washSpace: Space {
        spaceHeading.flatMap { id in
            spaces.first { $0.id == id } ?? beyond.values.first { $0.space.id == id }?.space ?? Spaces.known[id]
        } ?? space
    }

    /// The wash's colour, when it is one of the colours rather than a gradient.
    var washColour: Int? {
        if case .colour(let colour)? = wash { return colour }
        return nil
    }

    /// Every tab of the spaces not on screen, for the sleep timer.
    var parkedTabs: [Tab] { parked.values.flatMap(\.tabs) }

    /// Where a download lands: the space's folder, else the profile's, else
    /// the one in Settings.
    var downloadsFolder: URL {
        if prefs.usesSpaces, let path = space.downloads { return URL(fileURLWithPath: path) }
        return profileDownloads
    }

    /// The profile's own folder, or Settings' (Personal's).
    var profileDownloads: URL {
        Profiles.shared.profile(profileID).downloads.map { URL(fileURLWithPath: $0) } ?? prefs.downloads
    }

    /// ⌃1–⌃9, and the menu on the space's dot. With profiles in one window,
    /// a space of another profile brings that profile's window into this
    /// one's place (see OneWindow.swift), its rows gliding in from the side
    /// `arriving` says.
    func switchSpace(to id: UUID, arriving step: Int? = nil) {
        // Here now, or somewhere else after all: the wash goes by spaceID again.
        if spaceHeading != nil { spaceHeading = nil }
        guard showsSpaces else { return }
        if merges, !spaces.contains(where: { $0.id == id }), Spaces.known[id] != nil {
            Browsers.join(space: id, from: self, arriving: step)
            // Gone to another profile's window, this one stays on screen
            // until that one is drawn — a moment, more for a window made
            // anew — its rows where they went: in the colour of where it
            // went, not, for that moment, back in its own. Until it comes
            // back (Browsers.join).
            if Browsers.front !== self {
                spaceHeading = id
                mixWash(spaceSwipe)
            }
            return
        }
        enter(id)
    }

    func enter(_ id: UUID) {
        // The private window has no spaces to go to (see showsSpaces).
        guard !privateWindow, let to = spaces.firstIndex(where: { $0.id == id }) else { return }
        // Which way the icon at the foot turns over: the way the spaces lie.
        // The card for a new space lies past the last one.
        let here = makingSpace ? spaces.count : (spaces.firstIndex { $0.id == spaceID } ?? 0)
        if to != here { spaceStep = to > here ? 1 : -1 }
        // Going to a space from the card puts it away, as Escape does.
        if makingSpace {
            cancelSpaceCreation()
            makingSpace = false
        }
        guard id != spaceID else { return }
        // A peek that stays with its tab belongs to a tab on this space. The
        // next space doesn't keep that page, or the ones waiting on other
        // tabs here, running out of sight.
        closeAllPeeks()
        cancelTabEdit()
        let reusePins = prefs.reusesSharedPins
        if reusePins, parked[id] == nil { parked[id] = loadRow(id) }
        if reusePins, sharesPinPages(in: spaceID) { sharedPinOwner = spaceID }
        let livePins = reusablePins(for: parked[id]?.tabs ?? [], in: id)
        let returningVideo = parked[id].map { row in
            guard let active = row.active else { return false }
            let visible = prefs.splitView ? row.splits.first { $0.contains(active) }?.tabs ?? [active] : [active]
            return visible.contains { member in
                let pin = row.tabs.first { $0.id == member }?.pinID
                let live = pin.flatMap { livePins[$0]?.tab }
                let arriving = live?.id ?? member
                return arriving == floating || arriving == pictured || (live != nil && arriving == activeID)
            }
        } ?? false
        if !returningVideo { leavingSpace() }
        // Off the main thread: the row is parked in memory just below, and
        // quitting writes whatever is still waiting (Disk.drain). Written at
        // once, a long row held the switch until it was on disk.
        writeSession()
        for tab in tabs where visibleTabIDs.contains(tab.id) { tab.touch() }

        // The row on screen is parked as it is, sound and all: music or a
        // stream keeps playing in the space you left, as it does in a tab
        // you left. ⌘⇧M, or its speaker, stops it.
        parked[spaceID] = Parked(tabs: tabs, active: activeID, splits: splits, groups: tabGroups)
        // Exchange row entries so only one row owns the running page. Both
        // spaces remember which pin was selected under its local tab ID.
        if !livePins.isEmpty, var destination = parked[id] {
            exchangePins(into: &destination, using: livePins)
            parked[id] = destination
        }
        if reusePins, sharesPinPages(in: id) { sharedPinOwner = id }
        // Its loose rows, for the space coming in (see rowKey).
        let leaving = looseRow

        spaceID = id
        sitePanelFollowsSpace()
        // A space kept in memory has its groups with it; one that isn't is
        // read whole just below (restoreSession), groups included.
        tabGroups = parked[id]?.groups ?? []
        // The space new pages are made in, when this is the window in front;
        // and the one to come back to, when this is the oldest window.
        if Browsers.front === self || Browsers.front == nil { Spaces.current = id }
        // The oldest window's space is the one the app comes back to; each
        // profile's last space, the one a window of it opens at.
        if Browsers.primary === self { Store.settings.set(id.uuidString, forKey: "space.current") }
        Store.settings.set(id.uuidString, forKey: "space.current.\(profileID.uuidString)")
        if let back = parked.removeValue(forKey: id), !back.tabs.isEmpty {
            // Nothing in front there (a fresh start, see Session.startFresh):
            // an empty tab beside its pins, as at launch, not the first pin.
            // One that has gone from the row falls to its first tab that isn't a pin.
            let front = back.active.map { active in
                back.tabs.contains { $0.id == active } ? active : (back.tabs.first { $0.pin == nil } ?? back.tabs[0]).id
            }
            showRow(back.tabs, active: front, splits: back.splits, blank: true)
            for tab in tabs where visibleTabIDs.contains(tab.id) {
                if !tab.wake() { tab.revive() }
            }
            // The page now, as a tab switch does (see PaneStage.show(now:)),
            // rather than after the whole column has been built again.
            if activeSplit == nil, let active, let window { PaneStage.stages.object(forKey: window)?.show(now: active) }
        } else {
            showRow([], active: nil)
            restoreSession()
        }
        handOverRowKeys(leaving)
        returnSpaceVideo()
        // The space's pin in front, in a window that leaves them out: the
        // tab it left there instead (see Pinless.swift).
        leaveHiddenPin()
        resetAddressField()
        // A row read from its file just now may hold tabs whose time ran out
        // while it wasn't in memory (see Closing.swift).
        closeLeftAlone()
        // The pages that came along are this row's now, and its file still
        // has the tabs they took the place of: written, a moment from now,
        // so that a crash before the next change doesn't bring a pin back
        // at the page this space last had for it.
        if !livePins.isEmpty { writeSessionSoon() }
        askFocus()
        // Beside the space's icon when the tabs are on screen (SpaceDot);
        // folded away, or with the icon up beside the helm, at the bottom.
        // With a button per space there is no dot to say it: at the bottom.
        if !arrivedQuietly(at: id), prefs.showsSpaceButtons || folded && !peeking
            || SideBar.doorsUp(prefs, width: prefs.columnWidth, lightsAway: lightsAway, spaces: SpaceButtons.count(prefs, spaces)) {
            announce(space.name)
        }
    }

    /// The key a loose row of the column is drawn under: the tab's own, kept
    /// with it as it moves, so a tab opened, closed or carried among the
    /// others moves as it always has — until another space comes in, whose
    /// tabs are given the rows of the one going, place by place
    /// (handOverRowKeys). Drawn under their own ids, every row of the space
    /// going was taken down and every row of the one coming was built anew,
    /// 2 ms a row, close to half a second for a space of 200 tabs; given
    /// the same rows, each is only told its new tab.
    func rowKey(_ tab: Tab) -> Int {
        if let key = rowKeys[tab.id] { return key }
        lastRowKey += 1
        rowKeys[tab.id] = lastRowKey
        return lastRowKey
    }

    /// The tabs the column draws loose, out of any group (SideBar.looseTabs).
    var looseRow: [Tab] {
        guard prefs.usesTabGroups else { return displayedTabs.filter { $0.pin == nil } }
        let loose = tabs(in: nil)
        let off = hiddenRowIDs
        guard !off.isEmpty else { return loose }
        return loose.filter { !off.contains($0.id) }
    }

    /// The rows of `leaving`, the loose tabs of the space gone, for the
    /// loose tabs now on screen, in their order; past its end, each tab its
    /// own key, or a new one where that key went to one of the others. Only
    /// this row's tabs keep one.
    private func handOverRowKeys(_ leaving: [Tab]) {
        let handed = leaving.map(rowKey)
        var kept: [Tab.ID: Int] = [:]
        var taken = Set(handed)
        for (index, tab) in looseRow.enumerated() {
            if index < handed.count {
                kept[tab.id] = handed[index]
                continue
            }
            var key = rowKeys[tab.id] ?? 0
            if key == 0 || taken.contains(key) {
                lastRowKey += 1
                key = lastRowKey
            }
            taken.insert(key)
            kept[tab.id] = key
        }
        rowKeys = kept
    }

    /// Every other space's row, made ahead of time, so the column can show
    /// the next space beside this one while two fingers bring it in.
    /// Gradually, one space a turn of the run loop, the next ones first, so
    /// a launch with many spaces never holds the window still for all of them.
    func preloadSpaces(gradually: Bool = false) {
        guard gradually else {
            for space in spaces where space.id != spaceID && parked[space.id] == nil {
                parked[space.id] = loadRow(space.id)
            }
            return
        }
        guard prefs.usesSpaces, !retired else { return }
        let at = spaces.firstIndex { $0.id == spaceID } ?? 0
        let next = spaces.indices
            .filter { spaces[$0].id != spaceID && parked[spaces[$0].id] == nil }
            .min { abs($0 - at) < abs($1 - at) }
        guard let next else {
            // All in memory now: the sweep at launch saw only this row.
            closeLeftAlone()
            // And the other profiles' spaces past either end (PeekBeyond),
            // for the first stroke not to read them as it sets off.
            lookBeyond()
            return
        }
        parked[spaces[next].id] = loadRow(spaces[next].id)
        DispatchQueue.main.async { [weak self] in self?.preloadSpaces(gradually: true) }
    }

    /// The Nth space: of this window's profile, or with profiles in one
    /// window of every profile's, counted through in the menu's order.
    func switchSpace(index: Int) {
        let list = everySpace
        guard list.indices.contains(index) else { return }
        goToSpace(list[index].id)
    }

    /// Next Space and Previous Space (Settings › Shortcuts): the space
    /// after or before the one on screen, in the menu's order, every
    /// profile's with profiles in one window. Stops at the ends, as the
    /// swipe does (idea 761), or past the last the first when Wrap spaces
    /// at the ends is on (spacesWrap).
    func stepSpace(_ step: Int) {
        guard showsSpaces else { return }
        let list = everySpace
        let shown = spaceComing ?? spaceID
        guard let here = list.firstIndex(where: { $0.id == shown }) else { return }
        if spacesWrap, list.count > 1 {
            goToSpace(list[(here + step % list.count + list.count) % list.count].id, step: step)
        } else {
            switchSpace(index: here + step)
        }
    }

    /// ⌃1–⌃9 and the space's menu: the space's page in front at once, its
    /// rows sliding in, and the column taking it once they stand still
    /// (SpaceSwipe.bring). Taken at once, the column's whole row was made
    /// over before the rows could move, and the slide began late, with a
    /// jolt. Anything else, with Reduce Motion, or in a hidden window (whose
    /// frames are never drawn, so the bench's), the space at once. Another
    /// profile's space, with profiles in one window: its window in this
    /// one's place at once, and its rows gliding in as a swipe's do
    /// (SpaceSwipe.arrive).
    /// `step`: the way it comes in, when not the way the spaces' order says
    /// (Next Space from the last to the first).
    func goToSpace(_ id: UUID, step forced: Int? = nil) {
        // A switch to another profile one turn away (ColumnCarry): nothing
        // else this turn, this profile's spaces included.
        guard ColumnCarry.pending == nil else { return }
        let shown = spaceComing ?? spaceID
        let glides = !Motion.reduced && (!NSApp.isHidden || SpaceSwipe.glidesHidden)
        guard showsSpaces, id != shown, !makingSpace, glides,
              let to = spaces.firstIndex(where: { $0.id == id }),
              let here = spaces.firstIndex(where: { $0.id == shown })
        else {
            // The switch under a picture still to come (ColumnCarry.afterTurn).
            SpaceSwipe.shared.land(self)
            let list = glides ? everySpace : []
            let from = list.firstIndex { $0.id == shown }, target = list.firstIndex { $0.id == id }
            let step = forced ?? from.flatMap { from in target.map { $0 > from ? 1 : -1 } }
            // Another profile's, in full screen: this column slides out on
            // Core Animation, and the switch comes a turn later, under it.
            // Only where switchSpace joins it: never rows parked for no switch.
            if let step, merges, !spaces.contains(where: { $0.id == id }), Spaces.known[id] != nil,
               ColumnCarry.start(self, step: step, speed: nil) {
                ColumnCarry.afterTurn(self) { SpaceSwipe.switchProfile(self, to: id, arriving: step) }
                return
            }
            switchSpace(to: id, arriving: step)
            return
        }
        SpaceSwipe.shared.bring(self, id, step: forced ?? (to > here ? 1 : -1))
    }

    private typealias SharedPinSources = [UUID: (space: UUID, tab: Tab)]

    private func exchangePins(into destination: inout Parked, using sources: SharedPinSources) {
        for index in destination.tabs.indices {
            let placeholder = destination.tabs[index]
            guard let pin = placeholder.pinID, let live = sources[pin],
                  var source = parked[live.space],
                  let slot = source.tabs.firstIndex(where: { $0 === live.tab }) else { continue }
            source.replaceTab(at: slot, with: placeholder)
            destination.replaceTab(at: index, with: live.tab)
            parked[live.space] = source
            putDown(placeholder)
        }
    }

    /// One page a pin while the same tab is used across spaces. A space that
    /// had the pin's page open before that was turned on gives it up for the
    /// one coming in: left awake it changed rows with that one at every
    /// switch, never on screen again and, playing sound, never asleep either.
    /// Its history stays, for the day the setting is turned off.
    private func putDown(_ displaced: Tab) {
        guard displaced.built != nil, !displaced.asleep else { return }
        if floating == displaced.id { land(covering: false) }
        if pictured == displaced.id { unpicture() }
        displaced.sleep(picture: nil)
    }

    /// Turning reuse on while a player is already running in a parked
    /// space makes it available in the current row on the next click.
    func sharedPinReuseChanged() {
        guard regularWindow, !retired else { return }
        let reuse = prefs.reusesSharedPins
        for (id, row) in parked where row.inferredSelection {
            parked[id]?.setEmptySessionSelection(reusingPins: reuse)
        }
        claimSharedPins()
    }

    /// Who holds the shared pages, asked afresh: the space on screen, taking
    /// any page already open in a parked row. When the same tab is turned on
    /// or off, and when the shared pins themselves come or go (Spaces, or
    /// Pins in every space, switched): whoever held them before may hold
    /// none now, and left recorded, a swipe to that space woke its own tab
    /// for the pin only for the one coming in to put it down.
    func claimSharedPins() {
        // A window of your tabs: the private window has no pins to hold.
        guard regularWindow, !retired else { return }
        sharedPinOwner = nil
        guard prefs.reusesSharedPins else { return }
        let sources = reusablePins(for: tabs, in: spaceID)
        if sharesPinPages(in: spaceID) { sharedPinOwner = spaceID }
        guard !sources.isEmpty else { return }
        var row = Parked(tabs: tabs, active: activeID, splits: splits)
        exchangePins(into: &row, using: sources)
        showRow(row.tabs, active: row.active, splits: row.splits)
    }

    func sharesPinPages(in space: UUID) -> Bool {
        Spaces.profile(of: space) == profileID && !Spaces.ownsStore(space)
    }

    private func pinStoresMatch(_ source: Tab, _ destination: Tab) -> Bool {
        if source.store === destination.store { return true }
        // A pin can cross between an extension and a website. Its live
        // tab then uses a different configuration from the other row's pin.
        let profileStore = Profiles.store(profileID)
        func usesExpectedStore(_ tab: Tab) -> Bool {
            if tab.store === profileStore { return true }
            guard let url = tab.pending ?? tab.pageAddress,
                  let configuration = Browser.extensionConfiguration(for: url, profileID: profileID) else { return false }
            return configuration.websiteDataStore === tab.store
        }
        return usesExpectedStore(source) && usesExpectedStore(destination)
    }

    /// Resolve the recorded owner directly, including its sleeping pins. During
    /// deletion the space can have been removed from the list before its row.
    /// Never a sleeping pin for a row that has the pin's page open: something
    /// loaded it there while the row was parked (an extension, a script), and
    /// the page that is running is the one to keep. That row holds it from
    /// then on, and it goes on with you from there.
    private func ownedPins(in owner: UUID, matching incoming: [UUID: Tab]) -> SharedPinSources {
        guard sharesPinPages(in: owner) || Spaces.known[owner] == nil else { return [:] }
        if owner != spaceID, parked[owner] == nil, spaces.contains(where: { $0.id == owner }) {
            parked[owner] = loadRow(owner)
        }
        var found: SharedPinSources = [:]
        for tab in (owner == spaceID ? tabs : parked[owner]?.tabs ?? []) where tab.everywhere {
            guard let pin = tab.pinID, let target = incoming[pin], pinStoresMatch(tab, target),
                  tab.built != nil || target.built == nil else { continue }
            found[pin] = (owner, tab)
        }
        return found
    }

    private func sharedPinsByID(_ row: [Tab]) -> [UUID: Tab] {
        var pins: [UUID: Tab] = [:]
        for tab in row where tab.everywhere {
            if let id = tab.pinID { pins[id] = tab }
        }
        return pins
    }

    /// Live pages from this window that can take the place of an incoming
    /// shared pin. A detour through a space with separate cookies can leave
    /// the live page in a parked row. Compare the actual WebKit stores.
    private func reusablePins(for destination: [Tab], in id: UUID) -> SharedPinSources {
        guard prefs.reusesSharedPins, sharedPinOwner != id,
              sharesPinPages(in: id) else { return [:] }
        let incoming = sharedPinsByID(destination)
        guard !incoming.isEmpty else { return [:] }
        var found = sharedPinOwner.map { ownedPins(in: $0, matching: incoming) } ?? [:]
        if id != spaceID, spaceID != sharedPinOwner, sharesPinPages(in: spaceID) {
            for tab in tabs where tab.everywhere && tab.built != nil {
                if let pin = tab.pinID, let target = incoming[pin], pinStoresMatch(tab, target) {
                    found[pin] = (spaceID, tab)
                }
            }
        }
        guard found.count < incoming.count else { return found }
        // Turning reuse on can find several independent documents for a pin.
        // Fill only sleeping, unclaimed slots, taking the most recent page.
        let unclaimed = incoming.filter { found[$0.key] == nil && $0.value.built == nil }
        for (space, row) in parked where space != id && space != sharedPinOwner && sharesPinPages(in: space) {
            for tab in row.tabs where tab.everywhere && tab.built != nil {
                guard let pin = tab.pinID, let target = unclaimed[pin], pinStoresMatch(tab, target) else { continue }
                if let previous = found[pin], previous.tab.touched >= tab.touched { continue }
                found[pin] = (space, tab)
            }
        }
        return found
    }

    /// A parked row as it is drawn while it passes during a swipe between
    /// spaces (SideBar.mapPage, TabBar.page): with the same tab used across
    /// spaces, each pin every space shows as the page that will come in with
    /// the space, in front if the row's own tab for it was. Drawn as parked,
    /// the pin was the tab standing in for it until the space was taken:
    /// asleep, so its icon dimmed and its count gone, both back as it landed.
    /// Only for the drawing: the rows keep their tabs until enter exchanges
    /// them, and nothing is woken.
    func arrivingRow(_ id: UUID) -> Parked {
        guard var row = parked[id] else { return Parked(tabs: [], active: nil) }
        // Nothing in front: the blank tab it will open on (frontBlank).
        if row.active == nil {
            let blank = blankAhead(id)
            row.tabs.append(blank)
            row.active = blank.id
        }
        // Only from rows in memory: asked for the pages of one that isn't,
        // reusablePins reads it from its file, and nothing is read for a
        // drawing. That row has no page open to draw.
        if let owner = sharedPinOwner, owner != spaceID, parked[owner] == nil { return row }
        let live = reusablePins(for: row.tabs, in: id)
        for index in row.tabs.indices {
            guard let pin = row.tabs[index].pinID, let coming = live[pin]?.tab,
                  coming !== row.tabs[index] else { continue }
            row.replaceTab(at: index, with: coming)
        }
        return row
    }

    /// Space `id`'s blank tab, the same one each time it is drawn.
    func blankAhead(_ id: UUID) -> Tab {
        if let tab = blanksAhead[id] { return tab }
        let tab = Tab(configuration: Web.configuration(space: id))
        blanksAhead[id] = tab
        return tab
    }

    /// The page in front of space `id`, put on the stage now (pageAhead),
    /// before the column has taken the space: woken if it sleeps, as the
    /// space would wake it. Not a pair of Split View: that one comes with
    /// the space.
    func showAhead(_ id: UUID) {
        // Its row as its rows are drawn on the way in: the same page for a
        // pin every space shows. No row, nothing in front.
        let row = id == spaceID ? nil : arrivingRow(id)
        let front = row.flatMap { row in
            row.active.flatMap { active in row.tabs.first { $0.id == active } } ?? row.tabs.first { $0.pin == nil }
        }
        // Keep the field on a reversal, or between two empty New Tabs.
        // A draft and an empty field look different, so fade between them.
        let emptyField = active?.isBlank == true && activeSplit == nil && typed.isEmpty
            && !editingInline && !summoning && siteChip == nil
        if id == spaceID || (front?.isBlank == true && emptyField) {
            setPageAhead(nil)
            return
        }
        guard let row, let front, !(prefs.splitView && row.splits.contains { $0.contains(front.id) }) else {
            // A split arrives with its row. Drop any preview we passed on the way.
            if pageAhead != nil { setPageAhead(nil) }
            return
        }
        if !front.wake() { front.revive() }
        setPageAhead(front)
    }

    private func setPageAhead(_ front: Tab?) {
        let previous = pageAhead ?? active
        pageAhead = front
        guard let next = front ?? active else { return }
        // Back to a pair: the stage alone would put one of its pages up by
        // itself. The pair and its address are drawn together instead.
        if front == nil, activeSplit != nil {
            blankFade = nil
            if previous !== next { aheadDrawn.value += 1 }
            return
        }
        let stage = window.flatMap { PaneStage.stages.object(forKey: $0) }
        stage?.show(now: next, fading: true)
        // Only defer drawing an internal page on the way in. A swipe
        // past Settings can already have put the next page on stage.
        guard stage?.immersedID == nil, activeSplit == nil, let previous, previous !== next,
              next.isWeb || next.isBlank else { return }
        // Even with the address line off, a floating field follows its page.
        if previous.isWeb && next.isWeb && !prefs.addressLine && !editing { return }
        if previous.isBlank && next.isBlank && previous !== active && next !== active { return }
        let coming = spaceComing
        let ticket = next.isBlank ? UUID() : nil
        blankFade = ticket
        withAnimation(Motion.reduced ? nil : .easeOut(duration: Motion.spaceFade), completionCriteria: .removed) {
            aheadDrawn.value += 1
        } completion: { [weak self] in
            // Only the active tab can take the keys. Don't leave New Tab
            // showing a placeholder for the column's usual pause.
            guard let self, let ticket, self.blankFade == ticket else { return }
            self.blankFade = nil
            guard let coming, self.spaceComing == coming, self.prefs.sidebar,
                  self.pageAhead?.isBlank == true,
                  !SpaceSwipe.shared.fingersHold(self) else { return }
            SpaceSwipe.shared.land(self)
        }
    }

    /// Where space `index` lies in the map (SideBar.others), in pages from
    /// the one at `at`: in the spaces' order, but for one on its way in from
    /// further along (⌃1–⌃9), drawn where comingSlot says, and the one that
    /// lies there out of the way.
    func mapSlot(_ index: Int, from at: Int) -> Int {
        let gap = mapGap(index, from: at)
        guard let coming = spaceComing, let from = spaces.firstIndex(where: { $0.id == coming }),
              !naturalSlot(comingSlot, of: from, from: at) else { return gap }
        if index == from { return comingSlot }
        return gap == comingSlot ? 1000 : gap
    }

    /// The spaces go round: past the last the first, before the first the
    /// last — only with Wrap spaces at the ends on. Not past another
    /// profile's spaces, with profiles in one window, nor while the card
    /// for a new space is up or on its way.
    var spacesWrap: Bool {
        prefs.wrapSpaces && spaces.count > 1 && !makingSpace && !cardComing
            && profileBeyond(-1) == nil && profileBeyond(1) == nil
    }

    /// Pages from `at` to space `index` in the map: in the spaces' order,
    /// or going round the short way while they wrap.
    func mapGap(_ index: Int, from at: Int) -> Int {
        Self.ringGap(index - at, count: spaces.count, wraps: spacesWrap)
    }

    /// `gap` pages along `count` spaces, the short way round when they
    /// wrap: between -count/2 and count/2, the far side of an even count
    /// counted forward (with two spaces, the other is the next one).
    nonisolated static func ringGap(_ gap: Int, count: Int, wraps: Bool) -> Int {
        guard wraps, count > 1 else { return gap }
        let ahead = (gap % count + count) % count
        return ahead > count / 2 ? ahead - count : ahead
    }

    /// Space `index` drawn `slot` pages from `at` is where the map puts it
    /// anyway: with two spaces going round, the other is on both sides
    /// (SideBar.others draws it twice).
    func naturalSlot(_ slot: Int, of index: Int, from at: Int) -> Bool {
        let gap = mapGap(index, from: at)
        return slot == gap || (spaces.count == 2 && spacesWrap && slot == -gap)
    }

    /// The space a step from `at`, going round while the spaces wrap.
    func spaceIndex(_ at: Int, step: Int) -> Int {
        guard spacesWrap else { return at + step }
        return ((at + step) % spaces.count + spaces.count) % spaces.count
    }

    /// The icon a new space gets unless told: the first no space wears yet.
    var freeIcon: String {
        let used = Set(spaces.map(\.symbol))
        return Spaces.icons.first { !used.contains($0) } ?? "briefcase"
    }

    /// A new space — signed in where the others are, or starting afresh with
    /// its own cookies and sign-ins. By default it starts empty and on screen.
    func addSpace(named name: String, icon: String? = nil, sharesSignIns: Bool = true) {
        // Taken before the card goes: leaving it forgets what was waiting
        // for an ordinary space (Browser.makingSpace).
        let after = afterSpaceCreated
        afterSpaceCreated = nil
        makingSpace = false
        let made = Space(id: UUID(), name: name, colour: 0, icon: icon ?? freeIcon, sharesSignIns: sharesSignIns,
                         profile: profileID == Profile.personalID ? nil : profileID)
        // The profile's first space is its home, not its permanent leftmost
        // position. A newly made space belongs at the right-hand end, even
        // after the home has been moved away from the start.
        spaces.append(made)
        Spaces.write(spaces, profile: profileID)
        if let after {
            after(made)
        } else {
            switchSpace(to: made.id)
        }
    }

    /// Dragged to another place among the dots. ⌃1–⌃9 follow the order.
    func moveSpace(_ id: UUID, to index: Int) {
        guard let from = spaces.firstIndex(where: { $0.id == id }), spaces.indices.contains(index), from != index else { return }
        spaces.move(fromOffsets: IndexSet(integer: from), toOffset: index > from ? index + 1 : index)
        Store.settings.set(true, forKey: "spaces.orderKept")
        Spaces.write(spaces, profile: profileID)
    }

    /// "New Space…": the card for a new space, in the column or the bar.
    func askForSpace(then onCreated: ((Space) -> Void)? = nil) {
        // With every space side by side the column is under the panels, and
        // the card would come in out of sight: the panels put away first, then
        // the card slid in once the column is back.
        if spacesSpread {
            closeSpacesSpread()
            let gone = Motion.reduced ? 0
                : SpacesSpread.slideTime(spaces.count, going: true) + SpacesSpread.drop * SpacesSpread.goingPace + 0.35
            DispatchQueue.main.asyncAfter(deadline: .now() + gone) { [weak self] in
                guard let self, !self.spacesSpread else { return }
                self.askForSpace(then: onCreated)
            }
            return
        }
        afterSpaceCreated = onCreated
        // In place, where the next space would come in, in the column or the
        // bar alike; a question only while the tabs are folded out of sight.
        if !folded || peeking {
            let here = spaces.firstIndex { $0.id == spaceID } ?? 0
            SpaceSwipe.shared.start(for: self)
            SpaceSwipe.shared.slide(self, to: spaces.count, from: here)
        } else {
            Ask.newSpace(
                folder: spaceFromFolder?.title,
                then: { name, shared in self.addSpace(named: name, sharesSignIns: shared) },
                cancelled: { self.cancelSpaceCreation() }
            )
        }
    }

    func cancelSpaceCreation() {
        afterSpaceCreated = nil
        spaceFromFolder = nil
    }

    func renameSpace(_ id: UUID, to name: String) {
        guard let at = spaces.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        spaces[at].name = name
        Spaces.write(spaces, profile: profileID)
    }

    func setSpaceIcon(_ id: UUID, to icon: String) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[at].icon = icon
        Spaces.write(spaces, profile: profileID)
    }

    func setSpaceColour(_ id: UUID, to colour: Int) {
        guard let at = spaces.firstIndex(where: { $0.id == id }), Spaces.colours.indices.contains(colour) else { return }
        spaces[at].colour = colour
        // A colour picked is the colour wanted: the gradient goes.
        spaces[at].gradient = nil
        Spaces.write(spaces, profile: profileID)
    }

    /// The space's gradient, or none to go back to its colour. One that
    /// can't be drawn (fewer than two colours) is none.
    func setSpaceGradient(_ id: UUID, to gradient: SpaceGradient?) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        let gradient = gradient.flatMap { $0.usable ? $0 : nil }
        guard spaces[at].gradient != gradient else { return }
        spaces[at].gradient = gradient
        Spaces.write(spaces, profile: profileID)
    }

    /// How strongly the space's colour or gradient washes the chrome.
    /// Subtle is kept as none, so the space reads and writes as before.
    func setSpaceStrength(_ id: UUID, to strength: SpaceStrength) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        let kept: SpaceStrength? = strength == .subtle ? nil : strength
        guard spaces[at].strength != kept else { return }
        spaces[at].strength = kept
        Spaces.write(spaces, profile: profileID)
    }

    /// Whether the space has its bookmarks and pins folded under its
    /// heading: none asked for, as every space from before has, is open.
    func isSpaceCollapsed(_ id: UUID) -> Bool {
        spaces.first { $0.id == id }?.collapsed == true
    }

    /// Folds the space's bookmarks and pins under its heading, or opens
    /// them again. Opening puts the field back to nil, so an open space
    /// writes as it always did.
    func toggleSpaceCollapsed(_ id: UUID) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[at].collapsed = spaces[at].collapsed == true ? nil : true
        Spaces.write(spaces, profile: profileID)
    }

    func setSpaceDownloads(_ id: UUID, to folder: URL?) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[at].downloads = folder?.path
        Spaces.write(spaces, profile: profileID)
    }

    /// The space's sign-ins, changed from its menu. A store is bound to a
    /// page when its view is made, so every tab the space has open, in this
    /// window, another one or a small window, is made again with the other
    /// store and opens the same page there. The first space keeps the store
    /// Search had before spaces: it is never changed.
    func setSpaceSignIns(_ id: UUID, to shared: Bool) {
        guard id != Space.firstID,
              let at = spaces.firstIndex(where: { $0.id == id }),
              Spaces.ownsStore(id) != !shared
        else { return }
        spaces[at].sharesSignIns = shared
        Spaces.write(spaces, profile: profileID)
        for window in Browsers.all where window.profileID == profileID {
            if window.spaceID == id {
                // The tabs on screen come back at once; the others wait,
                // as a sleeping tab does, with the page to open kept.
                window.closeAllPeeks()
                if let floating = window.floating, window.tabs.contains(where: { $0.id == floating }) { window.land() }
                let visible = window.visibleTabIDs
                for tab in window.tabs where tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil {
                    tab.rehome(in: id, includingBench: true)
                    if visible.contains(tab.id), !tab.wake() { tab.revive() }
                }
                if window.activeSplit == nil, let active = window.active, let nsWindow = window.window {
                    PaneStage.stages.object(forKey: nsWindow)?.show(now: active)
                }
                window.reloadSitePanel()
            }
            if let row = window.parked[id] {
                for tab in row.tabs where tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil {
                    tab.rehome(in: id, includingBench: true)
                }
            }
        }
        LittleWindow.rehome(in: id)
        SidePanelPages.shared.forgetKept()
        guard shared else { return }
        // Signed in where the others are, nothing of its own is left behind:
        // its cookies and sign-ins go, and the history it kept alone.
        Spaces.wipeStoreOfItsOwn(id)
        Spaces.forgetHistoryOfItsOwn(id)
    }

    /// Sign-ins chosen from the space's menu, after saying what follows:
    /// its tabs reopen, and what it kept alone goes when it joins the
    /// others. The first space stays signed in, with the store Search had
    /// before spaces.
    func askSpaceSignIns(_ id: UUID, to shared: Bool) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        if id == Space.firstID, !shared {
            Ask.tell("“\(space.name)” Stays Signed In",
                     detail: "It is the first space, where Search keeps the sign-ins it had before spaces. Make a space of its own to start signed out, with its own cookies.")
            return
        }
        guard Spaces.ownsStore(id) != !shared else { return }
        Ask.sure(
            shared ? "Sign “\(space.name)” In?" : "Sign “\(space.name)” Out?",
            detail: shared
                ? "Its tabs reopen signed in where your other spaces are. The cookies, sign-ins and history it kept alone are erased from this Mac, and pages with text typed and not sent may lose it."
                : "Its tabs reopen signed out, with no cookies or sign-ins of their own and a history of its own. Your other spaces keep their sign-ins, and pages with text typed and not sent may lose it.",
            confirm: shared ? "Sign In" : "Sign Out",
            returnCancels: shared
        ) {
            self.setSpaceSignIns(id, to: shared)
        }
    }

    /// The profile's first space: the one a window shows with spaces off.
    /// It is identified by its id, not the first list position, because the
    /// spaces can be reordered; one gone from the list falls to the first.
    var homeSpaceID: UUID {
        let home = Profiles.shared.profile(profileID).home
        return spaces.contains { $0.id == home } ? home : spaces.first?.id ?? home
    }

    /// Whether a space can be deleted: any, as long as the profile keeps
    /// one. Its last is deleted with the profile (see SpaceMenu).
    func canDeleteSpace(_ id: UUID) -> Bool {
        spaces.count > 1 && spaces.contains { $0.id == id }
    }

    /// Asked first: the space's menu and Settings › Spaces & Pins.
    func askDeleteSpace(_ space: Space) {
        guard canDeleteSpace(space.id) else { return }
        // Signed in with the others, it has no cookies of its own to erase.
        Ask.sure("Delete “\(space.name)”?",
                 detail: Spaces.ownsStore(space.id)
                     ? "Its tabs close, and its cookies and sign-ins are erased from this Mac. History and bookmarks stay."
                     : "Its tabs and pins close. Your sign-ins, history and bookmarks stay.",
                 confirm: "Delete") { [weak self] in
            self?.deleteSpace(space.id)
        }
    }

    /// A space, its tabs, and its cookies and sign-ins, gone. Any space of
    /// the profile can go, its home included, as in Arc: the next one in
    /// the order becomes the home, signed in where it was. A space signed
    /// in with the others has no store of its own, so nothing is erased.
    /// `bySync`: deleted on another device (Sync, ICloudSync), not by you
    /// here; its tabs are kept longer (Backups.Going).
    func deleteSpace(_ id: UUID, bySync: Bool = false) {
        guard canDeleteSpace(id) else { return }
        // Asked before the list changes: whether its store is its own or
        // the profile's, which stays.
        let shared = !Spaces.ownsStore(id)
        let home = homeSpaceID
        let next = spaces.first { $0.id != id }?.id ?? home
        if spaceID == id { switchSpace(to: id == home ? next : home) }
        closeParkedSpace(id)
        if id == home, let at = spaces.firstIndex(where: { $0.id == next }) {
            // A space from before the sign-in choice has a store of its own:
            // said so now, for it to keep it as the home.
            if spaces[at].sharesSignIns == nil { spaces[at].sharesSignIns = false }
            Profiles.shared.rehome(profileID, to: next)
        }
        spaces.removeAll { $0.id == id }
        Spaces.write(spaces, profile: profileID)
        // The first space's session is the one there was before spaces:
        // emptied rather than removed.
        if id == Space.firstID {
            Session.write(now: true, space: id, Session.Shape(tabs: [], active: 0))
        } else {
            Session.erase(space: id, bySync ? .bySync : .byYou)
        }
        // Gone from the other windows too: their rows there, and the space
        // itself if one was showing it (the list's change moves it).
        for other in Browsers.all where other !== self { other.forget(space: id) }
        Pins.forget(id)
        Twins.forget(id)
        SidePanelPages.shared.forgetKept()
        // A space signed in with the others has nothing of its own to erase:
        // its cookies are theirs.
        if !shared { Spaces.erase(id) }
    }

    /// Spaces turned off: back to the first one. The others are kept, in
    /// case they are turned on again.
    func leaveSpaces() {
        enter(homeSpaceID)
        for (_, row) in parked { for tab in row.tabs { tab.close() } }
        parked = [:]
    }
}

// MARK: - the dot

/// The space on screen, as its icon: at the column's foot, or before the
/// tabs in the row. One icon however many spaces there are; a click opens
/// the menu. When the space changes the icon turns over the way the spaces
/// went — out on one side, the next one in from the other.
/// A space's colour, or its gradient, laid faintly over the chrome's own
/// ground. Handed the look rather than the browser, so it is drawn again
/// only when the look changes, not on everything the browser announces. A
/// change crossfades once and is done: nothing runs while it stays.
struct SpaceWash: View {
    let look: SpaceLook?
    /// The window's, for the colour to go with a swipe (WashMix.swift).
    var mix: WashMix? = nil
    @Environment(\.colorScheme) private var scheme
    /// Subtle, Rich, Vivid or Bold: set for the whole window (see washStrength).
    @Environment(\.washStrength) private var strength

    var body: some View {
        Group {
            if let mix {
                WashCrossfade(mix: mix, look: look) { layer($0, weight: $1) }
            } else {
                layer(look)
            }
        }
        .allowsHitTesting(false)
        .animation(Motion.quick, value: look)
        .animation(Motion.quick, value: strength)
    }

    /// A look at `weight` of its own strength (WashCrossfade).
    private func layer(_ look: SpaceLook?, weight: Double = 1) -> some View {
        ZStack {
            switch look {
            case .colour(let colour)?:
                if Spaces.wash(colour, dark: scheme == .dark) != nil {
                    Spaces.toned(colour, strength, dark: scheme == .dark).opacity(strength.opacity(dark: scheme == .dark) * weight)
                }
            case .gradient(let gradient)?:
                // One gradient for another crossfades, as a colour does.
                GradientWash(gradient: gradient, strength: strength, weight: weight)
                    .id(gradient)
                    .transition(.opacity)
            case nil:
                EmptyView()
            }
        }
    }
}

struct SpaceDot: View {
    @ObservedObject var browser: Browser
    /// How far the spaces have slid between one and the next (SpaceSwipe):
    /// the icon goes with the rows, a frame at a time, rather than turning
    /// over only once the new space has landed.
    @ObservedObject private var offset: SwipeOffset
    @Environment(\.greys) private var greys
    @State private var hovering = false
    /// The space's name, for a moment after a switch (see naming()).
    @State private var named: String?
    /// Which space the name belongs to, so landing doesn't name it twice.
    @State private var namedID: UUID?
    /// When the name now up first showed, for how long it stays before the
    /// next space's name takes its place (SpaceDot.nameMin).
    @State private var shownAt = Date.distantPast
    /// Spaces passed through quickly, their names still to show in turn.
    @State private var pending: [PendingName] = []
    @State private var naming = 0
    /// Its name beside it after a switch; off where something else says it.
    var names: Bool

    private struct PendingName {
        let id: UUID
        let name: String
    }

    static let width: CGFloat = 26
    /// How far apart two spaces' icons lie in the strip the swipe moves over.
    private static let stride: CGFloat = 26
    /// How long a space's name stays up before another passed through quickly
    /// takes its place: long enough to be read, not to hold up the next.
    private static let nameMin: TimeInterval = 0.25

    init(browser: Browser, names: Bool = true) {
        self.browser = browser
        self.offset = browser.spaceSwipeOffset
        self.names = names
    }

    /// The space the chrome is washed with: the one on its way in, from the
    /// moment its colour follows the rows (Browser.spaceHeading), or the one
    /// on screen.
    private var space: Space { browser.washSpace }
    /// The space's colour, if it has one; none while a new one is being made.
    private var tint: Color? { browser.makingSpace ? nil : space.tint }

    /// How far the rows have gone from the space on screen, in pages: 0 at
    /// rest, 1 with the next space in its place, -1 with the one before.
    private var progress: CGFloat {
        let page = SpaceSwipe.page(browser)
        return page > 0 ? -offset.value / page : 0
    }

    private struct Icon: Identifiable {
        let id: String
        let slot: Int
        let symbol: String
        let tint: Color?
    }

    /// Every space's icon where the swipe has it: one per page beside the
    /// one on screen, the coming space where its rows come from
    /// (Browser.mapSlot), another profile's past either end, and the + while
    /// a new space is being made or brought in.
    private var icons: [Icon] {
        if browser.makingSpace {
            return [Icon(id: "new", slot: 0, symbol: "plus", tint: nil)]
        }
        let spaces = browser.spaces
        guard !spaces.isEmpty else { return [] }
        let at = spaces.firstIndex { $0.id == browser.spaceID } ?? 0
        let wraps = browser.spacesWrap
        let sidebar = browser.prefs.sidebar
        let coming = browser.spaceComing.flatMap { id in spaces.firstIndex { $0.id == id } }
        let step = browser.spaceStep
        var out: [Icon] = []
        for (index, space) in spaces.enumerated() {
            var slot: Int
            if sidebar {
                slot = browser.mapSlot(index, from: at)
            } else {
                // The bar draws the coming space up or down from this one,
                // whichever its place in the spaces' order.
                slot = Browser.ringGap(index - at, count: spaces.count, wraps: wraps)
                if let coming, step != 0 {
                    if index == coming { slot = step }
                    else if slot == step { slot = 1000 }
                }
            }
            guard abs(slot) <= 4 else { continue }
            out.append(Icon(id: "\(space.id.uuidString)-\(slot)", slot: slot, symbol: space.symbol, tint: space.tint))
        }
        // Two spaces going round: the other lies on both sides, as it does
        // in the column's map (SideBar.mapPages).
        if spaces.count == 2, wraps {
            let other = spaces[1 - at]
            let slot = out.first { $0.id.hasPrefix(other.id.uuidString) }?.slot ?? 1
            let mirror = -slot
            if mirror != slot {
                out.append(Icon(id: "\(other.id.uuidString)-\(mirror)", slot: mirror, symbol: other.symbol, tint: other.tint))
            }
        }
        // With profiles in one window, the other profile's space past either end.
        if at == 0, let page = browser.beyondPage(-1) {
            out.append(Icon(id: "\(page.space.id.uuidString)-beyond-in", slot: -1, symbol: page.space.symbol, tint: page.space.tint))
        }
        if at == spaces.count - 1, let page = browser.beyondPage(1) {
            out.append(Icon(id: "\(page.space.id.uuidString)-beyond-out", slot: 1, symbol: page.space.symbol, tint: page.space.tint))
        }
        // The card for a new space on its way in past the last.
        if browser.cardComing, browser.spaceComing == nil, step != 0 {
            out.append(Icon(id: "new-\(step)", slot: step, symbol: "plus", tint: nil))
        }
        return out
    }

    var body: some View {
        Button { SpaceMenu.show(for: browser) } label: {
            ZStack {
                let slide = progress
                let sidebar = browser.prefs.sidebar
                ForEach(icons) { icon in
                    let shift = (CGFloat(icon.slot) - slide) * Self.stride
                    Image(systemName: icon.symbol)
                        .font(.system(size: 12, weight: .medium))
                        // Hovered and at rest as the doors beside it are (Door, idea 1034).
                        .foregroundStyle(icon.tint ?? (hovering ? Palette.ink.opacity(0.7) : greys.muted))
                        // The way the tabs go: sideways in the column; in the
                        // bar across the top, up for the next space, down
                        // going back.
                        .offset(x: sidebar ? shift : 0, y: sidebar ? 0 : shift)
                }
            }
            .frame(width: SpaceDot.width, height: 26)
            .clipped()
            .background(
                // A coloured space's dot sits on a wash of its colour, enough
                // to tell spaces apart at the edge of the eye.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.map { $0.opacity(hovering ? 0.24 : 0.14) } ?? (hovering ? greys.hover : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: space.look)
        .help("\(browser.space.name) — \(KeyCombo.spacesOnCommand ? "⌘1–⌘9" : "⌃1–⌃9"), or two fingers \(browser.prefs.sidebar ? "sideways" : "up or down") over the tabs, to switch")
        // The name comes with the space on its way in — as soon as the
        // switch is asked for, or the fingers have pulled it far enough to
        // come — rather than after it has landed (SpaceSwipe.landSoon).
        .onChange(of: movingTarget) { _, now in
            guard let now, let space = browser.spaces.first(where: { $0.id == now }) else { return }
            name(space)
        }
        // Each space the switch passes through is heard as it is asked for,
        // even when a quick run sets two before a frame draws: the heading
        // and the space itself tell every step, not only the one landed on.
        .onReceive(browser.$spaceHeading.dropFirst()) { id in
            guard let id, let space = browser.spaces.first(where: { $0.id == id }) else { return }
            name(space)
        }
        .onReceive(browser.$spaceID.dropFirst()) { id in
            guard let space = browser.spaces.first(where: { $0.id == id }) else { return }
            name(space)
        }
        // The name, beside the icon that stands for it — right of it in the
        // bar, over the first tabs (below, the page would cover it), above it
        // at the column's foot — and gone again: the icon alone is what
        // stays. Over whatever is there, taking no click and moving nothing.
        .overlay(alignment: browser.prefs.sidebar ? .bottomLeading : .leading) {
            if let named {
                Text(named)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Palette.ground, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
                    .offset(x: browser.prefs.sidebar ? 0 : SpaceDot.width + 4, y: browser.prefs.sidebar ? -30 : 0)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: browser.prefs.sidebar ? .bottomLeading : .leading)))
            }
        }
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: named)
    }

    /// The space on its way in, from the moment the switch is asked for, or
    /// the fingers have pulled it far enough that letting go brings it.
    private var movingTarget: UUID? {
        guard !browser.makingSpace else { return nil }
        let spaces = browser.spaces
        if let id = browser.spaceComing, spaces.contains(where: { $0.id == id }) { return id }
        if let id = browser.spaceHeading, spaces.contains(where: { $0.id == id }) { return id }
        guard SpaceSwipe.shared.fingersHold(browser),
              abs(offset.value) >= SpaceSwipe.enough(for: browser),
              let at = spaces.firstIndex(where: { $0.id == browser.spaceID }) else { return nil }
        let step = offset.value < 0 ? 1 : -1
        let next = browser.spaceIndex(at, step: step)
        return spaces.indices.contains(next) ? spaces[next].id : nil
    }

    /// Every name shown so, on a test run, for a probe to read.
    @MainActor static var namesShown: [String] = []

    /// Shows `space`'s name, or queues it behind the one now up when a quick
    /// run across the spaces would otherwise pass it by unseen. Not where
    /// another profile's window brought you (idea 1114).
    private func name(_ space: Space) {
        guard names, !browser.makingSpace, !browser.arrivedQuietly(at: space.id) else { return }
        if named != nil, namedID == space.id {
            // Back on the space whose name is up: nothing after it comes.
            if !pending.isEmpty {
                pending.removeAll()
                naming += 1
                let turn = naming
                shownAt = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    guard turn == naming else { return }
                    named = nil
                    namedID = nil
                }
            }
            return
        }
        if let at = pending.firstIndex(where: { $0.id == space.id }) {
            // Back to a space still waiting its turn: those after it are passed.
            if at < pending.count - 1 { pending.removeSubrange((at + 1)...) }
            return
        }
        pending.append(PendingName(id: space.id, name: space.name))
        drainNames()
    }

    /// Brings up the next queued name, once the one now shown has had its
    /// moment (SpaceDot.nameMin).
    private func drainNames() {
        guard !pending.isEmpty else { return }
        let wait = named == nil ? 0 : Self.nameMin - Date().timeIntervalSince(shownAt)
        if wait > 0 {
            naming += 1
            let turn = naming
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                guard turn == naming, !pending.isEmpty else { return }
                showNextName()
            }
            return
        }
        showNextName()
    }

    private func showNextName() {
        guard let next = pending.first else { return }
        pending.removeFirst()
        naming += 1
        let turn = naming
        named = next.name
        namedID = next.id
        shownAt = Date()
        if Store.testing { Self.namesShown.append(next.name) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            guard turn == naming else { return }
            named = nil
            namedID = nil
            if !pending.isEmpty { drainNames() }
        }
    }
}

/// Every space as a button of its own, beside the bookmarks: one click to
/// any of them, where the dot took a click and a pick from its menu. The
/// one on screen is marked, and a click on it opens the dot's menu, so New
/// Space… and the rest stay a click away from here too. In the spaces'
/// own order, the swipe's and ⌃1–⌃9's, so a button never moves when you
/// switch. They stand in for the dot, with Settings › Spaces › One
/// button per space (Preferences.spaceButtons).
struct SpaceButtons: View {
    @ObservedObject var browser: Browser
    /// One above the other, in the column of icons.
    var vertical = false
    /// Narrower than 26 each, down to 20, where the row has less room than
    /// that: the column's foot, narrowed (idea 1010).
    var squeezes = false
    /// The + after the last space drawn here; the column's foot draws it
    /// on its own instead, at the far corner from Every space side by side.
    var plus = true
    /// The column's width at the foot, for how many of every profile's
    /// spaces fit there (shown(for:width:)); elsewhere the column's own.
    var width: CGFloat? = nil

    /// How many buttons are drawn, for the foot to make room for them:
    /// one per space and the + after the last (#2305). One space still has
    /// its button: it is the way to the menu, now that the dot is gone.
    @MainActor static func count(_ prefs: Preferences, _ spaces: [Space]) -> Int {
        slots(shown: prefs.showsSpaceButtons, spaces: spaces.count, plus: prefs.spacePlus)
    }

    /// A button per space and the + that makes a new one (unless turned
    /// off, #2319), or none at all.
    nonisolated static func slots(shown: Bool, spaces: Int, plus: Bool = true) -> Int {
        shown && spaces > 0 ? spaces + (plus ? 1 : 0) : 0
    }

    /// The buttons a window draws: none in the private window.
    @MainActor static func count(for browser: Browser, width: CGFloat? = nil) -> Int {
        browser.privateWindow ? 0 : count(browser.prefs, shown(for: browser, width: width))
    }

    /// The spaces drawn: every one of Browser.buttonSpaces, or, with every
    /// profile's and more than the column has room for (room(for:width:)),
    /// as many as fit around the one on screen, so the spaces before and
    /// after it stay in sight and a step either way brings in the next.
    @MainActor static func shown(for browser: Browser, width: CGFloat? = nil) -> [Space] {
        let all = browser.buttonSpaces
        guard all.count != browser.spaces.count else { return all }
        // Beside the tabs across the top, and down the column of icons, the
        // foot's width says nothing: as many as there are ⌃ keys for.
        let room = browser.prefs.sidebar && !browser.prefs.iconColumn
            ? room(for: browser, width: width ?? browser.prefs.columnWidth) : 9
        let here = browser.spaceHeading ?? browser.spaceID
        return Array(all[around(all.firstIndex { $0.id == here } ?? 0, of: all.count, room: room)])
    }

    /// `room` places out of `count`, the one `at` in the middle of them, or
    /// as near it as either end lets it be.
    nonisolated static func around(_ at: Int, of count: Int, room: Int) -> Range<Int> {
        guard count > room else { return 0 ..< count }
        let start = min(max(0, at - (room - 1) / 2), count - room)
        return start ..< start + room
    }

    /// The space whose button is in hand, dragged along the row to move it
    /// (#1758); how far, along the row; and the place it would land.
    @State private var held: UUID?
    @State private var travel: CGFloat = 0
    @State private var target = 0
    /// Escape pressed mid-drag: the rest of that drag is ignored.
    @State private var calledOff = false
    @State private var escape: Any?

    /// When a drag last ended: the click that ends it isn't a click.
    @MainActor static var dropped = Date.distantPast
    private static let gap: CGFloat = 2
    @State private var widths: [UUID: CGFloat] = [:]
    private static let row = "spaceButtons"

    var body: some View {
        if SpaceButtons.count(for: browser) > 0 {
            let layout = vertical ? AnyLayout(VStackLayout(spacing: Self.gap)) : AnyLayout(HStackLayout(spacing: Self.gap))
            let here = browser.spaceHeading ?? browser.spaceID
            let dots = browser.prefs.spaceDots
            // Every profile's spaces, or this profile's (Browser.buttonSpaces).
            let listed = Self.shown(for: browser, width: width)
            // Moving a space only along its own profile's: with every
            // profile's in the row, indices here aren't moveSpace's, so the
            // row stays put and the order is set where it always was.
            let movable = browser.buttonSpaces.count == browser.spaces.count
            let sizes = Self.sizes(for: listed, current: here, dots: dots, widths: widths)
            let numbers = browser.spaceShortcutNumbers
            let from = held.flatMap { id in listed.firstIndex { $0.id == id } }
            layout {
                ForEach(Array(listed.enumerated()), id: \.element.id) { index, space in
                    let shift = self.shift(index, from: from, sizes: sizes)
                    SpaceButton(browser: browser, space: space, index: index, current: space.id == here && browser.columnPage == nil,
                                squeezes: squeezes, number: numbers[space.id], dots: dots, vertical: vertical,
                                carried: space.id == held)
                        // The foot can squeeze each button independently. Measure
                        // before the drag moves it or its neighbours out of place.
                        .onGeometryChange(for: CGFloat?.self, of: { [measure = squeezes && !vertical] proxy in
                            measure ? proxy.size.width : nil
                        }) { widths[space.id] = $0 }
                        .onDisappear { widths[space.id] = nil }
                        .offset(x: vertical ? 0 : shift, y: vertical ? shift : 0)
                        // Under the fingers exactly; the others make room on a spring.
                        .transaction { if space.id == held { $0.animation = nil } }
                        .zIndex(space.id == held ? 1 : 0)
                        .simultaneousGesture(drag(space, index: index, sizes: sizes), including: movable ? .all : .subviews)
                }
                // After the last space, or under it in the column of icons:
                // New Space…, as in the space's menu, its card coming in (#2305).
                if plus, browser.prefs.spacePlus { NewSpaceButton(browser: browser, squeezes: squeezes) }
            }
            .coordinateSpace(name: Self.row)
        }
    }

    /// A dot's place along the row, for the foot to make room for dots.
    static var dotSlot: CGFloat { SpaceButton.slot(dot: true) }

    static func sizes(for spaces: [Space], current: UUID, dots: Bool, widths: [UUID: CGFloat]) -> [CGFloat] {
        spaces.map { widths[$0.id] ?? SpaceButton.slot(dot: dots && $0.id != current) }
    }

    /// Where a button is drawn while one is in hand: the held one under the
    /// fingers, those it has passed moved over by its width to make room.
    private func shift(_ index: Int, from: Int?, sizes: [CGFloat]) -> CGFloat {
        guard let from, sizes.indices.contains(from) else { return 0 }
        if index == from { return travel }
        let step = sizes[from] + Self.gap
        if from < target, index > from, index <= target { return -step }
        if from > target, index >= target, index < from { return step }
        return 0
    }

    /// The place among the others a held button's centre has reached.
    nonisolated static func target(from: Int, travel: CGFloat, sizes: [CGFloat], gap: CGFloat = 2) -> Int {
        guard sizes.indices.contains(from) else { return from }
        var starts: [CGFloat] = []
        var at: CGFloat = 0
        for size in sizes { starts.append(at); at += size + gap }
        let centre = starts[from] + sizes[from] / 2 + travel
        return sizes.indices.filter { $0 != from && centre > starts[$0] + sizes[$0] / 2 }.count
    }

    /// A drag along the row moves the space: a tap on the trackpad at each
    /// place it passes, as a dragged tab gives; let go, and moveSpace puts it
    /// there, so the swipe, ⌃1–⌃9 and the menu follow. Let go well off the
    /// row, or Escape, and it goes back.
    private func drag(_ space: Space, index: Int, sizes: [CGFloat]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.row))
            .onChanged { value in
                if calledOff { return }
                if held == nil {
                    held = space.id
                    target = index
                    watchEscape(back: index)
                }
                guard held == space.id else { return }
                travel = vertical ? value.translation.height : value.translation.width
                let now = Self.target(from: index, travel: travel, sizes: sizes)
                if now != target {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    withAnimation(Motion.settle) { target = now }
                }
            }
            .onEnded { value in
                defer { calledOff = false }
                stopWatching()
                guard !calledOff, held == space.id else { return }
                SpaceButtons.dropped = Date()
                let off = abs(vertical ? value.translation.width : value.translation.height)
                let to = target
                if off < 40, to != index {
                    var quiet = Transaction()
                    quiet.disablesAnimations = true
                    withTransaction(quiet) {
                        held = nil
                        travel = 0
                        browser.moveSpace(space.id, to: to)
                    }
                } else {
                    withAnimation(Motion.settle) {
                        held = nil
                        travel = 0
                        target = index
                    }
                }
            }
    }

    private func watchEscape(back index: Int) {
        stopWatching()
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, held != nil else { return event }
            calledOff = true
            SpaceButtons.dropped = Date()
            withAnimation(Motion.settle) {
                held = nil
                travel = 0
                target = index
            }
            return nil
        }
    }

    private func stopWatching() {
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
    }
}

/// The + after the spaces' buttons: a new space, as New Space… in a
/// space's menu does, the same size as the buttons beside it (#2305). At
/// the column's foot it stands apart, in the corner opposite Every space
/// side by side, so the spaces between the two are centred.
struct NewSpaceButton: View {
    @Environment(\.greys) private var greys
    let browser: Browser
    var squeezes = false
    @State private var hovering = false

    var body: some View {
        Button {
            // The click that lets go of a space's drag isn't a click here.
            guard Date().timeIntervalSince(SpaceButtons.dropped) > 0.3 else { return }
            browser.askForSpace()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.muted)
                .opacity(hovering ? 1 : 0.75)
                .frame(minWidth: squeezes ? 20 : 26, idealWidth: 26, maxWidth: 26, minHeight: 26, maxHeight: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering ? greys.hover : .clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .modifier(SpaceButtonPress(snappy: browser.prefs.snappySpaces && !Motion.reduced))
        .help("New Space")
        .accessibilityLabel("New Space")
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// Snappier space switches on: the press scale; off, the plain style the
/// space button always had.
private struct SpaceButtonPress: ViewModifier {
    let snappy: Bool

    func body(content: Content) -> some View {
        if snappy { content.buttonStyle(SpaceButtonPressStyle(snappy: true)) } else { content.buttonStyle(.plain) }
    }
}

private struct SpaceButtonPressStyle: ButtonStyle {
    let snappy: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(snappy && configuration.isPressed ? 0.88 : 1)
            .animation(snappy ? .spring(response: 0.22, dampingFraction: 0.72) : nil, value: configuration.isPressed)
    }
}

private struct SpaceDragName: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(Palette.ground)
            .background(Palette.ink, in: Capsule())
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

/// The icon strip clips its rows. Draw the name on the page side of
/// that clip, following the button as it moves (#2552).
struct CarriedSpace: PreferenceKey {
    let name: String
    let centre: Anchor<CGPoint>

    static var defaultValue: CarriedSpace? { nil }
    static func reduce(value: inout CarriedSpace?, nextValue: () -> CarriedSpace?) {
        value = nextValue() ?? value
    }
}

extension View {
    func spaceDragNames(onRight: Bool) -> some View {
        overlayPreferenceValue(CarriedSpace.self) { carried in
            if let carried {
                GeometryReader { geo in
                    SpaceDragName(name: carried.name)
                        .frame(width: 0, height: 0, alignment: onRight ? .trailing : .leading)
                        .position(x: onRight ? -4 : geo.size.width + 4, y: geo[carried.centre].y)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

private struct SpaceButton: View {
    @Environment(\.greys) private var greys
    @Environment(\.arcSidebar) private var arc
    let browser: Browser
    let space: Space
    let index: Int
    let current: Bool
    var squeezes = false
    /// Its ⌃ number, while the spaces' key is held (idea 1451).
    var number: Int? = nil
    /// Settings › Spaces › Other spaces as dots (#1756).
    var dots = false
    var vertical = false
    /// In hand, dragged along the row (#1758): its icon and its name show.
    var carried = false
    @State private var hovering = false
    /// Where the button is in the window, for its name's tip (SpaceTip).
    @State private var anchor = TipAnchor()

    /// Its place in the row is a dot's: asked for, and not the space on screen.
    private var dotted: Bool { dots && !current }
    /// Drawn as a dot: in a dot's place, not in hand, not pointed at, and
    /// not showing its number.
    private var dot: Bool { dotted && !carried && !hovering && number == nil }
    /// A dot's slot along the row: small, the row's height kept.
    private static let dotSlot: CGFloat = 14
    /// How much of the row a button takes, along it.
    static func slot(dot: Bool) -> CGFloat { dot ? dotSlot : 26 }

    var body: some View {
        Button {
            // The click that lets go of a drag doesn't switch or open the menu.
            guard Date().timeIntervalSince(SpaceButtons.dropped) > 0.3 else { return }
            // Bookmarks or Downloads on screen: back to the space they lie over.
            if browser.columnPage != nil, space.id == browser.spaceID { return browser.showColumnPage(nil) }
            if current { SpaceMenu.show(for: browser) } else { browser.goToSpace(space.id) }
        } label: {
            ZStack {
                Group {
                    if let number {
                        TabShortcutNumber(number: number, space: true)
                    } else {
                        Image(systemName: space.symbol)
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                // Its colour only while it's the one on screen: the others
                // all grey alike, coloured or not, so a coloured space's
                // button didn't read as the one you're in.
                // Hovered and at rest as the doors beside it are (Door, idea 1034).
                // A dot pointed at or in hand shows its icon in its colour.
                // On Bold the ground is the space's own colour: its icon in it vanished.
                .foregroundStyle(current || (dotted && (hovering || carried)) ? (greys.bold && current ? Palette.ink : space.tint ?? Palette.ink)
                                 : hovering ? Palette.ink.opacity(arc ? 0.88 : 0.7)
                                 : (arc ? Palette.ink.opacity(0.55) : greys.muted))
                .opacity(dot ? 0 : current || hovering ? 1 : (arc ? 0.85 : 0.75))
                .scaleEffect(dot ? 0.3 : 1)
                // A small dot in its space's colour, or, for a space with
                // none, the grey the bookmarks and downloads doors rest in
                // (#1756); the icon grows out of it as you go to the space.
                Circle()
                    .fill(space.tint ?? greys.muted)
                    .frame(width: 4, height: 4)
                    .opacity(dot ? 1 : 0)
                    .scaleEffect(dot ? (hovering ? 1.25 : 1) : 0.3)
            }
            // A dot's place is narrow along the row, the row's height kept.
            .frame(minWidth: dotted && !vertical ? Self.dotSlot : squeezes ? 20 : 26, idealWidth: dotted && !vertical ? Self.dotSlot : 26,
                   maxWidth: dotted && !vertical ? Self.dotSlot : 26,
                   minHeight: dotted && vertical ? Self.dotSlot : 26, maxHeight: dotted && vertical ? Self.dotSlot : 26)
            .background(
                // The one on screen on a wash, of its colour if it has one.
                // With dots, the icon among them says which it is: no wash.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(current
                          ? (dots ? .clear : greys.bold ? greys.wash : space.tint.map { $0.opacity(0.18) } ?? greys.wash)
                          : (carried ? greys.wash : hovering && !dots ? greys.hover : .clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .modifier(SpaceButtonPress(snappy: browser.prefs.snappySpaces && !Motion.reduced))
        .background(AnchorView(anchor: anchor))
        .onHover { on in
            hovering = on
            if dots { SpaceTip.hover(on, space: space, over: anchor.view, beside: vertical) }
        }
        .onDisappear { if hovering { SpaceTip.hover(false, space: space, over: nil, beside: vertical) } }
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: current)
        .animation(Motion.quick, value: dots)
        .animation(Motion.quick, value: carried)
        .shadow(color: .black.opacity(carried ? 0.16 : 0), radius: 8, y: 2)
        // Its name while it's in hand, so you know which space you hold.
        .overlay(alignment: .top) {
            if carried && !vertical { SpaceDragName(name: space.name).offset(y: -26) }
        }
        .anchorPreference(key: CarriedSpace.self, value: .center) { centre in
            carried && vertical ? CarriedSpace(name: space.name, centre: centre) : nil
        }
        // Its name and its key as it stands: ⌃N, ⌘N with ⌘1–⌘9 on spaces,
        // or one of yours. The one you're in says its click opens the menu.
        // Dots have SpaceTip instead: the Mac's didn't come up over them.
        .shortcutHelp { keys in
            guard !dots else { return "" }
            // Its place among all the ⌃ keys go through, not along a row
            // that shows only some of them.
            let place = browser.buttonSpaces.firstIndex { $0.id == space.id } ?? index
            let named = keys.tip(space.name, place < 9 ? "spaces.\(place + 1)" : nil)
            return current ? named + " — click for the space’s menu" : named
        }
        .accessibilityLabel(space.name)
        .accessibilityAddTraits(current ? .isSelected : [])
        // A right click on any space's button, or its dot, brings up the
        // space menu, as it does on a Mac's other buttons with a menu: a
        // left click only opens it on the space you're in, so on the
        // others the right click found nothing.
        .overlay {
            RightClick(menu: {
                SpaceLookPopover.anchor = NSEvent.mouseLocation
                return SpaceMenu.menu(for: browser)
            })
        }
    }
}

/// A plain view behind a space's button, to say where it is in the window.
@MainActor
final class TipAnchor {
    weak var view: NSView?
}

private struct AnchorView: NSViewRepresentable {
    let anchor: TipAnchor

    /// Clicks go through to the button.
    final class Spot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Spot {
        let view = Spot()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: Spot, context: Context) { anchor.view = view }
}

/// A space's name over its button with Other spaces as dots on (#1756), a
/// moment after the pointer comes to rest on one. Moving along the row, the
/// one tip goes with it and its name gives way to the next, out of the side
/// it's leaving as the next comes in from the side of the space pointed at.
/// In a panel of its own above the window, so nothing in the column cuts
/// it off: drawn only, clicks go through, and it goes at any click, key or
/// scroll.
@MainActor
enum SpaceTip {
    static let firstDelay: TimeInterval = 0.6
    static let nextDelay: TimeInterval = 0.05
    /// Left this long ago, the next one still comes at once.
    static let warm: TimeInterval = 0.5
    /// How far past the window the panel reaches, for a tip at its edge.
    private static let reach: CGFloat = 160

    private static let tip = SpaceTipModel()
    private static var panel: NSPanel?
    private static var waiting: DispatchWorkItem?
    private static var leaving: DispatchWorkItem?
    private static var retiring: DispatchWorkItem?
    private static var monitor: Any?
    private static var hiddenAt = Date.distantPast

    static func hover(_ on: Bool, space: Space, over view: NSView?, beside: Bool) {
        waiting?.cancel()
        waiting = nil
        guard on else {
            // A moment's grace from one button to the next: the tip is
            // taken by the next one, not put away first.
            let away = DispatchWorkItem { MainActor.assumeIsolated { if tip.id == space.id { hide() } } }
            leaving?.cancel()
            leaving = away
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: away)
            return
        }
        leaving?.cancel()
        leaving = nil
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let quick = tip.shown || Date().timeIntervalSince(hiddenAt) < warm
        let work = DispatchWorkItem { [weak view] in
            MainActor.assumeIsolated {
                guard let view else { return }
                show(space, over: view, beside: beside)
            }
        }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (quick ? nextDelay : firstDelay), execute: work)
    }

    private static func show(_ space: Space, over view: NSView, beside: Bool) {
        guard let window = view.window, window.isVisible, NSEvent.pressedMouseButtons == 0 else { return }
        retiring?.cancel()
        retiring = nil
        let spot = window.convertToScreen(view.convert(view.bounds, to: nil))
        let gap = 4 - SpaceTipLabel.air
        // A strip along the row, wider than the window, the tip placed in
        // it: above the row, or beside the column's strip of icons on the
        // page's side.
        let side: SpaceTipModel.Side = !beside ? .above : spot.midX < window.frame.midX ? .right : .left
        let frame: NSRect
        switch side {
        case .above:
            frame = NSRect(x: window.frame.minX - reach, y: spot.maxY + gap,
                           width: window.frame.width + reach * 2, height: 64)
        case .right:
            frame = NSRect(x: spot.maxX + gap, y: window.frame.minY - reach,
                           width: 320, height: window.frame.height + reach * 2)
        case .left:
            frame = NSRect(x: spot.minX - gap - 320, y: window.frame.minY - reach,
                           width: 320, height: window.frame.height + reach * 2)
        }
        // Its middle along the row, in the panel's own top-down terms.
        let along = side == .above ? spot.midX - frame.minX : frame.maxY - spot.midY

        let panel = self.panel ?? make(in: window)
        let fresh = panel.parent !== window || panel.frame != frame || tip.side != side
        if fresh {
            panel.setFrame(frame, display: false)
            if panel.parent !== window {
                panel.parent?.removeChildWindow(panel)
                window.addChildWindow(panel, ordered: .above)
            }
            panel.appearance = window.appearance
        }
        let moving = tip.shown && !fresh && tip.id != space.id
        guard !(tip.shown && tip.id == space.id) else { return }
        if moving {
            // Which way the pointer went: the next name comes from there.
            // Set first, so the name going out leaves the other way.
            tip.step = along >= tip.along ? 1 : -1
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    withAnimation(Motion.timed(.easeOut(duration: 0.2))) {
                        tip.id = space.id
                        tip.name = space.name
                        tip.along = along
                    }
                }
            }
        } else {
            // Coming up: in place at once, then in.
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) {
                tip.side = side
                tip.id = space.id
                tip.name = space.name
                tip.along = along
            }
            withAnimation(Motion.timed(.easeOut(duration: 0.14))) { tip.shown = true }
        }
        panel.orderFront(nil)
        self.panel = panel
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { event in
                MainActor.assumeIsolated { hide() }
                return event
            }
        }
    }

    private static func make(in window: NSWindow) -> NSPanel {
        let host = NSHostingView(rootView: SpaceTipLayer(tip: tip))
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = true
        return panel
    }

    static func hide() {
        waiting?.cancel()
        waiting = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard tip.shown else { return }
        hiddenAt = Date()
        withAnimation(Motion.timed(.easeOut(duration: 0.12))) { tip.shown = false }
        tip.id = nil
        // The panel away once the tip has gone out.
        let away = DispatchWorkItem {
            MainActor.assumeIsolated {
                guard let panel, !tip.shown else { return }
                panel.parent?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
        }
        retiring = away
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: away)
    }
}

/// What the tip shows, and where along the row.
@MainActor
final class SpaceTipModel: ObservableObject {
    enum Side { case above, right, left }
    @Published var shown = false
    @Published var id: UUID?
    @Published var name = ""
    /// The middle of the button pointed at, along the row, from the
    /// panel's leading (or top) edge.
    @Published var along: CGFloat = 0
    @Published var side = Side.above
    /// 1 when the pointer went on along the row (right, or down), -1 back.
    @Published var step = 1
}

/// The panel's whole strip, with the tip set where the row's button is.
private struct SpaceTipLayer: View {
    @ObservedObject var tip: SpaceTipModel

    var body: some View {
        let above = tip.side == .above
        let along = tip.along
        ZStack {
            if tip.shown {
                SpaceTipLabel(tip: tip)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: anchor)))
            }
        }
        .alignmentGuide(HorizontalAlignment.leading) { d in
            above ? d[HorizontalAlignment.center] - along : d[HorizontalAlignment.leading]
        }
        .alignmentGuide(VerticalAlignment.top) { d in
            above ? d[VerticalAlignment.top] : d[VerticalAlignment.center] - along
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    private var alignment: Alignment {
        switch tip.side {
        case .above: .bottomLeading
        case .right: .topLeading
        case .left: .topTrailing
        }
    }

    private var anchor: UnitPoint {
        switch tip.side {
        case .above: .bottom
        case .right: .leading
        case .left: .trailing
        }
    }
}

/// The tip itself: the space's name on a small white pill.
private struct SpaceTipLabel: View {
    @ObservedObject var tip: SpaceTipModel
    /// Room round it for its shadow.
    static let air: CGFloat = 8
    /// How far a name slides as it gives way to the next.
    private static let slide: CGFloat = 10

    var body: some View {
        ZStack {
            Text(tip.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .fixedSize()
                .id(tip.id)
                .transition(.asymmetric(insertion: .offset(shift(tip.step)).combined(with: .opacity),
                                        removal: .offset(shift(-tip.step)).combined(with: .opacity)))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Palette.ground)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
        .padding(Self.air)
    }

    /// Along the row: sideways above it, up and down beside the strip.
    /// With Reduce Motion, the names only fade.
    private func shift(_ step: Int) -> CGSize {
        let slide = Motion.reduced ? 0 : CGFloat(step) * Self.slide
        return tip.side == .above ? CGSize(width: slide, height: 0) : CGSize(width: 0, height: slide)
    }
}

/// The dot's menu: the spaces, then what can be done to the one on screen.
@MainActor
enum SpaceMenu {
    /// Menu items call back into Swift through this.
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }

    private static var actions: [Action] = []

    private static func item(_ title: String, key: String = "", checked: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run)
        actions.append(action)
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: key)
        item.target = action
        item.keyEquivalentModifierMask = key.isEmpty ? [] : .control
        item.state = checked ? .on : .off
        return item
    }

    /// The icons a space can wear, its own ticked: the menu's Icon, and a
    /// space's panel's icon double-clicked (SpacesSpread.swift).
    static func icons(for space: Space, in browser: Browser) -> NSMenu {
        let icons = NSMenu()
        for (symbol, name) in zip(Spaces.icons, Spaces.iconNames) {
            let choice = item(name, checked: space.symbol == symbol) { browser.setSpaceIcon(space.id, to: symbol) }
            // A size up from the menu's own, to tell the symbols apart
            // before picking one (#1849).
            choice.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
                .withSymbolConfiguration(.init(pointSize: 16, weight: .regular))
            // The symbol is the choice.
            choice.showImageAlways()
            icons.addItem(choice)
        }
        return icons
    }

    /// Those icons on their own, under the pointer, for space `space`.
    static func showIcons(for space: Space, in browser: Browser) {
        actions = []
        icons(for: space, in: browser).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// The icons' menu for space `space`, its item `name` picked as a click
    /// would pick it: for the bench, which shows no menu.
    static func pickIcon(_ name: String, for space: Space, in browser: Browser) {
        actions = []
        let menu = icons(for: space, in: browser)
        guard let at = menu.items.firstIndex(where: { $0.title == name }) else { return }
        menu.performActionForItem(at: at)
    }

    /// A space's icon for the menu, in its colour if it has one.
    private static func image(_ symbol: String, tint: Color?) -> NSImage? {
        let plain = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        guard let tint else { return plain }
        return plain?.withSymbolConfiguration(.init(paletteColors: [NSColor(tint)]))
    }

    static func show(for browser: Browser) {
        SpaceLookPopover.anchor = NSEvent.mouseLocation
        menu(for: browser).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// The menu itself, for show() to pop up, and for the bench to read.
    static func menu(for browser: Browser) -> NSMenu {
        actions = []
        let menu = NSMenu()
        // With profiles in one window, every profile's spaces under its name,
        // ⌃1–⌃9 counting through them all (see OneWindow.swift).
        let lists: [(name: String?, spaces: [Space])] = browser.merges
            ? Profiles.shared.list.map { profile in
                (profile.name, profile.id == browser.profileID ? browser.spaces : Spaces.read(profile: profile.id))
            }
            : [(nil, browser.spaces)]
        var index = 0
        for list in lists where !list.spaces.isEmpty {
            if let name = list.name { menu.addItem(.sectionHeader(title: name)) }
            for space in list.spaces {
                let entry = item(space.name, key: index < 9 ? "\(index + 1)" : "", checked: space.id == browser.spaceID) {
                    browser.goToSpace(space.id)
                }
                entry.image = image(space.symbol, tint: space.tint)
                entry.showImageAlways()
                menu.addItem(entry)
                index += 1
            }
        }
        menu.addItem(.separator())
        menu.addItem(item("New Space…") { browser.askForSpace() })
        // The profiles, once there is more than one (see Profiles.swift).
        // It switches the window's profile, the one ticked; it doesn't move
        // the space, so it isn't named like one of the space's own settings.
        if Profiles.shared.several {
            menu.addItem(.separator())
            let profiles = NSMenu()
            for entry in ProfileMenu.items(for: browser) { profiles.addItem(entry) }
            let holder = NSMenuItem(title: "Switch to Profile", action: nil, keyEquivalent: "")
            holder.submenu = profiles
            menu.addItem(holder)
        }
        menu.addItem(.separator())
        let here = browser.space
        menu.addItem(item("Rename “\(here.name)”…") {
            Ask.name("Rename Space", placeholder: here.name, initial: here.name, confirm: "Rename") { browser.renameSpace(here.id, to: $0) }
        })
        let icon = NSMenuItem(title: "Icon", action: nil, keyEquivalent: "")
        icon.submenu = icons(for: here, in: browser)
        menu.addItem(icon)
        // Everything the space can wear, in one popover (see SpaceLookPicker).
        menu.addItem(item("Colour…") {
            // Once the menu has gone: a popover shown while it tracks closes with it.
            DispatchQueue.main.async { SpaceLookPopover.show(for: browser) }
        })
        // Whether its tabs share the other spaces' cookies or keep their
        // own. Chosen when it is made; changed here, with the tabs reopened
        // in the other store (see Browser.setSpaceSignIns).
        let signIns = NSMenuItem(title: "Sign-ins", action: nil, keyEquivalent: "")
        signIns.submenu = NSMenu()
        signIns.submenu?.addItem(item("Signed In with Your Other Spaces", checked: !Spaces.ownsStore(here.id)) {
            browser.askSpaceSignIns(here.id, to: true)
        })
        signIns.submenu?.addItem(item("Signed Out, with Its Own Cookies", checked: Spaces.ownsStore(here.id)) {
            browser.askSpaceSignIns(here.id, to: false)
        })
        menu.addItem(signIns)
        // The order is the swipe's, and ⌃1–⌃9's. With profiles in one
        // window, past its profile's first or last space the move takes the
        // whole profile past the one beside it, so any profile can come first.
        if let at = browser.spaces.firstIndex(where: { $0.id == here.id }) {
            if at > 0 {
                menu.addItem(item("Move Left") { browser.moveSpace(here.id, to: at - 1) })
            } else if browser.profileBeyond(-1) != nil {
                menu.addItem(item("Move Left") { Profiles.shared.move(browser.profileID, by: -1) })
            }
            if at < browser.spaces.count - 1 {
                menu.addItem(item("Move Right") { browser.moveSpace(here.id, to: at + 1) })
            } else if browser.profileBeyond(1) != nil {
                menu.addItem(item("Move Right") { Profiles.shared.move(browser.profileID, by: 1) })
            }
        }
        // Once there is another profile (MoveProfile.swift). The last space
        // of one stays: a profile always has a space.
        if !browser.spacesElsewhere.isEmpty {
            let holder = NSMenuItem(title: "Move to Profile", action: nil, keyEquivalent: "")
            if browser.canMoveToProfile(here.id) {
                let profiles = NSMenu()
                for (profile, _) in browser.spacesElsewhere {
                    profiles.addItem(item(profile.name + "…") { browser.askMove(space: here.id, toProfile: profile.id) })
                }
                holder.submenu = profiles
            } else {
                holder.isEnabled = false
                holder.toolTip = "A profile keeps at least one space"
            }
            menu.addItem(holder)
        }
        // Every group of this space, folded or opened at once, as in Arc.
        if browser.prefs.usesTabGroups, !browser.tabGroups.isEmpty {
            menu.addItem(.separator())
            let fold = item("Fold All Groups") { browser.foldAllGroups(true) }
            fold.isEnabled = browser.canFoldAllGroups
            let unfold = item("Unfold All Groups") { browser.foldAllGroups(false) }
            unfold.isEnabled = browser.canUnfoldAllGroups
            menu.autoenablesItems = false
            menu.addItem(fold)
            menu.addItem(unfold)
            menu.addItem(.separator())
        }
        // Where this space's downloads go, in one place: the folder in
        // Settings, or one of its own.
        let folder = here.downloads.map { URL(fileURLWithPath: $0).lastPathComponent }
        let places = NSMenu()
        places.addItem(item("Same as Settings", checked: folder == nil) { browser.setSpaceDownloads(here.id, to: nil) })
        if let folder {
            places.addItem(item("“\(folder)”", checked: true) {})
        }
        places.addItem(.separator())
        places.addItem(item("Choose Folder…") { Ask.folder { browser.setSpaceDownloads(here.id, to: $0) } })
        let downloads = NSMenuItem(title: "Downloads", action: nil, keyEquivalent: "")
        downloads.submenu = places
        menu.addItem(downloads)
        // Its pins and tabs into a bookmarks folder of its name (SpaceFolders.swift).
        menu.addItem(.separator())
        menu.addItem(item("Convert “\(here.name)” to Folder…") { browser.askFolderFromSpace(here.id) })
        if browser.canDeleteSpace(here.id) {
            menu.addItem(.separator())
            menu.addItem(item("Delete “\(here.name)”…") { browser.askDeleteSpace(here) })
        } else if browser.spaces.count == 1, browser.profileID != Profile.personalID {
            // A profile's last space goes with the profile.
            let profile = Profiles.shared.profile(browser.profileID)
            menu.addItem(.separator())
            menu.addItem(item("Delete Profile “\(profile.name)”…") {
                Ask.sure("Delete “\(profile.name)”?",
                         detail: "“\(here.name)” is its last space. The profile's windows close, its spaces go with their tabs and pins, and its cookies, sign-ins, history and bookmarks are erased from this Mac.",
                         confirm: "Delete", returnCancels: true) {
                    Profiles.shared.delete(profile.id)
                }
            })
        }
        return menu
    }
}

/// The few questions a space's menu asks, as sheets on the window. The
/// bookmarks list borrows `name` for Rename….
@MainActor
enum Ask {
    /// A test run's answer to `sure`, in place of a sheet that a probe
    /// started hidden can't show (`ui confirm on|off`). Never set otherwise.
    @MainActor static var testing: Bool?
    /// A test run's answer to `name`, typed in place of its sheet; nil asks.
    /// Never set otherwise.
    @MainActor static var testingName: String?

    /// `empty`: an empty name is an answer too (a bookmark's, see
    /// Bookmarks.askRename); otherwise it is taken as no answer.
    static func name(_ title: String, detail: String? = nil, placeholder: String, initial: String = "", confirm: String, empty: Bool = false, then: @escaping (String) -> Void) {
        if let typed = testingName, Store.testing {
            let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            if empty || !name.isEmpty { then(name) }
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        if let detail { alert.informativeText = detail }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = placeholder
        field.stringValue = initial
        alert.accessoryView = field
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        show(alert) { ok in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if ok, empty || !name.isEmpty { then(name) }
        }
    }

    static func bookmarkTabs(_ count: Int, _ roots: [Bookmark], _ then: @escaping (String, Bookmark.ID?) -> Void) {
        bookmarkTabs(titled: "Bookmark All Tabs", count, roots, then)
    }

    static func bookmarkTabs(titled title: String, _ count: Int, _ roots: [Bookmark], _ then: @escaping (String, Bookmark.ID?) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = count == 1 ? "Save 1 tab in a new folder." : "Save \(count) tabs in a new folder."

        let field = NSTextField(frame: NSRect(x: 0, y: 34, width: 260, height: 24))
        field.placeholderString = "Folder name"
        field.stringValue = "Open Tabs"
        field.setAccessibilityLabel("Folder name")

        let destination = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        destination.setAccessibilityLabel("Save in")
        destination.addItem(withTitle: "Top Level")
        for (node, depth) in Bookmarks.folders(roots) {
            let item = NSMenuItem(title: node.title, action: nil, keyEquivalent: "")
            item.indentationLevel = min(depth + 1, 15)
            item.representedObject = node.id
            destination.menu?.addItem(item)
        }
        destination.selectItem(at: 0)

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 58))
        box.addSubview(field)
        box.addSubview(destination)
        alert.accessoryView = box
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        show(alert) { ok in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ok, !name.isEmpty else { return }
            then(name, destination.selectedItem?.representedObject as? Bookmark.ID)
        }
    }

    /// A new space's name, and whether it keeps the sign-ins the others
    /// have — for when the column isn't there to hold the card.
    /// `folder`: the bookmarks folder it is made from (SpaceFolders.swift),
    /// its name typed in already and the folder shown under the choices.
    static func newSpace(folder: String? = nil, then: @escaping (String, Bool) -> Void, cancelled: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = "New Space"
        alert.informativeText = "Its own tabs. Signed in where your other spaces are, unless it starts afresh."
        let below: CGFloat = folder == nil ? 0 : 28
        let field = NSTextField(frame: NSRect(x: 0, y: 30 + below, width: 260, height: 24))
        field.placeholderString = "Work"
        if let folder { field.stringValue = folder }
        let fresh = NSButton(checkboxWithTitle: "Start signed out, with its own cookies", target: nil, action: nil)
        fresh.frame = NSRect(x: 0, y: below, width: 260, height: 22)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56 + below))
        box.addSubview(field)
        box.addSubview(fresh)
        if let folder {
            let from = NSButton(title: folder, image: NSImage(systemSymbolName: "folder", accessibilityDescription: "Folder") ?? NSImage(),
                                target: nil, action: nil)
            from.isBordered = false
            from.imagePosition = .imageLeading
            from.isEnabled = false
            from.contentTintColor = .secondaryLabelColor
            from.frame = NSRect(x: 0, y: 0, width: 260, height: 20)
            from.alignment = .left
            from.toolTip = "Its links become pinned rows"
            box.addSubview(from)
        }
        alert.accessoryView = box
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        show(alert) { ok in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ok, !name.isEmpty else { cancelled(); return }
            then(name, fresh.state != .on)
        }
    }

    static func newBookmark(title: String, address: String, invalid: Bool, then: @escaping (String, String) -> Void) {
        let alert = NSAlert()
        alert.messageText = "New Bookmark"
        if invalid { alert.informativeText = "Enter an address Search can open, such as https://example.com." }

        let nameField = NSTextField(frame: NSRect(x: 0, y: 32, width: 260, height: 24))
        nameField.placeholderString = "Name (optional)"
        nameField.stringValue = title
        nameField.setAccessibilityLabel("Name")

        let addressField = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        addressField.placeholderString = "Address"
        addressField.stringValue = address
        addressField.setAccessibilityLabel("Address")

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        box.addSubview(nameField)
        box.addSubview(addressField)
        alert.accessoryView = box
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = invalid ? addressField : nameField
        show(alert) { ok in
            if ok { then(nameField.stringValue, addressField.stringValue) }
        }
    }

    /// Something to say, with nothing to answer but OK.
    static func tell(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        show(alert) { _ in }
    }

    /// A question with more than two answers, as a sheet on the window.
    /// `then`: the button's position (0 for the first), or nil for a cancel.
    /// `destructive`: the position of the button drawn as destructive, when
    /// one is.
    static func choose(_ title: String, detail: String, options: [String], destructive: Int? = nil,
                       then: @escaping (Int?) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        for option in options { alert.addButton(withTitle: option) }
        if options.last == "Cancel" { alert.buttons.last?.keyEquivalent = "\u{1b}" }
        if let destructive, alert.buttons.indices.contains(destructive) {
            alert.buttons[destructive].hasDestructiveAction = true
        }
        func answer(_ response: NSApplication.ModalResponse) -> Int? {
            switch response {
            case .alertFirstButtonReturn: return 0
            case .alertSecondButtonReturn: return 1
            case .alertThirdButtonReturn: return 2
            default: return nil
            }
        }
        guard let window = Links.window else {
            then(answer(alert.runModal()))
            return
        }
        alert.beginSheetModal(for: window) { then(answer($0)) }
    }

    /// `returnCancels`: Return is Cancel's, for a yes that can't be undone.
    static func sure(_ title: String, detail: String, confirm: String, returnCancels: Bool = false, then: @escaping () -> Void, cancelled: (() -> Void)? = nil) {
        if Store.testing, let yes = testing {
            if yes { then() } else { cancelled?() }
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let yes = alert.addButton(withTitle: confirm)
        yes.hasDestructiveAction = true
        let no = alert.addButton(withTitle: "Cancel")
        guard returnCancels else {
            show(alert) { ok in if ok { then() } else { cancelled?() } }
            return
        }
        yes.keyEquivalent = ""
        no.keyEquivalent = "\r"
        // A button holds one key, and Cancel gave up Esc for Return: Esc is
        // caught here for it while the question is up.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window, event.keyCode == 53 else { return event }
            no.performClick(nil)
            return nil
        }
        show(alert) { ok in
            if let escape { NSEvent.removeMonitor(escape) }
            if ok { then() } else { cancelled?() }
        }
    }

    static func folder(then: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use for This Space"
        panel.message = "Downloads in this space go here. Cancel keeps the folder it has."
        guard let window = Links.window else { return }
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK, let url = panel.url { then(url) }
        }
    }

    private static func show(_ alert: NSAlert, _ done: @escaping (Bool) -> Void) {
        guard let window = Links.window else {
            done(alert.runModal() == .alertFirstButtonReturn)
            return
        }
        alert.beginSheetModal(for: window) { done($0 == .alertFirstButtonReturn) }
    }
}

extension Browser {
    /// Close a parked row, bringing any video it owns back first.
    private func closeParkedSpace(_ id: UUID) {
        // A swipe can draw a blank tab without ever landing on it. The
        // preview and scroll position live outside the parked row.
        blanksAhead.removeValue(forKey: id)?.close()
        mapScrolled[id] = nil
        // While a space with its own sign-ins is on screen, the shared player can
        // still be running in the row being deleted. Give it to a surviving row.
        // Only a parked row's: the one on screen hands its pages over as
        // another space is entered, and nothing here could move them.
        if prefs.reusesSharedPins, sharedPinOwner == id, id != spaceID,
           let next = spaces.first(where: { $0.id != id && $0.id != spaceID && sharesPinPages(in: $0.id) }) {
            var destination = parked[next.id] ?? loadRow(next.id)
            let live = ownedPins(in: id, matching: sharedPinsByID(destination.tabs))
            exchangePins(into: &destination, using: live)
            parked[next.id] = destination
            sharedPinOwner = next.id
        } else if sharedPinOwner == id, id != spaceID {
            // No space left to take them: nobody holds them now.
            sharedPinOwner = nil
        }
        guard let row = parked[id] else { return }
        if let floating, row.tabs.contains(where: { $0.id == floating }) { land(covering: false) }
        if let pictured, row.tabs.contains(where: { $0.id == pictured }) { unpicture() }
        for tab in parked.removeValue(forKey: id)?.tabs ?? [] { tab.close() }
    }

    /// A space deleted in another window: this window's row there goes.
    func forget(space id: UUID) {
        closeParkedSpace(id)
        record.rows[id.uuidString] = nil
    }
}

/// One space-triggered lift can be in flight while WebKit answers.
struct SpaceFloatRequest {
    private(set) var pending: UUID?

    mutating func begin() -> UUID? {
        guard pending == nil else { return nil }
        let id = UUID()
        pending = id
        return id
    }

    @discardableResult mutating func finish(_ id: UUID) -> Bool {
        guard pending == id else { return false }
        pending = nil
        return true
    }
}
