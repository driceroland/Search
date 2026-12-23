import Foundation

/// Local state only. The normal record cache can already contain our next
/// upload. Only fetched data and acknowledged saves belong in this copy.
struct BookmarkSync: Codable, Equatable {
    var agreed: [String: Data]
    var waiting: [String: Change] = [:]

    // The same implementation in Search and Search-iOS. See SYNC.md.
    #if os(iOS)
    private typealias Codec = Sync
    #else
    private typealias Codec = ICloudMerge
    #endif

    @MainActor static func parts(_ values: [String: Data]) -> [String: Data] {
        values.filter { Codec.bookmarksPart($0.key) != nil }
    }

    enum Failure: Error { case incomplete, duplicate, backup }

    @MainActor static func read(_ values: [String: Data]) throws -> [Bookmark] {
        let parts = Codec.bookmarksParts(in: values)
        if parts.isEmpty { return [] }
        guard parts.enumerated().allSatisfy({ Codec.bookmarksPart($0.element.key) == $0.offset + 1 }),
              let data = Codec.joinBookmarks(parts.map(\.data)) else { throw Failure.incomplete }
        let roots = try JSONDecoder().decode([Bookmark].self, from: data)
        var seen = Set<UUID>()
        func check(_ list: [Bookmark]) throws {
            for node in list {
                guard seen.insert(node.id).inserted else { throw Failure.duplicate }
                if let children = node.children { try check(children) }
            }
        }
        try check(roots)
        return roots
    }

    struct Change: Codable, Equatable {
        let key: String
        let data: Data?
        let at: Date
    }

    /// One fetched batch is one tree, including any removed trailing parts.
    /// Keep the previous agreement until the caller has safely applied it.
    @MainActor mutating func receive(_ changes: [Change], local: [Bookmark], localDate: Date) throws -> [Bookmark] {
        let base = try Self.read(agreed)
        var incoming = agreed
        for change in changes { incoming[change.key] = change.data }
        let remote = try Self.read(incoming)
        let newest = changes.map(\.at).max() ?? .distantPast
        let result = Self.merge(base: base, local: local, remote: remote, preferLocal: localDate > newest)
        agreed = incoming
        return result
    }

    private struct Entry: Equatable {
        var node: Bookmark
        var parent: UUID?
    }

    /// Keep a folder's placement separate from edits to its contents.
    private struct Tree {
        var entries: [UUID: Entry] = [:]
        var children: [UUID?: [UUID]] = [:]
        var order: [UUID] = []

        init(_ roots: [Bookmark]) { visit(roots, in: nil) }

        private mutating func visit(_ nodes: [Bookmark], in parent: UUID?) {
            for var node in nodes where entries[node.id] == nil {
                let kids = node.children
                node.children = nil
                entries[node.id] = Entry(node: node, parent: parent)
                children[parent, default: []].append(node.id)
                order.append(node.id)
                if let kids { visit(kids, in: node.id) }
            }
        }
    }

    /// First contact and recovery have no evidence of deletions. Match
    /// imported sites by address on first contact only.
    static func join(_ cloud: [Bookmark], _ mine: [Bookmark], importing: Bool = false) -> [Bookmark] {
        let known = Tree(cloud)
        let urls = Set(known.entries.values.compactMap { $0.node.url })
        func filter(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.compactMap { node in
                if let url = node.url {
                    return known.entries[node.id] == nil && urls.contains(url) ? nil : node
                }
                var folder = node
                let children = filter(node.children ?? [])
                if children.isEmpty, node.children?.isEmpty == false, known.entries[node.id] == nil { return nil }
                folder.children = children
                return folder
            }
        }
        return merge(base: [], local: importing ? filter(mine) : mine, remote: cloud, preferLocal: false)
    }

    static func merge(base: [Bookmark], local: [Bookmark], remote: [Bookmark], preferLocal: Bool) -> [Bookmark] {
        if local == remote { return local }
        let before = Tree(base), here = Tree(local), there = Tree(remote)
        // Older phones can send a new site as the entire tree. Do not
        // interpret an unrelated replacement as a series of removals.
        let missing = before.order.filter { id in
            guard there.entries[id] == nil else { return false }
            // Removing a folder is one action, however many sites it held.
            if let parent = before.entries[id]?.parent { return there.entries[parent] != nil }
            return true
        }
        let unrelated = !before.entries.isEmpty && there.order.allSatisfy { before.entries[$0] == nil }
        let suspicious = unrelated || (missing.count > 1 && there.order.contains { before.entries[$0] == nil })
        let (first, second) = preferLocal ? (here, there) : (there, here)
        var chosen: [UUID: Entry] = [:]
        for id in first.order + second.order where chosen[id] == nil {
            let old = before.entries[id]
            switch (first.entries[id], second.entries[id]) {
            case (var a?, let b?):
                if let old {
                    if a.parent == old.parent { a.parent = b.parent }
                    if a.node.title == old.node.title { a.node.title = b.node.title }
                    if a.node.url == old.node.url { a.node.url = b.node.url }
                }
                chosen[id] = a
            case (let one?, nil), (nil, let one?):
                // An unchanged agreed item missing on one side was deleted.
                // Keep additions, edits and moves concurrent with a deletion.
                if old != one || (suspicious && there.entries[id] == nil) { chosen[id] = one }
            default: break
            }
        }

        var placed = Set<UUID>()
        func build(_ id: UUID) -> Bookmark? {
            guard var node = chosen[id]?.node, placed.insert(id).inserted else { return nil }
            if node.url == nil { node.children = children(id) }
            return node
        }
        func children(_ parent: UUID?) -> [Bookmark] {
            let a = first.children[parent] ?? [], b = second.children[parent] ?? []
            let order = a == (before.children[parent] ?? []) ? b + a : a + b
            return order.compactMap { id in
                guard chosen[id]?.parent == parent else { return nil }
                return build(id)
            }
        }
        var roots = children(nil)
        // A newly added child of a deleted folder, or conflicting moves
        // that form a cycle, must still be reachable.
        for id in first.order + second.order where !placed.contains(id) {
            if let node = build(id) { roots.append(node) }
        }
        return roots
    }

    static func losesItems(_ current: [Bookmark], _ next: [Bookmark]) -> Bool {
        let kept = Tree(next).entries
        return Tree(current).entries.contains { id, entry in
            guard let fresh = kept[id] else { return true }
            return entry.node != fresh.node || entry.parent != fresh.parent
        }
    }
}
