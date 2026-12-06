import AppKit
import UniformTypeIdentifiers

// File › Export Notes… (STICKY-NOTES-PLAN.md §8): every note in the window's
// profile, newest edit first, as the Notes list has them.
//
//  - Markdown (.md), the default: a heading per note, where it is, when it
//    was last written, then the note itself with its bold, italics and
//    links kept, each picture where it stands.
//  - JSON (.json), when the name chosen ends in .json: the same notes as
//    data, for another app or a script.
//
// Pictures are copied into a folder beside the file, "<name> pictures",
// and named from the file, so the two travel together. One kind of file
// per save rather than a format menu in the panel: the panel runs in
// another process, and a name changed to follow a menu never reaches its
// field (see BookmarksExport.swift).
//
// Never from a private window, as notes never show there. Not read back:
// there is no Import Notes, as there are no notes in other browsers to
// bring in.

enum NotesExport {
    static let format = "search-notes"
    static let version = 1

    struct Bundle: Codable, Equatable {
        var format = NotesExport.format
        var version = NotesExport.version
        var exported: Date
        var notes: [Note]
    }

    struct Note: Codable, Equatable {
        var scope: PageNote.Scope
        /// The page's address, or the site ("example.com") for a site's note.
        var place: String
        var url: String?
        var title: String
        var text: String
        /// The note with its formatting, as Markdown.
        var markdown: String
        /// Each picture's file, from the exported file's folder.
        var pictures: [String]
        var created: Date
        var edited: Date
    }

    /// The folder beside `file` the pictures go in.
    static func picturesFolder(for file: URL) -> URL {
        file.deletingLastPathComponent()
            .appendingPathComponent("\(file.deletingPathExtension().lastPathComponent) pictures", isDirectory: true)
    }

    /// The note's text with its formatting as Markdown: bold, italics,
    /// links, and each picture where it stands, `picture(id)` naming its
    /// file (nil leaves it out).
    static func markdown(_ note: PageNote, picture: (UUID) -> String?) -> String {
        let pictures = note.pictures
        guard let rich = note.rich,
              let text = NSAttributedString(rtf: rich, documentAttributes: nil) else {
            let words = note.text
            let tail = pictures.compactMap(picture).map { "![](\(escapedPath($0)))" }
            return ([words] + tail).filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        var out = ""
        var next = 0
        let whole = NSRange(location: 0, length: text.length)
        text.enumerateAttributes(in: whole) { attributes, range, _ in
            var run = (text.string as NSString).substring(with: range)
            // Pictures: each marker in the run, in order.
            if run.contains(NoteRich.marker) || run.contains(NoteRich.object) {
                var made = ""
                for character in run {
                    let one = String(character)
                    if one == NoteRich.marker || one == NoteRich.object {
                        if next < pictures.count, let name = picture(pictures[next]) {
                            made += "![](\(escapedPath(name)))"
                        }
                        next += 1
                    } else {
                        made += one
                    }
                }
                out += made
                return
            }
            let link = (attributes[.link] as? URL)?.absoluteString ?? (attributes[.link] as? String)
            let traits = (attributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
            let bold = traits.contains(.boldFontMask)
            let italic = traits.contains(.italicFontMask)
            if bold || italic || link != nil {
                // Marks go round the words, never round the spaces or line
                // breaks at either end, which Markdown wouldn't read.
                let lead = String(run.prefix { $0.isWhitespace })
                let rest = run.dropFirst(lead.count)
                let trail = String(rest.reversed().prefix { $0.isWhitespace }.reversed())
                var words = String(rest.dropLast(trail.count))
                if !words.isEmpty {
                    if italic { words = "*\(words)*" }
                    if bold { words = "**\(words)**" }
                    if let link { words = "[\(words)](\(link))" }
                }
                run = lead + words + trail
            }
            out += run
        }
        // A picture the text has lost its place for still goes in, at the end.
        if next < pictures.count {
            let tail = pictures[next...].compactMap(picture).map { "![](\(escapedPath($0)))" }
            if !tail.isEmpty { out += "\n\n" + tail.joined(separator: "\n\n") }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A path Markdown reads with its spaces in it.
    private static func escapedPath(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    }

    /// Where the note is, in words: its page's address, or "Every page on
    /// example.com".
    static func place(of note: PageNote) -> String {
        note.scope == .site ? note.key : (note.url ?? note.key)
    }

    /// The Markdown file: a heading per note.
    static func markdownFile(_ notes: [PageNote], exported: Date, picture: (UUID) -> String?) -> String {
        let when: (Date) -> String = { $0.formatted(date: .long, time: .shortened) }
        var lines = ["# Search Notes", "",
                     "\(notes.count == 1 ? "1 note" : "\(notes.count.formatted()) notes"), exported \(when(exported)).", ""]
        for note in notes {
            let title = note.scope == .site ? note.key : (note.title.isEmpty ? place(of: note) : note.title)
            lines.append("## \(title)")
            lines.append("")
            if note.scope == .site {
                lines.append("Every page on \(note.key) · edited \(when(note.edited))")
            } else {
                lines.append("<\(place(of: note))> · edited \(when(note.edited))")
            }
            lines.append("")
            let body = markdown(note, picture: picture)
            if !body.isEmpty {
                lines.append(body)
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func bundle(_ notes: [PageNote], exported: Date, picture: (UUID) -> String?) -> Bundle {
        Bundle(exported: exported, notes: notes.map { note in
            Note(scope: note.scope, place: place(of: note), url: note.url, title: note.title, text: note.text,
                 markdown: markdown(note, picture: picture), pictures: note.pictures.compactMap(picture),
                 created: note.created, edited: note.edited)
        })
    }

    static func json(_ bundle: Bundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(bundle)
    }
}

extension Browser {
    /// File › Export Notes…, Bookmarks › Export Notes…, the Notes page's foot.
    func exportNotes() {
        guard prefs.stickyNotes, !privateWindow else { return }
        let profiles = Profiles.shared
        let profile = profiles.profile(profileID)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.directoryURL = downloadsFolder
        let markdown = UTType(filenameExtension: "md") ?? .plainText
        panel.allowedContentTypes = [markdown, .json]
        panel.allowsOtherFileTypes = false
        panel.nameFieldStringValue = Browser.notesFileName(profile, several: profiles.several)
        panel.message = (profiles.several ? "\(profile.name)'s notes" : "Your notes")
            + " as Markdown (.md). End the name in .json for a file another app can read."
        let id = profileID
        let save: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .OK, let file = panel.url, let self else { return }
            self.announce(self.exportNotes(id, to: file), file: file)
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: save) } else { save(panel.runModal()) }
    }

    static func notesFileName(_ profile: Profile, several: Bool) -> String {
        several ? "Search Notes (\(profile.name)).md" : "Search Notes.md"
    }

    /// Writes the profile's notes to the file, Markdown unless it ends in
    /// .json, their pictures beside it. Says what it wrote.
    @discardableResult
    func exportNotes(_ profile: UUID, to file: URL, at now: Date = Date()) -> String {
        let store = StickyNotes.of(profile)
        let notes = store.listed()
        let folder = NotesExport.picturesFolder(for: file)
        let manager = FileManager.default
        var copied: [UUID: String] = [:]
        let wanted = notes.flatMap(\.pictures)
        if !wanted.isEmpty {
            try? manager.removeItem(at: folder)
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
            for id in wanted where copied[id] == nil {
                guard let from = store.pictures.file(id) else { continue }
                let name = "\(copied.count + 1).\(from.pathExtension)"
                if (try? manager.copyItem(at: from, to: folder.appendingPathComponent(name))) != nil {
                    copied[id] = "\(folder.lastPathComponent)/\(name)"
                }
            }
        }
        let picture: (UUID) -> String? = { copied[$0] }
        do {
            let data: Data
            if file.pathExtension.lowercased() == "json" {
                data = try NotesExport.json(NotesExport.bundle(notes, exported: now, picture: picture))
            } else {
                data = Data(NotesExport.markdownFile(notes, exported: now, picture: picture).utf8)
            }
            try data.write(to: file, options: .atomic)
        } catch {
            return "Couldn't save the notes: \(error.localizedDescription)"
        }
        return notes.count == 1 ? "1 note exported" : "\(notes.count.formatted()) notes exported"
    }
}
