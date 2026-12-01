import AppKit
import Foundation
import WebKit

// A sign-in kept as a session cookie (no expiry) lasts until the browser
// quits — in WebKit's network process, in memory only: nothing of it reaches
// the disk, so every relaunch signed you out of every site that keeps its
// sign-in that way, with the tabs coming back on their pages. Chrome and
// Safari bring session cookies back with the tabs they restore; so does
// Search now.
//
// What is kept: each store's session cookies, as they stand a moment after
// the last change, in a file of their own in Search's folder (readable by
// this user alone, left out of backups, never synced). What is brought back:
// the same cookies, as session cookies still, before the first page is
// loaded into the store (Store.network). Private tabs have no store on disk
// and keep nothing; "Sign out of everything" and a deleted space or profile
// take the file with the cookies.
//
// Not kept: partitioned cookies (a site framed in another: HTTPCookie lists
// them with a "StoragePartition" property), cookies the store would refuse
// (a Secure cookie for a plain http page), anything saved more than two
// weeks ago, and nothing at all while Search starts with a fresh window.

struct SavedCookie: Codable, Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var secure: Bool
    var httpOnly: Bool
    var sameSite: String?

    /// A session cookie worth keeping, or nil: one with an expiry is the
    /// store's own to keep, a partitioned one can't be set back as it was.
    init?(_ cookie: HTTPCookie) {
        guard cookie.isSessionOnly, cookie.expiresDate == nil,
              cookie.properties?[HTTPCookiePropertyKey("StoragePartition")] == nil,
              cookie.properties?[HTTPCookiePropertyKey("Partitioned")] == nil,
              !cookie.name.isEmpty else { return nil }
        name = cookie.name
        value = cookie.value
        domain = cookie.domain
        path = cookie.path
        secure = cookie.isSecure
        httpOnly = cookie.isHTTPOnly
        sameSite = cookie.sameSitePolicy?.rawValue
    }

    /// The cookie again, a session cookie as it was.
    var cookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: value, .domain: domain, .path: path.isEmpty ? "/" : path,
        ]
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let sameSite { properties[.sameSitePolicy] = sameSite }
        return HTTPCookie(properties: properties)
    }
}

struct SavedCookies: Codable, Equatable {
    var saved: Date
    var cookies: [SavedCookie]

    /// Two weeks: a file nothing has changed for longer than that is from a
    /// browser nobody has used, and what it holds is for the next sign-in.
    static let keepFor: TimeInterval = 14 * 24 * 3600

    /// What to keep of a store's cookies now: the session ones, in a stable
    /// order, so an unchanged jar is an unchanged file.
    static func keeping(_ all: [HTTPCookie], at date: Date = Date()) -> SavedCookies {
        let mine = all.compactMap(SavedCookie.init)
            .sorted { ($0.domain, $0.path, $0.name) < ($1.domain, $1.path, $1.name) }
        return SavedCookies(saved: date, cookies: mine)
    }

    /// What to bring back: nothing from a file older than two weeks or dated
    /// ahead of now.
    func fresh(at date: Date = Date()) -> [HTTPCookie] {
        let age = date.timeIntervalSince(saved)
        guard age >= -60, age <= SavedCookies.keepFor else { return [] }
        return cookies.compactMap(\.cookie)
    }

    func same(as other: SavedCookies) -> Bool { cookies == other.cookies }

    /// What to set back of `back` in a jar that already holds `present`:
    /// only the cookies it has none of by name, domain and path. One already
    /// there was set this run, or kept with an expiry, and is newer than
    /// the file.
    static func missing(_ back: [HTTPCookie], from present: [HTTPCookie]) -> [HTTPCookie] {
        func id(_ c: HTTPCookie) -> String { "\(c.name)\u{0}\(c.domain.lowercased())\u{0}\(c.path.isEmpty ? "/" : c.path)" }
        let there = Set(present.map(id))
        return back.filter { !there.contains(id($0)) }
    }
}

/// When a store's cookies are looked at again without being told: WebKit
/// announces no change in a store made by identifier (a space's or a
/// profile's own), and none at all for a cookie a page's fetch or XHR set,
/// which a single-page app's sign-in is. So after anything that can set one
/// — a page committed or finished, a redirect, a click or a key in Search —
/// the store is read every few seconds for a minute, and written only if
/// its session cookies changed. Left alone, nothing is read: a browser at
/// rest wakes no process for this. Quitting reads every store once more.
struct CookiePolls: Equatable {
    /// How long after the last sign of activity a store is still read.
    static let window: TimeInterval = 60
    /// How often, meanwhile.
    static let every: TimeInterval = 5

    private(set) var until: [String: Date] = [:]

    /// Something happened in this store: read it for a minute from now.
    mutating func arm(_ key: String, at now: Date = Date()) {
        until[key] = max(until[key] ?? .distantPast, now.addingTimeInterval(Self.window))
    }

    mutating func disarm(_ key: String) { until[key] = nil }

    /// The stores to read now, the ones whose minute is up dropped.
    mutating func due(at now: Date = Date()) -> [String] {
        until = until.filter { $0.value > now }
        return until.keys.sorted()
    }

    var idle: Bool { until.isEmpty }

    /// A scroll is a stream of events, a hundred a second: it arms the
    /// stores once a second at most. A feed scrolled for minutes fetches
    /// all along, and what those fetches set (a sign-in a site renews as
    /// you use it) is read every few seconds meanwhile, not only at quit
    /// (idea 1518).
    static let scrollEvery: TimeInterval = 1

    static func scrollArms(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= scrollEvery || now < last
    }
}

/// Writes of a store's file that failed in a row (a full disk), and how
/// long to wait before the next try: 5 s, then twice as long each time,
/// five minutes at most. A disk that stays full doesn't have the store read
/// every few seconds for as long as Search runs; one write that works, or
/// the store forgotten, starts over (idea 1518).
struct CookieWriteRetries: Equatable {
    static let first: TimeInterval = 5
    static let most: TimeInterval = 300

    private(set) var failures: [String: Int] = [:]

    static func delay(after failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        let doubled = first * pow(2, Double(min(failures - 1, 16)))
        return min(doubled, most)
    }

    /// One more write failed: how long until the next try.
    mutating func failed(_ key: String) -> TimeInterval {
        let n = (failures[key] ?? 0) + 1
        failures[key] = n
        return Self.delay(after: n)
    }

    mutating func succeeded(_ key: String) { failures[key] = nil }
}

/// Stores whose session cookies are being set back after their network
/// process started again (idea 1518). Meanwhile a read of the jar finds it
/// still empty, and saving that would write the sign-ins out of the file
/// the restore is reading from.
struct CookieRestores: Equatable {
    private(set) var under: [String: Int] = [:]

    mutating func begin(_ key: String) { under[key, default: 0] += 1 }

    mutating func end(_ key: String) {
        guard let n = under[key] else { return }
        under[key] = n > 1 ? n - 1 : nil
    }

    func busy(_ key: String) -> Bool { under[key] != nil }
}

@MainActor
final class SessionCookies: NSObject, WKHTTPCookieStoreObserver {
    private static let shared = SessionCookies()

    /// The stores watched, by the file they are kept in.
    private var watched: [String: WKWebsiteDataStore] = [:]
    private var waiting: [String: Task<Void, Never>] = [:]
    /// What each file holds, so a jar that changed only in its other cookies
    /// writes nothing.
    private var written: [String: SavedCookies] = [:]

    /// The longest the read at quit holds the quit up. It takes a few ms;
    /// a Mac short of memory, swapping onto a nearly full disk, took longer
    /// than the one second it had, and the quit went ahead on the file as
    /// it was, without what had changed since the last look (idea 1518).
    nonisolated static let quitLimit: TimeInterval = 3

    /// A moment after the last change: sites set cookies in bursts.
    private static let quiet: Duration = .milliseconds(400)

    /// Stores read again every few seconds after activity (CookiePolls).
    private var polls = CookiePolls()
    private var polling: Task<Void, Never>?
    /// A click or a key anywhere in Search: a single-page app signs in on
    /// one with no page load after it.
    private var input: Any?
    /// When a scroll last armed the stores (CookiePolls.scrollArms).
    private var scrolled: Date?
    /// Raised by forget: a read begun before it writes nothing after it.
    private var generation: [String: Int] = [:]
    /// The last save at quit, begun or done.
    private var quitSave = false
    /// The network process each store was last seen with (its pid; 0 while
    /// none runs), so one that has ended and been started again is noticed.
    private var networkSeen: [String: Int32] = [:]
    /// Restores under way: nothing is saved for their stores meanwhile.
    private var restores = CookieRestores()
    /// Failed writes in a row, and the one try waiting for each store.
    private var retries = CookieWriteRetries()
    private var retrying: [String: Task<Void, Never>] = [:]

    private static func key(_ store: WKWebsiteDataStore) -> String {
        store.identifier?.uuidString.lowercased() ?? "default"
    }

    nonisolated private static func file(_ key: String) -> URL { Store.file("session-cookies-\(key).json") }

    /// A store of tabs that stay: its session cookies come back now, and are
    /// kept from here on. Called when the store is first told something
    /// (Store.followCookies), which is before anything is loaded into it.
    static func keep(_ store: WKWebsiteDataStore) {
        guard store.isPersistent else { return }
        shared.watch(store)
    }

    /// A page has come in: what it set may not have been announced (WebKit
    /// tells a store made by identifier nothing of the changes in its
    /// cookies), so the store's session cookies are looked at again.
    static func pageFinished(in store: WKWebsiteDataStore) {
        guard store.isPersistent else { return }
        shared.changed(Self.key(store))
        shared.arm(Self.key(store))
    }

    /// A response has come in (a page committed, a redirect followed): it
    /// may have set cookies, and the page's own scripts may be about to.
    static func activity(in store: WKWebsiteDataStore) {
        guard store.isPersistent else { return }
        shared.arm(Self.key(store))
    }

    /// A slept tab about to load again into this store: if the network
    /// process its session cookies lived in has ended since (a crash, or the
    /// system taking it back under memory pressure, more likely with many
    /// tabs asleep), they come back first, as at a launch (idea 1518).
    /// At once, and nothing asked of WebKit, when it hasn't.
    static func beforeLoad(in store: WKWebsiteDataStore, _ go: @escaping @MainActor () -> Void) {
        guard store.isPersistent else { return go() }
        shared.bringBackIfRestarted(Self.key(store), then: go)
    }

    /// Search is quitting: every store watched is read once more and what
    /// changed written, `done` called once that is over or after
    /// `quitLimit` at most. False, and `done` never called, if there is
    /// nothing to read.
    static func saveBeforeQuit(within limit: TimeInterval = quitLimit, then done: @escaping @MainActor () -> Void) -> Bool {
        shared.saveAll(within: limit, then: done)
    }

    /// A store's cookies gone, in Settings or with its space or profile: the
    /// file goes too, and nothing is brought back at the next launch.
    static func forget(_ store: WKWebsiteDataStore) {
        shared.drop(Self.key(store))
    }

    /// The same, once the store has been emptied: a read that was on its way
    /// when it was asked to forget can't put the file back.
    static func forgotten(_ store: WKWebsiteDataStore) {
        shared.drop(Self.key(store))
    }

    /// A deleted space's or profile's store, by its id, opened this run or not.
    static func forget(identifier: UUID) {
        shared.drop(identifier.uuidString.lowercased(), erased: true)
    }

    /// "Start with a fresh window": the tabs don't come back, nor do the
    /// sign-ins they held. Nothing is kept while it is on.
    private static var startsFresh: Bool { Store.settings.bool(forKey: Preferences.freshKey) }

    private func watch(_ store: WKWebsiteDataStore) {
        let key = Self.key(store)
        guard watched[key] == nil else { return }
        watched[key] = store
        Self.clearLeftovers(key)
        if Self.startsFresh { Self.remove(key) }
        let saved = Self.startsFresh ? nil : Self.read(key)
        if let saved { written[key] = saved }
        let back = saved?.fresh() ?? []
        if !back.isEmpty {
            // Asked of the store before the page that wants them is made: the
            // network process hears this first. Only those it has none of:
            // a cookie of the same name already there (one with an expiry,
            // kept by WebKit itself) is newer than the file.
            let jar = store.httpCookieStore
            jar.getAllCookies { present in
                for cookie in SavedCookies.missing(back, from: present) { jar.setCookie(cookie) {} }
            }
        } else if saved != nil {
            // Too old to bring back: not kept either.
            Self.remove(key)
            written[key] = nil
        }
        store.httpCookieStore.add(self)
        watchInput()
    }

    private func watchInput() {
        guard input == nil, NSApp != nil else { return }
        input = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .keyUp, .scrollWheel]) { event in
            let scroll = event.type == .scrollWheel
            MainActor.assumeIsolated { SessionCookies.shared.acted(scroll: scroll) }
            return event
        }
    }

    /// A click or a key: every store watched is read for a minute. Only a
    /// date is changed here, on every key; the reading is the timer's.
    private func acted(scroll: Bool = false) {
        let now = Date()
        if scroll {
            guard CookiePolls.scrollArms(last: scrolled, now: now) else { return }
            scrolled = now
        }
        for key in watched.keys { polls.arm(key, at: now) }
        poll()
    }

    private func arm(_ key: String) {
        guard watched[key] != nil else { return }
        polls.arm(key)
        poll()
    }

    /// One loop for every store, while any is armed; gone when none is.
    private func poll() {
        guard polling == nil, !polls.idle else { return }
        polling = Task { @MainActor [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(CookiePolls.every))
                if Task.isCancelled { return }
                let due = self.polls.due()
                if due.isEmpty { self.polling = nil; return }
                for key in due { await self.save(key) }
            }
        }
    }

    private func saveAll(within limit: TimeInterval, then done: @escaping @MainActor () -> Void) -> Bool {
        guard !quitSave, !watched.isEmpty else { return false }
        quitSave = true
        polling?.cancel(); polling = nil
        for task in waiting.values { task.cancel() }
        waiting.removeAll()
        for task in retrying.values { task.cancel() }
        retrying.removeAll()
        var answered = false
        let answer: @MainActor () -> Void = {
            guard !answered else { return }
            answered = true
            done()
        }
        // A network process that doesn't answer doesn't keep Search open.
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { MainActor.assumeIsolated { answer() } }
        let keys = watched.keys.sorted()
        Task { @MainActor [weak self] in
            await withTaskGroup(of: Void.self) { group in
                for key in keys { group.addTask { @MainActor in await self?.save(key) } }
            }
            answer()
        }
        return true
    }

    /// `erased`: the store is gone for good (a deleted space or profile), so
    /// it isn't held or read again; otherwise it lives on, emptied.
    private func drop(_ key: String, erased: Bool = false) {
        if erased, let store = watched.removeValue(forKey: key) {
            store.httpCookieStore.remove(self)
        }
        waiting[key]?.cancel()
        waiting[key] = nil
        retrying[key]?.cancel()
        retrying[key] = nil
        retries.succeeded(key)
        written[key] = nil
        polls.disarm(key)
        generation[key, default: 0] += 1
        Self.remove(key)
    }

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        MainActor.assumeIsolated {
            guard let key = watched.first(where: { $0.value.httpCookieStore === cookieStore })?.key else { return }
            changed(key)
        }
    }

    private func changed(_ key: String) {
        guard watched[key] != nil else { return }
        waiting[key]?.cancel()
        waiting[key] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.quiet)
            guard !Task.isCancelled else { return }
            await self?.save(key)
        }
    }

    private func save(_ key: String) async {
        guard let store = watched[key] else { return }
        let asked = generation[key, default: 0]
        let all = await store.httpCookieStore.allCookies()
        // Forgotten meanwhile: what was read is what was being cleared.
        guard !Task.isCancelled, generation[key, default: 0] == asked else { return }
        // Being filled again from the file: what was read may be the jar
        // before that, and isn't written over it.
        if restores.busy(key) { return }
        // Read from a network process started since the last look: its jar
        // lost every session cookie with the old one. Not written over the
        // file; what the file holds is put back instead.
        if restarted(key) {
            if let back = written[key]?.fresh(), !back.isEmpty {
                restores.begin(key)
                await bringBack(key, back, asked: asked, present: all)
            }
            return
        }
        if Self.startsFresh {
            written[key] = nil
            Self.remove(key)
            return
        }
        let now = SavedCookies.keeping(all)
        if let before = written[key], before.same(as: now) { return }
        if now.cookies.isEmpty {
            Self.remove(key)
            written[key] = now
            return
        }
        // Only what reached the disk counts as written: a write that failed
        // (a full disk) is tried again, rather than taken as done until the
        // jar changes again; later and later while it keeps failing
        // (CookieWriteRetries, idea 1518).
        if Self.write(now, key) {
            written[key] = now
            retries.succeeded(key)
            retrying[key]?.cancel()
            retrying[key] = nil
        } else if !quitSave {
            retry(key, after: retries.failed(key))
        }
    }

    /// One read and write of this store after `delay`, replacing any try
    /// already waiting.
    private func retry(_ key: String, after delay: TimeInterval) {
        retrying[key]?.cancel()
        retrying[key] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.retrying[key] = nil
            await self.save(key)
        }
    }

    // MARK: - a network process started again

    nonisolated static func networkProcess(of store: WKWebsiteDataStore) -> Int32 {
        let ask = NSSelectorFromString("_networkProcessIdentifier")
        guard store.responds(to: ask) else { return 0 }
        typealias Get = @convention(c) (AnyObject, Selector) -> Int32
        return unsafeBitCast(store.method(for: ask), to: Get.self)(store, ask)
    }

    /// Whether the store's network process is another than the one last
    /// seen running (none running counts as another); notes the one now.
    /// Nothing to compare with the first time, or while none was seen yet.
    private func restarted(_ key: String) -> Bool {
        guard let store = watched[key] else { return false }
        let now = Self.networkProcess(of: store)
        let before = networkSeen[key] ?? 0
        if now != 0 { networkSeen[key] = now }
        return before != 0 && now != before
    }

    private func bringBackIfRestarted(_ key: String, then go: @escaping @MainActor () -> Void) {
        guard watched[key] != nil, restarted(key), let back = written[key]?.fresh(), !back.isEmpty else { return go() }
        // What to set back, and the generation it belongs to, taken now:
        // a save meanwhile can't empty it, a forget meanwhile ends it.
        let asked = generation[key, default: 0]
        restores.begin(key)
        Task { @MainActor [weak self] in
            await self?.bringBack(key, back, asked: asked, present: nil)
            go()
        }
    }

    /// `back`, those of it the store has none of now, set back; and the
    /// process they now live in noted. Each cookie only while the store is
    /// still watched and nothing has been forgotten since `asked`: "Sign out
    /// of everything" or a deleted space in the middle stops it there.
    /// Called with `restores` begun for the store; ends it.
    private func bringBack(_ key: String, _ back: [HTTPCookie], asked: Int, present: [HTTPCookie]?) async {
        defer { restores.end(key) }
        guard let store = watched[key] else { return }
        let jar = store.httpCookieStore
        let still = { [unowned self] in self.generation[key, default: 0] == asked && self.watched[key] === store }
        guard still() else { return }
        let all: [HTTPCookie]
        if let present { all = present } else { all = await jar.allCookies() }
        for cookie in SavedCookies.missing(back, from: all) {
            guard still() else { return }
            await jar.setCookie(cookie)
        }
        let now = Self.networkProcess(of: store)
        if now != 0 { networkSeen[key] = now }
    }

    // MARK: - the file

    nonisolated private static func read(_ key: String) -> SavedCookies? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? JSONDecoder().decode(SavedCookies.self, from: data)
    }

    nonisolated private static func remove(_ key: String) {
        try? FileManager.default.removeItem(at: file(key))
        clearLeftovers(key)
    }

    /// A half-written copy a crash left beside the file holds the cookies
    /// too: it goes with the file, and at the next launch.
    nonisolated private static func clearLeftovers(_ key: String) {
        let target = file(key)
        let folder = target.deletingLastPathComponent()
        let prefix = ".\(target.lastPathComponent)."
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".writing") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Written beside it, for this user alone from the first byte, and put in
    /// its place; never in a backup.
    /// True once the file holds `saved`; false if it couldn't be written
    /// (a full disk), the file left as it was and nothing beside it.
    @discardableResult
    nonisolated private static func write(_ saved: SavedCookies, _ key: String) -> Bool {
        write(saved, to: file(key))
    }

    nonisolated static func write(_ saved: SavedCookies, to target: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(saved) else { return false }
        let folder = target.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let aside = folder.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString).writing")
        // createFile writes the bytes and closes; a short write on a full
        // disk fails it, and leaves the half-written copy, which goes.
        guard FileManager.default.createFile(atPath: aside.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            try? FileManager.default.removeItem(at: aside)
            return false
        }
        var url = aside
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        guard rename(aside.path, target.path) == 0 else {
            try? FileManager.default.removeItem(at: aside)
            return false
        }
        return true
    }
}
