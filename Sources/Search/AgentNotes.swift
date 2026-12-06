import Foundation
import AppKit

// set_note, get_note and delete_note: a coding agent's sticky notes
// (StickyNotes.swift), on a page or on a whole site, through search-mcp, once
// the person has let it in (AgentControl.swift). In the profile of the window
// the agent works in, never in a private window, only while Use Sticky Notes
// is on.
//
// set_note writes plain text: the note there is replaced, unless it has
// formatting or pictures, which plain text would lose: then the words go at
// its end. An empty note is refused, not taken as a delete; so is one longer
// than a note holds. search_notes finds notes by the words in them or in
// their address, as the Notes page's search does. get_note reads, as plain text: a page's address gives
// both notes that show on it, its own and its site's. delete_note deletes
// the one note there, as the sticky's delete does (kept as a mark for sync).

extension AgentRules {
    /// Where set_note puts a note, from what the agent gave. A domain alone
    /// (example.com, www.example.com, https://example.com/) is the site's
    /// note, on every page of it; any other address is that page's note.
    /// Only the web, as open_tab: nil for Search's own pages, files,
    /// mailto: and the rest, or anything a note can't be on.
    static func notePlace(_ text: String) -> (url: URL, scope: PageNote.Scope, key: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var given = trimmed
        if !trimmed.contains("://") {
            // A host, or host:port, and maybe a path. A colon anywhere else
            // before the path is some other scheme (mailto:, search:).
            let head = trimmed.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
            if let colon = head.firstIndex(of: ":") {
                let port = head[head.index(after: colon)...]
                guard !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            }
            given = "https://" + trimmed
        }
        guard let url = address(given), StickyNotes.isWeb(url) else { return nil }
        // No path and no query: the site. A #fragment never makes a page.
        let path = url.path(percentEncoded: true)
        let scope: PageNote.Scope = (path.isEmpty || path == "/") && url.query == nil ? .site : .page
        guard let key = StickyNotes.key(scope, for: url) else { return nil }
        return (url, scope, key)
    }
}

@MainActor
enum AgentNotes {
    /// The note written, and what was done: created, replaced, appended
    /// (the note there had formatting or pictures) or unchanged.
    /// Where the request's url puts a note, once notes may be used here at
    /// all: the setting on, never a private window.
    private static func place(_ request: [String: Any], in browser: Browser) throws
        -> (url: URL, scope: PageNote.Scope, key: String) {
        try usable(browser)
        let given = request["url"] as? String ?? ""
        guard let place = AgentRules.notePlace(given) else {
            throw AgentRefusal(code: "refused_address", message: "A note can't go on “\(given)”",
                               hint: "Give an http or https page, or a site by its domain alone, such as example.com. "
                                   + "Search's own pages, files and other schemes have no notes.")
        }
        return place
    }

    /// Notes may be used here: the setting on, never a private window.
    private static func usable(_ browser: Browser) throws {
        guard browser.prefs.stickyNotes else {
            throw AgentRefusal(code: "notes_off", message: "Sticky Notes are off in Search",
                               hint: "Ask the person to turn on Settings › Browsing › Use Sticky Notes.")
        }
        guard !browser.privateWindow else {
            throw AgentRefusal(code: "private", message: "Notes are never kept in a private window")
        }
    }

    /// The most notes search_notes gives back, and the most of each one's
    /// words: get_note gives a note whole.
    static let mostFound = 100
    static let shownChars = 500

    /// The profile's notes that have every word asked for in their text,
    /// title, address or key, as the Notes page's search finds them, newest
    /// edit first. No words: all of them. Each note's words cut short past
    /// shownChars, said so.
    static func search(_ request: [String: Any], in browser: Browser) throws -> [String: Any] {
        try usable(browser)
        let words = (request["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var scope: PageNote.Scope?
        if let given = request["scope"] as? String, !given.isEmpty {
            guard let named = PageNote.Scope(rawValue: given) else {
                throw AgentRefusal(code: "bad_request", message: "scope is page or site")
            }
            scope = named
        }
        let most = max(1, min(request["limit"] as? Int ?? 20, mostFound))
        let found = browser.stickyNotes.listed(matching: words, scope: scope)
        let notes: [Any] = found.prefix(most).map { note in
            var out = described(note) as? [String: Any] ?? [:]
            out["scope"] = note.scope.rawValue
            if note.text.count > shownChars {
                out["text"] = String(note.text.prefix(shownChars))
                out["cut"] = note.text.count
            }
            return out
        }
        var answer: [String: Any] = ["found": found.count, "notes": notes,
                                     "profile": Profiles.shared.profile(browser.profileID).name]
        if found.count > most { answer["more"] = "\(found.count - most) more: a larger limit, or more words" }
        return answer
    }

    /// Where the person sees a note, to hand them: the address it was left
    /// on, a page's own or the page of the site it was written on (port and
    /// all), else the site itself. Opened in Search, the sticky is there.
    static func link(_ note: PageNote) -> String {
        if let url = note.url, let parsed = URL(string: url), StickyNotes.isWeb(parsed) { return url }
        return "https://\(note.key)/"
    }

    /// A note as an agent is given it: its words, never its pictures.
    private static func described(_ note: PageNote?) -> Any {
        guard let note else { return NSNull() }
        var out: [String: Any] = [
            "key": note.key, "text": note.text, "title": note.title, "link": link(note),
            "edited": ISO8601DateFormatter().string(from: note.edited),
        ]
        if let url = note.url { out["url"] = url }
        if note.rich != nil { out["formatted"] = true }
        if !note.pictures.isEmpty { out["pictures"] = note.pictures.count }
        return out
    }

    /// The notes there: a site's, or a page's own and its site's.
    static func get(_ request: [String: Any], in browser: Browser) throws -> [String: Any] {
        let (url, scope, _) = try place(request, in: browser)
        let notes = browser.stickyNotes
        var answer: [String: Any] = ["site": described(notes.note(.site, for: url))]
        if scope == .page { answer["page"] = described(notes.note(.page, for: url)) }
        answer["profile"] = Profiles.shared.profile(browser.profileID).name
        return answer
    }

    /// The note there deleted: a site's for a domain, a page's own for a
    /// page's address (its site's stays). Kept as a mark, as the sticky's
    /// delete keeps it, so the delete travels with sync.
    static func delete(_ request: [String: Any], in browser: Browser) throws -> [String: Any] {
        let (url, scope, key) = try place(request, in: browser)
        let notes = browser.stickyNotes
        var answer: [String: Any] = ["scope": scope.rawValue, "key": key,
                                     "profile": Profiles.shared.profile(browser.profileID).name]
        guard let note = notes.note(scope, for: url) else {
            answer["deleted"] = false
            answer["why"] = "No \(scope.rawValue) note there"
            return answer
        }
        notes.delete(note.id)
        answer["deleted"] = true
        answer["was"] = note.text
        if !note.pictures.isEmpty { answer["pictures"] = note.pictures.count }
        return answer
    }

    static func set(_ request: [String: Any], in browser: Browser) throws -> [String: Any] {
        let (url, scope, key) = try place(request, in: browser)
        let text = request["note"] as? String ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AgentRefusal(code: "empty_note", message: "set_note needs the note's text; it doesn't clear a note",
                               hint: "A note is deleted in Search, by the person.")
        }
        let longest = StickyNotes.longest
        guard text.count <= longest else {
            throw AgentRefusal(code: "too_long", message: "The note is \(text.count.formatted()) characters; a note holds at most \(longest.formatted())",
                               hint: "Shorten it and call again. Nothing was written.")
        }
        let notes = browser.stickyNotes
        let before = notes.note(scope, for: url)
        let title = scope == .page ? (browser.tabs.first { !$0.shy && $0.address.flatMap(StickyNotes.pageKey) == key })
            .map(Browser.ownTitle(of:)) ?? "" : ""
        let done: String
        let written: PageNote?
        if let before, before.rich != nil || !before.pictures.isEmpty {
            // Plain text would lose its formatting and pictures: the words
            // go at its end, on a line of their own.
            let joined = NSMutableAttributedString(attributedString: NoteRich.shown(before, pictures: notes.pictures))
            joined.append(NSAttributedString(string: "\n" + text, attributes: NoteRich.base))
            let kept = NoteRich.stored(joined)
            guard kept.text.count <= longest else {
                throw AgentRefusal(code: "too_long",
                                   message: "The note there has formatting or pictures, so this would be added at its end: "
                                       + "together \(kept.text.count.formatted()) characters, over the \(longest.formatted()) a note holds",
                                   hint: "Shorten it, or ask the person to make room. Nothing was written.")
            }
            written = notes.set(scope, for: url, title: title, text: kept.text, rich: kept.rich, images: kept.images)
            done = "appended"
        } else {
            written = notes.set(scope, for: url, title: title, text: text)
            done = before == nil ? "created" : before?.text == text ? "unchanged" : "replaced"
        }
        guard let written else {
            throw AgentRefusal(code: "not_written", message: "Search couldn't keep the note")
        }
        var answer: [String: Any] = [
            "note": done, "scope": scope.rawValue, "key": key,
            "shows": scope == .site ? "on every page of \(key)" : "on \(written.url ?? url.absoluteString)",
            "profile": Profiles.shared.profile(browser.profileID).name,
            "chars": written.text.count, "link": link(written),
        ]
        if done == "appended" {
            answer["why"] = "The note there has formatting or pictures, kept: your words were added at its end."
        }
        return answer
    }
}
