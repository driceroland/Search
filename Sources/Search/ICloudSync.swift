import AppKit
import CloudKit
import Combine
import CryptoKit
import IOKit

// Sync with iCloud: the same open tabs, pins, spaces, bookmarks and a few
// settings on this Mac, Search on the iPhone, and other Macs, through the
// person's own iCloud. On for a new install once the welcome is left, off
// for anyone who had Search before until they turn it on (SyncDefault.swift;
// Settings › General › Sync with iCloud, or the What's New card). The rules
// are SYNC.md, here and in the Search-iOS repository, followed to the
// letter: change it there and here, or not at all.
//
//   - CloudKit container iCloud.com.officecommun.search, the private
//     database, one zone "Search", one record type "Item". CKSyncEngine.
//   - A record's name says what it holds: device.<uuid> (one device's open
//     tabs), pins.<space>, pinfolders.<space> (the folders a space's pinned
//     rows are in, see PinFolders.swift), spaces, bookmarks, settings. A
//     record name a build doesn't know is kept and never applied, so a
//     Search from before pinfolders (1.0.16 and older) and the iPhone pass
//     it over and leave it be. Its JSON goes in
//     encryptedValues["data"]; "at" is when the device that wrote it changed
//     it. No other field, ever.
//   - The latest write wins, record by record. Joining merges: the first
//     fetch comes before anything goes up, pins and bookmarks here are added
//     to iCloud's, and iCloud's settings win. Nothing is sent that is the
//     same JSON as the last one written or read (no echo).
//   - A record is written again over the last version read: this Mac's own
//     fields as it has them, anyone else's riding along untouched.
//   - Search's zone deleted (Delete Search's data from iCloud, anywhere):
//     sync turns off here and says why; nothing is put back.
//
// Only the Personal profile syncs: its spaces, each space's own pins, its
// bookmarks; the pins every space shows (Settings › Spaces & Pins) stay on
// this Mac. Open tabs go up as one list, every window's of every space,
// never a private tab, never a pinned one (pins travel as pins). History,
// passwords, cookies and site data never sync.
//
// The folder sync (Sync.swift, "Sync Macs through a folder") is the other way
// to do part of this, and both can be on: such a Mac is the
// bridge between Macs on another iCloud account, through the folder, and
// the iPhone and the Macs on its own iCloud. Each takes the other's changes
// as this Mac's own and passes them on. They can't take turns undoing each
// other: both compare values, send only what differs from what they last
// agreed, and stamp a change with when it happened here, so once this Mac
// has a value both settle on it. Open tabs stay with iCloud: the folder
// never carried them.
//
// CloudKit needs the iCloud entitlements, which need a provisioning profile
// that carries the container. build.sh signs with them only when the
// profile does; a build without them says so in Settings and never touches
// CloudKit (creating a CKContainer there would end the app). Test runs
// (SEARCH_PROBE) never do either.

// MARK: - the shapes SYNC.md adds to the Mac's own (PinDef, Bookmark, Space)

/// One device's open tabs, as the other devices see them.
struct DeviceTabs: Codable, Equatable {
    struct Page: Codable, Equatable, Hashable {
        var url: String
        var title: String
        /// The tab group it is in on that device (idea 1093), one of
        /// `groups`. Absent for a tab in none, and from a device that has
        /// no groups or a Search from before them, which reads it as none.
        var group: UUID? = nil
    }

    /// A tab group on that device: its tabs are the pages that name it, in
    /// the order `tabs` has them.
    struct Group: Codable, Equatable, Hashable {
        var id: UUID
        var name: String
        /// Its colour's number, as the Mac's TabGroup keeps it; absent: none.
        var colour: Int? = nil
        var collapsed: Bool? = nil
    }

    var name: String
    /// "ios" or "macos".
    var platform: String
    var at: Date
    var tabs: [Page]
    /// Absent while no tab is in a group (or groups are off there), so a
    /// device without them writes the same JSON it always has.
    var groups: [Group]? = nil

    /// The pages by group, in the groups' order, then those in none; a
    /// page naming a group the list doesn't have is in none.
    var sections: [(group: Group?, pages: [Page])] {
        let known = groups ?? []
        let ids = Set(known.map(\.id))
        let grouped = known.map { group in (group: Optional(group), pages: tabs.filter { $0.group == group.id }) }
            .filter { !$0.pages.isEmpty }
        let loose = tabs.filter { $0.group.map { !ids.contains($0) } ?? true }
        return grouped + (loose.isEmpty ? [] : [(group: nil, pages: loose)])
    }
}

/// The settings every device shares, and only these.
struct SharedSettings: Codable, Equatable {
    /// Engine's raw value.
    var engine: String?
    /// The custom engine's template.
    var custom: String?
    /// The custom engine's suggestions address: https, with %s where the
    /// words go. Nil or empty, and it has none, as before.
    var suggest: String? = nil
    /// Look's raw value.
    var look: String?
}

// MARK: - what is kept between launches

/// What sync remembers: when each record last changed, its last JSON (in
/// this app's canonical encoding), the server's fields for each record, and
/// the engine's place. Pure: the rules live here and are tested here.
struct ICloudLedger: Codable, Equatable {
    var device = UUID().uuidString
    /// The first full fetch is done: from then on, what changes here goes up.
    var joined = false
    var at: [String: Date] = [:]
    var values: [String: Data] = [:]
    /// Each record's system fields, archived (CKRecord.encodeSystemFields),
    /// so a save isn't taken for a stranger's.
    var fields: [String: Data] = [:]
    /// CKSyncEngine.State.Serialization, encoded.
    var state: Data?
    /// Kept by a build that applies pinfolders records. A ledger kept by
    /// one from before (1.0.16) may hold such records, read and set aside:
    /// they are merged in once, before anything goes up (ICloudSync.catchUp).
    /// Optional, so a ledger without it still reads, and an older build
    /// reading this one passes it over.
    var folders: Bool?
    /// Which Mac kept this ledger: ThisMac.fingerprint, a hash, never the
    /// hardware UUID itself, and never sent anywhere. Optional, so a ledger
    /// from before it still reads.
    var mac: String?
    /// The spaces, by id, in the last `spaces` list this Mac and iCloud
    /// agreed on (taken from it, or saved in it): the base a conflict over
    /// the list is merged against, so a space added on one Mac isn't taken
    /// away by another Mac's list written before it saw it. Optional, so a
    /// ledger without it still reads; without it there is no merge, and
    /// the latest list wins as before.
    var spacesAgreed: [UUID]?
    var bookmarks: BookmarkSync?
    /// The records iCloud hasn't confirmed as they are here. `values` alone
    /// can't say: a value offered is kept at once, so one iCloud refused (a
    /// full iCloud) looked sent, and never went again. Optional, so a ledger
    /// without it still reads (see `unconfirmed`).
    var unsent: Set<String>?

    var deviceKey: String { "device." + device }

    /// This ledger, as `mac`'s own. One that came from another Mac
    /// (Migration Assistant, a backup restored on a new Mac) carries that
    /// Mac's device id, and the two would take each other's tabs for their
    /// own and never see each other: it starts again as a new device,
    /// joining, as turning sync on does. What is on this Mac stays; the
    /// other Mac's record in iCloud is left alone. A ledger from before the
    /// fingerprint is taken as this Mac's.
    func claimed(by mac: String?) -> ICloudLedger {
        guard let mac, self.mac != mac else { return self }
        if self.mac == nil {
            var mine = self
            mine.mac = mac
            return mine
        }
        return ICloudLedger(folders: true, mac: mac)
    }

    /// Something here, offered: true when it differs from the last JSON
    /// written or read, and is now stamped and due to go up. Nothing before
    /// the first fetch.
    mutating func offer(_ key: String, _ data: Data, now: Date) -> Bool {
        guard joined, values[key] != data else { return false }
        values[key] = data
        at[key] = now
        return true
    }

    enum Arrival: Equatable {
        /// Ours is newer: ignored, and ours goes up again.
        case stale
        /// Taken: kept, and applied here.
        case taken
    }

    /// A record from iCloud. `canonical` is its JSON as this app writes it.
    mutating func arrive(_ key: String, canonical: Data, at stamp: Date) -> Arrival {
        if let ours = at[key], ours > stamp, values[key] != nil { return .stale }
        values[key] = canonical
        at[key] = stamp
        return .taken
    }

    /// A save refused because the server has another version: true when
    /// ours is the newer one and goes up again over it.
    func oursWins(_ key: String, serverAt: Date) -> Bool {
        guard let ours = at[key], values[key] != nil else { return false }
        return ours > serverAt
    }

    mutating func removed(_ key: String) {
        values[key] = nil
        at[key] = nil
        fields[key] = nil
        unsent?.remove(key)
    }

    /// For a ledger from before `unsent`: the records this Mac may have
    /// written that iCloud never had, by the server's own date in their
    /// fields (none: never saved). One too many costs a save that changes
    /// nothing: it goes up with the date it had, over the version last read
    /// only. Bookmarks need no dates: BookmarkSync keeps what iCloud has.
    @MainActor func unconfirmed(modified: (Data) -> Date?) -> Set<String> {
        Set(values.keys.filter { key in
            if ICloudMerge.bookmarksPart(key) != nil {
                return bookmarks.map { $0.agreed[key] != values[key] } ?? false
            }
            guard key == deviceKey || key == "spaces" || key == "settings"
                    || key.hasPrefix("pins.") || key.hasPrefix("pinfolders.") else { return false }
            guard let saved = fields[key].flatMap(modified) else { return true }
            return (at[key] ?? .distantPast) > saved
        })
    }

    /// Everything forgotten but which device this is.
    func fresh() -> ICloudLedger { ICloudLedger(device: device, folders: true, mac: mac) }
}

/// Something that tells this Mac from one set up from it with Migration
/// Assistant, which copies Search's files and settings: a hash of the
/// hardware UUID, salted, cut short. Kept only beside the sync ids, on this
/// Mac; nil where IOKit says nothing.
enum ThisMac {
    nonisolated static let fingerprint: String? = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let uuid = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String, !uuid.isEmpty else { return nil }
        return hash(uuid)
    }()

    nonisolated static func hash(_ uuid: String) -> String {
        SHA256.hash(data: Data(("search.sync.mac:" + uuid).utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - the rules, worked out

enum ICloudMerge {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    static func encode<T: Encodable>(_ value: T) -> Data? { try? encoder.encode(value) }

    /// What a record holds, for passing through what this Mac doesn't know.
    enum Shape {
        case device, pins, folders, bookmarks, spaces, settings
    }

    /// The fields each shape's Mac type writes: its own, which it sets or
    /// clears. Any other field in a record is someone else's and rides
    /// along untouched (SYNC.md, "Fields a device doesn't know ride along").
    /// ICloudSyncTests checks these against the types themselves.
    static let known: [Shape: Set<String>] = [
        .pins: ["id", "letter", "home", "title", "name", "listed", "folder", "pair"],
        .folders: ["id", "name", "parent", "feed", "color"],
        .bookmarks: ["id", "title", "url", "children"],
        .spaces: ["id", "name", "colour", "icon", "sharesSignIns", "downloads", "profile", "gradient", "strength"],
        .settings: ["engine", "custom", "suggest", "look"],
    ]

    /// JSON as both apps compare it: sorted keys, by one writer, so what was
    /// read and what goes up are alike byte for byte when they say the same.
    static func canonical(_ data: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed])
    }

    /// This Mac's value as it goes up: its own fields as it has them, laid
    /// over the last version written or read, so fields it doesn't know
    /// stay as they were. A pin, a bookmark or a space is matched by id;
    /// a bookmark wherever it now is in the tree.
    static func outgoing<T: Encodable>(_ value: T, over last: Data?, shape: Shape) -> Data? {
        guard let data = encode(value) else { return nil }
        guard shape != .device, let keys = known[shape], let last,
              let before = try? JSONSerialization.jsonObject(with: last),
              let mine = try? JSONSerialization.jsonObject(with: data)
        else { return canonical(data) }

        func keep(_ mine: [String: Any], _ before: [String: Any]?) -> [String: Any] {
            var out = mine
            for (key, value) in before ?? [:] where !keys.contains(key) { out[key] = value }
            return out
        }
        func byID(_ list: Any?) -> [String: [String: Any]] {
            var out: [String: [String: Any]] = [:]
            func walk(_ nodes: [[String: Any]]) {
                for node in nodes {
                    if let id = node["id"] as? String { out[id] = node }
                    if shape == .bookmarks, let children = node["children"] as? [[String: Any]] { walk(children) }
                }
            }
            walk(list as? [[String: Any]] ?? [])
            return out
        }
        let merged: Any
        switch shape {
        case .settings:
            merged = keep(mine as? [String: Any] ?? [:], before as? [String: Any])
        case .pins, .folders, .spaces, .bookmarks:
            let old = byID(before)
            func each(_ nodes: [[String: Any]]) -> [[String: Any]] {
                nodes.map { node in
                    var out = keep(node, (node["id"] as? String).flatMap { old[$0] })
                    if shape == .bookmarks, let children = node["children"] as? [[String: Any]] { out["children"] = each(children) }
                    return out
                }
            }
            merged = each(mine as? [[String: Any]] ?? [])
        case .device:
            merged = mine
        }
        guard let out = try? JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return canonical(data) }
        return out
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? { try? JSONDecoder().decode(type, from: data) }

    // MARK: bookmarks in parts (idea 1423)

    /// What one record's data may hold before the bookmarks go in several:
    /// CloudKit refuses a record over about 1 MB (a Zen import of some
    /// thousand pages was past it, and nothing of it ever went up).
    static let recordBudget = 700_000

    /// The record of a part of the bookmarks: `bookmarks` is the first, as
    /// ever; the rest are `bookmarks.2`, `bookmarks.3`… (SYNC.md).
    static func bookmarksKey(_ part: Int) -> String { part <= 1 ? "bookmarks" : "bookmarks.\(part)" }

    /// Which part a record name is, or nil when it isn't one.
    static func bookmarksPart(_ key: String) -> Int? {
        if key == "bookmarks" { return 1 }
        guard key.hasPrefix("bookmarks."), let part = Int(key.dropFirst("bookmarks.".count)), part >= 2 else { return nil }
        return part
    }

    /// The bookmark parts kept, in order.
    static func bookmarksParts(in values: [String: Data]) -> [(key: String, data: Data)] {
        values.compactMap { key, data in bookmarksPart(key).map { ($0, key, data) } }
            .sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
    }

    private static func dump(_ object: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// The bookmarks as the records that hold them: one while they fit,
    /// exactly the record there always was. Past the budget they are cut in
    /// order, a folder too big for one carried on in the next part under the
    /// same id and name; each part is a list of bookmarks as the iPhone has
    /// always read (an iPhone that knows only the first sees the first).
    static func splitBookmarks(_ whole: Data, budget: Int = recordBudget) -> [Data] {
        guard whole.count > budget, let list = try? JSONSerialization.jsonObject(with: whole) as? [[String: Any]] else { return [whole] }
        func size(_ object: Any) -> Int { dump(object)?.count ?? 0 }
        var parts: [[[String: Any]]] = [[]]
        var used = 0
        /// How many of `path`'s folders the part under way already has open
        /// at its end.
        func open(_ path: [[String: Any]]) -> Int {
            var level = parts[parts.count - 1]
            var depth = 0
            for shell in path {
                guard let last = level.last, last["id"] as? String == shell["id"] as? String,
                      let kids = last["children"] as? [[String: Any]] else { break }
                level = kids
                depth += 1
            }
            return depth
        }
        func insert(_ leaf: [String: Any], _ path: ArraySlice<[String: Any]>, into list: inout [[String: Any]]) {
            guard let shell = path.first else { list.append(leaf); return }
            if list.last?["id"] as? String == shell["id"] as? String, list.last?["children"] != nil {
                var last = list.removeLast()
                var kids = last["children"] as? [[String: Any]] ?? []
                last["children"] = nil
                insert(leaf, path.dropFirst(), into: &kids)
                last["children"] = kids
                list.append(last)
            } else {
                var made = shell
                var kids: [[String: Any]] = []
                insert(leaf, path.dropFirst(), into: &kids)
                made["children"] = kids
                list.append(made)
            }
        }
        func place(_ leaf: [String: Any], through path: [[String: Any]]) {
            let shells = { (from: Int) in path[from...].reduce(0) { $0 + size($1) + 16 } }
            var cost = size(leaf) + 1 + shells(open(path))
            if used + cost > budget, used > 0 {
                parts.append([])
                used = 0
                cost = size(leaf) + 1 + shells(0)
            }
            insert(leaf, path[...], into: &parts[parts.count - 1])
            used += cost
        }
        func walk(_ nodes: [[String: Any]], through path: [[String: Any]]) {
            for node in nodes {
                if let kids = node["children"] as? [[String: Any]], !kids.isEmpty {
                    var shell = node
                    shell["children"] = nil
                    walk(kids, through: path + [shell])
                } else {
                    place(node, through: path)
                }
            }
        }
        walk(list, through: [])
        let out = parts.compactMap { dump($0) }
        return out.count == parts.count ? out : [whole]
    }

    /// The parts of the bookmarks, back as the one list they were cut from
    /// (a folder carried on in the next part is one folder again).
    static func joinBookmarks(_ parts: [Data]) -> Data? {
        guard parts.count > 1 else { return parts.first }
        func merge(_ into: inout [[String: Any]], _ more: [[String: Any]]) {
            for node in more {
                if let id = node["id"] as? String, let kids = node["children"] as? [[String: Any]],
                   let at = into.lastIndex(where: { $0["id"] as? String == id && $0["children"] != nil }) {
                    var host = into[at]
                    var have = host["children"] as? [[String: Any]] ?? []
                    host["children"] = nil
                    into[at]["children"] = nil
                    merge(&have, kids)
                    host["children"] = have
                    into[at] = host
                } else {
                    into.append(node)
                }
            }
        }
        var whole: [[String: Any]] = []
        for part in parts {
            guard let list = try? JSONSerialization.jsonObject(with: part) as? [[String: Any]] else { return nil }
            merge(&whole, list)
        }
        return dump(whole)
    }


    /// The tabs that go up: ordinary web pages, no pin, never a private tab,
    /// each address once.
    static func pages(_ tabs: [(url: URL?, title: String, shy: Bool, pinned: Bool)]) -> [DeviceTabs.Page] {
        pages(tabs.map { (url: $0.url, title: $0.title, shy: $0.shy, pinned: $0.pinned, group: nil) })
    }

    /// The same, each with the group it is in (idea 1093).
    static func pages(_ tabs: [(url: URL?, title: String, shy: Bool, pinned: Bool, group: UUID?)]) -> [DeviceTabs.Page] {
        var seen = Set<String>()
        return tabs.compactMap { tab in
            guard !tab.shy, !tab.pinned, let url = tab.url,
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  seen.insert(url.absoluteString).inserted
            else { return nil }
            return DeviceTabs.Page(url: url.absoluteString, title: tab.title, group: tab.group)
        }
    }

    /// The groups that go up with the pages: those a page that goes up is
    /// in, in the order the pages first name them, each once. Nil when
    /// there is none, so the record is the same JSON as before groups.
    static func groups(_ all: [TabGroup], for pages: [DeviceTabs.Page]) -> [DeviceTabs.Group]? {
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<UUID>()
        let out = pages.compactMap(\.group).compactMap { id -> DeviceTabs.Group? in
            guard seen.insert(id).inserted, let group = byID[id] else { return nil }
            return DeviceTabs.Group(id: group.id, name: group.name, colour: group.colour,
                                    collapsed: group.collapsed ? true : nil)
        }
        return out.isEmpty ? nil : out
    }

    /// Joining: iCloud's pins, then each of ours not already there by id or
    /// by address.
    /// A pin both have keeps the folder and the row it has here where
    /// iCloud's says none (idea 1608): a copy written by a device that
    /// doesn't know them, or one that had them flat, never takes a pin out
    /// of its folder on a Mac joining.
    static func union(pins theirs: [PinDef], _ ours: [PinDef]) -> [PinDef] {
        let kept = theirs.map { def -> PinDef in
            guard def.folder == nil || def.listed == nil,
                  let mine = ours.first(where: { $0.id == def.id }) ?? ours.first(where: { $0.home == def.home })
            else { return def }
            var def = def
            if def.listed == nil, mine.listed == true { def.listed = true }
            if def.folder == nil, def.listed == true, let folder = mine.folder { def.folder = folder }
            return def
        }
        return kept + ours.filter { mine in !theirs.contains { $0.id == mine.id || $0.home == mine.home } }
    }

    /// Joining: iCloud's spaces, then ours it doesn't have.
    /// Whether a spaces list takes away two or more of the spaces here
    /// (the first never counts: it is never taken away).
    static func dropsSeveral(theirs: [Space], before: [Space]) -> Bool {
        let kept = Set(theirs.map(\.id))
        return before.filter { !$0.isFirst && !kept.contains($0.id) }.count >= 2
    }

    static func union(spaces theirs: [Space], _ ours: [Space]) -> [Space] {
        theirs + ours.filter { mine in !theirs.contains { $0.id == mine.id } }
    }

    /// Two `spaces` lists written from the same agreed list (`agreed`, by
    /// id), each without the other's changes: the record is one list, so
    /// the newer would otherwise drop a space the older added (a space made
    /// on one Mac, deleted days later by another Mac renaming or adding one
    /// before it had fetched). A space both have stays, as the winner has
    /// it; one only one side has stays if it was added there (not agreed),
    /// and goes if it was agreed (deleted on the other side). In the
    /// winner's order, the other side's additions after. No `agreed`: none
    /// goes.
    static func merge(spaces winner: [Space], _ loser: [Space], agreed: Set<UUID>?) -> [Space] {
        let w = Set(winner.map(\.id)), l = Set(loser.map(\.id))
        func keeps(_ id: UUID) -> Bool {
            (w.contains(id) && l.contains(id)) || !(agreed?.contains(id) ?? false)
        }
        return winner.filter { keeps($0.id) } + loser.filter { !w.contains($0.id) && keeps($0.id) }
    }

    // MARK: pin folders

    /// The record of a space's pin folders: pinfolders.<space>.
    static func foldersKey(_ space: UUID) -> String { "pinfolders." + space.uuidString }

    /// A pin folder as it goes up: what it is and where, never how this
    /// Mac shows it. Whether it is folded stays on each Mac, as a tab
    /// group's does; a live folder's posts are fetched by each Mac itself
    /// (two Macs fetching a minute apart would otherwise take turns
    /// writing them).
    struct CloudFolder: Codable, Equatable {
        var id: UUID
        var name: String
        var parent: UUID?
        var feed: URL?
        var color: Int?
    }

    static func forCloud(_ folder: PinFolder) -> CloudFolder {
        CloudFolder(id: folder.id, name: folder.name, parent: folder.parent, feed: folder.feed, color: folder.color)
    }

    /// The folders iCloud has, made this Mac's: each one folded or not as
    /// it is here, and a live folder's posts kept while its feed is the
    /// same. `joining`: ours iCloud doesn't have yet come after, so a Mac
    /// joining loses none of its own.
    /// Whether another device's folders list takes every one of a space's
    /// folders here, or two or more at once (idea 1608): far likelier a
    /// Mac whose own list didn't read or hadn't come yet than folders
    /// deleted one after another elsewhere. Taken, the pins here would be
    /// left flat. Refused as an empty pins list is (#1764): ours stay and
    /// go back up. One folder deleted elsewhere still carries.
    static func dropsFolders(theirs: [PinFolder], mine: [PinFolder]) -> Bool {
        let kept = Set(theirs.map(\.id))
        let gone = mine.filter { !kept.contains($0.id) }.count
        return gone > 0 && (theirs.isEmpty || gone >= 2)
    }

    /// Whether pins that came are rows (idea 1457): on a Mac whose pinned
    /// rows were never switched either way, they show as rows, in their
    /// folders, as on the Mac that sent them, rather than as squares.
    static func bringsRows(_ defs: [PinDef]) -> Bool {
        defs.contains { $0.listed == true }
    }

    static func adopt(folders theirs: [PinFolder], local: [PinFolder], joining: Bool) -> [PinFolder] {
        var out = theirs.map { folder -> PinFolder in
            var folder = folder
            let mine = local.first { $0.id == folder.id }
            folder.collapsed = mine?.collapsed ?? false
            // Its place among the pins stays on each Mac too (CloudFolder
            // doesn't carry it), while it is in the same folder.
            folder.afterPin = mine.flatMap { $0.parent == folder.parent ? $0.afterPin : nil }
            folder.items = folder.feed != nil && mine?.feed == folder.feed ? mine?.items : nil
            return folder
        }
        if joining { out += local.filter { mine in !theirs.contains { $0.id == mine.id } } }
        return out
    }

    /// A space as it goes up: nothing only this Mac's (its downloads folder)
    /// and no profile (only Personal's go).
    static func forCloud(_ space: Space) -> Space {
        var space = space
        space.downloads = nil
        space.profile = nil
        return space
    }

    /// The spaces iCloud has, made this Mac's: each one's downloads folder,
    /// and whether it has sign-ins of its own, kept from here — a Mac's
    /// sign-ins are its own, and a space signed out or in here stays that
    /// way on this Mac; the first space never taken away.
    static func adopt(spaces theirs: [Space], local: [Space], home: UUID = Spaces.home(of: Profile.personalID)) -> [Space] {
        var out = theirs.map { space -> Space in
            var space = forCloud(space)
            if let mine = local.first(where: { $0.id == space.id }) {
                space.downloads = mine.downloads
                space.sharesSignIns = mine.sharesSignIns
            }
            return space
        }
        // Unless it was deleted here, and Personal's home is another space.
        if !out.contains(where: \.isFirst), home == Space.firstID {
            out.insert(local.first(where: \.isFirst) ?? Space.first(), at: 0)
        }
        return out
    }

    /// Pins from a device that doesn't know rows or pin folders (the
    /// iPhone's PinDef has neither): the ones here keep theirs, so a change
    /// made there doesn't undo how this Mac shows them. Only when nothing in
    /// what came says either.
    static func carryRows(_ incoming: [PinDef], raw: Data, local: [PinDef]) -> [PinDef] {
        guard let list = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]],
              !list.contains(where: { $0["listed"] != nil || $0["folder"] != nil })
        else { return incoming }
        return incoming.map { def in
            guard let mine = local.first(where: { $0.id == def.id }) else { return def }
            var def = def
            def.listed = mine.listed
            def.folder = mine.folder
            return def
        }
    }

    /// The space this Mac takes as Personal's home, if any (idea 1457).
    /// With spaces off a Mac shows only its home, and each Mac keeps its
    /// own: a Mac whose import replaced the first space (Browser.takeArc)
    /// has an imported space for home, a new Mac the first space. Its pins
    /// and pin folders came, but under a space this Mac never shows. So a
    /// Mac still on the first space, with nothing of its own pinned there,
    /// takes the first space of iCloud's `spaces` (the one the iPhone
    /// shows, SYNC.md) when that one holds pins or folders here, and is
    /// signed in as the first space is (the same store: no page reopens
    /// signed out). `holds`: whether a space has pins or pin folders here.
    ///
    /// Not only iCloud's very first: the first in its order that holds
    /// something here (1457, reopened). After Search's data is deleted from
    /// iCloud and sync turned on again, the Mac that turns on first joins an
    /// empty iCloud and its own empty first space goes up as `spaces`; the
    /// Mac with the pins, joining after, adds its spaces behind that one. The
    /// top of `spaces` is then this Mac's own empty home, and nothing moved.
    /// A space with nothing pinned or foldered here is never what another
    /// Mac shows, so it is passed over, as is one with sign-ins of its own.
    static func home(here: UUID, cloud: [Space], local: [Space], holds: (UUID) -> Bool) -> UUID? {
        guard here == Space.firstID, !holds(here) else { return nil }
        return cloud.first { top in
            guard top.id != here, let mine = local.first(where: { $0.id == top.id }) else { return false }
            return mine.sharesSignIns == true && holds(top.id)
        }?.id
    }

    @MainActor static func settings(_ prefs: Preferences) -> SharedSettings {
        SharedSettings(engine: prefs.engine.rawValue, custom: prefs.customEngine,
                       suggest: prefs.customSuggest, look: prefs.look.rawValue)
    }

    /// iCloud's settings here: only the four, and only values this build
    /// knows.
    @MainActor static func apply(_ settings: SharedSettings, to prefs: Preferences) {
        if let raw = settings.engine, let engine = Engine(rawValue: raw), engine != prefs.engine { prefs.engine = engine }
        if let custom = settings.custom, custom != prefs.customEngine { prefs.customEngine = custom }
        if let suggest = settings.suggest, suggest != prefs.customSuggest { prefs.customSuggest = suggest }
        if let raw = settings.look, let look = Look(rawValue: raw), look != prefs.look { prefs.look = look }
    }
}

// MARK: - the two sides it stands between

/// CloudKit, or a stand-in for it in the tests.
@MainActor
protocol ICloudEngine: AnyObject {
    func save(_ keys: [String])
    func delete(_ keys: [String])
    /// Everything new in iCloud: arrives through ICloudSync.arrived.
    func fetch() async throws
    func send() async throws
    /// Search's zone, gone from iCloud for every device.
    func eraseZone() async throws
    func account() async -> ICloudSync.Account
    /// The records still waiting to be saved, from this run or the last.
    func unsent() -> Set<String>
    func close()
}

extension ICloudEngine {
    func unsent() -> Set<String> { [] }
}

/// What sync reads and changes on this Mac, or a stand-in in the tests.
@MainActor
protocol ICloudLocal: AnyObject {
    var deviceName: String { get }
    func openTabs() -> [DeviceTabs.Page]
    /// The groups the open tabs are in (see ICloudMerge.groups).
    func openGroups(for pages: [DeviceTabs.Page]) -> [DeviceTabs.Group]?
    func spaces() -> [Space]
    /// `removing`: spaces here and not in `spaces` are deleted, as Delete
    /// Space does.
    func adopt(spaces: [Space], removing: Bool)
    func pins(_ space: UUID) -> [PinDef]
    func adopt(pins: [PinDef], space: UUID)
    /// A space's pin folders (PinFolders.swift), kept whether or not this
    /// Mac draws them: with Folders in pinned rows off they wait for the
    /// switch, as the folders this Mac made itself do.
    func pinFolders(_ space: UUID) -> [PinFolder]
    func adopt(pinFolders: [PinFolder], space: UUID)
    /// Pins came that are rows (ICloudMerge.bringsRows): pinned rows shown
    /// here, unless they were ever switched here, either way.
    func showRows()
    /// More than one space here, come from another Mac (idea 1457):
    /// spaces shown, unless they were ever switched here, either way.
    func showSpaces()
    func bookmarks() -> [Bookmark]
    func adopt(bookmarks: [Bookmark])
    /// Kept before sync takes `lost` of them away.
    func backUpBookmarks(_ roots: [Bookmark], lost: Int) throws
    func settings() -> SharedSettings
    func adopt(settings: SharedSettings)
    /// Whether spaces are on (Settings › Spaces): off, a window shows only
    /// Personal's home.
    var spacesOn: Bool { get }
    /// Personal's home: the space a window shows with spaces off.
    func home() -> UUID
    /// Personal's home moved to `space`, one this Mac has: the windows
    /// showing the old one go there with their open tabs, and the old one,
    /// left with nothing, goes, as an import leaves it (ICloudMerge.home).
    func take(home space: UUID)
}

extension ICloudLocal {
    /// None, for a stand-in that has no groups.
    func openGroups(for pages: [DeviceTabs.Page]) -> [DeviceTabs.Group]? { nil }
    func showRows() {}
    func showSpaces() {}
}

// MARK: - sync

@MainActor
final class ICloudSync: ObservableObject {
    static let shared = ICloudSync(
        local: MacSide(),
        defaults: Store.settings,
        file: Store.file("icloud.json"),
        // Never in a test run, and only in a build signed for it.
        available: !Store.testing && ICloudSync.entitled,
        makeEngine: { owner, state in CloudKitEngine(owner: owner, state: state) }
    )

    nonisolated static let containerID = "iCloud.com.officecommun.search"
    nonisolated static let zoneName = "Search"
    nonisolated static let recordType = "Item"
    nonisolated static let onKey = "icloud.sync"
    /// Why sync turned itself off, for the setting's line until it is
    /// turned on again.
    nonisolated static let offKey = "icloud.off"

    enum Account: Equatable {
        /// Not asked yet.
        case unknown
        case signedIn, signedOut, restricted
        /// Signed in to iCloud, with iCloud turned off for Search.
        case offForSearch
        /// CKAccountStatus.temporarilyUnavailable: the Apple Account wants
        /// something (terms, a password) before iCloud carries on.
        case needsAttention
        /// CKAccountStatus.couldNotDetermine, or asking failed: tried again
        /// later (`retryLater`).
        case unreachable
    }

    /// CloudKit's answer, as this Mac tells it. `signedInToICloud`: the
    /// Mac has an iCloud account at all (FileManager's ubiquity token), so
    /// "no account" for Search's container means iCloud is off for Search.
    nonisolated static func account(_ status: CKAccountStatus?, signedInToICloud: Bool) -> Account {
        guard let status else { return .unreachable }
        switch status {
        case .available: return .signedIn
        case .noAccount: return signedInToICloud ? .offForSearch : .signedOut
        case .restricted: return .restricted
        case .temporarilyUnavailable: return .needsAttention
        case .couldNotDetermine: return .unreachable
        @unknown default: return .unreachable
        }
    }

    /// Why it isn't syncing, under "Sync with iCloud" (idea 1330). None
    /// while signed in, or before iCloud has been asked.
    nonisolated static func line(_ account: Account) -> String? {
        switch account {
        case .signedIn, .unknown: return nil
        case .signedOut: return "Sign in to iCloud in System Settings"
        case .offForSearch: return "Turn on iCloud for Search in System Settings › Apple Account › iCloud"
        case .restricted: return "iCloud is restricted on this Mac"
        case .needsAttention: return "Your Apple Account needs attention in System Settings"
        case .unreachable: return "Couldn't reach iCloud. Trying again."
        }
    }

    /// The wait before the next try after iCloud couldn't be reached:
    /// 30 s, doubling, at most 15 min.
    nonisolated static func backoff(_ attempt: Int) -> TimeInterval {
        min(30 * pow(2, Double(min(attempt, 10))), 900)
    }

    /// The line under the row about which profile goes to iCloud: only
    /// with more than one profile. `elsewhere`: the window in front is
    /// another profile's, whose tabs, pins and bookmarks don't sync.
    nonisolated static func profileLine(several: Bool, name: String, elsewhere: Bool) -> String? {
        guard several else { return nil }
        return elsewhere ? "Syncs the \(name) profile · Switch to \(name) to sync" : "Syncs the \(name) profile"
    }

    /// Turned on in Settings.
    @Published private(set) var on: Bool
    /// The other devices' open tabs, by device id.
    @Published private(set) var others: [String: DeviceTabs] = [:]
    @Published private(set) var lastSynced: Date?
    @Published private(set) var problem: String?
    @Published private(set) var bookmarkProblem: String?
    @Published private(set) var account: Account = .unknown

    /// This build can: signed with the iCloud entitlements, not a test run.
    let available: Bool

    private(set) var ledger = ICloudLedger()
    private(set) var engine: ICloudEngine?
    private let local: ICloudLocal
    private let defaults: UserDefaults
    private let file: URL?
    private let makeEngine: (ICloudSync, Data?) -> ICloudEngine
    /// ThisMac.fingerprint, or a stand-in in the tests.
    private let mac: String?
    private var bag: Set<AnyCancellable> = []
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private var joining = false
    private var ticks = 0
    /// The next try after iCloud couldn't be reached, and how many came
    /// before it; one at a time.
    private var retry: DispatchWorkItem?
    private(set) var retries = 0
    /// The wait before that try, for the tests and the bench.
    private(set) var retryDelay: TimeInterval?
    /// Shrinks the waits in the tests.
    var retryScale: TimeInterval = 1

    init(local: ICloudLocal, defaults: UserDefaults, file: URL?, available: Bool,
         mac: String? = ThisMac.fingerprint,
         makeEngine: @escaping (ICloudSync, Data?) -> ICloudEngine) {
        self.local = local
        self.defaults = defaults
        self.file = file
        self.available = available
        self.mac = mac
        self.makeEngine = makeEngine
        ledger.mac = mac
        on = defaults.bool(forKey: ICloudSync.onKey)
    }

    /// Anything running, waiting or listening: nothing while it's off.
    var isScheduled: Bool { engine != nil || timer != nil || pending != nil || !bag.isEmpty }

    var joined: Bool { ledger.joined }

    // MARK: never from inside CloudKit's callbacks
    //
    // CloudKit stops the app ("Cannot await a call into CKSyncEngine from
    // within a delegate callback…") when a call that comes back to the
    // delegate is awaited inside one of its callbacks, and a plain Task
    // started from a callback counts as inside it: it inherits the
    // callback's context. Sign-in arrives as a callback, and joining
    // awaits a fetch. So all work that awaits the engine starts in a
    // detached task, and every awaited call into the engine is made from
    // one, whoever calls; what it changes here is changed on the main
    // actor, after.

    /// Work that awaits the engine, in a task of its own.
    private func detach(_ work: @escaping @MainActor (ICloudSync) async -> Void) {
        Task.detached { [weak self] in
            guard let self else { return }
            await work(self)
        }
    }

    /// One awaited call into the engine, in a task of its own.
    private static func outside<T>(_ call: @escaping @Sendable () async throws -> T) async throws -> T {
        try await Task.detached { try await call() }.value
    }

    /// The running process's own signature, as for passkeys
    /// (Preferences.entitledToPasskeys): the container, with CloudKit.
    nonisolated static var entitled: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let containers = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil)
        let services = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil)
        return ((containers as? [String]) ?? []).contains(containerID)
            && ((services as? [String]) ?? []).contains("CloudKit")
    }

    // MARK: on and off

    /// At launch: carries on if it was on.
    func start() {
        guard on, available, engine == nil else { return }
        var upgraded = false
        if let saved = load() {
            ledger = saved.claimed(by: mac)
            if ledger.joined {
                let cache = BookmarkSync.parts(ledger.values)
                if ledger.bookmarks == nil {
                    ledger.bookmarks = BookmarkSync(agreed: cache)
                    upgraded = true
                }
                // A list that didn't read here (#2755): put back from what
                // iCloud and this Mac last had, not sent up as if every
                // bookmark had been deleted. Fewer gone than that were
                // deleted just before quitting. Cached parts that can't be
                // read are nothing to go by: the first fetch sorts them out.
                let mine = local.bookmarks()
                if let cached = try? BookmarkSync.read(cache), BookmarkSync.wiped(cached, in: mine) {
                    do { try adoptBookmarks(BookmarkSync.join(mine, cached)) } catch { bookmarkFailure(error) }
                }
            }
            if ledger.joined, ledger.unsent == nil {
                ledger.unsent = ledger.unconfirmed(modified: CloudKitEngine.modified)
            }
            if let waiting = ledger.bookmarks?.waiting, !waiting.isEmpty {
                bookmarkProblem = "Waiting to retry bookmark sync."
            }
            if ledger != saved { save() }
        } else {
            ledger = ledger.fresh()
        }
        begin()
        if upgraded, engine?.unsent().contains(where: { ICloudMerge.bookmarksPart($0) != nil }) == true {
            ledger.bookmarks?.unsure = true
            save()
        }
    }

    /// The switch turned on: always as a device joining.
    func turnOn() {
        guard available, !on else { return }
        on = true
        defaults.set(true, forKey: ICloudSync.onKey)
        defaults.removeObject(forKey: ICloudSync.offKey)
        // A new id each time: turning off took the old one's record away,
        // and two Macs cloned before ICloudLedger.mac part this way.
        ledger = ICloudLedger(folders: true, mac: mac)
        save()
        begin()
    }

    /// On from the welcome or the What's New card. As `turnOn` where this
    /// build can reach iCloud; where it can't (a build not signed for it,
    /// a test run), the choice is kept and waits, with no engine and no
    /// error: Settings says why, as it does for the switch. A later build
    /// that can starts it at launch (`start`).
    func turnOnOrWait() {
        guard !on else { return }
        if available { turnOn(); return }
        on = true
        defaults.set(true, forKey: ICloudSync.onKey)
        defaults.removeObject(forKey: ICloudSync.offKey)
    }

    /// Off: this device's tabs leave the others; everything else stays, in
    /// iCloud and here.
    func turnOff() {
        guard on else { return }
        on = false
        defaults.removeObject(forKey: ICloudSync.onKey)
        let engine = self.engine
        stop()
        if let engine, ledger.joined {
            engine.delete([ledger.deviceKey])
            Task.detached { _ = try? await ICloudSync.outside { try await engine.send() }; await engine.close() }
        } else {
            engine?.close()
        }
        ledger = ledger.fresh()
        save()
        others = [:]
        lastSynced = nil
        problem = nil
    }

    /// Everything Search keeps in iCloud, gone, for every device; sync off
    /// here. What is on each device stays.
    func erase() {
        guard let engine else { return }
        stop()
        on = false
        defaults.removeObject(forKey: ICloudSync.onKey)
        detach { sync in
            do { try await ICloudSync.outside { try await engine.eraseZone() } } catch { sync.problem = ICloudSync.say(error) }
            engine.close()
        }
        ledger = ledger.fresh()
        save()
        others = [:]
        lastSynced = nil
    }

    private func begin() {
        engine = makeEngine(self, ledger.state)
        let poke: (Notification) -> Void = { [weak self] _ in self?.schedule() }
        for name in [Spaces.changed, Pins.changed, Bookmarks.saved] {
            NotificationCenter.default.publisher(for: name).sink(receiveValue: poke).store(in: &bag)
        }
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.account == .signedIn { self.refresh() } else { self.recheck() }
            }.store(in: &bag)
        // Signed in, out, or iCloud turned on for Search in System Settings.
        NotificationCenter.default.publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recheck() }.store(in: &bag)
        Shared.prefs.objectWillChange.sink { [weak self] in self?.schedule() }.store(in: &bag)
        // Tabs open and close without telling anyone: looked at every half
        // minute, sent only when the list differs. iCloud asked again every
        // five.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.ticks += 1
                if self.ticks % 10 == 0 { self.refresh() } else { self.publish() }
            }
        }
        timer?.tolerance = 5 // Lets macOS batch this wakeup with others.
        // Joined before (a relaunch): what changed meanwhile, both ways.
        // Otherwise the first fetch, then the merge.
        detach { sync in
            if sync.ledger.joined {
                guard let engine = sync.engine else { return }
                let now = (try? await ICloudSync.outside { await engine.account() }) ?? .unreachable
                guard sync.engine === engine else { return }
                sync.noted(now)
                guard now == .signedIn else { return }
                sync.refresh()
                sync.publish()
            } else {
                await sync.join()
            }
        }
    }

    private func stop() {
        bag.removeAll()
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        pending = nil
        bookmarkProblem = nil
        forgetRefusals()
        engine = nil
        joining = false
        retry?.cancel()
        retry = nil
        retries = 0
        retryDelay = nil
    }

    /// What iCloud said about the account: the line for it, and another
    /// try later when it couldn't be reached. Never a tight loop: one try
    /// waiting at a time, each wait longer than the last.
    func noted(_ now: Account) {
        account = now
        if now == .unreachable {
            problem = ICloudSync.line(now)
            retryLater()
            return
        }
        retry?.cancel()
        retry = nil
        retries = 0
        retryDelay = nil
        if let line = ICloudSync.line(now) {
            problem = line
        } else if let problem, ICloudSync.isAccountLine(problem) {
            self.problem = nil
        }
    }

    private static func isAccountLine(_ text: String) -> Bool {
        [Account.signedOut, .offForSearch, .restricted, .needsAttention, .unreachable].contains { line($0) == text }
    }

    private func retryLater() {
        guard engine != nil, retry == nil else { return }
        let delay = ICloudSync.backoff(retries)
        retries += 1
        retryDelay = delay
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.retry = nil
                self.recheck()
            }
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay * retryScale, execute: work)
    }

    /// iCloud asked again about the account: on CKAccountChanged, back in
    /// front while not signed in, and after a wait when it couldn't be
    /// reached. Joins when it can.
    func recheck() {
        guard let engine else { return }
        retry?.cancel()
        retry = nil
        guard ledger.joined else { detach { await $0.join() }; return }
        detach { sync in
            let now = (try? await ICloudSync.outside { await engine.account() }) ?? .unreachable
            guard sync.engine === engine else { return }
            sync.noted(now)
            if now == .signedIn { sync.refresh() }
        }
    }

    private func schedule(after delay: TimeInterval = 2) {
        guard engine != nil else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pending = nil
                self?.publish()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Back in front, or now and then: anything new from the other devices.
    func refresh() {
        guard let engine else { return }
        guard ledger.joined else { detach { await $0.join() }; return }
        detach { sync in
            do {
                try await ICloudSync.outside { try await engine.fetch() }
                sync.settleBookmarks()
                sync.resend()
                sync.synced()
            } catch {
                sync.problem = ICloudSync.say(error)
            }
        }
    }

    /// Records to go up, kept as unsent until iCloud has them.
    private func queue(_ keys: [String]) {
        ledger.unsent = (ledger.unsent ?? []).union(keys)
        engine?.save(keys)
    }

    /// What iCloud refused, or a quit lost, offered again: CKSyncEngine
    /// keeps a save it can retry by itself (offline, iCloud busy) and drops
    /// any other, a full iCloud's among them. After 15 minutes, then twice
    /// as long each time, at most four hours: a record too big for iCloud is
    /// refused every time. Always after a fetch, and with the date it had,
    /// so another device's newer version stays.
    func resend(now: Date = Date()) {
        guard let engine, ledger.joined, now.timeIntervalSince(lastResend) >= ICloudSync.resendWait(resends) else { return }
        let lost = (ledger.unsent ?? []).subtracting(engine.unsent()).filter { ledger.values[$0] != nil }
        guard !lost.isEmpty else { return }
        lastResend = now
        resends += 1
        engine.save(lost.sorted())
    }

    private var lastResend = Date.distantPast
    /// How many went without anything refused getting in.
    private var resends = 0

    nonisolated static func resendWait(_ resends: Int) -> TimeInterval {
        min(900 * pow(2, Double(min(max(resends - 1, 0), 10))), 4 * 3600)
    }

    private func forgetRefusals() {
        refused = []
        uploadFailed = false
        lastResend = .distantPast
        resends = 0
    }

    /// The first fetch, then what is here goes up, merged. A fetch that
    /// fails leaves it unjoined, to try again: nothing is written over
    /// before iCloud has been read.
    func join() async {
        guard let engine, !ledger.joined, !joining else { return }
        joining = true
        defer { joining = false }
        retry?.cancel()
        retry = nil
        let now = (try? await ICloudSync.outside { await engine.account() }) ?? .unreachable
        guard self.engine === engine else { return }
        // Every answer but "signed in" says why under the switch, and
        // "couldn't reach" tries again (idea 1330): never a quiet stop.
        noted(now)
        guard now == .signedIn else { return }
        do {
            try await ICloudSync.outside { try await engine.fetch() }
        } catch {
            problem = ICloudSync.say(error)
            return
        }
        guard self.engine === engine else { return }
        // What came, merged with what is here: spaces first, so pins have
        // their space.
        let keys = ledger.values.keys.sorted { order($0) < order($1) }
        for key in keys { apply(key, joining: true) }
        ledger.bookmarks = BookmarkSync(agreed: BookmarkSync.parts(ledger.values))
        ledger.joined = true
        // The base a later conflict over spaces merges against: iCloud's
        // list, the one both sides have read. Not ours: a space only this
        // Mac has isn't in iCloud yet, and taken as agreed, another Mac's
        // list written before it got there deleted it here. With no list in
        // iCloud yet, none: nothing has been agreed, and another Mac joining
        // at the same time, its list up first, would delete ours. Once ours
        // is saved, that list is agreed (`saved`).
        ledger.spacesAgreed = (ledger.values["spaces"].flatMap { ICloudMerge.decode([Space].self, $0) } ?? []).map(\.id)
        ledger.folders = true
        problem = nil
        synced()
        save()
        publish()
    }

    /// Spaces first, so pins have their space; then the folders, so pins
    /// land in theirs at once.
    private func order(_ key: String) -> Int {
        key == "spaces" ? 0 : key.hasPrefix("pinfolders.") ? 1 : key.hasPrefix("pins.") ? 2 : 3
    }

    /// A ledger kept by a Search from before pinfolders records (1.0.16):
    /// any it read then, set aside, merged in now as a Mac joining merges,
    /// before anything goes up, so neither this Mac's folders nor the
    /// other Macs' are written over. Once.
    func catchUp() {
        guard ledger.joined, ledger.folders != true else { return }
        let keys = ledger.values.keys.filter { $0.hasPrefix("pinfolders.") }.sorted()
        for key in keys { apply(key, joining: true) }
        ledger.folders = true
        save()
    }

    // MARK: what changes here

    /// Everything this Mac has, offered: only what differs goes up.
    func publish() {
        guard engine != nil, ledger.joined else { return }
        catchUp()
        settleHome()
        // After the home is settled, so a new Mac's own empty first space
        // has gone and isn't one of the spaces it shows.
        if !local.spacesOn, local.spaces().count > 1 { local.showSpaces() }
        let now = Date()
        var due: [String] = []
        // The tabs, stamped only when the list itself changed: the stamp in
        // the JSON would otherwise make every look a change.
        let pages = local.openTabs()
        let groups = local.openGroups(for: pages)
        let last = ledger.values[ledger.deviceKey].flatMap { ICloudMerge.decode(DeviceTabs.self, $0) }
        if last?.tabs != pages || last?.groups != groups || last?.name != local.deviceName || last?.platform != "macos",
           let data = ICloudMerge.outgoing(DeviceTabs(name: local.deviceName, platform: "macos", at: now, tabs: pages,
                                                      groups: groups),
                                           over: nil, shape: .device),
           ledger.offer(ledger.deviceKey, data, now: now) {
            due.append(ledger.deviceKey)
        }
        let spaces = local.spaces()
        func put<T: Encodable>(_ key: String, _ value: T, _ shape: ICloudMerge.Shape) {
            if let data = ICloudMerge.outgoing(value, over: ledger.values[key], shape: shape),
               ledger.offer(key, data, now: now) { due.append(key) }
        }
        put("spaces", spaces.map(ICloudMerge.forCloud), .spaces)
        for space in spaces {
            // The folders before the pins, as they are applied. A space
            // that never had one writes no record for it.
            let folders = local.pinFolders(space.id)
            let key = ICloudMerge.foldersKey(space.id)
            if !folders.isEmpty || ledger.values[key] != nil { put(key, folders.map(ICloudMerge.forCloud), .folders) }
            put("pins." + space.id.uuidString, local.pins(space.id), .pins)
        }
        let dropped = offerBookmarks(local.bookmarks(), now: now, into: &due)
        put("settings", local.settings(), .settings)
        if !dropped.isEmpty {
            engine?.delete(dropped)
            save()
        }
        guard !due.isEmpty else { return }
        queue(due)
        save()
    }

    /// With spaces off, the home the other devices show (idea 1457): see
    /// ICloudMerge.home. Before anything goes up, so the spaces and pins
    /// that go are the ones after it. Once: from then on the home here
    /// isn't the first space.
    private func settleHome() {
        guard !local.spacesOn, let data = ledger.values["spaces"],
              let cloud = ICloudMerge.decode([Space].self, data) else { return }
        let local = self.local
        guard let space = ICloudMerge.home(here: local.home(), cloud: cloud, local: local.spaces(),
                                           holds: { !local.pins($0).isEmpty || !local.pinFolders($0).isEmpty })
        else { return }
        local.take(home: space)
    }

    /// The bookmarks, offered: one record while they fit, several past
    /// the budget (ICloudMerge.splitBookmarks). Nothing goes when the list
    /// is what the parts already say, however they were cut by the device
    /// that wrote them. Returns the parts that are no more.
    private func offerBookmarks(_ roots: [Bookmark], now: Date, into due: inout [String]) -> [String] {
        guard bookmarkProblem == nil else { return [] }
        let kept = ICloudMerge.bookmarksParts(in: ledger.values)
        // Always after the version it is written over: a device whose clock
        // runs ahead would otherwise take ours for the older one and send
        // its own again, without what was just added here.
        let now = max(now, (kept.compactMap { ledger.at[$0.key] }.max() ?? .distantPast).addingTimeInterval(0.001))
        let last = ICloudMerge.joinBookmarks(kept.map(\.data))
        // Parts with a gap between them are cut again, or no device would
        // ever read them as whole.
        guard let whole = ICloudMerge.outgoing(roots, over: last, shape: .bookmarks),
              whole != last.flatMap(ICloudMerge.canonical) || !BookmarkSync.whole(ledger.values),
              !BookmarkSync.says(ledger.values, roots) else { return [] }
        let parts = ICloudMerge.splitBookmarks(whole)
        for (n, data) in parts.enumerated() {
            let key = ICloudMerge.bookmarksKey(n + 1)
            if ledger.offer(key, data, now: now) { due.append(key) }
        }
        let gone = kept.map(\.key).filter { (ICloudMerge.bookmarksPart($0) ?? 0) > parts.count }
        for key in gone { ledger.removed(key) }
        return gone
    }

    // MARK: what comes in

    func fetched(_ arrivals: [(String, Data, Date, Data)], gone: [String]) {
        var marks: [BookmarkSync.Change] = []
        for (key, data, at, fields) in arrivals {
            if ICloudMerge.bookmarksPart(key) != nil {
                // A fetch that left before our last save landed brings the
                // version from before it: what we just added isn't in it,
                // and wasn't deleted.
                if CloudKitEngine.isOlder(fields, than: ledger.fields[key]) { continue }
                ledger.fields[key] = fields
                marks.append(.init(key: key, data: data, at: at))
            } else { arrived(key, data: data, at: at, fields: fields) }
        }
        for key in gone {
            if ICloudMerge.bookmarksPart(key) != nil {
                ledger.fields[key] = nil
                marks.append(.init(key: key, data: nil, at: .distantPast))
            } else { removed(key) }
        }
        receiveBookmarks(marks)
    }

    func deletedBookmarks(_ keys: [String]) {
        for key in keys where ICloudMerge.bookmarksPart(key) != nil { ledger.bookmarks?.agreed[key] = nil }
        save()
    }

    /// A whole fetch is over: bookmarks held for a part that didn't come, or
    /// a copy that couldn't be kept, are looked at again with what there is.
    private func settleBookmarks() {
        guard ledger.joined, bookmarkProblem != nil else { return }
        receiveBookmarks([], settled: true)
    }

    private func bookmarkFailure(_ error: Error) {
        bookmarkProblem = error as? BookmarkSync.Failure == .backup
            ? "Couldn't back up bookmarks. Sync paused for bookmarks."
            : "Couldn't read all bookmark records. Sync paused for bookmarks."
    }

    /// `joining` only adds, or lets a site go that iCloud has under another
    /// id: a copy is tried, and never stands in the way.
    private func adoptBookmarks(_ roots: [Bookmark], joining: Bool = false) throws {
        let mine = local.bookmarks()
        guard mine != roots else { return }
        let lost = BookmarkSync.lost(mine, roots)
        if lost > 0 {
            do { try local.backUpBookmarks(mine, lost: lost) } catch { if !joining { throw error } }
        }
        local.adopt(bookmarks: roots)
    }

    /// Keep a copy of the exact server tree. The local one may already
    /// contain an edit that hasn't made it through the two-second delay.
    private func receiveBookmarks(_ changes: [BookmarkSync.Change], settled: Bool = false) {
        guard settled || !changes.isEmpty else { return }
        defer { save() }
        if !ledger.joined {
            // Kept for the join, but for a record that can't be read: set
            // aside, so the parts that can are still joined.
            for change in changes {
                if let data = change.data {
                    guard let canonical = canonical(change.key, data) else { continue }
                    ledger.values[change.key] = canonical
                    ledger.at[change.key] = change.at
                } else {
                    ledger.values[change.key] = nil
                    ledger.at[change.key] = nil
                }
            }
            return
        }
        var state = ledger.bookmarks ?? BookmarkSync(agreed: BookmarkSync.parts(ledger.values))
        for change in changes { state.waiting[change.key] = change }
        ledger.bookmarks = state
        let changes = Array(state.waiting.values)
        state.waiting.removeAll()
        let localDate = changes.compactMap { ledger.at[$0.key] }.max() ?? .distantPast
        do {
            let roots = try state.receive(changes, local: local.bookmarks(), localDate: localDate, settled: settled)
            try adoptBookmarks(roots)
            bookmarkProblem = nil
            ledger.bookmarks = state
            for key in BookmarkSync.parts(ledger.values).keys { ledger.values[key] = nil }
            ledger.unsent = ledger.unsent?.filter { ICloudMerge.bookmarksPart($0) == nil }
            for (key, data) in state.agreed { ledger.values[key] = data }
            for change in changes { ledger.at[change.key] = change.data == nil ? nil : change.at }
            var due: [String] = []
            let after = max(localDate, changes.map(\.at).max() ?? .distantPast).addingTimeInterval(0.001)
            let gone = offerBookmarks(roots, now: max(Date(), after), into: &due)
            if !gone.isEmpty { engine?.delete(gone) }
            if !due.isEmpty { queue(due) }
        } catch { bookmarkFailure(error) }
    }

    /// A record fetched from iCloud, by the engine.
    func arrived(_ key: String, data: Data, at stamp: Date, fields: Data?) {
        if let fields { ledger.fields[key] = fields }
        if ICloudMerge.bookmarksPart(key) != nil {
            receiveBookmarks([.init(key: key, data: data, at: stamp)])
            return
        }
        guard let canonical = canonical(key, data) else {
            // A version this Search can't read, newer than ours: ours isn't
            // offered again over it.
            if ledger.joined, !ledger.oursWins(key, serverAt: stamp) { confirmed(key) }
            save()
            return
        }
        guard ledger.joined else {
            // Before the first fetch is over: kept, merged when it is.
            ledger.values[key] = canonical
            ledger.at[key] = stamp
            raw[key] = data
            save()
            return
        }
        if key == "spaces", mergeSpaces(canonical, at: stamp, oursWins: ledger.oursWins(key, serverAt: stamp)) {
            save()
            return
        }
        switch ledger.arrive(key, canonical: canonical, at: stamp) {
        case .stale:
            queue([key])
        case .taken:
            confirmed(key)
            raw[key] = data
            apply(key, joining: false)
            // Taken, not refused (an empty list, one several short): agreed.
            if key == "spaces", ledger.values[key] == canonical {
                ledger.spacesAgreed = ICloudMerge.decode([Space].self, canonical)?.map(\.id)
            }
        }
        save()
    }

    /// Another `spaces` list over the one here, each without the other's
    /// changes (ICloudMerge.merge(spaces:)): when the newer alone would
    /// take away a space the other added, the two are merged here and the
    /// merge goes up, stamped after both. False when the newer one already
    /// says it all, for the usual rules (latest wins, an empty list or one
    /// several short refused) to take it.
    private func mergeSpaces(_ canonical: Data, at stamp: Date, oursWins: Bool) -> Bool {
        // No agreed list yet (a ledger from before it, until the first list
        // is saved or taken): no merge, as before. Without a base a space
        // only one side has can't be told added from deleted, and keeping
        // it brought a space deleted on another Mac back, there too.
        guard let agreed = ledger.spacesAgreed,
              let theirs = ICloudMerge.decode([Space].self, canonical), !theirs.isEmpty else { return false }
        let before = local.spaces()
        let ours = before.map(ICloudMerge.forCloud)
        let (winner, loser) = oursWins ? (ours, theirs) : (theirs, ours)
        let merged = ICloudMerge.merge(spaces: winner, loser, agreed: Set(agreed))
        guard Set(merged.map(\.id)) != Set(winner.map(\.id)),
              !ICloudMerge.dropsSeveral(theirs: merged, before: before) else { return false }
        let list = ICloudMerge.adopt(spaces: merged, local: before, home: local.home())
        if list != before { local.adopt(spaces: list, removing: true) }
        let mine = ledger.values["spaces"]
        let after = max(ledger.at["spaces"] ?? .distantPast, stamp)
        ledger.at["spaces"] = after
        let out = ICloudMerge.outgoing(list.map(ICloudMerge.forCloud), over: oursWins ? mine : canonical, shape: .spaces)
        refuseEmpty(["spaces": out])
        return true
    }

    /// What came, as it came, until it is applied: the pins' rows are read
    /// from it (ICloudMerge.carryRows).
    private var raw: [String: Data] = [:]

    /// The JSON as both apps compare it, fields this Mac doesn't know and
    /// all (they ride along when it writes the record again), or nil for a
    /// record it can't read.
    private func canonical(_ key: String, _ data: Data) -> Data? {
        let readable: Bool
        if key.hasPrefix("device.") {
            readable = ICloudMerge.decode(DeviceTabs.self, data) != nil
        } else if key.hasPrefix("pins.") {
            readable = ICloudMerge.decode([PinDef].self, data) != nil
        } else if key.hasPrefix("pinfolders.") {
            readable = ICloudMerge.decode([PinFolder].self, data) != nil
        } else if key == "spaces" {
            readable = ICloudMerge.decode([Space].self, data) != nil
        } else if ICloudMerge.bookmarksPart(key) != nil {
            readable = ICloudMerge.decode([Bookmark].self, data) != nil
        } else if key == "settings" {
            readable = ICloudMerge.decode(SharedSettings.self, data) != nil
        } else {
            // A record a newer Search writes: kept, never applied.
            return data
        }
        return readable ? ICloudMerge.canonical(data) : nil
    }

    /// The value kept for a key, made this Mac's.
    private func apply(_ key: String, joining: Bool) {
        guard let data = ledger.values[key] else { return }
        let came = raw.removeValue(forKey: key) ?? data
        if key.hasPrefix("device.") {
            let id = String(key.dropFirst("device.".count))
            guard id != ledger.device, let tabs = ICloudMerge.decode(DeviceTabs.self, data) else { return }
            others[id] = tabs
        } else if key.hasPrefix("pins."), let space = UUID(uuidString: String(key.dropFirst("pins.".count))) {
            guard local.spaces().contains(where: { $0.id == space }),
                  var defs = ICloudMerge.decode([PinDef].self, data) else { return }
            let mine = local.pins(space)
            // An empty list over pins this Mac has (#1764): kept, and put
            // back in iCloud over it (`refuseEmpty`).
            if !joining, defs.isEmpty, !mine.isEmpty {
                refuseEmpty([key: ICloudMerge.outgoing(mine, over: nil, shape: .pins)])
                return
            }
            defs = ICloudMerge.carryRows(defs, raw: came, local: mine)
            if joining { defs = ICloudMerge.union(pins: defs, mine) }
            // A pin keeps its folder's id even while that folder isn't
            // here yet (its record still to come, or never): it is drawn
            // at the top of the rows until the folder comes, then in it.
            if defs != mine { local.adopt(pins: defs, space: space) }
            if ICloudMerge.bringsRows(defs) { local.showRows() }
        } else if key.hasPrefix("pinfolders."), let space = UUID(uuidString: String(key.dropFirst("pinfolders.".count))) {
            guard local.spaces().contains(where: { $0.id == space }),
                  let theirs = ICloudMerge.decode([PinFolder].self, data) else { return }
            let mine = local.pinFolders(space)
            // Every folder here, or several at once, taken away by another
            // device's list (idea 1608): kept, and put back in iCloud.
            if !joining, ICloudMerge.dropsFolders(theirs: theirs, mine: mine) {
                refuseEmpty([key: ICloudMerge.outgoing(mine.map(ICloudMerge.forCloud), over: nil, shape: .folders)])
                return
            }
            let folders = ICloudMerge.adopt(folders: theirs, local: mine, joining: joining)
            if folders != mine { local.adopt(pinFolders: folders, space: space) }
        } else if key == "spaces" {
            guard let theirs = ICloudMerge.decode([Space].self, data) else { return }
            let before = local.spaces()
            // No spaces at all is never a choice (there is always one): a
            // list that didn't read on the device that wrote it.
            if !joining, theirs.isEmpty, !before.isEmpty {
                refuseEmpty(["spaces": ICloudMerge.outgoing(before.map(ICloudMerge.forCloud), over: nil, shape: .spaces)])
                return
            }
            // Several of this Mac's spaces gone at once (idea 1458): a list
            // written by a device that hadn't read its own — a new install,
            // a spaces.json that didn't read — far likelier than spaces
            // deleted one after another elsewhere while this Mac was away.
            // Taken, each would be deleted here with its tabs, pins and
            // folders. Refused as an empty list is: ours stay, and go back.
            if !joining, ICloudMerge.dropsSeveral(theirs: theirs, before: before) {
                refuseEmpty(["spaces": ICloudMerge.outgoing(before.map(ICloudMerge.forCloud), over: nil, shape: .spaces)])
                return
            }
            let list = ICloudMerge.adopt(spaces: joining ? ICloudMerge.union(spaces: theirs, before) : theirs, local: before,
                                         home: local.home())
            if list != before { local.adopt(spaces: list, removing: !joining) }
            // Folders and pins that came before their space did.
            for space in list where !before.contains(where: { $0.id == space.id }) {
                for key in [ICloudMerge.foldersKey(space.id), "pins." + space.id.uuidString] where ledger.values[key] != nil {
                    apply(key, joining: joining)
                }
            }
        } else if joining, key == "bookmarks" || (ledger.values["bookmarks"] == nil && ICloudMerge.bookmarksPart(key) != nil) {
            do {
                let cloud = try BookmarkSync.read(ledger.values)
                try adoptBookmarks(BookmarkSync.join(cloud, local.bookmarks(), importing: true), joining: true)
                bookmarkProblem = nil
            } catch { bookmarkFailure(error) }
        } else if key == "settings" {
            // iCloud's win, joining or not.
            if let settings = ICloudMerge.decode(SharedSettings.self, data), settings != local.settings() {
                local.adopt(settings: settings)
            }
        }
    }

    /// Another device's EMPTY list of pins, bookmarks or spaces over one
    /// this Mac has (#1764): far likelier a list that didn't read, or a
    /// device that hadn't loaded its own yet, than every one taken away at
    /// once. Not taken: what is here stays, and goes up again stamped after
    /// the empty one, so it wins on every device and the folder sync (a
    /// bridge Mac, Sync.swift) never sees anything removed to pass on. As
    /// SyncMerge does for a whole kind gone at once. The price: emptying a
    /// list on purpose elsewhere (unpinning a space's last pins, deleting
    /// every bookmark) doesn't carry here, and this Mac's come back there;
    /// removing them here, or one by one elsewhere, does.
    private func refuseEmpty(_ records: [String: Data?]) {
        var due: [String] = []
        for (key, data) in records.sorted(by: { $0.key < $1.key }) {
            guard let data else { continue }
            let after = (ledger.at[key] ?? .distantPast).addingTimeInterval(0.001)
            ledger.values[key] = data
            ledger.at[key] = max(Date(), after)
            due.append(key)
        }
        guard !due.isEmpty else { return }
        queue(due)
        save()
    }

    /// A record gone from iCloud.
    func removed(_ key: String) {
        if ICloudMerge.bookmarksPart(key) != nil {
            ledger.fields[key] = nil
            receiveBookmarks([.init(key: key, data: nil, at: .distantPast)])
            return
        }
        ledger.removed(key)
        if key.hasPrefix("device.") { others[String(key.dropFirst("device.".count))] = nil }
        save()
    }

    /// The engine's record for a key, to send: its JSON and its stamp.
    func outgoing(_ key: String) -> (data: Data, at: Date, fields: Data?)? {
        guard let data = ledger.values[key] else { return nil }
        if ICloudMerge.bookmarksPart(key) != nil, bookmarkProblem != nil { return nil }
        return (data, ledger.at[key] ?? Date(), ledger.fields[key])
    }

    /// A ledger from before the agreed spaces list was kept: for tests.
    func forgetAgreedSpaces() { ledger.spacesAgreed = nil }

    /// Saved in iCloud: the server's fields for next time. `data`: what
    /// the saved record held. The agreed spaces are those, not the list
    /// here now: a newer one offered while that save was on its way isn't
    /// in iCloud yet, and its new space taken as agreed was deleted here by
    /// another Mac's list written before it got there.
    func saved(_ key: String, fields: Data?, data: Data? = nil) {
        ledger.fields[key] = fields
        // One changed here while its save was on its way is still to go.
        if data == nil || data == ledger.values[key] { confirmed(key) }
        if ICloudMerge.bookmarksPart(key) != nil, let data {
            let sending = BookmarkSync.parts(ledger.values)
            ledger.bookmarks?.saved(key, data, sending: sending)
        }
        if key == "spaces", let data = data ?? ledger.values[key] {
            ledger.spacesAgreed = ICloudMerge.decode([Space].self, data)?.map(\.id)
        }
        save()
    }

    /// A save refused for another version on the server: the newer stays.
    func conflict(_ key: String, serverData: Data?, serverAt: Date, fields: Data?) {
        ledger.fields[key] = fields
        if ICloudMerge.bookmarksPart(key) != nil {
            guard let serverData else { bookmarkFailure(BookmarkSync.Failure.incomplete); return }
            receiveBookmarks([.init(key: key, data: serverData, at: serverAt)])
            return
        }
        if ledger.oursWins(key, serverAt: serverAt) {
            if key == "spaces", let serverData, let theirs = canonical(key, serverData),
               mergeSpaces(theirs, at: serverAt, oursWins: true) {
                save()
                return
            }
            queue([key])
            save()
        } else if let serverData {
            ledger.at[key] = nil
            arrived(key, data: serverData, at: serverAt, fields: fields)
        }
    }

    /// The record's fields are stale (it was deleted on the server): sent
    /// again as new.
    func forgetFields(_ key: String) {
        ledger.fields[key] = nil
        queue([key])
        save()
    }

    func engineState(_ state: Data?) {
        ledger.state = state
        save()
    }

    func synced() {
        lastSynced = Date()
    }

    /// `keys`: the records refused, for the line to stay until they are in.
    func failed(_ message: String, _ keys: [String] = []) {
        problem = message
        uploadFailed = true
        refused.formUnion(keys)
        // One queued before `unsent` was kept, too. Not a deletion refused:
        // there is nothing here to send for it.
        let ours = keys.filter { ledger.values[$0] != nil }
        guard ledger.joined, !ours.isEmpty else { return }
        ledger.unsent = (ledger.unsent ?? []).union(ours)
        save()
    }

    /// Records went up and none failed: a line about one that did is out
    /// of date, once that one is in too. The open tabs going up said all
    /// was well while the spaces were still refused.
    func sent() {
        // Only what still has to go holds the line: not a deletion, nor one
        // settled since by what came from iCloud.
        refused.formIntersection(ledger.unsent ?? [])
        if uploadFailed, refused.isEmpty { problem = nil; uploadFailed = false }
        synced()
    }

    private var uploadFailed = false
    private var refused: Set<String> = []

    /// iCloud and this Mac hold the same for `key`.
    private func confirmed(_ key: String) {
        ledger.unsent?.remove(key)
        // iCloud takes again what it refused: the others needn't wait long.
        if refused.remove(key) != nil { resends = 0 }
    }

    /// Signed in, out, or as someone else.
    func accountChanged(_ now: Account) {
        switch now {
        case .signedIn:
            noted(now)
            problem = nil
            // Arrives as a CloudKit callback: joining awaits a fetch, so
            // it starts detached (see `detach`).
            detach { await $0.join() }
        case .signedOut, .restricted, .offForSearch:
            bookmarkProblem = nil
            // Another person's iCloud, or none: nothing of the last one stays.
            noted(now)
            forgetRefusals()
            ledger = ledger.fresh()
            others = [:]
            save()
        case .needsAttention, .unreachable:
            noted(now)
        case .unknown:
            recheck()
        }
    }

    /// Search's zone deleted from another device: everything starts again,
    /// as a device joining.
    /// Search's zone deleted, from another device (Delete Search's data
    /// from iCloud) or in iCloud's settings: sync turns off here and says
    /// why. The zone isn't made again and nothing goes back up; what is on
    /// this Mac stays (SYNC.md).
    func zoneGone() {
        guard on else { return }
        engine?.close()
        stop()
        on = false
        defaults.removeObject(forKey: ICloudSync.onKey)
        defaults.set(ICloudSync.deletedElsewhere, forKey: ICloudSync.offKey)
        ledger = ledger.fresh()
        save()
        others = [:]
        lastSynced = nil
        problem = nil
    }

    static let deletedElsewhere = "Off: Search's data was deleted from iCloud, on another device. Turn on to start again"

    /// Why it is off, when it turned itself off.
    var offReason: String? { on ? nil : defaults.string(forKey: ICloudSync.offKey) }

    // MARK: kept on disk

    private var saving = false

    private func save() {
        guard let file, !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.saving = false
                guard let data = try? JSONEncoder().encode(self.ledger) else { return }
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        }
    }

    private func load() -> ICloudLedger? {
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(ICloudLedger.self, from: data) else { return nil }
        // Copied from another Mac: its tabs are that Mac's, not this one's.
        let own = saved.claimed(by: mac).deviceKey
        for (key, value) in saved.values where key.hasPrefix("device.") && key != own {
            if let tabs = ICloudMerge.decode(DeviceTabs.self, value) { others[String(key.dropFirst("device.".count))] = tabs }
        }
        return saved
    }

    // MARK: for Settings and the menus

    /// The other devices with something open, newest first.
    var devices: [(id: String, tabs: DeviceTabs)] {
        others.filter { !$0.value.tabs.isEmpty }
            .sorted { $0.value.at > $1.value.at }
            .map { ($0.key, $0.value) }
    }

    static func title(_ device: DeviceTabs) -> String {
        device.name.isEmpty ? (device.platform == "ios" ? "iPhone" : "Mac") : device.name
    }

    /// Tabs open on the other devices that match what was typed, for the
    /// address field.
    func offers(for typed: String, limit: Int = 2) -> [Suggestion] {
        let words = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard on, words.count >= 2 else { return [] }
        var out: [Suggestion] = []
        for (_, device) in devices {
            for page in device.tabs where page.title.lowercased().contains(words) || page.url.lowercased().contains(words) {
                guard let url = URL(string: page.url) else { continue }
                out.append(Suggestion(key: Address.editable(url), title: "On \(ICloudSync.title(device))", url: url, kind: .elsewhere))
                if out.count == limit { return out }
            }
        }
        return out
    }

    /// The line under the switch.
    func summary(otherwise: String) -> String {
        guard available else {
            // A signed build in a test run is a build that could: it says so.
            return Store.testing && ICloudSync.entitled ? "Off in a test run" : "Needs a build of Search signed for iCloud"
        }
        guard on else { return offReason ?? otherwise }
        if let bookmarkProblem { return bookmarkProblem }
        switch account {
        case .unknown: return problem ?? "Checking iCloud…"
        case .signedOut, .offForSearch, .restricted, .needsAttention, .unreachable:
            return ICloudSync.line(account) ?? "Checking iCloud…"
        case .signedIn:
            if let problem { return "Signed in to iCloud · \(problem)" }
            guard let lastSynced else { return "Signed in to iCloud · syncing…" }
            let when = RelativeDateTimeFormatter().localizedString(for: lastSynced, relativeTo: Date())
            let count = devices.count
            let with = count == 0 ? "" : count == 1 ? " · 1 other device" : " · \(count) other devices"
            return "Signed in to iCloud · synced \(when)\(with)"
        }
    }

    /// What a record is, for the line when it can't go up.
    nonisolated static func what(_ key: String) -> String {
        if key.hasPrefix("device.") { return "open tabs" }
        if key.hasPrefix("pinfolders.") { return "pin folders" }
        if key.hasPrefix("pins.") { return "pins" }
        if ICloudMerge.bookmarksPart(key) != nil { return "bookmarks" }
        return key == "spaces" ? "spaces" : key == "settings" ? "settings" : "something"
    }

    /// The line under "Sync with iCloud" for a record that failed to go up,
    /// or nil when the engine tries again by itself (idea 1423: nothing
    /// that fails is quiet).
    nonisolated static func upload(_ key: String, failed error: CKError) -> String? {
        switch error.code {
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return nil
        default:
            let why = say(error)
            return "Couldn\u{2019}t send \(what(key)): \(why.prefix(1).lowercased() + why.dropFirst())"
        }
    }

    nonisolated static func say(_ error: Error) -> String {
        guard let error = error as? CKError else { return error.localizedDescription }
        switch error.code {
        case .notAuthenticated: return "Sign in to iCloud in System Settings to sync"
        case .quotaExceeded: return "Your iCloud is full"
        case .limitExceeded: return "Too big for iCloud to take in one piece"
        case .networkFailure, .networkUnavailable: return "Offline. Sync carries on when you're back"
        default: return error.localizedDescription
        }
    }
}

// MARK: - this Mac

/// The Personal profile's spaces, pins and bookmarks, the shared settings,
/// and every ordinary window's open tabs.
@MainActor
final class MacSide: ICloudLocal {
    var deviceName: String { Sync.macName }

    func openTabs() -> [DeviceTabs.Page] {
        // Each tab's group while groups are on (idea 1093); off, none, and
        // the record is as it was before groups.
        let grouped = Shared.prefs.usesTabGroups
        let windows = Browsers.all.filter { $0.profileID == Profile.personalID && !$0.isPopup }
        var rows: [(url: URL?, title: String, shy: Bool, pinned: Bool, group: UUID?)] = []
        for browser in windows {
            for tab in browser.tabs + browser.parkedTabs where !tab.bench {
                let group: UUID? = grouped && tab.pin == nil ? tab.groupID : nil
                rows.append((url: tab.address, title: tab.title, shy: tab.shy, pinned: tab.pin != nil, group: group))
            }
        }
        return ICloudMerge.pages(rows)
    }

    /// Every group of every window's spaces, the one on screen and the
    /// parked ones.
    func openGroups(for pages: [DeviceTabs.Page]) -> [DeviceTabs.Group]? {
        guard Shared.prefs.usesTabGroups else { return nil }
        let windows = Browsers.all.filter { $0.profileID == Profile.personalID && !$0.isPopup }
        var all: [TabGroup] = []
        for browser in windows {
            all += browser.tabGroups
            for (space, row) in browser.parked { all += row.groups ?? browser.readRow(space).groups ?? [] }
        }
        return ICloudMerge.groups(all, for: pages)
    }

    func spaces() -> [Space] { Spaces.read(profile: Profile.personalID) }

    func adopt(spaces list: [Space], removing: Bool) {
        let before = spaces()
        if removing {
            for gone in before where !gone.isFirst && !list.contains(where: { $0.id == gone.id }) {
                remove(gone)
            }
        }
        // The order is iCloud's, wherever the home is in it.
        Store.settings.set(true, forKey: "spaces.orderKept")
        Spaces.write(list, profile: Profile.personalID)
    }

    /// A space deleted on another Mac: as Delete Space does here (and as
    /// the folder sync does, Sync.removeSpace).
    private func remove(_ space: Space) {
        let profile = Profile.personalID
        if let window = Browsers.all.first(where: { $0.profileID == profile && !$0.isPopup && $0.spaces.contains { $0.id == space.id } }) {
            window.deleteSpace(space.id, bySync: true)
            return
        }
        Spaces.write(Spaces.read(profile: profile).filter { $0.id != space.id }, profile: profile)
        Session.erase(space: space.id, .bySync)
        Pins.forget(space.id)
        Twins.forget(space.id)
        if space.sharesSignIns != true { Spaces.erase(space.id) }
    }

    func pins(_ space: UUID) -> [PinDef] { Pins.defs(space) }

    func adopt(pins defs: [PinDef], space: UUID) {
        Pins.adopt([space: defs], in: [space], shared: Pins.shared(Profile.personalID), profile: Profile.personalID)
    }

    func pinFolders(_ space: UUID) -> [PinFolder] { PinFolders.folders(space) }

    /// Kept, and every window told, which files its rows in them.
    func adopt(pinFolders folders: [PinFolder], space: UUID) { PinFolders.set(space, folders, from: nil) }

    /// Only where the switch was never touched: a choice made here stands.
    func showRows() {
        let prefs = Shared.prefs
        guard !prefs.listsPins, Store.settings.object(forKey: "pins.list") == nil else { return }
        prefs.listsPins = true
    }

    /// Spaces from another Mac (idea 1457): a new install has them off,
    /// and showed one space, the other Mac's Personal pins, and no spaces.
    /// Only where the switch was never touched: a choice made here stands.
    func showSpaces() {
        let prefs = Shared.prefs
        guard !prefs.usesSpaces, Store.settings.object(forKey: "spaces") == nil else { return }
        prefs.usesSpaces = true
    }

    func bookmarks() -> [Bookmark] { Profiles.bookmarks(Profile.personalID).roots }

    /// One copy a day for bookmarks deleted one by one elsewhere, and one
    /// each time several go at once: with a copy for each, five deletions
    /// would push out the copy worth having.
    func backUpBookmarks(_ roots: [Bookmark], lost: Int) throws {
        if lost < 3, let last = Backups.bookmarkCopies(of: "bookmarks.json").first,
           let when = try? last.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           Date().timeIntervalSince(when) < 24 * 3600 { return }
        let data = try JSONEncoder().encode(roots)
        guard Backups.keepBookmarks(data, list: "bookmarks.json") != nil else { throw BookmarkSync.Failure.backup }
    }

    func adopt(bookmarks roots: [Bookmark]) { Profiles.bookmarks(Profile.personalID).adopt(roots) }

    func settings() -> SharedSettings { ICloudMerge.settings(Shared.prefs) }

    func adopt(settings: SharedSettings) { ICloudMerge.apply(settings, to: Shared.prefs) }

    var spacesOn: Bool { Shared.prefs.usesSpaces }

    func home() -> UUID { Spaces.home(of: Profile.personalID) }

    func take(home space: UUID) {
        let profile = Profile.personalID
        let old = home()
        guard old != space, spaces().contains(where: { $0.id == space }) else { return }
        Profiles.shared.rehome(profile, to: space)
        let windows = Browsers.all.filter { $0.profileID == profile && !$0.isPopup }
        for window in windows { window.followHome(from: old) }
        // The old home, its tabs gone with the windows: as an import leaves
        // an untouched home (Browser.takeArc), it goes. One still holding
        // something (no window open to carry its tabs) stays, a space like
        // any other.
        if let window = windows.first(where: { $0.spaces.contains { $0.id == old } }), window.isUntouched(old) {
            window.deleteSpace(old)
        }
    }
}

// MARK: - CloudKit

/// CKSyncEngine on the private database, handing everything to ICloudSync.
/// Made only by a build signed for iCloud, with the switch on; never in a
/// test run.
final class CloudKitEngine: ICloudEngine, CKSyncEngineDelegate, @unchecked Sendable {
    nonisolated static let zoneID = CKRecordZone.ID(zoneName: ICloudSync.zoneName, ownerName: CKCurrentUserDefaultName)

    // Read from CKSyncEngine's own queue as well as the main thread; set
    // once, and cleared only by close().
    nonisolated(unsafe) private weak var owner: ICloudSync?
    nonisolated(unsafe) private var container: CKContainer
    nonisolated(unsafe) private var engine: CKSyncEngine!

    @MainActor
    init(owner: ICloudSync, state: Data?) {
        self.owner = owner
        container = CKContainer(identifier: ICloudSync.containerID)
        let serialization = state.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        var config = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                stateSerialization: serialization, delegate: self)
        config.automaticallySync = true
        engine = CKSyncEngine(config)
        if serialization == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitEngine.zoneID))])
        }
        // CloudKit's pushes, so a change elsewhere arrives without waiting.
        NSApp.registerForRemoteNotifications()
    }

    nonisolated private static func id(_ key: String) -> CKRecord.ID { CKRecord.ID(recordName: key, zoneID: zoneID) }

    func save(_ keys: [String]) {
        engine.state.add(pendingRecordZoneChanges: keys.map { .saveRecord(CloudKitEngine.id($0)) })
    }

    func delete(_ keys: [String]) {
        engine.state.add(pendingRecordZoneChanges: keys.map { .deleteRecord(CloudKitEngine.id($0)) })
    }

    func fetch() async throws { try await engine.fetchChanges() }

    func send() async throws { try await engine.sendChanges() }

    func eraseZone() async throws {
        engine.state.add(pendingDatabaseChanges: [.deleteZone(CloudKitEngine.zoneID)])
        try await engine.sendChanges()
    }

    func account() async -> ICloudSync.Account {
        let status = try? await container.accountStatus()
        // An iCloud account on this Mac at all: "no account" for Search's
        // container then means iCloud is off for Search.
        let signedIn = status == .noAccount && FileManager.default.ubiquityIdentityToken != nil
        return ICloudSync.account(status, signedInToICloud: signedIn)
    }

    func unsent() -> Set<String> {
        Set(engine.state.pendingRecordZoneChanges.compactMap {
            if case .saveRecord(let id) = $0 { return id.recordName }
            return nil
        })
    }

    func close() { owner = nil }

    // MARK: records

    nonisolated private static func fields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    nonisolated private static func record(fields: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: fields) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    /// When the server last had the record these fields are from saved.
    nonisolated static func modified(_ fields: Data) -> Date? { record(fields: fields)?.modificationDate }

    /// By the server's own clock, which the fields carry.
    nonisolated static func isOlder(_ fields: Data, than known: Data?) -> Bool {
        guard let known = known.flatMap({ record(fields: $0) })?.modificationDate,
              let came = record(fields: fields)?.modificationDate else { return false }
        return came < known
    }

    nonisolated private static func contents(_ record: CKRecord) -> (data: Data, at: Date)? {
        guard let data = record.encryptedValues["data"] as? Data else { return nil }
        return (data, record["at"] as? Date ?? record.modificationDate ?? .distantPast)
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard let owner else { return }
        switch event {
        case .stateUpdate(let update):
            let data = try? JSONEncoder().encode(update.stateSerialization)
            await MainActor.run { owner.engineState(data) }
        case .accountChange(let change):
            let now: ICloudSync.Account
            switch change.changeType {
            case .signIn: now = .signedIn
            case .signOut, .switchAccounts: now = .signedOut
            @unknown default: now = .unknown
            }
            await MainActor.run { owner.accountChanged(now) }
            // Someone else's iCloud now: theirs, from the start.
            if case .switchAccounts = change.changeType { await MainActor.run { owner.accountChanged(.signedIn) } }
        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == CloudKitEngine.zoneID }) {
                await MainActor.run { owner.zoneGone() }
            }
        case .fetchedRecordZoneChanges(let changes):
            let arrivals = changes.modifications.compactMap { modification -> (String, Data, Date, Data)? in
                let record = modification.record
                guard let found = CloudKitEngine.contents(record) else {
                    let key = record.recordID.recordName
                    guard ICloudMerge.bookmarksPart(key) != nil else { return nil }
                    return (key, Data(), .distantPast, CloudKitEngine.fields(of: record))
                }
                return (record.recordID.recordName, found.data, found.at, CloudKitEngine.fields(of: record))
            }
            let gone = changes.deletions.map(\.recordID.recordName)
            await MainActor.run {
                owner.fetched(arrivals, gone: gone)
                owner.synced()
            }
        case .sentRecordZoneChanges(let changes):
            let saved = changes.savedRecords.map {
                ($0.recordID.recordName, CloudKitEngine.fields(of: $0), $0.encryptedValues["data"] as? Data)
            }
            let deleted = changes.deletedRecordIDs.map(\.recordName)
            var problems: [(key: String, line: String)] = []
            var actions: [@MainActor () -> Void] = []
            var bookmarkConflicts: [(String, Data, Date, Data)] = []
            for failure in changes.failedRecordSaves {
                let key = failure.record.recordID.recordName
                switch failure.error.code {
                case .serverRecordChanged:
                    if let theirs = failure.error.serverRecord {
                        let found = CloudKitEngine.contents(theirs)
                        let fields = CloudKitEngine.fields(of: theirs)
                        if ICloudMerge.bookmarksPart(key) != nil, let found {
                            bookmarkConflicts.append((key, found.data, found.at, fields))
                            continue
                        }
                        actions.append { owner.conflict(key, serverData: found?.data, serverAt: found?.at ?? .distantPast, fields: fields) }
                    }
                case .zoneNotFound:
                    // Deleted while this Mac had something to send: it
                    // turns off, and the zone isn't made again (SYNC.md).
                    actions.append { owner.zoneGone() }
                case .unknownItem:
                    actions.append { owner.forgetFields(key) }
                default:
                    // Anything the engine won't try again says so under
                    // the switch, with which record (idea 1423).
                    if let line = ICloudSync.upload(key, failed: failure.error) { problems.append((key, line)) }
                }
            }
            for (id, error) in changes.failedRecordDeletes where error.code != .unknownItem && error.code != .zoneNotFound {
                if let line = ICloudSync.upload(id.recordName, failed: error) { problems.append((id.recordName, line)) }
            }
            await MainActor.run {
                for (key, fields, data) in saved { owner.saved(key, fields: fields, data: data) }
                if !deleted.isEmpty { owner.deletedBookmarks(deleted) }
                if !bookmarkConflicts.isEmpty { owner.fetched(bookmarkConflicts, gone: []) }
                for action in actions { action() }
                if let problem = problems.first { owner.failed(problem.line, problems.map(\.key)) } else if !saved.isEmpty { owner.sent() }
            }
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] id in
            guard let owner = self?.owner else { return nil }
            guard let out = await MainActor.run(body: { owner.outgoing(id.recordName) }) else {
                // Nothing to send for it any more.
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
                return nil
            }
            let record = out.fields.flatMap { CloudKitEngine.record(fields: $0) }
                ?? CKRecord(recordType: ICloudSync.recordType, recordID: id)
            record.encryptedValues["data"] = out.data as NSData
            record["at"] = out.at as NSDate
            return record
        }
    }
}
