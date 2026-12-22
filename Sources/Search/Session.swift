import Foundation

// What was open last time. A list of addresses and their names, and which one
// you were looking at — nothing else, because everything else is either on the
// page or in the history file next door.

enum Session {
    struct Entry: Codable {
        var url: String
        var title: String
        var pin: String?
        /// The name you gave the tab, when you gave it one.
        var name: String?
        /// A pin's own page, the one it was pinned at (see Browser.goHome).
        var home: String?
        /// The group this ordinary tab belongs to, if any.
        var groupID: UUID? = nil
        /// A pin's identity, the same in every window (see Pins.swift).
        var pinID: UUID? = nil
        /// When you last left the tab, so tabs that close themselves count
        /// the night Search was quit (see Closing.swift). Nil in sessions
        /// written before then: those tabs start counting at launch.
        var touched: Date? = nil
        /// When it was last let go of (Tab.letGo). Nil when it never was.
        var letGo: Date? = nil
        /// A pin kept as a row (see Tab.listed). Nil for a square.
        var listed: Bool? = nil
        /// Silenced by hand from the tab's speaker or menu. False in sessions
        /// written before tabs could keep it.
        var muted: Bool = false
        /// A closed window's tab's own history, held while ⇧⌘T can still
        /// bring the window back (Windows.closed). Never written: it can
        /// hold what was typed into the page, and is left out of the keys.
        var keepsake: Browser.Keepsake? = nil
        /// An open tab's identity, the same in every window, while Settings ›
        /// Tabs › Same tabs in every window is on (see Twins.swift). Nil, and
        /// so not written, otherwise.
        var twinID: UUID? = nil

        /// The id of the tab this entry is, while it sits in a small window
        /// (Browser.openInLittleWindow). Closing that window takes out this
        /// entry and no other: two tabs can have the same address.
        var lifted: UUID? = nil
        /// A pin never looked at: `touched` is only when its tab was made, no
        /// look for a folded folder's peek to go by (see FolderPeek). Nil,
        /// and so not written, for every other tab and in older sessions.
        var unseen: Bool? = nil

        enum CodingKeys: String, CodingKey { case url, title, pin, name, home, groupID, pinID, touched, letGo, listed, muted, twinID, lifted, unseen }
    }

    struct Shape: Codable {
        var tabs: [Entry]
        var active: Int
        /// Nil in sessions written before tab groups existed. Written whether
        /// or not groups are turned on, so turning them off loses nothing.
        var groups: [TabGroup]? = nil
        /// Indices in `tabs`, so restored tabs can have new live identities.
        /// Written whether or not Split View is on, as groups are.
        var splits: [Split] = []
    }

    /// A split (see TabSplit), its pages by their place in `tabs`.
    struct Split: Codable {
        var tabs: [Int]
        var axis: TabSplit.Axis = .horizontal
        var sizes: [Double]
        /// The page last focused, by its place in `tabs`.
        var focused: Int?
        /// Pages stacked as well as side by side (TabSplit.lanes): how many
        /// each lane holds, and each page's share of its lane. Written only
        /// for those, so a row of pages is written as it always was, and a
        /// version that doesn't know them reads one as pages side by side.
        var lanes: [Int]? = nil
        var across: [Double]? = nil
        /// The pages minimized, by their place in `tabs`. Written only when
        /// there are some; a version that doesn't know it shows them all.
        var hidden: [Int]? = nil
    }

    /// The first space's is the session there always was; each other space
    /// keeps its own beside it.
    private static func file(_ space: UUID) -> URL {
        Store.file(space == Space.firstID ? "session.json" : "session-\(space.uuidString).json")
    }

    /// What a readable session file says after a fresh start. Its window's
    /// copy in windows.json may be older, even when this file is now empty.
    struct FreshRow {
        let hasUnpinnedTabs: Bool
        /// An older mirrored row must not publish these loose tabs back after launch.
        let discardedTwins: Set<UUID>
    }

    /// Settings › General › Start with a fresh window, at launch, before any
    /// window reads its row: each space's file keeps what you said to keep,
    /// as tabs that close themselves count it (see Closing.swift) — its
    /// pins, their letters, names, homes, whole; the tabs in its groups,
    /// with the groups (Arc's folders come in as groups, and a folder is
    /// never last time's leftovers); and a tab you named — and nothing else.
    /// A Split View pair stays only when both its pages do. No tab is marked
    /// as in front, so the window opens on an empty tab beside the pins (see
    /// Browser.restoreSession).
    static func startFresh(spaces: [UUID], mirroring: Bool) -> [UUID: FreshRow] {
        var rows: [UUID: FreshRow] = [:]
        for space in spaces {
            guard let shape = readIfPresent(space: space) else { continue }
            let left = fresh(shape)
            let discardedTwins = mirroring
                ? Set(shape.tabs.compactMap(\.twinID)).subtracting(left.tabs.compactMap(\.twinID)) : []
            rows[space] = FreshRow(hasUnpinnedTabs: left.tabs.contains { $0.pin == nil }, discardedTwins: discardedTwins)
            if left.tabs.count != shape.tabs.count || shape.active >= 0 {
                write(now: true, space: space, left)
            }
        }
        return rows
    }

    /// A row as a fresh start leaves it (see startFresh).
    static func fresh(_ shape: Shape, discardingTwins: Set<UUID> = []) -> Shape {
        let groups = shape.groups ?? []
        let grouped = Set(groups.map(\.id))
        var places: [Int: Int] = [:]
        var tabs: [Entry] = []
        for (index, entry) in shape.tabs.enumerated() {
            let kept = entry.pin != nil || entry.name != nil || entry.groupID.map(grouped.contains) == true
            guard kept, entry.twinID.map(discardingTwins.contains) != true else { continue }
            places[index] = tabs.count
            tabs.append(entry)
        }
        let keptGroups = groups.filter { group in tabs.contains { $0.groupID == group.id } }
        let splits = shape.splits.compactMap { pair -> Split? in
            let moved = pair.tabs.compactMap { places[$0] }
            guard moved.count == pair.tabs.count else { return nil }
            var kept = pair
            kept.tabs = moved
            kept.focused = pair.focused.flatMap { places[$0] }
            kept.hidden = pair.hidden?.compactMap { places[$0] }
            return kept
        }
        return Shape(tabs: tabs, active: -1, groups: keptGroups.isEmpty ? nil : keptGroups, splits: splits)
    }

    /// A space deleted: its file set aside in Backups (see Backups.Going),
    /// so tabs a sync took away, or a slip, can still be found.
    static func erase(space: UUID, _ going: Backups.Going) {
        guard space != Space.firstID else { return }
        Backups.setAside(file(space), going)
    }

    static func read(space: UUID = Space.firstID) -> Shape {
        readIfPresent(space: space) ?? Shape(tabs: [], active: 0)
    }

    private static func readIfPresent(space: UUID) -> Shape? {
        let file = file(space)
        guard let data = try? Data(contentsOf: file) else { return nil }
        guard let shape = try? JSONDecoder().decode(Shape.self, from: data) else {
            // A file that's there but won't decode is not the same as no
            // file: something wrote it, and overwriting it on the next save
            // without a trace is how yesterday's tabs actually disappear.
            // Set aside, and the newest copy kept that reads (Backups)
            // brought back in its place.
            let kept = Store.recover(file) { (try? JSONDecoder().decode(Shape.self, from: $0)) != nil }
            return kept.flatMap { try? JSONDecoder().decode(Shape.self, from: $0) }
        }
        return shape
    }

    /// `now` writes on the calling thread. Quitting doesn't wait for a
    /// background queue, and a session handed to one on the way out is a
    /// session that may never reach the disk.
    static func write(now: Bool = false, space: UUID = Space.firstID, _ shape: Shape) {
        // One after another, the newest last (see Disk).
        Disk.write(file(space), now: now) { try? JSONEncoder().encode(shape) }
    }
}

// The groups are the one part of the file an older or newer version may not
// agree on, so they are read leniently: a value that doesn't make sense is
// taken for no groups at all, never for a file that won't decode. That would
// put the whole session in quarantine and bring back not a single tab. An
// older version reading this file skips both keys, as JSONDecoder skips any
// key it isn't asked for. In extensions, so the memberwise initialisers stay.

extension Session.Entry {
    private enum Keys: String, CodingKey { case url, title, pin, name, home, groupID, pinID, touched, letGo, listed, muted, twinID, lifted, unseen }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        url = try c.decode(String.self, forKey: .url)
        title = try c.decode(String.self, forKey: .title)
        pin = try c.decodeIfPresent(String.self, forKey: .pin)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        home = try c.decodeIfPresent(String.self, forKey: .home)
        groupID = try? c.decodeIfPresent(UUID.self, forKey: .groupID)
        pinID = try? c.decodeIfPresent(UUID.self, forKey: .pinID)
        touched = try? c.decodeIfPresent(Date.self, forKey: .touched)
        letGo = try? c.decodeIfPresent(Date.self, forKey: .letGo)
        listed = try? c.decodeIfPresent(Bool.self, forKey: .listed)
        muted = (try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? false
        twinID = try? c.decodeIfPresent(UUID.self, forKey: .twinID)
        lifted = try? c.decodeIfPresent(UUID.self, forKey: .lifted)
        unseen = try? c.decodeIfPresent(Bool.self, forKey: .unseen)
    }
}

extension Session.Shape {
    private enum Keys: String, CodingKey { case tabs, active, groups, splits }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        tabs = try c.decode([Session.Entry].self, forKey: .tabs)
        active = try c.decode(Int.self, forKey: .active)
        groups = try? c.decodeIfPresent([TabGroup].self, forKey: .groups)
        splits = (try? c.decodeIfPresent([Session.Split].self, forKey: .splits)) ?? []
    }
}

extension Session.Split {
    private enum Keys: String, CodingKey { case tabs, axis, sizes, focused, left, right, fraction, lanes, across, hidden }

    /// Leniently: an axis this version doesn't know is drawn side by side,
    /// and the first shape Split View was written in on main — a left, a
    /// right and a fraction — still reads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let tabs = try? c.decode([Int].self, forKey: .tabs) {
            self.tabs = tabs
            sizes = (try? c.decode([Double].self, forKey: .sizes)) ?? TabSplit.even(tabs.count)
        } else {
            let left = try c.decode(Int.self, forKey: .left)
            let right = try c.decode(Int.self, forKey: .right)
            let fraction = (try? c.decode(Double.self, forKey: .fraction)) ?? 0.5
            tabs = [left, right]
            sizes = [fraction, 1 - fraction]
        }
        axis = (try? c.decodeIfPresent(TabSplit.Axis.self, forKey: .axis)) ?? .horizontal
        focused = try? c.decodeIfPresent(Int.self, forKey: .focused)
        lanes = try? c.decodeIfPresent([Int].self, forKey: .lanes)
        across = try? c.decodeIfPresent([Double].self, forKey: .across)
        hidden = try? c.decodeIfPresent([Int].self, forKey: .hidden)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(tabs, forKey: .tabs)
        try c.encode(axis, forKey: .axis)
        try c.encode(sizes, forKey: .sizes)
        try c.encodeIfPresent(focused, forKey: .focused)
        try c.encodeIfPresent(lanes, forKey: .lanes)
        try c.encodeIfPresent(across, forKey: .across)
        try c.encodeIfPresent(hidden, forKey: .hidden)
    }
}
