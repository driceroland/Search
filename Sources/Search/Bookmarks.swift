import AppKit
import Combine
import SwiftUI

// Bookmarks: folders and sites, kept in a small file.
//
// Shown as the app's own kind of list rather than a system menu, on purpose:
// a menu can't be dragged into, and can't be asked a second thing by
// right-clicking it. A folder you actually keep things in wants both.

struct Bookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    /// Nil for a folder.
    var url: String?
    var children: [Bookmark]?

    var isFolder: Bool {
        url == nil
    }

    /// A bookmark whose name was emptied, as in Chrome and Safari: on the
    /// bar it is its icon alone. There is no setting; emptying it is the
    /// choice. A folder always has a name.
    var unnamed: Bool {
        !isFolder && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What a list reads it as: its name, or for one without, its address
    /// as the address field shows it, so the list is still readable.
    var label: String {
        guard unnamed else {
            return title
        }
        return url.flatMap { URL(string: $0) }.map(Address.pretty) ?? url ?? ""
    }

    var host: String? {
        url.flatMap { URL(string: $0)?.host()?.lowercased() }
    }

    var address: URL? {
        url.flatMap { URL(string: $0) }
    }

    static func site(_ title: String, _ url: URL) -> Bookmark {
        Bookmark(title: title.isEmpty ? Address.pretty(url) : title, url: url.absoluteString, children: nil)
    }

    static func folder(_ title: String, _ children: [Bookmark]) -> Bookmark {
        Bookmark(title: title, url: nil, children: children)
    }
}

/// Observable: only what reads the list hears it change, the Bookmarks
/// menu's first item included (Tests/bookmark_menu_title.py), not every row.
@MainActor @Observable
final class Bookmarks {
    private(set) var roots: [Bookmark] = [] {
        didSet {
            revision &+= 1
            kept = preparedKept ?? Set(Bookmarks.urls(roots).map(\.absoluteString))
            preparedKept = nil
            sites = nil
        }
    }
    // Kept for the list's own work, read by no view.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var preparedKept: Set<String>?

    /// Every address kept, for `contains` — asked on every redraw of the
    /// button, which fills in on a page that is kept.
    private var kept: Set<String> = []

    /// Its file: bookmarks.json for Personal, one of its own for each other
    /// profile (see Profiles.swift).
    private let fileName: String
    /// Its profile deleted: nothing more is written.
    private var retired = false

    /// The folders open in the column's bookmarks (Show the bookmarks bar
    /// in the sidebar), kept between launches, each profile its own.
    private(set) var sideOpen: Set<Bookmark.ID> = []
    private var sideOpenKey: String {
        "bookmarks.sideOpen." + fileName
    }

    init(file: String = "bookmarks.json") {
        fileName = file
        load()
        sideOpen = Set((Store.settings.stringArray(forKey: sideOpenKey) ?? []).compactMap(UUID.init(uuidString:)))
    }

    /// A folder in the column folded open, or folded away again.
    func toggleSideOpen(_ id: Bookmark.ID) {
        if sideOpen.contains(id) {
            sideOpen.remove(id)
        } else {
            sideOpen.insert(id)
        }
        Store.settings.set(sideOpen.map(\.uuidString).sorted(), forKey: sideOpenKey)
    }

    /// Its profile deleted: its file removed, and nothing written again.
    func retire() {
        retired = true
        Disk.remove(file)
        Backups.forgetBookmarks(of: fileName)
        Store.settings.removeObject(forKey: sideOpenKey)
    }

    var isEmpty: Bool {
        roots.isEmpty
    }

    /// How many sites, folders included.
    var count: Int {
        Bookmarks.count(roots)
    }

    nonisolated static func count(_ nodes: [Bookmark]) -> Int {
        nodes.reduce(0) { $0 + ($1.isFolder ? count($1.children ?? []) : 1) }
    }

    /// Every site in the list, in order, folders opened.
    nonisolated static func urls(_ nodes: [Bookmark]) -> [URL] {
        nodes.flatMap { node -> [URL] in
            if node.isFolder {
                return urls(node.children ?? [])
            }
            return node.url.flatMap(URL.init(string:)).map { [$0] } ?? []
        }
    }

    /// Every folder in the tree, each with how deep it sits — for "move to
    /// folder" lists, where a folder three deep should look like it.
    static func folders(_ nodes: [Bookmark], depth: Int = 0) -> [(node: Bookmark, depth: Int)] {
        nodes.flatMap { node -> [(Bookmark, Int)] in
            guard node.isFolder else {
                return []
            }
            return [(node, depth)] + folders(node.children ?? [], depth: depth + 1)
        }
    }

    /// Every site and folder whose title or address holds all the words,
    /// with the folders it sits in — the same rule chrome.bookmarks.search
    /// keeps (see ExtensionShims.swift).
    func matches(_ text: String) -> [(node: Bookmark, path: [String])] {
        let words = text.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else {
            return []
        }
        func walk(_ nodes: [Bookmark], _ path: [String]) -> [(node: Bookmark, path: [String])] {
            nodes.flatMap { node -> [(node: Bookmark, path: [String])] in
                let hay = (node.title + " " + (node.url ?? "")).lowercased()
                let hit = words.allSatisfy { hay.contains($0) } ? [(node: node, path: path)] : []
                return hit + walk(node.children ?? [], path + [node.title])
            }
        }
        return walk(roots, [])
    }

    // MARK: - in the address field

    /// A site as the address field looks for it: its name and its address,
    /// lowercased once, the address without its scheme or www, as the field
    /// matches history (History.stripped).
    private struct Site {
        /// As it reads in the list.
        let name: String
        let title: String
        let address: String
        let url: URL
        /// Name and address together, to search both at once.
        let findable: String
    }

    /// Every site, folders opened, made once after each change of the list
    /// and kept: the field asks on every key, and walking a tree of a few
    /// thousand imported bookmarks to lowercase each again was work thrown
    /// away each time.
    @ObservationIgnored private var sites: [Site]?

    /// The sites for what is typed in the address field, the best `limit`
    /// first: every word, in any order, in the name or the address, allowing
    /// a typo. Kept to
    /// two letters and more: one letter is in nearly every name, and the
    /// field finishes a single letter only towards a site you have been to.
    /// Those found only through a typo come apart, in `slips`.
    func places(for typed: String, limit: Int) -> (found: [Suggestion], slips: [Suggestion]) {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        let words = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        guard needle.count >= 2, let first = words.first else {
            return ([], [])
        }
        let bare = History.stripped(needle)
        if sites == nil {
            sites = Bookmarks.sites(roots)
        }
        // The address starting with what was typed first, then the name,
        // then a word anywhere, then a typo; among equals, the shorter
        // address.
        let typed = words.map { Fuzzy.Word(Array($0.utf8)) }
        var best: [(site: Site, score: Int)] = []
        for site in sites ?? [] {
            guard let found = Fuzzy.match(typed, in: site.findable) else {
                continue
            }
            let score = found == 0 ? 0
                : site.address.hasPrefix(bare) ? 3
                : site.title.hasPrefix(needle) || site.title.split(separator: " ")
                .contains(where: { $0.hasPrefix(first) }) ? 2
                : 1
            let at = best.firstIndex {
                score > $0.score || (score == $0.score && site.address.count < $0.site.address.count)
            } ?? best.endIndex
            guard at < limit else {
                continue
            }
            best.insert((site, score), at: at)
            if best.count > limit {
                best.removeLast()
            }
        }
        func suggestion(_ found: (site: Site, score: Int)) -> Suggestion {
            Suggestion(
                key: Address.editable(found.site.url),
                title: found.site.name,
                url: found.site.url,
                kind: .bookmark
            )
        }
        return (best.filter { $0.score > 0 }.map(suggestion), best.filter { $0.score == 0 }.map(suggestion))
    }

    private static func sites(_ nodes: [Bookmark]) -> [Site] {
        nodes.flatMap { node -> [Site] in
            if node.isFolder {
                return sites(node.children ?? [])
            }
            // Only places to go: a bookmarklet's javascript: is no address.
            guard let url = node.address,
                  ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else {
                return []
            }
            let title = node.unnamed ? "" : node.title
            let lowered = title.lowercased(), address = History.stripped(url.absoluteString)
            return [Site(name: title, title: lowered, address: address, url: url, findable: lowered + " " + address)]
        }
    }

    /// The folders `id` sits in, outermost first; empty at the top level,
    /// nil when it isn't here at all.
    func path(to id: Bookmark.ID) -> [Bookmark]? {
        func walk(_ nodes: [Bookmark], _ above: [Bookmark]) -> [Bookmark]? {
            for node in nodes {
                if node.id == id {
                    return above
                }
                if let kids = node.children, let found = walk(kids, above + [node]) {
                    return found
                }
            }
            return nil
        }
        return walk(roots, [])
    }

    /// The folder `id` sits in, nil at the top level.
    func parent(of id: Bookmark.ID) -> Bookmark.ID? {
        path(to: id)?.last?.id
    }

    /// The one kept for this address, wherever it is filed.
    func bookmark(for url: URL) -> Bookmark? {
        first { $0.url == url.absoluteString }
    }

    func bookmark(_ id: Bookmark.ID) -> Bookmark? {
        first { $0.id == id }
    }

    /// The sites of the top-level folder called Home, for a blank tab's grid
    /// (HomeGrid.swift): sixteen at most, four to a row.
    var homeSites: [Bookmark] {
        homeSites(limit: 16) { _ in true }
    }

    /// Stop as soon as the visible places are filled. In a large Home
    /// folder even making a URL for every remaining bookmark adds up.
    func homeSites(limit: Int, accepting accepts: (URL) -> Bool) -> [Bookmark] {
        guard limit > 0, let children = homeFolder?.children else {
            return []
        }
        var sites: [Bookmark] = []
        for child in children {
            guard let address = child.address, accepts(address) else {
                continue
            }
            sites.append(child)
            if sites.count == limit {
                break
            }
        }
        return sites
    }

    private func first(where test: (Bookmark) -> Bool) -> Bookmark? {
        func walk(_ nodes: [Bookmark]) -> Bookmark? {
            for node in nodes {
                if test(node) {
                    return node
                }
                if let found = walk(node.children ?? []) {
                    return found
                }
            }
            return nil
        }
        return walk(roots)
    }

    /// The folder last picked on a bookmark's card (BookmarkCard): the
    /// next page bookmarked goes there too, as in Safari and Chrome. One
    /// for each profile, as its bookmarks are. Nil for the top level, and
    /// once that folder is gone.
    var lastFolder: Bookmark.ID? {
        get {
            Store.settings.string(forKey: lastFolderKey).flatMap(UUID.init)
                .flatMap { id in bookmark(id)?.isFolder == true ? id : nil }
        }
        set {
            if let newValue {
                Store.settings.set(newValue.uuidString, forKey: lastFolderKey)
            } else {
                Store.settings.removeObject(forKey: lastFolderKey)
            }
        }
    }

    /// Named after its file, which is the profile's.
    private var lastFolderKey: String {
        "bookmarks.lastFolder." + fileName
    }

    /// Filed in `folder` (the top level for nil) from its card, and the
    /// next page bookmarked goes there too.
    func file(_ id: Bookmark.ID, into folder: Bookmark.ID?) {
        move(id, into: folder)
        lastFolder = folder
    }

    // MARK: - changing

    /// The page, at the end of the list. Nothing is asked first: the title
    /// is the page's, and the card that opens after (see BookmarkCard) is
    /// where it gets another name or a folder.
    @discardableResult
    func add(_ url: URL, title: String) -> Bookmark? {
        guard !contains(url) else {
            return nil
        }
        let made = Bookmark.site(title, url)
        roots.append(made)
        save()
        return made
    }

    /// The address given in the manager can be kept before visiting its
    /// page. If it was kept already, the manager goes to that bookmark.
    func add(address: String, title: String) -> Bookmark? {
        guard let url = Address.url(from: address) else {
            return nil
        }
        if ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host()?.isEmpty != false {
            return nil
        }
        return bookmark(for: url) ?? add(url, title: title.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func contains(_ url: URL) -> Bool {
        kept.contains(url.absoluteString)
    }

    func remove(_ id: Bookmark.ID) {
        roots = Bookmarks.prune(id, from: roots)
        save()
    }

    private static func prune(_ id: Bookmark.ID, from nodes: [Bookmark]) -> [Bookmark] {
        nodes.compactMap { node in
            if node.id == id {
                return nil
            }
            var copy = node
            if let kids = node.children {
                copy.children = prune(id, from: kids)
            }
            return copy
        }
    }

    /// Takes a bookmark or a whole folder out of wherever it currently sits
    /// and puts it in another folder — or at the top level when `folderID`
    /// is nil — at `index` among what is there, or at the end. The index is
    /// counted as the list reads before the move, so dropping a row just
    /// below itself leaves it where it was. Moving a folder into its own
    /// children is refused rather than allowed to erase it by looping it
    /// inside itself; moving it onto itself is simply nothing to do.
    func move(_ id: Bookmark.ID, into folderID: Bookmark.ID?, at index: Int? = nil) {
        guard id != folderID else {
            return
        }
        var index = index
        if let at = index, let from = siblings(of: folderID).firstIndex(where: { $0.id == id }), from < at {
            // It leaves a gap above the place it goes to.
            index = at - 1
        }
        var working = roots
        guard let node = Bookmarks.detach(id, from: &working) else {
            return
        }
        if let folderID, Bookmarks.holds(folderID, node) {
            return
        }
        guard Bookmarks.place(node, in: folderID, at: index, nodes: &working) else {
            return
        }
        roots = working
        save()
    }

    /// What a folder holds, or the top level for nil.
    private func siblings(of folderID: Bookmark.ID?) -> [Bookmark] {
        guard let folderID else {
            return roots
        }
        func walk(_ nodes: [Bookmark]) -> [Bookmark]? {
            for node in nodes {
                if node.id == folderID {
                    return node.children ?? []
                }
                if let found = walk(node.children ?? []) {
                    return found
                }
            }
            return nil
        }
        return walk(roots) ?? []
    }

    private static func detach(_ id: Bookmark.ID, from nodes: inout [Bookmark]) -> Bookmark? {
        for i in nodes.indices {
            if nodes[i].id == id {
                return nodes.remove(at: i)
            }
            guard nodes[i].children != nil else {
                continue
            }
            var kids = nodes[i].children!
            if let found = detach(id, from: &kids) {
                nodes[i].children = kids
                return found
            }
        }
        return nil
    }

    /// `node` into the folder `id` (the top level for nil) at `index`,
    /// clamped to what is there, or at the end. False when there is no such
    /// folder.
    @discardableResult
    private static func place(_ node: Bookmark, in id: Bookmark.ID?, at index: Int?, nodes: inout [Bookmark]) -> Bool {
        guard let id else {
            nodes.insert(node, at: min(max(index ?? nodes.count, 0), nodes.count))
            return true
        }
        for i in nodes.indices {
            if nodes[i].id == id, nodes[i].isFolder {
                var kids = nodes[i].children ?? []
                kids.insert(node, at: min(max(index ?? kids.count, 0), kids.count))
                nodes[i].children = kids
                return true
            }
            guard var kids = nodes[i].children else {
                continue
            }
            if place(node, in: id, at: index, nodes: &kids) {
                nodes[i].children = kids
                return true
            }
        }
        return false
    }

    /// `id` is `node` itself, or somewhere inside it — also used by the
    /// outline to keep a folder out of its own "move to" list.
    static func holds(_ id: Bookmark.ID, _ node: Bookmark) -> Bool {
        node.id == id || (node.children ?? []).contains { holds(id, $0) }
    }

    /// Another browser's, kept apart in a folder of that browser's name
    /// unless there was nothing here yet. Bringing them in again adds only
    /// what is new — a page already in the same place is left as it is, a
    /// folder of the same name is gone into — and never takes away what
    /// you have added or moved since. Returns how many pages came in, and
    /// how many were already here.
    @discardableResult
    func take(_ nodes: [Bookmark], from name: String) -> (added: Int, already: Int) {
        let taken = takeNoting(nodes, from: name)
        return (taken.added, taken.already)
    }

    /// The same, and which bookmarks and folders it added — every one, so
    /// they can be taken back out exactly (see ImportRecord).
    func takeNoting(_ nodes: [Bookmark], from name: String) -> (added: Int, already: Int, ids: [Bookmark.ID]) {
        guard !nodes.isEmpty else {
            return (0, 0, [])
        }
        var added = 0, already = 0
        var ids: [Bookmark.ID] = []
        if roots.isEmpty {
            roots = nodes
            added = Bookmarks.count(nodes)
            ids = Bookmarks.ids(nodes)
            Store.settings.set(name, forKey: Bookmarks.topKey)
        } else if intoTop(nodes, from: name) {
            Bookmarks.merge(nodes, into: &roots, added: &added, already: &already, ids: &ids)
        } else {
            var kids = roots.first { $0.isFolder && $0.title == name }?.children ?? []
            Bookmarks.merge(nodes, into: &kids, added: &added, already: &already, ids: &ids)
            if let at = roots.firstIndex(where: { $0.isFolder && $0.title == name }) {
                roots[at].children = kids
            } else {
                let folder = Bookmark.folder(name, kids)
                ids.append(folder.id)
                roots.append(folder)
            }
        }
        save()
        return (added, already, ids)
    }

    /// Prepare a potentially large file merge away from the UI thread. A live
    /// edit wins: if bookmarks changed while preparing, merge a fresh snapshot.
    func takeFile(
        _ incoming: [Bookmark],
        from name: String,
        control: ImportFile.Control
    ) async throws -> (added: Int, already: Int) {
        guard !incoming.isEmpty else {
            return (0, 0)
        }
        while true {
            try control.checkCancellation()
            let snapshot = roots
            let version = revision
            let top = Store.settings.string(forKey: Bookmarks.topKey)
            let prepared: (
                roots: [Bookmark],
                kept: Set<String>,
                added: Int,
                already: Int,
                top: Bool
            ) = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try control.checkCancellation()
                        var output = snapshot
                        var added = 0, already = 0
                        var setTop = false
                        if snapshot.isEmpty {
                            output = incoming
                            added = try Bookmarks.fileCount(incoming, control: control)
                            setTop = true
                        } else {
                            let intoTop: Bool
                            if let top {
                                intoTop = top == name
                            } else {
                                let theirs = try Bookmarks.fileURLs(incoming, control: control)
                                let ours = Set(try Bookmarks.fileURLs(snapshot, control: control))
                                intoTop = !theirs.isEmpty && theirs.filter { ours.contains($0) }.count * 2 >= theirs
                                    .count
                                setTop = intoTop
                            }
                            if intoTop {
                                try Bookmarks.mergeFile(
                                    incoming,
                                    into: &output,
                                    added: &added,
                                    already: &already,
                                    control: control
                                )
                            } else {
                                var kids = output.first { $0.isFolder && $0.title == name }?.children ?? []
                                try Bookmarks.mergeFile(
                                    incoming,
                                    into: &kids,
                                    added: &added,
                                    already: &already,
                                    control: control
                                )
                                if let at = output.firstIndex(where: { $0.isFolder && $0.title == name }) {
                                    output[at].children = kids
                                } else {
                                    output.append(.folder(name, kids))
                                }
                            }
                        }
                        try control.checkCancellation()
                        continuation.resume(returning: (
                            output,
                            Set(try Bookmarks.fileURLs(output, control: control)),
                            added,
                            already,
                            setTop
                        ))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            try control.checkCancellation()
            guard revision == version, Store.settings.string(forKey: Bookmarks.topKey) == top else {
                continue
            }
            preparedKept = prepared.kept
            roots = prepared.roots
            if prepared.top {
                Store.settings.set(name, forKey: Bookmarks.topKey)
            }
            save()
            return (prepared.added, prepared.already)
        }
    }

    /// A file's bookmarks in place of every one here: Replace Bookmarks…
    /// in Bring Things Over, the way back of exporting them, tidying the
    /// file with some other tool and bringing it home. Nothing merges, so
    /// what the tidying took out stays out. Returns how many pages came in.
    @discardableResult
    func replace(with nodes: [Bookmark], from name: String) -> Int {
        // What goes, kept first in Backups (the last five), as it was.
        if !roots.isEmpty, let data = try? JSONEncoder().encode(roots) {
            Backups.keepBookmarks(data, list: fileName)
        }
        roots = nodes
        Store.settings.set(name, forKey: Bookmarks.topKey)
        save()
        return Bookmarks.count(nodes)
    }

    /// Takes back out what an import added: every bookmark among `ids`
    /// wherever it now sits, then every folder among them left empty. A
    /// folder of theirs that you have put something of your own in stays,
    /// with that in it. Returns how many bookmarks went.
    @discardableResult
    func withdraw(_ ids: [Bookmark.ID]) -> Int {
        let ours = Set(ids)
        var gone = 0
        func strip(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.compactMap { node in
                if !node.isFolder, ours.contains(node.id) {
                    gone += 1
                    return nil
                }
                guard let kids = node.children else {
                    return node
                }
                var copy = node
                copy.children = strip(kids)
                if ours.contains(node.id), copy.children?.isEmpty == true {
                    return nil
                }
                return copy
            }
        }
        roots = strip(roots)
        save()
        return gone
    }

    /// Every id in a tree, folders and all.
    private nonisolated static func ids(_ nodes: [Bookmark]) -> [Bookmark.ID] {
        nodes.flatMap { [$0.id] + ids($0.children ?? []) }
    }

    private nonisolated static func fileURLs(_ nodes: [Bookmark], control: ImportFile.Control) throws -> [String] {
        var urls: [String] = []
        var pending = nodes
        var scanned = 0
        while let node = pending.popLast() {
            scanned += 1
            if scanned % 256 == 0 {
                try control.checkCancellation()
            }
            if let url = node.url, let canonical = URL(string: url)?.absoluteString {
                urls.append(canonical)
            }
            if let children = node.children {
                pending.append(contentsOf: children)
            }
        }
        try control.checkCancellation()
        return urls
    }

    private nonisolated static func fileCount(_ nodes: [Bookmark], control: ImportFile.Control) throws -> Int {
        var count = 0
        var scanned = 0
        var pending = nodes
        while let node = pending.popLast() {
            scanned += 1
            if scanned % 256 == 0 {
                try control.checkCancellation()
            }
            if node.isFolder {
                pending.append(contentsOf: node.children ?? [])
            } else {
                count += 1
            }
        }
        try control.checkCancellation()
        return count
    }

    private nonisolated static func mergeFile(
        _ incoming: [Bookmark],
        into nodes: inout [Bookmark],
        added: inout Int,
        already: inout Int,
        control: ImportFile.Control
    ) throws {
        var folders: [String: Int] = [:]
        var pages = Set<String>()
        for (index, node) in nodes.enumerated() {
            if index % 256 == 0 {
                try control.checkCancellation()
            }
            if node.isFolder {
                if folders[node.title] == nil {
                    folders[node.title] = index
                }
            } else if let url = node.url {
                pages.insert(url)
            }
        }
        for (index, node) in incoming.enumerated() {
            if index % 256 == 0 {
                try control.checkCancellation()
            }
            if node.isFolder {
                if let at = folders[node.title] {
                    var kids = nodes[at].children ?? []
                    try mergeFile(node.children ?? [], into: &kids, added: &added, already: &already, control: control)
                    nodes[at].children = kids
                } else {
                    folders[node.title] = nodes.count
                    nodes.append(node)
                    added += try Bookmarks.fileCount([node], control: control)
                }
            } else if pages.contains(node.url ?? "") {
                already += 1
            } else {
                if let url = node.url {
                    pages.insert(url)
                }
                nodes.append(node)
                added += 1
            }
        }
    }

    /// Which browser filled the empty top level, the first time.
    private static let topKey = "bookmarks.top"

    /// Whether this browser's bookmarks belong at the top level: it filled
    /// it the first time — or, from before that was noted, most of its
    /// pages are already there.
    private func intoTop(_ nodes: [Bookmark], from name: String) -> Bool {
        if let top = Store.settings.string(forKey: Bookmarks.topKey) {
            return top == name
        }
        let theirs = Bookmarks.urls(nodes).map(\.absoluteString)
        guard !theirs.isEmpty else {
            return false
        }
        let ours = Set(Bookmarks.urls(roots).map(\.absoluteString))
        let shared = theirs.filter { ours.contains($0) }.count
        guard shared * 2 >= theirs.count else {
            return false
        }
        Store.settings.set(name, forKey: Bookmarks.topKey)
        return true
    }

    /// `incoming` into `nodes`, level by level: a folder into the folder of
    /// the same name, a page only if the same address isn't already at
    /// that level.
    private nonisolated static func merge(
        _ incoming: [Bookmark],
        into nodes: inout [Bookmark],
        added: inout Int,
        already: inout Int,
        ids: inout [Bookmark.ID]
    ) {
        var folders: [String: Int] = [:]
        for (index, node) in nodes.enumerated() where node.isFolder {
            if folders[node.title] == nil {
                folders[node.title] = index
            }
        }
        var pages = Set(nodes.compactMap { $0.isFolder ? nil : $0.url })
        for node in incoming {
            if node.isFolder {
                if let at = folders[node.title] {
                    var kids = nodes[at].children ?? []
                    merge(node.children ?? [], into: &kids, added: &added, already: &already, ids: &ids)
                    nodes[at].children = kids
                } else {
                    folders[node.title] = nodes.count
                    nodes.append(node)
                    added += count([node])
                    ids += Bookmarks.ids([node])
                }
            } else if pages.contains(node.url ?? "") {
                already += 1
            } else {
                if let url = node.url {
                    pages.insert(url)
                }
                nodes.append(node)
                added += 1
                ids.append(node.id)
            }
        }
    }

    // MARK: - the file

    private var file: URL {
        Store.file(fileName)
    }

    // MARK: - for extensions

    /// A page or a folder filed under `parent` at `index`, or at the top
    /// level for nil or a folder that isn't there. What
    /// chrome.bookmarks.create does.
    @discardableResult
    func insert(_ node: Bookmark, into parent: Bookmark.ID?, at index: Int? = nil) -> Bookmark {
        var nodes = roots
        if !Bookmarks.place(node, in: parent, at: index, nodes: &nodes) {
            Bookmarks.place(node, in: nil, at: index, nodes: &nodes)
        }
        roots = nodes
        save()
        return node
    }

    /// A folder of your own, its name asked for as a rename's is: inside
    /// `parent`, or at the top level for nil. An empty name makes none.
    func askNewFolder(in parent: Bookmark.ID?, made: @escaping (Bookmark.ID) -> Void = { _ in }) {
        Ask.name("New Folder", placeholder: "Folder name", confirm: "Make") { name in
            made(self.insert(.folder(name, []), into: parent).id)
        }
    }

    func askNewBookmark(
        title: String = "",
        address: String = "",
        invalid: Bool = false,
        made: @escaping (Bookmark) -> Void
    ) {
        Ask.newBookmark(title: title, address: address, invalid: invalid) { title, address in
            guard let node = self.add(address: address, title: title) else {
                DispatchQueue.main.async {
                    self.askNewBookmark(title: title, address: address, invalid: true, made: made)
                }
                return
            }
            made(node)
        }
    }

    /// A folder with bookmarks in it asks first: they all go with it, and
    /// there is no taking it back. Anything else goes at once.
    func askRemove(_ node: Bookmark) {
        guard node.isFolder, let kids = node.children, !kids.isEmpty else {
            return remove(node.id)
        }
        let count = Bookmarks.count(kids)
        let detail = switch count {
        case 0:
            "The empty folders in it go too."
        case 1:
            "The bookmark in it goes too."
        default:
            "The \(count) bookmarks in it go too."
        }
        Ask.sure("Remove \u{201C}\(node.title)\u{201D}?", detail: detail, confirm: "Remove") {
            self.remove(node.id)
        }
    }

    /// A name of your own for a bookmark or a folder, asked for the way a
    /// space's is: the page's title is what a bookmark starts with, and a
    /// folder brought in from another browser is called after it. The name
    /// it has arrives in the field. An empty one changes nothing for a
    /// folder; a bookmark left without one is its icon alone on the bar.
    func askRename(_ node: Bookmark) {
        if node.isFolder {
            Ask.name("Rename Folder", placeholder: node.title, initial: node.title, confirm: "Rename") {
                self.update(node.id, title: $0, url: nil)
            }
        } else {
            Ask.name(
                "Rename Bookmark",
                detail: "Without a name, the bookmarks bar shows its icon alone.",
                placeholder: node.label,
                initial: node.title,
                confirm: "Rename",
                empty: true
            ) {
                self.update(node.id, title: $0, url: nil)
            }
        }
    }

    /// A bookmark's address, changed by hand and read the way the address
    /// field reads what is typed. What that refuses, a bookmarklet or a
    /// word, isn't saved: the question comes back with it in the field and a
    /// line on why, and Cancel keeps the address the bookmark had.
    func askAddress(_ node: Bookmark, typed: String? = nil) {
        guard let current = node.url else {
            return
        }
        let detail = typed
            .map {
                "Search can\u{2019}t open \u{201C}\($0)\u{201D} as a page. Cancel keeps the address the bookmark has."
            }
        Ask.name(
            "Edit Address",
            detail: detail,
            placeholder: "https://example.com",
            initial: typed ?? current,
            confirm: "Save"
        ) { typed in
            guard let url = Address.url(from: typed) else {
                DispatchQueue.main.async { self.askAddress(node, typed: typed) }
                return
            }
            self.update(node.id, title: nil, url: url.absoluteString)
        }
    }

    /// A new title or address for one that is kept. chrome.bookmarks.update,
    /// and Rename… in the list's right-click menu.
    func update(_ id: Bookmark.ID, title: String?, url: String?) {
        func walk(_ nodes: inout [Bookmark]) -> Bool {
            for i in nodes.indices {
                if nodes[i].id == id {
                    if let title {
                        nodes[i].title = title
                    }
                    if let url, !nodes[i].isFolder {
                        nodes[i].url = url
                    }
                    return true
                }
                guard var kids = nodes[i].children else {
                    continue
                }
                if walk(&kids) {
                    nodes[i].children = kids
                    return true
                }
            }
            return false
        }
        var nodes = roots
        if walk(&nodes) {
            roots = nodes
            save()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: file) else {
            return
        }
        guard let list = try? JSONDecoder().decode([Bookmark].self, from: data) else {
            Store.quarantine(file)
            return
        }
        roots = list
    }

    private func save() {
        guard !retired else {
            return
        }
        let snapshot = roots
        // One after another, the newest last (see Disk).
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
        NotificationCenter.default.post(name: Bookmarks.saved, object: self)
    }

    /// The list was saved: Sync takes it to the other Macs.
    static let saved = Notification.Name("SearchBookmarksSaved")

    /// The list as another Mac left it (see Sync.swift).
    func adopt(_ nodes: [Bookmark]) {
        guard nodes != roots else {
            return
        }
        roots = nodes
        save()
    }
}

// MARK: - the tree, drawn

/// The list itself: folders that open in place rather than to the side, each
/// row draggable above or below another, or into a folder, each row good
/// for a right-click too. Used both in the small dropdown off the button and
/// in the full manager — the interaction is the same size either way.
struct BookmarkOutline: View {
    let bookmarks: Bookmarks
    /// The folders open, kept by whoever shows the outline, so the manager
    /// can open the way down to one it was asked to show.
    @Binding var expanded: Set<Bookmark.ID>
    /// A row to wash for a moment, after a search showed where it is.
    var shown: Bookmark.ID? = nil
    /// The window it opens bookmarks in: with one, a right-click offers what
    /// it offers on the bookmarks bar (BookmarkActions), in the list under
    /// the bookmark button and in the manager alike (#1802).
    var browser: Browser? = nil
    /// An Edit pill on the row under the pointer that opens the row out
    /// into its name and address, edited where they are, and turns into
    /// Cancel: the Bookmarks page only, not the list under the bookmark
    /// button.
    var editable = false
    var commandClickInNewTab = false
    let open: (URL) -> Void
    let openInNewTab: (URL) -> Void

    @State private var dragging: Bookmark.ID?
    /// The row opened out for editing; one at a time.
    @State private var editing: Bookmark.ID?
    /// Where the drag under way would land, drawn as a line or a wash.
    @State private var aimed: Aim?
    /// A closed folder held over opens after a moment, so a bookmark can go
    /// deep without being dropped on the way.
    @State private var spring: DispatchWorkItem?

    /// One line of the list as it shows: a bookmark or folder, with where
    /// it sits, or the "Empty" under an open folder holding nothing.
    struct Shown: Identifiable {
        let node: Bookmark
        let depth: Int
        let parent: Bookmark.ID?
        let index: Int
        let isOpen: Bool
        /// The "Empty" line under `node`, an open empty folder.
        var empty = false
        var id: String {
            empty ? "empty " + node.id.uuidString : node.id.uuidString
        }
    }

    /// Every line that shows, the folders in `expanded` open, in order.
    static func lines(
        _ nodes: [Bookmark],
        expanded: Set<Bookmark.ID>,
        depth: Int = 0,
        parent: Bookmark.ID? = nil,
        into out: inout [Shown]
    ) {
        for (index, node) in nodes.enumerated() {
            let isOpen = node.isFolder && expanded.contains(node.id)
            out.append(Shown(node: node, depth: depth, parent: parent, index: index, isOpen: isOpen))
            guard isOpen else {
                continue
            }
            if let kids = node.children, !kids.isEmpty {
                lines(kids, expanded: expanded, depth: depth + 1, parent: node.id, into: &out)
            } else {
                out.append(Shown(node: node, depth: depth, parent: parent, index: index, isOpen: true, empty: true))
            }
        }
    }

    /// The rows are built as they come into sight, a lazy stack over the
    /// list laid flat: a folder of thousands, open, had every row built at
    /// once, and the window stalled for seconds (#1306). What every row
    /// shares — whether there are folders, the folders to move to — is
    /// worked out once for the list, not once a row.
    var body: some View {
        var showing: [Shown] = []
        Self.lines(bookmarks.roots, expanded: expanded, into: &showing)
        let arrows = bookmarks.roots.contains(where: \.isFolder)
        let folders = Bookmarks.folders(bookmarks.roots)
        return LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(showing) { line in
                if line.empty {
                    empty(under: line)
                } else {
                    row(line, arrows: arrows, folders: folders)
                }
            }
            // Past the last row: the end of the top level, which "after" on
            // an open folder at the bottom can't reach. Only there while a
            // row is carried, or it is an empty band under the list (#391).
            if dragging != nil {
                Color.clear
                    .frame(height: 10)
                    .overlay(alignment: .top) {
                        if aimed == Aim(id: nil, zone: .after) {
                            Line(depth: 0)
                        }
                    }
                    .modifier(Landing(
                        isFolder: false,
                        allowed: { true },
                        aim: { aim($0.map { _ in Aim(id: nil, zone: .after) }) },
                        land: { _, providers in drop(providers) { bookmarks.move($0, into: nil) } }
                    ))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ line: Shown, arrows: Bool, folders: [(node: Bookmark, depth: Int)]) -> some View {
        let node = line.node, depth = line.depth, parent = line.parent, index = line.index, isOpen = line.isOpen
        return Row(
            node: node,
            depth: depth,
            // A folder's arrow has a place in front of every row, so the
            // icons line up; with no folder at all, it is only a gap.
            arrows: arrows,
            // An extension can write an address that does not parse,
            // and the menu below already unwraps this the same way.
            open: node.isFolder ? nil : {
                if let text = node.url, let url = URL(string: text) {
                    open(url)
                }
            },
            isOpen: isOpen,
            edit: editable ? { withAnimation(Motion.settle) { editing = node.id } } : nil,
            editing: editing == node.id,
            doneEditing: {
                if editing == node.id {
                    withAnimation(Motion.settle) { editing = nil }
                }
            },
            save: { title, url in bookmarks.update(node.id, title: title, url: url) },
            dragging: dragging == node.id,
            aim: aimed?.id == node.id ? aimed?.zone : nil,
            shown: shown == node.id,
            toggle: node.isFolder ? { toggle(node.id) } : nil,
            moveTargets: { folders.filter { !Bookmarks.holds($0.node.id, node) } },
            moveTo: { bookmarks.move(node.id, into: $0) },
            rename: { bookmarks.askRename(node) },
            newFolder: node.isFolder ? {
                bookmarks.askNewFolder(in: node.id) { _ in expanded.insert(node.id) }
            } : nil,
            remove: { bookmarks.askRemove(node) },
            actions: browser.map { BookmarkActions(browser: $0, bookmarks: bookmarks, node: node) }
        )
        .id(node.id)
        .overlay {
            if let url = node.url.flatMap(URL.init(string:)) {
                MiddleClick(command: commandClickInNewTab) { openInNewTab(url) }
            }
        }
        .onDrag {
            dragging = node.id
            settleWhenLetGo()
            return NSItemProvider(object: node.id.uuidString as NSString)
        }
        .modifier(Landing(
            isFolder: node.isFolder,
            allowed: { allows(node.id) },
            aim: { aim($0.map { Aim(id: node.id, zone: $0) }) },
            land: { zone, providers in
                drop(providers) { id in
                    switch zone {
                    case .before:
                        bookmarks.move(id, into: parent, at: index)
                    // Below an open folder's row is above its first
                    // child, so that is where it goes.
                    case .after where isOpen:
                        bookmarks.move(id, into: node.id, at: 0)
                    case .after:
                        bookmarks.move(id, into: parent, at: index + 1)
                    case .into:
                        bookmarks.move(id, into: node.id)
                    }
                }
            }
        ))
    }

    /// Where an open empty folder's first bookmark would be, so a drop here
    /// goes in, shown as the folder's own lower edge shows it.
    private func empty(under line: Shown) -> some View {
        let node = line.node
        return Text("Empty")
            .font(.system(size: 12))
            .foregroundStyle(Palette.faint)
            .padding(.leading, indent(line.depth + 1) + 26)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(Landing(
                isFolder: false,
                allowed: { allows(node.id) },
                aim: { aim($0.map { _ in Aim(id: node.id, zone: .after) }) },
                land: { _, providers in drop(providers) { bookmarks.move($0, into: node.id) } }
            ))
    }

    private func toggle(_ id: Bookmark.ID) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    /// A folder can't go above, below or into anything inside itself.
    private func allows(_ target: Bookmark.ID) -> Bool {
        guard let dragging else {
            return true
        }
        return target != dragging && !(bookmarks.path(to: target) ?? []).contains { $0.id == dragging }
    }

    private func aim(_ target: Aim?) {
        guard target != aimed else {
            return
        }
        aimed = target
        spring?.cancel()
        spring = nil
        guard let target, target.zone == .into, let id = target.id, !expanded.contains(id) else {
            return
        }
        let expanded = $expanded
        let work = DispatchWorkItem { withAnimation(Motion.settle) { _ = expanded.wrappedValue.insert(id) } }
        spring = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// SwiftUI says when a row lands on the list, not when it is let go
    /// anywhere else or the drag is called off, which left the line where
    /// it was last aimed and the row faded (#391). The button coming up says
    /// it: looked at a few times a second, which a drag's own loop holds
    /// back until it is over.
    private func settleWhenLetGo() {
        let aimed = $aimed, dragging = $dragging, spring = $spring
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else {
                return
            }
            timer.invalidate()
            MainActor.assumeIsolated {
                spring.wrappedValue?.cancel()
                spring.wrappedValue = nil
                aimed.wrappedValue = nil
                dragging.wrappedValue = nil
            }
        }
    }

    private func drop(_ providers: [NSItemProvider], then move: @escaping (Bookmark.ID) -> Void) -> Bool {
        aim(nil)
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else {
            return false
        }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let text, let id = UUID(uuidString: text) else {
                return
            }
            DispatchQueue.main.async {
                withAnimation(Motion.settle) { move(id) }
                self.dragging = nil
            }
        }
        return true
    }

    private func indent(_ depth: Int) -> CGFloat {
        CGFloat(depth) * 18
    }

    enum Zone { case before, into, after }

    /// A row and where on it; no row is the end of the list.
    struct Aim: Equatable {
        let id: Bookmark.ID?
        let zone: Zone
    }

    /// The line where a dragged row would go.
    private struct Line: View {
        let depth: Int
        var body: some View {
            Capsule()
                .fill(Palette.ink.opacity(0.55))
                .frame(height: 2)
                .padding(.leading, CGFloat(depth) * 18 + 10)
                .padding(.trailing, 10)
        }
    }

    /// Every row takes a drop: the top of it means above, the bottom below,
    /// and the middle of a folder means into it. Which part the pointer is
    /// over is only known against the row's height, so it is measured.
    private struct Landing: ViewModifier {
        let isFolder: Bool
        let allowed: () -> Bool
        let aim: (Zone?) -> Void
        let land: (Zone, [NSItemProvider]) -> Bool

        @State private var height: CGFloat = 1

        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = max($0, 1) }
                .onDrop(of: [.text], delegate: Spot(landing: self))
        }

        func zone(at y: CGFloat) -> Zone {
            let part = y / height
            guard isFolder else {
                return part < 0.5 ? .before : .after
            }
            return part < 0.25 ? .before : part > 0.75 ? .after : .into
        }

        private struct Spot: DropDelegate {
            let landing: Landing

            func dropUpdated(info: DropInfo) -> DropProposal? {
                guard landing.allowed() else {
                    landing.aim(nil)
                    return DropProposal(operation: .forbidden)
                }
                landing.aim(landing.zone(at: info.location.y))
                return DropProposal(operation: .move)
            }

            func dropExited(info: DropInfo) {
                landing.aim(nil)
            }

            func performDrop(info: DropInfo) -> Bool {
                guard landing.allowed() else {
                    return false
                }
                return landing.land(landing.zone(at: info.location.y), info.itemProviders(for: [.text]))
            }
        }
    }

    private struct Row: View {
        let node: Bookmark
        let depth: Int
        let arrows: Bool
        /// Nil for a folder — folders open in place, not out to a page.
        let open: (() -> Void)?
        let isOpen: Bool
        /// Nil where rows aren't edited in place.
        let edit: (() -> Void)?
        let editing: Bool
        let doneEditing: () -> Void
        /// A new name or address, either nil for the one it keeps.
        let save: (String?, String?) -> Void
        let dragging: Bool
        /// Where a drag over this row would land, if one is.
        let aim: Zone?
        let shown: Bool
        let toggle: (() -> Void)?
        /// Worked out as the menu is, not with every row.
        let moveTargets: () -> [(node: Bookmark, depth: Int)]
        let moveTo: (Bookmark.ID?) -> Void
        let rename: () -> Void
        /// A folder in this one: only on a folder.
        let newFolder: (() -> Void)?
        let remove: () -> Void
        /// The bookmarks bar's right-click menu, when the outline has a
        /// window to open in (#1802); the short one below otherwise.
        let actions: BookmarkActions?

        @State private var hovering = false
        @State private var name = ""
        @State private var address = ""
        @FocusState private var field: Field?

        enum Field { case name, address }
        /// What it had as Edit was clicked, which Cancel puts back.
        @State private var startTitle = ""
        @State private var startURL: String?
        /// The name box's width, which the address box takes too.
        @State private var nameWidth: CGFloat = 0

        var body: some View {
            if Store.testing {
                Bench.bodies["bookmarkRow", default: 0] += 1
            }
            return VStack(alignment: .leading, spacing: 0) {
                line
                // The address slides down from under the name: the frame
                // around it grows and clips while it moves in from its top.
                VStack(spacing: 0) {
                    if editing && !node.isFolder {
                        box(TextField("https://example.com", text: $address), .address)
                            .onSubmit { field = nil }
                            .padding(.leading, nameInset)
                            .padding(.top, 4)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .clipped()
            }
            .padding(.leading, CGFloat(depth) * 18 + 10)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(wash))
            .overlay(alignment: aim == .before ? .top : .bottom) {
                if aim == .before || aim == .after {
                    // Below an open folder is its first child's place.
                    Line(depth: aim == .after && isOpen ? depth + 1 : depth)
                        .offset(y: aim == .before ? -1.5 : 1.5)
                }
            }
            .contentShape(Rectangle())
            .opacity(dragging ? 0.35 : 1)
            .onTapGesture {
                if !editing {
                    open?() ?? toggle?()
                }
            }
            .onHover { hovering = $0 }
            .contextMenu {
                if let actions {
                    actions
                } else {
                    shortMenu
                }
            }
            // Leaving a field keeps what it holds; leaving both closes the
            // row. Return goes on to the address, then closes; Escape is
            // Cancel.
            .onChange(of: editing, initial: true) { was, now in
                if now {
                    startTitle = node.title
                    startURL = node.url
                    name = node.title
                    address = node.url ?? ""
                    DispatchQueue.main.async { field = .name }
                } else if was {
                    // Closed some other way, another row's Edit say: what
                    // was typed is still kept. Only a row that was open:
                    // the first call, as a row shows, has nothing typed,
                    // and keeping its empty name emptied every bookmark
                    // the list showed (#2175).
                    keepName()
                    keepAddress()
                    field = nil
                }
            }
            .onChange(of: field) { left, now in
                guard editing else {
                    return
                }
                if left == .name {
                    keepName()
                }
                if left == .address {
                    keepAddress()
                }
                if now == nil {
                    doneEditing()
                }
            }
            .onExitCommand {
                if editing {
                    cancel()
                }
            }
            .onDisappear {
                if editing {
                    keepName()
                    keepAddress()
                }
            }
            .animation(Motion.quick, value: hovering)
            .animation(Motion.quick, value: dragging)
            .animation(Motion.quick, value: aim)
            .animation(Motion.settle, value: shown)
            .animation(Motion.settle, value: editing)
        }

        /// Where the name starts, past the arrow's place and the icon, so
        /// the address under it lines up with it.
        private var nameInset: CGFloat {
            (node.isFolder || arrows ? 18 : 0) + 23
        }

        private var line: some View {
            HStack(spacing: 8) {
                if node.isFolder {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 10)
                    Mark(icon: nil, letter: "", size: 15)
                        .overlay(
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Palette.muted)
                        )
                } else {
                    if arrows {
                        Spacer().frame(width: 10)
                    }
                    Mark(
                        icon: Favicons.shared.cached(for: node.address),
                        letter: String((node.host ?? "•").prefix(1)).uppercased(),
                        size: 15
                    )
                }
                if editing {
                    // Emptied, the field shows what the lists will read.
                    box(
                        TextField(node.isFolder ? "Name" : (node.address.map(Address.pretty) ?? "Name"), text: $name),
                        .name
                    )
                    .onSubmit { field = node.isFolder ? nil : .address }
                } else {
                    // One without a name reads as its address, a shade lighter.
                    Text(node.label)
                        .font(.system(size: 12.5))
                        .foregroundStyle(node.unnamed ? Palette.muted : Palette.ink)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let edit {
                    if editing {
                        pill("Cancel", act: cancel)
                    } else {
                        pill("Edit", act: edit)
                            .opacity(hovering ? 1 : 0)
                            .allowsHitTesting(hovering)
                    }
                }
                if node.isFolder, let kids = node.children, !kids.isEmpty {
                    Text("\(Bookmarks.count(kids))")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.faint)
                }
            }
        }

        /// Small enough that the row it sits in is no taller for it.
        private func pill(_ title: String, act: @escaping () -> Void) -> some View {
            Button(action: act) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1.5)
                    .background(Palette.ground, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(
                title == "Edit" ? (node.isFolder ? "Edit the name" : "Edit the name and address") :
                    "Put back what it had"
            )
        }

        /// The row as it was before Edit, its name and address too, even
        /// one kept on the way (the name, on going to the address).
        private func cancel() {
            name = startTitle
            address = startURL ?? ""
            if node.title != startTitle || node.url != startURL {
                save(startTitle, startURL)
            }
            field = nil
            doneEditing()
        }

        /// The text sits where the title's did: the box's own margin is
        /// taken back across, so the name doesn't shift sideways. The
        /// address box is as wide as the name's, measured.
        private func box(_ text: TextField<Text>, _ which: Field) -> some View {
            text
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(which == .address ? Palette.muted : Palette.ink)
                .focused($field, equals: which)
                .frame(width: which == .address && nameWidth > 8 ? nameWidth - 8 : nil)
                .padding(4)
                .background(Palette.ground, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(
                    Palette.hairline,
                    lineWidth: 1
                ))
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) {
                    if which == .name {
                        nameWidth = $0
                    }
                }
                .padding(.horizontal, -4)
        }

        /// Empty is kept for a bookmark (its icon alone on the bar, as the
        /// card keeps it); a folder always has a name, so empty is undone.
        private func keepName() {
            let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard typed != node.title else {
                return
            }
            if node.isFolder && typed.isEmpty {
                name = node.title
                return
            }
            save(typed, nil)
        }

        /// Read as the address field reads it; what it can't open as a page
        /// goes back to the address the bookmark has.
        private func keepAddress() {
            guard let current = node.url else {
                return
            }
            let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard typed != current else {
                return
            }
            guard let url = Address.url(from: typed) else {
                NSSound.beep()
                address = current
                return
            }
            guard url.absoluteString != current else {
                return
            }
            save(nil, url.absoluteString)
            address = url.absoluteString
        }

        /// Without a window to open in (the bench's outlines).
        @ViewBuilder
        private var shortMenu: some View {
            if let open {
                Button("Open", action: open)
                Divider()
            }
            Button("Rename…", action: rename)
            if let newFolder {
                Button("New Folder Inside…", action: newFolder)
            }
            Menu("Move to") {
                Button("Top Level", action: { moveTo(nil) })
                let targets = moveTargets()
                if !targets.isEmpty {
                    Divider()
                    ForEach(targets, id: \.node.id) { target in
                        Button(String(repeating: "   ", count: target.depth) + target.node.title) {
                            moveTo(target.node.id)
                        }
                    }
                }
            }
            Divider()
            Button("Remove", role: .destructive, action: remove)
        }

        private var wash: Color {
            if aim == .into || shown {
                return Palette.hover
            }
            if editing {
                return Palette.wash
            }
            return hovering ? Palette.wash : .clear
        }
    }
}

/// The bookmark button, in the row or at the foot of the column: filled on
/// a page that is kept, and what hangs off it — the card for one bookmark
/// when ⇧⌘B opened it, the list otherwise.
struct BookmarkDoor: View {
    @ObservedObject var browser: Browser
    let arrowEdge: Edge

    var body: some View {
        Group {
            if let tab = browser.active {
                Kept(browser: browser, bookmarks: browser.bookmarks, tab: tab)
            } else {
                BookmarkDoor.door(browser, kept: false)
            }
        }
        .popover(isPresented: $browser.bookmarksOpen, hangingFrom: arrowEdge) {
            if let id = browser.bookmarkCard {
                BookmarkCard(browser: browser, bookmarks: browser.bookmarks, id: id)
            } else {
                BookmarksDropdown(browser: browser, bookmarks: browser.bookmarks)
            }
        }
    }

    fileprivate static func door(_ browser: Browser, kept: Bool) -> some View {
        Door(
            icon: kept ? "bookmark.fill" : "bookmark",
            help: "Bookmarks",
            alternate: { browser.openBookmarksTab() }
        ) {
            browser.toggleBookmarks()
        }
    }

    /// Watches the tab for where it goes and the bookmarks for what is
    /// kept, so the button fills and empties with either.
    private struct Kept: View {
        let browser: Browser
        let bookmarks: Bookmarks
        @ObservedObject var tab: Tab

        var body: some View {
            BookmarkDoor.door(browser, kept: tab.address.map(bookmarks.contains) ?? false)
        }
    }
}

/// What ⇧⌘B opens off the button: the page just kept, or kept before, with
/// its name to change and a folder to file it in. Each change is kept as it
/// is made, so Done, Return, Escape and a click elsewhere all only close it.
struct BookmarkCard: View {
    @ObservedObject var browser: Browser
    let bookmarks: Bookmarks
    let id: Bookmark.ID

    @State private var title = ""
    @FocusState private var naming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bookmarked")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)

            VStack(spacing: 8) {
                line("Name") {
                    // Emptied, the field shows what the lists will read.
                    TextField(
                        bookmarks.bookmark(id)?.url.flatMap(URL.init(string:)).map(Address.pretty) ?? "",
                        text: $title
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                    .focused($naming)
                    .onSubmit(close)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onChange(of: title) { _, typed in rename(typed) }
                }
                line("Folder") { folder }
            }

            HStack(spacing: 8) {
                Quick("Remove", tint: .red.opacity(0.75)) {
                    close()
                    bookmarks.remove(id)
                }
                Spacer(minLength: 0)
                Pill("Done", filled: true, action: close)
            }
        }
        .padding(14)
        .frame(width: 280)
        .popoverGround()
        .onAppear {
            title = bookmarks.bookmark(id)?.title ?? ""
            // The popover's window takes the keyboard only after this, and
            // gives it to the first button it finds unless told otherwise.
            DispatchQueue.main.async { naming = true }
        }
    }

    /// Where it is filed, and every other folder to file it in.
    private var folder: some View {
        let here = bookmarks.path(to: id)?.last
        return Menu {
            Button("Top Level") { file(into: nil) }
            let folders = Bookmarks.folders(bookmarks.roots)
            if !folders.isEmpty {
                Divider()
                ForEach(folders, id: \.node.id) { target in
                    Button(String(repeating: "   ", count: target.depth) + target.node.title) {
                        file(into: target.node.id)
                    }
                }
            }
            Divider()
            Button("New Folder\u{2026}") {
                Ask.name("New Folder", placeholder: "Name", confirm: "Create") { name in
                    file(into: bookmarks.insert(.folder(name, []), into: nil).id)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.muted)
                Text(here?.title ?? "Top Level")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    private func file(into folder: Bookmark.ID?) {
        bookmarks.file(id, into: folder)
    }

    private func line(_ name: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .frame(width: 42, alignment: .leading)
            control()
        }
    }

    /// An empty name is kept as empty: the bookmarks bar then shows the
    /// bookmark's icon alone, as Chrome's and Safari's do.
    private func rename(_ typed: String) {
        BookmarkCard.rename(id, typed, in: bookmarks)
    }

    /// The same, for the bench.
    static func rename(_ id: Bookmark.ID, _ typed: String, in bookmarks: Bookmarks) {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != bookmarks.bookmark(id)?.title else {
            return
        }
        bookmarks.update(id, title: name, url: nil)
    }

    private func close() {
        browser.bookmarksOpen = false
    }
}

/// The button's dropdown: the tree, and the two things that aren't in it.
struct BookmarksDropdown: View {
    @ObservedObject var browser: Browser
    let bookmarks: Bookmarks

    @State private var expanded: Set<Bookmark.ID>

    init(browser: Browser, bookmarks: Bookmarks) {
        self.browser = browser
        self.bookmarks = bookmarks
        _expanded = State(initialValue: Self.opening(bookmarks.roots))
    }

    /// Open as the list opens: a top level that is one folder and nothing
    /// else, as bringing bookmarks in from another browser often leaves
    /// ("Dia", "Imported from Chrome"). Closed, it was one row in a list
    /// sized for all it holds (see listHeight).
    static func opening(_ roots: [Bookmark]) -> Set<Bookmark.ID> {
        guard roots.count == 1, let only = roots.first, only.isFolder else {
            return []
        }
        return [only.id]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if bookmarks.isEmpty {
                Text("No bookmarks yet")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.muted)
                    .padding(14)
            } else {
                ScrollView {
                    BookmarkOutline(
                        bookmarks: bookmarks,
                        expanded: $expanded,
                        browser: browser,
                        commandClickInNewTab: true
                    ) { url in
                        browser.pickBookmark(url)
                    } openInNewTab: { url in
                        browser.pickBookmark(url, inNewTab: true)
                    }
                    .padding(6)
                }
                .frame(height: listHeight)
                .onReceive(Self.benchToggle) { id in
                    if expanded.contains(id) {
                        expanded.remove(id)
                    } else {
                        expanded.insert(id)
                    }
                }
            }
            Divider().overlay(Palette.hairline)
            VStack(spacing: 1) {
                Foot(
                    browser.pageKept ? "bookmark.fill" : "bookmark",
                    browser.pageKept ? "Edit This Bookmark\u{2026}" : "Add This Page"
                ) {
                    browser.bookmarkCurrent()
                }
                Foot(nil, "Manage Bookmarks…") { browser.bookmarking = true }
            }
            .padding(6)
        }
        .frame(width: 280)
        .popoverGround()
    }

    /// The list as tall as the rows it shows, up to 360 points: the popover
    /// follows it, growing as a folder opens and shrinking as one closes.
    /// It was once sized for the tree with every folder open, which left a
    /// tall empty gap above Add This Page with them closed (#1309); and
    /// before that by its rows as it opened, without following them, so a
    /// folder opened into a sliver.
    var listHeight: CGFloat {
        Self.listHeight(bookmarks.roots, open: expanded)
    }

    static func listHeight(_ roots: [Bookmark], open: Set<Bookmark.ID>?) -> CGFloat {
        let most: CGFloat = 360
        var lines = 0
        count(roots, open: open, into: &lines, upTo: Int(most / line) + 1)
        return min(most, CGFloat(lines) * line + 12)
    }

    /// A row's height and the gap under it (see BookmarkOutline.Row).
    private static let line: CGFloat = 28

    /// Every row that shows with the folders in `open` open (every folder,
    /// for nil), an empty one's "Empty" included, counted only as far as
    /// the list can be tall.
    private static func count(_ nodes: [Bookmark], open: Set<Bookmark.ID>?, into lines: inout Int, upTo limit: Int) {
        for node in nodes {
            guard lines < limit else {
                return
            }
            lines += 1
            guard node.isFolder, open?.contains(node.id) ?? true else {
                continue
            }
            if let kids = node.children,
               !kids.isEmpty {
                count(kids, open: open, into: &lines, upTo: limit)
            } else {
                lines += 1
            }
        }
    }

    /// A folder opened or closed in the list by the bench, as a click on
    /// its row does. Only a test run sends it.
    static let benchToggle = PassthroughSubject<Bookmark.ID, Never>()

    private struct Foot: View {
        let symbol: String?
        let title: String
        let act: () -> Void
        @State private var hovering = false

        init(_ symbol: String?, _ title: String, act: @escaping () -> Void) {
            self.symbol = symbol
            self.title = title
            self.act = act
        }

        var body: some View {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Palette.muted).frame(width: 14)
                } else {
                    Spacer().frame(width: 14)
                }
                Text(title).font(.system(size: 12.5)).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.wash : .clear))
            .contentShape(Rectangle())
            .onTapGesture(perform: act)
            .onHover { hovering = $0 }
        }
    }
}

/// The full list, for putting it in order, finding one, or bringing more in.
struct BookmarksPanel: View {
    @ObservedObject var browser: Browser
    let bookmarks: Bookmarks

    @State private var expanded: Set<Bookmark.ID> = []
    @State private var query = ""
    @FocusState private var hunting: Bool
    /// The row just shown from a search, washed for a moment so the eye
    /// lands on it.
    @State private var shown: Bookmark.ID?

    var body: some View {
        Plate("Bookmarks", width: 600, close: { browser.bookmarking = false }) {
            VStack(alignment: .leading, spacing: 14) {
                Hunt(text: $query, prompt: "Search bookmarks", focus: $hunting)
                    .onSubmit(openFirst)

                if bookmarks.isEmpty {
                    Card { Nothing("Nothing kept yet. Add this page with ⇧⌘B, or bring yours in below.") }
                } else if !query.isEmpty {
                    found
                } else {
                    ScrollViewReader { scroller in
                        ScrollView {
                            Card {
                                BookmarkOutline(
                                    bookmarks: bookmarks,
                                    expanded: $expanded,
                                    shown: shown,
                                    browser: browser,
                                    editable: true
                                ) { url in
                                    browser.pickBookmark(url)
                                } openInNewTab: { url in
                                    browser.pickBookmark(url, inNewTab: true)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                            }
                            .padding(.bottom, 2)
                        }
                        .listHeight(440)
                        // A bookmark found is shown where it lives, which
                        // may be below what shows. This list is only made
                        // as the search is cleared for it, with the row to
                        // show already set, so it is read as it appears too.
                        .onChange(of: shown, initial: true) { _, id in
                            guard let id else {
                                return
                            }
                            DispatchQueue.main.async {
                                withAnimation(Motion.settle) { scroller.scrollTo(id, anchor: .center) }
                            }
                        }
                    }
                }
            }
        } foot: {
            HStack(spacing: 8) {
                Text("Bring in from")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                Pill("Bring in…") { browser.lead(to: InternalPage(.importing)) }
                Pill("File…") { browser.importFile() }
                Spacer()
                Pill("New Bookmark…") { bookmarks.askNewBookmark { show($0) } }
                Pill("New Folder…") { bookmarks.askNewFolder(in: nil) }
                Text(bookmarks.count == 1 ? "1 bookmark" : "\(bookmarks.count) bookmarks")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
        }
        .animation(Motion.settle, value: query.isEmpty)
        .onAppear { hunting = true }
    }

    /// What the search finds, flat, each with the folders it is in. Nothing
    /// here is dragged: it is put in order in the tree.
    @ViewBuilder
    private var found: some View {
        let hits = bookmarks.matches(query)
        if hits.isEmpty {
            Card { Nothing("Nothing matches.") }
        } else {
            ScrollView {
                Card {
                    ForEach(Array(hits.enumerated()), id: \.element.node.id) { index, hit in
                        if index > 0 {
                            Rule(inset: 40)
                        }
                        Found(
                            node: hit.node,
                            path: hit.path,
                            open: hit.node.url.flatMap(URL.init(string:)).map { url in { browser.pickBookmark(url) } },
                            show: { show(hit.node) }
                        )
                    }
                }
                .padding(.bottom, 2)
            }
            .listHeight(440)
        }
    }

    /// Return in the field: the first site found.
    private func openFirst() {
        guard let url = bookmarks.matches(query).lazy.compactMap({ $0.node.url.flatMap(URL.init(string:)) }).first
        else {
            return
        }
        browser.pickBookmark(url)
    }

    /// Back to the tree, opened down to it, and it washed a moment. A
    /// folder is shown open.
    private func show(_ node: Bookmark) {
        query = ""
        expanded.formUnion((bookmarks.path(to: node.id) ?? []).map(\.id))
        if node.isFolder {
            expanded.insert(node.id)
        }
        shown = node.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if shown == node.id {
                withAnimation(Motion.settle) { shown = nil }
            }
        }
    }

    /// One line of what was found: its title, then where it is.
    private struct Found: View {
        let node: Bookmark
        let path: [String]
        /// Nil for a folder, which is shown in the tree instead.
        let open: (() -> Void)?
        let show: () -> Void

        @State private var hovering = false

        var body: some View {
            HStack(spacing: 10) {
                if node.isFolder {
                    Mark(icon: nil, letter: "", size: 16)
                        .overlay(
                            Image(systemName: "folder.fill").font(.system(size: 9.5))
                                .foregroundStyle(Palette.muted)
                        )
                } else {
                    Mark(
                        icon: Favicons.shared.cached(for: node.address),
                        letter: String((node.host ?? "•").prefix(1)).uppercased(),
                        size: 16
                    )
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.label)
                        .font(.system(size: 13))
                        .foregroundStyle(node.unnamed ? Palette.muted : Palette.ink)
                        .lineLimit(1)
                    Text(whereabouts)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if hovering {
                    Quick("Show in Folder", act: show)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onTapGesture { open?() ?? show() }
            .onHover { hovering = $0 }
            .contextMenu {
                if let open {
                    Button("Open", action: open)
                }
                Button("Show in Folder", action: show)
            }
            .animation(Motion.quick, value: hovering)
        }

        /// The folders it is in, then the site.
        private var whereabouts: String {
            let folders = path.isEmpty ? "Top level" : path.joined(separator: " \u{203A} ")
            guard let host = node.host else {
                return folders
            }
            return folders + "  \u{00B7}  " + host
        }
    }
}

/// The bookmarks in the menu bar's Bookmarks menu, made by AppKit rather
/// than SwiftUI. SwiftUI makes a menu bar's items all at once, folders
/// and all, before the app has finished launching: 1,500 bookmarks, as a
/// Chrome import brings, held the window back by 230 ms at every launch.
/// Here the top of the list is made as the menu opens, and a folder's
/// items as that folder opens.
///
/// SwiftUI keeps its own two items, and its own delegate, which lays the
/// menu out afresh each time it opens — anything added beside them was
/// gone by then. So its delegate is wrapped: SwiftUI does its update,
/// then the bookmarks go in after it. SwiftUI puts its delegate back on
/// every update, and may hand over a new menu, so the wrapping is put
/// back too, at every turn of the run loop (see `start`).
///
/// They are put in only while the menu bar is in use. SwiftUI updates the
/// menu bar many times a second while a tab's title keeps changing (a live
/// price in a trading chart's title, #1137), and each update went through
/// here: every bookmark taken out and made again in a closed menu, for
/// rows nobody could see, and the Bookmarks menu's title flickered.
@MainActor
final class BookmarkMenu: NSObject, NSMenuDelegate {
    static let shared = BookmarkMenu()

    private weak var browser: Browser?
    private var watch: [Any] = []
    /// Looks after each turn of the run loop: see `start`.
    private var looking: CFRunLoopObserver?
    /// The menu bar is in use: from the moment it is clicked (or reached
    /// from the keyboard) until it is let go of.
    private var tracking = false
    private let relay = Relay()
    /// What each folder's submenu holds, until it opens.
    private var folders: [ObjectIdentifier: [Bookmark]] = [:]
    /// The items put in here, among SwiftUI's own.
    fileprivate static let mark = 0x5EAC
    /// A folder's Open All, and the line above it.
    private static let foot = 0x5EAD

    func start(for browser: Browser) {
        guard self.browser == nil else {
            return
        }
        self.browser = browser
        relay.after = { [weak self] menu in
            guard let self, tracking else {
                return
            }
            fill(menu)
        }
        // SwiftUI puts its own delegate back whenever it updates the menu
        // bar, which is whenever anything in the window changes — a tab's
        // title too, which arrives from the page and not from an event, so
        // looking only after each event left SwiftUI's delegate in place
        // until the next one. And it may put a new menu in the old one's
        // place. So: at every turn of the run loop, menus open or not, the
        // menu there now is wrapped; while the menu bar is in use, it holds
        // the bookmarks, put back as soon as a turn finds them gone. A
        // lookup among a dozen items, and nothing more while all is well.
        let observer = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            0
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.look() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        looking = observer
        let centre = NotificationCenter.default
        watch = [
            // As the menu bar starts to be used, before any of its menus
            // opens: the bookmarks go in now, not a turn later.
            centre
                .addObserver(
                    forName: NSMenu.didBeginTrackingNotification,
                    object: nil,
                    queue: nil
                ) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard let self, (note.object as? NSMenu) === NSApp.mainMenu else {
                            return
                        }
                        self.tracking = true
                        self.look()
                    }
                },
            // However the menu bar is let go of.
            centre
                .addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { [weak self] note in
                    MainActor.assumeIsolated {
                        guard (note.object as? NSMenu) === NSApp.mainMenu else {
                            return
                        }
                        self?.tracking = false
                    }
                },
        ]
        wrap()
    }

    /// The menu there now wrapped, and, while the menu bar is in use,
    /// holding the bookmarks. An open menu is updated by SwiftUI itself,
    /// straight through its own delegate, whenever anything it shows could
    /// have changed — a tab's title, every second on a download page — and
    /// that took the bookmarks out from under the pointer.
    private func look() {
        guard let menu else {
            return
        }
        wrap(menu)
        if tracking, !menu.items.contains(where: { $0.tag == Self.mark }) {
            fill(menu)
        }
    }

    private var menu: NSMenu? {
        NSApp.mainMenu?.items.first(where: { $0.title == "Bookmarks" })?.submenu
    }

    /// The window in front's: its profile's bookmarks (see Profiles.swift).
    private var shown: Browser? {
        Browsers.front.flatMap { !$0.isPopup ? $0 : nil } ?? browser
    }

    private func wrap(_ menu: NSMenu? = nil) {
        guard let menu = menu ?? self.menu, menu.delegate !== relay
        else {
            return
        }
        relay.inner = menu.delegate
        menu.delegate = relay
    }

    /// SwiftUI's own update of the menu, without ours after it: what it
    /// does by itself to a menu that is open. For the bench.
    func swiftUIUpdate() {
        guard let menu else {
            return
        }
        relay.inner?.menuNeedsUpdate?(menu)
    }

    /// How many items this has put in the menu, for the bench.
    var count: Int {
        menu?.items.filter { $0.tag == Self.mark }.count ?? 0
    }

    /// The top of the list, after SwiftUI's items, in place of any left
    /// from the last time.
    private func fill(_ menu: NSMenu) {
        for item in menu.items where item.tag == Self.mark {
            menu.removeItem(item)
        }
        folders = [:]
        guard let roots = shown?.bookmarks.roots, !roots.isEmpty else {
            return
        }
        let line = NSMenuItem.separator()
        line.tag = Self.mark
        menu.addItem(line)
        for item in items(for: roots) {
            menu.addItem(item)
        }
    }

    /// A folder of the bookmarks bar, opened as a menu at the pointer: the
    /// same items as the menu bar's, folders opening as they are reached.
    func popUp(_ folder: Bookmark) {
        let menu = NSMenu(title: folder.title)
        let made = items(for: folder.children ?? [])
        if made.isEmpty {
            let empty = NSMenuItem(title: "Empty", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for item in made {
            menu.addItem(item)
        }
        addOpenAll(to: menu, folder.children ?? [])
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// The bookmarks bar's », at the pointer: those the bar has no room
    /// for, as their folders' menus show them, folders opening as they are
    /// reached (idea 958).
    func popUp(_ nodes: [Bookmark], title: String) {
        overflow(nodes, title: title).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// That menu, unshown. The bench reads and picks from it.
    func overflow(_ nodes: [Bookmark], title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        for item in items(for: nodes) {
            menu.addItem(item)
        }
        return menu
    }

    private func items(for nodes: [Bookmark]) -> [NSMenuItem] {
        nodes.compactMap { node in
            let item: NSMenuItem
            if node.isFolder {
                item = NSMenuItem(title: node.title, action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
                let sub = NSMenu(title: node.title)
                sub.delegate = self
                folders[ObjectIdentifier(sub)] = node.children ?? []
                item.submenu = sub
            } else if let text = node.url, let url = URL(string: text) {
                // One without a name reads as its address here.
                item = NSMenuItem(title: node.label, action: #selector(open(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = url
                // The site's icon, as the bar wears it: a folder opened from
                // the bar, or the Bookmarks menu, had none (idea 183). A site
                // whose icon isn't kept yet (brought in, never visited) wears
                // the bar's letter in its place, rather than nothing and its
                // title out of line with the others'.
                if let icon = Favicons.shared.cached(for: node.address) {
                    let small = icon.copy() as? NSImage ?? icon
                    small.size = NSSize(width: 16, height: 16)
                    item.image = small
                } else {
                    item.image = BookmarkMenu.letter(String((node.host ?? "•").prefix(1)).uppercased())
                }
            } else {
                return nil
            }
            item.showImageAlways()
            item.tag = Self.mark
            return item
        }
    }

    /// The bar's Mark with no icon, for a menu: the letter, muted, on a
    /// faint square, drawn as the menu draws so it follows light and dark.
    private static func letter(_ letter: String) -> NSImage {
        let size: CGFloat = 16
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            Palette.NS.ink.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: rect, xRadius: size * 0.22, yRadius: size * 0.22).fill()
            let text = NSAttributedString(string: letter, attributes: [
                .font: NSFont.systemFont(ofSize: size * 0.56, weight: .medium),
                .foregroundColor: Palette.NS.muted,
            ])
            let drawn = text.size()
            text.draw(at: NSPoint(x: rect.midX - drawn.width / 2, y: rect.midY - drawn.height / 2))
            return true
        }
    }

    /// What a folder of the bar holds as its menu: every item, its folders
    /// opened as a click would, deepest last. For the bench.
    func walk(_ folder: Bookmark) -> [(depth: Int, item: NSMenuItem)] {
        func down(_ items: [NSMenuItem], _ depth: Int) -> [(depth: Int, item: NSMenuItem)] {
            items.flatMap { item -> [(depth: Int, item: NSMenuItem)] in
                guard let sub = item.submenu else {
                    return [(depth, item)]
                }
                menuNeedsUpdate(sub)
                return [(depth, item)] + down(sub.items.filter { $0.tag != Self.foot }, depth + 1)
            }
        }
        return down(items(for: folder.children ?? []), 0)
    }

    /// A folder, opening.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let kids = folders[ObjectIdentifier(menu)] else {
            return
        }
        menu.removeAllItems()
        let made = items(for: kids)
        if made.isEmpty {
            let empty = NSMenuItem(title: "Empty", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for item in made {
            menu.addItem(item)
        }
        addOpenAll(to: menu, kids)
    }

    /// At the foot of a folder, as in Safari: its bookmarks, not those of
    /// the folders in it, each in a tab of its own.
    private func addOpenAll(to menu: NSMenu, _ kids: [Bookmark]) {
        let urls = kids.compactMap { $0.isFolder ? nil : $0.url.flatMap(URL.init(string:)) }
        guard urls.count > 1 else {
            return
        }
        let line = NSMenuItem.separator()
        line.tag = Self.foot
        menu.addItem(line)
        let item = NSMenuItem(title: "Open All in New Tabs", action: #selector(openAll(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = urls
        item.tag = Self.foot
        menu.addItem(item)
    }

    @objc private func open(_ item: NSMenuItem) {
        guard let url = item.representedObject as? URL else {
            return
        }
        shown?.openBookmark(url)
    }

    @objc private func openAll(_ item: NSMenuItem) {
        guard let urls = item.representedObject as? [URL], let browser = shown else {
            return
        }
        for url in urls {
            browser.open(url, foreground: false, atEnd: true, from: browser.active, mayWait: true)
        }
    }

    /// SwiftUI's delegate, with the bookmarks put in after its update.
    /// Everything else it answers goes straight to it.
    private final class Relay: NSObject, NSMenuDelegate {
        weak var inner: NSMenuDelegate?
        var after: ((NSMenu) -> Void)?

        func menuNeedsUpdate(_ menu: NSMenu) {
            inner?.menuNeedsUpdate?(menu)
            MainActor.assumeIsolated { after?(menu) }
        }

        /// Only for its own items: the bookmarks aren't SwiftUI's to know.
        func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
            guard item?.tag != BookmarkMenu.mark else {
                return
            }
            inner?.menu?(menu, willHighlight: item)
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (inner?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            inner
        }
    }
}
