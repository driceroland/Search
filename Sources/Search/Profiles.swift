import AppKit
import SwiftUI
import WebKit

// Profiles: whole separate browsers in one app, as in Chrome, Safari and
// Arc. A profile holds its own spaces (and so their tabs, pins and groups),
// its own cookies, sign-ins and site storage, its own history, and its own
// or a shared bookmark collection. A window belongs to one profile for its whole life, as in
// Chrome and Safari: its column shows that profile's spaces and nothing of
// any other's — not their dots, not ⌃1–⌃9, not ⌃Tab, not Move to Space,
// not the history the field offers. With Settings › Profiles in one window
// on, the windows of several profiles take turns in one place instead, and
// the space's menu, ⌃1–⌃9 and the swipe reach every profile's spaces (see
// OneWindow.swift); each window still holds its own profile's alone.
//
// There is always one, "Personal": everything there was before profiles,
// left where it was — the same store, files and spaces — so nobody's data
// moves. Until a second one is made in Settings › Tabs › Profiles, nothing
// about profiles shows anywhere.
//
// Shared by every profile, on purpose: the settings, the extensions (one
// WKWebExtensionController for the app; one per profile would run each
// extension's worker once per profile), the passwords in the keychain (as
// Safari's profiles share theirs), and the icons of sites. Each has its own
// downloads list and downloads button (Loot.of, Fetches.gauge), and each but
// Personal may have a folder of its own for them (Settings › General › Save
// to). Never synced anywhere.

struct Profile: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    /// Its first space: what a window of the profile shows with spaces
    /// off. Any space can be deleted while the profile keeps another; the
    /// home's going makes the next one in the order the home (Personal's
    /// too, kept in profiles.json; an older Search reads the first back).
    var home: UUID
    /// Where its downloads land, when not Personal's folder (Settings'
    /// own, prefs.downloads). Never set for Personal; a space's own
    /// folder still comes first.
    var downloads: String? = nil

    /// Nil keeps the historical per-profile file. A value points at another
    /// profile's collection; the setting travels in that profile's Sync scope.
    var sharedBookmarks: UUID? = nil

    var bookmarksCollection: UUID { sharedBookmarks ?? id }

    static let personalID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1") ?? UUID()
    var isPersonal: Bool { id == Profile.personalID }
    static let personal = Profile(id: personalID, name: "Personal", home: Space.firstID)
}

@MainActor
final class Profiles: ObservableObject {
    static let shared = Profiles()

    /// Every profile, in the order the user put them: Personal first
    /// unless moved (see move). The order is profiles.json's own.
    @Published private(set) var list: [Profile]

    private init() { list = Profiles.read() }

    /// More than one: only then does anything about profiles show.
    var several: Bool { list.count > 1 }

    func profile(_ id: UUID) -> Profile { list.first { $0.id == id } ?? .personal }

    // MARK: - the file

    private nonisolated static var file: URL { Store.file("profiles.json") }

    nonisolated static func read() -> [Profile] {
        var saved: [Profile] = []
        if let data = try? Data(contentsOf: file) {
            if let list = try? JSONDecoder().decode([Profile].self, from: data) {
                saved = list
            } else {
                // Read as none, every other profile and its spaces were out
                // of reach (idea 1458): set aside, the newest copy that
                // reads brought back.
                let kept = Store.recover(file) { (try? JSONDecoder().decode([Profile].self, from: $0)) != nil }
                saved = kept.flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
            }
        }
        let personal = saved.first(where: \.isPersonal).map {
            Profile(id: Profile.personalID, name: $0.name, home: $0.home, sharedBookmarks: $0.sharedBookmarks)
        } ?? .personal
        let others = saved.filter { !$0.isPersonal }
        // Where Personal stands in the file is where it was moved to; a file
        // without it (only ever written by hand) has it first.
        guard let at = saved.firstIndex(where: \.isPersonal) else { return [personal] + others }
        var list = others
        list.insert(personal, at: min(saved[..<at].filter { !$0.isPersonal }.count, list.count))
        return list
    }

    private func write() {
        let snapshot = list
        // A list with only Personal, named as it always was, is no file at all.
        if snapshot.count == 1, snapshot[0] == .personal {
            try? FileManager.default.removeItem(at: Profiles.file)
            return
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: Profiles.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        Backups.before(replacing: Profiles.file, with: data.count)
        if (try? data.write(to: Profiles.file, options: .atomic)) != nil { Backups.wrote(Profiles.file, data) }
    }

    // MARK: - what each holds

    /// Each profile's own store, made once: WebKit shares processes between
    /// views that ask for the same store object.
    private static var stores: [UUID: WKWebsiteDataStore] = [:]

    /// The cookies and sign-ins its spaces share. Personal's is the store
    /// there always was; any other's is WebKit's store under the profile's
    /// own identifier.
    static func store(_ id: UUID) -> WKWebsiteDataStore {
        if id == Profile.personalID {
            let shared = Store.websites
            BrowserProxy.shared.attach(shared)
            return shared
        }
        if let made = stores[id] { return made }
        let made = WKWebsiteDataStore(forIdentifier: id)
        if Store.keepsSignIns { Store.followSignIns(made) } else { Store.followCookies(made) }
        BrowserProxy.shared.attach(made)
        stores[id] = made
        return made
    }

    /// The profile stores made so far, Personal's aside.
    static var madeStores: [WKWebsiteDataStore] { Array(stores.values) }

    private static var histories: [UUID: History] = [:]
    private static var bookmarkLists: [UUID: Bookmarks] = [:]

    /// Its history: Personal's in history.json, as always; another's in a
    /// file of its own.
    static func history(_ id: UUID) -> History {
        if let made = histories[id] { return made }
        let made = History(file: id == Profile.personalID ? "history.json" : "history-\(id.uuidString).json")
        histories[id] = made
        return made
    }

    /// Quitting: every history made so far, written now.
    static func flushHistories() {
        for history in histories.values { history.flush() }
    }

    static func bookmarks(_ id: UUID) -> Bookmarks {
        let collection = shared.profile(id).bookmarksCollection
        return bookmarks(collection: collection)
    }

    /// The collection's file, whether or not a profile currently uses it.
    static func bookmarks(collection: UUID) -> Bookmarks {
        if let made = bookmarkLists[collection] { return made }
        let made = Bookmarks(file: bookmarksFile(collection))
        bookmarkLists[collection] = made
        return made
    }

    private static func bookmarksFile(_ collection: UUID) -> String {
        collection == Profile.personalID ? "bookmarks.json" : "bookmarks-\(collection.uuidString).json"
    }

    /// Point a profile at its own bookmarks again (`nil`) or at another
    /// profile's collection. The existing files remain available if it is
    /// later switched back.
    func useBookmarks(of profile: UUID, collection: UUID?) {
        guard let at = list.firstIndex(where: { $0.id == profile }) else { return }
        let target = collection == profile ? nil : collection
        guard list[at].sharedBookmarks != target else { return }
        list[at].sharedBookmarks = target
        write()
        let bookmarks = Profiles.bookmarks(profile)
        for browser in Browsers.all where browser.profileID == profile { browser.bookmarks = bookmarks }
        NotificationCenter.default.post(name: Profiles.bookmarksChanged, object: nil)
    }

    static let bookmarksChanged = Notification.Name("SearchProfileBookmarksChanged")

    // MARK: - making, renaming, deleting

    /// A new profile and its first space, which shares the profile's own
    /// store: signed out of everything, with nothing in its history.
    /// `home`: the space it starts with, for one made by an import.
    @discardableResult
    func add(named name: String, home: Space? = nil) -> Profile {
        let id = UUID()
        var space = home ?? Space(id: UUID(), name: name, colour: 0, icon: "house")
        space.profile = id
        space.sharesSignIns = true
        let made = Profile(id: id, name: name, home: space.id)
        list.append(made)
        write()
        Spaces.write(Spaces.read() + [space])
        return made
    }

    /// A profile's own downloads folder, or nil to go back to Personal's.
    func setDownloads(_ id: UUID, to folder: URL?) {
        guard id != Profile.personalID, let at = list.firstIndex(where: { $0.id == id }) else { return }
        list[at].downloads = folder?.path
        write()
    }

    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let at = list.firstIndex(where: { $0.id == id }) else { return }
        list[at].name = name
        write()
    }

    /// One place to the left (-1) or right (1), with its spaces: the order
    /// of the space's menu, ⌃1–⌃9 and the swipe with profiles in one window.
    func move(_ id: UUID, by step: Int) {
        guard let at = list.firstIndex(where: { $0.id == id }), list.indices.contains(at + step) else { return }
        list.swapAt(at, at + step)
        write()
    }

    /// Its home deleted: the space that takes its place.
    func rehome(_ id: UUID, to space: UUID) {
        guard let at = list.firstIndex(where: { $0.id == id }), list[at].home != space else { return }
        list[at].home = space
        write()
    }

    /// A profile and all it holds, gone: its windows close, its spaces go
    /// with their tabs and pins, and its cookies, sign-ins, site data,
    /// and history are erased from this Mac. A bookmark collection shared
    /// with another profile stays. Personal stays.
    func delete(_ id: UUID) {
        guard id != Profile.personalID, list.contains(where: { $0.id == id }) else { return }
        // Never left without a window: one of Personal's first, if no other
        // profile has one open.
        if Browsers.all.contains(where: { $0.profileID == id && $0.isOpen }),
           !Browsers.all.contains(where: { $0.profileID != id && $0.isOpen && !$0.isPopup }) {
            Browsers.open(profile: Profile.personalID)
        }
        for browser in Browsers.all where browser.profileID == id { Browsers.discard(browser) }
        OneWindow.tidy()
        let all = Spaces.read()
        let gone = all.filter { $0.profileID == id }
        Spaces.write(all.filter { $0.profileID != id })
        for space in gone {
            Session.erase(space: space.id, .forGood)
            Pins.forget(space.id)
            // A space with sign-ins of its own has a store of its own.
            if space.sharesSignIns != true { Spaces.erase(space.id) }
        }
        Pins.forgetShared(of: id)
        // Their tabs and pins as Backups kept them go too.
        Backups.forget(spaces: gone.map(\.id))
        Spaces.eraseStore(Profiles.stores.removeValue(forKey: id), id: id)
        Profiles.histories.removeValue(forKey: id)?.retire()
        let collection = profile(id).bookmarksCollection
        Archive.forget(profile: id)
        // Never opened this run: their files go all the same.
        Disk.remove(Store.file("history-\(id.uuidString).json"))
        Shared.forgetDownloadAddresses(of: id)
        Loot.forget(profile: id)
        Store.settings.removeObject(forKey: "space.current.\(id.uuidString)")
        list.removeAll { $0.id == id }
        write()
        if !list.contains(where: { $0.bookmarksCollection == collection }) {
            let file = Profiles.bookmarksFile(collection)
            if let bookmarks = Profiles.bookmarkLists.removeValue(forKey: collection) {
                bookmarks.retire()
            } else if collection != Profile.personalID {
                Disk.remove(Store.file(file))
                Backups.forgetBookmarks(of: file)
            }
        }
    }

    /// The spaces a profile holds, for Settings.
    func spaces(of id: UUID) -> [Space] { Spaces.read(profile: id) }
}

extension Profiles {
    /// Profile 1–9 (Settings › Shortcuts): the Nth in the profiles' order,
    /// as File › Profile would bring it. Nothing past the last (#1437).
    static func go(index: Int, from browser: Browser) {
        let list = shared.list
        guard shared.several, list.indices.contains(index), list[index].id != browser.profileID else { return }
        Browsers.open(profile: list[index].id)
    }

    /// Next Profile and Previous Profile: the one after or before this
    /// window's, round from the last to the first (#1437).
    static func step(_ step: Int, from browser: Browser) {
        let list = shared.list
        guard shared.several, let here = list.firstIndex(where: { $0.id == browser.profileID }) else { return }
        go(index: (here + step + list.count) % list.count, from: browser)
    }
}

extension Browsers {
    /// A window of this profile: the one already open in front, or a new
    /// one at the space it was last in, its tabs read back from the
    /// profile's own files when no window of it is open.
    /// With profiles in one window, the profile's window takes the place of
    /// the one in front instead (see OneWindow.swift).
    @discardableResult
    static func open(profile id: UUID) -> Browser {
        if OneWindow.on, let here = front, here.isOpen, here.regularWindow, here.profileID != id {
            return join(profile: id, from: here)
        }
        if let open = all.last(where: { $0.profileID == id && ($0.isOpen || $0.tucked) && $0.regularWindow }) {
            show(open)
            return open
        }
        let browser = Browser(record: WindowRecord(space: lastSpace(profile: id)))
        open(browser, frame: nil)
        return browser
    }

    /// The space a profile's window was last in, or its home.
    static func lastSpace(profile id: UUID) -> UUID {
        Store.settings.string(forKey: "space.current.\(id.uuidString)").flatMap(UUID.init)
            .flatMap { last in Spaces.read(profile: id).first { $0.id == last }?.id }
            ?? Profiles.shared.profile(id).home
    }
}

// MARK: - the switcher

/// The profile this window is in, as a letter in a circle: beside the
/// space's icon, only once there is more than one profile. A click opens
/// the list; choosing another brings its window, as in Chrome.
struct ProfileBadge: View {
    /// Its width in the row across the top.
    static let width: CGFloat = 26

    @ObservedObject var browser: Browser
    @ObservedObject var profiles = Profiles.shared
    @State private var hovering = false

    private var name: String { profiles.profile(browser.profileID).name }

    var body: some View {
        Button { ProfileMenu.show(for: browser) } label: {
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                .frame(width: 17, height: 17)
                .background(Circle().strokeBorder(hovering ? Palette.ink.opacity(0.5) : Palette.muted.opacity(0.6), lineWidth: 1.2))
                .frame(width: Self.width, height: Self.width)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering ? Palette.hover : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Profile: \(name)")
        .accessibilityLabel("Profile \(name)")
        .animation(Motion.quick, value: hovering)
    }
}

/// The badge's menu: every profile, this window's checked, then New Profile….
@MainActor
enum ProfileMenu {
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }
    private static var actions: [Action] = []

    private static func item(_ title: String, checked: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run)
        actions.append(action)
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: "")
        item.target = action
        item.state = checked ? .on : .off
        return item
    }

    /// Its items, for the badge's menu and the dot's.
    static func items(for browser: Browser) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for profile in Profiles.shared.list {
            items.append(item(profile.name, checked: profile.id == browser.profileID) {
                if profile.id != browser.profileID { Browsers.open(profile: profile.id) }
            })
        }
        items.append(.separator())
        items.append(item("New Profile…") { askNew() })
        return items
    }

    static func show(for browser: Browser) {
        actions = []
        let menu = NSMenu()
        for entry in items(for: browser) { menu.addItem(entry) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Its name, then a window of its own.
    static func askNew() {
        Ask.name("New Profile", detail: OneWindow.on
                    ? "A separate set of spaces with its own sign-ins and history. Bookmarks can be shared."
                    : "A separate set of spaces with its own sign-ins and history, in a window of its own. Bookmarks can be shared.",
                 placeholder: "Work", confirm: "Create") { name in
            let made = Profiles.shared.add(named: name)
            Browsers.open(profile: made.id)
        }
    }
}

// MARK: - Settings

/// Settings › Spaces & Pins: once there is more than one profile, each
/// with its spaces, arrows to move it, Open, Rename… and Delete…, under the
/// Profiles row. The order is the one profiles keep everywhere else.
struct ProfileList: View {
    @ObservedObject var browser: Browser
    @ObservedObject var profiles = Profiles.shared

    var body: some View {
        if profiles.several {
            ForEach(Array(profiles.list.enumerated()), id: \.element.id) { index, profile in
                Rule()
                ProfilesSettings.Row(profile: profile, current: profile.id == browser.profileID,
                                     spaces: profiles.spaces(of: profile.id).map(\.name),
                                     index: index, count: profiles.list.count)
            }
        }
    }
}

private struct OrderButtons: View {
    let name: String
    let index: Int
    let count: Int
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            button("chevron.up", label: "Move \(name) up", enabled: index > 0, step: -1)
            button("chevron.down", label: "Move \(name) down", enabled: index + 1 < count, step: 1)
        }
    }

    private func button(_ symbol: String, label: String, enabled: Bool, step: Int) -> some View {
        Button { move(step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Profiles in a card of its own.
struct ProfilesSettings: View {
    @ObservedObject var browser: Browser
    @ObservedObject var profiles = Profiles.shared

    var body: some View {
        Card {
            Line("Profiles", "Separate sets of spaces, each with its own sign-ins and history, in windows of their own. Bookmark collections can be shared. Extensions, passwords and settings are shared.") {
                Pill("New Profile…") { ProfileMenu.askNew() }
            }
            ProfileList(browser: browser)
        }
    }

    struct Row: View {
        let profile: Profile
        let current: Bool
        let spaces: [String]
        let index: Int
        let count: Int
        @ObservedObject var icloud = ICloudSync.shared

        var body: some View {
            Line(profile.name + (current ? " — this window" : ""), spaces.joined(separator: ", ")) {
                HStack(spacing: 6) {
                    bookmarksMenu
                    if count > 1 {
                        OrderButtons(name: profile.name, index: index, count: count) { step in
                            Profiles.shared.move(profile.id, by: step)
                        }
                    }
                    if !current { Pill("Open") { Browsers.open(profile: profile.id) } }
                    Pill("Rename…") {
                        Ask.name("Rename Profile", placeholder: profile.name, initial: profile.name, confirm: "Rename") {
                            Profiles.shared.rename(profile.id, to: $0)
                        }
                    }
                    if !profile.isPersonal {
                        Pill("Delete…", tint: .red) {
                            Ask.sure("Delete “\(profile.name)”?",
                                     detail: "Its windows close, its spaces go with their tabs and pins, and its cookies, sign-ins and history are erased from this Mac. A bookmark collection shared with another profile stays.",
                                     confirm: "Delete", returnCancels: true) {
                                Profiles.shared.delete(profile.id)
                            }
                        }
                    }
                }
            }
        }

        private var bookmarksMenu: some View {
            let collection = profile.bookmarksCollection
            let source = Profiles.shared.list.first { $0.id == collection }
            let used = Set(Profiles.shared.list.map(\.bookmarksCollection))
            let cloudCollections = icloud.bookmarkCollectionIDs.filter { !used.contains($0) }
            return Menu {
                Button {
                    Profiles.shared.useBookmarks(of: profile.id, collection: nil)
                } label: {
                    bookmarkChoice(profile.name + "’s bookmarks", selected: collection == profile.id)
                }
                if source == nil, collection != profile.id {
                    Button {} label: {
                        bookmarkChoice("Shared collection \(collection.uuidString.prefix(8))", selected: true)
                    }
                    .disabled(true)
                }
                ForEach(Profiles.shared.list.filter { $0.id != profile.id }) { candidate in
                    Button {
                        Profiles.shared.useBookmarks(of: profile.id, collection: candidate.bookmarksCollection)
                    } label: {
                        bookmarkChoice(candidate.name + "’s bookmarks", selected: collection == candidate.bookmarksCollection)
                    }
                }
                if !cloudCollections.isEmpty {
                    Divider()
                    ForEach(cloudCollections, id: \.self) { cloudCollection in
                        Button {
                            Profiles.shared.useBookmarks(of: profile.id, collection: cloudCollection)
                        } label: {
                            bookmarkChoice("iCloud collection \(cloudCollection.uuidString.prefix(8))",
                                           selected: collection == cloudCollection)
                        }
                    }
                }
            } label: {
                Text("Bookmarks: \(collection == profile.id ? "This profile" : (source?.name ?? "Shared \(collection.uuidString.prefix(8))"))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Palette.ground, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .help("Choose which bookmark collection this profile uses")
        }

        private func bookmarkChoice(_ title: String, selected: Bool) -> some View {
            HStack {
                Text(title)
                Spacer()
                if selected { Image(systemName: "checkmark") }
            }
        }
    }
}
