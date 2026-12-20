import Foundation

// Arc's sidebar, read: its spaces and what is pinned in each, and the
// favourites above them. Arc keeps them in one plain JSON file beside its
// profiles, StorableSidebar.json — no key, no keychain, nothing signed in.
// This only reads it and says what is there; the import sheet makes the
// spaces and pins (see ImportPanel).
//
// The file keeps everything in flat lists of an id followed by its object:
// spaces, and items — a tab, a folder ("list"), or a container of items —
// joined by parentID and childrenIds. A space names its containers the same
// way, a label followed by an id: the "pinned" one is what we take; the
// "unpinned" one is Arc's Today, which lives a day and is left behind.
//
// Read as damaged files are: a folder is taken once and no deeper than 64,
// only http and https addresses come, a password in one is dropped, and a
// file larger than any real sidebar isn't read at all.

struct ArcSidebar: Equatable {
    struct Item: Equatable {
        var title: String
        var url: URL
        var name: String? = nil
    }
    struct Folder: Equatable { var title: String
        var items: [Node]
        var color: Int?
    }
    indirect enum Node: Equatable { case item(Item), folder(Folder) }
    struct Space: Equatable {
        var name: String
        /// Arc's own, kept for the day it is wanted as it was.
        var emoji: String?
        /// One of Spaces.icons, from Arc.symbol(emoji:arcIcon:name:).
        var symbol: String
        /// The Chromium profile folder the space signs in with: "Default",
        /// or another's ("Profile 1"), which is a space with sign-ins of
        /// its own.
        var profile: String
        /// In Arc's order, folders kept as folders.
        var pinned: [Node]
        /// One of Spaces.colours, and a gradient over it, for a browser
        /// that keeps one (Zen's space themes); Arc's spaces come without.
        var colour = 0
        var gradient: SpaceGradient? = nil
        /// Its own pins, for a browser that keeps them by space (Dia's,
        /// Ardia's and Yab's favourites, Search's own squares); nil for the
        /// favourites of its profile.
        var favorites: [Item]? = nil
        /// Its open tabs, asleep in it, each with its tab group's name: only
        /// a Search spaces file brings these (see SpacesExport).
        var open: [Open] = []
    }
    struct Open: Equatable { var item: Item
        var group: String?
    }
    /// The icons at the top, shared by every space of their profile.
    var favorites: [Item]
    /// The same, by the profile they belong to ("Default", "Profile 1"),
    /// for giving each space only its own profile's.
    var favoritesByProfile: [String: [Item]] = [:]
    var spaces: [Space]
    /// What its profiles are called, by the key a space names its profile
    /// with; nil for Arc's, read from its Local State.
    var profileNames: [String: String]? = nil
    /// Pins every space of this window's profile shows (Search's own, from
    /// a spaces file): shared again, or each space's own with spaces off.
    var everySpace: [Item] = []
    /// Each space's name by the other browser's own id for it (Zen's
    /// workspace), for the open tabs read from a file that doesn't name
    /// the spaces (#1872).
    var spaceNames: [String: String] = [:]

    var pinnedCount: Int {
        spaces.reduce(0) { $0 + Arc.count($1.pinned) + ($1.favorites?.count ?? 0) }
    }
}

enum Arc {
    /// Beside Arc's profiles, under Chromium.base: a test run reads a
    /// made-up one from its own folder.
    static var file: URL {
        Chromium.base.appendingPathComponent("Arc/StorableSidebar.json")
    }

    /// The names Arc shows for its profiles, by folder ("Profile 1" →
    /// "Raycast"), from Chromium's Local State: only the names, nothing
    /// else read from it. Empty when it can't be read.
    static func profileNames() -> [String: String] {
        let state = Chromium.base.appendingPathComponent("Arc/User Data/Local State")
        guard let size = (try? FileManager.default.attributesOfItem(atPath: state.path))?[.size] as? NSNumber,
              size.intValue <= 16 << 20,
              let data = try? Data(contentsOf: state),
              let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (top["profile"] as? [String: Any])?["info_cache"] as? [String: Any]
        else {
            return [:]
        }
        var names: [String: String] = [:]
        for (folder, info) in cache {
            guard let name = (info as? [String: Any])?["name"] as? String else {
                continue
            }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                names[folder] = String(trimmed.prefix(60))
            }
        }
        return names
    }

    /// Arc's sidebar for one profile ("Default", "Profile 1"), or for every
    /// one when nil. Nil when there is no file or it doesn't read.
    static func sidebar(profile: String?) -> ArcSidebar? {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber,
              size.intValue <= 32 << 20,
              let data = try? Data(contentsOf: file)
        else {
            return nil
        }
        return parse(data, profile: profile)
    }

    /// How many spaces and pinned things there are, for the sheet's counts.
    static func counts(profile: String?) -> (spaces: Int, pinned: Int)? {
        sidebar(profile: profile).map { ($0.spaces.count, $0.pinnedCount + $0.favorites.count) }
    }

    static func parse(_ data: Data, profile wanted: String?) -> ArcSidebar? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let containers = (top["sidebar"] as? [String: Any])?["containers"] as? [Any],
              let main = containers.compactMap({ $0 as? [String: Any] }).first(where: { $0["spaces"] != nil })
        else {
            return nil
        }

        var items: [String: [String: Any]] = [:]
        for case let item as [String: Any] in (main["items"] as? [Any]) ?? [] {
            if let id = item["id"] as? String {
                items[id] = item
            }
        }
        let inProfile = { (name: String) in wanted == nil || wanted == name }

        // What a container or folder holds, in order: each item once, no
        // more than 64 folders down and 5000 things in all.
        var taken = Set<String>()
        var total = 0
        func nodes(under id: String, depth: Int) -> [ArcSidebar.Node] {
            guard depth < 64, let children = items[id]?["childrenIds"] as? [Any] else {
                return []
            }
            return children.compactMap { child -> ArcSidebar.Node? in
                guard let childID = child as? String,
                      total < 5000,
                      taken.insert(childID).inserted,
                      let item = items[childID],
                      let data = item["data"] as? [String: Any]
                else {
                    return nil
                }
                if let tab = data["tab"] as? [String: Any] {
                    guard let url = page(tab["savedURL"] as? String) else {
                        return nil
                    }
                    total += 1
                    // Arc keeps a name typed for the tab on the item,
                    // beside the page's own savedTitle inside the tab.
                    let label = named(item["title"] as? String)
                    let savedTitle = named(tab["savedTitle"] as? String)
                    let title = savedTitle ?? label ?? url.host() ?? url.absoluteString
                    return .item(.init(title: title, url: url, name: label == savedTitle ? nil : label))
                }
                if data["list"] != nil {
                    let inside = nodes(under: childID, depth: depth + 1)
                    guard !inside.isEmpty else {
                        return nil
                    }
                    return .folder(.init(title: named(item["title"] as? String) ?? "Folder", items: inside))
                }
                return nil
            }
        }

        var spaces: [ArcSidebar.Space] = []
        for case let space as [String: Any] in (main["spaces"] as? [Any]) ?? [] {
            let profile = profileName(space["profile"])
            guard inProfile(profile) else {
                continue
            }
            let name = named(space["title"] as? String) ?? "Space"
            let iconType = (space["customInfo"] as? [String: Any])?["iconType"] as? [String: Any]
            let emoji = iconType?["emoji_v2"] as? String
            let arcIcon = iconType?["icon"] as? String
            let pinned = container("pinned", in: space["newContainerIDs"] as? [Any])
                ?? container("pinned", in: space["containerIDs"] as? [Any])
            spaces.append(.init(
                name: name,
                emoji: emoji,
                symbol: symbol(emoji: emoji, arcIcon: arcIcon, name: name),
                profile: profile,
                pinned: pinned.map { nodes(under: $0, depth: 0) } ?? []
            ))
        }

        // The favourites: a profile followed by its container's id.
        var favorites: [ArcSidebar.Item] = []
        var byProfile: [String: [ArcSidebar.Item]] = [:]
        let tops = (main["topAppsContainerIDs"] as? [Any]) ?? []
        for (index, entry) in tops.enumerated() where !(entry is String) {
            let profile = profileName(entry)
            guard index + 1 < tops.count, let id = tops[index + 1] as? String, inProfile(profile) else {
                continue
            }
            for node in nodes(under: id, depth: 0) {
                if case .item(let item) = node {
                    favorites.append(item)
                    byProfile[profile, default: []].append(item)
                }
            }
        }
        return ArcSidebar(favorites: favorites, favoritesByProfile: byProfile, spaces: spaces)
    }

    /// The id after `label` in a space's list of containers. Arc has written
    /// the label as a string and, lately, as an object keyed by it.
    private static func container(_ label: String, in list: [Any]?) -> String? {
        guard let list else {
            return nil
        }
        for (index, entry) in list.enumerated() where index + 1 < list.count {
            let matches = (entry as? String) == label || (entry as? [String: Any])?[label] != nil
            if matches, let id = list[index + 1] as? String {
                return id
            }
        }
        return nil
    }

    /// "Default", or the folder of the profile a space or favourites belong
    /// to: {"default": {}} or {"custom": {"_0": {"directoryBasename": …}}}.
    private static func profileName(_ value: Any?) -> String {
        guard let custom = (value as? [String: Any])?["custom"] as? [String: Any] else {
            return "Default"
        }
        let inner = (custom["_0"] as? [String: Any]) ?? custom
        return (inner["directoryBasename"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Default"
    }

    /// A web address, with any password in it left behind.
    static func page(_ text: String?) -> URL? {
        guard let text,
              var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return nil
        }
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    static func named(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return String(trimmed.prefix(300))
    }

    static func count(_ nodes: [ArcSidebar.Node]) -> Int {
        nodes.reduce(0) { total, node in
            switch node {
            case .item:
                return total + 1
            case .folder(let folder):
                return total + count(folder.items)
            }
        }
    }

    // MARK: - the space's picture

    /// Arc's emoji as the nearest of Search's space pictures (Spaces.icons),
    /// then the space's name, then a briefcase. The one table for both.
    static func symbol(emoji: String?, arcIcon: String? = nil, zenIcon: String? = nil, name: String) -> String {
        // One of Arc's own icons, {"icon": "bulb"}, in place of an emoji,
        // or one of Zen's, by the name of its picture ("game-controller").
        if let arcIcon, let symbol = byArcIcon[arcIcon.lowercased()] {
            return symbol
        }
        if let zenIcon, let symbol = byZenIcon[zenIcon.lowercased()] {
            return symbol
        }
        if let emoji {
            // The same emoji with or without the mark asking for its
            // coloured form (U+FE0F), which Arc writes on some.
            let bare = String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F }))
            for (symbol, emojis) in byEmoji where emojis.contains(bare) {
                return symbol
            }
        }
        // Whole words, or the start of one for the longer keys: "ai" is a
        // word here, not the middle of "maison".
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        for (symbol, keys) in byWord
            where keys
            .contains(where: { key in words.contains { $0 == key || (key.count >= 4 && $0.hasPrefix(key)) } }) {
            return symbol
        }
        return "briefcase"
    }

    /// Arc's built-in space icons, by the name its sidebar file gives them
    /// (#832). Those not here fall back to the space's name.
    private static let byArcIcon: [String: String] = [
        "construction": "chevron.left.forwardslash.chevron.right",
        "people": "heart",
        "star": "sparkles",
        "bulb": "lightbulb",
        "leaf": "leaf",
        "pizza": "cup.and.saucer",
    ]

    /// Zen's space icons, by the name of the picture it draws
    /// (chrome://browser/skin/zen-icons/selectable/<name>.svg).
    private static let byZenIcon: [String: String] = {
        var out: [String: String] = [:]
        let groups: [(String, [String])] = [
            ("airplane", ["airplane", "globe", "globe-1", "map", "location", "navigate", "planet"]),
            ("dumbbell", ["american-football", "baseball", "weight"]),
            ("cart", ["basket", "card", "wallet", "coins", "logo-usd", "shirt", "present"]),
            ("house", ["bed"]),
            ("book", ["book", "bookmark", "page", "logo-rss"]),
            ("briefcase", ["briefcase", "inbox", "mail", "stats-chart", "time", "call", "chat"]),
            ("paintpalette", ["brush", "palette", "shapes"]),
            ("camera", ["image"]),
            (
                "chevron.left.forwardslash.chevron.right",
                ["bug", "code", "logo-github", "extension-puzzle", "build", "construct"]
            ),
            ("terminal", ["terminal"]),
            ("cup.and.saucer", ["cafe", "cutlery", "fast-food", "pizza", "egg", "ice-cream"]),
            ("gamecontroller", ["game-controller"]),
            ("heart", ["heart", "people"]),
            ("leaf", ["leaf", "water", "paw", "fish"]),
            ("lightbulb", ["lightning", "flame"]),
            ("brain.head.profile", ["flask", "nuclear"]),
            ("graduationcap", ["school"]),
            ("music.note", ["music", "volume-high"]),
            ("film", ["video", "ticket"]),
            ("sparkles", ["star", "star-1", "tada", "rocket"]),
            ("beach.umbrella", ["sun"]),
        ]
        for (symbol, names) in groups {
            for name in names {
                out[name] = symbol
            }
        }
        return out
    }()

    private static let byEmoji: [(String, [String])] = [
        ("briefcase", ["💼", "👔", "📊", "📈", "🗂"]),
        ("building.2", ["🏢", "🏛", "🏙"]),
        ("house", ["🏠", "🏡", "🛋"]),
        ("desktopcomputer", ["🖥"]),
        ("laptopcomputer", ["💻"]),
        ("terminal", ["⌨", "🧑‍💻", "👨‍💻", "👩‍💻"]),
        ("chevron.left.forwardslash.chevron.right", ["🧑‍🔧", "🛠", "🔧", "⚙"]),
        ("sparkles", ["✨", "🤖", "🪄", "⭐", "🌟"]),
        ("brain.head.profile", ["🧠"]),
        ("lightbulb", ["💡"]),
        ("gamecontroller", ["🎮", "🕹", "👾"]),
        ("beach.umbrella", ["🏖", "🌴", "⛱", "🏝"]),
        ("cup.and.saucer", ["☕", "🍵", "🫖"]),
        ("music.note", ["🎵", "🎶", "🎧", "🎸", "🎹"]),
        ("film", ["🎬", "🍿", "📺", "🎥"]),
        ("paintpalette", ["🎨", "🖌", "🖍", "✏"]),
        ("camera", ["📷", "📸"]),
        ("book", ["📚", "📖", "📕", "📘", "📰"]),
        ("graduationcap", ["🎓", "🏫", "✍"]),
        ("cart", ["🛒", "🛍", "💸", "💰", "💳"]),
        ("airplane", ["✈", "🧳", "🌍", "🌎", "🌏", "🗺"]),
        ("dumbbell", ["🏋", "💪", "🏃", "⚽", "🏀"]),
        ("leaf", ["🌿", "🌱", "🍃", "🦋", "🌸", "🌳"]),
        ("heart", ["❤", "💖", "💕", "🥰", "😍"]),
    ]

    private static let byWord: [(String, [String])] = [
        ("briefcase", ["work", "job", "office", "boulot", "travail", "client"]),
        ("house", ["home", "perso", "personal", "maison", "family", "famille"]),
        ("chevron.left.forwardslash.chevron.right", ["code", "dev", "github", "eng"]),
        ("sparkles", ["ai", "gpt", "claude", "llm"]),
        ("graduationcap", ["school", "study", "studies", "course", "cours", "uni", "école"]),
        ("book", ["read", "lecture", "news", "research"]),
        ("paintpalette", ["design", "art", "creative", "figma"]),
        ("music.note", ["music", "musique"]),
        ("gamecontroller", ["game", "gaming", "jeu"]),
        ("cart", ["shop", "achat", "money", "finance"]),
        ("airplane", ["travel", "trip", "voyage"]),
        ("dumbbell", ["sport", "gym", "fitness"]),
        ("film", ["film", "movie", "video", "watch"]),
    ]
}

extension ImportSource {
    /// The browser's spaces and pins — Arc's sidebar, or Zen's spaces read
    /// into the same shape (see ImportZen.swift) — nil for any other.
    func arcSidebar(profile: String?) -> ArcSidebar? {
        switch self {
        case .chromium(let source) where source.name == "Arc":
            return Arc.sidebar(profile: profile)
        case .mozilla(let source) where source.keepsSpaces:
            return Zen.sidebar(in: source, profile: profile)
        default:
            return moreSidebar(profile: profile)
        }
    }

    func arcCounts(profile: String?) -> (spaces: Int, pinned: Int)? {
        switch self {
        case .chromium(let source) where source.name == "Arc":
            return Arc.counts(profile: profile)
        case .mozilla(let source) where source.keepsSpaces:
            return Zen.counts(in: source, profile: profile)
        default:
            return moreCounts(profile: profile)
        }
    }

    /// Whether its open tabs are its pinned tabs again, as Arc's session
    /// file holds what its spaces do: then they don't come both ways.
    var sessionRepeatsSpaces: Bool {
        if case .chromium(let source) = self {
            return source.name == "Arc"
        }
        return false
    }
}
