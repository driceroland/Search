import AppKit
import Foundation
import WebKit
import CryptoKit

// Where everything this browser keeps is kept.
//
// One place, and one rule: a run started for testing never touches the folder
// or the settings of the browser somebody is actually using. Sharing them once
// cost a person their pinned tabs, which is not a mistake worth being able to
// make twice.

enum Store {
    /// A run is a test run if it says so, or if it is being run straight out
    /// of the build folder rather than from an installed app. The second half
    /// is not belt and braces: a development build launched from a terminal
    /// once wrote over somebody's real session, and asking a person to
    /// remember a flag is not a safeguard.
    ///
    /// Asked a hundred thousand times in a launch's first seconds with
    /// hundreds of tabs: read with getenv, not ProcessInfo's environment,
    /// which is a fresh dictionary of every variable at each call (13 MB
    /// allocated and freed again in ten seconds at 400 tabs), and still
    /// read each time, as a unit test sets SEARCH_PROBE before its world.
    static var testing: Bool { getenv("SEARCH_PROBE") != nil || fromBuildFolder }
    private static let fromBuildFolder = Bundle.main.executablePath?.contains("/.build/") == true

    /// Which test world a test run lives in. SEARCH_PROBE=1, or a run from
    /// the build folder, is the test world, "Search (test)". SEARCH_PROBE=
    /// <name> is a world of its own, "Search (<name>)", with settings and
    /// WebKit stores of its own: two sessions testing at once, or a
    /// measurement that needs a browser nobody has installed anything in,
    /// never borrow each other's. Nil for the browser somebody is using.
    static let world: String? = {
        guard testing else { return nil }
        let asked = (ProcessInfo.processInfo.environment["SEARCH_PROBE"] ?? "").lowercased()
            .filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
        return asked.isEmpty || asked == "1" || asked == "test" ? "test" : asked
    }()

    /// A test run there to be weighed and timed rather than driven
    /// (SEARCH_MEASURE beside SEARCH_PROBE). It keeps what the shipped
    /// browser does where test runs otherwise differ — hidden pages slowed
    /// the way WebKit slows them, App Nap left to macOS — so what gets
    /// measured is what people get.
    static var measuring: Bool {
        testing && getenv("SEARCH_MEASURE") != nil
    }

    /// A caller-selected root for Search's own files. WebKit still owns its
    /// website data location; its persistent stores are separated by the
    /// identifiers derived below.
    static let userDataDirectory: URL? = {
        do {
            guard let parsed = try UserDataDirectory.parse(
                CommandLine.arguments,
                workingDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            ) else { return nil }
            return try UserDataDirectory.prepare(parsed)
        } catch {
            fputs("Search: \(error)\n", stderr)
            exit(EXIT_FAILURE)
        }
    }()

    /// WebKit's identifiers have to differ when a user chooses another data
    /// root, while the identifiers under the default root stay compatible.
    static func websiteStoreIdentifier(_ identifier: UUID, root: URL? = userDataDirectory) -> UUID {
        guard let root else { return identifier }
        let input = Data("\(root.path)|\(identifier.uuidString.lowercased())".utf8)
        var bytes = Array(SHA256.hash(data: input).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// Personal's persistent store on a custom root. The rootless install
    /// keeps using WebKit's bundle-default store, as it always has.
    static func personalWebsiteStoreIdentifier(root: URL? = userDataDirectory) -> UUID? {
        guard let root else { return nil }
        return websiteStoreIdentifier(probeStore(1), root: root)
    }

    /// Cookies, sign-ins, caches. WebKit keeps its default store per bundle,
    /// not per folder, so a test run got every site already signed in — and
    /// "sign out of everything" in a test run signed the real browser out.
    /// A test run gets a store of its own, under a fixed name so it persists
    /// between probes the way the real one does. Wiping the test store is
    /// then as safe as wiping its folder. A custom root also gets its own
    /// persistent store; with no custom root, production keeps WebKit's
    /// bundle-default store.
    static var websites: WKWebsiteDataStore {
        if let identifier = personalWebsiteStoreIdentifier() {
            return WKWebsiteDataStore(forIdentifier: identifier)
        }
        guard testing, !ownContainer else { return .default() }
        return WKWebsiteDataStore(forIdentifier: websiteStoreIdentifier(probeStore(1)))
    }

    /// Settings › Privacy › Prevent cross-site tracking, turned off. WebKit's
    /// tracking prevention, as in Safari, clears what a site it has seen
    /// redirect you — a sign-in through Google or Apple, say — left in local
    /// storage once you haven't opened it for a week or a month of use, and a
    /// site it counts as a tracker loses its cookies too: you are signed out.
    /// Turned off, that stops, and so does the rest of it: a site framed in
    /// another gets its cookies again, so trackers can follow you across
    /// sites, as in Chrome. On unless turned off; until then its flag is not
    /// touched.
    @MainActor static var keepsSignIns = false {
        didSet {
            guard keepsSignIns != oldValue else { return }
            Spaces.everyStore.forEach(followSignIns)
        }
    }

    /// The switch through a name outside the public framework — Safari's
    /// "Prevent cross-site tracking" is the same one.
    @MainActor static func followSignIns(_ store: WKWebsiteDataStore) {
        guard networking else { owedSignIns.add(store); return }
        followCookies(store)
        let set = NSSelectorFromString("_setResourceLoadStatisticsEnabled:")
        guard store.responds(to: set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(store.method(for: set), to: Setter.self)(store, set, !keepsSignIns)
    }

    /// Something done to a page through Search's own controls on its behalf
    /// — the floating video's play, pause and skip, the player at the foot
    /// of the sidebar, ⇧⌘M — counted as using the site, as a click on the
    /// page is. Tracking prevention (above) wipes a site it counts as a
    /// tracker once nobody has used it for 30 days, and youtube.com, framed
    /// on every other site, is one: someone who only ever watched, pausing
    /// from the floating video, was signed out every few weeks. A script
    /// run in the page never counts, even with the gesture WebKit lends it
    /// (measured), so it is told so through a name outside the public
    /// framework, the one Safari's own testing uses. Only for a site's own
    /// http(s) page, and only while tracking prevention is on.
    @MainActor static func interacted(with web: WKWebView) {
        guard !keepsSignIns, let url = web.url else { return }
        interacted(with: url, in: web.configuration.websiteDataStore)
    }

    @MainActor static func interacted(with url: URL, in store: WKWebsiteDataStore, done: @escaping () -> Void = {}) {
        let log = NSSelectorFromString("_logUserInteraction:completionHandler:")
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil,
              store.responds(to: log) else { return done() }
        typealias Log = @convention(c) (AnyObject, Selector, NSURL, @escaping @convention(block) () -> Void) -> Void
        unsafeBitCast(store.method(for: log), to: Log.self)(store, log, url as NSURL, done)
    }

    /// Off, the store's cookie policy is Always too: left as it was, it took
    /// cookies only from the page's own site, and a site framed in another —
    /// a Kaltura video in a Brightspace course — still got none. WebKit keeps
    /// the policy with the store, so it is set back when the switch is on, and
    /// at launch for every store, which an earlier run may have left at Always.
    @MainActor static func followCookies(_ store: WKWebsiteDataStore) {
        guard networking else { owedCookies.add(store); return }
        // Its session cookies from the last run, before the first page is
        // loaded into it (SessionCookies.swift).
        SessionCookies.keep(store)
        let jar = store.httpCookieStore
        let policy = NSSelectorFromString("_setCookieAcceptPolicy:completionHandler:")
        guard jar.responds(to: policy) else { return }
        typealias Policy = @convention(c) (AnyObject, Selector, UInt, @escaping @convention(block) () -> Void) -> Void
        let accept: HTTPCookie.AcceptPolicy = keepsSignIns ? .always : .onlyFromMainDocumentDomain
        unsafeBitCast(jar.method(for: policy), to: Policy.self)(jar, policy, accept.rawValue) {}
    }

    /// Whether anything has needed WebKit's network process yet. Telling a
    /// store its cookie policy starts that process, and it was told at
    /// launch: a browser at rest on a new tab ran com.apple.WebKit.Networking
    /// (5.7 MB) for nothing. Until a page is restored at launch, the first
    /// click or key (`networkOnFirstInput`), a link from another app, the
    /// first page view, an extension's loading or a download (`network()`),
    /// what the stores are to be told waits here, and is told then, before
    /// anything loads into them.
    @MainActor private(set) static var networking = false
    @MainActor private static let owedCookies = NSHashTable<WKWebsiteDataStore>.weakObjects()
    @MainActor private static let owedSignIns = NSHashTable<WKWebsiteDataStore>.weakObjects()

    /// Called before anything is loaded into a website store: from then on
    /// stores are told at once, and those that waited are told now.
    @MainActor static func network() {
        guard !networking else { return }
        networking = true
        if let monitor = firstInput { NSEvent.removeMonitor(monitor) }
        firstInput = nil
        let signIns = owedSignIns.allObjects
        let cookies = owedCookies.allObjects.filter { !owedSignIns.contains($0) }
        owedSignIns.removeAllObjects()
        owedCookies.removeAllObjects()
        signIns.forEach(followSignIns)
        cookies.forEach(followCookies)
        // Every store there is, not only those still waiting above: their
        // session cookies from the last run come back before the page loads.
        Spaces.everyStore.forEach(SessionCookies.keep)
    }

    /// Started cold with the first page, WebKit's network process held it
    /// back about 110 ms (the page's own process waits for it before it can
    /// start), so it is started at the first sign of one coming: a click or
    /// a key anywhere in Search, ahead of the button's release or the Return
    /// that loads it. A browser left alone on its new tab never starts it.
    /// Measured (Tests/mem_at_rest.py --page): typed into the new tab, the
    /// first page is as quick as before; asked for with no click or key
    /// first (a link from another app, an agent), it is ~110 ms later, once.
    @MainActor private static var firstInput: Any?

    @MainActor static func networkOnFirstInput() {
        guard !networking, firstInput == nil else { return }
        firstInput = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { event in
            MainActor.assumeIsolated { network() }
            return event
        }
    }

    /// A test copy of the app under a bundle id of its own has a WebKit
    /// container of its own too, so it can use WebKit's default store and
    /// extension configuration — the ones the real browser uses, which
    /// differ from stores made by identifier in how long extension workers
    /// are let live.
    static var ownContainer: Bool {
        (Bundle.main.bundleIdentifier ?? "") != "com.officecommun.search"
    }

    /// The fixed identifiers of a test world's WebKit stores: 1 for websites,
    /// 2 for extensions. The test world's are 5E4C0000-0000-4000-8000-00000000000k,
    /// the ones fresh.sh wipes; a named world puts a hash of its name (FNV-1a,
    /// 32 bits) in place of the second and third groups of zeros, so each
    /// keeps its own from one run to the next.
    static func probeStore(_ kind: UInt32) -> UUID {
        var hash: UInt32 = 0
        if let world, world != "test" {
            hash = 2_166_136_261
            for byte in world.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        }
        let text = String(format: "5E4C%04X-%04X-4000-8000-%012X", hash >> 16, hash & 0xFFFF, kind)
        return UUID(uuidString: text)!
    }

    /// The app was called Office Browser until September 2026. Everything it
    /// kept — the session, the pins, the history, what is hidden on each site
    /// — moves to the new name the first time the new name runs, and the
    /// settings are copied across. Nothing is left to be lost.
    static let folder: URL = {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let home = support.appendingPathComponent(world.map { "Search (\($0))" } ?? "Search", isDirectory: true)
        let root = coordinatedFolder(
            userDataDirectory: userDataDirectory,
            defaultFolder: home,
            defaultLockDirectory: support,
            testing: testing
        )
        if userDataDirectory != nil { return root }
        if !testing {
            let old = support.appendingPathComponent("Office Browser", isDirectory: true)
            let files = FileManager.default
            if !files.fileExists(atPath: home.path), files.fileExists(atPath: old.path) {
                try? files.moveItem(at: old, to: home)
            }
        }
        return root
    }()

    /// Picks the active root and claims it before any caller reads or writes
    /// its files. The coordination closure keeps the path testable without
    /// starting or exiting a second app process in unit tests.
    static func coordinatedFolder(
        userDataDirectory: URL?,
        defaultFolder: URL,
        defaultLockDirectory: URL,
        testing: Bool,
        coordinate: (URL, URL) -> Void = InstanceCoordinator.start
    ) -> URL {
        let root = userDataDirectory ?? defaultFolder
        if !testing {
            // Keep every lock under the same per-user directory. A custom
            // path can name Search's ordinary folder too, so choosing the
            // lock location from the option would let those launches race.
            // For the default root this also leaves the new folder absent
            // until the one-time move from Office Browser below.
            coordinate(root, defaultLockDirectory)
        }
        return root
    }

    static func file(_ name: String) -> URL {
        folder.appendingPathComponent(name)
    }

    /// A file that didn't decode is set aside rather than overwritten the
    /// next time something is saved over it — bookmarks, history and a
    /// session are the kind of thing nobody wants to lose to a bad read with
    /// no trace of what was there. Failing to move it is fine: the read
    /// already came back empty either way, and there's nothing further to
    /// do about a folder that won't take a rename.
    static func quarantine(_ file: URL) {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = file.deletingLastPathComponent()
            .appendingPathComponent("\(file.deletingPathExtension().lastPathComponent).unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: file, to: aside)
    }

    /// What a file that holds the shape of somebody's browser — spaces,
    /// pins, pin folders, tabs and groups, windows, profiles — held, when it
    /// didn't read (idea 1458): set aside (quarantine), then the newest copy
    /// Backups kept that does read, put back in its place. Nil when there is
    /// none: the caller starts from nothing, as it always did.
    static func recover(_ file: URL, reads: (Data) -> Bool) -> Data? {
        quarantine(file)
        for copy in Backups.copies(of: file.lastPathComponent) {
            guard let data = try? Data(contentsOf: copy), reads(data) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? data.write(to: file, options: .atomic)) != nil else { return data }
            return data
        }
        return nil
    }
}

/// Copies of the files that hold the shape of somebody's browser, kept in
/// Backups/ beside them (idea 1458: after a restart, three spaces with their
/// pins, folders, groups and tabs were gone, and nothing on the disk said
/// what they had been).
///
///   - Backups/latest/<name>: what was last written to it, the same bytes.
///   - Backups/<yyyy-MM-dd>/<name>: the file as it was before the first
///     time it was replaced that day; the last 14 such days are kept. A
///     loss written over many times since still has yesterday's.
///   - Backups/shrunk/<stem>.<stamp>.json: the file as it was before being
///     replaced by one under a quarter of its size, a full row by an empty
///     one; the last 30 are kept.
///   - Backups/removed/<stem>.<stamp>.json: a space's session file when
///     sync deleted the space (another device's list); the last 30 kept.
///   - Backups/deleted/<stem>.<stamp>.json: the same for a space you
///     deleted yourself, kept 7 days in case it was a slip.
///
/// They hold the addresses of tabs, so they go with what they record:
/// clearing history or signing out of everything empties Backups/ whole
/// (`wipe`), and deleting a profile takes its spaces' copies and every
/// copy of the files all profiles share (`forget`). Backups/ is in
/// Search's own folder only: neither sync (Sync.swift writes its own
/// folder from values, ICloudSync sends records) ever reads it. Time
/// Machine keeps it, as it keeps the files themselves.
///
/// A copy, not a hard link: a link shares the file's bytes, and anything
/// that ever wrote the file in place would spoil its backup with it. A copy
/// per write doubles what a save writes, a few kilobytes as a rule. Nothing
/// here is ever read back except by `Store.recover`, when a file doesn't
/// read.
enum Backups {
    /// The files kept: by their name in the store's folder.
    static func keeps(_ name: String) -> Bool {
        ["spaces.json", "pins.json", "pin-folders.json", "windows.json", "profiles.json", "session.json"].contains(name)
            || (name.hasPrefix("session-") && name.hasSuffix(".json"))
    }

    static let days = 14
    static let most = 30
    /// How long a space you deleted yourself keeps its tabs here.
    static let deletedFor: TimeInterval = 7 * 24 * 3600

    /// Why a space's session file is going (Session.erase).
    enum Going {
        /// Sync deleted the space: kept in removed/.
        case bySync
        /// You deleted it: kept in deleted/ for 7 days.
        case byYou
        /// Gone with its profile, or anything else: not kept.
        case forGood
    }

    static var folder: URL { Store.folder.appendingPathComponent("Backups", isDirectory: true) }

    private static let lock = NSLock()

    /// `file` is about to be replaced by `data`: the copies it calls for,
    /// made. Only for a file of the store's folder that Backups keeps.
    static func before(replacing file: URL, with size: Int) {
        let name = file.lastPathComponent
        guard keeps(name), file.deletingLastPathComponent().standardizedFileURL == Store.folder.standardizedFileURL,
              let old = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
        else { return }
        lock.lock()
        defer { lock.unlock() }
        let files = FileManager.default
        let day = folder.appendingPathComponent(today(), isDirectory: true)
        let copy = day.appendingPathComponent(name)
        if !files.fileExists(atPath: copy.path) {
            let fresh = !files.fileExists(atPath: day.path)
            try? files.createDirectory(at: day, withIntermediateDirectories: true)
            keep(file, as: copy)
            if fresh { prune() }
        }
        if old > 1024, size * 4 < old {
            let shrunk = folder.appendingPathComponent("shrunk", isDirectory: true)
            try? files.createDirectory(at: shrunk, withIntermediateDirectories: true)
            keep(file, as: shrunk.appendingPathComponent("\(stem(name)).\(stamp()).json"))
            trim(shrunk)
        }
    }

    /// `file` was just written with `data`: the same bytes kept in
    /// Backups/latest, what a file that stops reading goes back to first.
    /// A file written once (pins.json, as a rule, the day the pins came)
    /// otherwise has no copy of what it holds anywhere but itself.
    static func wrote(_ file: URL, _ data: Data) {
        let name = file.lastPathComponent
        guard keeps(name), file.deletingLastPathComponent().standardizedFileURL == Store.folder.standardizedFileURL else { return }
        let latest = folder.appendingPathComponent("latest", isDirectory: true)
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: latest, withIntermediateDirectories: true)
        try? data.write(to: latest.appendingPathComponent(name), options: .atomic)
    }

    /// A space's session file, its space deleted: moved here, or for good.
    static func setAside(_ file: URL, _ going: Going) {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        lock.lock()
        defer { lock.unlock() }
        let files = FileManager.default
        let into: URL
        switch going {
        case .bySync: into = folder.appendingPathComponent("removed", isDirectory: true)
        case .byYou: into = folder.appendingPathComponent("deleted", isDirectory: true)
        case .forGood:
            try? files.removeItem(at: file)
            return
        }
        try? files.createDirectory(at: into, withIntermediateDirectories: true)
        let to = into.appendingPathComponent("\(stem(file.lastPathComponent)).\(stamp()).json")
        if (try? files.moveItem(at: file, to: to)) == nil { try? files.removeItem(at: file) }
        trim(into)
        expire()
    }

    /// Everything kept, gone: history cleared, or signed out of everything.
    /// What is being written as this runs lands in the folder made again.
    static func wipe() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: folder)
        // And the files set aside for not reading (Store.quarantine): they
        // hold the same rows.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Store.folder.path)) ?? []
        where unreadable(name) != nil {
            try? FileManager.default.removeItem(at: Store.file(name))
        }
    }

    /// History cleared from `cutoff` on (#1835): the day folders from the
    /// cutoff's day onward, and latest/ and shrunk/, which may hold rows of
    /// any time since. Older days stay, with what they held before.
    static func wipe(since cutoff: Date, calendar: Calendar = .current) {
        lock.lock()
        defer { lock.unlock() }
        let files = FileManager.default
        let first = day(of: cutoff, calendar: calendar)
        for folder in dayFolders() where folder.lastPathComponent >= first {
            try? files.removeItem(at: folder)
        }
        for sub in ["latest", "shrunk"] {
            try? files.removeItem(at: folder.appendingPathComponent(sub, isDirectory: true))
        }
    }

    /// How many copies of a bookmarks list Replace Bookmarks… keeps.
    static let bookmarkCopies = 5

    /// A profile's bookmarks just before Replace Bookmarks… takes their
    /// place: kept as Backups/<list>.<stamp>.json, the last five of each
    /// list, so a wrong file chosen doesn't lose them for good.
    @discardableResult
    static func keepBookmarks(_ data: Data, list fileName: String) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let prefix = stem(fileName) + "."
        let copy = folder.appendingPathComponent(prefix + stamp() + ".json")
        guard (try? data.write(to: copy, options: .atomic)) != nil else { return nil }
        for old in bookmarkCopies(prefix).dropFirst(bookmarkCopies) { try? files.removeItem(at: old) }
        return copy
    }

    /// A bookmarks list's copies, newest first.
    static func bookmarkCopies(of fileName: String) -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return bookmarkCopies(stem(fileName) + ".")
    }

    /// A profile deleted: the copies of its bookmarks go with it.
    static func forgetBookmarks(of fileName: String) {
        lock.lock()
        defer { lock.unlock() }
        for copy in bookmarkCopies(stem(fileName) + ".") { try? FileManager.default.removeItem(at: copy) }
    }

    private static func bookmarkCopies(_ prefix: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) && Int(stampOf($0, after: prefix)) != nil }
            .sorted { Int(stampOf($0, after: prefix)) ?? 0 > Int(stampOf($1, after: prefix)) ?? 0 }
    }

    /// The kept file's name a file set aside for not reading was, or nil.
    private static func unreadable(_ name: String) -> String? {
        guard let range = name.range(of: ".unreadable-") else { return nil }
        let was = String(name[..<range.lowerBound]) + ".json"
        return keeps(was) ? was : nil
    }

    /// A profile deleted: every copy of its spaces' session files, and of
    /// the files every profile shares (they list its spaces, pins and
    /// windows), wherever they are kept.
    static func forget(spaces: [UUID]) {
        lock.lock()
        defer { lock.unlock() }
        let ids = spaces.map(\.uuidString)
        let shared = ["spaces", "pins", "pin-folders", "windows", "profiles"]
        let files = FileManager.default
        guard let walk = files.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        for case let url as URL in walk {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true else { continue }
            let name = url.lastPathComponent
            let base = name.split(separator: ".").first.map(String.init) ?? name
            if ids.contains(where: name.contains) || shared.contains(base) { try? files.removeItem(at: url) }
        }
        for name in (try? files.contentsOfDirectory(atPath: Store.folder.path)) ?? [] {
            guard let was = unreadable(name), ids.contains(where: was.contains) || shared.contains(stem(was)) else { continue }
            try? files.removeItem(at: Store.file(name))
        }
    }

    /// What you deleted yourself, gone once it is a week old.
    static func expire(now: Date = Date()) {
        let deleted = folder.appendingPathComponent("deleted", isDirectory: true)
        for url in (try? FileManager.default.contentsOfDirectory(at: deleted, includingPropertiesForKeys: nil)) ?? []
        where now.timeIntervalSince(modified(url)) > deletedFor {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Every kept copy of a file, newest first: the ones kept before it
    /// shrank, then by day.
    static func copies(of name: String) -> [URL] {
        let files = FileManager.default
        let shrunk = (try? files.contentsOfDirectory(at: folder.appendingPathComponent("shrunk"), includingPropertiesForKeys: nil)) ?? []
        let prefix = stem(name) + "."
        let before = shrunk.filter { $0.lastPathComponent.hasPrefix(prefix) && Int(stampOf($0, after: prefix)) != nil }
            .sorted { stampOf($0, after: prefix) > stampOf($1, after: prefix) }
        let byDay = dayFolders().reversed().map { $0.appendingPathComponent(name) }
            .filter { files.fileExists(atPath: $0.path) }
        // The latest first, then newest first across the rest: a shrunk
        // copy is stamped, a day's copy is that day's.
        let latest = [folder.appendingPathComponent("latest").appendingPathComponent(name)]
            .filter { files.fileExists(atPath: $0.path) }
        return latest + (before + byDay).sorted { modified($0) > modified($1) }
    }

    // MARK: -

    private static func keep(_ file: URL, as copy: URL) {
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: file, to: copy)
    }

    private static func dayFolders() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.count == 10 && $0.lastPathComponent.first?.isNumber == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func prune() {
        let all = dayFolders()
        for old in all.dropLast(days) { try? FileManager.default.removeItem(at: old) }
        expire()
    }

    private static func trim(_ folder: URL) {
        let all = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { modified($0) > modified($1) }
        for old in all.dropFirst(most) { try? FileManager.default.removeItem(at: old) }
    }

    private static func modified(_ url: URL) -> Date {
        // A copy keeps its file's dates: a stamped copy is ordered by its
        // stamp, and a day's by the start of its day, as it holds what the
        // file was before that day's first write.
        let name = url.lastPathComponent
        if let dot = name.dropLast(5).lastIndex(of: "."), let stamp = Double(name[name.index(after: dot)...].dropLast(5)) {
            return Date(timeIntervalSince1970: stamp / 1000)
        }
        let day = url.deletingLastPathComponent().lastPathComponent
        let parts = day.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3, let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            return date
        }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date ?? .distantPast
    }

    private static func stem(_ name: String) -> String {
        name.hasSuffix(".json") ? String(name.dropLast(5)) : name
    }

    private static func stampOf(_ url: URL, after prefix: String) -> String {
        String(url.lastPathComponent.dropFirst(prefix.count).dropLast(5))
    }

    /// Milliseconds: two copies of one file in a second each keep a name.
    private static func stamp() -> String { String(Int(Date().timeIntervalSince1970 * 1000)) }

    private static func today() -> String { day(of: Date()) }

    /// A day folder's name: 2026-11-30.
    static func day(of date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension Store {

    /// Settings live apart too: a test that changes what the tabs wear or
    /// where the tabs go must not change yours. An explicit data root gets
    /// its own persistent defaults suite; the normal install keeps its bundle
    /// defaults exactly where they are today.
    static let settings: UserDefaults = {
        if let userDataDirectory {
            guard let isolated = userDefaults(forDataRoot: userDataDirectory) else {
                fputs("Search: couldn't create preferences for the selected data directory.\n", stderr)
                exit(EXIT_FAILURE)
            }
            return isolated
        }
        guard testing else {
            carryOver(into: .standard)
            return .standard
        }
        let suite = world == "test" ? "com.officecommun.search.test" : "com.officecommun.search.test.\(world ?? "")"
        return UserDefaults(suiteName: suite) ?? .standard
    }()

    static func settingsSuiteName(for root: URL?) -> String? {
        guard let root else { return nil }
        let digest = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8))
        let suffix = digest.map { String(format: "%02x", $0) }.joined()
        return "com.officecommun.search.data.\(suffix)"
    }

    static func userDefaults(forDataRoot root: URL?) -> UserDefaults? {
        guard let root else { return .standard }
        guard let suite = settingsSuiteName(for: root) else { return nil }
        return UserDefaults(suiteName: suite)
    }

    /// The old bundle's defaults, read once and written under the new one.
    private static func carryOver(into fresh: UserDefaults) {
        guard !fresh.bool(forKey: "carried"),
              let old = UserDefaults(suiteName: "com.driceroland.officebrowser")
        else { return }
        for (key, value) in old.dictionaryRepresentation()
        where fresh.object(forKey: key) == nil && !key.hasPrefix("NS") && !key.hasPrefix("Apple") {
            fresh.set(value, forKey: key)
        }
        // The window comes back where it was, under its new name.
        if let frame = old.string(forKey: "NSWindow Frame office-browser") {
            fresh.set(frame, forKey: "NSWindow Frame search")
        }
        fresh.set(true, forKey: "carried")
    }
}

/// Files written in the background, one at a time and the newest last.
///
/// Each save used to go to a concurrent queue on its own: two saves of the
/// same file a moment apart could land in either order, and the session
/// written at quit could be overwritten by an older one still on its way —
/// yesterday's tabs coming back instead of today's. Here every write joins
/// one serial queue, and a write that a newer one of the same file has
/// overtaken is dropped, including when the newer one was written at once
/// on the way out.
enum Disk {
    private static let queue = DispatchQueue(label: "search.disk", qos: .utility)
    private static let lock = NSLock()
    /// The newest write asked for, by file.
    nonisolated(unsafe) private static var newest: [URL: Int] = [:]
    nonisolated(unsafe) private static var count = 0

    /// `encode` runs where the write does. `now` writes on the calling
    /// thread: quitting doesn't wait for a queue.
    static func write(_ file: URL, now: Bool = false, _ encode: @escaping @Sendable () -> Data?) {
        lock.lock()
        count += 1
        let turn = count
        newest[file] = turn
        lock.unlock()
        // Overtaken: something newer of this file was asked for since.
        let current: @Sendable () -> Bool = {
            lock.lock()
            defer { lock.unlock() }
            return newest[file] == turn
        }
        let put: @Sendable () -> Void = {
            guard current(), let data = encode() else { return }
            // Written beside it with no lock held, and only put in its place
            // under the lock: held for the whole write, a write at once on the
            // main thread waited for whatever was being written in the
            // background — the whole history, say.
            let folder = file.deletingLastPathComponent()
            let aside = folder.appendingPathComponent(".\(file.lastPathComponent).\(turn).writing")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? data.write(to: aside)) != nil else { return }
            // What it replaces, kept first (idea 1458).
            Backups.before(replacing: file, with: data.count)
            lock.lock()
            defer { lock.unlock() }
            if newest[file] == turn, rename(aside.path, file.path) == 0 {
                // Under the lock, so the latest copy is the newest write's;
                // only the few small files Backups keeps.
                Backups.wrote(file, data)
                return
            }
            try? FileManager.default.removeItem(at: aside)
        }
        if now { put() } else { queue.async(execute: put) }
    }

    /// The file gone, after any write of it already asked for — and none
    /// asked for before this lands it again.
    static func remove(_ file: URL) {
        lock.lock()
        count += 1
        let turn = count
        newest[file] = turn
        lock.unlock()
        queue.async {
            lock.lock()
            defer { lock.unlock() }
            guard newest[file] == turn else { return }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Everything asked for so far, written — for the way out.
    static func drain() {
        queue.sync {}
    }
}
