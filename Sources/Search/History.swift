import Combine
import Foundation

// Where you have been, so the field can finish the address for you. Kept in one
// small file next to the app's own settings, written a moment after a visit
// rather than on every keystroke.

struct Suggestion: Identifiable, Equatable {
    /// What you could type to get here, kept reversible for completion.
    let key: String
    let title: String
    let url: URL
    let kind: Kind
    /// Set when this is a page you already have open somewhere.
    var tab: UUID?
    /// Set when that open page is a pin, for the row to say so.
    var pinned = false

    enum Kind: Equatable {
        /// A page that is open right now.
        case open
        /// Somewhere you have actually been.
        case visited
        /// One of your bookmarks, the window's profile's.
        case bookmark
        /// One of the well-known addresses the field knows from the start.
        case known
        /// Not a place at all — words, and an engine to ask.
        case search
        /// Words the engine itself suggested, from what was typed so far
        /// (Settings › General › Suggestions from your search engine).
        case suggested
        /// Words you searched a site in the field for before, read from
        /// this window's history (SiteSearch.pastSearches).
        case searched
        /// A page open on another device, through Sync with iCloud
        /// (ICloudSync.offers).
        case elsewhere
        /// Not a place either: something the app itself does.
        case command(AddressCommand)

        var isCommand: Bool { if case .command = self { return true }; return false }
        /// A page to go to, rather than words to search for or a command.
        var isPlace: Bool {
            switch self {
            case .open, .visited, .bookmark, .known, .searched, .elsewhere: return true
            case .search, .suggested, .command: return false
            }
        }
    }

    func canBePickedWhileTyping(_ typed: String, ending: String?) -> Bool {
        ending == nil && kind.isPlace && Address.url(from: typed) == nil
    }

    /// A command's row can read the same as the search for the same word
    /// ("Settings" typed with its capital), and two rows can't share a name.
    var id: String {
        // Two groups can share a name: the row is the group it moves to.
        if case .command(.moveToGroup(let group, _)) = kind { return "command group " + group.uuidString }
        if kind.isCommand { return "command " + key }
        // A tab's name can be exactly the words typed to find it, and two
        // open tabs can have the same title. A row is the tab it takes you
        // to, not those words (otherwise ForEach can draw a search twice).
        if case .open = kind, let tab { return "open " + tab.uuidString }
        if case .search = kind { return "search " + History.identity(for: url) + " " + key }
        if case .suggested = kind { return "suggested " + key }
        // By the page: the same words searched on two sites are two rows.
        if case .searched = kind { return "searched " + History.identity(for: url) }
        if case .visited = kind { return History.identity(for: url) }
        if case .bookmark = kind { return History.identity(for: url) }
        if case .elsewhere = kind { return "elsewhere " + History.identity(for: url) }
        return key
    }

    /// A command goes nowhere, but the field still needs *a* URL to carry;
    /// `take` and `submit` read the kind first and never follow this one.
    @MainActor
    static func command(_ command: AddressCommand) -> Suggestion {
        Suggestion(key: command.title, title: "", url: URL(string: "about:blank")!, kind: .command(command))
    }
}

private struct Visit: Codable, Sendable {
    var url: String
    var key: String
    var title: String
    var count: Int
    var last: Date
}

private struct PageText: Sendable {
    let address: String
    let searchable: String
    let host: String
    let homepage: Bool
    let findable: String
    /// Prefixes its visits count for: host, host/team, host/team/api.
    let trail: [String]
    var weight = 0.0

    /// The title as `findable` holds it, lowercased, without lowercasing it again.
    var title: Substring {
        Substring(findable.utf8.dropLast(searchable.utf8.count + 1))
    }
}

private struct LoadedHistory: Sendable {
    var visits: [String: Visit] = [:]
    var pageText: [String: PageText] = [:]
    var weights: [String: Double] = [:]
    var visitedHosts: Set<String> = []
    var cleaned = false
    var corrupt = false
}

// Quitting may need the result before the main queue gets its turn. The work
// still runs off that queue; only the final write waits for it.
private final class HistoryLoad: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var loaded = LoadedHistory()

    init() { group.enter() }

    func finish(_ result: LoadedHistory) {
        lock.lock()
        loaded = result
        lock.unlock()
        group.leave()
    }

    func result() -> LoadedHistory {
        group.wait()
        lock.lock()
        defer { lock.unlock() }
        return loaded
    }
}

@MainActor
final class History: ObservableObject {
    private var visits: [String: Visit] = [:] {
        didSet {
            recentCache = nil
            guard !publishingLoad else { return }
            objectWillChange.send()
            noteRecent()
        }
    }
    /// Sent when the last few places have changed, for the History menu,
    /// once a turn at most. The menu bar is drawn from the window's changes,
    /// and passing on every change to the history — a background tab's
    /// title counting its unread mail, say — drew every window and the menu
    /// bar again for a list that was the same.
    let recentChanges = PassthroughSubject<Void, Never>()
    /// What the menu was last drawn from: which places, in order, and whether
    /// each had a title yet (an untitled one shows its address). Not the
    /// title itself: one that keeps ticking is the same list for the menu.
    private struct Shown: Equatable {
        let key: String
        let titled: Bool
    }
    private var recentShown: [Shown]?
    private var recentQueued = false
    private func noteRecent() {
        guard !recentQueued else { return }
        recentQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            recentQueued = false
            let now = recent().map { Shown(key: $0.key, titled: !$0.title.isEmpty) }
            guard now != recentShown else { return }
            recentShown = now
            recentChanges.send()
        }
    }
    /// The last few places, as the History menu lists them. The menu bar is
    /// drawn again whenever anything in the window changes — every key typed
    /// into the address field included — and sorting the whole history for
    /// it each time cost more than everything else a key press does.
    private var recentCache: [Trace]?
    /// Something in memory the file doesn't have yet.
    private var owed = false
    /// A write waiting out `save`'s pause.
    private var pausing = false
    /// Visits counted at most: far more than anyone makes, and room to add.
    static let mostVisits = 1_000_000_000
    /// Places kept: in the file, and in memory once a session has run long
    /// enough to be cut (see `prune`).
    nonisolated static let cap = 2_000
    /// How far memory may run past `cap` before it is cut back to it, so a
    /// busy day's browsing sorts the history once every few hundred pages
    /// and not once for each. Also how many of the newest places the cut
    /// keeps whatever they score.
    static let slack = 250
    /// These are derived once when a visit enters memory. Suggestions run on
    /// every keystroke, so neither URL parsing nor address formatting belongs
    /// in that loop.
    private var pageText: [String: PageText] = [:]
    /// Frecency under each address prefix, as of `epoch`, faded on reading.
    private var weights: [String: Double] = [:]
    private let epoch = Date()
    /// Frecency's month, in seconds.
    nonisolated private static let fading = 30.0 * 86_400
    /// A name the app merely knows: under one fresh visit.
    private static let knownWeight = log(1.5)
    private var visitedHosts: Set<String> = []

    /// Its file: history.json for Personal, one of its own for each other
    /// profile (see Profiles.swift).
    private let fileName: String
    /// Its profile deleted: nothing more is written.
    private var retired = false
    private var loading: HistoryLoad?
    private var duringLoad: [(History) -> Void] = []
    private var publishingLoad = false

    init(file: String = "history.json", read: @escaping @Sendable (URL) -> Data? = { try? Data(contentsOf: $0) }) {
        fileName = file
        load(read: read)
    }

    /// Its profile deleted: emptied, its file removed, and nothing written again.
    func retire() {
        retired = true
        visits = [:]
        pageText = [:]
        weights = [:]
        visitedHosts = []
        Disk.remove(file)
    }

    /// URL identity ignores fragments and a path's trailing slashes, as
    /// popularity does (`trail`), normalizes the scheme and host, and keeps
    /// the rest of the path and the query as spelled.
    nonisolated static func identity(for url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        parts.user = nil
        parts.password = nil
        parts.fragment = nil
        // x.com and x.com/, team/api and team/api/: one page each.
        while parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath.removeLast() }
        return parts.string ?? url.absoluteString
    }

    /// A page as it is kept: without a name and password written into its
    /// address. They were never part of which page it is, and the history
    /// file is no place for a password. Nil if they can't be taken off.
    nonisolated static func kept(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        guard parts.user != nil || parts.password != nil else { return url }
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    private static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    nonisolated private static func pageText(for url: URL, title: String = "") -> PageText {
        var shownURL = url
        if var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.fragment = nil
            shownURL = parts.url ?? url
        }
        let address = Address.editable(shownURL)
        let searchable = stripped(address)
        let host = (shownURL.host()?.lowercased() ?? "")
        let bareHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = shownURL.path()
        return PageText(
            address: address,
            searchable: searchable,
            host: bareHost,
            homepage: path.isEmpty || path == "/",
            findable: title.lowercased() + " " + searchable,
            trail: trail(of: searchable)
        )
    }

    nonisolated private static func trail(of searchable: String) -> [String] {
        let own = searchable.hasSuffix("/") ? String(searchable.dropLast()) : searchable
        let path = own.prefix { $0 != "?" && $0 != "#" }
        var trail = path.indices.filter { path[$0] == "/" }.map { String(path[..<$0]) }
        if path.endIndex < own.endIndex { trail.append(String(path)) }
        return trail + [own]
    }

    nonisolated static func stripped(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespaces).lowercased()
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
        }
        if text.hasPrefix("www.") { text = String(text.dropFirst(4)) }
        return text
    }

    private func remember(_ visit: Visit, url: URL? = nil) {
        guard let page = url ?? URL(string: visit.url) else { return }
        var text = History.pageText(for: page, title: visit.title)
        text.weight = weight(of: visit)
        if let old = pageText[visit.key] { credit(old, by: -old.weight) }
        credit(text, by: text.weight)
        pageText[visit.key] = text
        if !text.host.isEmpty { visitedHosts.insert(text.host) }
    }

    private func weight(of visit: Visit) -> Double {
        Double(visit.count) * exp(visit.last.timeIntervalSince(epoch) / History.fading)
    }

    private func credit(_ text: PageText, by weight: Double) {
        for prefix in text.trail {
            let had = weights[prefix] ?? 0
            let now = had + weight
            // Taking the last page's share back out leaves nothing, or a
            // crumb of rounding, and either way the prefix is no longer
            // anyone's: left in, every address ever visited keeps a key here.
            weights[prefix] = now > had * 1e-9 ? now : nil
        }
    }

    private func forgetText(for key: String) {
        if let old = pageText[key] { credit(old, by: -old.weight) }
        let host = pageText.removeValue(forKey: key)?.host
        guard let host, !host.isEmpty,
              !pageText.values.contains(where: { $0.host == host })
        else { return }
        visitedHosts.remove(host)
    }

    nonisolated private static func homepage(of url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.user = nil
        parts.password = nil
        parts.percentEncodedPath = "/"
        parts.percentEncodedQuery = nil
        parts.fragment = nil
        return parts.url
    }

    // MARK: - writing

    func record(_ url: URL, title: String, at now: Date = Date()) {
        if loading != nil { duringLoad.append { $0.record(url, title: title, at: now) } }
        guard History.isWeb(url), let url = History.kept(url) else { return }
        let key = History.identity(for: url)
        guard !key.isEmpty else { return }
        let text = History.pageText(for: url)

        // Reading a deep page is also, in the way that matters here, another
        // visit to the site. Without this, typing three letters offers the
        // article you happened to open last week rather than the front page —
        // and nobody types a domain meaning to land halfway down it.
        if !text.homepage, let homeURL = History.homepage(of: url) {
            let root = History.identity(for: homeURL)
            var home = visits[root] ?? Visit(
                url: homeURL.absoluteString, key: root, title: "", count: 0, last: now
            )
            home.count = min(History.mostVisits, home.count + 1)
            home.last = now
            visits[root] = home
            remember(home, url: homeURL)
        }

        if var seen = visits[key] {
            seen.count = min(History.mostVisits, seen.count + 1)
            seen.last = now
            seen.url = url.absoluteString
            if !title.isEmpty { seen.title = title }
            visits[key] = seen
        } else {
            visits[key] = Visit(
                url: url.absoluteString,
                key: key,
                title: title,
                count: 1,
                last: now
            )
        }
        if let seen = visits[key] { remember(seen, url: url) }
        prune()
        save()
    }

    /// Memory is cut back to `cap` places once it is `slack` past it: otherwise
    /// a session that never restarts holds, and the field scans on every key,
    /// every page it has ever seen. The newest `slack` places stay whatever
    /// they score — a page opened a minute ago scores about 1, under any older
    /// page visited twice, and it must not leave the History window and the
    /// field while it is still the page you are on. The rest of the cap goes
    /// to the highest `score`, the order the file keeps (see `write`, which
    /// holds the file to the top `cap` alone). What goes takes its text and
    /// its share of every prefix with it.
    private func prune() {
        guard visits.count > History.cap + History.slack else { return }
        let now = Date()
        let newest = visits.values.sorted { $0.last > $1.last }.prefix(History.slack)
        var kept = Set(newest.map(\.key))
        let best = History.ranked(visits.values.filter { !kept.contains($0.key) }, now: now)
            .prefix(History.cap - History.slack)
        kept.formUnion(best.map(\.key))
        let dropped = Set(visits.keys).subtracting(kept)
        visits = visits.filter { kept.contains($0.key) }
        for key in dropped {
            if let old = pageText.removeValue(forKey: key) { credit(old, by: -old.weight) }
        }
        // Once, not as each page goes: asking whether another page still has
        // the host, for each of a few hundred, would scan the rest each time.
        visitedHosts = Set(pageText.values.lazy.map(\.host).filter { !$0.isEmpty })
    }

    /// Somewhere another browser has been. Counted as it was counted there,
    /// so a site visited daily for a year outranks one seen once — the day
    /// you switch, the field already knows you.
    func take(_ url: URL, title: String, count: Int, last: Date) {
        if loading != nil { duringLoad.append { $0.take(url, title: title, count: count, last: last) } }
        guard History.isWeb(url), let url = History.kept(url) else { return }
        let key = History.identity(for: url)
        guard !key.isEmpty else { return }
        if var seen = visits[key] {
            // The larger of the two, not their sum: the same browser brought
            // in again must not count every visit twice.
            seen.count = min(History.mostVisits, max(seen.count, count))
            if last > seen.last { seen.last = last }
            if seen.title.isEmpty { seen.title = title }
            visits[key] = seen
            remember(seen, url: url)
        } else {
            let visit = Visit(url: url.absoluteString, key: key, title: title, count: min(max(count, 0), History.mostVisits), last: last)
            visits[key] = visit
            remember(visit, url: url)
        }
        prune()
    }

    /// After a batch of `take`s.
    func settle() { save() }

    /// `run` once this history is read from its file: now, if it is.
    private func whenLoaded(_ run: @escaping (History) -> Void) {
        if loading != nil { duringLoad.append(run) } else { run(self) }
    }

    /// Every visit `other` keeps, taken in as an import takes them, once
    /// both are read (see Spaces.seedHistories).
    func takeAll(from other: History) {
        other.whenLoaded { source in
            let visits = Array(source.visits.values)
            self.whenLoaded { history in
                for visit in visits {
                    guard let url = URL(string: visit.url) else { continue }
                    history.take(url, title: visit.title, count: visit.count, last: visit.last)
                }
                history.settle()
            }
        }
    }

    /// A page's title usually lands a beat after the page does.
    func retitle(_ url: URL, _ title: String) {
        if loading != nil { duringLoad.append { $0.retitle(url, title) } }
        let key = History.identity(for: url)
        guard !title.isEmpty, var seen = visits[key], seen.title != title else { return }
        // The last few places stay worked out: only this one's title changed.
        // Unless it was a front door with no title, which the list leaves
        // out until it has one: then it may belong in it now.
        let first = seen.title.isEmpty
        let joins = first && pageText[key]?.homepage == true
        seen.title = title
        let cached = joins ? nil : recentCache
        visits[key] = seen
        recentCache = cached?.map { trace in
            trace.key == key
                ? Trace(key: key, address: trace.address, title: title, url: trace.url, last: trace.last, count: trace.count)
                : trace
        }
        remember(seen)
        // Only the title a page lands with is written at once. One that keeps
        // changing after it — an inbox counting its mail — would rewrite the
        // whole file each time, so it waits for the next visit's write, or
        // for quitting.
        if first { save() } else { owed = true }
    }

    /// How far back Clear History reaches: Safari's choices (#1835), then Brave's, and a custom start.
    enum Span: String, CaseIterable, Identifiable {
        case lastHour
        case today
        case todayAndYesterday
        case lastDay
        case lastWeek
        case lastMonth
        case all
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .lastHour: return "The last hour"
            case .today: return "Today"
            case .todayAndYesterday: return "Today and yesterday"
            case .lastDay: return "Last 24 hours"
            case .lastWeek: return "Last 7 days"
            case .lastMonth: return "Last 30 days"
            case .all: return "All history"
            case .custom: return "Custom…"
            }
        }

        /// The earliest moment cleared, or nil for all history or an unset custom date.
        func cutoff(now: Date = Date(), calendar: Calendar = .current, custom: Date? = nil) -> Date? {
            switch self {
            case .lastHour:
                return now.addingTimeInterval(-3600)
            case .today:
                return calendar.startOfDay(for: now)
            case .todayAndYesterday:
                let startOfToday = calendar.startOfDay(for: now)
                return calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
            case .lastDay:
                return now.addingTimeInterval(-86_400)
            case .lastWeek:
                return calendar.date(byAdding: .day, value: -7, to: now) ?? now.addingTimeInterval(-7 * 86_400)
            case .lastMonth:
                return calendar.date(byAdding: .day, value: -30, to: now) ?? now.addingTimeInterval(-30 * 86_400)
            case .all:
                return nil
            case .custom:
                return custom
            }
        }
    }

    func forget() {
        if loading != nil { duringLoad.append { $0.forget() } }
        visits = [:]
        pageText = [:]
        weights = [:]
        visitedHosts = []
        save()
    }

    /// Forgets every visit recorded at or after `cutoff` (or all visits when
    /// `cutoff` is nil), along with those pages' cached icons (#1835).
    func forget(since cutoff: Date?) {
        guard let cutoff else {
            forget()
            return
        }
        if loading != nil { duringLoad.append { $0.forget(since: cutoff) } }
        removeVisits(visits.values.filter { $0.last >= cutoff })
    }

    /// A selection and a time range both remove a batch. Keep a single
    /// removal cheap, and publish once after all the indexes agree.
    /// `iconless` are hidden homes taken along: a site's "/" icon also
    /// stands for the whole site (imported, or kept from before pages),
    /// and bookmarks wear it, so it stays.
    private func removeVisits(_ doomed: [Visit], iconless: Set<String> = []) {
        guard !doomed.isEmpty else { return }
        if doomed.count == 1 {
            let visit = doomed[0]
            if !iconless.contains(visit.key), let url = URL(string: visit.url) { Favicons.shared.forget(url) }
            forgetText(for: visit.key)
            visits[visit.key] = nil
            save()
            return
        }
        for visit in doomed {
            if !iconless.contains(visit.key), let url = URL(string: visit.url) { Favicons.shared.forget(url) }
            if let old = pageText.removeValue(forKey: visit.key) { credit(old, by: -old.weight) }
        }
        // As in prune(), rebuild the host set once. Publish the completed change
        // after the remaining pages and their address field weights agree.
        let removed = Set(doomed.map(\.key))
        visitedHosts = Set(pageText.values.lazy.map(\.host).filter { !$0.isEmpty })
        visits = visits.filter { !removed.contains($0.key) }
        save()
    }

    /// Everywhere you have been, newest first, for the window that shows it.
    struct Trace: Identifiable, Equatable {
        let key: String
        /// A reversible address for display; `key` is the stable URL identity.
        let address: String
        let title: String
        let url: URL
        let last: Date
        let count: Int

        var id: String { key }
    }

    func everything(matching typed: String = "") -> [Trace] {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return visits.values
            // Every visit to a page also credits its domain, so the address
            // field can offer the front door. Those credits have no title of
            // their own, and in a list of where you have been they are a second
            // copy of every line.
            .filter { visit in
                !(visit.title.isEmpty && pageText[visit.key]?.homepage == true)
            }
            .filter {
                needle.isEmpty
                    || pageText[$0.key].map { $0.searchable.contains(needle) || $0.title.contains(needle) } == true
            }
            .sorted { $0.last > $1.last }
            .compactMap { visit in
                URL(string: visit.url).map {
                    Trace(
                        key: visit.key,
                        address: pageText[visit.key]?.address ?? visit.key,
                        title: visit.title,
                        url: $0,
                        last: visit.last,
                        count: visit.count
                    )
                }
            }
    }

    /// The page `everything()` lists at exactly this address, found by its
    /// key rather than by listing every page.
    func trace(at address: String) -> Trace? {
        guard let url = URL(string: address), let visit = visits[History.identity(for: url)],
              !(visit.title.isEmpty && pageText[visit.key]?.homepage == true),
              let kept = URL(string: visit.url), kept.absoluteString == address
        else { return nil }
        return Trace(key: visit.key, address: pageText[visit.key]?.address ?? visit.key, title: visit.title,
                     url: kept, last: visit.last, count: visit.count)
    }

    func forget(_ key: String) {
        forget(keys: [key])
    }

    /// The page at `address`, however it is spelled and whether or not the
    /// list shows it: a front door with no title is offered in the field all
    /// the same. By its key, so one still being read from the file goes too.
    func forget(at address: String) {
        guard let url = URL(string: address) else { return }
        forget(keys: [History.identity(for: url)])
    }

    /// Every visit from `start` to `end`, both included, in one batch: the
    /// front doors the list leaves out too, as `forget(since:)` takes them,
    /// but with the icon a bookmark may wear left.
    func forget(from start: Date, to end: Date) {
        if loading != nil { duringLoad.append { $0.forget(from: start, to: end) } }
        let doomed = visits.values.filter { $0.last >= start && $0.last <= end }
        let keys = Set(doomed.map(\.key))
        // As in forget(keys:): not told from half a history.
        let homes = loading == nil ? unreferencedHomes(removing: keys).subtracting(keys) : []
        let hidden = doomed.filter { $0.title.isEmpty && pageText[$0.key]?.homepage == true }.map(\.key)
        removeVisits(doomed + homes.compactMap { visits[$0] }, iconless: homes.union(hidden))
    }

    /// A deep page also gave its home a visit that the History list hides.
    /// Remove that credit with the last page that could have earned it.
    /// A named home is a visit of its own. Use the full home key here:
    /// the host shown in the field folds www, schemes and ports together.
    private func unreferencedHomes(removing keys: Set<String>) -> Set<String> {
        func homeKey(_ key: String) -> String? {
            guard let url = URL(string: key), let home = History.homepage(of: url) else { return nil }
            return History.identity(for: home)
        }

        var candidates = Set<String>()
        var hosts = Set<String>()
        for key in keys {
            guard let text = pageText[key], !text.homepage, let home = homeKey(key),
                  visits[home]?.title.isEmpty == true else { continue }
            candidates.insert(home)
            hosts.insert(text.host)
        }
        guard !candidates.isEmpty else { return [] }
        for (key, text) in pageText where !text.homepage && hosts.contains(text.host) && !keys.contains(key) {
            if let home = homeKey(key) { candidates.remove(home) }
            if candidates.isEmpty { break }
        }
        return candidates
    }

    func forget(keys selected: Set<String>) {
        // Replay the original selection against the full history. A page
        // still on disk might be keeping the same home in the field.
        let homes = loading == nil ? unreferencedHomes(removing: selected).subtracting(selected) : []
        let keys = selected.union(homes)
        if keys.isEmpty { return }
        if loading != nil { duringLoad.append { $0.forget(keys: keys) } }
        removeVisits(keys.compactMap { visits[$0] }, iconless: homes)
    }

    /// The last eight places, newest first; worked out again only once the
    /// history has changed.
    func recent() -> [Trace] {
        if let recentCache { return recentCache }
        // One pass keeping the newest eight, as `everything()` would list
        // them, rather than sorting the whole history and making a Trace of
        // every visit for the first eight of them.
        var newest: [(visit: Visit, url: URL)] = []
        for visit in visits.values where !(visit.title.isEmpty && pageText[visit.key]?.homepage == true) {
            if newest.count == 8, let last = newest.last, visit.last <= last.visit.last { continue }
            guard let url = URL(string: visit.url) else { continue }
            let at = newest.firstIndex { visit.last > $0.visit.last } ?? newest.count
            newest.insert((visit, url), at: at)
            if newest.count > 8 { newest.removeLast() }
        }
        let made = newest.map { visit, url in
            Trace(key: visit.key, address: pageText[visit.key]?.address ?? visit.key, title: visit.title,
                  url: url, last: visit.last, count: visit.count)
        }
        recentCache = made
        return made
    }

    // MARK: - reading

    /// Best matches first: `score = fit × log(2 + popularity)`.
    func suggestions(for typed: String, limit: Int = 5) -> [Suggestion] {
        let needle = strip(typed)
        // An empty field proposes nothing. A list of guesses in front of
        // someone who has not yet said what they want is noise, and it is in
        // the way of the one thing they came here to do.
        guard !needle.isEmpty else { return [] }

        let bytes = Array(needle.utf8)
        let words = needle.split(whereSeparator: \.isWhitespace).map { Array($0.utf8) }
        let fade = exp(-Date().timeIntervalSince(epoch) / History.fading)
        // Only the best few are kept while scanning, in order, and only those
        // become suggestions. Making one for every match in a big history,
        // only to sort them all and keep five, was work thrown away each key.
        var best: [(Suggestion, Double)] = []
        // Higher first, then the shorter key, then whichever came first: the
        // order a stable sort of every match would have left them in.
        func ahead(_ score: Double, _ key: String, of other: (Suggestion, Double)) -> Bool {
            score == other.1 ? key.utf8.count < other.0.key.utf8.count : score > other.1
        }
        func offer(_ key: String, _ score: Double, _ make: () -> Suggestion?) {
            if best.count == limit, let last = best.last, !ahead(score, key, of: last) { return }
            guard let made = make() else { return }
            best.insert((made, score), at: best.firstIndex { ahead(score, key, of: $0) } ?? best.endIndex)
            if best.count > limit { best.removeLast() }
        }
        func visited(_ visit: Visit, _ text: PageText, _ fit: Double) {
            let popularity = max(0, (text.trail.last.flatMap { weights[$0] } ?? 0) * fade)
            offer(text.address, fit * log(2 + popularity)) {
                URL(string: visit.url).map { Suggestion(key: text.address, title: visit.title, url: $0, kind: .visited) }
            }
        }
        func known(_ site: (host: String, title: String, findable: String), _ fit: Double) {
            offer(site.host, fit * History.knownWeight) {
                URL(string: "https://" + site.host).map { Suggestion(key: site.host, title: site.title, url: $0, kind: .known) }
            }
        }

        for (key, text) in pageText {
            guard History.holds(words, text.findable),
                  let fit = History.fit(bytes, words, address: text.searchable, findable: text.findable),
                  let visit = visits[key]
            else { continue }
            visited(visit, text, fit)
        }
        for site in History.knownText where !visitedHosts.contains(site.host) {
            guard History.holds(words, site.findable),
                  let fit = History.fit(bytes, words, address: site.host, findable: site.findable)
            else { continue }
            known(site, fit)
        }

        // Room left: a typo (#762), fit 1. Only words of four or more letters can slip.
        guard best.count < limit, needle.count >= 4 else { return best.map(\.0) }
        let fuzzy = words.map(Fuzzy.Word.init)
        guard fuzzy.contains(where: \.allowsTypo) else { return best.map(\.0) }
        for (key, text) in pageText {
            guard Fuzzy.match(fuzzy, in: text.findable) == 0, let visit = visits[key] else { continue }
            visited(visit, text, 1)
        }
        for site in History.knownText where !visitedHosts.contains(site.host) {
            guard Fuzzy.match(fuzzy, in: site.findable) == 0 else { continue }
            known(site, 1)
        }

        return best.map(\.0)
    }

    /// Every word somewhere in the page.
    nonisolated private static func holds(_ words: [[UInt8]], _ findable: String) -> Bool {
        var findable = findable
        return findable.withUTF8 { text in words.allSatisfy { Fuzzy.contains(text, $0) } }
    }

    /// 4 address starts with it, 3 a word of the host does, 2 every word
    /// starts a word of title or address, 1 found inside a word. Title and
    /// path from three letters: "ui" is in nearly every page.
    nonisolated private static func fit(_ needle: [UInt8], _ words: [[UInt8]], address: String, findable: String) -> Double? {
        var address = address, findable = findable
        if let named = address.withUTF8({ text -> Double? in
            if text.starts(with: needle) { return 4 }
            let end = text.firstIndex { [UInt8(ascii: "/"), UInt8(ascii: "?"), UInt8(ascii: "#")].contains($0) } ?? text.endIndex
            return Fuzzy.startsWord(needle, in: UnsafeBufferPointer(rebasing: text[..<end])) ? 3 : nil
        }) {
            return named
        }
        guard needle.count >= 3 else { return nil }
        return findable.withUTF8 { text in words.allSatisfy { Fuzzy.startsWord($0, in: text) } ? 2 : 1 }
    }

    /// How often each site has been visited, for site search to weigh one
    /// against another (SiteSearch.match): every page on its host and the
    /// host's subdomains, or under its path for one like google.com/maps —
    /// so a site counts at least as often as any part of it.
    func visits(to sites: [String]) -> [String: Int] {
        let wanted = Set(sites).map { site -> (site: String, host: String, path: String) in
            let bare = site.lowercased().hasPrefix("www.") ? String(site.lowercased().dropFirst(4)) : site.lowercased()
            let host = bare.split(separator: "/", maxSplits: 1).first.map(String.init) ?? bare
            return (site, host, String(bare.dropFirst(host.count)))
        }
        var counts: [String: Int] = [:]
        for visit in visits.values {
            guard let text = pageText[visit.key] else { continue }
            for one in wanted where text.host == one.host || text.host.hasSuffix("." + one.host) {
                if !one.path.isEmpty {
                    guard text.searchable.hasPrefix(one.host + one.path) else { continue }
                    let rest = text.searchable.dropFirst(one.host.count + one.path.count)
                    guard rest.first.map({ "/?#".contains($0) }) ?? true else { continue }
                }
                counts[one.site, default: 0] = min(History.mostVisits, counts[one.site, default: 0] + visit.count)
            }
        }
        return counts
    }

    /// What the field should draw greyed out after the caret: the rest of the
    /// best match, or nothing if it doesn't carry on from what was typed.
    func completion(for typed: String, among options: [Suggestion]) -> String? {
        guard !typed.isEmpty else { return nil }
        // One letter finishes only the top row, and only when it is the
        // front door of a site you have been to: "x" becomes x.com, as in
        // Safari and Chrome (#696). A room inside a site, a name the app
        // merely knows, or a lower row waits for a second letter.
        let single = typed.count == 1
        if single, let first = options.first?.kind, first != .visited { return nil }
        for option in single ? Array(options.prefix(1)) : options {
            for (key, target) in History.endings(of: option) {
                guard key.count >= typed.count else { continue }
                if single, key.contains("/") || key.contains("?") || key.contains("#") { continue }
                let prefix = String(key.prefix(typed.count))
                guard prefix.caseInsensitiveCompare(typed) == .orderedSame else { continue }
                let rest = String(key.dropFirst(typed.count))
                guard let completed = Address.url(from: typed + rest),
                      History.identity(for: completed) == target
                else { continue }
                return rest.isEmpty ? nil : rest
            }
        }
        return nil
    }

    /// Where Return goes once the grey ending has finished the field: the
    /// row it was finished from, at that row's own address, as a click on
    /// the row goes. "youtube" finished as youtube.com from a visit to
    /// www.youtube.com went to https://youtube.com and was sent on by the
    /// site, and YouTube then drew its page as if signed out while a click
    /// on the same row came in signed in. Nil when no row reads exactly as
    /// the field does, and the words are taken as an address as before.
    static func finishedPlace(_ completed: String, among options: [Suggestion]) -> URL? {
        let text = completed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let places = options.filter { $0.kind != .open && $0.kind != .elsewhere && !$0.kind.isCommand && $0.tab == nil }
        // The order the ending was looked for in: history, then bookmarks.
        for option in places.filter({ $0.kind != .bookmark }) + places.filter({ $0.kind == .bookmark }) {
            for (key, target) in endings(of: option) where key.caseInsensitiveCompare(text) == .orderedSame {
                guard let typed = Address.url(from: key), identity(for: typed) == target else { continue }
                return option.url
            }
        }
        return nil
    }

    /// What a row can be finished as, and the page that has to come of it.
    /// Its address as shown; and for a www site, the name without the www,
    /// as the field always finished it: "app" still becomes apple.com, and
    /// the site sends you on to its www. Only the www is let go of: the
    /// scheme, the port and the path's case still have to come out the same.
    private static func endings(of option: Suggestion) -> [(String, String)] {
        var found = [(option.key, identity(for: option.url))]
        if option.key.lowercased().hasPrefix("www."),
           var parts = URLComponents(url: option.url, resolvingAgainstBaseURL: false),
           let host = parts.host, host.lowercased().hasPrefix("www.") {
            parts.host = String(host.dropFirst(4))
            if let bare = parts.url { found.append((String(option.key.dropFirst(4)), identity(for: bare))) }
        }
        return found
    }

    nonisolated private static func score(_ visit: Visit, now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(visit.last) / 86_400)
        return Double(visit.count) * exp(-days / 30)
    }

    /// Highest score first. Each page is scored once, not on every compare.
    nonisolated private static func ranked<S: Sequence>(_ visits: S, now: Date) -> [Visit] where S.Element == Visit {
        visits.map { ($0, score($0, now: now)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private func strip(_ typed: String) -> String { History.stripped(typed) }

    // MARK: - the file

    private var file: URL { Store.file(fileName).standardizedFileURL }

    private func load(read: @escaping @Sendable (URL) -> Data?) {
        let job = HistoryLoad()
        loading = job
        let file = file, epoch = epoch, mostVisits = History.mostVisits
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            job.finish(History.read(file, epoch: epoch, mostVisits: mostVisits, read: read))
            DispatchQueue.main.async { [weak self] in self?.loaded(job) }
        }
    }

    nonisolated private static func read(_ file: URL, epoch: Date, mostVisits: Int, read: (URL) -> Data?) -> LoadedHistory {
        var result = LoadedHistory()
        guard let data = read(file) else { return result }
        guard let list = try? JSONDecoder().decode([Visit].self, from: data) else {
            result.corrupt = true
            return result
        }
        // Keys written by an older Search can meet under the new rule:
        // they are merged, never trusted to be unique.
        var loaded = Dictionary(list.map { saved in
            var visit = saved
            // A count from a file edited by hand is held to a sane range,
            // so adding to it can't overflow.
            visit.count = min(max(visit.count, 0), mostVisits)
            if let url = URL(string: visit.url) {
                // An address kept with a name and password in it, by a Search
                // from before they were taken off, loses them here.
                if let clean = History.kept(url), clean.absoluteString != visit.url {
                    visit.url = clean.absoluteString
                    result.cleaned = true
                }
                visit.key = History.identity(for: url)
            }
            return (visit.key, visit)
        }, uniquingKeysWith: { History.merged($0, $1, mostVisits: mostVisits) })
        History.rehomeCredits(&loaded, mostVisits: mostVisits)
        result.visits = loaded
        for visit in loaded.values {
            guard let url = URL(string: visit.url) else { continue }
            var text = History.pageText(for: url, title: visit.title)
            text.weight = Double(visit.count) * exp(visit.last.timeIntervalSince(epoch) / History.fading)
            for prefix in text.trail { result.weights[prefix, default: 0] += text.weight }
            result.pageText[visit.key] = text
            if !text.host.isEmpty { result.visitedHosts.insert(text.host) }
        }
        return result
    }

    private func loaded(_ job: HistoryLoad) {
        guard loading === job else { return }
        let result = job.result()
        loading = nil
        guard !retired else { duringLoad = []; return }
        if result.corrupt { Store.quarantine(file) }
        publishingLoad = true
        pageText = result.pageText
        weights = result.weights
        visitedHosts = result.visitedHosts
        visits = result.visits
        // Mutations are also shown as they happen; replaying them over the
        // file keeps their order, including a clear followed by a new visit.
        let pending = duringLoad
        duringLoad = []
        for change in pending { change(self) }
        publishingLoad = false
        objectWillChange.send()
        noteRecent()
        // And written without them now, not at the next visit (Security).
        if result.cleaned || owed { save() }
    }

    /// The same page twice: its visits added up, the latest date, and a
    /// title if either had one.
    nonisolated private static func merged(_ a: Visit, _ b: Visit, mostVisits: Int) -> Visit {
        var kept = a.last >= b.last ? a : b
        kept.count = min(mostVisits, a.count.addingReportingOverflow(b.count).overflow ? mostVisits : a.count + b.count)
        if kept.title.isEmpty { kept.title = a.last >= b.last ? b.title : a.title }
        return kept
    }

    /// Before 1.0.4, every deep page also credited https:// and its host
    /// without www, whatever the scheme, port or www the page was on. Such a
    /// credit, with no title and nothing else on its own origin, moves to the
    /// front door its pages actually used: left where it was, it would be
    /// offered next to the one new visits credit, the same site twice.
    nonisolated private static func rehomeCredits(_ visits: inout [String: Visit], mostVisits: Int) {
        // Visits per front door, by host without www, from the deeper pages.
        var doors: [String: [String: Int]] = [:]
        var homes: [String: URL] = [:]
        for visit in visits.values {
            guard let url = URL(string: visit.url), let host = url.host()?.lowercased(),
                  !(url.path().isEmpty || url.path() == "/"),
                  let home = homepage(of: url)
            else { continue }
            let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let door = identity(for: home)
            doors[bare, default: [:]][door, default: 0] += visit.count
            homes[door] = home
        }
        for (key, credit) in visits {
            guard credit.title.isEmpty,
                  let url = URL(string: credit.url),
                  url.scheme == "https", url.port == nil, url.query() == nil,
                  url.path().isEmpty || url.path() == "/",
                  let host = url.host()?.lowercased(), !host.hasPrefix("www."),
                  let used = doors[host], used[key] == nil,
                  let door = used.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key,
                  let doorURL = homes[door]
            else { continue }
            visits[key] = nil
            let moved = Visit(url: doorURL.absoluteString, key: door, title: "", count: credit.count, last: credit.last)
            visits[door] = visits[door].map { merged($0, moved, mostVisits: mostVisits) } ?? moved
        }
    }

    /// Coalesced: a busy minute of browsing writes the file once, not thirty
    /// times, and never on the main thread.
    private func save() {
        owed = true
        guard !pausing, !retired else { return }
        pausing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.pausing = false
            self?.write(now: false)
        }
    }

    /// Quitting: whatever the file doesn't have yet — the write still waiting
    /// out `save`'s pause, a title that changed since — made before the
    /// process ends rather than never.
    func flush() {
        if let loading { loaded(loading) }
        write(now: true)
    }

    /// Whatever the file holds, read in now if it is still being read: for
    /// an export, which must not save a space's history half-loaded (or
    /// empty, the first time it is asked for).
    func settleLoad() {
        if let loading { loaded(loading) }
    }

    private func write(now: Bool) {
        guard loading == nil else { return }
        guard owed else { return }
        owed = false
        guard !retired else { return }
        let date = Date()
        // A cap, so the file can't grow without end. What goes is what has
        // been visited least and longest ago. Memory also keeps its newest
        // places through a session (see `prune`), so the file cuts to the cap
        // by score on its own.
        let snapshot = visits
        Disk.write(file, now: now) {
            let list = Array(History.ranked(snapshot.values, now: date).prefix(History.cap))
            return try? JSONEncoder().encode(list)
        }
    }

    /// Somewhere to start on the first day, before there is any history to go
    /// on. Ranked below anything actually visited, and dropped from the list
    /// the moment you have been there yourself.
    private static let known: [(String, String)] = [
        ("google.com", "Google"), ("mail.google.com", "Gmail"),
        ("drive.google.com", "Google Drive"), ("calendar.google.com", "Google Calendar"),
        ("maps.google.com", "Google Maps"), ("youtube.com", "YouTube"),
        ("github.com", "GitHub"), ("figma.com", "Figma"), ("vercel.com", "Vercel"),
        ("notion.so", "Notion"), ("linear.app", "Linear"), ("slack.com", "Slack"),
        ("discord.com", "Discord"), ("x.com", "X"), ("linkedin.com", "LinkedIn"),
        ("instagram.com", "Instagram"), ("reddit.com", "Reddit"),
        ("news.ycombinator.com", "Hacker News"), ("stackoverflow.com", "Stack Overflow"),
        ("claude.ai", "Claude"), ("chatgpt.com", "ChatGPT"),
        ("dribbble.com", "Dribbble"), ("behance.net", "Behance"),
        ("awwwards.com", "Awwwards"), ("mobbin.com", "Mobbin"),
        ("siteinspire.com", "SiteInspire"), ("are.na", "Are.na"),
        ("pinterest.com", "Pinterest"), ("framer.com", "Framer"),
        ("webflow.com", "Webflow"), ("developer.apple.com", "Apple Developer"),
        ("swift.org", "Swift"), ("npmjs.com", "npm"), ("supabase.com", "Supabase"),
        ("stripe.com", "Stripe"), ("shopify.com", "Shopify"),
        ("cloudflare.com", "Cloudflare"), ("netlify.com", "Netlify"),
        ("apple.com", "Apple"), ("spotify.com", "Spotify"), ("netflix.com", "Netflix"),
        ("wikipedia.org", "Wikipedia"), ("deepl.com", "DeepL"), ("loom.com", "Loom"),
        ("amazon.fr", "Amazon"), ("leboncoin.fr", "leboncoin"), ("lemonde.fr", "Le Monde"),
    ]

    /// The same, prepared once for the looser search.
    private static let knownText = known.map { host, title in
        (host: host, title: title, findable: title.lowercased() + " " + host)
    }
}
