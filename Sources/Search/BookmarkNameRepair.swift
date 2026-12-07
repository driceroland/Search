import Foundation

// Names lost in 1.0.25 and 1.0.26 (#2175): opening the list under the
// bookmark button, or the Bookmarks page, saved an empty name over every
// bookmark it showed. The cause is fixed (BookmarkOutline's row); this gives
// the names back, once, at launch.
//
// A page bookmark with no name takes the last title its exact page was seen
// with in the history of its own profile (any of the profile's histories,
// a signed-out space's included; the newest wins). One the history never
// saw with a title stays as it is: the list reads it as its address, the bar
// shows its icon (Bookmark.label, Bookmark.unnamed). A bookmark with a name,
// and a folder, are never touched.
//
// Only a list that stays on this Mac: with the folder sync on (every
// profile's list goes to the other Macs) or with iCloud on (Personal's), a
// launch-time write would be stamped now and could win over a name typed on
// another Mac since this one last fetched (iCloud keeps the whole list as one
// record, latest write wins). Those lists are left as they are.
//
// Once: remembered by `doneKey` when every list has had its turn. Running it
// again does nothing to a list already repaired, and nothing to a name.
@MainActor
enum BookmarkNameRepair {
    static let doneKey = "bookmarks.namesRefilled"

    /// What each unnamed page bookmark gets: by id, only where `title` has one.
    static func names(for roots: [Bookmark], title: (URL) -> String?) -> [Bookmark.ID: String] {
        var out: [Bookmark.ID: String] = [:]
        func walk(_ nodes: [Bookmark]) {
            for node in nodes {
                if node.unnamed, let url = node.address, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                   let name = title(url)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    out[node.id] = name
                }
                walk(node.children ?? [])
            }
        }
        walk(roots)
        return out
    }

    /// The newest title among `histories` for this page.
    static func title(for url: URL, in histories: [History]) -> String? {
        histories.compactMap { $0.lastTitle(for: url) }.max { $0.at < $1.at }?.title
    }

    /// Whether a profile's list leaves this Mac (see above).
    static func syncs(_ profile: UUID, defaults: UserDefaults) -> Bool {
        if let folder = defaults.string(forKey: Sync.folderKey), !folder.isEmpty { return true }
        return profile == Profile.personalID && defaults.bool(forKey: ICloudSync.onKey)
    }

    /// One list, once every history is read. `done` gets how many were named.
    static func repair(_ list: Bookmarks, from histories: [History], done: @escaping (Int) -> Void = { _ in }) {
        var waiting = histories
        func next() {
            guard let history = waiting.popLast() else {
                let names = names(for: list.roots) { title(for: $0, in: histories) }
                done(names.isEmpty ? 0 : list.refill(names))
                return
            }
            history.whenRead { _ in next() }
        }
        next()
    }

    /// At launch: every profile's list that stays here, once.
    static func atLaunch(profiles: [UUID], defaults: UserDefaults = Store.settings,
                         list: (UUID) -> Bookmarks = Profiles.bookmarks,
                         histories: (UUID) -> [History] = Spaces.histories(of:),
                         finished: @escaping () -> Void = {}) {
        guard !defaults.bool(forKey: doneKey) else { return finished() }
        let mine = profiles.filter { !syncs($0, defaults: defaults) }
        var left = mine.count
        guard left > 0 else {
            defaults.set(true, forKey: doneKey)
            return finished()
        }
        for profile in mine {
            repair(list(profile), from: histories(profile)) { _ in
                left -= 1
                guard left == 0 else { return }
                defaults.set(true, forKey: doneKey)
                finished()
            }
        }
    }
}
