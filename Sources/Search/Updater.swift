import AppKit
import Combine
import CryptoKit
import OSLog
import Security

// Knowing when there is a newer one, and having it ready.
//
// No framework, no background daemon: one small JSON file next to the
// download, read at launch, every hour and whenever asked. If it names a build newer
// than this one, the ZIP it points at is fetched quietly, checked, and put
// where this bundle is — so the next time the app opens, it is the new one.
// Chrome's way, without Chrome's machinery. Nothing relaunches on its own; a
// page you are reading is not interrupted by a browser that wants to be
// newer.
//
// What the updater leaves alone, on purpose: everything in
// ~/Library/Application Support/Search, the defaults under
// com.officecommun.search, and the keychain. The session, the pins, the
// history, the passwords — none of it is read, moved or rewritten here. Only
// the bundle changes hands, and it keeps its bundle id and its signing
// identity, so the keychain items the old build made open for the new one.
// The updater deletes only what it made: its own scratch folder and the
// `.old` bundle it set aside.
//
// build.sh writes the file (build/appcast.json) at the same time as the DMG
// and the ZIP; publish.sh puts all three where `feed` points.

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    /// Where the file lives. SEARCH_FEED, for a test run, points somewhere
    /// else — and is the only way plain http is accepted, so a build that
    /// was not handed the variable only ever listens to the real site.
    /// SEARCH_FEED points a test run at a feed of its own. Only a test run:
    /// the browser people use reads Office Commun's feed whatever the
    /// environment it was started with says.
    static let feed: URL = {
        if overridden, let set = ProcessInfo.processInfo.environment["SEARCH_FEED"], let url = URL(string: set) {
            return url
        }
        // An Intel Mac has a download of its own from 1.0.5 (build.sh,
        // SEARCH_ARCH=x86_64) and a feed beside it naming only Intel builds,
        // so neither kind of Mac is ever offered the other's.
        #if arch(x86_64)
        return URL(string: "https://officecommun.com/search/intel/appcast.json")!
        #else
        return URL(string: "https://officecommun.com/search/appcast.json")!
        #endif
    }()

    static var overridden: Bool {
        Store.testing && ProcessInfo.processInfo.environment["SEARCH_FEED"] != nil
    }

    struct Release: Equatable {
        let version: String
        let build: Int
        /// The ZIP, for the updater.
        let archive: URL
        /// The disk image, for people.
        let dmg: URL
        /// Hex of the ZIP, when the feed gives one.
        let sha256: String?
        /// Hex of the disk image, for the one Search fetches itself.
        var dmgSha256: String? = nil
        let notes: String?
        let minimumSystemVersion: String?

        /// A release that wants a newer macOS than this one is not newer for
        /// this Mac, and is not offered.
        var runsHere: Bool {
            guard let need = minimumSystemVersion else { return true }
            let parts = need.split(separator: ".").map { Int($0) ?? 0 }
            let least = OperatingSystemVersion(
                majorVersion: parts.count > 0 ? parts[0] : 0,
                minorVersion: parts.count > 1 ? parts[1] : 0,
                patchVersion: parts.count > 2 ? parts[2] : 0
            )
            return ProcessInfo.processInfo.isOperatingSystemAtLeast(least)
        }
    }

    /// How far along the newer build is, when there is one.
    enum Stage: Equatable {
        /// None known, or this is the latest.
        case none
        /// The ZIP is on its way, or being looked over.
        case fetching(Release)
        /// Swapped in; it runs at the next launch.
        case ready(Release)
        /// Couldn't be swapped in from here, so the disk image is offered
        /// instead — the same as the first time.
        case offered(Release)
        /// Found, and waiting to be asked for: installing on its own is
        /// switched off in Settings; Install Update is in the Search menu.
        case waiting(Release)
    }

    @Published private(set) var stage: Stage = .none
    /// True while the file is being fetched.
    @Published private(set) var checking = false
    /// When the file was last read, for the line in Settings.
    @Published private(set) var lastChecked: Date?

    /// What this app is: the version people read, and the build that
    /// decides whether another is newer.
    nonisolated static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    nonisolated static var build: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    private var lastKey: String { "update.checked" }
    nonisolated static let installKey = "update.install"
    /// Settings › About › Install updates on its own. On unless switched off.
    private var installsOnItsOwn: Bool { Store.settings.object(forKey: Updater.installKey) as? Bool ?? true }
    /// Where a line goes when there is one to say, handed over at launch.
    private var say: ((String) -> Void)?

    private init() {
        // The bundle a swap set aside goes once this process is done with
        // it — see Swap.sweep for why not sooner.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in Swap.sweep() }
    }

    /// At launch, then every hour, quietly. A test run, pointed at its own feed,
    /// checks every time.
    func checkIfDue(then say: @escaping (String) -> Void) {
        self.say = say
        Swap.sweep()
        // And again every hour for as long as the app is up — a browser that
        // is left open for a week would otherwise never look.
        if clock == nil {
            clock = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkIfDue() }
            }
            clock?.tolerance = 60 * 5
        }
        // At every launch, whenever the last look was.
        check { _ in }
    }

    private var clock: Timer?

    /// Every hour, give or take the clock's tolerance: one small signed file.
    private func checkIfDue() {
        let last = Store.settings.object(forKey: lastKey) as? Date ?? .distantPast
        guard Updater.overridden || Date().timeIntervalSince(last) > 60 * 50 else { return }
        check { _ in }
    }

    /// Search › Check for Updates…: the result is said in the line at the
    /// foot of the window, and an available update is offered in the menu.
    func checkByHand() {
        switch stage {
        case .ready(let next):
            say?("Search \(next.version) is ready — relaunch to use it")
            return
        case .fetching(let next):
            say?("Search \(next.version) is downloading…")
            return
        default: break
        }
        guard !checking else { return }
        say?("Checking for updates…")
        check(byHand: true) { [weak self] found in
            guard let self else { return }
            if found == nil { self.say?("Search is up to date"); return }
            // The waiting branch or `take` announces the next state afterward.
        }
    }

    /// Now, because somebody asked. `done` gets the newer build the feed
    /// names, or nil when this is the latest; what becomes of it after that
    /// is said through the line handed to `checkIfDue`.
    func check(byHand: Bool = false, then done: @escaping (Release?) -> Void) {
        guard !checking else { return }
        checking = true
        Task { [weak self] in
            let found = await Updater.fetch()
            guard let self else { return }
            checking = false
            lastChecked = Date()
            Store.settings.set(Date(), forKey: lastKey)
            guard let found, found.build > Updater.build, found.runsHere else {
                stage = Updater.nothingNewer(after: stage)
                done(nil)
                return
            }
            done(found)
            guard !installsOnItsOwn else {
                // An update that failed to go in after its download isn't
                // fetched again at every hourly look: once a day at most,
                // or by hand. 1.0.23 fetched the whole ZIP again every hour
                // on a Mac where it never went in.
                if byHand || Updater.retries(found, failed: failedInstall, now: Date()) {
                    take(found)
                } else {
                    switch stage {
                    case .fetching, .ready: break
                    case .none, .offered, .waiting: stage = .offered(found)
                    }
                }
                return
            }
            switch stage {
            case .fetching, .ready: break
            case .waiting(let known) where known == found: break
            case .none, .offered, .waiting:
                stage = .waiting(found)
                say?("Search \(found.version) is out — choose Install Update in the Search menu")
            }
        }
    }

    /// The build that last failed to go in after its download, and when.
    static let failedBuildKey = "update.failedBuild"
    static let failedAtKey = "update.failedAt"
    static let failedShaKey = "update.failedSha"
    static let failedCountKey = "update.failedCount"

    typealias Failure = (build: Int, sha: String?, at: Date, count: Int)

    private var failedInstall: Failure? {
        guard let build = Store.settings.object(forKey: Updater.failedBuildKey) as? Int,
              let at = Store.settings.object(forKey: Updater.failedAtKey) as? Date else { return nil }
        let sha = (Store.settings.string(forKey: Updater.failedShaKey)).flatMap { $0.isEmpty ? nil : $0 }
        return (build, sha, at, max(1, Store.settings.integer(forKey: Updater.failedCountKey)))
    }

    /// Whether an hourly look fetches this update on its own: always,
    /// unless this very file already failed to go in lately — then after a
    /// day, two, four, and a week at most, the more times it failed. A
    /// clock set back past the failure, a new file under the same build, or
    /// Check for Updates… tries at once.
    nonisolated static func retries(_ release: Release, failed: Failure?, now: Date) -> Bool {
        guard let failed, failed.build == release.build, failed.sha == release.sha256 else { return true }
        let age = now.timeIntervalSince(failed.at)
        let wait = Double(min(7, 1 << min(failed.count - 1, 3))) * 24 * 60 * 60
        return age < 0 || age >= wait
    }

    /// What a check that found nothing newer, or couldn't read the feed,
    /// leaves.
    nonisolated static func nothingNewer(after stage: Stage) -> Stage {
        switch stage {
        // A build already swapped in stays ready whatever the feed says
        // now, and one on its way is left to land: forgotten here, `landed`
        // would drop it, and the next check would swap again under the
        // bundle this process is running from (see `take`).
        case .fetching, .ready: return stage
        case .none, .offered, .waiting: return .none
        }
    }

    /// The disk image, when the bundle can't be swapped where it is: fetched
    /// by Search itself, never through a web page, and opened only if its
    /// hash is the signed feed's and its signature is Office Commun's.
    @Published private(set) var fetchingDisk = false
    /// What a test run decided about a disk image, for the bench.
    static var diskVerdict = ""

    func openDisk() {
        guard case .offered(let release) = stage, !fetchingDisk else { return }
        fetchingDisk = true
        say?("Downloading Search \(release.version)…")
        Task.detached(priority: .utility) {
            let result: Result<URL, Error>
            do { result = .success(try await Swap.disk(release)) } catch { result = .failure(error) }
            await MainActor.run { [weak self] in
                guard let self else { return }
                fetchingDisk = false
                switch result {
                case .success(let dmg):
                    if Store.testing { Updater.diskVerdict = "verified" } else { NSWorkspace.shared.open(dmg) }
                case .failure(let error):
                    Updater.diskVerdict = "refused: \(error)"
                    say?("That download didn't check out — get Search from searchbrowser.app")
                }
            }
        }
    }

    /// Install, because somebody pressed it: the same fetch, checks and swap
    /// as on its own.
    func install() {
        guard case .waiting(let release) = stage else { return }
        take(release)
    }

    /// Fetch it, check it, swap it in — unless one is already on its way,
    /// or one is already in place. A second swap in the same run would pull
    /// the bundle this process is running from out from under it, so the
    /// next launch takes the next one.
    private func take(_ release: Release) {
        switch stage {
        case .fetching, .ready: return
        case .none, .offered, .waiting: break
        }
        stage = .fetching(release)
        say?("Search \(release.version) is downloading…")
        Task.detached(priority: .utility) {
            let worked: Bool
            do {
                try await Swap.install(release)
                worked = true
            } catch {
                worked = false
            }
            await MainActor.run { [weak self] in self?.landed(release, worked: worked) }
        }
    }

    private func landed(_ release: Release, worked: Bool) {
        guard case .fetching(let fetching) = stage, fetching == release else { return }
        if worked {
            for key in [Updater.failedBuildKey, Updater.failedAtKey, Updater.failedShaKey, Updater.failedCountKey] {
                Store.settings.removeObject(forKey: key)
            }
        } else {
            let same = failedInstall.map { $0.build == release.build && $0.sha == release.sha256 } ?? false
            let count = same ? (failedInstall?.count ?? 0) + 1 : 1
            Store.settings.set(release.build, forKey: Updater.failedBuildKey)
            Store.settings.set(release.sha256 ?? "", forKey: Updater.failedShaKey)
            Store.settings.set(Date(), forKey: Updater.failedAtKey)
            Store.settings.set(count, forKey: Updater.failedCountKey)
        }
        stage = worked ? .ready(release) : .offered(release)
        say?(worked
            ? "Search \(release.version) is ready — it's there the next time you open it"
            : "Search \(release.version) is out — choose Download Update in the Search menu")
    }

    /// A test run's stage, set as told (the bench's `update stage`, and the
    /// notice's tests): never in the browser people use.
    func setStageForTest(_ stage: Stage) {
        guard Store.testing else { return }
        self.stage = stage
    }

    /// Quit, and come back as the new one. A shell waits for this process
    /// to be gone before asking macOS to open the bundle again — `open` on a
    /// running app only brings it forward (see Relaunch for the wait).
    /// Quitting goes through NSApp so everything that is written on the way
    /// out is written, the same as ⌘Q.
    func relaunch() {
        relaunchRequested = true
        NSApp.terminate(nil)
    }

    private var relaunchRequested = false
    var isRelaunchRequested: Bool { relaunchRequested }

    func cancelRelaunch() { relaunchRequested = false }

    func relaunchAfterQuit() {
        guard relaunchRequested else { return }
        relaunchRequested = false
        let waiter = Process()
        waiter.executableURL = URL(fileURLWithPath: "/bin/sh")
        waiter.arguments = Relaunch.arguments(
            pid: ProcessInfo.processInfo.processIdentifier,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            open: Relaunch.open(bundle: Bundle.main.bundleURL.path, environment: ProcessInfo.processInfo.environment)
        )
        try? waiter.run()
    }

    private static func fetch() async -> Release? {
        // The feed as Office Commun signed it: appcast.json.zip, next to the
        // plain one older builds read, holding the same file with its code
        // signature (build.sh). Only what comes out of it, checked, is read:
        // a feed a server or a hijacked answer made up is no feed at all.
        guard let packed = await get(feed.appendingPathExtension("zip"), limit: 1 << 20),
              let data = await Task.detached(priority: .utility, operation: { Updater.opened(packed) }).value,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? String,
              let build = (json["build"] as? Int) ?? Int(json["build"] as? String ?? ""),
              let archive = link(json["url"]),
              let dmg = link(json["dmg"])
        else { return nil }
        let sha = (json["sha256"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let dmgSha = (json["dmgSha256"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let notes = (json["notes"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var release = Release(
            version: version,
            build: build,
            archive: archive,
            dmg: dmg,
            sha256: sha.flatMap { $0.isEmpty ? nil : $0 },
            notes: notes.flatMap { $0.isEmpty ? nil : $0 },
            minimumSystemVersion: json["minimumSystemVersion"] as? String
        )
        release.dmgSha256 = dmgSha.flatMap { $0.isEmpty ? nil : $0 }
        // The AI add-on's engine for this Mac, when the feed offers one: as
        // signed as the release itself (see AIEngine).
        if let engine = (json["ai"] as? [String: Any])?["engine"] as? [String: Any],
           let version = (engine["version"] as? Int) ?? Int(engine["version"] as? String ?? ""),
           let url = link(engine["url"]), url.scheme?.lowercased() == "https",
           let sha = (engine["sha256"] as? String)?.lowercased(), sha.count == 64,
           let size = (engine["size"] as? NSNumber)?.int64Value, size > 0, size < 64 << 20 {
            let offer = AIEngine.Offer(version: version, url: url, sha256: sha, size: size)
            await MainActor.run {
                AIEngine.shared.offered = offer
                AIEngine.shared.refreshState()
            }
        }
        // Developer tools packages for this Mac, when the feed lists any (see
        // DevToolsPackages): the list in Settings follows it.
        // https on the feed's host, as the update's own links; plain http
        // only for a test run handed SEARCH_FEED, as the feed itself.
        let offers = DevToolsPackages.offers(from: json["devtools"]) { link($0) }
        await MainActor.run { DevToolsPackages.shared.offered = offers }
        return release
    }

    private static func get(_ url: URL, limit: Int) async -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 12
        guard let (data, response) = try? await ProxyNetwork.session.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              data.count <= limit
        else { return nil }
        return data
    }

    /// The team that signs Search's releases, and with them its feed.
    nonisolated static let team = "7BYKA895MC"
    nonisolated static let feedIdentifier = "com.officecommun.search.appcast"

    /// The feed inside `packed`, if it is Office Commun's: appcast.json with
    /// a code signature (codesign keeps it in the file's extended attributes,
    /// and ditto carries those in the ZIP) that holds up and meets the
    /// Developer ID requirement for the team and the feed's own identifier.
    /// No new key to keep: the one that signs the app signs its feed.
    nonisolated static func opened(_ packed: Data) -> Data? {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("search-feed-\(UUID().uuidString)", isDirectory: true)
        guard (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        defer { try? files.removeItem(at: folder) }
        let zip = folder.appendingPathComponent("appcast.json.zip")
        let out = folder.appendingPathComponent("out", isDirectory: true)
        guard (try? packed.write(to: zip)) != nil, (try? Swap.unzip(zip, into: out)) != nil else { return nil }
        let file = out.appendingPathComponent("appcast.json")
        // The file itself, not a link to one somewhere else.
        guard let kind = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              kind.isRegularFile == true, kind.isSymbolicLink != true,
              let data = try? Data(contentsOf: file), data.count <= 1 << 20
        else { return nil }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              let requirement = Swap.developerID(team: team, identifier: feedIdentifier),
              SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
        else { return nil }
        // On top of the code signature, never instead of it: a post-quantum
        // one beside the file, when there is one (idea 1722).
        let verdict = postQuantum(data, signatureBeside: file)
        log.notice("feed: post-quantum signature \(String(describing: verdict), privacy: .public)")
        guard verdict.passes else { return nil }
        return data
    }

    // MARK: Post-quantum signature (ML-DSA-65), on top of Developer ID
    //
    // build.sh signs appcast.json's exact bytes with ML-DSA-65 and puts the
    // signature in the same ZIP, as appcast.json.mldsa65, when it is handed
    // the private key (scripts/mldsa). The key never comes near the repo.
    // It is ADDED to the code signature checked above, never a replacement:
    // a feed has to pass both. For now a feed with no signature still passes
    // ("require later"): CryptoKit has ML-DSA only from macOS 26, and Search
    // runs from 14, where this check is skipped.

    nonisolated static let log = Logger(subsystem: "com.officecommun.search", category: "Updater")

    /// The ML-DSA-65 public key that signs the feed: base64 of its raw
    /// representation, as `scripts/mldsa-keygen` prints it. EMPTY UNTIL THAT
    /// IS RUN ONCE: until then the check is skipped (and logged as `noKey`),
    /// so nothing breaks before there is a key. build.sh and publish.sh read
    /// this line to check what they sign against it.
    nonisolated static let postQuantumKey = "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"  // gitleaks:allow (a public key)
    /// A second key, kept apart from the first (21 Dec 2026: the first key
    /// was lost and replaced, and the apps that had it could no longer be
    /// handed a feed signed with a new one). A feed signed with either
    /// passes, so losing one key never strands anyone. build.sh signs with
    /// this one only when asked (SEARCH_MLDSA_WITH_BACKUP=1).
    nonisolated static let postQuantumBackupKey = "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"  // gitleaks:allow (a public key)
    /// Signed with this context, so the signature means "Search's feed" and
    /// nothing else signed by the same key.
    nonisolated static let postQuantumContext = Data("com.officecommun.search.appcast".utf8)
    nonisolated static let postQuantumFile = "appcast.json.mldsa65"

    enum PostQuantum: Equatable {
        /// Signed, and the signature holds up for the embedded key.
        case valid
        /// Signed, and it doesn't: the feed is refused.
        case invalid
        /// No signature beside the feed: passes, for now.
        case unsigned
        /// No key embedded yet: skipped.
        case noKey
        /// Before macOS 26, no ML-DSA in CryptoKit: skipped.
        case unsupported

        var passes: Bool { self != .invalid }
    }

    nonisolated static var postQuantumSupported: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// The verdict on `feed` (the bytes of appcast.json) and the signature
    /// file next to it, if any. A signature file that is there but isn't a
    /// plain, small file counts as a bad signature, not as a missing one.
    nonisolated static func postQuantum(
        _ feed: Data, signatureBeside file: URL,
        key: String = postQuantumKey, backup: String = postQuantumBackupKey,
        supported: Bool = postQuantumSupported
    ) -> PostQuantum {
        let path = file.deletingLastPathComponent().appendingPathComponent(postQuantumFile).path
        // attributesOfItem doesn't follow a link: one there is there.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            return postQuantum(feed, signature: nil, key: key, backup: backup, supported: supported)
        }
        // Size from the listing first: nothing past 16 KB is read at all.
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.intValue, size <= 16 << 10,
              let signature = FileManager.default.contents(atPath: path), signature.count <= 16 << 10
        else { return key.isEmpty ? .noKey : (supported ? .invalid : .unsupported) }
        return postQuantum(feed, signature: signature, key: key, backup: backup, supported: supported)
    }

    nonisolated static func postQuantum(
        _ feed: Data, signature: Data?, key: String = postQuantumKey, backup: String = postQuantumBackupKey,
        supported: Bool = postQuantumSupported
    ) -> PostQuantum {
        guard !key.isEmpty else { return .noKey }
        guard supported else { return .unsupported }
        guard let signature else { return .unsigned }
        guard #available(macOS 26, *) else { return .unsupported }
        // A key that doesn't read is a feed that can't be checked: refused,
        // like a bad signature (publish.sh checks against the same line).
        guard let raw = Data(base64Encoded: key), let publicKey = try? MLDSA65.PublicKey(rawRepresentation: raw)
        else { return .invalid }
        if publicKey.isValidSignature(signature, for: feed, context: postQuantumContext) { return .valid }
        // The backup key, when there is one that reads: the same signature
        // checked against it, never a reason to pass on its own.
        guard !backup.isEmpty, let rawBackup = Data(base64Encoded: backup),
              let backupKey = try? MLDSA65.PublicKey(rawRepresentation: rawBackup)
        else { return .invalid }
        return backupKey.isValidSignature(signature, for: feed, context: postQuantumContext) ? .valid : .invalid
    }

    /// An address from the feed: https, unless the feed itself was pointed
    /// at a test server, and on the feed's own host. The ZIP is checked
    /// again by hash and signature before it is ever run, but the DMG is
    /// only ever offered, under the app's own "is out" line - so a feed
    /// that a compromised host or a hijacked DNS answer could redirect must
    /// not be able to point that line at some other address.
    private static func link(_ value: Any?) -> URL? {
        guard let url = (value as? String).flatMap(URL.init(string:)) else { return nil }
        guard url.scheme == "https" || (overridden && url.scheme == "http") else { return nil }
        guard url.host == feed.host else { return nil }
        return url
    }
}

/// The part that touches the disk, off the main thread. Every step checks
/// before anything changes, and the only two things ever removed are the
/// scratch folder it made and the `.old` bundle it set aside.
private enum Swap {
    enum Refused: Error {
        case unsignedHere, readOnly, download, hash, archive, plist, wrongApp, notNewer, unsigned, wrongTeam, move
    }

    /// Where the bundle lives, and so where the new one goes.
    static var target: URL { Bundle.main.bundleURL }

    /// The bundle set aside during a swap: a sibling, so the move is a rename
    /// on the same volume and not a copy.
    static var aside: URL {
        target.deletingLastPathComponent().appendingPathComponent(target.lastPathComponent + ".old")
    }

    static func install(_ release: Updater.Release) async throws {
        let files = FileManager.default
        // No Team ID on this build means it was signed ad hoc — a development
        // build. Nothing is ever swapped in under an app that could not be
        // told apart from anything else.
        guard let team = teamID(of: target) else { throw Refused.unsignedHere }
        // The folder the app is in has to take a rename, or nothing here can
        // be done: /Applications owned by another account, a disk image.
        guard files.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw Refused.readOnly
        }

        // A scratch folder on the same volume as the app, so the last move is
        // a rename too. Cleared whatever happens.
        let scratch = (try? files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true
        )) ?? files.temporaryDirectory.appendingPathComponent("search-update-\(release.build)", isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }

        let zip = scratch.appendingPathComponent("Search.zip")
        try await download(release.archive, to: zip)
        // A feed with no checksum is refused as a wrong one would be: build.sh
        // always writes it, so one missing is a feed that isn't ours.
        guard let expected = release.sha256, try digest(of: zip) == expected else { throw Refused.hash }
        let unpacked = scratch.appendingPathComponent("unpacked", isDirectory: true)
        try extract(zip, into: unpacked)
        guard let fresh = try files.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" })
        else { throw Refused.archive }
        try verify(fresh, team: team)
        try swap(fresh)
    }

    static func download(_ url: URL, to file: URL) async throws {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 60
        let (got, response) = try await ProxyNetwork.session.download(for: request)
        guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else {
            throw Refused.download
        }
        // The session's copy lasts only until this returns.
        try FileManager.default.moveItem(at: got, to: file)
    }

    static func digest(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var sha = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            sha.update(data: chunk)
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// ditto, the way Archive Utility does it: permissions kept. Quarantine
    /// never comes into it — the app declares no LSFileQuarantineEnabled, so
    /// nothing it downloads carries the flag, and there is none to strip.
    /// Keep it that way: the checking is done here, in verify, not by
    /// Gatekeeper at the next launch.
    static func unzip(_ zip: URL, into folder: URL) throws { try extract(zip, into: folder) }

    private static func extract(_ zip: URL, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        ditto.standardOutput = FileHandle.nullDevice
        ditto.standardError = FileHandle.nullDevice
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Refused.archive }
    }

    /// A bundle is not trusted because it arrived. It is trusted because it
    /// is this app, newer, with a signature that holds up under the strict
    /// check for every architecture and meets Developer ID's requirement:
    /// a certificate chain that ends at Apple's root, through Apple's
    /// Developer ID authority, issued to the same team as the one running.
    /// A Team ID read from the signature alone is only what the certificate
    /// says, and anyone can make a certificate that says it.
    private static func verify(_ bundle: URL, team: String) throws {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw Refused.plist }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw Refused.wrongApp
        }
        guard Int(info["CFBundleVersion"] as? String ?? "") ?? 0 > Updater.build else {
            throw Refused.notNewer
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
            throw Refused.unsigned
        }
        guard let identifier = Bundle.main.bundleIdentifier, let requirement = developerID(team: team, identifier: identifier)
        else { throw Refused.unsigned }
        let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, strict, requirement) == errSecSuccess else { throw Refused.unsigned }
        guard teamID(of: bundle) == team else { throw Refused.wrongTeam }
    }

    /// The requirement every Developer ID app from this team meets, the one
    /// `codesign -d -r-` prints for a shipped Search: Apple's anchor, the
    /// Developer ID intermediate (…6.2.6) and a Developer ID Application
    /// leaf (…6.1.13), with this team in it, for this bundle id.
    /// The disk image, fetched, checked against the signed feed's hash and
    /// against Developer ID for the team. Its name is the build's own.
    static func disk(_ release: Updater.Release) async throws -> URL {
        guard let expected = release.dmgSha256 else { throw Refused.hash }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("search-disk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dmg = folder.appendingPathComponent("Search \(release.version).dmg")
        try await download(release.dmg, to: dmg)
        guard try digest(of: dmg) == expected else { throw Refused.hash }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(dmg as CFURL, [], &code) == errSecSuccess, let code,
              let requirement = developerID(team: Updater.team, identifier: nil),
              SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
        else { throw Refused.unsigned }
        return dmg
    }

    static func developerID(team: String, identifier: String?) -> SecRequirement? {
        let text = "anchor apple generic" + (identifier.map { " and identifier \"\($0)\"" } ?? "")
            + " and certificate 1[field.1.2.840.113635.100.6.2.6]"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13]"
            + " and certificate leaf[subject.OU] = \"\(team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    /// The team that signed a bundle, as the system reads it — nil for an
    /// ad-hoc signature, or none.
    private static func teamID(of bundle: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
            return nil
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess,
              let signing = info as? [String: Any]
        else { return nil }
        return signing[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Two renames, and the first one undone if the second fails. The app
    /// that is running keeps its files: the kernel follows the rename, so it
    /// goes on running from `.old` — and validating as itself, which is what
    /// its keychain items are checked against — until it quits.
    private static func swap(_ fresh: URL) throws {
        let files = FileManager.default
        sweep()
        guard !files.fileExists(atPath: aside.path) else { throw Refused.move }
        try files.moveItem(at: target, to: aside)
        do {
            try files.moveItem(at: fresh, to: target)
        } catch {
            try? files.moveItem(at: aside, to: target)
            throw Refused.move
        }
    }

    /// Removes the bundle a swap set aside, once nothing runs from it any
    /// more: at quit, and at the next launch in case the quit was not a
    /// clean one. Only ever a `.old` that is this app; nothing else is ever
    /// deleted here.
    static func sweep() {
        let plist = aside.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier
        else { return }
        try? FileManager.default.removeItem(at: aside)
    }
}

extension Updater {
    /// Developer ID for this team, and the identifier when given: the same
    /// requirement a release is checked against, for the AI engine too.
    nonisolated static func developerID(team: String, identifier: String?) -> SecRequirement? {
        Swap.developerID(team: team, identifier: identifier)
    }
}
