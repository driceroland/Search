import AppKit
import Foundation

// What you have kept. Downloads work already; this is only the memory of them,
// so a file you fetched an hour ago is one click from the Finder rather than a
// hunt through a folder.

struct Keep: Codable, Identifiable, Equatable {
    var name: String
    var from: String
    var path: String
    var date: Date
    /// Where the file came from, for Copy Address. Nil for a file listed
    /// before this was noted, one from inside its page or from a private tab,
    /// and one whose address went with the history.
    var address: String?

    var id: String {
        path
    }

    var url: URL {
        URL(fileURLWithPath: path)
    }
    var stillThere: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    /// What the row carries when dragged out of the list (idea 566): the
    /// file itself, as a Finder file's drag does, so a page takes it as an
    /// upload and another app as the file. None once it has gone from where
    /// it was saved.
    var dragged: NSItemProvider? {
        guard stillThere else {
            return nil
        }
        let provider = NSItemProvider(object: url as NSURL)
        provider.suggestedName = name
        return provider
    }

    /// The address as another app can fetch it. A blob: or data: one means
    /// nothing outside its page, and a data: one is the whole file again. A
    /// password in the address goes in neither the list's file nor the
    /// clipboard.
    static func address(of url: URL?) -> String? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        parts.user = nil
        parts.password = nil
        return parts.string
    }
}

extension Shared {
    /// A profile's history cleared or the profile deleted: where its files
    /// came from goes too, from its list and from what is still coming in.
    @MainActor static func forgetDownloadAddresses(of profile: UUID) {
        Loot.of(profile).forgetAddresses()
        fetches.entries.filter { $0.profile == profile }.forEach { $0.addressForgotten = true }
    }

    /// History cleared from `cutoff` on (#1835): the addresses of the files
    /// fetched since then, and of the ones still coming in that began since.
    @MainActor static func forgetDownloadAddresses(of profile: UUID, since cutoff: Date) {
        Loot.of(profile).forgetAddresses(since: cutoff)
        fetches.entries.filter { $0.profile == profile && $0.began >= cutoff }.forEach { $0.addressForgotten = true }
    }
}

@MainActor
final class Loot: ObservableObject {
    @Published private(set) var kept: [Keep] = []
    private let file: URL
    /// Written to disk: not the list of a profile deleted this run, which a
    /// download of its still finishing would otherwise bring back.
    let persists: Bool

    init(file: URL, persists: Bool = true) {
        self.file = file
        self.persists = persists
        if persists {
            load()
        }
    }

    // MARK: - each profile's

    private static var made: [UUID: Loot] = [:]
    /// Profiles deleted this run (ids are never used again).
    private static var gone: Set<UUID> = []

    static func wasDeleted(_ profile: UUID) -> Bool {
        gone.contains(profile)
    }

    /// downloads.json for Personal, one of its own for each other profile,
    /// as history is (see Profiles.history).
    private static func file(of profile: UUID) -> URL {
        Store.file(profile == Profile.personalID ? "downloads.json" : "downloads-\(profile.uuidString).json")
    }

    static func of(_ profile: UUID) -> Loot {
        if let loot = made[profile] {
            return loot
        }
        let loot = Loot(file: file(of: profile), persists: !gone.contains(profile))
        made[profile] = loot
        return loot
    }

    /// A profile deleted: its list's file gone, opened this run or not.
    static func forget(profile: UUID) {
        gone.insert(profile)
        made.removeValue(forKey: profile)
        Disk.remove(file(of: profile))
    }

    func add(_ keep: Keep) {
        kept.removeAll { $0.path == keep.path }
        kept.insert(keep, at: 0)
        // Fifty is more than anybody scrolls back through.
        if kept.count > 50 {
            kept.removeLast(kept.count - 50)
        }
        save()
    }

    func forget(_ keep: Keep) {
        kept.removeAll { $0.id == keep.id }
        save()
    }

    /// Only the list is emptied. Files you asked for are yours, and deleting
    /// them is the Finder's business, not a browser's.
    func forgetAll() {
        kept = []
        save()
    }

    /// History cleared: the addresses are a list of where you have been, and
    /// can carry a signed link. The files stay listed.
    func forgetAddresses() {
        guard kept.contains(where: { $0.address != nil }) else {
            return
        }
        for index in kept.indices {
            kept[index].address = nil
        }
        save()
    }

    /// The same, for the files fetched at or after `cutoff` only.
    func forgetAddresses(since cutoff: Date) {
        guard kept.contains(where: { $0.address != nil && $0.date >= cutoff }) else {
            return
        }
        for index in kept.indices where kept[index].date >= cutoff {
            kept[index].address = nil
        }
        save()
    }

    func reveal(_ keep: Keep) {
        NSWorkspace.shared.activateFileViewerSelecting([keep.url])
    }

    func open(_ keep: Keep) {
        NSWorkspace.shared.open(keep.url)
    }

    private func load() {
        guard let data = try? Data(contentsOf: file),
              let list = try? JSONDecoder().decode([Keep].self, from: data)
        else {
            return
        }
        kept = list
    }

    private func save() {
        guard persists else {
            return
        }
        let snapshot = kept
        // One after another, the newest last (see Disk).
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
    }
}
