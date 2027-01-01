import AppKit
import Combine
import CryptoKit
import Foundation
import OSLog
import Security

// Apple Passwords under the sign-in box (idea 260, #425), the way Safari
// offers them, without the iCloud Passwords extension.
//
// There is no public way for a browser to ask the Mac's Passwords app for a
// site's accounts: AuthenticationServices hands an app only its own
// associated domains' passwords, and WebKit's AutoFill is Safari's. What
// Apple gives other browsers is a helper its Chrome extension talks to over
// native messaging. Search runs that helper itself, as Chrome would, and
// speaks the extension's protocol (ApplePasswordsProtocol.swift):
//
// - The helper only answers Apple's extension ids, so Search gives the
//   Chrome extension's. That is the unofficial part, and why this is off
//   unless turned on in Settings › Passwords.
// - Pairing is your doing: Connect… starts it, the helper shows its own
//   six-digit code, you type it into Search. The key it yields lives in
//   memory only and dies with the helper; next launch asks for a code again,
//   as the extension does. Nothing about it is written anywhere, unless
//   Settings › Passwords › Stay connected after Search quits is on
//   (#1515, AppleKeeper.swift): then a keeper holds the helper across
//   Search's quits and updates, and the key waits in the keychain, where
//   only Search reads it, so the next Search goes on with no code.
//   Disconnect, the switch turned off, or the helper ending (a restart of
//   the Mac, Passwords turned off) ends it and forgets the key.
// - The key is good only with the helper process it was made with: a new
//   helper never knows an old key (it shows a new code for every pairing,
//   and Apple's extension pairs again whenever its helper restarts). So the
//   helper is kept running for as long as the pairing lasts: told every few
//   minutes, and on wake, that a tab came to the front, as Apple's extension
//   tells it on every tab switch. Not while unpaired. Why a helper ended is
//   logged (#1122): `/usr/bin/log show --predicate 'subsystem == "com.officecommun.search"
//   AND category == "ApplePasswords"' --info --last 1d` (the whole path: `log` alone
//   is a command of zsh's own, which shows none of it).
// - Only names are asked for, when the caret is in a sign-in box on an https
//   page of an ordinary tab. A password is asked for once you pick its
//   account, and macOS may ask for Touch ID then. It goes into the page's
//   own fields and is not kept.
// - Verification codes go the same way: which accounts have one is asked for
//   when the caret is in a box for a code, the code once you pick its account,
//   and macOS may ask for Touch ID then. Never kept.
// - Open Passwords App, at the foot of the list under a sign-in box once
//   paired (and the list's only row when the site has no account kept),
//   asks the helper to bring up the Passwords app with the page's host in
//   its search field, as Apple's extension does: for an account kept under
//   another of the site's names, or a login another site shares. The host
//   goes to the helper on this Mac, nothing else, and nothing comes back.
// - Never in a private tab, never over plain http, never in a frame (the
//   form script is the main frame's only), and only for the site the page is
//   on: an account the helper keeps for another site is not offered.
//
// The helper is the one on the system volume, checked to be signed by Apple
// as that helper before it is run: a file somewhere else claiming the name
// is never started.

/// The two ends of a conversation with the helper: a program run with a
/// pipe, or (in tests) something that answers as it would.
protocol AppleLink: AnyObject {
    var onMessage: (([String: Any]) -> Void)? { get set }
    var onEnd: (() -> Void)? { get set }
    func start() async throws
    func send(_ message: [String: Any]) throws
    func stop()
}

/// Apple's helper, run over Chrome's framing (HostPipe).
@available(macOS 15.4, *)
final class HelperLink: AppleLink {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    private let pipe: HostPipe
    private var started = Date()

    init(program: URL, origin: String = AppleHelper.origin) {
        pipe = HostPipe(program: program, origin: origin)
        pipe.onMessage = { [weak self] message in
            guard let message = message as? [String: Any] else { return }
            DispatchQueue.main.async { self?.onMessage?(message) }
        }
        pipe.onExit = { [weak self] in
            DispatchQueue.main.async { self?.onEnd?() }
        }
        pipe.onTerminated = { [weak self] note in
            let lived = Int(Date().timeIntervalSince(self?.started ?? Date()))
            ApplePasswords.log.notice("Helper process ended: \(note, privacy: .public), after \(lived, privacy: .public)s")
        }
    }

    func start() throws {
        started = Date()
        try pipe.start()
    }
    func send(_ message: [String: Any]) throws { try pipe.write(message) }
    func stop() { pipe.stop() }
}

enum AppleHelper {
    /// Apple's iCloud Passwords extension for Chrome: the helper admits no
    /// other caller.
    static let origin = "chrome-extension://pejdijmoenmkgeppbflobdenhhabjlaj/"
    static let identifier = "com.apple.PasswordManagerBrowserExtensionHelper"
    private static let places = [
        "/System/Cryptexes/App/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app",
        "/System/Library/CoreServices/PasswordManagerBrowserExtensionHelper.app",
    ]

    /// The helper's program, if this Mac has it and it is Apple's.
    static func program() -> URL? {
        places.lazy.compactMap { path -> URL? in
            let bundle = URL(fileURLWithPath: path)
            guard isApples(bundle) else { return nil }
            let program = bundle.appendingPathComponent("Contents/MacOS/PasswordManagerBrowserExtensionHelper")
            return FileManager.default.isExecutableFile(atPath: program.path) ? program : nil
        }.first
    }

    /// Signed by Apple, as that helper: its own designated requirement.
    static func isApples(_ bundle: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard FileManager.default.fileExists(atPath: bundle.path),
              SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(identifier)\" and anchor apple" as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), requirement) == errSecSuccess
    }
}

@MainActor
final class ApplePasswords: ObservableObject {
    static let shared = ApplePasswords(prefs: Shared.prefs, pairings: KeychainPairings.shared, findKept: {
        guard #available(macOS 15.4, *) else { return nil }
        let link = KeeperLink(launch: nil)
        return (try? await link.start()) == nil ? nil : link
    }, silence: {
        guard #available(macOS 15.4, *) else { return "no keeper runs" }
        return UnixSocket.silence(AppleKeeper.socket)
    })
    /// Why the helper ended or a pairing was dropped (#1122): states,
    /// durations, command numbers. Never a key, a code, a name or a site.
    nonisolated static let log = Logger(subsystem: "com.officecommun.search", category: "ApplePasswords")
    /// How often a paired helper is told a tab came to the front.
    nonisolated static let keepAliveEvery: TimeInterval = 240

    enum State: Equatable {
        /// Not talking to the helper.
        case idle
        /// Running it and starting a pairing.
        case starting
        /// The helper shows its code; waiting for you to type it.
        case code
        /// Checking the code typed.
        case checking
        /// Paired: names can be asked for.
        case paired
    }

    @Published private(set) var state: State = .idle {
        didSet { if state != oldValue { changed(from: oldValue) } }
    }
    /// Why the last attempt didn't work, in plain words; kept while the next
    /// one starts (so the row stays still) and cleared once it gets a code.
    @Published private(set) var trouble: String?
    /// Starting is taking a moment: only then does the row say Connecting…,
    /// so a start that fails at once doesn't make it jump (idea 781).
    @Published private(set) var connecting = false
    /// macOS stopped the helper the instant this copy of Search started it,
    /// although Search holds the browser entitlement Apple's helper admits:
    /// its launch constraint doesn't let Search run it on this Mac (idea 781,
    /// seen on macOS 15). Not tried again until Search starts again.
    @Published private(set) var refused = false
    /// Whether this copy holds com.apple.developer.web-browser.public-key-credential,
    /// which the helper's parent launch constraint admits on macOS 26. A copy
    /// built without it is refused by any macOS.
    private let entitled: Bool
    /// Whether the helper has said anything since it was started.
    private var heard = false
    private var startingSince = 0

    private let makeLink: () throws -> AppleLink
    private var link: AppleLink?
    /// Where a pairing is kept for the next Search, and how to find the
    /// keeper still holding its helper (AppleKeeper.swift). Nil: a pairing
    /// lasts as long as this Search.
    private let pairings: PairingStore?
    private let findKept: (() async -> KeptLink?)?
    /// Why no keeper was found, asked only when a kept pairing is lost.
    private let silence: () -> String
    /// Why the last kept pairing couldn't be picked up (tests).
    private(set) var lostKept: String?
    /// A kept pairing being picked up as Search starts; Connect waits for it.
    private var resuming: Task<Void, Never>?
    /// Whether a pairing outlives Search (Settings › Passwords › Stay
    /// connected after Search quits); while it doesn't, no keeper is started.
    private let keeps: () -> Bool
    /// How long a keeper that turns the pick-up away without saying which
    /// helper it holds is asked again: it takes one Search at a time, and
    /// the last one may still be letting go as it quits.
    private let pickUpRetryFor: TimeInterval
    /// How long the keeper has to say which helper it holds (tests shorten it).
    private let identifyWithin: TimeInterval
    /// Counts disconnects asked for while a pick-up runs: a Connect waiting
    /// on that pick-up is called off by one.
    private var cancelledWhilePickingUp = 0
    /// This pairing is kept for the next Search: it stays with the keeper
    /// when Search quits.
    @Published private(set) var kept = false
    /// The bench's stand-in for the helper, kept to be asked how often it
    /// was started (Bench `appleoffer`).
    var standIn: AppleLink?
    private var client: SRPClient?
    private var numbers: (serverKey: [UInt8], salt: [UInt8])?
    private var key: SymmetricKey?
    /// Counts the pairings dropped, so a code still being checked when its
    /// pairing goes can tell, and leave the next one alone.
    private var dropped = 0
    private var waiters: [Int: (id: Int, continuation: CheckedContinuation<[String: Any], Error>)] = [:]
    private var savingTab: Int?
    private var nextWaiter = 0
    private var busy = false
    private var queue: [CheckedContinuation<Void, Never>] = []
    private var tabNumbers: [UUID: Int] = [:]
    private var bag = Set<AnyCancellable>()
    /// Whether this Mac's helper says it hands out verification codes.
    private var fillsCodes = false
    private let keepAliveEvery: TimeInterval
    /// How long a start takes before the row says "Connecting…", and how soon
    /// a helper must be gone to count as stopped as it started. A test over a
    /// real process on a loaded Mac widens both.
    private let connectingAfter: TimeInterval
    private let goneAtOnce: TimeInterval
    private var keepAlive: Task<Void, Never>?
    /// For the log only: when the helper was started, the pairing made, the
    /// Mac last slept and woke, and which command is waiting on an answer.
    private var linkStarted: Date?
    private var pairedAt: Date?
    private var lastSleep: Date?
    private var lastWake: Date?
    private var asking: Int?
    private var lastTab = 1
    /// How the last pairing ended, and when: said in the log when a code is
    /// asked for again (idea 1108), so a pairing asked for again the next
    /// morning says whether Apple's helper went (on its own, or stopped by
    /// macOS), the helper dropped the session, or Search let it go. Plain
    /// words only, as the rest of the log.
    private(set) var lastEnd: (why: String, at: Date)?

    struct Unavailable: LocalizedError {
        let errorDescription: String?
    }

    init(makeLink: (() throws -> AppleLink)? = nil, prefs: Preferences? = nil,
         pairings: PairingStore? = nil, findKept: (() async -> KeptLink?)? = nil,
         silence: @escaping () -> String = { "no keeper runs" },
         keeps: (() -> Bool)? = nil, pickUpRetryFor: TimeInterval = 5, identifyWithin: TimeInterval = 10,
         keepAliveEvery: TimeInterval = ApplePasswords.keepAliveEvery,
         connectingAfter: TimeInterval = 0.4, goneAtOnce: TimeInterval = 1,
         entitled: Bool = ApplePasswords.holdsBrowserEntitlement) {
        self.keepAliveEvery = keepAliveEvery
        self.connectingAfter = connectingAfter
        self.goneAtOnce = goneAtOnce
        self.entitled = entitled
        self.pairings = pairings
        self.findKept = findKept
        self.silence = silence
        self.pickUpRetryFor = pickUpRetryFor
        self.identifyWithin = identifyWithin
        // Only with Apple Passwords itself on: a keeper found with it off
        // is let go at the next launch (pickUp).
        let keeps = keeps ?? { prefs.map { $0.applePasswords && $0.appleStaysConnected } ?? false }
        self.keeps = keeps
        self.makeLink = makeLink ?? {
            // A test run never runs Apple's helper: it would put its window
            // on the screen of whoever is working beside it, and ask their
            // real Passwords app. Tests hand in a helper of their own.
            guard !Store.testing else { throw Unavailable(errorDescription: "Apple's Passwords helper isn't run in a test") }
            guard #available(macOS 15.4, *) else { throw Unavailable(errorDescription: "Needs macOS 15.4 or later") }
            guard let program = AppleHelper.program() else {
                throw Unavailable(errorDescription: "Apple's Passwords helper isn't on this Mac")
            }
            return ApplePasswords.link(to: program, kept: keeps())
        }
        // Turned off: the helper is told goodbye and stopped, and the key
        // goes with it.
        prefs?.$applePasswords.dropFirst()
            .sink { [weak self] on in if !on { self?.disconnect(because: "turned off in Settings") } }
            .store(in: &bag)
        // Published before it's set: read once it is.
        prefs?.$appleStaysConnected.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.keepChanged() } }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.quitting() } }
            .store(in: &bag)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.lastSleep = Date() } }
            .store(in: &bag)
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.woke() } }
            .store(in: &bag)
    }

    // MARK: - pairing

    /// Runs the helper and starts a pairing: the helper puts its code on
    /// screen. Only ever from a click of yours.
    func connect() async {
        // A kept pairing still being picked up wins: no second keeper, no code.
        // Cancelled while it waited (the card's Cancel, Apple Passwords
        // turned off): no helper is started, and no code shown with no card
        // to type it into.
        let asked = cancelledWhilePickingUp
        if let resuming { await resuming.value }
        guard cancelledWhilePickingUp == asked else { return }
        guard state == .idle, !refused else { return }
        heard = false
        let began = Date()
        if let lastEnd {
            Self.log.notice("Pairing again: the last pairing ended \(Int(began.timeIntervalSince(lastEnd.at)), privacy: .public)s ago because \(lastEnd.why, privacy: .public)")
        } else {
            Self.log.notice("Pairing: no pairing before this one since Search started")
        }
        state = .starting
        do {
            try await exclusive {
                if link == nil {
                    let link = try makeLink()
                    link.onMessage = { [weak self] in self?.received($0) }
                    link.onEnd = { [weak self] in self?.ended() }
                    self.link = link
                    try await link.start()
                    linkStarted = Date()
                }
                let hello = try await request(AppleMessages.hello(), timeout: 5)
                let capabilities = hello["capabilities"] as? [String: Any] ?? [:]
                if let version = capabilities["secretSessionVersion"] as? Int, version != 1 {
                    throw Unavailable(errorDescription: "This Mac's Passwords helper is too old")
                }
                fillsCodes = capabilities["canFillOneTimeCodes"] as? Bool ?? false
                let client = SRPClient(base64: capabilities["shouldUseBase64"] as? Bool ?? false)
                let reply = try await request(AppleMessages.start(client), timeout: 15)
                numbers = try AppleMessages.readStart(reply, client)
                self.client = client
            }
            trouble = nil
            state = .code
        } catch {
            // Gone at once, before a word: macOS stopped it as it started
            // (a launch constraint violation, signal 9 after 0s).
            if case ApplePasswordsError.gone? = error as? ApplePasswordsError, !heard,
               Date().timeIntervalSince(began) < goneAtOnce, entitled {
                Self.log.notice("The helper was stopped as it started: its launch constraint doesn't admit Search on this macOS")
                refused = true
                fail(Unavailable(errorDescription: "Apple's Passwords helper isn't available to Search on this version of macOS"), stop: true)
                return
            }
            fail(error, stop: true)
        }
    }

    /// The Settings row's title while not connected or starting.
    nonisolated static func title(state: State, trouble: String?, connecting: Bool) -> String {
        state == .starting && connecting ? "Connecting…" : trouble ?? "Not connected"
    }

    nonisolated static let holdsBrowserEntitlement: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.web-browser.public-key-credential" as CFString, nil)
        return (value as? Bool) == true
    }()

    /// The code the helper shows, typed by you.
    func enter(_ code: String) async {
        let code = code.filter(\.isNumber)
        guard state == .code, code.count == 6, let client, let numbers else { return }
        state = .checking
        trouble = nil
        let pairing = dropped
        do {
            let proof = try await Task.detached(priority: .userInitiated) {
                try client.prove(serverKey: numbers.serverKey, salt: numbers.salt, code: code)
            }.value
            let sent = try await exclusive {
                guard pairing == dropped else { return false }
                let reply = try await request(AppleMessages.verify(client, proof: proof), timeout: 15)
                try AppleMessages.readVerify(reply, client, proof: proof)
                return true
            }
            guard sent, pairing == dropped else { return }
            key = proof.key
            self.numbers = nil
            state = .paired
            keepForNextLaunch()
        } catch ApplePasswordsError.wrongCode {
            guard pairing == dropped else { return }
            // The helper is done with that code: a new pairing shows a new one.
            self.numbers = nil
            self.client = nil
            state = .idle
            trouble = "That code didn't match. Connect again for a new one."
        } catch {
            guard pairing == dropped else { return }
            fail(error, stop: true)
        }
    }

    /// Back to nothing: the helper told goodbye and stopped, every secret
    /// dropped. Also when the switch goes off and when Search quits.
    func disconnect(because why: String = "asked in Search") {
        // Nothing held yet while the last Search's pairing is being picked
        // up: a pairing card cancelled meanwhile (it waits on the pick-up)
        // has nothing to let go, and the pick-up decides about the kept
        // pairing. Going on would forget it and end its keeper under it.
        if link == nil, state == .idle, resuming != nil {
            cancelledWhilePickingUp += 1
            Self.log.notice("Disconnect while the kept pairing is being picked up: left to the pick-up (\(why, privacy: .public))")
            return
        }
        if link != nil || state != .idle {
            Self.log.notice("Disconnecting: \(why, privacy: .public), \(self.context, privacy: .public)")
        }
        if state == .paired { lastEnd = (why, Date()) }
        if let link {
            try? link.send(AppleMessages.end())
            link.onEnd = nil
            link.stop()
        }
        reset()
        state = .idle
    }

    /// The helper as Search's own child, ending with Search, as unless
    /// chosen otherwise; or held by a keeper that can outlive Search
    /// (AppleKeeper.swift), which runs the helper checked here.
    @available(macOS 15.4, *)
    static func link(to program: URL, kept: Bool) -> AppleLink {
        kept ? KeeperLink(launch: KeeperLink.launcher()) : HelperLink(program: program)
    }

    /// Paired through the keeper: the pairing is kept for the next Search,
    /// and the keeper told to outlive this one until it is let go. With no
    /// keychain to keep it in, or the switch since turned off, the keeper
    /// ends with Search, as a pairing always did.
    private func keepForNextLaunch() {
        guard let pairings, keeps(), let link = link as? KeptLink, !link.helperID.isEmpty,
              let client, let key else { return }
        let pairing = KeptPairing(helper: link.helperID, tid: client.tid, base64: client.base64,
                                  secret: key.withUnsafeBytes { Data($0) }, fillsCodes: fillsCodes,
                                  keeper: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
        guard pairings.save(pairing) else { return }
        link.keep(pairing.keeper)
        kept = true
    }

    /// Stay connected switched while paired through a keeper: it hears at
    /// once. Off, it ends with this Search and the pairing is forgotten; on
    /// again, the pairing is kept again. A pairing made with the switch off
    /// has no keeper: turned on then, it counts from the next Connect.
    func keepChanged() {
        guard state == .paired else { return }
        guard let link = link as? KeptLink else {
            if keeps() {
                Self.log.notice("Stay connected turned on while paired through Search's own helper: this pairing ends with Search, the next Connect is kept")
            }
            return
        }
        if keeps() {
            if !kept { keepForNextLaunch() }
        } else if kept {
            link.release()
            pairings?.clear()
            kept = false
        }
    }

    /// Paired through Search's own helper with Stay connected on: the
    /// pairing was made before the switch was, and a helper Search runs
    /// itself can't be handed to a keeper, so this pairing still ends with
    /// Search. Settings says so and offers to connect again (reconnect),
    /// which pairs through a keeper, kept from then on.
    var keptFromNextConnect: Bool {
        state == .paired && !kept && keeps() && link != nil && !(link is KeptLink)
    }

    /// Connect again, through a keeper, once Stay connected is on: one more
    /// code now, rather than an unexpected one at the next launch.
    func reconnect() async {
        guard keptFromNextConnect else { return }
        disconnect(because: "connecting again to stay connected after Search quits")
        await connect()
    }

    /// Whether the last Search's pairing is still being picked up (tests).
    var pickingUp: Bool { resuming != nil }

    /// Search starting: a pairing whose helper the keeper still holds is
    /// picked up where the last Search left it, with no code. One whose
    /// helper is gone (a restart, the helper ending) is forgotten.
    func resume() async {
        guard resuming == nil else { return }
        let task = Task { await pickUp() }
        resuming = task
        await task.value
        resuming = nil
    }

    private func pickUp() async {
        guard state == .idle, link == nil, let pairings else { return }
        var found = await findKept?()
        // A keeper with no pairing kept for it (one whose Search crashed
        // before it could say) has nothing to keep: it is let go, as it
        // would otherwise wait with no time limit.
        guard let saved = pairings.load() else {
            found?.stop()
            return
        }
        // Switched off since: the keeper still holding it is let go.
        guard keeps() else {
            found?.stop()
            pairings.clear()
            return
        }
        // Room for the keeper to check Search's signature on disk, slow
        // right after an update.
        var holds = await found?.identified(within: identifyWithin)
        // A keeper there that closed without saying which helper it holds
        // turned this Search away: it still had the last one, quitting a
        // moment ago. Asked again for a while, rather than the pairing being
        // forgotten and the keeper let go for a moment's overlap (reported by
        // email, 8 Dec: "Not connected" right after a quit and relaunch).
        let until = Date().addingTimeInterval(pickUpRetryFor)
        while found != nil, holds == nil, Date() < until, state == .idle, link == nil, keeps() {
            Self.log.notice("The keeper didn't say which helper it holds: asking again")
            // Only this connection closed, never the keeper ended: one that
            // timed out would otherwise hold it, and it takes one at a time.
            found?.close()
            try? await Task.sleep(nanoseconds: 250_000_000)
            found = await findKept?()
            holds = await found?.identified(within: identifyWithin)
        }
        // Turned off or disconnected meanwhile: nothing to pick up. Turned
        // off (a disconnect asked for during the pick-up leaves it here),
        // the kept pairing is forgotten and its keeper let go.
        guard state == .idle, link == nil, keeps(), pairings.load() == saved else {
            found?.stop()
            if !keeps() { pairings.clear() }
            return
        }
        // The same helper, held by the keeper the pairing Search started:
        // known by the secret it was given, as its program may be gone.
        guard let found, holds == saved.helper, found.proves(saved.keeper) else {
            let why = Self.lost(found: found != nil, holds: holds, helper: saved.helper, silence: silence)
            lostKept = why
            Self.log.notice("The kept pairing can't be picked up, \(why, privacy: .public): Connect asks for a code")
            found?.stop()
            pairings.clear()
            return
        }
        found.onMessage = { [weak self] in self?.received($0) }
        found.onEnd = { [weak self] in self?.ended() }
        link = found
        linkStarted = Date()
        heard = true
        client = SRPClient(resuming: saved.tid, base64: saved.base64)
        key = SymmetricKey(data: saved.secret)
        fillsCodes = saved.fillsCodes
        trouble = nil
        Self.log.notice("Pairing picked up from the keeper, no code asked for")
        state = .paired
        found.keep(saved.keeper)
        kept = true
    }

    /// Why a kept pairing couldn't be picked up, for the log: the keeper gone,
    /// and how, apart from one there that isn't the one. Nothing secret.
    static func lost(found: Bool, holds: String?, helper: String, silence: () -> String) -> String {
        guard found else { return silence() }
        guard let holds else { return "a keeper is there but didn't say which helper it holds" }
        return holds == helper ? "the keeper there holds its helper but couldn't prove it" : "the keeper there holds another helper"
    }

    /// Search quitting: a pairing kept for the next launch stays with the
    /// keeper until it is let go; anything else is let go, as Disconnect
    /// does. Holding nothing (a kept pairing not picked up yet),
    /// nothing is forgotten either.
    func quitting() {
        guard link != nil || state != .idle else { return }
        guard state == .paired, kept, keeps(), let link = link as? KeptLink else {
            disconnect(because: "Search quit")
            return
        }
        Self.log.notice("Search quit: the pairing stays with the keeper, \(self.context, privacy: .public)")
        keepAlive?.cancel()
        keepAlive = nil
        link.onEnd = nil
        link.detach()
        self.link = nil
    }

    // MARK: - asking

    /// The names the helper keeps for `host` (the page's own host, www and
    /// all). Usernames only; nothing secret.
    func logins(for host: String, tab: UUID, forSaving: Bool = false, wanted: @MainActor () -> Bool = { true }) async -> [AppleLogin] {
        guard state == .paired else { return [] }
        do {
            return try await exclusive {
                guard wanted(), let client, let key else { return [] }
                let reply = try await request(
                    AppleMessages.loginNames(host: host, tab: number(of: tab), client: client, key: key), timeout: 8)
                let answer = try AppleMessages.readSealed(reply, client, key: key)
                if forSaving { return try AppleMessages.readSaveLogins(answer, explicitSites: true) }
                return try AppleMessages.readLoginNames(answer)
            }
        } catch {
            dropIfSessionLost(error)
            return []
        }
    }

    /// The password of the account picked, for `host`. macOS may ask for
    /// Touch ID first; that can take a while, so no short timeout.
    func password(for user: String, host: String, tab: UUID) async -> (password: String, sites: [String])? {
        guard state == .paired else { return nil }
        do {
            return try await exclusive {
                guard let client, let key else { return nil }
                let reply = try await request(
                    AppleMessages.password(user: user, host: host, tab: number(of: tab), client: client, key: key), timeout: 120)
                return try AppleMessages.readPassword(AppleMessages.readSealed(reply, client, key: key), user: user)
                    .map { ($0.password, $0.sites) }
            }
        } catch {
            dropIfSessionLost(error)
            return nil
        }
    }

    enum SaveResult: Equatable {
        case saved, alreadyExists, accountChanged, unconfirmed
        /// A change the helper took and answered as it answers every one: done,
        /// whether its own question got a yes or a no. Only the password could
        /// tell, and reading it back would ask for Touch ID.
        case sent
    }

    /// Where a save is, for the log and for the line that says it failed:
    /// two different answers of the helper's are read on the way.
    enum SaveStep: String {
        case lookup = "looking up the site's accounts"
        case write = "saving"
        case recheck = "checking the save"
    }
    private(set) var saveStep = SaveStep.lookup

    /// Recheck the site's accounts immediately before writing, under the
    /// same queue and pairing. A new-account offer never authorizes a
    /// replacement, and a change offer never authorizes a new account.
    func saveLogin(user: String, password: String, origin: String, tab: UUID, updating: Bool = false,
                   wanted: @MainActor () -> Bool = { true }) async throws -> SaveResult {
        guard let url = URL(string: origin), Self.saveOrigin(for: url) == origin,
              let host = url.host(), !user.isEmpty, !password.isEmpty
        else { throw Unavailable(errorDescription: "Saving to Apple Passwords needs a username and an HTTPS site") }
        let pairing = dropped
        do {
            return try await exclusive {
                guard state == .paired, pairing == dropped, let client, let key else {
                    throw Unavailable(errorDescription: "Connect Apple Passwords in Settings › Passwords and try again")
                }
                guard wanted() else { throw CancellationError() }
                let number = number(of: tab)
                saveStep = .lookup
                let lookup = try await request(
                    AppleMessages.loginNames(host: host, tab: number, client: client, key: key), timeout: 8)
                let names = try AppleMessages.readSealed(lookup, client, key: key)
                let logins = try AppleMessages.readSaveLogins(names, explicitSites: updating)
                if updating {
                    guard Self.canUpdate(logins, user: user, origin: origin) else { return .accountChanged }
                } else if logins.contains(where: { $0.user == user }) { return .alreadyExists }
                guard pairing == dropped, wanted() else { throw CancellationError() }

                let message = try AppleMessages.savePassword((user, password), origin: origin,
                                                             tab: number, updating: updating, client: client, key: key)
                saveStep = .write
                savingTab = number
                defer { savingTab = nil }
                let reply: [String: Any]
                do {
                    reply = try await request(message, timeout: 120)
                } catch ApplePasswordsError.timedOut {
                    // Replies have no request ID. Don't let a late write
                    // reply acknowledge another write on this session.
                    disconnect(because: "a save request did not answer")
                    return .unconfirmed
                }
                guard pairing == dropped else { return .unconfirmed }
                switch try AppleMessages.confirmsSave(reply, user: user, host: host, updating: updating, client: client, key: key) {
                case .saved: return .saved
                case .unclear: return .unconfirmed
                case .silent where updating: return .sent
                case .silent: break
                }
                // Written, or turned down in the helper's own question: the
                // name wasn't among the site's accounts just before, so
                // finding it there now is the save. Apple may file it under
                // the site's domain rather than this very host.
                saveStep = .recheck
                savingTab = nil
                let after = try await request(
                    AppleMessages.loginNames(host: host, tab: number, client: client, key: key), timeout: 8)
                guard pairing == dropped else { return .unconfirmed }
                let found = try AppleMessages.readSaveLogins(AppleMessages.readSealed(after, client, key: key))
                return found.contains { $0.user == user && Self.belongs($0.sites, to: host) } ? .saved : .unconfirmed
            }
        } catch ApplePasswordsError.status(7) where saveStep != .recheck {
            return .alreadyExists
        } catch {
            if pairing == dropped, let error = error as? ApplePasswordsError { dropIfSessionLost(error, during: saveStep.rawValue) }
            // Sent, and only the look afterwards failed: not a failed save.
            if saveStep == .recheck, error is ApplePasswordsError { return .unconfirmed }
            throw error
        }
    }

    /// Whose verification codes the helper keeps for `host`: nothing secret.
    func codes(for host: String, tab: UUID, wanted: @MainActor () -> Bool = { true }) async -> [AppleCode] {
        guard state == .paired, fillsCodes else { return [] }
        do {
            return try await exclusive {
                guard wanted(), let client, let key else { return [] }
                let reply = try await request(
                    AppleMessages.codes(host: host, tab: number(of: tab), client: client, key: key), timeout: 8)
                return try AppleMessages.readCodes(AppleMessages.readSealed(reply, client, key: key))
            }
        } catch {
            dropIfSessionLost(error)
            return []
        }
    }

    /// The code of the account picked, as it stands now. macOS may ask for
    /// Touch ID first; that can take a while, so no short timeout.
    func code(of wanted: AppleCode, host: String, tab: UUID) async -> String? {
        guard state == .paired, fillsCodes else { return nil }
        do {
            return try await exclusive {
                guard let client, let key else { return nil }
                let reply = try await request(
                    AppleMessages.code(host: host, tab: number(of: tab), client: client, key: key), timeout: 120)
                return try AppleMessages.readCode(AppleMessages.readSealed(reply, client, key: key), for: wanted)
            }
        } catch {
            dropIfSessionLost(error)
            return nil
        }
    }

    /// The Passwords app, brought up by the helper with `host` in its
    /// search field. False when the helper couldn't be told: not paired, or
    /// gone.
    @discardableResult
    func openApp(searching host: String) -> Bool {
        guard state == .paired, let link else { return false }
        do {
            try link.send(AppleMessages.openApp(searching: host))
            return true
        } catch {
            Self.log.notice("Open Passwords App didn't reach the helper (\(String(describing: error), privacy: .public)): \(self.context, privacy: .public)")
            return false
        }
    }

    // MARK: - the line

    /// One question at a time: the helper's answers carry no number to tell
    /// two of the same kind apart.
    private func exclusive<T>(_ work: () async throws -> T) async throws -> T {
        while busy { await withCheckedContinuation { queue.append($0) } }
        busy = true
        defer {
            busy = false
            if !queue.isEmpty { queue.removeFirst().resume() }
        }
        return try await work()
    }

    private func request(_ message: [String: Any], timeout: TimeInterval) async throws -> [String: Any] {
        guard let link, let command = message["cmd"] as? Int else { throw ApplePasswordsError.gone }
        asking = command
        defer { asking = nil }
        nextWaiter += 1
        let id = nextWaiter
        return try await withCheckedThrowingContinuation { continuation in
            waiters[command] = (id, continuation)
            do {
                try link.send(message)
            } catch {
                resolve(command, id: id, with: .failure(ApplePasswordsError.gone))
                return
            }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.resolve(command, id: id, with: .failure(ApplePasswordsError.timedOut))
            }
        }
    }

    private func resolve(_ command: Int, id: Int? = nil, with result: Result<[String: Any], Error>) {
        guard let waiter = waiters[command], id == nil || waiter.id == id else { return }
        waiters[command] = nil
        waiter.continuation.resume(with: result)
    }

    private func received(_ message: [String: Any]) {
        heard = true
        guard let command = message["cmd"] as? Int else { return }
        switch command {
        case AppleCommand.passwordsDisabled.rawValue, AppleCommand.reloginNeeded.rawValue:
            // iCloud Keychain turned off, or signed out: the pairing is over.
            disconnect(because: "the helper said \(command == AppleCommand.passwordsDisabled.rawValue ? "passwords are off" : "sign in again")")
            trouble = "Apple Passwords needs you to sign in again"
        case AppleCommand.loginNames.rawValue where savingTab != nil && message["tabId"] as? Int == savingTab:
            resolve(AppleCommand.savePassword.rawValue, with: .success(message))
        default:
            resolve(command, with: .success(message))
        }
    }

    /// The helper went: everything that was waiting fails, and the pairing
    /// with it.
    private func ended() {
        Self.log.notice("Helper ended: \(self.context, privacy: .public)")
        if state == .paired {
            lastEnd = ("Apple's helper ended (its process exited or closed its output); \(context)", Date())
        }
        link = nil
        reset()
        state = .idle
    }

    private func reset() {
        // The pairing is over, for the next Search too.
        pairings?.clear()
        kept = false
        dropped += 1
        let pending = waiters.values
        waiters = [:]
        pending.forEach { $0.continuation.resume(throwing: ApplePasswordsError.gone) }
        link = nil
        client = nil
        numbers = nil
        key = nil
        fillsCodes = false
        tabNumbers = [:]
        lastTab = 1
        linkStarted = nil
    }

    // MARK: - keeping the helper running

    /// Paired: the helper is told now and then that a tab came to the
    /// front, so it is never left idle. Not paired: nothing is sent.
    private func changed(from old: State) {
        startingSince += 1
        connecting = false
        if state == .starting {
            let mine = startingSince, after = connectingAfter
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000))
                guard let self, self.startingSince == mine, self.state == .starting else { return }
                self.connecting = true
            }
        }
        if state == .paired {
            pairedAt = Date()
            keepAlive?.cancel()
            let every = UInt64(keepAliveEvery * 1_000_000_000)
            keepAlive = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: every)
                    guard !Task.isCancelled, let self else { return }
                    self.nudge("keep-alive")
                }
            }
        } else if old == .paired {
            keepAlive?.cancel()
            keepAlive = nil
            pairedAt = nil
        }
    }

    /// The Mac woke: a paired helper is told a tab came to the front,
    /// which finds out at once whether it is still there.
    func woke() {
        lastWake = Date()
        Self.log.info("Mac woke: \(self.context, privacy: .public)")
        nudge("wake")
    }

    private func nudge(_ why: String) {
        guard state == .paired, let link else { return }
        do {
            try link.send(AppleMessages.tabEvent(tab: lastTab))
        } catch {
            Self.log.notice("The \(why, privacy: .public) nudge didn't reach the helper (\(String(describing: error), privacy: .public)): \(self.context, privacy: .public)")
        }
    }

    /// What Search was doing, for the log: no site, no name, no secret.
    private var context: String {
        let now = Date()
        func ago(_ date: Date?) -> String { date.map { "\(Int(now.timeIntervalSince($0)))s" } ?? "never" }
        let asleep = (lastSleep ?? .distantPast) > (lastWake ?? .distantPast)
        return "state \(state), helper up \(ago(linkStarted)), paired \(ago(pairedAt)), "
            + "woke \(ago(lastWake)) ago\(asleep ? " (asleep)" : ""), "
            + (asking.map { "waiting on command \($0)" } ?? "nothing asked")
    }

    private func fail(_ error: Error, stop: Bool) {
        trouble = Self.words(for: error)
        if stop { disconnect() } else { state = .idle }
    }

    private func dropIfSessionLost(_ error: Error, during step: String? = nil) {
        let step = step.map { " while \($0)" } ?? ""
        switch error {
        case ApplePasswordsError.status(9), ApplePasswordsError.gone, ApplePasswordsError.notTheHelper:
            disconnect(because: "a request failed\(step) (\(String(describing: error)))")
            trouble = "Apple Passwords was disconnected. Connect again to use it."
        default:
            Self.log.notice("A request failed\(step, privacy: .public), pairing kept: \(String(describing: error), privacy: .public), \(self.context, privacy: .public)")
        }
    }

    private func number(of tab: UUID) -> Int {
        let number = tabNumbers[tab] ?? tabNumbers.count + 1
        tabNumbers[tab] = number
        lastTab = number
        return number
    }

    /// As `words(for:)`, with where the save was when the helper's answer
    /// couldn't be used: what a report needs to say.
    func saveWords(for error: Error) -> String {
        switch error {
        case ApplePasswordsError.malformed, ApplePasswordsError.status, ApplePasswordsError.timedOut:
            return Self.words(for: error) + " (\(saveStep.rawValue))"
        default: return Self.words(for: error)
        }
    }

    nonisolated static func words(for error: Error) -> String {
        switch error {
        case let error as Unavailable: return error.errorDescription ?? "Apple Passwords isn't available"
        case ApplePasswordsError.timedOut: return "Apple's Passwords helper didn't answer"
        case ApplePasswordsError.gone: return "Apple's Passwords helper wouldn't run for this copy of Search"
        case ApplePasswordsError.notTheHelper: return "The pairing couldn't be checked. Connect again."
        case ApplePasswordsError.neverSave: return "Apple Passwords is set to never save for this site"
        case ApplePasswordsError.status(5): return "Apple Passwords declined the save"
        case ApplePasswordsError.badHello, ApplePasswordsError.malformed:
            return "Apple's Passwords helper answered in a way Search doesn't know"
        case ApplePasswordsError.status(let status): return "Apple's Passwords helper answered with status \(status)"
        default: return "Apple Passwords isn't available on this Mac"
        }
    }

    // MARK: - which accounts a page gets

    /// Whether a page may be offered Apple Passwords at all: an ordinary
    /// tab, an https page, a host to ask about.
    nonisolated static func offers(on url: URL?, privateTab: Bool) -> String? {
        guard !privateTab, let url, url.scheme?.lowercased() == "https",
              let host = url.host()?.lowercased(), !host.isEmpty
        else { return nil }
        return host
    }

    /// A suggestion can span related sites. A replacement must identify
    /// just one account on the exact submitting origin, even after a recheck.
    nonisolated static func updateAccounts(_ names: [AppleLogin], origin: String) -> [String] {
        let counts = Dictionary(grouping: names, by: \.user)
        return names.compactMap { account in
            guard !account.user.isEmpty, counts[account.user]?.count == 1,
                  matchesOrigin(account, origin: origin) else { return nil }
            return account.user
        }
    }

    nonisolated static func canUpdate(_ names: [AppleLogin], user: String, origin: String) -> Bool {
        updateAccounts(names, origin: origin).contains { $0.utf8.elementsEqual(user.utf8) }
    }

    nonisolated private static func matchesOrigin(_ account: AppleLogin, origin: String) -> Bool {
        account.sites.contains { site in
            let address = site.contains("://") ? site : "https://" + site
            return saveOrigin(for: URL(string: address)) == origin
        }
    }

    /// Keep only the submitting page's origin, including a non-default port.
    nonisolated static func saveOrigin(for url: URL?) -> String? {
        guard let url, offers(on: url, privateTab: false) != nil,
              url.port.map({ (1...65535).contains($0) }) ?? true
        else { return nil }
        return Tab.origin(of: url)
    }

    /// Only accounts kept for this site, as Search's own are matched: the
    /// host, or anything sharing its registrable domain. The helper may know
    /// wider ties (a company's several domains); those are not offered.
    /// `wide` false: the host alone, for a box that only might be a sign-in's.
    nonisolated static func belongs(_ sites: [String], to host: String, wide: Bool = true,
                                    registrable: (String) -> String = Vault.registrable) -> Bool {
        let domain = registrable(bare(host))
        return sites.contains { site in
            let site = bare(Vault.host(of: site).isEmpty ? site : Vault.host(of: site))
            return site == bare(host) || (wide && registrable(site) == domain)
        }
    }

    /// Whether a verification code kept for `domain` goes to a page on
    /// `host`: the host itself, or, `wide`, a host under it (udg.edu's code
    /// on adas.udg.edu), as a passkey's relying party reaches its subdomains
    /// (Passkeys.fits). Never a sibling host: company.okta.com's code is not
    /// for evil.okta.com, though both are okta.com's. A code signs you in on
    /// the spot, so it gets a narrower scope than an account's name does.
    /// Never above a public suffix, nor for an address; without the suffix
    /// list, the host alone.
    nonisolated static func codeBelongs(_ domain: String, to host: String, wide: Bool = true,
                                        isSuffix: ((String) -> Bool)? = Passkeys.publicSuffix.map { test in { test($0 as CFString) } })
        -> Bool {
        let site = bare(Vault.host(of: domain).isEmpty ? domain : Vault.host(of: domain))
        let page = bare(host)
        if !site.isEmpty, site == page { return true }
        let address = page.contains(":") || page.allSatisfy { $0.isNumber || $0 == "." }
        guard wide, !address, site.contains("."), page.hasSuffix("." + site), let isSuffix else { return false }
        return !isSuffix(site)
    }

    /// The accounts kept for the host itself first, then the site's others
    /// (admin.example.com's own before admin-qa's).
    nonisolated static func exactFirst(_ logins: [AppleLogin], to host: String, wide: Bool = true,
                                       registrable: (String) -> String = Vault.registrable) -> [AppleLogin] {
        let site = logins.filter { belongs($0.sites, to: host, wide: wide, registrable: registrable) }
        let own = site.filter { belongs($0.sites, to: host, wide: false, registrable: registrable) }
        return own + site.filter { !own.contains($0) }
    }

    /// The rows the list under the box gets from the helper's answer: the
    /// site's accounts in exactFirst's order, less a name Search's own list
    /// already has. Every one of them, however many: the list scrolls
    /// (#1215), and a cap left the sixth account out of reach (#1525).
    nonisolated static func offered(_ logins: [AppleLogin], to host: String, wide: Bool = true, besides mine: [Kept],
                                    registrable: (String) -> String = Vault.registrable) -> [AppleLogin] {
        exactFirst(logins, to: host, wide: wide, registrable: registrable)
            .filter { theirs in !mine.contains { $0.user.caseInsensitiveCompare(theirs.user) == .orderedSame } }
    }

    /// The helper answered with accounts and none of them were offered
    /// (#2071): said in the log, as counts only, with the keys its entries
    /// carry. Never a name, a site or a title.
    nonisolated static func noteNoneOffered(_ found: [AppleLogin], offered: Int, wide: Bool) {
        guard !found.isEmpty, offered == 0 else { return }
        let bare = found.filter { $0.sites.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }.count
        log.notice("Login names: the helper gave \(found.count, privacy: .public), none offered (\(bare, privacy: .public) with no site, wide \(wide, privacy: .public))")
    }

    nonisolated private static func bare(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// What a page was filled with from the Passwords app, remembered only well
/// enough to recognise it being sent: the site, the name, and the password's
/// HMAC under a key made for this one fill and kept in memory.
struct AppleFill {
    let host: String
    let user: String
    private let key = SymmetricKey(size: .bits256)
    private let mark: Data

    init(host: String, user: String, password: String) {
        self.host = host
        self.user = user
        mark = Data(HMAC<SHA256>.authenticationCode(for: Data(password.utf8), using: key))
    }

    func matches(host: String, user: String, password: String) -> Bool {
        guard user == self.user, ApplePasswords.belongs([host], to: self.host) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(mark, authenticating: Data(password.utf8), using: key)
    }
}
