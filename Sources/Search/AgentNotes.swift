import Foundation
import AppKit

// set_note: a coding agent leaves a sticky note (StickyNotes.swift) on a page
// or on a whole site, through search-mcp, once the person has let it in
// (AgentControl.swift). Written to the profile of the window the agent works
// in, never in a private window, only while Use Sticky Notes is on. Plain
// text: the note there is replaced, unless it has formatting or pictures,
// which plain text would lose: then the words go at its end. An empty note
// is refused, not taken as a delete; so is one longer than a note holds.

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
    static func set(_ request: [String: Any], in browser: Browser) throws -> [String: Any] {
        guard browser.prefs.stickyNotes else {
            throw AgentRefusal(code: "notes_off", message: "Sticky Notes are off in Search",
                               hint: "Ask the person to turn on Settings › Browsing › Use Sticky Notes.")
        }
        guard !browser.privateWindow else {
            throw AgentRefusal(code: "private", message: "Notes are never kept in a private window")
        }
        let given = request["url"] as? String ?? ""
        guard let (url, scope, key) = AgentRules.notePlace(given) else {
            throw AgentRefusal(code: "refused_address", message: "A note can't go on “\(given)”",
                               hint: "Give an http or https page, or a site by its domain alone, such as example.com. "
                                   + "Search's own pages, files and other schemes have no notes.")
        }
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
            "chars": written.text.count,
        ]
        if done == "appended" {
            answer["why"] = "The note there has formatting or pictures, kept: your words were added at its end."
        }
        return answer
    }
}
