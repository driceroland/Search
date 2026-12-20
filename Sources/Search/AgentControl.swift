import AppKit
import OSLog
import WebKit

// A coding agent on this Mac — Claude Code, Codex — using the window you
// already have open, when you let it.
//
// Off unless switched on in Settings › About › Developer, and the switch
// leaves a mark in the keychain as the bench's does (SwitchMark): a setting
// some other program wrote is put back to off at launch. On, Search listens
// on a Unix socket, Agent/agent.sock in its own folder: the folder 0700 and
// this user's, the socket 0600, and the other end checked for the same uid
// before a byte is read. Never on the network. `search-mcp` at the root of
// the repository is the client an agent runs.
//
// Each connection asks first. Its first line says who it is, and the window
// shows "<name> wants to use Search" with Allow and Don't Allow; nothing
// else it sends is looked at until you answer, and only a mouse click in
// that window answers. Allowed, it lasts as long as that connection does,
// or until Stop (in the column's foot or the strip, on the row of the tab
// it works in, and File › Stop Agent — never over the page, AgentBanner),
// or its window closes, or it asks nothing for five minutes. The next connection asks again, unless
// you ticked "Always allow" for it: then it is let in without asking while
// the program that started it still passes the code signature remembered,
// and it gives the same name (AgentTrust) — still with Stop, "allowed
// automatically". Several agents at once, each with its own question, its
// own tabs, its own Stop and its own five minutes; but one question at a
// time: the next one waits until the one up is answered. Don't Allow
// refuses that one alone, and the next one waiting is asked; Don't Allow
// All refuses every one waiting too. After Don't Allow, Stop, or a
// question left unanswered, nobody new connects for a few seconds, so a
// client can't bury you in questions; the ones already waiting are still
// asked, each in turn. One agent never sees
// or touches another's tabs, not even with "Let it see my open tabs".
//
// It works in tabs of its own: opened at the end of your row, never
// selected for you, never in your session, never a script's (the bench's).
// Your own tabs it can list and read only if you ticked "Let it see my open
// tabs", and it never clicks, types or goes anywhere in them, and waits on
// nothing in them but their address and title. Private tabs it never sees.
//
// What it can do is the list of verbs below, each checked here, not in the
// client: no script or CSS of its own runs in a page, only Search's
// (PageScripts), in Search's own world. Values of password, card and
// one-time-code fields never leave the page — those it fills itself, and
// any box seen as a password, stay secret for good — and pictures black out
// those, every frame, and whatever can't be read. Secret-looking values are
// taken out of the addresses it is given. No cookies, no storage, nothing
// from the keychain, no camera, microphone, screen, location or
// notifications, and no offer to save a password it signed in with. No
// files chosen, no downloads, and no address but http and https: not
// Search's own pages, Settings, extensions or file://, and no link handed
// to another app. Keys and clicks go to its page's view, never through the
// app, so none of Search's shortcuts hears them, and ⌘ and ctrl-letters
// are refused. Requests are paced to something like a person's speed, each
// step checks it is still allowed, and each is written to the unified log,
// category "Agent", without what the page says.
//
// Out of scope: another process this user trusted with Accessibility and
// input control can make up mouse events that look like a hand's.

// MARK: - consent

/// Where one connection stands with you. Plain, so its rules can be tested
/// without a socket or a window.
struct AgentConsent: Equatable {
    enum State: Equatable {
        /// Connected, and not yet said who it is.
        case connected
        /// The question is up.
        case asking
        case allowed
        case refused
        /// Stopped, gone, or the setting turned off. Nothing comes back from here.
        case ended
    }

    enum Verdict: Equatable {
        case go
        /// Held until you answer.
        case wait
        case refuse(String)
    }

    enum Use { case read, drive }

    private(set) var state: State = .connected
    /// "Let it see my open tabs", ticked when it was allowed.
    private(set) var seesTabs = false

    /// It said who it is: the question goes up. Once.
    @discardableResult
    mutating func hello() -> Bool {
        guard state == .connected else {
            return false
        }
        state = .asking
        return true
    }

    /// Your answer. Only to a question that is up.
    mutating func answer(allow: Bool, seesTabs: Bool) {
        guard state == .asking else {
            return
        }
        state = allow ? .allowed : .refused
        self.seesTabs = allow && seesTabs
    }

    mutating func end() {
        state = .ended
        seesTabs = false
    }

    /// What a request may do now.
    func verdict(for verb: String) -> Verdict {
        switch state {
        case .connected:
            return verb == "hello" ? .go : .refuse("hello_first")
        case .asking:
            return .wait
        case .allowed:
            return verb == "hello" ? .refuse("said_hello") : .go
        case .refused:
            return .refuse("not_allowed")
        case .ended:
            return .refuse("stopped")
        }
    }

    /// A tab of its own it may read and drive; one of yours only read, and
    /// only if you said so.
    func may(_ use: Use, own: Bool) -> Bool {
        guard state == .allowed else {
            return false
        }
        return own || (use == .read && seesTabs)
    }
}

// MARK: - rules

/// What an agent may be given, and where it may go: plain functions, tested
/// on their own (AgentControlTests).
@MainActor
enum AgentRules {
    /// An address to open or go to: http or https, with a host, and no
    /// name or password in it. A bare host is taken as https.
    static func address(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace }) else {
            return nil
        }
        var url = URL(string: trimmed)
        if url?.scheme == nil || url?.host == nil, !trimmed.contains(":") {
            url = URL(string: "https://" + trimmed)
        }
        guard let url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host,
              !host.isEmpty,
              url.user == nil,
              url.password == nil else {
            return nil
        }
        return url
    }

    /// Whether a page in an agent's tab may go somewhere by itself — a link,
    /// a redirect, a script. The web, and the blank and generated pages the
    /// web makes; never Search's own pages, an extension's, a file, or a
    /// scheme some other app would be handed.
    static func mayLoad(_ url: URL) -> Bool {
        ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "")
    }

    /// A key to press: "Enter", "Tab", "Escape", "Backspace", "Delete", the
    /// arrows, "Home", "End", "PageUp", "PageDown", "Space", or one
    /// character, after "shift+" or "alt+"; "ctrl+" only before a named key.
    /// Never ⌘: with it, a key is a command — copy, paste, close — and those
    /// are yours. Never ctrl and a character: Cocoa's Emacs keys (ctrl+k,
    /// ctrl+y) cut and yank text, which could carry a password's into a
    /// field that can be read.
    static func key(_ spec: String) -> (code: UInt16, characters: String, flags: NSEvent.ModifierFlags)? {
        var parts = spec.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        // "shift++" is shift and the plus key.
        if spec.hasSuffix("++") {
            parts = Array(parts.dropLast(2)) + ["+"]
        }
        guard let last = parts.popLast(), !last.isEmpty else {
            return nil
        }
        var flags: NSEvent.ModifierFlags = []
        for part in parts {
            switch part.lowercased() {
            case "shift":
                flags.insert(.shift)
            case "alt", "opt", "option":
                flags.insert(.option)
            case "ctrl", "control":
                flags.insert(.control)
            default:
                return nil
            }
        }
        func function(_ code: Int) -> String {
            String(Character(UnicodeScalar(UInt32(code))!))
        }
        let named: [String: (UInt16, String)] = [
            "enter": (36, "\r"),
            "return": (36, "\r"),
            "tab": (48, "\t"),
            "escape": (53, "\u{1b}"),
            "esc": (53, "\u{1b}"),
            "backspace": (51, "\u{7f}"),
            "delete": (117, function(NSDeleteFunctionKey)),
            "arrowup": (126, function(NSUpArrowFunctionKey)),
            "arrowdown": (125, function(NSDownArrowFunctionKey)),
            "arrowleft": (123, function(NSLeftArrowFunctionKey)),
            "arrowright": (
                124,
                function(NSRightArrowFunctionKey)
            ),
            "home": (115, function(NSHomeFunctionKey)),
            "end": (119, function(NSEndFunctionKey)),
            "pageup": (116, function(NSPageUpFunctionKey)),
            "pagedown": (121, function(NSPageDownFunctionKey)),
            "space": (49, " "),
        ]
        if let (code, characters) = named[last.lowercased()] {
            if [123, 124, 125, 126, 115, 119, 116, 121, 117].contains(code) {
                flags.insert(.function)
            }
            return (code, characters, flags)
        }
        guard last.count == 1,
              let character = last.first,
              !character.isNewline,
              !flags.contains(.control),
              typeable(last) else {
            return nil
        }
        return (Bench.keyCode(for: character), last, flags)
    }

    /// What wait_for waits on: text in the page, a control by role and
    /// name, the address or the title. Never a CSS selector: attribute
    /// selectors (escaped any way CSS allows), :placeholder-shown, :invalid
    /// or :autofill can each be made to answer what a field holds, a letter
    /// at a time. On one of your tabs, only its address and title. The
    /// address and title are checked here, against the address as the agent
    /// is given it (`url`, with secrets taken out of it), never in the page.
    struct Condition {
        /// For PageScripts.check: text, role, name.
        var page: [String: Any] = [:]
        var url: String?
        var title: String?
        var gone = false
        var none: Bool {
            page.isEmpty && url == nil && title == nil
        }

        func met(page ok: Bool, url address: String, title said: String) -> Bool {
            var all = ok
            if let url {
                all = all && AgentRules.url(address).contains(url)
            }
            if let title {
                all = all && said.contains(title)
            }
            return gone ? !all : all
        }
    }

    /// Whether a CSS selector an agent gives may be used to find or read an
    /// element: one that can only say where something is, never what a
    /// field holds or what state it is in. Otherwise a selector is a yes or
    /// no, asked as often as the agent likes, on a value nothing hands over
    /// (`body:has(input[value^="hun"])`, `a[href*="token=abc"]`, `:autofill`),
    /// which is why wait_for takes none. Allowed: tags, ids, classes,
    /// combinators, `*`, the structural pseudo-classes and :not(), and
    /// attributes that name or label an element, never one that holds a
    /// value, an address or content. No escapes.
    nonisolated static let selectorPseudo: Set<String> = [
        "first-child",
        "last-child",
        "only-child",
        "nth-child",
        "nth-of-type",
        "first-of-type",
        "last-of-type",
        "not",
    ]
    nonisolated static let selectorAttributes: Set<String> = [
        "name",
        "type",
        "role",
        "aria-label",
        "placeholder",
        "id",
        "for",
        "data-testid",
        "data-test",
        "data-qa",
        "data-cy",
    ]
    nonisolated static func selector(_ text: String) -> Bool {
        guard !text.isEmpty,
              text.count <= 300,
              text.range(of: #"^[A-Za-z0-9_\-#. >+~,*:()\[\]="']+$"#, options: .regularExpression) != nil
        else {
            return false
        }
        // Each attribute: [name], [name=value], [name^="value" i]…, on an
        // allowed name; nothing bracketed, quoted or equated outside one.
        guard let brackets =
            try? NSRegularExpression(
                pattern: #"\[\s*([A-Za-z_-][A-Za-z0-9_-]*)\s*(?:(=)\s*("[^"\[\]]*"|'[^'\[\]]*'|[A-Za-z0-9_-]+)\s*(?:[is]\s*)?)?\]"#
            )
        else {
            return false
        }
        var rest = text
        for match in brackets.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let name = Range(match.range(at: 1), in: text),
                  let whole = Range(match.range, in: rest) else {
                return false
            }
            guard selectorAttributes.contains(text[name].lowercased()) else {
                return false
            }
            rest.replaceSubrange(whole, with: "")
        }
        guard !rest.contains(where: { "[]=\"'".contains($0) }) else {
            return false
        }
        // Each pseudo-class, an allowed one; never a pseudo-element.
        guard !rest.contains("::"),
              let pseudo = try? NSRegularExpression(pattern: #":([A-Za-z-]*)(\()?"#) else {
            return false
        }
        var opened = 0
        for match in pseudo.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
            guard let name = Range(match.range(at: 1), in: rest),
                  selectorPseudo.contains(rest[name].lowercased()) else {
                return false
            }
            let call = match.range(at: 2).location != NSNotFound
            let takes = rest[name].lowercased().hasPrefix("nth") || rest[name].lowercased() == "not"
            guard call == takes else {
                return false
            }
            if call {
                opened += 1
            }
        }
        // Every parenthesis is one of theirs; an nth's is a number like 2n+1.
        guard rest.filter({ $0 == "(" }).count == opened,
              rest.filter({ $0 == ")" }).count == opened else {
            return false
        }
        if let nth = try? NSRegularExpression(
            pattern: #":nth-(?:child|of-type)\(([^)]*)\)"#,
            options: .caseInsensitive
        ) {
            for match in nth.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
                guard let arg = Range(match.range(at: 1), in: rest) else {
                    return false
                }
                let said = rest[arg].trimmingCharacters(in: .whitespaces).lowercased()
                guard said == "odd" || said == "even" || said
                    .range(of: #"^[0-9n+\- ]+$"#, options: .regularExpression) != nil else {
                    return false
                }
            }
        }
        return true
    }

    static let badSelector = AgentRefusal(
        code: "bad_selector",
        message: "That selector isn't one an agent may use",
        hint: "Tags, #id, .class, combinators, :nth-child(), :not(), and [name], [type], [role], [aria-label], [placeholder], [id], [for] or [data-testid]; or name the element by the words it says."
    )

    static func condition(_ request: [String: Any], own: Bool) -> Result<Condition, AgentRefusal> {
        if request["selector"] != nil {
            return .failure(AgentRefusal(
                code: "bad_condition",
                message: "wait_for takes no selector",
                hint: "Wait for text, a role and name, the url or the title."
            ))
        }
        var out = Condition()
        for key in ["text", "role", "name"] {
            guard let value = request[key] as? String else {
                continue
            }
            guard own else {
                return .failure(AgentRefusal(
                    code: "bad_condition",
                    message: "On the person's tab, only url and title",
                    hint: "Open the address in a tab of your own to wait on its content."
                ))
            }
            out.page[key] = value
        }
        out.url = request["url"] as? String
        out.title = request["title"] as? String
        out.gone = request["gone"] as? Bool ?? false
        return .success(out)
    }

    /// An address as an agent is given it: the values of anything in its
    /// query or fragment named like a password, a code or a token taken out.
    /// A sign-in sent by GET, or a link back from one, carries them there.
    nonisolated static func url(_ text: String) -> String {
        guard var parts = URLComponents(string: text) else {
            return text
        }
        let named = #"pass|pwd|^pw\d*$|^p$|^pwd?\d*$|mdp|kennwort|contrase|senha|parol|wachtwoord|losen|salasana|haslo|otp|code|token|secret|auth|key|session|sig|cvc|cvv|card|pin$"#
        func hidden(_ items: [URLQueryItem]) -> [URLQueryItem] {
            items.map { item in
                guard item.value?.isEmpty == false,
                      item.name.range(of: named, options: [.regularExpression, .caseInsensitive]) != nil
                else {
                    return item
                }
                return URLQueryItem(name: item.name, value: "redacted")
            }
        }
        var changed = false
        if let items = parts.queryItems {
            let kept = hidden(items)
            if kept != items {
                parts.queryItems = kept
                changed = true
            }
        }
        // access_token=… after the #, as OAuth hands it back.
        if let fragment = parts.fragment, fragment.contains("=") {
            var inner = URLComponents()
            inner.query = fragment
            if let items = inner.queryItems {
                let kept = hidden(items)
                if kept != items, let query = {
                    var c = URLComponents()
                    c.queryItems = kept
                    return c.query
                }() {
                    parts.fragment = query
                    changed = true
                }
            }
        }
        return changed ? (parts.string ?? text) : text
    }

    /// A click on Allow, Don't Allow or Stop that came from a person: the
    /// mouse, in that window. A press through Accessibility arrives with no
    /// mouse event at all, and is refused. Events made up by another trusted
    /// process (CGEventPost, a tool with Accessibility and input access) look
    /// like a hand's, and are out of what this can tell.
    ///
    /// `NSApp.currentEvent` can be an earlier click still current when a
    /// press through Accessibility comes, so the click must also be newer
    /// than `after` (the question's first half second past), and land on
    /// the very control pressed (`on`), in the window it is in.
    static func isClick(_ event: NSEvent?, on view: NSView?, in window: NSWindow?, after: TimeInterval) -> Bool {
        guard let event,
              let view,
              let window,
              view.window === window,
              [.leftMouseDown, .leftMouseUp].contains(event.type),
              event.windowNumber == window.windowNumber,
              event.timestamp > after else {
            return false
        }
        return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }

    /// Text an agent may type: no control characters but tab and newline.
    /// ctrl+k is "\u{0b}" and ctrl+y "\u{19}" by another name.
    static func typeable(_ text: String) -> Bool {
        !text.unicodeScalars
            .contains { CharacterSet.controlCharacters.contains($0) && !"\t\n\r".unicodeScalars.contains($0) }
    }

    /// Secret-looking values taken out of every address in a piece of text,
    /// as a page's failure says where it failed.
    nonisolated static func scrubbed(_ text: String) -> String {
        guard let found = try? NSRegularExpression(pattern: #"[a-zA-Z][a-zA-Z0-9+.\-]*://[^\s"'<>]+"#)
        else {
            return text
        }
        var out = text
        for match in found.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard var range = Range(match.range, in: out) else {
                continue
            }
            // Not the sentence's own full stop or colon after it.
            while range.lowerBound < range.upperBound, ".,;:!?)".contains(out[out.index(before: range.upperBound)]) {
                range = range.lowerBound..<out.index(before: range.upperBound)
            }
            out.replaceSubrange(range, with: url(String(out[range])))
        }
        return out
    }

    /// Why an agent can't use a tab this way, or nil if it can. A private
    /// tab is never there at all: not listed, not found, not said to exist.
    static func refusal(for tab: Tab, own: Bool, consent: AgentConsent, use: AgentConsent.Use) -> String? {
        if tab.shy {
            return "stale_page"
        }
        return consent.may(use, own: own) ? nil : "not_yours"
    }

    /// The name a client gives itself, as it may be shown: printable, short,
    /// and never empty. It is the client's word, and the question says whose
    /// program asked beside it.
    static func clientName(_ raw: Any?) -> String {
        let text = (raw as? String ?? "").unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) && !"“”\"".unicodeScalars.contains($0) }
        let name = String(String.UnicodeScalarView(text)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "A program" : String(name.prefix(40))
    }

    /// A space's or a profile's name (or id) as hello gives it; empty when
    /// it gives none.
    static func asked(_ raw: Any?) -> String {
        (raw as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The space an agent asked to work in: one of the profile it named, if
    /// it named one, or that profile's home when it named no space. Nil
    /// when there is no such space or profile; the agent isn't told which
    /// until you have answered (see AgentControl.arrive).
    @MainActor static func space(named: String, profile owner: String) -> Space? {
        let profileID = owner.isEmpty ? nil : Scripting.profileID(for: owner)
        if !owner.isEmpty, profileID == nil {
            return nil
        }
        let spaces = Spaces.read().filter { profileID == nil || $0.profileID == profileID }
        if named.isEmpty, let profileID {
            let home = Spaces.home(of: profileID)
            return spaces.first { $0.id == home } ?? spaces.first
        }
        return spaces.first { $0.id.uuidString == named.uppercased() }
            ?? spaces.first { $0.name == named }
            ?? spaces.first { $0.name.caseInsensitiveCompare(named) == .orderedSame }
    }

    /// What the question says was asked for: the space found, as Search
    /// names it; or the words the agent gave, for one that isn't there.
    @MainActor static func place(_ space: Space?, named: String, profile owner: String) -> String {
        if let space {
            let profile = Profiles.shared.profile(space.profileID).name
            return "the space “\(space.name)”" + (Profiles.shared.several ? " of profile “\(profile)”" : "")
        }
        let of = owner.isEmpty ? "" : "profile “\(clientName(owner))”"
        return named.isEmpty ? "the " + of : "the space “\(clientName(named))”" + (of.isEmpty ? "" : " of " + of)
    }
}

/// How fast an agent's requests are taken: a few at once, then about five
/// a second — a quick person's speed. Too fast and they wait their turn.
struct AgentPace {
    var burst = 8.0
    var perSecond = 5.0
    private var tokens: Double?
    private var last: TimeInterval?

    /// How long the next request waits, asked at `now`.
    mutating func delay(at now: TimeInterval) -> TimeInterval {
        var have = tokens ?? burst
        if let last {
            have = min(burst, have + max(0, now - last) * perSecond)
        }
        last = now
        have -= 1
        tokens = have
        return have >= 0 ? 0 : -have / perSecond
    }
}

/// A refusal: a code an agent can branch on, what happened, what to do.
struct AgentRefusal: Error {
    let code: String
    let message: String
    var hint = ""

    var said: [String: Any] {
        var out: [String: Any] = ["code": code, "message": message]
        if !hint.isEmpty {
            out["hint"] = hint
        }
        return ["error": out]
    }
}

// MARK: - one connection

@MainActor
final class AgentSession: ObservableObject, Identifiable {
    let id = UUID()
    fileprivate let fd: Int32
    /// Which program connected, as macOS says: "python3, started by claude".
    let program: String
    /// What it calls itself.
    @Published fileprivate(set) var client = ""
    /// The space it asked to work in, as the question names it; nil when it
    /// took the window in front.
    @Published fileprivate(set) var askedFor: String?
    /// That space, if it is there: gone to only once it is let in.
    fileprivate var wanted: Space?
    @Published fileprivate(set) var consent = AgentConsent()
    /// The window it asked in, and works in.
    weak var browser: Browser?
    /// When the question went up: a click in its first half second is taken
    /// as one meant for whatever was there before.
    fileprivate(set) var asked = Date()
    /// The same moment on the clock events are stamped with.
    fileprivate(set) var askedUptime: TimeInterval = 0
    /// "Let it see my open tabs", as ticked in the question so far.
    @Published fileprivate(set) var wantsTabs = false
    /// "Always allow", as ticked in the question so far.
    @Published fileprivate(set) var wantsAlways = false
    /// Let in without asking: remembered (AgentTrust).
    @Published fileprivate(set) var auto = false
    /// The entry that let it in, suspended if you press Stop.
    fileprivate var admittedBy: RememberedAgent.ID?
    /// Just let in without asking: the column's line says so out loud for a
    /// few seconds.
    @Published fileprivate(set) var justAdmitted = false
    /// The program that started it, as its signature says, once checked at
    /// hello; nil if it couldn't be.
    @Published fileprivate(set) var launcher: AgentLauncher?
    /// The process that connected, as the kernel names it.
    fileprivate var token: audit_token_t?
    /// It said hello: no longer a silent connection.
    fileprivate var greeted = false
    /// The bench ticked "Always" for a launcher that can't be (test runs).
    fileprivate var simulated = false
    /// Working now: a request in hand, or one a moment ago. Connected and
    /// quiet, the line says so (an agent that finished its turn without
    /// disconnecting keeps its connection until it goes idle for good).
    @Published fileprivate(set) var busy = true
    /// When it last asked for something, or was last answered.
    fileprivate var stirred = Date()
    /// The tab it is working in now, wearing the dot (Tab.agentWorking).
    fileprivate weak var workingOn: Tab?
    /// Said hello and not remembered: waiting its turn for the question,
    /// while another agent's is up or nobody may be asked yet.
    fileprivate var waiting = false
    /// Its Stop, as drawn: in the column's foot or the strip.
    weak var stopButton: NSView?

    /// Why "Always allow" isn't offered, or nil when it is.
    var noAlways: String? {
        guard AgentTrust.shared.usable else {
            return "this copy of Search has nowhere safe to keep it"
        }
        guard let launcher else {
            return "Search couldn't tell which program started it"
        }
        return launcher.unrememberable
    }

    fileprivate var source: DispatchSourceRead?
    /// What is still to be sent, and the source that sends it once the
    /// client reads again: a client that stops reading never holds the app.
    fileprivate var outbox = Data()
    fileprivate var writer: DispatchSourceWrite?
    /// Its window closing ends it, asked or allowed.
    fileprivate var closing: NSObjectProtocol?
    fileprivate var bytes = Data()
    fileprivate var inbox: [[String: Any]] = []
    fileprivate var working = false
    fileprivate var hello: (([String: Any]) -> Void)?
    fileprivate var pace = AgentPace()

    /// p1 → the tab it names. Its own tabs, and yours once listed.
    fileprivate var pages: [String: Tab.ID] = [:]
    /// The tabs it opened, and the ones those opened.
    fileprivate(set) var own: Set<Tab.ID> = []
    /// p1 → the number of its last read.
    fileprivate var snaps: [String: Int] = [:]
    private var counter = 0

    fileprivate init(fd: Int32, program: String) {
        self.fd = fd
        self.program = program
    }

    fileprivate func handle(for tab: Tab) -> String {
        if let found = pages.first(where: { $0.value == tab.id }) {
            return found.key
        }
        counter += 1
        let handle = "p\(counter)"
        pages[handle] = tab.id
        return handle
    }

    fileprivate func forget(_ handle: String) {
        pages[handle] = nil
        snaps[handle] = nil
    }
}

// MARK: - the listener

@MainActor
final class AgentControl: ObservableObject {
    static let shared = AgentControl()
    nonisolated static let log = Logger(subsystem: "com.officecommun.search", category: "Agent")

    /// In a folder of its own beside the session file, 0700 and this
    /// user's: a test world's is its own.
    nonisolated static var folder: URL {
        Store.file("Agent")
    }
    nonisolated static var socket: URL {
        folder.appendingPathComponent("agent.sock")
    }
    /// Past this much unsent, a client isn't reading, and is let go.
    static let most = 64 << 20
    /// After Don't Allow or Stop, no new connection for this long.
    static let quiet: TimeInterval = 10
    /// At most this many connections at once, asking, waiting or allowed:
    /// each holds a socket, and anyone running as you could otherwise open
    /// them until Search runs out.
    static let mostAgents = 16
    /// Asked nothing for this long, an allowed agent is shown as idle, and
    /// its tab's dot goes…
    static let idle: TimeInterval = 8
    /// …and for this long, let go: a client still running asks again (or is
    /// let in again, if remembered) on its next request.
    static let letGo: TimeInterval = 300
    /// Where the element lists live in each page, apart from the bench's.
    private static let key = "__searchAgent"

    /// Every connection there is, in the order they came: asking, waiting
    /// their turn, or allowed.
    @Published private(set) var sessions: [AgentSession] = []
    /// The allowed ones, each with its Stop in its window's chrome.
    @Published private(set) var allowed: [AgentSession] = []
    private(set) var running = false
    private var listener: Int32 = -1
    private var accepting: DispatchSourceRead?
    private var quietUntil = Date.distantPast
    /// Looks at every allowed agent every few seconds: busy, idle, gone idle.
    private var watch: Timer?

    /// The one whose question is up: never more than one at a time.
    var asking: AgentSession? {
        sessions.first { $0.consent.state == .asking }
    }

    /// The allowed agents working in a window, for its chrome to show.
    func shown(in browser: Browser) -> [AgentSession] {
        allowed.filter { $0.browser === browser }
    }

    private func has(_ session: AgentSession) -> Bool {
        sessions.contains { $0 === session }
    }

    // MARK: starting and stopping

    func start() {
        guard !running, let fd = Self.listen(backlog: SOMAXCONN) else {
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.accept() } }
        source.resume()
        accepting = source
        listener = fd
        running = true
        Self.log.notice("listening")
    }

    /// The listening socket, made where nobody else can reach it: in a
    /// folder this user owns, 0700, that is no link to somewhere else. The
    /// process's umask is left alone; the folder is what keeps others out
    /// between the socket being made and its mode set, and the mode is set
    /// on the socket itself, never through a link.
    /// Also the Apple Passwords keeper's (AppleKeeper.swift), in its own folder.
    /// `backlog`: the agents' is wide, for several starting at once; the
    /// keeper's, which takes one Search at a time, stays narrow.
    nonisolated static func listen(
        folder: URL = AgentControl.folder,
        socket: URL = AgentControl.socket,
        backlog: Int32 = 4
    ) -> Int32? {
        let dir = folder.path, name = socket.lastPathComponent, path = socket.path
        try? FileManager.default.createDirectory(
            at: folder.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if mkdir(dir, 0o700) != 0, errno != EEXIST {
            return nil
        }
        // The folder opened once, never through a link, and checked as
        // opened; what can be is done relative to it. bind itself can't be:
        // macOS's bindat isn't in the SDK, and changing directory is the
        // whole process's, as the umask is. So the socket is bound by its
        // path, and the folder at that path checked afterwards to be the
        // very one opened — still this user's, 0700, never a link.
        let folderFD = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard folderFD >= 0 else {
            log.error("the agent folder isn't a folder of this user's; not listening")
            return nil
        }
        defer { close(folderFD) }
        var info = stat()
        guard fstat(folderFD, &info) == 0,
              info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == getuid(),
              fchmod(folderFD, 0o700) == 0
        else {
            log.error("the agent folder isn't a folder of this user's; not listening")
            return nil
        }
        unlinkat(folderFD, name, 0)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            return nil
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < room else {
            close(fd)
            return nil
        }
        withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: room) { _ = strlcpy($0, path, room) }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        var there = stat()
        // Past the backlog the kernel refuses a connection before Search can
        // accept it: room for several agents starting at once (start).
        guard bound == 0,
              lstat(dir, &there) == 0,
              there.st_dev == info.st_dev,
              there.st_ino == info.st_ino,
              fchmodat(folderFD, name, 0o600, AT_SYMLINK_NOFOLLOW) == 0,
              Darwin.listen(fd, backlog) == 0
        else {
            close(fd)
            unlinkat(folderFD, name, 0)
            return nil
        }
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        return fd
    }

    func stop() {
        for session in sessions {
            end(session, "the setting was turned off")
        }
        guard running else {
            return
        }
        accepting?.cancel()
        accepting = nil
        close(listener)
        listener = -1
        unlink(Self.socket.path)
        running = false
        Self.log.notice("closed")
    }

    private func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else {
            return
        }
        // Only this user. The file's mode already says so; this says it
        // again, for the day the folder's permissions are not what they were.
        var uid = uid_t(0)
        var gid = gid_t(0)
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else {
            close(fd)
            Self.log.notice("refused a connection from another user")
            return
        }
        var quietly = Int32(1)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &quietly, socklen_t(MemoryLayout<Int32>.size))
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        if Date() < quietUntil {
            let refusal = AgentRefusal(
                code: "not_now",
                message: "Search was just told no, or stopped",
                hint: "Ask again in a few seconds, once."
            )
            Self.write(refusal.said, to: fd)
            close(fd)
            Self.log.notice("refused a connection: too soon")
            return
        }
        if sessions.count >= Self.mostAgents {
            let refusal = AgentRefusal(
                code: "busy",
                message: "Too many agents are using Search",
                hint: "Wait for one to finish."
            )
            Self.write(refusal.said, to: fd)
            close(fd)
            Self.log.notice("refused a connection: \(Self.mostAgents, privacy: .public) already")
            return
        }
        let session = AgentSession(fd: fd, program: Self.program(of: fd))
        session.token = AgentIdentity.token(of: fd)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self, weak session] in
            MainActor.assumeIsolated {
                if let self, let session {
                    self.read(session)
                }
            }
        }
        // The socket goes with the source, and only then: nothing reads or
        // writes a number that may already be someone else's.
        source.setCancelHandler { close(fd) }
        session.source = source
        sessions.append(session)
        source.resume()
        // A client that connects and says nothing doesn't keep a place:
        // hello within a few seconds, or it is let go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak session] in
            guard let self, let session, self.has(session), !session.greeted else {
                return
            }
            end(session, "it said nothing")
        }
        Self.log.notice("connected: \(session.program, privacy: .public)")
    }

    /// The program at the other end, and the one that started it — what the
    /// question says beside the name the client gives itself.
    static func program(of fd: Int32) -> String {
        var pid = pid_t(0)
        var size = socklen_t(MemoryLayout<pid_t>.size)
        // SOL_LOCAL, LOCAL_PEERPID.
        guard getsockopt(fd, 0, 0x002, &pid, &size) == 0, pid > 0 else {
            return ""
        }
        let (name, parent) = process(pid)
        let parentName = parent > 1 ? process(parent).name : ""
        return parentName.isEmpty || parentName == name ? name : "\(name), started by \(parentName)"
    }

    private static func process(_ pid: pid_t) -> (name: String, parent: pid_t) {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else {
            return ("", 0)
        }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (name, info.kp_eproc.e_ppid)
    }

    // MARK: reading and writing

    private func read(_ session: AgentSession) {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let count = Darwin.read(session.fd, &chunk, chunk.count)
        if count <= 0 {
            if count == 0 || errno != EAGAIN {
                end(session, "the connection closed")
            }
            return
        }
        session.bytes.append(contentsOf: chunk[0..<count])
        // A line that never ends is not a request, and a pile of them is
        // not something a person's pace explains.
        if session.bytes.count > 1_000_000 || session.inbox.count > 32 {
            say(AgentRefusal(code: "too_much", message: "Too much at once").said, to: session)
            end(session, "it sent too much")
            return
        }
        while let newline = session.bytes.firstIndex(of: 0x0A) {
            let line = session.bytes[session.bytes.startIndex..<newline]
            session.bytes = Data(session.bytes[session.bytes.index(after: newline)...])
            guard !line.isEmpty else {
                continue
            }
            guard let request = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                say(AgentRefusal(code: "bad_request", message: "Not a JSON object").said, to: session)
                continue
            }
            session.inbox.append(request)
        }
        pump(session)
    }

    private func say(_ answer: [String: Any], to session: AgentSession) {
        guard has(session) else {
            return
        }
        var out = (try? JSONSerialization.data(withJSONObject: answer)) ??
            Data(#"{"error":{"code":"internal","message":"unwritable answer"}}"#.utf8)
        out.append(0x0A)
        session.outbox.append(out)
        guard session.outbox.count <= Self.most else {
            session.outbox = Data()
            end(session, "it stopped reading")
            return
        }
        flush(session)
    }

    /// As much as the socket takes now; the rest when it takes more.
    private func flush(_ session: AgentSession) {
        while !session.outbox.isEmpty {
            let sent = session.outbox.withUnsafeBytes { Darwin.write(session.fd, $0.baseAddress!, $0.count) }
            if sent > 0 {
                session.outbox.removeFirst(sent)
                continue
            }
            if sent < 0, errno == EAGAIN {
                break
            }
            session.outbox = Data()
            if has(session), session.consent.state != .ended {
                end(session, "the connection closed")
            }
            return
        }
        if session.outbox.isEmpty {
            session.writer?.cancel()
            session.writer = nil
        } else if session.writer == nil {
            let writer = DispatchSource.makeWriteSource(fileDescriptor: session.fd, queue: .main)
            writer.setEventHandler { [weak self, weak session] in
                MainActor.assumeIsolated {
                    if let self, let session {
                        self.flush(session)
                    }
                }
            }
            session.writer = writer
            writer.resume()
        }
    }

    /// One small answer to a connection that never becomes a session.
    private static func write(_ answer: [String: Any], to fd: Int32) {
        guard var out = try? JSONSerialization.data(withJSONObject: answer) else {
            return
        }
        out.append(0x0A)
        _ = out.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, $0.count) }
    }

    /// The next request, once the one before has its answer, at the pace.
    private func pump(_ session: AgentSession) {
        guard has(session), !session.working, let request = session.inbox.first else {
            return
        }
        let verb = request["do"] as? String ?? ""
        switch session.consent.verdict(for: verb) {
        case .wait:
            return
        case .refuse(let code):
            session.inbox.removeFirst()
            say(reply(AgentRefusal(code: code, message: refusalText(code)).said, to: request), to: session)
            Self.log.notice("\(verb, privacy: .public) refused: \(code, privacy: .public)")
            pump(session)
            return
        case .go:
            break
        }
        session.inbox.removeFirst()
        session.working = true
        if verb != "hello" {
            session.stirred = Date()
            if !session.busy {
                session.busy = true
            }
        }
        let delay = verb == "hello" ? 0 : session.pace.delay(at: ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak session] in
            guard let self, let session, self.has(session) else {
                return
            }
            var answered = false
            let answer: ([String: Any]) -> Void = { [weak self, weak session] out in
                guard !answered, let self, let session else {
                    return
                }
                answered = true
                let code = ((out["error"] as? [String: Any])?["code"] as? String) ?? "ok"
                Self.log
                    .notice(
                        "\(verb, privacy: .public) \(request["page"] as? String ?? request["element"] as? String ?? "", privacy: .public) \(code, privacy: .public)"
                    )
                self.say(self.reply(out, to: request), to: session)
                session.working = false
                session.stirred = Date()
                self.pump(session)
            }
            // One answer, always: a page that never replies doesn't hold the
            // agent, or the next request, for ever. You, answering the
            // question, are not on a clock.
            if verb != "hello" {
                let patience = min(60, (request["timeout"] as? Double ?? 20) + 15)
                DispatchQueue.main.asyncAfter(deadline: .now() + patience) {
                    answer(AgentRefusal(code: "no_answer", message: "No answer within \(Int(patience)) s").said)
                }
            }
            self.run(verb, request, in: session, answer)
        }
    }

    private func reply(_ out: [String: Any], to request: [String: Any]) -> [String: Any] {
        var out = out
        if let n = request["n"] {
            out["n"] = n
        }
        return out
    }

    private func refusalText(_ code: String) -> String {
        switch code {
        case "hello_first":
            return "Say hello first"
        case "said_hello":
            return "Already said"
        case "not_allowed":
            return "You were not allowed to use Search"
        default:
            return "Stopped in Search"
        }
    }

    // MARK: ending

    /// Stop: one agent from its card or pill in the column's foot or the
    /// strip; every one with File › Stop Agent (nil).
    func stopSession(_ one: AgentSession? = nil) {
        for session in one.map({ [$0] }) ?? sessions where session.consent.state == .allowed {
            end(session, "stopped from the window")
        }
    }

    private func end(_ session: AgentSession, _ why: String) {
        guard has(session) else {
            return
        }
        let was = session.consent.state
        // Stopped, let in without asking or not: never let in again without
        // asking, until you tick "Always allow" for it again in the question.
        if why.hasPrefix("stopped"), was == .allowed {
            AgentTrust.shared.suspend(client: session.client, also: session.admittedBy)
            Self.log.notice("stopped: \(session.client, privacy: .public) is asked about again from now on")
        }
        session.hello?(AgentRefusal(code: "stopped", message: "Stopped in Search").said)
        session.hello = nil
        session.consent.end()
        // What was said last goes if the socket takes it now; nothing waits.
        flush(session)
        if let closing = session.closing {
            NotificationCenter.default.removeObserver(closing)
        }
        session.closing = nil
        session.writer?.cancel()
        session.writer = nil
        session.inbox = []
        session.source?.cancel()
        session.source = nil
        work(on: nil, session)
        sessions.removeAll { $0 === session }
        allowed.removeAll { $0 === session }
        if allowed.isEmpty {
            watch?.invalidate()
            watch = nil
        }
        // A question walked away from, or an agent you stopped, doesn't come
        // straight back, nor does anyone else's (Don't Allow, decide).
        if was == .asking || (was == .allowed && why.hasPrefix("stopped")) {
            quietUntil = Date().addingTimeInterval(Self.quiet)
        }
        Self.log.notice("ended: \(why, privacy: .public)")
        askNext()
    }

    /// The next agent waiting its turn asked, once no question is up: the
    /// quiet after a no or a Stop holds back new connections, not these.
    private func askNext() {
        guard asking == nil, let next = sessions.first(where: \.waiting) else {
            return
        }
        next.waiting = false
        question(next)
    }

    /// The question goes up, its first half second ignored by the buttons.
    private func question(_ session: AgentSession) {
        session.consent.hello()
        session.asked = Date()
        session.askedUptime = ProcessInfo.processInfo.systemUptime
    }

    /// Whether a session may still act: the one there is, and allowed.
    /// Asked again before every step that touches a page, so nothing it
    /// asked for runs after Stop.
    private func live(_ session: AgentSession) -> Bool {
        has(session) && session.consent.state == .allowed
    }

    // MARK: answering the question

    /// The question's controls as drawn (AgentBanner), so a click can be
    /// told to have landed on the one it presses.
    weak var allowButton: NSView?
    weak var refuseButton: NSView?
    weak var refuseAllButton: NSView?
    weak var tabsBox: NSView?
    weak var alwaysBox: NSView?

    private func clicked(_ event: NSEvent?, on view: NSView?, _ session: AgentSession) -> Bool {
        let ok = AgentRules.isClick(event, on: view, in: session.browser?.window, after: session.askedUptime + 0.5)
        if !ok {
            Self.log.notice("a press that was no fresh click on the question was ignored")
        }
        return ok
    }

    /// Allow, Don't Allow or Don't Allow All (`all`), from the question in
    /// the window: only a fresh mouse click on that button (AgentRules.isClick).
    func answer(_ session: AgentSession, allow: Bool, all: Bool = false, event: NSEvent?) {
        let button = all ? refuseAllButton : allow ? allowButton : refuseButton
        guard session === asking, clicked(event, on: button, session) else {
            return
        }
        decide(allow: allow && !all, seesTabs: session.wantsTabs, now: Date(), all: all)
    }

    /// "Let it see my open tabs", ticked or unticked: the same click, on
    /// the box.
    func toggleTabs(event: NSEvent?) {
        guard let session = asking, clicked(event, on: tabsBox, session) else {
            return
        }
        session.wantsTabs.toggle()
    }

    /// "Always allow", ticked or unticked: the same click, on that box, and
    /// only where it is offered.
    func toggleAlways(event: NSEvent?) {
        guard let session = asking,
              session.noAlways == nil,
              clicked(event, on: alwaysBox, session) else {
            return
        }
        session.wantsAlways.toggle()
    }

    /// For the bench's `agents click`: a mouse-up made as a hand's would
    /// be, on one of the question's controls or beside it, now or before
    /// the question was up.
    func madeClick(on which: String, inside: Bool, stale: Bool) -> NSEvent? {
        let view: NSView? = switch which {
        case "allow":
            allowButton
        case "tabs":
            tabsBox
        case "always":
            alwaysBox
        case "denyAll":
            refuseAllButton
        default:
            refuseButton
        }
        guard let session = asking, let view, let window = view.window else {
            return nil
        }
        let middle = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let spot = inside ? middle : NSPoint(x: middle.x, y: middle.y + view.bounds.height + 40)
        let when = stale ? session.askedUptime + 0.2 : ProcessInfo.processInfo.systemUptime
        return NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: spot,
            modifierFlags: [],
            timestamp: when,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 0
        )
    }

    /// An allowed agent drawn in a window with nothing connected, for the
    /// offscreen pictures (AgentCardTests); nil puts it away. Test runs only.
    func showForTest(
        _ client: String?,
        in browser: Browser? = nil,
        busy: Bool = true,
        auto: Bool = false,
        justAdmitted: Bool = false
    ) {
        guard Store.testing else {
            return
        }
        guard let client, let browser else {
            sessions = []
            allowed = []
            return
        }
        let session = AgentSession(fd: -1, program: "test")
        session.client = client
        session.browser = browser
        session.consent.hello()
        session.consent.answer(allow: true, seesTabs: false)
        session.busy = busy
        session.auto = auto
        session.justAdmitted = justAdmitted
        sessions = [session]
        allowed = [session]
    }

    /// The bench's answer, in a test run (Bench `agents`).
    func answerForTest(allow: Bool, seesTabs: Bool, always: Bool = false, simulate: Bool = false, all: Bool = false) {
        guard Store.testing else {
            return
        }
        let session = asking
        if always, let session, session.noAlways == nil {
            session.wantsAlways = true
        }
        // "Always" ticked for the launcher a harness can't sign (see decide).
        if simulate, let session {
            session.wantsAlways = true
            session.simulated = true
        }
        decide(allow: allow && !all, seesTabs: seesTabs, now: .distantFuture, all: all)
    }

    private func decide(allow: Bool, seesTabs: Bool, now: Date, all: Bool = false) {
        guard let session = asking, now.timeIntervalSince(session.asked) > 0.5 else {
            return
        }
        // Let in only to a space that is there: one asked for that isn't
        // (or went while you were asked) is answered as Don't Allow is, and
        // a refusal remembers nothing, "Always allow" ticked or not.
        let allow = allow && Self.reachable(session)
        session.consent.answer(allow: allow, seesTabs: seesTabs)
        Self.log
            .notice(
                "\(allow ? "allowed" : "not allowed", privacy: .public)\(allow && seesTabs ? ", with your tabs" : "", privacy: .public)"
            )
        // Remembered only as ticked, and only a program that can be: the
        // box isn't there otherwise, and this says so again.
        // "Always allow" ticked again: whatever Stop suspended under its
        // name may let it in again. A one-off Allow leaves it suspended.
        if allow, session.wantsAlways {
            AgentTrust.shared.resume(client: session.client)
        }
        // The bench's stand-in, in a test run, for a launcher a harness
        // can't have signed: remembered by its own requirement.
        if allow,
           session.simulated,
           Store.testing,
           session.noAlways != nil,
           let launcher = session.launcher,
           !launcher.requirement.isEmpty {
            AgentTrust.shared.rememberSimulated(client: session.client, requirement: launcher.requirement)
        }
        if allow,
           session.wantsAlways,
           session.noAlways == nil,
           let launcher = session.launcher,
           AgentTrust.shared.remember(client: session.client, launcher: launcher) {
            Self.log
                .notice(
                    "always allowed from now on: \(session.client, privacy: .public), started by \(launcher.identifier, privacy: .public) of team \(launcher.team, privacy: .public)"
                )
        }
        let hello = session.hello
        session.hello = nil
        if allow, arrive(session) {
            hello?([
                "allowed": true,
                "seesTabs": session.consent.seesTabs,
                "profile": Self.profileName(session),
                "space": Self.spaceName(session),
            ])
            began(session)
            pump(session)
            askNext()
        } else {
            hello?(AgentRefusal(code: "not_allowed", message: "You were not allowed to use Search").said)
            // Nobody new for a few seconds, so the same program can't put
            // the question straight back up. Don't Allow All: every one
            // waiting its turn refused too, none of them asked on the way
            // out; Don't Allow alone lets the next one waiting be asked.
            quietUntil = Date().addingTimeInterval(Self.quiet)
            if all {
                let rest = sessions.filter { $0 !== session && $0.consent.state == .connected }
                for other in rest {
                    other.waiting = false
                }
                for other in rest {
                    other.hello?(AgentRefusal(code: "not_allowed", message: "You were not allowed to use Search").said)
                    other.hello = nil
                    end(other, "not allowed, with the rest")
                }
            }
            // Said, then gone.
            DispatchQueue.main.async { [weak self, weak session] in
                if let self, let session {
                    self.end(session, "not allowed")
                }
            }
        }
    }

    /// The profile of the window the agent works in, said in hello's
    /// answer so a client can check it is the one it meant (#1910).
    private static func profileName(_ session: AgentSession) -> String {
        session.browser.map { Profiles.shared.profile($0.profileID).name } ?? ""
    }

    /// And its space, for the same check.
    private static func spaceName(_ session: AgentSession) -> String {
        session.browser.map(\.space.name) ?? ""
    }

    /// Let in: the space it asked for, gone to only now, after the check of
    /// what started it and your Allow. One that isn't there is answered as
    /// Don't Allow is, after the question, so names can't be tried.
    private func arrive(_ session: AgentSession) -> Bool {
        guard session.askedFor != nil else {
            return true
        }
        guard Self.reachable(session), let wanted = session.wanted else {
            return false
        }
        let window = Self.window(at: wanted)
        if window !== session.browser {
            session.browser = window
            watchClosing(session)
        }
        return true
    }

    /// Its window closing ends it.
    private func watchClosing(_ session: AgentSession) {
        if let closing = session.closing {
            NotificationCenter.default.removeObserver(closing)
        }
        session.closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: session.browser?.window,
            queue: .main
        ) { [weak self, weak session] _ in
            MainActor.assumeIsolated {
                if let self, let session {
                    self.end(session, "the window closed")
                }
            }
        }
    }

    /// No space asked for, or the one asked for still there.
    private static func reachable(_ session: AgentSession) -> Bool {
        guard session.askedFor != nil else {
            return true
        }
        guard let wanted = session.wanted else {
            return false
        }
        return Spaces.read().contains { $0.id == wanted.id }
    }

    /// The window at the space an agent asked for, brought in front: one
    /// showing it already; with profiles in one window, the window in front
    /// going there, as a click on the space would take it; otherwise a
    /// window of the space's profile, gone to it.
    private static func window(at space: Space) -> Browser {
        if let there = Browsers.all.first(where: { $0.isOpen && $0.regularWindow && $0.spaceID == space.id }) {
            Browsers.show(there)
            return there
        }
        if let front = Browsers.front, front.isOpen, front.merges {
            return Browsers.join(space: space.id, from: front)
        }
        let window = Browsers.regularWindow(profile: space.profileID, foreground: true)
        window.enter(space.id)
        return window
    }

    /// After hello, once the program that started it is known: let in at
    /// once if you said to always allow it and it still is what you said
    /// that to (AgentTrust.match, checked afresh on every connection), or
    /// the question goes up.
    private func greet(_ session: AgentSession, passed: Set<String>) {
        let trust = AgentTrust.shared
        // "Always allow" is for a program, not a profile: a space of another
        // profile than the window's, or one that isn't there, is asked.
        let sameProfile = session.askedFor == nil || session.wanted
            .map { $0.profileID == session.browser?.profileID } == true
        guard sameProfile, let entry = AgentTrust.match(
            client: session.client,
            launcher: session.launcher,
            passed: passed,
            among: trust.remembered
        ) else {
            if !trust.requirements(for: session.client).isEmpty {
                let why = sameProfile ? "what started it didn't pass" : "it asked for a space of another profile"
                Self.log
                    .notice("\(session.client, privacy: .public) is remembered, but \(why, privacy: .public): asking")
            }
            session.waiting = true
            askNext()
            return
        }
        question(session)
        session.auto = true
        session.admittedBy = entry.id
        // Your tabs never without a click of yours in the question.
        session.consent.answer(allow: true, seesTabs: false)
        var seen = entry
        seen.path = session.launcher?.path ?? entry.path
        trust.used(seen)
        Self.log
            .notice(
                "allowed automatically: \(session.client, privacy: .public), started by \(session.launcher?.identifier ?? "", privacy: .public) of team \(session.launcher?.team ?? "", privacy: .public)"
            )
        _ = arrive(session)
        admitted(session)
        let hello = session.hello
        session.hello = nil
        hello?([
            "allowed": true,
            "seesTabs": session.consent.seesTabs,
            "remembered": true,
            "profile": Self.profileName(session),
            "space": Self.spaceName(session),
        ])
        began(session)
        pump(session)
    }

    /// Let in without asking, said where you'll see it: the column's line
    /// (or the strip's) says so for a few seconds; with neither there — the
    /// column folded away, a page full screen — a line at the window's foot,
    /// gone in a moment.
    private func admitted(_ session: AgentSession) {
        admissions += 1
        session.justAdmitted = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak session] in session?.justAdmitted = false }
        guard let browser = session.browser else {
            return
        }
        // Folded away, icons only (no room for the line), or a page full screen.
        let bare = browser.folded || browser.prefs.iconColumn || browser.active.map { browser.fillsHere($0) } == true
        if bare {
            browser.announce("\(session.client) was let in automatically — File › Stop Agent (⌃⌥⌘.) stops it")
        }
    }

    /// How many agents were let in without asking: for the bench.
    private(set) var admissions = 0

    /// Allowed: Stop goes up in its window's chrome, kept honest about
    /// whether it is working.
    private func began(_ session: AgentSession) {
        session.stirred = Date()
        session.busy = true
        allowed.append(session)
        guard watch == nil else {
            return
        }
        watch = Timer.scheduledTimer(withTimeInterval: Store.testing ? 0.5 : 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                for session in self.allowed
                    where session.consent.state == .allowed {
                    self.look(at: session, now: Date())
                }
            }
        }
    }

    private func look(at session: AgentSession, now: Date) {
        let quiet = session.working ? 0 : now.timeIntervalSince(session.stirred)
        let busy = quiet < (idleForTest ?? Self.idle)
        if session.busy != busy {
            session.busy = busy
        }
        if !busy {
            work(on: nil, session)
        }
        if quiet >= (letGoForTest ?? Self.letGo) {
            // Said first, so the client knows to ask again when it next
            // needs Search, rather than taking it for Stop.
            say(["error": [
                "code": "idle",
                "message": "Let go after a while with nothing asked",
                "hint": "Connect again when you next need Search.",
            ]], to: session)
            end(session, "idle")
        }
    }

    /// The dot goes to the tab it is working in now, and off the one before.
    private func work(on tab: Tab?, _ session: AgentSession) {
        if let before = session.workingOn, before !== tab {
            before.agentWorking = false
        }
        session.workingOn = tab
        if let tab, !tab.agentWorking {
            tab.agentWorking = true
        }
    }

    /// The bench's, in a test run: shorter waits for idle and letting go.
    var idleForTest: TimeInterval?
    var letGoForTest: TimeInterval?

    /// Whether the drawn Stop sits over the page you are looking at: never.
    private func stopOverPage(_ session: AgentSession) -> Bool {
        guard let stop = session.stopButton,
              let window = stop.window,
              let page = session.browser?.active?.built,
              page.window === window else {
            return false
        }
        let spot = stop.convert(stop.bounds, to: nil)
        return page.convert(page.bounds, to: nil).intersects(spot)
    }

    /// For the bench's `agents`.
    var state: [String: Any] {
        // Every tab wearing the dot, in every window.
        let marked = Browsers.all.flatMap(\.tabs).filter(\.agentWorking).map { Bench.short($0) }
        // The one asked about, else the newest, at the top as when there
        // was only ever one; each of them under "sessions".
        guard let session = asking ?? sessions.last else {
            return ["running": running, "connected": false, "pillDrawn": false, "marked": marked, "sessions": [Any]()]
        }
        var out = said(session)
        out["running"] = running
        out["connected"] = true
        out["drawn"] = allowButton?.window != nil && tabsBox?.window != nil
        out["alwaysDrawn"] = alwaysBox?.window != nil
        out["admissions"] = admissions
        out["marked"] = marked
        out["sessions"] = sessions.map(said)
        return out
    }

    private func said(_ session: AgentSession) -> [String: Any] {
        let state: String = switch session.consent.state {
        case .connected:
            session.waiting ? "waiting" : "connected"
        case .asking:
            "asking"
        case .allowed:
            "allowed"
        case .refused:
            "refused"
        case .ended:
            "ended"
        }
        return [
            "state": state,
            "client": session.client,
            "askedFor": session.askedFor ?? "",
            "program": session.program,
            "seesTabs": session.consent.seesTabs,
            "wantsTabs": session.wantsTabs,
            "own": session.own.count,
            "auto": session.auto,
            "justAdmitted": session.justAdmitted,
            "wantsAlways": session.wantsAlways,
            "offersAlways": session.noAlways == nil,
            "noAlways": session.noAlways ?? "",
            "busy": session.busy,
            "pillDrawn": session.stopButton?.window != nil,
            "overPage": stopOverPage(session),
            "workingOn": session.workingOn.map { Bench.short($0) } ?? "",
            "launcher": session.launcher.map {
                [
                    "path": $0.path,
                    "identifier": $0.identifier,
                    "team": $0.team,
                    "adhoc": $0.adhoc,
                    "signed": $0.signed,
                ]
            } ?? [:],
        ]
    }

    /// A tab an agent's tab opened (Browser's createWebViewWith): its own too.
    func adopted(_ tab: Tab, from opener: Tab) {
        guard let session = sessions.first(where: { $0.own.contains(opener.id) }) else {
            return
        }
        session.own.insert(tab.id)
    }

    // MARK: - the verbs

    private func run(
        _ verb: String,
        _ request: [String: Any],
        in session: AgentSession,
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        func refuse(_ refusal: AgentRefusal) {
            answer(refusal.said)
        }
        if verb == "hello" {
            session.greeted = true
            session.client = AgentRules.clientName(request["client"])
            // A space it asked for: named in the question, asked where you
            // are, and gone to only once it is let in (arrive).
            let named = AgentRules.asked(request["space"]), owner = AgentRules.asked(request["profile"])
            if !named.isEmpty || !owner.isEmpty {
                session.wanted = AgentRules.space(named: named, profile: owner)
                session.askedFor = AgentRules.place(session.wanted, named: named, profile: owner)
            }
            // Never the private window, whose tabs an agent can't use: the
            // regular window you were last in, brought forward for the
            // question it asks there. With Search not in front no window
            // is key, and that was the first profile's window rather than
            // yours (#1910): the one last in front, which stays known (a
            // popup's never).
            let key = Browsers.all.first { $0.window?.isKeyWindow == true }
                ?? Browsers.front.flatMap { front in
                    Browsers.all.contains { $0 === front } && front.isOpen && !front.isPopup ? front : nil
                }
            session.browser = key.map {
                $0.privateWindow ? Browsers.regularWindow(
                    profile: $0.profileID,
                    foreground: true
                ) : $0
            }
                ?? Browsers.primary
            guard session.browser != nil else {
                refuse(AgentRefusal(code: "no_window", message: "Search has no window open"))
                end(session, "no window")
                return
            }
            watchClosing(session)
            // Answered when you answer, or when it is found remembered.
            session.hello = answer
            // Who started it, by its signature, away from the main thread
            // (the signature is checked on disk); then let in if remembered,
            // or asked.
            let token = session.token
            let requirements = AgentTrust.shared.requirements(for: session.client)
            DispatchQueue.global(qos: .userInitiated).async { [weak self, weak session] in
                let seen = token.flatMap { AgentIdentity.examine($0, against: requirements) }
                DispatchQueue.main.async {
                    guard let self, let session, self.has(session), session.consent.state == .connected else {
                        return
                    }
                    session.launcher = seen?.launcher
                    self.greet(session, passed: seen?.passed ?? [])
                }
            }
            return
        }
        guard let browser = session.browser, Browsers.all.contains(where: { $0 === browser }) else {
            refuse(AgentRefusal(code: "stopped", message: "Its window was closed"))
            end(session, "the window closed")
            return
        }
        do {
            switch verb {
            case "status":
                answer(["allowed": true, "seesTabs": session.consent.seesTabs, "client": session.client])
            case "tabs":
                tabs(session, browser, answer)
            case "open":
                guard let url = AgentRules.address(request["url"] as? String ?? "") else {
                    throw Self.badAddress
                }
                let since = Date()
                let tab = browser.benchOpen(url, agent: true)
                session.own.insert(tab.id)
                work(on: tab, session)
                PageRoom.shared.house(tab)
                settled(
                    tab,
                    session,
                    since: since,
                    from: nil,
                    going: true,
                    timeout: request["timeout"] as? Double ?? 20,
                    answer
                )
            case "go":
                let tab = try self.tab(request, session, browser, .drive)
                guard let url = AgentRules.address(request["url"] as? String ?? "") else {
                    throw Self.badAddress
                }
                let since = Date(), before = tab.address
                tab.go(to: url)
                settled(
                    tab,
                    session,
                    since: since,
                    from: before,
                    going: true,
                    timeout: request["timeout"] as? Double ?? 20,
                    answer
                )
            case "back", "forward":
                let tab = try self.tab(request, session, browser, .drive)
                PageRoom.shared.house(tab)
                let since = Date(), before = tab.address
                guard verb == "back" ? tab.web.canGoBack : tab.web.canGoForward else {
                    return answer(describe(tab, session).merging(["moved": false]) { a, _ in a })
                }
                if verb == "back" {
                    tab.web.goBack()
                } else {
                    tab.web.goForward()
                }
                settled(
                    tab,
                    session,
                    since: since,
                    from: before,
                    going: true,
                    timeout: request["timeout"] as? Double ?? 20,
                    answer
                )
            case "close":
                let tab = try self.tab(request, session, browser, .drive)
                let handle = request["page"] as? String ?? ""
                browser.close(tab)
                session.own.remove(tab.id)
                session.forget(handle)
                answer(["closed": handle])
            case "read":
                try read(request, session, browser, answer)
            case "outline":
                try outline(request, session, browser, answer)
            case "check":
                try located(request, session, browser, answer) { try self.check($0, session, browser, answer) }
            case "click":
                try located(request, session, browser, answer) { try self.click($0, session, browser, answer) }
            case "type":
                try located(request, session, browser, answer) { try self.type($0, session, browser, answer) }
            case "text":
                try text(request, session, browser, answer)
            case "press":
                let tab = try self.tab(request, session, browser, .drive)
                guard let key = AgentRules.key(request["key"] as? String ?? "") else {
                    throw AgentRefusal(
                        code: "bad_key",
                        message: "Not a key this can press",
                        hint: "Enter, Tab, Escape, Backspace, an arrow, or one character, after shift+, alt+ or ctrl+. Never cmd."
                    )
                }
                guard live(session) else {
                    throw AgentRefusal(code: "stopped", message: "Stopped in Search")
                }
                PageRoom.shared.house(tab)
                let since = Date(), before = tab.address
                PageHands.key(tab.web, code: key.code, characters: key.characters, flags: key.flags)
                settled(tab, session, since: since, from: before, timeout: 10, answer)
            case "scroll":
                try located(request, session, browser, answer) { try self.scroll($0, session, browser, answer) }
            case "wait_for":
                try waitFor(request, session, browser, answer)
            case "shot":
                try shot(request, session, browser, answer)
            case "bye":
                answer(["bye": true])
                DispatchQueue.main.async { [weak self] in self?.end(session, "it said goodbye") }
            default:
                throw AgentRefusal(code: "no_verb", message: "Search doesn't do “\(verb)” for an agent")
            }
        } catch let refusal as AgentRefusal {
            refuse(refusal)
        } catch {
            refuse(AgentRefusal(code: "internal", message: error.localizedDescription))
        }
    }

    private static let badAddress = AgentRefusal(
        code: "refused_address",
        message: "Only http and https addresses",
        hint: "Search's own pages, Settings, extensions and files are not for agents."
    )

    /// The tab a request's page handle names, if it may be used that way.
    /// A private tab is never found, and a tab of yours is read at most.
    private func tab(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ use: AgentConsent.Use
    ) throws -> Tab {
        let handle = request["page"] as? String ?? ""
        let found = session.pages[handle].flatMap { id in browser.tabs.first { $0.id == id && !theirs($0, session) } }
        let refusal = found.map {
            AgentRules.refusal(
                for: $0,
                own: session.own.contains($0.id),
                consent: session.consent,
                use: use
            )
        }
            ?? "stale_page"
        switch refusal {
        case nil:
            work(on: found, session)
            return found!
        case "not_yours":
            throw AgentRefusal(
                code: "not_yours",
                message: "That tab is the person's own: it can be read, never used",
                hint: "Open the address in a tab of your own with open_tab."
            )
        default:
            if session.pages[handle] != nil {
                session.forget(handle)
            }
            throw AgentRefusal(
                code: "stale_page",
                message: "No page \(handle.isEmpty ? "given" : "“\(handle)”")",
                hint: "Use list_tabs or open_tab."
            )
        }
    }

    /// Another agent's tab: never there for this one, not listed, found or
    /// read, whatever it was let see.
    private func theirs(_ tab: Tab, _ session: AgentSession) -> Bool {
        sessions.contains { $0 !== session && $0.own.contains(tab.id) }
    }

    private func element(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser
    ) throws -> (Tab, String, Int, Int) {
        let text = request["element"] as? String ?? ""
        let parts = text.split(separator: ".")
        guard parts.count == 3,
              parts[1].hasPrefix("s"),
              parts[2].hasPrefix("e"),
              let snap = Int(parts[1].dropFirst()),
              let index = Int(parts[2].dropFirst())
        else {
            throw AgentRefusal(code: "bad_handle", message: "An element handle looks like p1.s3.e12, from read_page")
        }
        let page = String(parts[0])
        let tab = try self.tab(["page": page], session, browser, .drive)
        guard session.snaps[page] == snap else {
            throw AgentRefusal(
                code: "stale_element",
                message: "That handle is from an earlier read_page",
                hint: "Call read_page again."
            )
        }
        return (tab, page, snap, index)
    }

    /// A script of Search's, in Search's world, on the tab's page: its own
    /// tab housed off screen first; one of yours read as it is, and never
    /// woken for it.
    private func page(
        _ tab: Tab,
        _ session: AgentSession,
        _ script: String,
        _ done: @escaping (Result<[String: Any], AgentRefusal>) -> Void
    ) {
        guard live(session) else {
            done(.failure(AgentRefusal(code: "stopped", message: "Stopped in Search")))
            return
        }
        let web: WKWebView
        if tab.bench {
            PageRoom.shared.house(tab)
            web = tab.web
        } else if let built = tab.built, !tab.asleep {
            web = built
        } else {
            done(.failure(AgentRefusal(code: "asleep", message: "That tab is asleep, and isn't woken for an agent")))
            return
        }
        web.evaluateJavaScript(script, in: nil, in: Web.world) { [weak self] result in
            guard let self, live(session) else {
                done(.failure(AgentRefusal(code: "stopped", message: "Stopped in Search")))
                return
            }
            switch result {
            case .failure(let error):
                done(.failure(AgentRefusal(code: "page", message: error.localizedDescription)))
            case .success(let value):
                guard let text = value as? String,
                      let data = text.data(using: .utf8),
                      let out = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    done(.failure(AgentRefusal(code: "page", message: "The page gave nothing back")))
                    return
                }
                if let code = out["error"] as? String {
                    let stale = ["stale_element", "detached"].contains(code)
                    done(.failure(AgentRefusal(
                        code: code,
                        message: out["message"] as? String ?? "",
                        hint: stale ? "Call read_page again." : ""
                    )))
                } else {
                    done(.success(out))
                }
            }
        }
    }

    private func describe(_ tab: Tab, _ session: AgentSession) -> [String: Any] {
        var out: [String: Any] = [
            "page": session.handle(for: tab),
            "url": AgentRules.url(tab.address?.absoluteString ?? ""),
            "title": tab.title,
            "loading": tab.loading,
        ]
        if let failure = tab.failure {
            out["failure"] = AgentRules.scrubbed(failure)
        }
        return out
    }

    /// Once the page has stopped loading, or the time is up.
    private func settle(
        _ tab: Tab,
        _ session: AgentSession,
        timeout: Double,
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        let limit = Date().addingTimeInterval(min(max(timeout, 0), 30))
        func look() {
            if !tab.loading, tab.address != nil {
                // A beat for the document's own scripts to settle.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self else {
                        return
                    }
                    answer(describe(tab, session))
                }
                return
            }
            guard Date() < limit else {
                var out = describe(tab, session)
                out["timeout"] = true
                answer(out)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { look() }
        }
        look()
    }

    /// Once an action's effect has come, and no later. Gone elsewhere (or
    /// `going`, as open and navigate are): the new document past its
    /// DOMContentLoaded, not its every image, then quiet a moment. Still
    /// here: the DOM quiet for 40 ms, watching a tenth of a second for a
    /// navigation the action may have started. A quick page is answered
    /// quickly; nothing waits a fixed time.
    private func settled(
        _ tab: Tab,
        _ session: AgentSession,
        since: Date,
        from before: URL?,
        going: Bool = false,
        timeout: Double,
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        let began = Date()
        // The new document's clock starts after this: the one before's, before it.
        let origin = since.timeIntervalSince1970 * 1000
        let limit = began.addingTimeInterval(min(max(timeout, 0), 30))
        let web = tab.web
        var answered = false
        var sawLoading = tab.loading
        func finish(late: Bool = false) {
            guard !answered else {
                return
            }
            answered = true
            guard live(session) else {
                return answer(AgentRefusal(code: "stopped", message: "Stopped in Search").said)
            }
            var out = describe(tab, session)
            if late {
                out["timeout"] = true
            }
            answer(out)
        }
        func gone() -> Bool {
            tab.loading || tab.address != before
        }
        // The DOM quiet for `ms`, at most `cap`: the page's own timer, and
        // Search's in case the page's never fires.
        func quiet(_ ms: Int, cap: Int, then: @escaping () -> Void) {
            var once = false
            let go = {
                if !once {
                    once = true
                    then()
                }
            }
            web
                .callAsyncJavaScript(
                    PageScripts.quiet,
                    arguments: ["quiet": ms, "cap": cap],
                    in: nil,
                    in: Web.world
                ) { _ in go() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(cap + 60) / 1000) { go() }
        }
        func arrived() {
            guard !answered else {
                return
            }
            guard Date() < limit else {
                return finish(late: true)
            }
            if tab.loading {
                sawLoading = true
            }
            web.evaluateJavaScript(PageScripts.ready, in: nil, in: Web.world) { result in
                let said = ((try? result.get()) as? String)?.data(using: .utf8)
                    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                // Not the blank document a new view starts with, which the page replaces.
                let fresh = (said?["o"] as? Double ?? 0) > origin && (said?["r"] as? String ?? "loading") != "loading"
                    && !(said?["u"] as? String ?? "about:").hasPrefix("about:")
                if tab.loading {
                    sawLoading = true
                }
                // A page from the back-forward cache keeps its old clock: it
                // has come once loading has been and gone, or the address moved.
                let done = !tab.loading && tab.address != nil && (sawLoading || tab.address != before)
                if fresh || done {
                    quiet(30, cap: 250) { finish() }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { arrived() }
                }
            }
        }
        if going {
            return arrived()
        }
        // Watched every 15 ms while the DOM quiets: a navigation, once it
        // starts, is waited for at once.
        var decided = false
        func decide(_ away: Bool) {
            guard !decided, !answered else {
                return
            }
            decided = true
            away ? arrived() : finish()
        }
        func watch() {
            guard !decided, !answered else {
                return
            }
            if gone() {
                return decide(true)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { watch() }
        }
        watch()
        quiet(40, cap: 400) {
            let waited = Date().timeIntervalSince(began)
            guard waited < 0.1 else {
                return decide(gone())
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 - waited) { decide(gone()) }
        }
    }

    /// An element named by what it says or by a CSS selector (`find`:
    /// {"text": …} or {"css": …}) rather than by a handle: found on the
    /// page first, as a read would (PageScripts.locate), then handed to the
    /// verb as the handle it is, so the verb's own checks are all made.
    private func located(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void,
        _ then: @escaping ([String: Any]) throws -> Void
    ) throws {
        guard let find = request["find"] as? [String: Any] else {
            return try then(request)
        }
        let how = find["css"] != nil ? "css" : "text"
        guard let want = find[how] as? String, !want.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AgentRefusal(
                code: "bad_request",
                message: "find is {\"text\": words it says} or {\"css\": a selector}"
            )
        }
        if how == "css", !AgentRules.selector(want) {
            throw AgentRules.badSelector
        }
        let tab = try self.tab(request, session, browser, .drive)
        let handle = session.handle(for: tab)
        let snap = session.snaps[handle] ?? 0
        page(
            tab,
            session,
            PageScripts.locate(key: Self.key, snap: snap, next: snap + 1, how: how, want: String(want.prefix(500)))
        ) { result in
            switch result {
            case .failure(let refusal):
                answer(AgentRefusal(
                    code: refusal.code,
                    message: AgentRules.scrubbed(refusal.message),
                    hint: refusal
                        .code == "not_found" ? "outline_page or find_in_page to see what the page says." : refusal.hint
                ).said)
            case .success(let out):
                let made = out["snap"] as? Int ?? snap + 1
                session.snaps[handle] = made
                var request = request
                request["find"] = nil
                request["element"] = "\(handle).s\(made).e\(out["index"] as? Int ?? 0)"
                do {
                    try then(request)
                } catch let refusal as AgentRefusal {
                    answer(refusal.said)
                } catch {
                    answer(AgentRefusal(code: "internal", message: error.localizedDescription).said)
                }
            }
        }
    }

    /// The words of one element (the first visible one a CSS selector
    /// matches) or of the page, at most `chars` of them: a read that gives
    /// and ends no handles, with the secrets of each address in it taken
    /// out as everywhere else.
    private func text(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let css = (request["css"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let css {
            // On the person's tab, the page's words or nothing: a selector
            // there would be a question asked of what they are doing.
            guard session.own.contains(tab.id) else {
                throw AgentRefusal(
                    code: "bad_request",
                    message: "On the person's tab, no selector: the page's words only",
                    hint: "Open the address in a tab of your own to read part of it."
                )
            }
            guard AgentRules.selector(css) else {
                throw AgentRules.badSelector
            }
        }
        let longest = min(max((request["chars"] as? NSNumber)?.intValue ?? 2000, 1), 200_000)
        page(tab, session, PageScripts.text(css: css, longest: longest)) { result in
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(let out):
                var said: [String: Any] = [
                    "page": handle,
                    "text": AgentRules.scrubbed(out["text"] as? String ?? ""),
                    "url": AgentRules.url(out["url"] as? String ?? ""),
                    "title": out["title"] ?? "",
                ]
                if let cut = out["cut"] {
                    said["cut"] = cut
                }
                answer(said)
            }
        }
    }

    private func tabs(_ session: AgentSession, _ browser: Browser, _ answer: @escaping ([String: Any]) -> Void) {
        let live = Set(browser.tabs.map(\.id))
        for (handle, id) in session.pages where !live.contains(id) {
            session.forget(handle)
        }
        session.own.formIntersection(live)
        let shown = browser.tabs.filter { tab in
            !theirs(tab, session) && AgentRules.refusal(
                for: tab,
                own: session.own.contains(tab.id),
                consent: session.consent,
                use: .read
            ) == nil
        }
        answer(["tabs": shown.map { tab -> [String: Any] in
            var out = describe(tab, session)
            out["mine"] = session.own.contains(tab.id)
            return out
        }])
    }

    private func read(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let snap = (session.snaps[handle] ?? 0) + 1
        let most = min(max(request["max_nodes"] as? Int ?? 300, 1), 2000)
        let longest = min(max(request["max_text"] as? Int ?? 20000, 0), 200_000)
        page(
            tab,
            session,
            PageScripts.read(
                key: Self.key,
                snap: snap,
                most: most,
                longest: longest,
                text: request["text"] as? Bool ?? true
            )
        ) { result in
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(var out):
                session.snaps[handle] = snap
                let own = session.own.contains(tab.id)
                out["nodes"] = (out["nodes"] as? [[String: Any]] ?? []).map { node in
                    var node = node
                    let index = node.removeValue(forKey: "e") as? Int ?? -1
                    // Your tabs are read, never touched: no handles to touch them by.
                    if own {
                        node["element"] = "\(handle).s\(snap).e\(index)"
                    }
                    if let href = node["href"] as? String {
                        node["href"] = AgentRules.url(href)
                    }
                    // A frame named by its address, when it has no title.
                    if node["role"] as? String == "iframe",
                       let named = node["name"] as? String {
                        node["name"] = AgentRules.scrubbed(named)
                    }
                    return node
                }
                out["page"] = handle
                out["url"] = AgentRules.url(out["url"] as? String ?? "")
                answer(out)
            }
        }
    }

    /// The page in a few lines (PageOutline): "see" an outline, "seek" where
    /// words are, both a read whose controls get handles as read_page's do
    /// (and end the handles before); "read" a section's words, which gives
    /// and ends none. Read on a person's tab, no handles at all. What a
    /// link says it goes to, and the page's address, have their secrets
    /// taken out, as read_page's do.
    private func outline(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let tab = try self.tab(request, session, browser, .read)
        let handle = session.handle(for: tab)
        let mode = ["see", "read", "seek"].contains(request["mode"] as? String ?? "") ? request["mode"] as! String : "see"
        let numbered = mode != "read"
        let snap = (session.snaps[handle] ?? 0) + (numbered ? 1 : 0)
        func int(_ key: String, _ otherwise: Int, _ range: ClosedRange<Int>) -> Int {
            min(max((request[key] as? NSNumber)?.intValue ?? otherwise, range.lowerBound), range.upperBound)
        }
        let open: [String] = (request["open"] as? [Any] ?? []).compactMap { $0 as? String }
            .map { String($0.prefix(80)) }
        // What brackets an element's number in the text: made here, never
        // the page's to know, so no words of the page can pass for a handle.
        let mark = UUID().uuidString.prefix(8).lowercased() + ":"
        let options: [String: Any] = [
            "mode": mode,
            "open": Array(open.prefix(20)),
            "want": String((request["want"] as? String ?? "").prefix(200)),
            "most": int("most", 60, 1...400),
            "depth": int("depth", 1, 1...6),
            "chars": int(
                "chars",
                4000,
                200...100_000
            ),
            "mark": mark,
        ]
        let own = session.own.contains(tab.id)
        page(tab, session, PageScripts.outline(key: Self.key, snap: snap, options: options)) { result in
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(let out):
                if numbered {
                    session.snaps[handle] = snap
                }
                var text = out["text"] as? String ?? ""
                // Your tabs are read, never touched: no handles to touch them by.
                let pattern = "\\[\u{1}" + NSRegularExpression.escapedPattern(for: mark) + "(\\d+)\u{2}\\] ?"
                if let marks = try? NSRegularExpression(pattern: pattern) {
                    var made = ""
                    var at = text.startIndex
                    for match in marks.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                        guard let whole = Range(match.range, in: text),
                              let number = Range(match.range(at: 1), in: text) else {
                            continue
                        }
                        made += text[at..<whole.lowerBound]
                        if own {
                            made += "[\(handle).s\(snap).e\(text[number])] "
                        }
                        at = whole.upperBound
                    }
                    text = made + text[at...]
                }
                text = Self.scrubbedLinks(AgentRules.scrubbed(text))
                var said: [String: Any] = [
                    "page": handle,
                    (mode == "see" ? "outline" : mode == "read" ? "text" : "found"): text,
                ]
                if numbered, own {
                    said["elements"] = out["elements"] ?? 0
                }
                answer(said)
            }
        }
    }

    /// Where the outline's links go, written short ("→ /done?pw=…"), with the
    /// secrets of each taken out as an address's are.
    nonisolated static func scrubbedLinks(_ text: String) -> String {
        guard let arrows = try? NSRegularExpression(pattern: "→ (\\S+)") else {
            return text
        }
        var out = text
        for match in arrows.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range(at: 1), in: out) else {
                continue
            }
            var link = String(out[range])
            // Cut short with an ellipsis, which no address parses with.
            let cut = link.hasSuffix("…")
            if cut {
                link.removeLast()
            }
            var kept = AgentRules.url(link)
            // Something URLComponents won't read is kept back whole if it
            // has a query at all: better no address than one with a secret.
            if kept == link, URLComponents(string: link) == nil, link.contains("?") || link.contains("#") {
                kept = String(link.prefix { $0 != "?" && $0 != "#" }) + "?…"
            }
            out.replaceSubrange(range, with: kept + (cut ? "…" : ""))
        }
        return out
    }

    /// A checkbox, radio or switch from the last read made on (or off): read
    /// first, and clicked, a real click, only if it isn't already so.
    private func check(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let (tab, _, snap, index) = try element(request, session, browser)
        let want = request["on"] as? Bool ?? true
        let state = PageScripts.touch(
            key: Self.key,
            snap: snap,
            index: index,
            how: "state",
            text: nil,
            replace: true,
            strict: true
        )
        page(tab, session, state) { [weak self] result in
            guard let self else {
                return
            }
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(let seen):
                if seen["on"] as? Bool == want {
                    return answer(["on": want, "changed": false])
                }
                do {
                    try self.click(request, session, browser) { clicked in
                        if clicked["error"] != nil {
                            return answer(clicked)
                        }
                        // Read again unless the click took the page elsewhere.
                        if clicked["navigated"] as? Bool ==
                            true {
                            return answer(clicked.merging(["changed": true]) { a, _ in a })
                        }
                        self.page(tab, session, state) { after in
                            let on = (try? after.get())?["on"] as? Bool
                            answer(["on": on ?? !want, "changed": true, "verified": on == want])
                        }
                    }
                } catch let refusal as AgentRefusal {
                    answer(refusal.said)
                } catch {
                    answer(AgentRefusal(code: "internal", message: error.localizedDescription).said)
                }
            }
        }
    }

    private func click(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let (tab, page, snap, index) = try element(request, session, browser)
        let before = tab.address
        self.page(
            tab,
            session,
            PageScripts.touch(
                key: Self.key,
                snap: snap,
                index: index,
                how: "click",
                text: nil,
                replace: true,
                strict: true
            )
        ) { [weak self] result in
            guard let self else {
                return
            }
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(let seen):
                guard self.live(session)
                else {
                    return answer(AgentRefusal(code: "stopped", message: "Stopped in Search").said)
                }
                let since = Date()
                guard let at = seen["at"] as? [Double], PageHands.click(tab.web, at: at) else {
                    answer(AgentRefusal(code: "not_clicked", message: "The page had nowhere to click").said)
                    return
                }
                self
                    .settled(
                        tab,
                        session,
                        since: since,
                        from: before,
                        timeout: request["timeout"] as? Double ?? 10
                    ) { out in
                        var out = out
                        out["page"] = page
                        out["navigated"] = tab.address != before
                        answer(out)
                    }
            }
        }
    }

    private func type(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let (tab, _, snap, index) = try element(request, session, browser)
        let text = String((request["text"] as? String ?? "").prefix(10000))
        guard AgentRules.typeable(text) else {
            throw AgentRefusal(
                code: "bad_text",
                message: "No control characters but tab and newline",
                hint: "Use press for Enter, Tab or Escape."
            )
        }
        let replace = request["replace"] as? Bool ?? true
        func touch(_ how: String, _ text: String?, _ then: @escaping ([String: Any]) -> Void) {
            page(
                tab,
                session,
                PageScripts.touch(
                    key: Self.key,
                    snap: snap,
                    index: index,
                    how: how,
                    text: text,
                    replace: replace,
                    strict: true
                )
            ) { result in
                switch result {
                case .failure(let refusal):
                    answer(refusal.said)
                case .success(let out):
                    then(out)
                }
            }
        }
        func finish(_ out: [String: Any]) {
            guard request["submit"] as? Bool == true else {
                return answer(out)
            }
            let since = Date(), before = tab.address
            touch("submit", "") { [weak self] _ in
                self?
                    .settled(
                        tab,
                        session,
                        since: since,
                        from: before,
                        timeout: request["timeout"] as? Double ?? 10
                    ) { state in
                        answer(out.merging(state) { mine, _ in mine })
                    }
            }
        }
        if request["keys"] as? Bool == true {
            // Real key events, into the field once focused. A field in the
            // room off screen may take the focus; one in your window you
            // are looking at never takes it from you.
            touch("focus", text) { focused in
                let web = tab.web
                let tookRoom = web.window === PageRoom.shared.window
                if tookRoom {
                    web.window?.makeFirstResponder(web)
                }
                guard self.live(session) else {
                    if tookRoom {
                        SecureInput.resign(web)
                        SecureInput.scheduleRelease()
                    }
                    return answer(AgentRefusal(code: "stopped", message: "Stopped in Search").said)
                }
                PageHands.type(text, into: web)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    // Checked first, let go after: taking the keys away blurs
                    // the field, and a page's blur handler could change what
                    // the check reads.
                    touch("verify", focused["want"] as? String) { verified in
                        if tookRoom {
                            SecureInput.resign(web)
                            SecureInput.scheduleRelease()
                        }
                        finish(verified)
                    }
                }
            }
        } else {
            touch("set", text) { finish($0) }
        }
    }

    private func scroll(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        if request["element"] != nil {
            let (tab, _, snap, index) = try element(request, session, browser)
            page(
                tab,
                session,
                PageScripts.touch(
                    key: Self.key,
                    snap: snap,
                    index: index,
                    how: "scroll",
                    text: nil,
                    replace: true,
                    strict: true
                )
            ) { result in
                switch result {
                case .failure(let refusal):
                    answer(refusal.said)
                case .success(let out):
                    answer(out)
                }
            }
            return
        }
        let tab = try self.tab(request, session, browser, .drive)
        let dy = request["dy"] as? Double ?? 0
        let dx = request["dx"] as? Double ?? 0
        page(tab, session, PageScripts.scroll(dx: dx, dy: dy, to: request["to"] as? String)) { result in
            switch result {
            case .failure(let refusal):
                answer(refusal.said)
            case .success(let out):
                answer(out)
            }
        }
    }

    private func waitFor(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let tab = try self.tab(request, session, browser, .read)
        let timeout = min(max(request["timeout"] as? Double ?? 10, 0), 30)
        let condition: AgentRules.Condition
        switch AgentRules.condition(request, own: session.own.contains(tab.id)) {
        case .failure(let refusal):
            throw refusal
        case .success(let made):
            condition = made
        }
        if condition.none {
            settle(tab, session, timeout: timeout) { out in
                if out["timeout"] as? Bool == true {
                    answer(AgentRefusal(code: "timeout", message: "Still loading after \(Int(timeout)) s").said)
                } else {
                    answer(out)
                }
            }
            return
        }
        let began = Date()
        func look() {
            guard live(session) else {
                return
            }
            // On your tab nothing is asked of the page: its address and title
            // are Search's to know.
            let asked: (@escaping (Result<[String: Any], AgentRefusal>) -> Void) -> Void = condition.page.isEmpty
                ? { done in
                    done(.success(["met": true, "url": tab.address?.absoluteString ?? "", "title": tab.title]))
                }
                : { done in self.page(tab, session, PageScripts.check(condition.page), done) }
            asked { result in
                if case .success(let out) = result,
                   condition.met(
                       page: out["met"] as? Bool == true,
                       url: out["url"] as? String ?? "",
                       title: out["title"] as? String ?? ""
                   ) {
                    answer([
                        "met": true,
                        "page": session.handle(for: tab),
                        "url": AgentRules.url(out["url"] as? String ?? ""),
                        "title": out["title"] ?? "",
                        "waitedMs": Int(Date().timeIntervalSince(began) * 1000),
                    ])
                    return
                }
                if case .failure(let refusal) = result, ["bad_condition", "stopped"].contains(refusal.code) {
                    answer(refusal.said)
                    return
                }
                guard Date().timeIntervalSince(began) < timeout else {
                    answer(AgentRefusal(
                        code: "timeout",
                        message: "Not met within \(Int(timeout)) s",
                        hint: "Nothing was repeated. read_page to see where the page is."
                    ).said)
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { look() }
            }
        }
        look()
    }

    /// A picture of its own tab only, with every secret field and card
    /// form blacked out before it leaves.
    private func shot(
        _ request: [String: Any],
        _ session: AgentSession,
        _ browser: Browser,
        _ answer: @escaping ([String: Any]) -> Void
    ) throws {
        let tab = try self.tab(request, session, browser, .drive)
        let width = (request["width"] as? Double).map { min(max($0, 200), 2560) }
        let key = Self.key + "Hidden"
        // Put back whatever happens, alive or not: the page is yours too.
        func putBack() {
            tab.web.evaluateJavaScript(PageScripts.shown(key: key), in: nil, in: Web.world) { _ in }
        }
        // Hidden in the page for the time of the picture, so a scroll
        // between measuring and taking it can't uncover anything; the
        // boxes are painted over as well.
        page(tab, session, PageScripts.hidden(key: key)) { result in
            guard case .success(let found) = result else {
                putBack()
                if case .failure(let refusal) = result {
                    answer(refusal.said)
                }
                return
            }
            guard self.live(session) else {
                putBack()
                return answer(AgentRefusal(code: "stopped", message: "Stopped in Search").said)
            }
            PageHands.snapshot(tab.web, width: width) { taken in
                putBack()
                switch taken {
                case .failure(let error):
                    answer(AgentRefusal(code: "no_picture", message: error.localizedDescription).said)
                case .success(let rep):
                    let across = found["width"] as? Double ?? Double(rep.pixelsWide)
                    let scale = across > 0 ? Double(rep.pixelsWide) / across : 1
                    let boxes = (found["boxes"] as? [[Double]] ?? []).filter { $0.count == 4 }
                    guard let png = Self.blackedOut(rep, boxes: boxes, scale: scale) else {
                        answer(AgentRefusal(code: "no_picture", message: "No picture").said)
                        return
                    }
                    answer([
                        "png": png.base64EncodedString(),
                        "width": rep.pixelsWide,
                        "height": rep.pixelsHigh,
                        "blackedOut": boxes.count,
                        "page": session.handle(for: tab),
                    ])
                }
            }
        }
    }

    /// The picture as a PNG, with each box (top-left CSS pixels) painted
    /// over.
    static func blackedOut(_ rep: NSBitmapImageRep, boxes: [[Double]], scale: Double) -> Data? {
        guard !boxes.isEmpty else {
            return rep.representation(using: .png, properties: [:])
        }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.black.setFill()
        let height = Double(rep.pixelsHigh)
        // The context draws in points of the image's size; the boxes are in
        // pixels of the page.
        let points = rep.size.width > 0 ? rep.size.width / CGFloat(rep.pixelsWide) : 1
        for box in boxes {
            let x = box[0] * scale, y = box[1] * scale, w = box[2] * scale, h = box[3] * scale
            NSRect(x: x * points, y: (height - y - h) * points, width: w * points, height: h * points).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
