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
    /// only the cookies it has nothing of the same name for that would go
    /// out with them. One already there was set this run, or kept with an
    /// expiry, and is newer than the file; set back beside it, the older
    /// value went out too, first when its path was the longer one, and a
    /// site that rotates its sign-in (Google's SIDCC, __Secure-1PSIDTS)
    /// could take it for a stale session and sign you out (#1953). So not
    /// only the same name, domain and path: `.example.com` and
    /// `example.com`, `www.example.com` under `.example.com`, `/app` under
    /// `/`, are the same cookie to the site, and the jar's own stays alone.
    static func missing(_ back: [HTTPCookie], from present: [HTTPCookie]) -> [HTTPCookie] {
        let there = Dictionary(grouping: present, by: \.name)
        return back.filter { cookie in
            !(there[cookie.name] ?? []).contains { sentTogether($0, cookie) }
        }
    }

    /// Whether a page could be sent both: their domains, the leading dot
    /// and case aside, one the other or under it, and their paths one the
    /// other or under it. Wider than WebKit's own matching (a host-only
    /// cookie isn't sent to a host below it), on purpose: a cookie not set
    /// back is the store as it would be without this file, one set back
    /// wrongly is a stale sign-in.
    static func sentTogether(_ a: HTTPCookie, _ b: HTTPCookie) -> Bool {
        func host(_ c: HTTPCookie) -> String {
            let d = c.domain.lowercased()
            return d.hasPrefix(".") ? String(d.dropFirst()) : d
        }
        func folder(_ c: HTTPCookie) -> String { c.path.hasSuffix("/") ? c.path : c.path + "/" }
        let (ha, hb) = (host(a), host(b))
        let domains = ha == hb || ha.hasSuffix("." + hb) || hb.hasSuffix("." + ha)
        let (pa, pb) = (folder(a), folder(b))
        return domains && (pa.hasPrefix(pb) || pb.hasPrefix(pa))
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

    /// How long a page arriving `now` still waits on a restore begun at
    /// `since`: what is left of SessionCookies.restoreWait, never more.
    static func wait(since: Date, now: Date) -> TimeInterval {
        let left = since.addingTimeInterval(SessionCookies.restoreWait).timeIntervalSince(now)
        return min(max(left, 0), SessionCookies.restoreWait)
    }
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
    private var clearingSites: Set<String> = []
    /// The last save at quit, begun or done.
    private var quitSave = false
    /// The network process each store was last seen with (its pid; 0 while
    /// none runs), so one that has ended and been started again is noticed.
    private var networkSeen: [String: Int32] = [:]
    /// Restores under way: nothing is saved for their stores meanwhile,
    /// and pages about to load into them wait (`afterRestore`).
    private var restores = CookieRestores()
    private var afterRestore: [String: [@MainActor () -> Void]] = [:]
    /// When each store's restore under way began (the first of them).
    private var restoreSince: [String: Date] = [:]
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

    /// Cookies were set in a store from another one (SharedSignIns): read it
    /// again, as a page finishing does. A store made by identifier announces
    /// no change of its own, and its session cookies of the last run are
    /// written only after a read.
    static func copied(into store: WKWebsiteDataStore) {
        guard store.isPersistent else { return }
        shared.changed(Self.key(store))
        shared.arm(Self.key(store))
    }

    /// A slept tab about to load again into this store: if the network
    /// process its session cookies lived in has ended since (a crash, or the
    /// system taking it back under memory pressure, more likely with many
    /// tabs asleep), they come back first, as at a launch (idea 1518).
    /// At once, and nothing asked of WebKit, when it hasn't.
    /// Also any page's load while the session cookies of the last run are
    /// still being set back at launch: after them, a second at most (#1953).
    static func beforeLoad(in store: WKWebsiteDataStore, _ go: @escaping @MainActor () -> Void) {
        guard store.isPersistent else { return go() }
        Store.whenCookiesReady(in: store) {
            shared.bringBackIfRestarted(Self.key(store), then: go)
        }
    }

    /// The longest a page waits for a restore of its store's cookies.
    nonisolated static let restoreWait: TimeInterval = 1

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

    /// WebKit removes the live data. Keep a cleared site's session cookies
    /// out of the file too, so the next launch can't bring the sign-in back.
    static func clearingSite(_ site: String, in store: WKWebsiteDataStore, clear: () async -> Void) async {
        let key = Self.key(store)
        guard store.isPersistent, shared.watched[key] != nil else { return await clear() }
        while shared.restores.busy(key) {
            await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
                shared.afterRestore[key, default: []].append { ready.resume() }
            }
        }
        shared.clearingSites.insert(key)
        shared.generation[key, default: 0] += 1
        shared.forgetSaved(site: site, key: key)
        await clear()
        shared.clearingSites.remove(key)
        await shared.save(key)
    }

    /// Returns `saved` keeping only cookies whose domain satisfies `keep`, or
    /// nil when no cookies remain so the file should be removed.
    nonisolated static func filtered(_ saved: SavedCookies, keeping keep: (String) -> Bool) -> SavedCookies? {
        let kept = saved.cookies.filter { keep($0.domain) }
        guard !kept.isEmpty else { return nil }
        return SavedCookies(saved: saved.saved, cookies: kept)
    }

    /// Filters saved session cookies for a persistent store while running
    /// `clear`, without invoking `SharedSignIns.read` afterwards so cleared
    /// cookies cannot be restored or mirrored back.
    static func clearing(in store: WKWebsiteDataStore, keeping keep: (String) -> Bool,
                         clear: () async -> Void) async {
        let key = Self.key(store)
        if store.isPersistent {
            if shared.watched[key] != nil {
                while shared.restores.busy(key) {
                    await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
                        shared.afterRestore[key, default: []].append { ready.resume() }
                    }
                }
            }
            shared.clearingSites.insert(key)
            shared.generation[key, default: 0] += 1
            shared.waiting[key]?.cancel()
            shared.waiting[key] = nil
            shared.retrying[key]?.cancel()
            shared.retrying[key] = nil
            shared.filterSaved(key: key, keeping: keep)
        }
        await clear()
        if store.isPersistent {
            shared.clearingSites.remove(key)
        }
    }

    /// Filters a saved session-cookie file by store identifier, including for
    /// a store that has not been opened in this run.
    static func filterSaved(identifier: UUID, keeping keep: (String) -> Bool) {
        filterSaved(storeKey: identifier.uuidString.lowercased(), keeping: keep)
    }

    /// Filters a saved session-cookie file by raw store key (`"default"` or a
    /// lowercased UUID), cancelling pending writes/retries for that key.
    static func filterSaved(storeKey key: String, keeping keep: (String) -> Bool) {
        shared.generation[key, default: 0] += 1
        shared.waiting[key]?.cancel()
        shared.waiting[key] = nil
        shared.retrying[key]?.cancel()
        shared.retrying[key] = nil
        shared.filterSaved(key: key, keeping: keep)
    }

    /// Stops background polling, pending saves, and retries once exit cleanup
    /// has finished clearing cookies so nothing overwrites the cleaned state.
    static func stopForQuit() {
        shared.quitSave = true
        shared.polling?.cancel()
        shared.polling = nil
        for task in shared.waiting.values { task.cancel() }
        shared.waiting.removeAll()
        for task in shared.retrying.values { task.cancel() }
        shared.retrying.removeAll()
    }

    /// Lists store keys for all `session-cookies-*.json` files currently on disk.
    nonisolated static func savedStoreKeys(in folder: URL = Store.folder) -> [String] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        let prefix = "session-cookies-"
        let suffix = ".json"
        return names.compactMap { name in
            guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
            let key = String(name.dropFirst(prefix.count).dropLast(suffix.count)).lowercased()
            return key.isEmpty ? nil : key
        }.sorted()
    }

    /// Resets quit-save state after a unit test exercises `stopForQuit()`.
    static func resetQuitSaveForTesting() {
        guard Store.testing else { return }
        shared.quitSave = false
    }

    private func filterSaved(key: String, keeping keep: (String) -> Bool) {
        guard let saved = written[key] ?? Self.read(key) else { return }
        if let rest = Self.filtered(saved, keeping: keep) {
            if rest.cookies.count != saved.cookies.count {
                written[key] = Self.write(rest, key) ? rest : nil
            }
        } else {
            Self.remove(key)
            written[key] = nil
        }
    }

    /// A shared site being separated: its cookies leave this store's saved
    /// session-cookie file too, so a relaunch can't bring them back into a
    /// space that was just signed out. The live cookies are the caller's to
    /// clear; this is the file.
    static func forget(site: String, in store: WKWebsiteDataStore) async {
        let key = Self.key(store)
        guard store.isPersistent, shared.watched[key] != nil else { return }
        await shared.forget(site: site, key: key)
    }

    private func forget(site: String, key: String) async {
        while restores.busy(key) {
            await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
                afterRestore[key, default: []].append { ready.resume() }
            }
        }
        generation[key, default: 0] += 1
        forgetSaved(site: site, key: key)
    }

    /// SITE's session cookies out of KEY's saved file, the rest rewritten or
    /// kept as it was. The caller has stopped restores and raised the
    /// generation; the live cookies are its own to clear.
    private func forgetSaved(site: String, key: String) {
        guard let saved = written[key] ?? Self.read(key) else { return }
        let kept = saved.cookies.filter { !SiteDataReload.includes($0.domain, in: site) }
        if kept.isEmpty {
            Self.remove(key)
            written[key] = nil
        } else if kept.count != saved.cookies.count {
            let rest = SavedCookies(saved: saved.saved, cookies: kept)
            written[key] = Self.write(rest, key) ? rest : nil
        }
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
            // Before the page that wants them loads: a tab's first load waits
            // for this (beforeLoad), and no save is made meanwhile. Only
            // those the store has nothing of that would go out with them: a
            // cookie of the same name already there (one with an expiry,
            // kept by WebKit itself) is newer than the file. Until #1953 the
            // jar was read and the cookies set a round trip later, while a
            // tab brought back at launch was already loading: a session
            // cookie its response had just set could be set back over with
            // the file's older one.
            let asked = generation[key, default: 0]
            beginRestore(key)
            Task { @MainActor [weak self] in await self?.bringBack(key, back, asked: asked) }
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
        let jars = keys.compactMap { watched[$0]?.httpCookieStore }
        Task { @MainActor [weak self] in
            await withTaskGroup(of: Void.self) { group in
                for key in keys { group.addTask { @MainActor in await self?.save(key) } }
                // The store's own cookies, those with an expiry, on disk
                // before the network process goes: a sign-in a site rotated
                // a moment ago (Google's __Secure-1PSIDTS, SIDCC) isn't
                // found at the next launch as it was before that (#1953).
                for jar in jars { group.addTask { @MainActor in await Self.flushToDisk(jar) } }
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
        guard !clearingSites.contains(key), let store = watched[key] else { return }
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
                beginRestore(key)
                // The jar read again, not `all`: a page may have set one of
                // them since (#1953).
                await bringBack(key, back, asked: asked)
            }
            return
        }
        if Self.startsFresh {
            written[key] = nil
            Self.remove(key)
            return
        }
        // A site whose sign-in is shared with the profile's other spaces
        // (SharedSignIns): what changed here follows to the rest.
        SharedSignIns.read(all, in: store)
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

    /// WebKit's own write of a store's cookies to disk, the one Safari asks
    /// for before it is suspended; nothing if this WebKit hasn't it.
    static func flushToDisk(_ jar: WKHTTPCookieStore) async {
        let flush = NSSelectorFromString("_flushCookiesToDiskWithCompletionHandler:")
        guard jar.responds(to: flush) else { return }
        typealias Flush = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
        let call = unsafeBitCast(jar.method(for: flush), to: Flush.self)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            call(jar, flush) { done.resume() }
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
        guard !clearingSites.contains(key), watched[key] != nil, restarted(key),
              let back = written[key]?.fresh(), !back.isEmpty else {
            return whenRestored(key, go)
        }
        // What to set back, and the generation it belongs to, taken now:
        // a save meanwhile can't empty it, a forget meanwhile ends it.
        let asked = generation[key, default: 0]
        beginRestore(key)
        whenRestored(key, go)
        Task { @MainActor [weak self] in await self?.bringBack(key, back, asked: asked) }
    }

    private func beginRestore(_ key: String) {
        if !restores.busy(key) { restoreSince[key] = Date() }
        restores.begin(key)
    }

    /// Whether the pages waiting on the store's restore have been let go:
    /// past `restoreWait` since it began, a page may be loading.
    private func pagesLetGo(_ key: String) -> Bool {
        guard let since = restoreSince[key] else { return false }
        return CookieRestores.wait(since: since, now: Date()) == 0
    }

    /// `go` once no restore of the store is under way, or `restoreWait`
    /// after the restore began, whichever comes first: a page arriving
    /// later waits only what is left of that second, not a second of its
    /// own. At once if none is under way.
    private func whenRestored(_ key: String, _ go: @escaping @MainActor () -> Void) {
        guard restores.busy(key) else { return go() }
        let left = CookieRestores.wait(since: restoreSince[key] ?? Date(), now: Date())
        guard left > 0 else { return go() }
        var gone = false
        let once: @MainActor () -> Void = {
            guard !gone else { return }
            gone = true
            go()
        }
        afterRestore[key, default: []].append(once)
        DispatchQueue.main.asyncAfter(deadline: .now() + left) { MainActor.assumeIsolated { once() } }
    }

    private func endRestore(_ key: String) {
        restores.end(key)
        guard !restores.busy(key) else { return }
        restoreSince[key] = nil
        guard let waiting = afterRestore.removeValue(forKey: key) else { return }
        waiting.forEach { $0() }
    }

    /// `back`, those of it the store has none of now, set back; and the
    /// process they now live in noted. Each cookie only while the store is
    /// still watched and nothing has been forgotten since `asked`: "Sign out
    /// of everything" or a deleted space in the middle stops it there.
    /// Called with `restores` begun for the store; ends it, and lets the
    /// pages waiting on it load.
    private func bringBack(_ key: String, _ back: [HTTPCookie], asked: Int) async {
        defer { endRestore(key) }
        guard let store = watched[key] else { return }
        let jar = store.httpCookieStore
        let still = { [unowned self] in self.generation[key, default: 0] == asked && self.watched[key] === store }
        guard still() else { return }
        var all = await jar.allCookies()
        guard still() else { return }
        // A restore slow enough that the pages waiting on it went ahead:
        // what they have set since is in the jar now, and newer than the
        // file, so it is read again (#1953, Security review).
        if pagesLetGo(key) {
            all = await jar.allCookies()
            guard still() else { return }
        }
        // All asked for at once, and awaited together: one round trip
        // between the read and the last of them, not one per cookie, for
        // a page's response to land in.
        let missing = SavedCookies.missing(back, from: all)
        await withTaskGroup(of: Void.self) { group in
            for cookie in missing {
                group.addTask { @MainActor in
                    guard still() else { return }
                    await jar.setCookie(cookie)
                }
            }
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
