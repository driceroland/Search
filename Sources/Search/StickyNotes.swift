import Foundation
import AppKit
import SwiftUI

// Sticky Notes: a short note or reminder left on a page, or on a whole site,
// shown as a tiny sticky note in the address field of the tab it belongs to
// (STICKY-NOTES-PLAN.md). Off until Settings › Browsing › Sticky Notes is
// turned on.
//
// Two kinds. A page's note belongs to that page, matched the way History
// matches a page: no #fragment, no name and password in the address. A
// site's note belongs to the whole registrable domain, so www.site.com,
// site.com and shop.site.com share one, and bbc.co.uk is a site where
// co.uk is not. A page can have both.
//
// Only web pages: never Search's own pages, files, data: or a blank tab.
// Never in a private window or a private tab: nothing is shown there and
// nothing can be made there, so no note records that you were somewhere.
//
// Each profile has its own, as it has its own bookmarks: notes.json for
// Personal, notes-<uuid>.json for the others, gone with the profile.
// Clearing history leaves them alone: they are things you wrote, like
// bookmarks. A deleted note stays a while as a tombstone, so a delete can
// travel with sync later; the store never shows one.
//
// Not for usernames or passwords: Settings says so, and so will the sticky.

/// One note, on a page or on a site.
struct PageNote: Codable, Identifiable, Equatable {
    enum Scope: String, Codable { case page, site }

    var id = UUID()
    var scope: Scope
    /// Which page or site it is on: `StickyNotes.pageKey` or `siteKey`.
    var key: String
    /// The address it was left on, to open it again from the Notes list. A
    /// site's note keeps the page it was written on.
    var url: String?
    /// The page's title when it was written, or the site.
    var title: String
    /// The note as plain text: what the list shows and the search reads.
    var text: String
    /// Its formatting, when it has any: RTF, bold, italic, links and lists
    /// only, each picture an object character (U+FFFC) standing in the
    /// order `images` names them. Nil for a note that is plain text.
    var rich: Data? = nil
    /// Its pictures, in order, each kept in the profile's note-images
    /// folder (NoteImages); never the picture itself.
    var images: [UUID]? = nil
    var created: Date
    var edited: Date
    /// Deleted: kept as a mark only, so the delete can sync; never shown.
    var deleted: Bool? = nil

    var isDeleted: Bool { deleted == true }
    var pictures: [UUID] { images ?? [] }
}

@MainActor
final class StickyNotes: ObservableObject {
    /// Every note, deleted ones included, newest edit first.
    @Published private(set) var all: [PageNote] = []

    /// The most a note holds: room for a real note, not a document.
    nonisolated static let longest = 4_000
    /// A deleted note's mark is kept this long, for sync to carry it.
    nonisolated static let tombstoneLasts: TimeInterval = 30 * 86_400

    let file: URL
    /// Its profile deleted: nothing more is written.
    private var retired = false

    init(file name: String) {
        file = Store.file(name)
        let saved = (try? Data(contentsOf: file)).flatMap { try? StickyNotes.decoder.decode([PageNote].self, from: $0) }
        all = StickyNotes.tidied(saved ?? [], now: Date())
        pictures = NoteImages(folder: StickyNotes.imagesFolder(for: name))
        // Pictures no note has any more: gone, once, as the notes are read.
        // Not while running, so an undone delete still finds its pictures.
        pictures.tidy(keeping: Set(all.flatMap(\.pictures)))
    }

    /// The pictures in this profile's notes.
    let pictures: NoteImages

    /// notes.json's pictures in note-images, notes-<uuid>.json's in
    /// note-images-<uuid>.
    nonisolated static func imagesFolder(for file: String) -> String {
        let base = (file as NSString).deletingPathExtension
        return "note-images" + base.dropFirst("notes".count)
    }

    // MARK: - each profile's

    private static var made: [UUID: StickyNotes] = [:]

    static func fileName(of profile: UUID) -> String {
        profile == Profile.personalID ? "notes.json" : "notes-\(profile.uuidString).json"
    }

    static func of(_ profile: UUID) -> StickyNotes {
        if let notes = made[profile] { return notes }
        let notes = StickyNotes(file: fileName(of: profile))
        made[profile] = notes
        return notes
    }

    /// A profile deleted: its notes gone, opened this run or not.
    static func forget(profile: UUID) {
        made.removeValue(forKey: profile)?.retired = true
        Disk.remove(Store.file(fileName(of: profile)))
        let images = Store.file(imagesFolder(for: fileName(of: profile)))
        DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: images) }
    }

    // MARK: - which page, which site

    /// The page's key: as History knows a page, except that www.site.com/a
    /// and site.com/a are one page here, as they are one site. Nil for
    /// anything not a web page (Search's own pages, files, data:, about:blank).
    nonisolated static func pageKey(for url: URL) -> String? {
        guard isWeb(url), let kept = History.kept(url),
              var parts = URLComponents(url: kept, resolvingAgainstBaseURL: false) else { return nil }
        if let host = parts.host?.lowercased(), host.hasPrefix("www."), host.split(separator: ".").count > 2 {
            parts.host = String(host.dropFirst(4))
        }
        return History.identity(for: parts.url ?? kept)
    }

    /// The site's key: the registrable domain, so every subdomain shares
    /// it. An IP address is its own site.
    nonisolated static func siteKey(for url: URL, isSuffix: ((String) -> Bool)? = AtRest.systemSuffix) -> String? {
        guard isWeb(url), let raw = url.host(percentEncoded: false), !raw.isEmpty else { return nil }
        let host = Hosts.ascii(raw).lowercased()
        if Hosts.isAddress(host) { return host }
        let domain = Registrable.domain(of: host, isSuffix: isSuffix)
        return domain.isEmpty ? nil : domain
    }

    nonisolated static func key(_ scope: PageNote.Scope, for url: URL) -> String? {
        scope == .page ? pageKey(for: url) : siteKey(for: url)
    }

    nonisolated static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host() != nil
    }

    // MARK: - reading

    /// The notes on a page: its own, and its site's. Either may be nil.
    func notes(for url: URL) -> (page: PageNote?, site: PageNote?) {
        (note(.page, for: url), note(.site, for: url))
    }

    func note(_ scope: PageNote.Scope, for url: URL) -> PageNote? {
        guard let key = StickyNotes.key(scope, for: url) else { return nil }
        return all.first { $0.scope == scope && $0.key == key && !$0.isDeleted }
    }

    func hasNote(for url: URL) -> Bool {
        let found = notes(for: url)
        return found.page != nil || found.site != nil
    }

    /// What the Notes list shows: newest edit first, and with words typed,
    /// those that have all of them in their text, title or address.
    func listed(matching hunt: String = "", scope: PageNote.Scope? = nil) -> [PageNote] {
        let words = hunt.lowercased().split(whereSeparator: \.isWhitespace)
        return all.filter { note in
            guard !note.isDeleted, scope == nil || note.scope == scope else { return false }
            let text = [note.text, note.title, note.url ?? "", note.key].joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var count: Int { all.lazy.filter { !$0.isDeleted }.count }

    // MARK: - changing it

    /// Writes the note on this page or site: made if there is none, changed
    /// if there is. Text that is only spaces, and no picture, deletes it.
    /// Nil when the address can't carry a note. `rich` and `images` as
    /// NoteRich.stored gives them; left out, the note is plain text.
    @discardableResult
    func set(_ scope: PageNote.Scope, for url: URL, title: String, text: String,
             rich: Data? = nil, images: [UUID] = [], at now: Date = Date()) -> PageNote? {
        guard !retired, let key = StickyNotes.key(scope, for: url) else { return nil }
        let trimmed = String(text.prefix(StickyNotes.longest))
        // Cut short, its formatting would no longer match it: plain.
        let rich = trimmed.count < text.count ? nil : rich
        let images = Array(images.prefix(NoteImages.most))
        let index = all.firstIndex { $0.scope == scope && $0.key == key && !$0.isDeleted }
        if trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, images.isEmpty {
            if let index { delete(all[index].id, at: now) }
            return nil
        }
        let address = History.kept(url)?.absoluteString ?? url.absoluteString
        var note: PageNote
        if let index {
            note = all[index]
            guard note.text != trimmed || note.rich != rich || note.pictures != images else { return note }
            note.text = trimmed
            note.rich = rich
            note.images = images.isEmpty ? nil : images
            note.edited = now
            all.remove(at: index)
        } else {
            let shown = scope == .site ? key : (title.isEmpty ? Address.withoutWWW(Address.editable(url)) : title)
            note = PageNote(scope: scope, key: key, url: address, title: shown, text: trimmed,
                            rich: rich, images: images.isEmpty ? nil : images, created: now, edited: now)
            // A deleted mark for the same place is replaced, not kept beside it.
            all.removeAll { $0.scope == scope && $0.key == key }
        }
        all.insert(note, at: 0)
        save()
        return note
    }

    /// Deleted: gone from everywhere it shows, its mark kept for sync.
    func delete(_ id: PageNote.ID, at now: Date = Date()) {
        guard let index = all.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        var note = all.remove(at: index)
        note.deleted = true
        note.text = ""
        note.rich = nil
        note.images = nil
        note.edited = now
        all.insert(note, at: 0)
        save()
    }

    /// Undo of a delete: the note as it was.
    func restore(_ note: PageNote) {
        guard !retired else { return }
        all.removeAll { $0.id == note.id || ($0.scope == note.scope && $0.key == note.key) }
        var back = note
        back.deleted = nil
        all.insert(back, at: 0)
        all.sort { $0.edited > $1.edited }
        save()
    }

    /// Settings › Delete All Notes…
    func deleteAll(at now: Date = Date()) {
        let live = all.filter { !$0.isDeleted }
        guard !live.isEmpty else { return }
        all = all.map { note in
            guard !note.isDeleted else { return note }
            var gone = note
            gone.deleted = true
            gone.text = ""
            gone.rich = nil
            gone.images = nil
            gone.edited = now
            return gone
        }
        save()
    }

    /// Newest edit first, the same order on every Mac (ties by id);
    /// deleted marks past their month dropped.
    nonisolated static func tidied(_ list: [PageNote], now: Date) -> [PageNote] {
        let since = now.addingTimeInterval(-tombstoneLasts)
        return list.filter { !$0.isDeleted || $0.edited >= since }.sorted(by: newerFirst)
    }

    nonisolated static func newerFirst(_ a: PageNote, _ b: PageNote) -> Bool {
        a.edited != b.edited ? a.edited > b.edited : a.id.uuidString > b.id.uuidString
    }

    // MARK: - sync

    /// Posted when the notes change here, for sync to send them.
    static let changed = Notification.Name("StickyNotes.changed")

    /// Where a note is: one note per page and per site, whichever device
    /// wrote it.
    nonisolated static func place(_ note: PageNote) -> String { "\(note.scope.rawValue):\(note.key)" }

    /// Two devices' notes as one: for each page and each site, the newest
    /// edit, a delete mark included, so a delete travels and an edit made
    /// after it brings the note back. The same answer whatever the order.
    nonisolated static func merged(_ lists: [[PageNote]], now: Date = Date()) -> [PageNote] {
        var by: [String: PageNote] = [:]
        for note in lists.joined() {
            let at = place(note)
            if let held = by[at], !newerFirst(note, held) { continue }
            by[at] = note
        }
        return tidied(Array(by.values), now: now)
    }

    /// Notes from another device, merged in: what is newer there taken,
    /// what is newer here kept. True when anything here changed.
    @discardableResult
    func adopt(_ theirs: [PageNote], now: Date = Date()) -> Bool {
        guard !retired else { return false }
        let merged = StickyNotes.merged([all, theirs], now: now)
        guard merged != all else { return false }
        all = merged
        save(announce: false)
        return true
    }

    /// The notes the folder sync agreed on (Sync.swift), taken as they are:
    /// one this Mac has that they don't was deleted on another Mac, and is
    /// marked deleted here too. True when anything here changed.
    @discardableResult
    func take(synced notes: [PageNote], now: Date = Date()) -> Bool {
        guard !retired else { return false }
        let places = Set(notes.map(StickyNotes.place))
        var out = notes.filter { !$0.isDeleted }
        for note in all where !places.contains(StickyNotes.place(note)) {
            if note.isDeleted { out.append(note); continue }
            var gone = note
            gone.deleted = true
            gone.text = ""
            gone.rich = nil
            gone.images = nil
            gone.edited = now
            out.append(gone)
        }
        let tidy = StickyNotes.tidied(out, now: now)
        guard tidy != all else { return false }
        all = tidy
        save(announce: false)
        return true
    }

    private func save(announce: Bool = true) {
        guard !retired else { return }
        all = StickyNotes.tidied(all, now: Date())
        let snapshot = all
        Disk.write(file) { try? StickyNotes.encoder.encode(snapshot) }
        if announce { NotificationCenter.default.post(name: StickyNotes.changed, object: self) }
    }

    nonisolated private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    nonisolated private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

extension Browser {
    /// This window's profile's.
    var stickyNotes: StickyNotes { StickyNotes.of(profileID) }

    /// Whether notes show at all for this tab: the setting on, and never in
    /// a private window or a private tab. Every place notes appear asks this.
    func notesShow(for tab: Tab?) -> Bool {
        guard prefs.stickyNotes, !privateWindow else { return false }
        return !(tab?.shy ?? false)
    }
}

// MARK: - Settings

/// Under Use Sticky Notes, always: what notes are not for.
struct StickyNotesWarning: View {
    static let text = "Do not use this feature for storing usernames &/or passwords. It's just for informational notes & reminders."

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.unsafe)
                Text(StickyNotesWarning.text)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Under the warning, while notes are on and there are some: how many, and
/// a way to delete them all.
struct StickyNotesFoot: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var notes: StickyNotes

    var body: some View {
        if prefs.stickyNotes, notes.count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                Rule()
                Line("Notes in this profile", notes.count == 1 ? "1 note" : "\(notes.count.formatted()) notes") {
                    Pill("Delete All Notes…") { confirm() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private func confirm() {
        let alert = NSAlert()
        alert.messageText = notes.count == 1 ? "Delete your note?" : "Delete all \(notes.count.formatted()) notes?"
        alert.informativeText = "Every note on a page or a site in this profile goes. This can't be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { notes.deleteAll() }
    }
}
