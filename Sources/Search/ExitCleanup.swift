import Darwin
import Foundation
import os
import WebKit

/// Sites the user chose to keep when clearing browsing data on exit.
///
/// Parses a multiline list into normalized ASCII hostnames and canonical IP
/// addresses, rejecting malformed inputs and bare public suffixes so a typo
/// cannot preserve unrelated websites.
struct ExitKeepList: Equatable, Sendable {
    /// Valid normalized entries (lowercase ASCII/punycode domains, `localhost`,
    /// or canonical IPv4/IPv6 addresses).
    let entries: Set<String>
    /// Non-empty trimmed lines that were rejected during parsing, in order.
    let invalidEntries: [String]

    private let domainEntries: Set<String>
    private let ipEntries: Set<String>
    /// Registrable domains for non-IP, non-`localhost` entries, used when
    /// matching WebKit's eTLD+1 `WKWebsiteDataRecord.displayName`.
    private let recordDomains: Set<String>

    init(_ raw: String, isSuffix: ((String) -> Bool)? = ExitKeepList.systemSuffix) {
        var domains = Set<String>()
        var ips = Set<String>()
        var records = Set<String>()
        var invalid: [String] = []

        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            guard let normalized = Self.normalizeEntry(trimmed, isSuffix: isSuffix) else {
                invalid.append(trimmed)
                continue
            }
            if Self.canonicalIP(normalized) != nil {
                ips.insert(normalized)
            } else {
                domains.insert(normalized)
                if !Self.isLocalhost(normalized) {
                    records.insert(Registrable.domain(of: normalized, isSuffix: isSuffix))
                }
            }
        }

        self.domainEntries = domains
        self.ipEntries = ips
        self.recordDomains = records
        self.entries = domains.union(ips)
        self.invalidEntries = invalid
    }

    var isEmpty: Bool { entries.isEmpty }

    /// Matches a concrete hostname (e.g. a cookie domain or origin host).
    ///
    /// Domains match themselves and dot-boundary subdomains (`github.com`
    /// matches `api.github.com`, never `notgithub.com` or
    /// `github.com.evil.com`). IP addresses match exactly.
    func matchesHost(_ rawHost: String) -> Bool {
        guard !entries.isEmpty, let host = Self.normalizeLookup(rawHost) else { return false }
        if Self.canonicalIP(host) != nil {
            return ipEntries.contains(host)
        }
        return domainEntries.contains { Self.hostMatches($0, host: host) }
    }

    /// Matches a `WKWebsiteDataRecord.displayName`.
    ///
    /// WebKit groups site storage records by registrable domain (eTLD+1), so
    /// a kept subdomain like `mail.google.com` must retain the `google.com`
    /// record. IP addresses and `localhost` never widen across domains.
    func matchesRecord(_ displayName: String,
                       isSuffix: ((String) -> Bool)? = ExitKeepList.systemSuffix) -> Bool {
        guard !entries.isEmpty, let host = Self.normalizeLookup(displayName) else { return false }
        if Self.canonicalIP(host) != nil {
            return ipEntries.contains(host)
        }
        if domainEntries.contains(where: { Self.hostMatches($0, host: host) }) {
            return true
        }
        guard !Self.isLocalhost(host), !recordDomains.isEmpty, isSuffix?(host) != true else {
            return false
        }
        let registrable = Registrable.domain(of: host, isSuffix: isSuffix)
        return recordDomains.contains(registrable)
    }

    // MARK: - normalization

    private static var systemSuffix: ((String) -> Bool)? {
        Passkeys.publicSuffix.map { test in { test($0 as CFString) } }
    }

    private static func isLocalhost(_ host: String) -> Bool {
        host == "localhost" || host.hasSuffix(".localhost")
    }

    private static func hostMatches(_ entry: String, host: String) -> Bool {
        host == entry || host.hasSuffix("." + entry)
    }

    private static func normalizeEntry(_ trimmed: String,
                                       isSuffix: ((String) -> Bool)?) -> String? {
        guard !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }

        guard var authority = extractAuthority(from: trimmed) else { return nil }
        if authority.isEmpty { return nil }

        // Strip trailing dots on domain names (e.g. `example.com.`).
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            let ipText = String(authority[authority.index(after: authority.startIndex)..<close])
            let remainder = authority[authority.index(after: close)...]
            guard validOptionalPort(remainder) else { return nil }
            return canonicalIPv6(ipText)
        }

        // Unbracketed IPv6 literal (e.g. `::1` or `2001:db8::1`).
        if let ipv6 = canonicalIPv6(authority) {
            return ipv6
        }

        // Strip `:port` if present, rejecting non-numeric or out-of-range ports
        // and non-http(s) schemes such as `mailto:` or `javascript:`.
        if let colon = authority.firstIndex(of: ":") {
            let portPart = authority[colon...]
            guard validOptionalPort(portPart) else { return nil }
            authority = String(authority[..<colon])
        }

        guard !authority.isEmpty, !authority.contains("@") else { return nil }

        var host = authority.lowercased()
        if host.hasPrefix("*.") { host.removeFirst(2) }
        // Reject leading dots and empty interior labels before trimming trailing dots.
        guard !host.isEmpty, !host.hasPrefix(".") else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return nil }

        if let ipv4 = canonicalIPv4(host) {
            return ipv4
        }

        let ascii = Hosts.ascii(host)
        guard isValidHostname(ascii) else { return nil }
        if ascii != "localhost", isSuffix?(ascii) == true { return nil }
        return ascii
    }

    /// Extracts the authority portion from a URL (http/https only) or bare
    /// host/path input. Returns nil for unsupported schemes, backslashes in
    /// the authority, empty userinfo, or bare emails.
    private static func extractAuthority(from text: String) -> String? {
        if let schemeEnd = text.range(of: "://") {
            let scheme = text[..<schemeEnd.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
            let afterScheme = text[schemeEnd.upperBound...]
            let authorityEnd = afterScheme.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? afterScheme.endIndex
            var authority = String(afterScheme[..<authorityEnd])
            guard !authority.contains("\\") else { return nil }
            if let at = authority.lastIndex(of: "@") {
                let userinfo = authority[..<at]
                guard !userinfo.isEmpty else { return nil }
                authority = String(authority[authority.index(after: at)...])
            }
            return authority.isEmpty ? nil : authority
        }

        guard !text.contains("@"), !text.contains("\\") else { return nil }
        let authorityEnd = text.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? text.endIndex
        let authority = String(text[..<authorityEnd])
        return authority.isEmpty ? nil : authority
    }

    /// Normalizes a hostname, cookie domain, or `WKWebsiteDataRecord.displayName`
    /// for lookup. Cookie domains may carry a leading dot (`.github.com`).
    private static func normalizeLookup(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }

        if text.hasPrefix("["), text.hasSuffix("]"), text.count > 2 {
            text = String(text.dropFirst().dropLast())
            return canonicalIPv6(text)
        }
        if let ipv6 = canonicalIPv6(text) {
            return ipv6
        }

        text = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !text.isEmpty else { return nil }
        if let ipv4 = canonicalIPv4(text) {
            return ipv4
        }

        let ascii = Hosts.ascii(text)
        guard isValidHostname(ascii) else { return nil }
        return ascii
    }

    private static func validOptionalPort(_ remainder: Substring) -> Bool {
        if remainder.isEmpty { return true }
        guard remainder.first == ":" else { return false }
        let digits = remainder.dropFirst()
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let port = Int(digits), (1...65535).contains(port) else { return false }
        return true
    }

    private static func isValidHostname(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253, host.allSatisfy(\.isASCII) else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1 || host == "localhost" else { return false }
        for label in labels {
            guard !label.isEmpty, label.utf8.count <= 63 else { return false }
            guard let first = label.first, let last = label.last, first != "-", last != "-" else { return false }
            guard label.allSatisfy({ $0.isLowercase || $0.isNumber || $0 == "-" }) else { return false }
        }
        // Reject dotted numbers that failed IPv4 parsing (e.g. `999.0.0.1`, `1.2.3`).
        if let last = labels.last, last.allSatisfy(\.isNumber) { return false }
        return true
    }

    private static func canonicalIP(_ text: String) -> String? {
        canonicalIPv4(text) ?? canonicalIPv6(text)
    }

    private static func canonicalIPv4(_ text: String) -> String? {
        var addr = in_addr()
        guard text.withCString({ inet_pton(AF_INET, $0, &addr) }) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        return String(cString: buffer)
    }

    private static func canonicalIPv6(_ text: String) -> String? {
        var addr = in6_addr()
        guard text.withCString({ inet_pton(AF_INET6, $0, &addr) }) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &addr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        return String(cString: buffer)
    }
}

/// Selective cleanup helpers and universal orchestration used by
/// "Clear browsing data on exit".
enum ExitCleanup {
    private static let logger = Logger(subsystem: "com.officecommun.search", category: "ExitCleanup")

    /// Bounded timeout applied to quit-time and startup-recovery WebKit cleanup.
    nonisolated static let quitTimeout: Duration = .seconds(5)
    /// Maximum automatic retry attempts for an interrupted pending cleanup
    /// before clearing the marker to prevent infinite launch-cleanup loops.
    nonisolated static let maxRecoveryAttempts = 3

    enum IssueKind: String, Equatable, Sendable {
        case enumerationFailed
        case storeUnavailable
        case websiteDataFailed
        case cookieCleanupFailed
        case historyFailed
        case faviconFailed
        case permissionFailed
        case timeout
        case startupRecovery
    }

    struct Issue: Equatable, Sendable {
        let kind: IssueKind
        /// Diagnostic detail containing only identifiers/counts/categories,
        /// never cookie values, tokens, URLs, or browsing data.
        let detail: String
    }

    struct Result: Equatable, Sendable {
        var skipped = false
        var succeeded = true
        var timedOut = false
        var enumeratedProfiles = 0
        var enumeratedSpaces = 0
        var cleanedStores = 0
        var filteredOrphanCookieFiles = 0
        var issues: [Issue] = []
    }

    struct PendingMarker: Codable, Equatable, Sendable {
        var createdAt: Date
        var attempts: Int
        var lastIssueCount: Int
        var lastReason: String?
    }

    enum StoreIdentity: Hashable, Sendable {
        case defaultStore
        case identifier(UUID)
    }

    struct StoreTarget {
        let identity: StoreIdentity
        let profileID: UUID
        let spaceID: UUID?
        let resolve: @MainActor () -> WKWebsiteDataStore?
    }

    struct TargetInventory {
        var profiles: [Profile]
        var spaces: [Space]
        var ownedSpaceIDs: Set<UUID>
        var storeTargets: [StoreTarget]
        var orphanSessionCookieIDs: [UUID]
        var issues: [Issue]
    }

    @MainActor private(set) static var lastResult: Result?
    @MainActor private static var running = false
    @MainActor private static var activeRunID = 0
    /// Startup recovery state used to defer `Store.network()` and
    /// `Browsers.restoreOnce()` until pending cleanup completes.
    @MainActor private(set) static var recovering = false
    @MainActor private static var deferredNetwork = false
    @MainActor private static var deferredRestore = false

    static var pendingMarkerURL: URL { Store.file("exit-cleanup-pending.json") }

    /// Site storage types cleared selectively per `WKWebsiteDataRecord`.
    ///
    /// WebKit groups `WKWebsiteDataRecord` entries by registrable domain
    /// (eTLD+1), so keeping a subdomain such as `mail.google.com` preserves
    /// the `google.com` storage record (including sibling subdomains).
    static let storageTypes: Set<String> = [
        WKWebsiteDataTypeLocalStorage,
        WKWebsiteDataTypeSessionStorage,
        WKWebsiteDataTypeIndexedDBDatabases,
        WKWebsiteDataTypeServiceWorkerRegistrations,
        WKWebsiteDataTypeWebSQLDatabases,
        WKWebsiteDataTypeFileSystem,
    ]

    /// Cache types cleared globally, including for whitelisted sites.
    /// Matches `Browser.clearCache()` so service worker registrations stay
    /// intact while Cache Storage and HTTP caches are emptied.
    static let cacheTypes: Set<String> = [
        WKWebsiteDataTypeDiskCache,
        WKWebsiteDataTypeMemoryCache,
        WKWebsiteDataTypeOfflineWebApplicationCache,
        WKWebsiteDataTypeFetchCache,
    ]

    /// Clears cache types globally (including kept sites) and removes site
    /// storage records for non-kept sites without touching cookies or other
    /// unrelated WebKit data types.
    @MainActor
    static func clearWebsiteData(
        in store: WKWebsiteDataStore,
        keepList: ExitKeepList,
        enabled: Bool
    ) async {
        guard enabled else { return }
        await store.removeData(ofTypes: cacheTypes, modifiedSince: .distantPast)
        let records = await store.dataRecords(ofTypes: storageTypes)
        let doomed = records.filter { !keepList.matchesRecord($0.displayName) }
        if !doomed.isEmpty {
            await store.removeData(ofTypes: storageTypes, for: doomed)
        }
    }

    /// Deletes cookies (including HttpOnly, host-only, leading-dot domain, and
    /// session-only cookies) for non-kept domains while keeping cookies for
    /// `keepList`, pausing `SharedSignIns` mirroring and filtering saved
    /// session-cookie state so cleared cookies cannot be restored.
    @MainActor
    static func clearCookies(
        in store: WKWebsiteDataStore,
        keepList: ExitKeepList,
        enabled: Bool
    ) async {
        guard enabled else { return }
        await SharedSignIns.withMirroringPaused {
            await SessionCookies.clearing(in: store, keeping: { keepList.matchesHost($0) }) {
                let all = await store.httpCookieStore.allCookies()
                let doomed = all.filter { !keepList.matchesHost($0.domain) }
                SharedSignIns.pruneSlots(in: store, keeping: keepList)
                for cookie in doomed {
                    await store.httpCookieStore.deleteCookie(cookie)
                }
                if store.isPersistent {
                    await SessionCookies.flushToDisk(store.httpCookieStore)
                }
            }
        }
    }

    /// Clears browsing history (including entries for kept sites), archives,
    /// recently closed tabs/windows, `LinkChooser`, `SiteSearch` and `Backups`
    /// without calling `Browser.clearHistory()`'s download-address wipe or
    /// touching bookmarks, downloads, passwords, or favicons.
    @MainActor
    static func clearHistory(
        profileIDs: [UUID]? = nil,
        spaceIDs: [UUID]? = nil,
        ownedSpaceIDs: Set<UUID>? = nil,
        prefs: Preferences? = nil,
        clearGlobal: Bool? = nil,
        enabled: Bool
    ) {
        guard enabled else { return }
        let global = clearGlobal ?? (profileIDs == nil)
        let targetProfiles = Set(profileIDs ?? Profiles.shared.list.map(\.id))
        var targetSpaces = Set(spaceIDs ?? [])
        if spaceIDs == nil {
            for profile in targetProfiles {
                targetSpaces.formUnion(Spaces.read(profile: profile).map(\.id))
            }
            for browser in Browsers.all where targetProfiles.contains(browser.profileID) {
                targetSpaces.insert(browser.spaceID)
            }
        }
        let owned = ownedSpaceIDs ?? targetSpaces.filter { Spaces.ownsStore($0) }

        if global {
            SidePanelPages.shared.forgetKept()
        }
        for profile in targetProfiles {
            let history = Profiles.history(profile)
            history.forget()
            history.flush()
            Archive.of(profile).clear()
        }
        for space in owned {
            if let existing = Spaces.existingHistory(space) {
                existing.forget()
                existing.flush()
            } else if Spaces.known[space] != nil && Spaces.ownsStore(space) {
                let history = Spaces.history(for: space)
                history.forget()
                history.flush()
            } else {
                Disk.remove(Store.file(Spaces.historyFile(space)))
            }
        }
        for browser in Browsers.all where targetProfiles.contains(browser.profileID) {
            browser.forgetClosed(since: nil)
        }
        Browsers.forgetClosed(spaces: targetSpaces, since: nil)
        ClosedWindows.forgetClosed(spaces: targetSpaces, since: nil)

        if let prefs = prefs ?? (global ? Shared.prefs : nil) {
            let choices = LinkChooser.cleared(prefs.linkChoices, spaces: targetSpaces)
            if choices != prefs.linkChoices {
                prefs.linkChoices = choices
            }
        }
        if global {
            SiteSearch.forget()
            Backups.wipe()
        }
    }

    /// Retains favicons only for sites matching `keepList` (even when closed)
    /// and removes all other favicon entries and cached image files.
    @MainActor
    static func clearFavicons(
        keepList: ExitKeepList,
        favicons: Favicons? = nil,
        enabled: Bool
    ) {
        guard enabled else { return }
        (favicons ?? .shared).forgetAll(keepingSites: keepList)
    }

    /// Removes saved site permissions for non-kept sites while preserving
    /// permissions for kept sites and leaving unrelated preferences untouched.
    ///
    /// Covers `capture.*` (camera, microphone, combined, location,
    /// notifications), `nofloat.*` (per-site Picture in Picture disable),
    /// `privacy.popupSites` (Always Allow Pop-ups), and `privacy.appSites`
    /// (Always Allow Open App). The latter two are stored by registrable
    /// domain, so they are matched with `ExitKeepList.matchesRecord(_:)`.
    @MainActor
    static func clearPermissions(
        keepList: ExitKeepList,
        settings: UserDefaults = Store.settings,
        prefs: Preferences? = nil,
        enabled: Bool
    ) {
        guard enabled else { return }
        var changedCapture = false
        for key in settings.dictionaryRepresentation().keys {
            if key.hasPrefix("capture.") {
                guard let host = captureHost(from: key), !keepList.matchesHost(host) else { continue }
                settings.removeObject(forKey: key)
                changedCapture = true
            } else if key.hasPrefix(Grounded.prefix) {
                let host = String(key.dropFirst(Grounded.prefix.count))
                guard !host.isEmpty, !keepList.matchesHost(host) else { continue }
                settings.removeObject(forKey: key)
            }
        }

        if let prefs {
            let keptPopups = prefs.popupSites.filter { keepList.matchesRecord($0) }
            if keptPopups != prefs.popupSites { prefs.popupSites = keptPopups }
            let keptApps = prefs.appSites.filter { keepList.matchesRecord($0.key) }
            if keptApps != prefs.appSites { prefs.appSites = keptApps }
        } else {
            if let popups = settings.stringArray(forKey: "privacy.popupSites") {
                let kept = popups.filter { keepList.matchesRecord($0) }.sorted()
                if kept != popups.sorted() {
                    if kept.isEmpty { settings.removeObject(forKey: "privacy.popupSites") }
                    else { settings.set(kept, forKey: "privacy.popupSites") }
                }
            }
            if let apps = settings.dictionary(forKey: "privacy.appSites") as? [String: [String]] {
                let kept = apps.filter { keepList.matchesRecord($0.key) }
                if kept.count != apps.count {
                    if kept.isEmpty { settings.removeObject(forKey: "privacy.appSites") }
                    else { settings.set(kept, forKey: "privacy.appSites") }
                }
            }
        }

        if changedCapture && settings === Store.settings {
            SiteNotifications.shared.objectWillChange.send()
        }
    }

    private static func captureHost(from key: String) -> String? {
        guard let split = key.lastIndex(of: "|") else { return nil }
        let origin = String(key[key.index(key.startIndex, offsetBy: "capture.".count)..<split])
        guard !origin.isEmpty,
              let components = URLComponents(string: origin),
              let host = components.host, !host.isEmpty else { return nil }
        return host
    }

    // MARK: - Milestone 3: universal enumeration & orchestration

    /// Enumerates every persistent profile and Space (open, closed, unopened,
    /// and signed-out) from disk metadata and live memory, deduplicating
    /// underlying WebKit data stores and reporting corrupt metadata as issues.
    @MainActor
    static func enumerateTargets(
        folder: URL = Store.folder,
        settings: UserDefaults = Store.settings,
        includeLiveState: Bool = true
    ) -> TargetInventory {
        var issues: [Issue] = []
        let erasingIDs = Set((settings.stringArray(forKey: "spaces.erasing") ?? []).compactMap(UUID.init(uuidString:)))
        let extensionProbeID = Store.probeStore(2)

        // Read profiles.json directly first so corruption is never silently masked.
        var profiles: [Profile] = []
        let profilesFile = folder.appendingPathComponent("profiles.json")
        if FileManager.default.fileExists(atPath: profilesFile.path) {
            if let data = Store.bytes(of: profilesFile),
               let decoded = try? JSONDecoder().decode([Profile].self, from: data) {
                profiles = decoded
            } else {
                issues.append(Issue(kind: .enumerationFailed, detail: "profiles.json unreadable"))
                if folder == Store.folder {
                    profiles = Profiles.read()
                }
            }
        }
        if !profiles.contains(where: \.isPersonal) {
            profiles.insert(.personal, at: 0)
        }
        if includeLiveState {
            for profile in Profiles.shared.list where !profiles.contains(where: { $0.id == profile.id }) {
                profiles.append(profile)
            }
        }

        // Read spaces.json directly first so corruption is reported explicitly.
        var spaces: [Space] = []
        let spacesFile = folder.appendingPathComponent("spaces.json")
        if FileManager.default.fileExists(atPath: spacesFile.path) {
            if let data = Store.bytes(of: spacesFile),
               let decoded = try? JSONDecoder().decode([Space].self, from: data) {
                spaces = decoded
            } else {
                issues.append(Issue(kind: .enumerationFailed, detail: "spaces.json unreadable"))
                if folder == Store.folder {
                    spaces = Spaces.read()
                }
            }
        } else {
            spaces = [Space.first()]
        }
        if includeLiveState {
            for space in Spaces.known.values where !spaces.contains(where: { $0.id == space.id }) {
                spaces.append(space)
            }
            for browser in Browsers.all {
                for space in browser.spaces where !spaces.contains(where: { $0.id == space.id }) {
                    spaces.append(space)
                }
            }
        }

        // Deduplicate spaces while preserving first-seen order and ensuring
        // Personal's home space remains reachable.
        var seenSpaceIDs = Set<UUID>()
        spaces = spaces.filter { seenSpaceIDs.insert($0.id).inserted }
        let personalHome = profiles.first(where: \.isPersonal)?.home ?? Space.firstID
        if !spaces.contains(where: \.isFirst),
           personalHome == Space.firstID || !spaces.contains(where: { $0.id == personalHome }) {
            spaces.insert(Space.first(), at: 0)
        }

        // Ensure any profile referenced by a space is also present.
        var seenProfileIDs = Set(profiles.map(\.id))
        for space in spaces {
            let pid = space.profileID
            if seenProfileIDs.insert(pid).inserted {
                profiles.append(Profile(id: pid, name: "", home: space.id))
            }
        }

        // Compute independent (signed-out) spaces using the same rule as Spaces.ownsStore.
        let homeByProfile = Dictionary(profiles.map { ($0.id, $0.home) }, uniquingKeysWith: { a, _ in a })
        let ownedSpaceIDs = Set(spaces.compactMap { space -> UUID? in
            let pid = space.profileID
            let home = homeByProfile[pid] ?? (pid == Profile.personalID ? Space.firstID : nil)
            let shares = space.id == Space.firstID
                || space.sharesSignIns == true
                || (pid != Profile.personalID && home == space.id && space.sharesSignIns == nil)
            return shares ? nil : space.id
        })

        // Deduplicate underlying WebKit stores across profiles and signed-out spaces.
        var seenStores = Set<StoreIdentity>()
        var targets: [StoreTarget] = []

        func personalIdentity() -> StoreIdentity {
            if Store.testing, !Store.ownContainer {
                return .identifier(Store.probeStore(1))
            }
            return .defaultStore
        }

        for profile in profiles {
            if profile.id != Profile.personalID && (erasingIDs.contains(profile.id) || profile.id == extensionProbeID) {
                continue
            }
            let identity: StoreIdentity = profile.id == Profile.personalID
                ? personalIdentity()
                : .identifier(profile.id)
            guard seenStores.insert(identity).inserted else { continue }
            let pid = profile.id
            targets.append(StoreTarget(identity: identity, profileID: pid, spaceID: nil) {
                // Avoid calling SessionCookies.keep on unopened stores during exit cleanup.
                if let cached = Profiles.existingStore(pid) { return cached }
                return WKWebsiteDataStore(forIdentifier: pid)
            })
        }

        for space in spaces where ownedSpaceIDs.contains(space.id) {
            if erasingIDs.contains(space.id) || space.id == extensionProbeID {
                continue
            }
            let identity = StoreIdentity.identifier(space.id)
            guard seenStores.insert(identity).inserted else { continue }
            let sid = space.id
            let pid = space.profileID
            targets.append(StoreTarget(identity: identity, profileID: pid, spaceID: sid) {
                if let cached = Spaces.existingStore(sid) { return cached }
                return WKWebsiteDataStore(forIdentifier: sid)
            })
        }

        // Catch any saved session-cookie files on disk for spaces/profiles not
        // listed in current metadata (excluding stores pending erasure).
        var orphanCookieIDs: [UUID] = []
        for rawKey in SessionCookies.savedStoreKeys(in: folder) {
            guard rawKey != "default",
                  let id = UUID(uuidString: rawKey),
                  !erasingIDs.contains(id),
                  id != extensionProbeID,
                  !seenStores.contains(.identifier(id)) else { continue }
            orphanCookieIDs.append(id)
        }

        return TargetInventory(
            profiles: profiles,
            spaces: spaces,
            ownedSpaceIDs: ownedSpaceIDs,
            storeTargets: targets,
            orphanSessionCookieIDs: orphanCookieIDs,
            issues: issues
        )
    }

    /// Runs universal exit cleanup across all persistent profiles and Spaces
    /// using the global preferences and `ExitKeepList`.
    @MainActor
    @discardableResult
    static func runAll(
        prefs: Preferences? = nil,
        folder: URL = Store.folder,
        settings: UserDefaults = Store.settings,
        favicons: Favicons? = nil,
        urlCache: URLCache = .shared,
        inventory overrideInventory: TargetInventory? = nil,
        clearGlobal: Bool? = nil,
        forQuit: Bool = false,
        timeout: Duration = quitTimeout,
        storeAction: (@MainActor (StoreTarget, WKWebsiteDataStore, ExitKeepList, _ cookies: Bool, _ storageAndCache: Bool) async -> [Issue])? = nil
    ) async -> Result {
        let activePrefs = prefs ?? Shared.prefs
        guard activePrefs.clearOnExit else {
            let result = Result(skipped: true, succeeded: true)
            lastResult = result
            return result
        }
        guard !running else {
            logger.warning("exit cleanup skipped because another cleanup is already running")
            let result = Result(succeeded: false, issues: [Issue(kind: .startupRecovery, detail: "cleanup already running")])
            lastResult = result
            return result
        }

        running = true
        activeRunID &+= 1
        let myRunID = activeRunID
        let clearCookiesFlag = activePrefs.clearOnExitCookies
        let clearStorageFlag = activePrefs.clearOnExitStorageAndCache
        let clearHistoryFlag = activePrefs.clearOnExitHistory
        let clearPermissionsFlag = activePrefs.clearOnExitPermissions
        let keepList = ExitKeepList(activePrefs.clearOnExitKeepSites)

        let inventory = overrideInventory ?? enumerateTargets(folder: folder, settings: settings)
        var issues = inventory.issues
        for issue in issues {
            logger.error("exit cleanup enumeration issue: \(issue.kind.rawValue, privacy: .public) (\(issue.detail, privacy: .public))")
        }

        // Run synchronous categories first so they always complete even if
        // WebKit's network process later stalls.
        if clearHistoryFlag {
            clearHistory(
                profileIDs: inventory.profiles.map(\.id),
                spaceIDs: inventory.spaces.map(\.id),
                ownedSpaceIDs: inventory.ownedSpaceIDs,
                prefs: activePrefs,
                clearGlobal: clearGlobal ?? (overrideInventory == nil),
                enabled: true
            )
            clearFavicons(keepList: keepList, favicons: favicons, enabled: true)
            Disk.drain()
        }
        if clearPermissionsFlag {
            clearPermissions(keepList: keepList, settings: settings, prefs: activePrefs, enabled: true)
        }
        if clearStorageFlag {
            urlCache.removeAllCachedResponses()
        }

        var cleanedStores = 0
        var filteredOrphans = 0
        var timedOut = false

        if clearCookiesFlag || clearStorageFlag {
            let pauseToken = SharedSignIns.beginMirrorPause()
            let cancelState = TimeoutFlag()
            let outcome = await runWithTimeout(timeout, onTimeout: {
                cancelState.cancelled = true
                SharedSignIns.endMirrorPause(pauseToken)
            }) {
                var innerIssues: [Issue] = []
                var cleaned = 0
                var orphans = 0
                var seenObjects = Set<ObjectIdentifier>()

                for target in inventory.storeTargets {
                    guard !cancelState.cancelled else { break }
                    guard let store = target.resolve() else {
                        innerIssues.append(Issue(kind: .storeUnavailable, detail: "store unresolved for \(target.identity)"))
                        continue
                    }
                    guard store.isPersistent else {
                        innerIssues.append(Issue(kind: .storeUnavailable, detail: "non-persistent store skipped for \(target.identity)"))
                        continue
                    }
                    guard seenObjects.insert(ObjectIdentifier(store)).inserted else { continue }

                    if let storeAction {
                        let actionIssues = await storeAction(target, store, keepList, clearCookiesFlag, clearStorageFlag)
                        innerIssues.append(contentsOf: actionIssues)
                    } else {
                        if clearCookiesFlag {
                            await clearCookies(in: store, keepList: keepList, enabled: true)
                        }
                        if clearStorageFlag {
                            await clearWebsiteData(in: store, keepList: keepList, enabled: true)
                        }
                    }
                    cleaned += 1
                }

                if !cancelState.cancelled && clearCookiesFlag {
                    for orphanID in inventory.orphanSessionCookieIDs {
                        SessionCookies.filterSaved(identifier: orphanID, keeping: { keepList.matchesHost($0) })
                        SharedSignIns.pruneSlots(identifier: orphanID, keeping: keepList)
                        orphans += 1
                    }
                    if forQuit {
                        SessionCookies.stopForQuit()
                    }
                }
                SharedSignIns.endMirrorPause(pauseToken)
                return (cleaned, orphans, innerIssues)
            }

            if let outcome {
                cleanedStores = outcome.0
                filteredOrphans = outcome.1
                issues.append(contentsOf: outcome.2)
                if activeRunID == myRunID { running = false }
            } else {
                timedOut = true
                SharedSignIns.endMirrorPause(pauseToken)
                issues.append(Issue(kind: .timeout, detail: "exit cleanup timed out after \(timeout)"))
                logger.error("exit cleanup timed out")
                // Keep `running = true` while a stalled WebKit IPC finishes so a
                // second cleanup cannot overlap with it; guard by `myRunID` so a
                // stale timer never clears a newer run's flag.
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(10)) {
                    MainActor.assumeIsolated {
                        if activeRunID == myRunID { running = false }
                    }
                }
            }
        } else {
            if activeRunID == myRunID { running = false }
        }

        let result = Result(
            skipped: false,
            succeeded: issues.isEmpty && !timedOut,
            timedOut: timedOut,
            enumeratedProfiles: inventory.profiles.count,
            enumeratedSpaces: inventory.spaces.count,
            cleanedStores: cleanedStores,
            filteredOrphanCookieFiles: filteredOrphans,
            issues: issues
        )
        for issue in issues where issue.kind != .enumerationFailed {
            logger.error("exit cleanup issue: \(issue.kind.rawValue, privacy: .public) (\(issue.detail, privacy: .public))")
        }
        lastResult = result
        return result
    }

    @MainActor
    private final class TimeoutFlag {
        var cancelled = false
    }

    /// Runs an async MainActor operation with a hard deadline that never waits
    /// on a hung WebKit completion handler.
    @MainActor
    private static func runWithTimeout<T: Sendable>(
        _ timeout: Duration,
        onTimeout: (@MainActor () -> Void)? = nil,
        operation: @escaping @MainActor () async -> T
    ) async -> T? {
        await withCheckedContinuation { continuation in
            var settled = false
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + .milliseconds(Int(timeout.components.seconds * 1000 + timeout.components.attoseconds / 1_000_000_000_000_000)))
            timer.setEventHandler {
                MainActor.assumeIsolated {
                    guard !settled else { return }
                    settled = true
                    timer.cancel()
                    onTimeout?()
                    continuation.resume(returning: nil)
                }
            }
            timer.resume()
            Task { @MainActor in
                let value = await operation()
                guard !settled else { return }
                settled = true
                timer.cancel()
                continuation.resume(returning: value)
            }
        }
    }

    // MARK: - Pending marker & interrupted-cleanup recovery

    nonisolated static func readPendingMarker(at url: URL = pendingMarkerURL) -> PendingMarker? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url),
              let marker = try? JSONDecoder().decode(PendingMarker.self, from: data) else {
            return PendingMarker(createdAt: Date(), attempts: 0, lastIssueCount: 1, lastReason: "corrupt-marker")
        }
        return marker
    }

    nonisolated static func writePendingMarker(_ marker: PendingMarker, at url: URL = pendingMarkerURL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(marker) else { return }
        try? data.write(to: url, options: .atomic)
    }

    nonisolated static func removePendingMarker(at url: URL = pendingMarkerURL) {
        try? FileManager.default.removeItem(at: url)
    }

    @MainActor static func shouldDeferNetwork() -> Bool {
        guard recovering else { return false }
        deferredNetwork = true
        return true
    }

    @MainActor static func shouldDeferRestore() -> Bool {
        guard recovering else { return false }
        deferredRestore = true
        return true
    }

    /// Processes a pending cleanup marker at launch before tabs, cookies, or
    /// `Store.network()` resume. Returns `true` if recovery was initiated.
    @MainActor
    @discardableResult
    static func recoverOnStartupIfNeeded(
        prefs: Preferences? = nil,
        markerURL: URL = pendingMarkerURL,
        folder: URL = Store.folder,
        settings: UserDefaults = Store.settings,
        favicons: Favicons? = nil,
        urlCache: URLCache = .shared,
        inventory overrideInventory: TargetInventory? = nil,
        clearGlobal: Bool? = nil,
        timeout: Duration = quitTimeout,
        runDeferredActions: Bool = true,
        storeAction: (@MainActor (StoreTarget, WKWebsiteDataStore, ExitKeepList, _ cookies: Bool, _ storageAndCache: Bool) async -> [Issue])? = nil,
        onComplete: (@MainActor (Result) -> Void)? = nil
    ) -> Bool {
        guard let marker = readPendingMarker(at: markerURL) else { return false }
        if marker.attempts >= maxRecoveryAttempts {
            logger.error("dropping pending exit cleanup marker after \(marker.attempts) failed attempts")
            removePendingMarker(at: markerURL)
            return false
        }

        let updated = PendingMarker(
            createdAt: marker.createdAt,
            attempts: marker.attempts + 1,
            lastIssueCount: marker.lastIssueCount,
            lastReason: marker.lastReason ?? "startup-recovery"
        )
        writePendingMarker(updated, at: markerURL)
        logger.notice("starting exit cleanup recovery attempt \(updated.attempts)")

        let activePrefs = prefs ?? Shared.prefs
        let keepList = ExitKeepList(activePrefs.clearOnExitKeepSites)

        // Filter saved session-cookie files synchronously before WebKit can
        // open any store and restore cleared cookies.
        if activePrefs.clearOnExit && activePrefs.clearOnExitCookies {
            for key in SessionCookies.savedStoreKeys(in: folder) {
                SessionCookies.filterSaved(storeKey: key, keeping: { keepList.matchesHost($0) })
            }
        }

        recovering = true
        Task { @MainActor in
            let result: Result
            if activePrefs.clearOnExit {
                result = await runAll(
                    prefs: activePrefs,
                    folder: folder,
                    settings: settings,
                    favicons: favicons,
                    urlCache: urlCache,
                    inventory: overrideInventory,
                    clearGlobal: clearGlobal,
                    forQuit: false,
                    timeout: timeout,
                    storeAction: storeAction
                )
            } else {
                // Feature was turned off after the interrupted quit; clear the
                // marker cleanly so it never lingers.
                result = Result(skipped: true, succeeded: true)
            }

            if result.succeeded {
                removePendingMarker(at: markerURL)
            } else {
                var failed = updated
                failed.lastIssueCount = result.issues.count
                failed.lastReason = result.timedOut ? "timeout" : "recovery-failed"
                writePendingMarker(failed, at: markerURL)
            }

            recovering = false
            let resumeNetwork = deferredNetwork
            let resumeRestore = deferredRestore
            deferredNetwork = false
            deferredRestore = false
            if runDeferredActions {
                if resumeNetwork { Store.network() }
                if resumeRestore { Browsers.restoreOnce() }
            }
            onComplete?(result)
        }
        return true
    }

    /// Resets in-process flags between isolated unit tests.
    @MainActor
    static func resetStateForTesting() {
        guard Store.testing else { return }
        activeRunID &+= 1
        running = false
        recovering = false
        deferredNetwork = false
        deferredRestore = false
        lastResult = nil
    }
}
