import AppKit
import Foundation
import UniformTypeIdentifiers

// File › Export History…, and the Export… beside Clear… in Settings and in
// History's foot: a profile's history saved as the history file Safari's
// File › Export Browsing Data holds. It is also the file Bring Things
// Over › File… reads back (ImportFile.history), so what goes out can come
// in again.
//
// One entry per page, as the History window lists them: its address, its
// title, how often it was visited and when it was last seen. Every space
// of the profile goes into the one file — the spaces signed in together
// first, then each signed-out space's own — with a page seen in two of
// them kept once, at its latest visit and its largest count, the same rule
// ImportFile follows when the file comes back in.
//
// Nothing secret is in it: addresses and titles, no cookies, no sign-ins,
// no page contents.

enum HistoryExport {
    /// What the file says it is. ImportFile looks for this to tell a
    /// history file from any other JSON one.
    static let dataType = "history"
    static let version = 1

    struct Document: Codable, Equatable {
        var metadata: Metadata
        var history: [Entry]
    }

    struct Metadata: Codable, Equatable {
        var dataType: String = HistoryExport.dataType
        var version: Int = HistoryExport.version

        enum CodingKeys: String, CodingKey {
            case dataType = "data_type"
            case version
        }
    }

    struct Entry: Codable, Equatable {
        var url: String
        var title: String
        var visitsCount: Int
        var timeUsec: Int64

        enum CodingKeys: String, CodingKey {
            case url, title
            case visitsCount = "visits_count"
            case timeUsec = "time_usec"
        }
    }

    /// Every page once, newest first. A page two histories both know keeps
    /// its latest visit and its largest count: the same rule ImportFile
    /// uses when the file comes back in.
    @MainActor
    static func entries(_ histories: [History]) -> [Entry] {
        var byKey: [String: Entry] = [:]
        for history in histories {
            for trace in history.everything() {
                let entry = Entry(url: trace.url.absoluteString, title: trace.title,
                                  visitsCount: trace.count, timeUsec: microseconds(trace.last))
                guard let old = byKey[trace.key] else {
                    byKey[trace.key] = entry
                    continue
                }
                var merged = old
                merged.visitsCount = max(old.visitsCount, entry.visitsCount)
                if entry.timeUsec >= old.timeUsec {
                    merged.timeUsec = entry.timeUsec
                    merged.url = entry.url
                    if !entry.title.isEmpty { merged.title = entry.title }
                }
                byKey[trace.key] = merged
            }
        }
        return byKey.values.sorted { $0.timeUsec > $1.timeUsec }
    }

    /// The file's bytes: readable as it stands, and with its keys in one
    /// order, so two exports of one history read the same.
    @MainActor
    static func data(_ histories: [History]) throws -> Data {
        let document = Document(metadata: Metadata(), history: entries(histories))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    /// Writes the file, and says how many pages it holds.
    @MainActor
    @discardableResult
    static func write(_ histories: [History], to file: URL) throws -> Int {
        let pages = entries(histories)
        let document = Document(metadata: Metadata(), history: pages)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(document).write(to: file, options: .atomic)
        return pages.count
    }

    /// Safari's history file counts microseconds since 1970.
    nonisolated static func microseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000_000).rounded())
    }
}

extension Browser {
    /// File › Export History…: the window's profile's history, as a file
    /// Safari's export would hold and Bring Things Over reads back.
    func exportHistory() {
        let profiles = Profiles.shared
        let profile = profiles.profile(profileID)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.directoryURL = downloadsFolder
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = Browser.historyFileName(profile, several: profiles.several)
        panel.message = profiles.several
            ? "\(profile.name)'s history as a history file (.json): every page, and when you last saw it. Bring Things Over › File… reads it back."
            : "Your history as a history file (.json): every page, and when you last saw it. Bring Things Over › File… reads it back."
        let id = profileID
        let save: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .OK, let file = panel.url, let self else { return }
            self.announce(self.exportHistory(id, to: file), file: file)
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: save) } else { save(panel.runModal()) }
    }

    /// The file's name: the profile's in it once there are several, so each
    /// profile's history can sit beside the others'.
    static func historyFileName(_ profile: Profile, several: Bool) -> String {
        several ? "Search History (\(profile.name)).json" : "Search History.json"
    }

    /// Writes the profile's history to the file. Says what it wrote.
    @discardableResult
    func exportHistory(_ profile: UUID, to file: URL) -> String {
        do {
            let count = try HistoryExport.write(Spaces.histories(of: profile), to: file)
            return count == 1 ? "1 page exported" : "\(count.formatted()) pages exported"
        } catch {
            return "Couldn't save the history: \(error.localizedDescription)"
        }
    }
}
