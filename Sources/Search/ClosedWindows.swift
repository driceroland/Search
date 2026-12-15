import Foundation

/// A window closed while others stayed open, kept past the run that closed
/// it: History shows it as "Multiple Tabs (N)", and clicking it brings the
/// window back exactly as it was — its own window, its tabs (pins pinned,
/// never duplicated as ordinary tabs, since restoring goes through the same
/// `Browser(record:)` path a quit-time relaunch already uses).
///
/// Before this, a closed window's tabs lived only in `Windows.closed`, an
/// in-memory list for ⇧⌘T: gone for good once the app quit or crashed,
/// with nothing in History to bring it back.
enum ClosedWindows {
    struct Entry: Codable, Identifiable {
        var id: UUID
        var profileID: UUID
        var closedAt: Date
        var tabCount: Int
        var record: WindowRecord
    }

    private static var file: URL { Store.file("closed-windows.json") }
    /// Old entries fall off the end rather than growing the file forever.
    private static let cap = 25

    /// Called where a window actually goes for good (see Windows.retire).
    static func remember(_ record: WindowRecord, profileID: UUID) {
        let tabCount = record.rows.values.reduce(0) { $0 + $1.tabs.count }
        guard tabCount > 0 else { return }
        var entries = all()
        entries.append(Entry(id: record.id, profileID: profileID, closedAt: Date(), tabCount: tabCount, record: record))
        if entries.count > cap { entries.removeFirst(entries.count - cap) }
        write(entries)
    }

    /// Newest first, a profile's own only.
    static func all(profileID: UUID) -> [Entry] {
        all().filter { $0.profileID == profileID }.sorted { $0.closedAt > $1.closedAt }
    }

    /// Brings the entry back as its own window — its tabs, its pins, where
    /// it was — and takes it out of History: ⇧⌘T and a History click would
    /// otherwise both offer the same window back.
    @MainActor
    static func restore(_ id: UUID) {
        var entries = all()
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = entries.remove(at: index)
        write(entries)
        let browser = Browser(record: entry.record)
        Windows.open(browser, frame: entry.record.rect)
    }

    /// A profile deleted: its closed windows go with it.
    static func forget(profileID: UUID) {
        write(all().filter { $0.profileID != profileID })
    }

    private static func all() -> [Entry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let entries = try? JSONDecoder().decode([Entry].self, from: data) { return entries }
        // A file that's there but won't decode isn't the same as no file:
        // set aside, and the newest readable copy brought back in its place
        // (see Session.readIfPresent, the same reasoning).
        let kept = Store.recover(file) { (try? JSONDecoder().decode([Entry].self, from: $0)) != nil }
        return kept.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    private static func write(_ entries: [Entry]) {
        let snapshot = entries
        Disk.write(file, now: true) { try? JSONEncoder().encode(snapshot) }
    }
}
