import Foundation

// Folders among the pinned rows, as in Arc's pinned list: a folder holds
// pinned rows and other folders, folds and opens, and is the space's own.
// Only rows go in one (a square never does, nor a pin every space shows),
// and only while Settings › Spaces & Pins › Pinned rows and Folders in pinned rows are both on
// are they drawn; turned off, the rows come back flat, and their folders
// wait for the switch, as tab groups do.
//
// Which folder a pin is in is the pin's own (PinDef.folder, in pins.json);
// the folders themselves, their names, which one holds which and whether
// they are folded, are kept in pin-folders.json, by space. pins.json stays
// what an older version can read: one that rewrites it drops the folder of
// each pin and keeps the pins.
//
// A folder can follow a pin at its own level. Folders without a preceding
// pin still come first, in file order, as in older files.
//
// A live folder (LiveFolders.swift) is one filled from a web feed rather
// than by hand: it holds the feed's latest posts, never a pin or a folder.

struct PinFolder: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    /// The folder that holds this one; nil at the top of the rows.
    var parent: UUID? = nil
    var collapsed: Bool = false
    /// The preceding sibling pin's permanent PinDef.id, never a window's Tab.id.
    var afterPin: UUID? = nil
    /// A live folder's feed. Left out of the file for any other folder; a
    /// version that doesn't know it reads a live folder as an empty one.
    var feed: URL? = nil
    /// A live folder's posts as last fetched, kept so a launch without the
    /// network still has them.
    var items: [FeedItem]? = nil
    /// Index in the tab group palette. None is omitted, as in an older file.
    var color: Int? = nil

    var isLive: Bool { feed != nil }
}

/// One post of a live folder's feed: opened as a bookmark is, never a pin.
struct FeedItem: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var link: URL
}

extension PinFolder {
    private enum Keys: String, CodingKey { case id, name, parent, collapsed, afterPin, feed, items, color }

    /// Leniently, as TabGroup: a folder saved without its folded state is
    /// an open one, and a parent that doesn't read is the top.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        parent = try? c.decodeIfPresent(UUID.self, forKey: .parent)
        collapsed = (try? c.decodeIfPresent(Bool.self, forKey: .collapsed)) ?? false
        afterPin = try? c.decodeIfPresent(UUID.self, forKey: .afterPin)
        color = try? c.decodeIfPresent(Int.self, forKey: .color)
        feed = try? c.decodeIfPresent(URL.self, forKey: .feed)
        items = feed == nil ? nil : (try? c.decodeIfPresent([FeedItem].self, forKey: .items)) ?? nil
    }
}

/// The shape of the folders, worked out: what is drawn, what may go where.
/// Pure, so the tests can hold it.
enum PinTree {
    /// Five folders deep, no deeper. Arc lets them go on; at 14 points a
    /// level, a pin in the fifth still has room for its title in the
    /// column's 232 points.
    static let maxDepth = 5

    /// One line of the pinned rows: a folder's heading or a pin, with how
    /// far in it is set (0 at the top).
    enum Line: Equatable {
        case folder(PinFolder, depth: Int)
        case pin(UUID, depth: Int)
        /// A live folder's post.
        case item(FeedItem, folder: UUID, depth: Int)
    }

    /// The folders as they can be trusted: a parent that is gone, or a
    /// folder that would hold itself, puts the folder at the top; one deeper
    /// than maxDepth goes into the deepest folder above it that may hold it.
    static func sanitized(_ folders: [PinFolder]) -> [PinFolder] {
        // Walk parents by ID, keeping the first folder for a repeated ID.
        var indices: [UUID: Int] = [:]
        var out: [PinFolder] = []
        for folder in folders where indices[folder.id] == nil {
            indices[folder.id] = out.count
            out.append(folder)
        }
        for index in out.indices {
            guard let parent = out[index].parent else { continue }
            if let at = indices[parent], at != index, !out[at].isLive { continue }
            out[index].parent = nil
        }
        // Cycles: walk up from each; a folder met twice is cut loose there.
        for index in out.indices {
            guard out[index].parent != nil else { continue }
            var visited: Set<UUID> = [out[index].id]
            var current = out[index].parent
            while let id = current, let at = indices[id] {
                guard visited.insert(id).inserted else { out[index].parent = nil; break }
                current = out[at].parent
            }
        }
        // Too deep: up to the ancestor at maxDepth - 1.
        for index in out.indices {
            var chain: [UUID] = []
            var current = out[index].parent
            while let id = current, let at = indices[id] {
                chain.append(id)
                current = out[at].parent
            }
            if chain.count >= maxDepth {
                out[index].parent = chain.suffix(maxDepth - 1).first
            }
        }
        return out
    }

    /// The folders above one, nearest first.
    static func ancestors(of id: UUID, in folders: [PinFolder]) -> [UUID] {
        var chain: [UUID] = []
        var current = folders.first { $0.id == id }?.parent
        while let parent = current, !chain.contains(parent), let found = folders.first(where: { $0.id == parent }) {
            chain.append(parent)
            current = found.parent
        }
        return chain
    }

    /// 1 for a folder at the top, 2 for one inside it, and so on.
    static func depth(of id: UUID, in folders: [PinFolder]) -> Int {
        ancestors(of: id, in: folders).count + 1
    }

    /// How many levels a folder and what it holds take: 1 for one holding
    /// no folder.
    static func height(of id: UUID, in folders: [PinFolder]) -> Int {
        var best = 1
        var stack: [(UUID, Int)] = [(id, 1)]
        var seen = Set<UUID>()
        while let (current, level) = stack.popLast() {
            guard seen.insert(current).inserted else { continue }
            best = max(best, level)
            for child in folders where child.parent == current { stack.append((child.id, level + 1)) }
        }
        return best
    }

    /// Whether a folder may go into another (nil: the top), staying within
    /// maxDepth and never inside itself.
    static func canMove(_ id: UUID, into parent: UUID?, in folders: [PinFolder]) -> Bool {
        guard let parent else { return true }
        if isLive(parent, in: folders) { return false }
        if parent == id || ancestors(of: parent, in: folders).contains(id) { return false }
        return depth(of: parent, in: folders) + height(of: id, in: folders) <= maxDepth
    }

    /// Whether a new folder may be made inside `parent`.
    static func canMake(in parent: UUID?, in folders: [PinFolder]) -> Bool {
        guard let parent else { return true }
        return folders.contains { $0.id == parent } && !isLive(parent, in: folders)
            && depth(of: parent, in: folders) < maxDepth
    }

    /// Whether a folder is a live one: no pin and no folder goes in it.
    static func isLive(_ id: UUID?, in folders: [PinFolder]) -> Bool {
        guard let id else { return false }
        return folders.contains { $0.id == id && $0.isLive }
    }

    /// A folder taken away: what it held, folders and pins, goes up into
    /// the folder that held it.
    static func removing(_ id: UUID, folders: [PinFolder], pins: [PinDef]) -> (folders: [PinFolder], pins: [PinDef]) {
        guard let gone = folders.first(where: { $0.id == id }) else { return (folders, pins) }
        let kept = folders.filter { $0.id != id }.map { folder -> PinFolder in
            var folder = folder
            if folder.parent == id {
                folder.parent = gone.parent
                if folder.afterPin == nil { folder.afterPin = gone.afterPin }
            }
            return folder
        }
        let moved = pins.map { pin -> PinDef in
            var pin = pin
            if pin.folder == id { pin.folder = gone.parent }
            return pin
        }
        return (kept, moved)
    }

    /// A folder and every folder inside it.
    static func subtree(_ id: UUID, in folders: [PinFolder]) -> Set<UUID> {
        guard folders.contains(where: { $0.id == id }) else { return [] }
        return Set(folders.map(\.id).filter { $0 == id || ancestors(of: $0, in: folders).contains(id) })
    }

    /// A folder and everything set in it carried to another space's folders
    /// (Move Folder to Space): out of `source`, and at the top of `target`
    /// after its own folders, the folders inside it keeping their places
    /// under it. Unchanged when `id` isn't in `source`.
    static func carrying(_ id: UUID, from source: [PinFolder], onto target: [PinFolder])
        -> (left: [PinFolder], there: [PinFolder]) {
        let carried = subtree(id, in: source)
        guard !carried.isEmpty else { return (source, target) }
        // The root lands at the top: the folder it sat in stays behind.
        let moved = source.filter { carried.contains($0.id) }.map { folder -> PinFolder in
            var folder = folder
            if folder.id == id { folder.parent = nil; folder.afterPin = nil }
            return folder
        }
        return (source.filter { !carried.contains($0.id) }, target.filter { !carried.contains($0.id) } + moved)
    }

    /// A folder opens in place, followed by its contents unless folded.
    /// A pin whose folder is gone is at the top. `pins` are the rows
    /// only, in their order; `showing`, a pin drawn even inside a folded
    /// folder, as Arc keeps the page you are on in sight; `kept`, pins
    /// drawn under the heading in sight while their folder, or one it is
    /// in, is folded, as Arc keeps the pages you have open (#1603).
    static func lines(pins: [(id: UUID, folder: UUID?)], folders: [PinFolder], showing: UUID? = nil,
                      kept: Set<UUID> = [], pinID: (UUID) -> UUID = { $0 }) -> [Line] {
        if folders.isEmpty { return pins.map { .pin($0.id, depth: 0) } }
        let folders = sanitized(folders)
        // Keep each level in its original order. Pins without a folder
        // and pins naming a missing or live one belong at the top.
        let children = Dictionary(grouping: folders, by: \.parent)
        let ids = Set(folders.lazy.filter { !$0.isLive }.map(\.id))
        let rows = Dictionary(grouping: pins) { pin in
            pin.folder.flatMap { ids.contains($0) ? $0 : nil }
        }
        var out: [Line] = []
        func walk(_ parent: UUID?, depth: Int, folded: Bool) {
            let siblings = rows[parent] ?? []
            let headings = children[parent] ?? []
            func draw(_ folder: PinFolder) {
                if !folded { out.append(.folder(folder, depth: depth)) }
                if folder.isLive {
                    if !folded && !folder.collapsed {
                        for item in folder.items ?? [] { out.append(.item(item, folder: folder.id, depth: depth + 1)) }
                    }
                } else {
                    walk(folder.id, depth: depth + 1, folded: folded || folder.collapsed)
                }
            }
            // Resolve anchors only among direct siblings. A stale anchor must
            // never hide a folder, or take it into a different branch.
            var following: [UUID: [PinFolder]] = [:]
            let keys = headings.contains { $0.afterPin != nil } ? Set(siblings.map { pinID($0.id) }) : []
            for folder in headings {
                if let key = folder.afterPin, keys.contains(key) {
                    following[key, default: []].append(folder)
                } else { draw(folder) }
            }
            for pin in siblings {
                if !folded || pin.id == showing || kept.contains(pin.id) {
                    out.append(.pin(pin.id, depth: depth))
                }
                for folder in following.removeValue(forKey: pinID(pin.id)) ?? [] { draw(folder) }
            }
        }
        walk(nil, depth: 0, folded: false)
        return out
    }

    /// Of the pins `kept` in view under a folded folder, the one used last in
    /// each folded folder in sight, as Arc leaves it, and no other. The
    /// outermost folded folder counts: the headings inside it are out of
    /// sight. None where the one used last isn't kept: closed with ⌘W, it
    /// doesn't bring up the one before it. `showing`, the page in front, is
    /// the last used of its own folder.
    static func lastKept(_ kept: Set<UUID>, pins: [(id: UUID, folder: UUID?, looked: Date?)], folders: [PinFolder],
                         showing: UUID? = nil) -> Set<UUID> {
        guard !kept.isEmpty else { return [] }
        let folders = sanitized(folders)
        let folded = Set(folders.filter(\.collapsed).map(\.id))
        var last: [UUID: (id: UUID, looked: Date)] = [:]
        for pin in pins {
            guard let id = pin.folder, let looked = pin.id == showing ? .distantFuture : pin.looked,
                  let top = ([id] + ancestors(of: id, in: folders)).last(where: folded.contains) else { continue }
            if let other = last[top], other.looked >= looked { continue }
            last[top] = (pin.id, looked)
        }
        return Set(last.values.map(\.id)).intersection(kept)
    }

    /// The pins in the order the lines draw them, for a row whose order on
    /// disk should match what is seen.
    static func ordered(_ pins: [PinDef], folders: [PinFolder]) -> [PinDef] {
        let byID = Dictionary(pins.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return orderedIDs(pins.map { ($0.id, $0.folder) }, folders: folders).compactMap { byID[$0] }
    }

    /// A space's pins in the order pins.json and sync keep them: each
    /// level's folders first, wherever this Mac shows them among the pins
    /// (afterPin). In the order shown here, two Macs with a folder in two
    /// places would each write the other's list again, for ever. Every
    /// level's own order is the same either way, so the rows are too.
    static func kept(_ pins: [PinDef], folders: [PinFolder]) -> [PinDef] {
        guard folders.contains(where: { $0.afterPin != nil }) else { return pins }
        let plain = folders.map { folder -> PinFolder in
            var folder = folder
            folder.afterPin = nil
            return folder
        }
        return pins.filter { $0.listed != true } + ordered(pins.filter { $0.listed == true }, folders: plain)
    }

    /// The same, by id: every pin, each once, folded folders opened.
    static func orderedIDs(_ pins: [(id: UUID, folder: UUID?)], folders: [PinFolder],
                           pinID: (UUID) -> UUID = { $0 }) -> [UUID] {
        let open = folders.map { folder -> PinFolder in
            var folder = folder
            folder.collapsed = false
            return folder
        }
        return lines(pins: pins, folders: open, pinID: pinID).compactMap { line in
            if case .pin(let id, _) = line { return id }
            return nil
        }
    }

    /// The pages a folded folder's peek lists (FolderPeek.swift): the pins
    /// in that folder itself, not in the folders inside it, the one looked
    /// at last first. A pin with no look to go by (`looked` nil) comes after
    /// every one that has, in the order given, the folder's. None for a
    /// folder that is open, live, or gone.
    static func peek(_ id: UUID, pins: [(id: UUID, folder: UUID?, looked: Date?)], folders: [PinFolder]) -> [UUID] {
        guard let folder = sanitized(folders).first(where: { $0.id == id }), folder.collapsed, !folder.isLive else { return [] }
        return lookedFirst(pins.filter { $0.folder == id }.map { ($0.id, $0.looked) })
    }

    /// The ids with the one looked at last first. One with no look to go by
    /// comes after every one that has, in the order given, as do ties.
    static func lookedFirst(_ items: [(id: UUID, looked: Date?)]) -> [UUID] {
        items.enumerated().sorted { a, b in
            switch (a.element.looked, b.element.looked) {
            case let (x?, y?) where x != y: return x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.offset < b.offset
            }
        }.map(\.element.id)
    }

    // MARK: - a pin let go among the rows

    /// Where a pinned row carried among the folders goes: into `folder`
    /// (nil: the top), beside `anchor` — before it, or after it — or, with
    /// no anchor, at the end of that folder's pins. `before`: right above
    /// that folder, in the one it is in (#2911).
    struct Place: Equatable {
        var folder: UUID?
        var anchor: UUID? = nil
        var after = false
        var before: UUID? = nil
    }

    /// The place for a pin let go at `y`, given each line drawn and where
    /// (in the same space), and the folder each pin is in. Over a folder's
    /// heading: above it in the heading's upper third, as a folder carried
    /// there goes, into it below. Over another pin: beside it, in its folder, before
    /// it in its upper half, after it in its lower. Over a live folder or
    /// one of its posts, between lines, or where the carried pin stood: nil,
    /// nothing moves. Above every line: first at the top; below them all:
    /// last at the top. The line under the hand is never the carried pin's
    /// own: drawn where the hand takes it, it is always there, and found
    /// first it hid the line it was over from every pin carried down (#1406).
    static func place(y: CGFloat, lines: [(line: Line, frame: CGRect)], folders pinFolder: [UUID: UUID?],
                      carrying: UUID) -> Place? {
        guard let first = lines.first, let last = lines.last else { return nil }
        if y < first.frame.minY {
            for line in lines {
                switch line.line {
                case .folder(let folder, 0): return Place(folder: nil, before: folder.id)
                case .pin(let id, 0) where id != carrying: return Place(folder: nil, anchor: id)
                default: continue
                }
            }
            return Place(folder: nil)
        }
        if y > last.frame.maxY { return Place(folder: nil) }
        guard let hit = lines.first(where: { line in
            if case .pin(carrying, _) = line.line { return false }
            return y >= line.frame.minY && y <= line.frame.maxY
        }) else { return nil }
        switch hit.line {
        case .folder(let folder, _):
            if y < hit.frame.minY + hit.frame.height / 3 { return Place(folder: folder.parent, before: folder.id) }
            return folder.isLive ? nil : Place(folder: folder.id)
        case .pin(let id, _):
            return Place(folder: pinFolder[id] ?? nil, anchor: id, after: y > hit.frame.midY)
        case .item:
            return nil
        }
    }

    // MARK: - a folder let go among the rows

    /// Before another folder, beside a pin, or at the end of the level.
    /// These anchors identify the visible rows while dragging.
    struct FolderPlace: Equatable {
        var parent: UUID?
        var before: UUID? = nil
        var pin: UUID? = nil
        var after = false
    }

    /// The place for the folder `carrying` let go at `y`, as `place` works
    /// one out for a pin. Over another folder's heading: before it in the
    /// heading's upper third, into it below (a live folder: before it
    /// only). Over a pin: before or after it, in its folder. Above
    /// every line: first at the top; below them all: last at the top. Over
    /// itself, anything inside it, between lines, or where it would go too
    /// deep (canMove): nil, nothing moves. The carried heading's own line
    /// is left out: it goes along under the hand, over the lines it passes.
    static func folderPlace(y: CGFloat, lines: [(line: Line, frame: CGRect)], folders: [PinFolder],
                            pinFolder: [UUID: UUID?], carrying: UUID) -> FolderPlace? {
        let folders = sanitized(folders)
        let lines = lines.filter { if case .folder(let folder, _) = $0.line { return folder.id != carrying }; return true }
        guard folders.contains(where: { $0.id == carrying }), let first = lines.first, let last = lines.last else { return nil }
        func inside(_ id: UUID?) -> Bool {
            guard let id else { return false }
            return id == carrying || ancestors(of: id, in: folders).contains(carrying)
        }
        func fits(_ place: FolderPlace) -> FolderPlace? {
            canMove(carrying, into: place.parent, in: folders) ? place : nil
        }
        if y < first.frame.minY {
            for line in lines {
                switch line.line {
                case .folder(let folder, 0): return fits(FolderPlace(parent: nil, before: folder.id))
                case .pin(let id, 0): return fits(FolderPlace(parent: nil, pin: id))
                default: continue
                }
            }
            return nil
        }
        if y > last.frame.maxY { return fits(FolderPlace(parent: nil)) }
        guard let hit = lines.first(where: { y >= $0.frame.minY && y <= $0.frame.maxY }) else { return nil }
        switch hit.line {
        case .folder(let folder, _):
            guard !inside(folder.id) else { return nil }
            if folder.isLive || y < hit.frame.minY + hit.frame.height / 3 {
                return fits(FolderPlace(parent: folder.parent, before: folder.id))
            }
            return fits(FolderPlace(parent: folder.id))
        case .pin(let id, _):
            let parent = pinFolder[id] ?? nil
            guard !inside(parent) else { return nil }
            return fits(FolderPlace(parent: parent, pin: id, after: y > hit.frame.midY))
        case .item:
            return nil
        }
    }

    /// The folders once `pin` stands right above `target`: the ones of its
    /// gap (after `key`, or before every pin) from it on follow the pin,
    /// those over it stay. `siblings`: the level's pins.
    static func putting(_ pin: UUID, above target: UUID, after key: UUID?, siblings: Set<UUID>,
                        in folders: [PinFolder]) -> [PinFolder] {
        guard let at = folders.firstIndex(where: { $0.id == target }) else { return folders }
        let parent = folders[at].parent
        var folders = folders
        for i in folders.indices where folders[i].parent == parent {
            let anchor = folders[i].afterPin.flatMap { siblings.contains($0) || $0 == pin ? $0 : nil }
            guard anchor == key || anchor == pin else { continue }
            folders[i].afterPin = i < at ? key : pin
        }
        return folders
    }

    /// Folders sharing a gap keep file order. Dropping immediately after
    /// a pin puts the folder ahead of any already following that pin.
    static func moving(_ id: UUID, to place: FolderPlace, in folders: [PinFolder],
                       afterPin: UUID? = nil) -> [PinFolder] {
        var folders = folders
        guard let index = folders.firstIndex(where: { $0.id == id }), place.before != id,
              canMove(id, into: place.parent, in: folders) else { return folders }
        if let before = place.before, !folders.contains(where: { $0.id == before && $0.parent == place.parent }) {
            return folders
        }
        var folder = folders.remove(at: index)
        folder.parent = place.parent
        if let before = place.before, let at = folders.firstIndex(where: { $0.id == before }) {
            folder.afterPin = folders[at].afterPin
            folders.insert(folder, at: at)
        } else {
            folder.afterPin = afterPin
            let first = place.after ? folders.firstIndex { $0.parent == place.parent && $0.afterPin == afterPin } : nil
            let end = folders.lastIndex { $0.parent == place.parent }.map { $0 + 1 } ?? folders.count
            folders.insert(folder, at: first ?? end)
        }
        return folders
    }

    /// If a pin leaves its gap, folders there stay behind with the nearest
    /// preceding sibling. Handles a block of picked pins in one pass.
    static func leaving(_ ids: Set<UUID>, in pins: [PinDef], folders: [PinFolder]) -> [PinFolder] {
        guard folders.contains(where: { $0.afterPin.map(ids.contains) == true }) else { return folders }
        // A disappearing pin joins two gaps. Append its folders to the
        // earlier gap in display order, even if the file order differs.
        var kept: [PinFolder] = []
        var following: [UUID: [PinFolder]] = [:]
        let leaving = Set(pins.lazy.filter { $0.listed == true && ids.contains($0.id) }.map(\.id))
        for folder in folders {
            if let key = folder.afterPin, leaving.contains(key) {
                following[key, default: []].append(folder)
            } else { kept.append(folder) }
        }
        var previous: [UUID?: UUID] = [:]
        for pin in pins where pin.listed == true {
            if !leaving.contains(pin.id) { previous[pin.folder] = pin.id; continue }
            for var folder in following.removeValue(forKey: pin.id) ?? [] {
                folder.afterPin = previous[folder.parent]
                kept.append(folder)
            }
        }
        return kept
    }

    /// The folders less any not in `keeping` that hold no pin, directly or
    /// in a folder inside: an import that found every page of a folder
    /// already pinned makes no empty folder for it.
    static func withoutEmpty(_ folders: [PinFolder], keeping: Set<UUID>, pins: [PinDef]) -> [PinFolder] {
        let holding = Set(pins.compactMap(\.folder))
        var full = Set<UUID>()
        for id in holding where folders.contains(where: { $0.id == id }) {
            full.insert(id)
            full.formUnion(ancestors(of: id, in: folders))
        }
        return folders.filter { keeping.contains($0.id) || full.contains($0.id) || $0.isLive }
    }

    // MARK: - Arc's pinned list

    /// Arc's pinned list as pinned rows in folders: each of its folders a
    /// folder here, made inside `parent` unless one of the same name is
    /// already there, which is filled instead; deeper than maxDepth, a
    /// folder's pages go into the deepest one that may hold them. Returns
    /// the folders as they now are and each page with the folder it goes in.
    static func fromArc(_ nodes: [ArcSidebar.Node], into folders: [PinFolder], parent: UUID? = nil)
        -> (folders: [PinFolder], pages: [(item: ArcSidebar.Item, folder: UUID?)]) {
        var folders = folders
        var pages: [(item: ArcSidebar.Item, folder: UUID?)] = []
        func take(_ nodes: [ArcSidebar.Node], parent: UUID?, depth: Int) {
            for node in nodes {
                switch node {
                case .item(let item):
                    pages.append((item, parent))
                case .folder(let inner):
                    guard depth < maxDepth else {
                        take(inner.items, parent: parent, depth: depth)
                        continue
                    }
                    let id: UUID
                    if let same = folders.first(where: { $0.parent == parent && !$0.isLive && $0.name.localizedCaseInsensitiveCompare(inner.title) == .orderedSame }) {
                        id = same.id
                    } else {
                        id = UUID()
                        folders.append(PinFolder(id: id, name: inner.title, parent: parent, color: inner.color))
                    }
                    take(inner.items, parent: id, depth: depth + 1)
                }
            }
        }
        take(nodes, parent: parent, depth: parent.map { depth(of: $0, in: folders) } ?? 0)
        return (folders, pages)
    }
}

/// pin-folders.json: each space's folders, shared by every window as the
/// pins are (see Pins.swift), and passed on with Pins.changed.
@MainActor
enum PinFolders {
    private(set) static var bySpace: [UUID: [PinFolder]] = [:]
    private static var loaded = false

    private static var file: URL { Store.file("pin-folders.json") }

    static func folders(_ space: UUID) -> [PinFolder] {
        load()
        return bySpace[space] ?? []
    }

    static func load() {
        guard !loaded else { return }
        loaded = true
        bySpace = read(file)
    }

    /// The folders a file holds, by space. One that isn't even an object at
    /// the top (idea 1458), or one gone while copies of it are kept (idea
    /// 1608, as pins.json does), is set aside and the newest copy that
    /// reads brought back: never every folder taken for none, the pins left
    /// flat, and an empty list written over it at the next change. A file
    /// that never was has no copy, and is no folders.
    static func read(_ file: URL) -> [UUID: [PinFolder]] {
        let object = { (data: Data) in (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) != nil }
        guard let data = try? Data(contentsOf: file) else {
            guard !Backups.copies(of: file.lastPathComponent).isEmpty else { return [:] }
            return Store.recover(file, reads: object).map(decode) ?? [:]
        }
        if !object(data) { return Store.recover(file, reads: object).map(decode) ?? [:] }
        return decode(data)
    }

    /// A space's folders as they now are, kept and passed to the other
    /// windows when they changed. `always`: passed on even unchanged, for
    /// a live folder whose fetch failed, to say so in its tooltip.
    static func set(_ space: UUID, _ folders: [PinFolder], from browser: Browser?, always: Bool = false) {
        load()
        let folders = PinTree.sanitized(folders)
        if (bySpace[space] ?? []) != folders {
            bySpace[space] = folders.isEmpty ? nil : folders
            save()
        } else if !always {
            return
        }
        NotificationCenter.default.post(name: Pins.changed, object: browser, userInfo: ["space": space])
    }

    /// The folders the file itself says a space has.
    static func onDisk(_ space: UUID) -> [UUID] {
        ((try? Data(contentsOf: file)).map(decode)?[space] ?? []).map(\.id)
    }

    /// A space deleted: its folders go with it.
    static func forget(_ space: UUID) {
        load()
        guard bySpace.removeValue(forKey: space) != nil else { return }
        save()
    }

    private static func save() {
        let all = bySpace
        Disk.write(file) { encode(all) }
    }

    /// Leniently: a space whose list won't read is a space with no folders,
    /// never a file that loses every other space's.
    nonisolated static func decode(_ data: Data) -> [UUID: [PinFolder]] {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [UUID: [PinFolder]] = [:]
        for (key, value) in top {
            guard let space = UUID(uuidString: key),
                  let raw = try? JSONSerialization.data(withJSONObject: value),
                  let folders = try? JSONDecoder().decode([PinFolder].self, from: raw), !folders.isEmpty
            else { continue }
            out[space] = folders
        }
        return out
    }

    nonisolated static func encode(_ bySpace: [UUID: [PinFolder]]) -> Data? {
        var out: [String: [PinFolder]] = [:]
        for (space, folders) in bySpace where !folders.isEmpty { out[space.uuidString] = folders }
        return try? JSONEncoder().encode(out)
    }
}
