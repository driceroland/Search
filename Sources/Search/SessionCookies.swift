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
// Not kept: partitioned cookies (a site framed in another; skipped if the
// store lists them with a "Partitioned" property, not measured), cookies the
// store would refuse (a Secure cookie for a plain http page), and anything
// saved more than two weeks ago.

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

    /// A moment after the last change: sites set cookies in bursts.
    private static let quiet: Duration = .milliseconds(400)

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
    }

    /// A store's cookies gone, in Settings or with its space or profile: the
    /// file goes too, and nothing is brought back at the next launch.
    static func forget(_ store: WKWebsiteDataStore) {
        shared.drop(Self.key(store))
    }

    /// A deleted space's or profile's store, by its id, opened this run or not.
    static func forget(identifier: UUID) {
        shared.drop(identifier.uuidString.lowercased())
    }

    private func watch(_ store: WKWebsiteDataStore) {
        let key = Self.key(store)
        guard watched[key] == nil else { return }
        watched[key] = store
        let saved = Self.read(key)
        if let saved { written[key] = saved }
        let back = saved?.fresh() ?? []
        if !back.isEmpty {
            // Told to the store before the page that wants them is made: the
            // network process hears this first.
            let jar = store.httpCookieStore
            for cookie in back { jar.setCookie(cookie) {} }
        } else if saved != nil {
            // Too old to bring back: not kept either.
            Self.remove(key)
            written[key] = nil
        }
        store.httpCookieStore.add(self)
    }

    private func drop(_ key: String) {
        waiting[key]?.cancel()
        waiting[key] = nil
        written[key] = nil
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
        let all = await store.httpCookieStore.allCookies()
        guard !Task.isCancelled else { return }
        let now = SavedCookies.keeping(all)
        if let before = written[key], before.same(as: now) { return }
        written[key] = now
        if now.cookies.isEmpty { Self.remove(key); return }
        Self.write(now, key)
    }

    // MARK: - the file

    nonisolated private static func read(_ key: String) -> SavedCookies? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? JSONDecoder().decode(SavedCookies.self, from: data)
    }

    nonisolated private static func remove(_ key: String) {
        try? FileManager.default.removeItem(at: file(key))
    }

    /// Written beside it, for this user alone from the first byte, and put in
    /// its place; never in a backup.
    nonisolated private static func write(_ saved: SavedCookies, _ key: String) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        let target = file(key)
        let folder = target.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let aside = folder.appendingPathComponent(".\(target.lastPathComponent).\(UUID().uuidString).writing")
        guard FileManager.default.createFile(atPath: aside.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        var url = aside
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        if rename(aside.path, target.path) != 0 { try? FileManager.default.removeItem(at: aside) }
    }
}
