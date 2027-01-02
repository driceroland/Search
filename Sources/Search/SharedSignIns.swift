import Foundation
import WebKit

// Sign-ins shared by some of a profile's spaces, while the rest of each
// space stays its own: github.com signed in once for every space, google.com
// signed in separately in each. The choice is a site's, never one cookie's:
// a sign-in is several cookies that only work together, some `HttpOnly`,
// some with names that say nothing about what they do.
//
// How it is done: a space signed out of the others keeps a store of its own
// (Spaces.swift). A shared site's cookies are copied between that store and
// the profile's store, which the spaces signed in with the others already
// use. The profile's store is the copy they are all kept in step with; a
// change in any store is written to the rest, deletions included, so signing
// out in one space signs out of that site in all of them.
//
// What doesn't follow: localStorage, IndexedDB, service workers and caches,
// which stay in each space. A site that keeps its sign-in in one of those
// won't be shared by its cookies alone. Partitioned cookies (a site framed
// in another) stay where they are, as in SessionCookies. The list is kept
// for this Mac alone: cookies never go through Sync, so neither does it.
//
// WebKit binds a store to a page when its view is made, which is why the
// spaces' stores stay apart rather than one store filtering what each space
// may see: there is no per-request cookie filter to ask for. Private tabs
// have a store of their own, made for the tab, and never take part.

@MainActor
final class SharedSignIns {
    static let shared = SharedSignIns()

    /// A shared site was added or taken away, for a profile.
    static let changed = Notification.Name("SearchSharedSignInsChanged")

    /// A cookie as two stores compare it: the identity the jar uses, its
    /// value, and the attributes a site can tell apart. The cookie itself is
    /// copied, never rebuilt from these: a `__Host-` prefix, a host-only
    /// domain, and the exact expiry have to survive as WebKit wrote them.
    struct Cookie: Equatable {
        struct ID: Hashable {
            let name: String
            let domain: String
            let path: String
        }

        let cookie: HTTPCookie
        let id: ID
        let value: String
        let secure: Bool
        let httpOnly: Bool
        let sameSite: String?
        let expires: Date?

        init?(_ cookie: HTTPCookie, at now: Date = Date()) {
            let properties = cookie.properties
            guard !cookie.name.isEmpty,
                  properties?[HTTPCookiePropertyKey("StoragePartition")] == nil,
                  properties?[HTTPCookiePropertyKey("Partitioned")] == nil
            else { return nil }
            // A cookie past its expiry is not one a page would be sent.
            if let expires = cookie.expiresDate, expires <= now { return nil }
            self.cookie = cookie
            id = ID(name: cookie.name,
                    domain: cookie.domain.lowercased(),
                    path: cookie.path.isEmpty ? "/" : cookie.path)
            value = cookie.value
            secure = cookie.isSecure
            httpOnly = cookie.isHTTPOnly
            // WebKit reads a cookie's expiry back at whole seconds, and a
            // cookie with no SameSite as the Lax every browser sends: compare
            // those as the site would, or a copied cookie looks changed every
            // time and is written for ever.
            sameSite = cookie.sameSitePolicy?.rawValue.lowercased()
            expires = cookie.expiresDate.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded(.down)) }
        }

        /// Whether the cookie is one the site owns, under any of its hosts:
        /// `.accounts.example.com` belongs to example.com.
        @MainActor func belongs(to site: String) -> Bool {
            SiteDataReload.includes(id.domain, in: site)
        }

        static func == (a: Cookie, b: Cookie) -> Bool {
            a.id == b.id && a.value == b.value && a.secure == b.secure
                && a.httpOnly == b.httpOnly && (a.sameSite ?? "lax") == (b.sameSite ?? "lax")
                && a.expires == b.expires
        }
    }

    /// Which store a site's cookies are mirrored in: a profile's own (the one
    /// its signed-in spaces use) or a space's store of its own.
    private enum StoreKey: Hashable {
        case profile(UUID)
        case space(UUID)
    }

    /// One store and one site: the unit kept in step.
    private struct Slot: Hashable {
        let store: StoreKey
        let site: String
    }

    private struct State {
        var seeded: Bool
        var known: [Cookie]
        var syncing = false
    }

    /// One store to read when a shared site is separated: its identity, its
    /// name, and its cookies as they are now.
    private struct StoreInfo {
        let key: StoreKey
        let store: WKWebsiteDataStore
        let name: String
        let cookies: [HTTPCookie]
    }

    private var slots: [Slot: State] = [:]
    /// Active pause tokens used during selective cookie clearing so mirroring
    /// cannot reintroduce cleared domains and timed-out callers can release
    /// their pause idempotently.
    private var nextPauseToken = 0
    private var activePauseTokens: Set<Int> = []
    /// Sites being turned on (`copySite`), by profile and site: until the
    /// first sign-in found is in the profile's store, no store's read of the
    /// site is taken as a change, nor a store seeded from it, or a closed
    /// space's store made to look for that sign-in could be emptied first.
    private var copying: Set<String> = []

    private static func copyKey(_ site: String, _ profile: UUID) -> String {
        profile.uuidString.lowercased() + " " + site
    }

    private init() {}

    // MARK: - the list

    private static let prefix = "signins.sharedSites."

    /// The sites this profile shares between its spaces, in a stable order.
    static func sites(of profile: UUID) -> [String] {
        let key = prefix + profile.uuidString.lowercased()
        let saved = Store.settings.stringArray(forKey: key) ?? []
        return Set(saved.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }).sorted()
    }

    static func isShared(_ site: String, of profile: UUID) -> Bool {
        sites(of: profile).contains(site.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Adds or removes a site from the profile's list, without touching a
    /// cookie. `share` below does the copying; this is the list alone.
    /// Turning sharing off also forgets what was last compared, so a copy
    /// still on its way can't put the site back.
    static func setShared(_ shared: Bool, site: String, profile: UUID) {
        guard let site = normalized(site) else { return }
        var list = Set(sites(of: profile))
        if shared { list.insert(site) } else { list.remove(site) }
        Store.settings.set(list.sorted(), forKey: prefix + profile.uuidString.lowercased())
        if !shared { Self.shared.forget(site: site, of: profile) }
        NotificationCenter.default.post(name: changed, object: profile)
    }

    /// The site behind a page, as the rest of Search names it: example.com
    /// for www.example.com and accounts.example.com.
    static func site(of url: URL?) -> String? {
        SiteDataReload.site(at: url)
    }

    /// The site a cookie belongs to, from its domain: `.accounts.example.com`
    /// is example.com. Used by the Settings list, which groups every store's
    /// cookies by the site they would be shared as.
    static func site(ofCookieDomain domain: String) -> String {
        Vault.registrable(domain)
    }

    private static func normalized(_ site: String) -> String? {
        let text = site.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty, !text.contains("/"), !text.contains(" ") else { return nil }
        return text
    }

    // MARK: - sharing and unsharing the site in front

    /// Shares SITE's sign-in from STORE (the space in front) with every space
    /// of PROFILE. The sign-in in front wins; with none there, the profile's
    /// own store's; with none there either, the first signed-out space with
    /// one, open or not. With no sign-in anywhere, the site is only marked
    /// shared, and the first one made later is the one that follows.
    static func share(_ site: String, from store: WKWebsiteDataStore, profile: UUID) {
        guard let site = normalized(site) else { return }
        let already = isShared(site, of: profile)
        setShared(true, site: site, profile: profile)
        guard !already else { return }
        Task { @MainActor in await shared.copySite(site, from: store, profile: profile) }
    }

    /// Stops sharing SITE. Its cookies stay where they are, in every space:
    /// unsharing doesn't sign anyone out, it only stops them following.
    static func unshare(_ site: String, profile: UUID) {
        guard let site = normalized(site) else { return }
        setShared(false, site: site, profile: profile)
    }

    // MARK: - before a page loads

    /// A page about to load into STORE. A signed-out space's shared sites are
    /// put in before its page asks for them, after both stores' session
    /// cookies of the last run have been set back (SessionCookies), at most
    /// the second that takes either, and the copy itself at most another
    /// second. Only the first load of a space's store after a site is shared
    /// waits for that: once seeded, and with no site shared at all (everyone
    /// who never turns it on), it is SessionCookies' wait alone, unchanged. A
    /// profile's store, and a private tab's, are left to SessionCookies too.
    static func beforeLoad(in store: WKWebsiteDataStore, _ go: @escaping @MainActor () -> Void) {
        guard store.isPersistent, let key = storeKey(store) else {
            return SessionCookies.beforeLoad(in: store, go)
        }
        guard case .space = key else {
            return SessionCookies.beforeLoad(in: store, go)
        }
        let profile = profile(of: key)
        let sharedSites = sites(of: profile)
        guard sharedSites.contains(where: { shared.slots[Slot(store: key, site: $0)]?.seeded != true }) else {
            return SessionCookies.beforeLoad(in: store, go)
        }
        let canonical = Profiles.store(profile)
        var left = 2
        var went = false
        let once: @MainActor () -> Void = {
            guard !went else { return }
            went = true
            go()
        }
        let ready: @MainActor () -> Void = {
            left -= 1
            guard left == 0 else { return }
            // The copy is a few cookie calls; a network process that doesn't
            // answer can't hold the page past a second. The seed still ends.
            DispatchQueue.main.asyncAfter(deadline: .now() + SessionCookies.restoreWait) {
                MainActor.assumeIsolated { once() }
            }
            Task { @MainActor in
                await Self.shared.seedBeforeLoad(store, key: key, profile: profile, sites: sharedSites)
                once()
            }
        }
        SessionCookies.beforeLoad(in: canonical, ready)
        SessionCookies.beforeLoad(in: store, ready)
    }

    /// A store's session cookies of the last run are back in it. A store made
    /// to read a closed space's jar starts its restore in `keep`; without
    /// waiting, a session-cookie sign-in reads as none and a keeper or source
    /// is chosen without it.
    private static func restored(_ store: WKWebsiteDataStore) async {
        SessionCookies.keep(store)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            SessionCookies.beforeLoad(in: store) { done.resume() }
        }
    }

    // MARK: - a store's cookies were read

    /// Every watched store's cookies are read now and then (SessionCookies):
    /// a shared site's are compared with what was last put there, and a
    /// change is written to the other stores.
    static func read(_ all: [HTTPCookie], in store: WKWebsiteDataStore) {
        shared.consider(all, in: store)
    }

    static var isMirroringPaused: Bool { !shared.activePauseTokens.isEmpty }

    /// Begins a mirroring pause and returns an idempotent token to release it.
    static func beginMirrorPause() -> Int {
        shared.nextPauseToken &+= 1
        let token = shared.nextPauseToken
        shared.activePauseTokens.insert(token)
        return token
    }

    /// Releases a pause acquired with `beginMirrorPause()`. Calling it more
    /// than once with the same token is a no-op.
    static func endMirrorPause(_ token: Int) {
        shared.activePauseTokens.remove(token)
    }

    /// Suspends cookie mirroring and cancels in-flight publishes for the
    /// duration of `body`, without altering the profile's shared-site list or
    /// any Space's independent sign-ins.
    static func withMirroringPaused<T>(_ body: () async -> T) async -> T {
        let token = beginMirrorPause()
        defer { endMirrorPause(token) }
        return await body()
    }

    private func consider(_ all: [HTTPCookie], in store: WKWebsiteDataStore) {
        guard activePauseTokens.isEmpty else { return }
        guard let key = Self.storeKey(store) else { return }
        let profile = Self.profile(of: key)
        let sharedSites = Self.sites(of: profile)
        guard !sharedSites.isEmpty else { return }
        let isProfileStore: Bool
        switch key {
        case .profile: isProfileStore = true
        case .space: isProfileStore = false
        }
        let now = Date()
        let parsed = all.compactMap { Cookie($0, at: now) }
        for site in sharedSites {
            let slot = Slot(store: key, site: site)
            let current = Self.matching(parsed, site)
            var state = slots[slot] ?? State(seeded: isProfileStore, known: [])
            guard !state.syncing, !copying.contains(Self.copyKey(site, profile)) else { continue }
            // A space's store not seeded yet (its first read came before a
            // page load could seed it): fill it from the profile's store, and
            // don't take what it held before as a change to share.
            guard state.seeded else {
                seed(store, key: key, profile: profile, site: site)
                continue
            }
            guard current != state.known else { continue }
            state.known = current
            slots[slot] = state
            publish(current, from: key, site: site, profile: profile)
        }
    }

    // MARK: - the copy

    /// A change in one store: write the site's cookies as they now are to
    /// every other store of the profile, deleting those this store no longer
    /// has. The store that changed is the one that wins; two spaces signing
    /// into the same shared site at once are the last one's.
    private func publish(_ current: [Cookie], from source: StoreKey, site: String, profile: UUID) {
        guard Self.isShared(site, of: profile) else { return }
        var targets: [(StoreKey, WKWebsiteDataStore)] = []
        let canonical = Profiles.store(profile)
        if let key = Self.storeKey(canonical), key != source {
            targets.append((key, canonical))
        }
        for other in Spaces.ownStores(of: profile) {
            let key = StoreKey.space(other.id)
            if key != source { targets.append((key, other.store)) }
        }
        var seen = Set<StoreKey>()
        targets = targets.filter { seen.insert($0.0).inserted }
        guard !targets.isEmpty else { return }

        for (key, _) in targets {
            var state = slots[Slot(store: key, site: site)] ?? State(seeded: true, known: [])
            state.seeded = true
            state.syncing = true
            slots[Slot(store: key, site: site)] = state
        }
        var mine = slots[Slot(store: source, site: site)] ?? State(seeded: true, known: current)
        mine.syncing = true
        slots[Slot(store: source, site: site)] = mine

        Task { @MainActor in
            let still: @MainActor () -> Bool = { Self.shared.activePauseTokens.isEmpty && Self.isShared(site, of: profile) }
            guard still() else { return }
            for (key, target) in targets {
                guard still() else { return }
                await Self.copy(current, of: site, into: target)
                guard still() else { return }
                self.slots[Slot(store: key, site: site)] = State(seeded: true, known: current)
            }
            guard still() else { return }
            self.slots[Slot(store: source, site: site)] = State(seeded: true, known: current)
        }
    }

    /// Writes SITE's cookies into TARGET as WANTED, and deletes TARGET's
    /// others for that site: the whole site's jar, never one cookie by name.
    static func copy(_ wanted: [Cookie], of site: String, into target: WKWebsiteDataStore) async {
        let all = await target.httpCookieStore.allCookies()
        let present = cookies(all, in: site)
        let want = Dictionary(wanted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let there = Dictionary(present.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let jar = target.httpCookieStore
        var changed = false
        for (id, cookie) in there where want[id] == nil {
            await jar.deleteCookie(cookie.cookie)
            changed = true
        }
        for (id, cookie) in want {
            // The cookie itself is set again only when its value or an
            // attribute a site can see changed; the same one set back would
            // wake every store's read for nothing.
            if let old = there[id], old == cookie { continue }
            await jar.setCookie(cookie.cookie)
            changed = true
        }
        // A store made by identifier tells WebKit's observer nothing, and
        // its session cookies of the last run are written only after a read:
        // the copy is one, as a page's own change would be.
        if changed { SessionCookies.copied(into: target) }
    }

    /// The cookies of SITE in ALL, in a stable order, leaving out the ones
    /// that aren't this site's, are partitioned, or have expired.
    static func cookies(_ all: [HTTPCookie], in site: String, at now: Date = Date()) -> [Cookie] {
        matching(all.compactMap { Cookie($0, at: now) }, site)
    }

    /// The same of cookies already wrapped, for a read that compares several
    /// shared sites with one store's jar: each cookie is read once.
    private static func matching(_ cookies: [Cookie], _ site: String) -> [Cookie] {
        cookies.filter { $0.belongs(to: site) }
            .sorted { ($0.id.domain, $0.id.path, $0.id.name) < ($1.id.domain, $1.id.path, $1.id.name) }
    }

    // MARK: - filling a space's store

    /// Fills a space's store from the profile's for the sites it doesn't have
    /// yet. The profile's store is the copy every space follows, so a site it
    /// has no cookies for is taken out of the space's too: a sign-out made
    /// while this space was closed (or in an earlier run) stays a sign-out,
    /// rather than the space's old cookies coming back and being published
    /// to every space at their next change. Turning sharing on already looked
    /// for a sign-in in every space, closed ones included (`source`), and put
    /// it in the profile's store, so no sign-in that was meant to follow is
    /// lost here.
    private func seedNow(_ store: WKWebsiteDataStore, key: StoreKey, profile: UUID, sites: [String]) async {
        let canonical = Profiles.store(profile)
        guard store !== canonical else {
            for site in sites where Self.isShared(site, of: profile) {
                slots[Slot(store: key, site: site)] = State(seeded: true, known: [])
            }
            return
        }
        // Its session cookies of the last run first, or a session-cookie
        // sign-in would read as a sign-out (a second at most).
        await Self.restored(canonical)
        let all = await canonical.httpCookieStore.allCookies()
        for site in sites {
            guard Self.isShared(site, of: profile) else { continue }
            let wanted = Self.cookies(all, in: site)
            // Being turned on: the profile's store may not have the sign-in
            // yet. Leave the space's own cookies; copySite writes them.
            if wanted.isEmpty, copying.contains(Self.copyKey(site, profile)) {
                let present = Self.cookies(await store.httpCookieStore.allCookies(), in: site)
                slots[Slot(store: key, site: site)] = State(seeded: true, known: present)
                continue
            }
            await Self.copy(wanted, of: site, into: store)
            guard Self.isShared(site, of: profile) else { continue }
            slots[Slot(store: key, site: site)] = State(seeded: true, known: wanted)
        }
    }

    private func seed(_ store: WKWebsiteDataStore, key: StoreKey, profile: UUID, site: String) {
        let slot = Slot(store: key, site: site)
        var state = slots[slot] ?? State(seeded: false, known: [])
        guard !state.syncing else { return }
        state.syncing = true
        slots[slot] = state
        Task { @MainActor in
            await self.seedNow(store, key: key, profile: profile, sites: [site])
        }
    }

    /// A page is about to load: the sites this store doesn't have yet, from
    /// the profile's store. The stores' restores have finished before this is
    /// asked (beforeLoad).
    private func seedBeforeLoad(_ store: WKWebsiteDataStore, key: StoreKey, profile: UUID,
                                sites: [String]) async {
        let needed = sites.filter { slots[Slot(store: key, site: $0)]?.seeded != true }
        guard !needed.isEmpty else { return }
        for site in needed {
            var state = slots[Slot(store: key, site: site)] ?? State(seeded: false, known: [])
            state.syncing = true
            slots[Slot(store: key, site: site)] = state
        }
        await seedNow(store, key: key, profile: profile, sites: needed)
    }

    // MARK: - turning sharing on

    /// The first sign-in for SITE there is: the space in front, the profile's
    /// own store, then the other signed-out spaces in their order, open or
    /// not. With none, nil.
    private func source(for site: String, in store: WKWebsiteDataStore,
                        profile: UUID) async -> (WKWebsiteDataStore, [Cookie])? {
        let canonical = Profiles.store(profile)
        await Self.restored(store)
        let inFront = Self.cookies(await store.httpCookieStore.allCookies(), in: site)
        if !inFront.isEmpty { return (store, inFront) }
        if store !== canonical {
            await Self.restored(canonical)
            let shared = Self.cookies(await canonical.httpCookieStore.allCookies(), in: site)
            if !shared.isEmpty { return (canonical, shared) }
        }
        // The spaces not opened this run have no store to read: make them,
        // wait for their session cookies of the last run, and take the first
        // in the saved order with a sign-in.
        let others = await Self.allStores(of: profile)
        for info in others {
            guard info.store !== store, info.store !== canonical else { continue }
            let held = Self.cookies(info.cookies, in: site)
            if !held.isEmpty { return (info.store, held) }
        }
        return nil
    }

    /// Turning sharing on: the first sign-in found is copied to the profile's
    /// store and to every signed-out space whose store has been made so far.
    /// One not opened this run is seeded from the profile's before its next
    /// page loads, and was searched for a sign-in above.
    private func copySite(_ site: String, from store: WKWebsiteDataStore, profile: UUID) async {
        let canonical = Profiles.store(profile)
        guard Self.isShared(site, of: profile) else { return }
        let marker = Self.copyKey(site, profile)
        copying.insert(marker)
        defer { copying.remove(marker) }
        guard let (source, cookies) = await source(for: site, in: store, profile: profile) else {
            // Nobody is signed in anywhere. The site is marked shared; the
            // next sign-in in any space is the one that follows.
            guard Self.isShared(site, of: profile) else { return }
            if let key = Self.storeKey(canonical) {
                slots[Slot(store: key, site: site)] = State(seeded: true, known: [])
            }
            return
        }
        guard Self.isShared(site, of: profile) else { return }
        var targets = [canonical] + Spaces.ownStores(of: profile).map(\.store)
        var seen = Set<ObjectIdentifier>()
        targets = targets.filter { seen.insert(ObjectIdentifier($0)).inserted }
        var keys = targets.compactMap { Self.storeKey($0) }
        if let key = Self.storeKey(source), !keys.contains(key) { keys.append(key) }
        for key in keys {
            var state = slots[Slot(store: key, site: site)] ?? State(seeded: true, known: [])
            state.seeded = true
            state.syncing = true
            slots[Slot(store: key, site: site)] = state
        }
        let still: @MainActor () -> Bool = { Self.isShared(site, of: profile) }
        for target in targets where target !== source {
            guard still() else { return }
            await Self.copy(cookies, of: site, into: target)
            guard still() else { return }
        }
        guard still() else { return }
        for key in keys {
            slots[Slot(store: key, site: site)] = State(seeded: true, known: cookies)
        }
    }

    // MARK: - separating a shared site

    /// The store that would keep its copy if SITE were separated: the space
    /// in front when it has the site, else the profile's signed-in store,
    /// else the first signed-out space that does. Nil when no store has a
    /// cookie for it.
    static func keeperName(for site: String, of profile: UUID, preferring space: UUID?) async -> String? {
        let stores = await allStores(of: profile)
        return keeper(for: site, in: stores, preferring: space)?.info.name
    }

    /// The question both the site card and Settings ask when a shared site is
    /// turned off: stop sharing, or separate the spaces. `cancelled` runs if
    /// the question is put away, so a list that moved the row at once can put
    /// it back. `then` says whether they were separated, so the page can read
    /// the stores again.
    static func askToUnshare(_ site: String, of profile: UUID, preferring space: UUID?,
                             cancelled: (@MainActor () -> Void)? = nil,
                             then: @escaping (Bool) -> Void = { _ in }) {
        Task { @MainActor in
            let keeper = await keeperName(for: site, of: profile, preferring: space)
            var options = ["Stop Sharing"]
            if keeper != nil { options.append("Separate Spaces") }
            options.append("Cancel")
            Ask.choose("Stop sharing \(site)?", detail: unshareDetail(keeper), options: options,
                       destructive: keeper != nil ? 1 : nil) { choice in
                guard let choice else { cancelled?(); return }
                switch choice {
                case 0:
                    unshare(site, profile: profile)
                    then(false)
                case 1 where keeper != nil:
                    Task { @MainActor in
                        await separate(site, of: profile, preferring: space)
                        then(true)
                    }
                default:
                    cancelled?()
                }
            }
        }
    }

    private static func unshareDetail(_ keeper: String?) -> String {
        guard let keeper else {
            return "No space is signed in to this site. Turning sharing off keeps the cookies where they are."
        }
        return "The spaces still hold the same sign-in, so signing out in one can sign out the others. Separate Spaces keeps it in \(keeper) and signs the other spaces out; they can then sign in again for their own session."
    }

    /// Stops sharing SITE and gives the spaces genuinely separate sign-ins,
    /// as far as cookies can: one store keeps its copy, and every other
    /// store's cookies for the site are deleted, with their saved session
    /// cookies. The kept space keeps the old session; the others are signed
    /// out and may sign in again, with the same account or another, for
    /// sessions of their own.
    ///
    /// This can't create a session the site hasn't issued, and a site that
    /// allows only one active session may still end the kept one when
    /// another signs in. Stopping the share alone does not separate anything:
    /// the copies remain one session.
    static func separate(_ site: String, of profile: UUID, preferring space: UUID?) async {
        guard let site = normalized(site) else { return }
        // Stop following before clearing, so a page still open in another
        // space cannot write the cookies back through a read.
        setShared(false, site: site, profile: profile)
        let stores = await allStores(of: profile)
        guard let (keeper, kept) = keeper(for: site, in: stores, preferring: space) else {
            // No one is signed in: nothing to keep, so every copy goes.
            for info in stores {
                await Self.copy([], of: site, into: info.store)
                await SessionCookies.forget(site: site, in: info.store)
            }
            return
        }
        for info in stores where info.store !== keeper.store {
            await Self.copy([], of: site, into: info.store)
            await SessionCookies.forget(site: site, in: info.store)
        }
        shared.slots[Slot(store: keeper.key, site: site)] = State(seeded: true, known: kept)
    }

    private static func allStores(of profile: UUID) async -> [StoreInfo] {
        let canonical = Profiles.store(profile)
        await restored(canonical)
        var stores = [StoreInfo(key: .profile(profile), store: canonical,
                                name: "Signed-in spaces",
                                cookies: await canonical.httpCookieStore.allCookies())]
        // The saved order first, then any space this run knows that the file
        // hasn't been written with yet (a test's, or one being made).
        var spaces = Spaces.read(profile: profile)
        let known = Set(spaces.map(\.id))
        spaces += Spaces.known.values.filter { $0.profileID == profile && !known.contains($0.id) }
        for space in spaces where Spaces.ownsStore(space.id) {
            let store = Spaces.store(for: space.id)
            await restored(store)
            stores.append(StoreInfo(key: .space(space.id), store: store, name: space.name,
                                    cookies: await store.httpCookieStore.allCookies()))
        }
        return stores
    }

    private static func keeper(for site: String, in stores: [StoreInfo],
                               preferring space: UUID?) -> (info: StoreInfo, cookies: [Cookie])? {
        if let space, let preferred = stores.first(where: { $0.key == .space(space) }) {
            let held = cookies(preferred.cookies, in: site)
            if !held.isEmpty { return (preferred, held) }
        }
        // The profile's signed-in store is always first in `allStores`.
        if let canonical = stores.first {
            let held = cookies(canonical.cookies, in: site)
            if !held.isEmpty { return (canonical, held) }
        }
        for info in stores {
            let held = cookies(info.cookies, in: site)
            if !held.isEmpty { return (info, held) }
        }
        return nil
    }

    // MARK: - forgetting

    /// Prunes cached mirror state for `store`, keeping only cookies allowed by
    /// `keepList` so cleared domains cannot be re-seeded when mirroring resumes.
    /// Leaves the profile's shared-site configuration intact.
    static func pruneSlots(in store: WKWebsiteDataStore, keeping keepList: ExitKeepList) {
        guard let key = Self.storeKey(store) else { return }
        shared.pruneSlots(matching: { $0 == key }, keeping: keepList)
    }

    /// Prunes cached mirror state for a store identifier (opened or not).
    static func pruneSlots(identifier: UUID, keeping keepList: ExitKeepList) {
        shared.pruneSlots(matching: { storeKey in
            switch storeKey {
            case .profile(let id), .space(let id): return id == identifier
            }
        }, keeping: keepList)
    }

    private func pruneSlots(matching: (StoreKey) -> Bool, keeping keepList: ExitKeepList) {
        var next: [Slot: State] = [:]
        for (slot, var state) in slots {
            guard matching(slot.store) else {
                next[slot] = state
                continue
            }
            let keptCookies = state.known.filter { keepList.matchesHost($0.id.domain) }
            if keptCookies.isEmpty && !keepList.matchesRecord(slot.site) {
                continue
            }
            state.known = keptCookies
            state.syncing = false
            next[slot] = state
        }
        slots = next
    }

    /// A space's or profile's store erased or emptied, by its id: nothing to
    /// compare with when it is used again. By id, not by the store: a space's
    /// store is let go of before it is erased, so its identity no longer
    /// names it (Spaces.erase).
    static func forget(identifier: UUID) {
        shared.slots = shared.slots.filter { slot in
            switch slot.key.store {
            case .profile(let id): return id != identifier
            case .space(let id): return id != identifier
            }
        }
    }

    /// A profile gone, with its list.
    static func forget(profile: UUID) {
        Store.settings.removeObject(forKey: prefix + profile.uuidString.lowercased())
        shared.slots = shared.slots.filter { Self.profile(of: $0.key.store) != profile }
    }

    private func forget(site: String, of profile: UUID) {
        slots = slots.filter { !($0.key.site == site && Self.profile(of: $0.key.store) == profile) }
    }

    private static func storeKey(_ store: WKWebsiteDataStore) -> StoreKey? {
        if let profile = Profiles.profile(of: store) { return .profile(profile) }
        if let space = Spaces.owner(of: store) { return .space(space) }
        return nil
    }

    private static func profile(of key: StoreKey) -> UUID {
        switch key {
        case .profile(let id): return id
        case .space(let id): return Spaces.profile(of: id)
        }
    }
}
