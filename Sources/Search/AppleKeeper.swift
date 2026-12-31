import CryptoKit
import Foundation
import OSLog
import Security

// A pairing with Apple Passwords that outlives a quit (#1515).
//
// The key a pairing yields is good only with the helper process it was made
// with, and the helper ends when whoever holds its pipes lets go: Search's
// quit, or an update's relaunch, meant a new code every time. So the helper
// is held by a keeper instead: this same program, started as
// `Search --apple-passwords-keeper`, with no windows and no Dock icon. It
// runs the helper (macOS lets only a program holding the browser
// entitlement run it, which is why it is Search itself), and passes
// messages between it and Search over a socket in Search's own folder. The
// pairing's key goes into the keychain, where only Search can read it
// (KeychainPairings), so the next Search picks the pairing up where the
// last one left it.
//
// - Only when chosen in Settings › Passwords › Stay connected after Search
//   quits: otherwise the helper is Search's own child, as it always was.
// - Only once paired is the keeper kept, and then with no time limit:
//   re-typing a code is the pain it is there to spare. A pairing given up
//   on, Disconnect, Apple Passwords or Stay connected turned off (at the
//   next launch too), the helper ending or saying Passwords is off or signed
//   out, or Search no longer on the Mac each end the keeper and the helper
//   with it, and forget the key.
// - The socket is in a folder of this user's, 0700, and the keeper checks
//   whoever connects is signed as Search itself (its designated
//   requirement): nothing else can drive the helper through it. Search
//   checks a keeper it starts the same way. One it finds running may run a
//   program an update has since moved aside and deleted, which no signature
//   check can read any more: that one proves instead that it holds the
//   secret the pairing Search gave it, kept in the keychain with the
//   pairing, over a nonce fresh each time.
// - A restart of the Mac ends the helper anyway: then the code is asked for
//   again, as before.

/// The keeper's side: one helper, one Search at a time.
@available(macOS 15.4, *)
@MainActor
final class AppleKeeper {
    nonisolated static let flag = "--apple-passwords-keeper"
    nonisolated static let log = Logger(subsystem: "com.officecommun.search", category: "ApplePasswords")
    nonisolated static var folder: URL { Store.file("AppleKeeper") }
    nonisolated static var socket: URL { folder.appendingPathComponent("keeper.sock") }

    /// This process was started as the keeper: it keeps, and never returns.
    nonisolated static func runIfAsked() {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2, arguments[1] == flag else { return }
        // A debug build's test world may be given a made-up helper. A release
        // runs Apple's, checked to be Apple's, and nothing else: whoever can
        // start Search with arguments must not get a program run as Search.
        #if DEBUG
        let asked = arguments.count >= 3 && Store.testing ? URL(fileURLWithPath: arguments[2]) : nil
        #else
        let asked: URL? = nil
        #endif
        guard let program = asked ?? AppleHelper.program() else { exit(1) }
        // Its own signature read now, while its files are where they were:
        // an update moves them aside and deletes them.
        Signature.settle()
        MainActor.assumeIsolated {
            // Where Search is now: an update puts the new one at the same
            // place, an uninstall leaves nothing there.
            let home = Bundle.main.bundlePath
            let keeper = AppleKeeper(helper: HelperLink(program: program), admits: Signature.isSearch,
                                     installed: { FileManager.default.fileExists(atPath: home) })
            kept = keeper
            hearSignals()
            Task { @MainActor in
                guard await keeper.start() else { exit(1) }
            }
        }
        // The main thread's run loop drains the main queue, not
        // dispatchMain(): that one ends the main thread and hands the queue
        // to a worker, where MainActor.assumeIsolated traps on the first
        // connection (found by a process-level probe, 3 Dec).
        while true { RunLoop.main.run() }
    }
    private static var kept: AppleKeeper?

    /// Asked to end from outside (a logout, or macOS clearing up after
    /// Search): the keeper says so and lets the helper go, rather than going
    /// without a word, which the next Search can't tell from a crash.
    private static func hearSignals() {
        signals = [SIGTERM, SIGHUP, SIGINT].map { number in
            // A handler, not SIG_IGN: ignoring would pass on to the helper.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { kept?.end("told to from outside (signal \(number))") } }
            source.resume()
            return source
        }
    }
    private static var signals: [DispatchSourceSignal] = []

    /// Which helper this is: a new one for every keeper, and a keeper lives
    /// exactly as long as its helper.
    let helperID = UUID().uuidString
    private let helper: AppleLink
    private let admits: (Int32) -> Bool
    private let folder: URL
    private let path: URL
    private let onEnd: () -> Void
    private var listener: Int32 = -1
    private var accepting: DispatchSourceRead?
    private var client: KeeperChannel?
    /// Set once Search has paired: the keeper then outlives Search going.
    private(set) var keeping = false
    /// How long a keeper waits for the Search that started it to connect,
    /// and for any Search once one goes before pairing.
    nonisolated static let waitsForSearch: TimeInterval = 120
    /// How long it waits for a Search before it is kept: once kept, it
    /// waits for as long as the pairing lasts.
    private let waits: TimeInterval
    private var away: DispatchSourceTimer?
    /// Whether it is waiting for a Search with a time limit (for tests).
    var waitsWithALimit: Bool { away != nil }
    /// Whether Search is still on the Mac, asked while Search is away: one
    /// moved to the Trash takes its keeper with it.
    private let installed: () -> Bool
    private var missing = 0
    /// The socket file as bound: one deleted or replaced since (a listen()
    /// elsewhere unlinks it) leaves no way to tell this keeper to stop, so
    /// it ends instead.
    private var bound: (dev: dev_t, ino: ino_t)?
    /// While Search is away the keeper does Search's keep-alive (#1122),
    /// or the helper may drop a session left quiet that long.
    private let nudgeEvery: TimeInterval
    private var nudging: DispatchSourceTimer?
    /// Given by the Search that paired, which keeps it with the pairing:
    /// how the next Search knows this keeper when its signature can't be
    /// checked, after an update deleted the program it runs.
    private var secret: SymmetricKey?
    private(set) var ended = false

    /// `onEnd`: by default the keeper exits once the helper and its group
    /// are gone, killed if still there after the time HostPipe gives them:
    /// at once for a helper stopped as it starts (idea 781), which the
    /// Search waiting for the keeper then sees gone at once, as before.
    init(helper: AppleLink, admits: @escaping (Int32) -> Bool, folder: URL = AppleKeeper.folder,
         socket: URL = AppleKeeper.socket, waitsForSearch: TimeInterval = AppleKeeper.waitsForSearch,
         nudgeEvery: TimeInterval = ApplePasswords.keepAliveEvery,
         installed: @escaping () -> Bool = { true },
         onEnd: @escaping () -> Void = { HostPipe.stopAll(within: HostPipe.killGrace); exit(0) }) {
        self.helper = helper
        self.admits = admits
        self.folder = folder
        self.path = socket
        self.waits = waitsForSearch
        self.nudgeEvery = nudgeEvery
        self.installed = installed
        self.onEnd = onEnd
    }

    func start() async -> Bool {
        guard let fd = AgentControl.listen(folder: folder, socket: path) else {
            Self.log.notice("Keeper: no socket to listen on")
            return false
        }
        listener = fd
        bound = Self.identity(of: path)
        helper.onMessage = { [weak self] in self?.fromHelper($0) }
        helper.onEnd = { [weak self] in self?.end("the helper ended") }
        do {
            try await helper.start()
        } catch {
            end("the helper wouldn't start")
            return false
        }
        // Ended while the helper was starting.
        guard !ended else { return false }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.accept() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        accepting = source
        Self.log.notice("Keeper: started")
        // The Search that started it may give up or go before it connects.
        waitForSearch()
        return true
    }

    private func accept() {
        let fd = Darwin.accept(listener, nil, nil)
        guard fd >= 0 else { return }
        // One Search at a time, and only Search.
        guard client == nil, UnixSocket.sameUser(fd), admits(fd) else {
            close(fd)
            Self.log.notice("Keeper: refused a connection")
            return
        }
        away?.cancel()
        away = nil
        nudging?.cancel()
        nudging = nil
        let channel = KeeperChannel(fd: fd)
        channel.onMessage = { [weak self] in self?.fromSearch($0) }
        channel.onEnd = { [weak self, weak channel] in
            guard let self, let channel, self.client === channel else { return }
            self.client = nil
            guard self.keeping else { return self.end("Search went, with nothing to keep") }
            Self.log.notice("Keeper: Search went, the pairing is kept for the next one")
            // Kept: no time limit, until the pairing is let go.
            self.nudgeWhileAway()
        }
        client = channel
        channel.start()
    }

    /// Ends unless a Search connects within `waits`. Wall clock: a Mac
    /// asleep meanwhile counts as time gone.
    private func waitForSearch() {
        away?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + waits)
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.end("Search didn't come back") } }
        timer.resume()
        away = timer
    }

    /// The same plain tab event Search sends: it carries nothing secret.
    /// And each time, whether Search is still on the Mac: missing twice in a
    /// row (not just mid-update), the keeper ends.
    private func nudgeWhileAway() {
        nudging?.cancel()
        missing = 0
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + nudgeEvery, repeating: nudgeEvery)
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.socketIsOurs() else { return self.end("socket gone") }
                self.missing = self.installed() ? 0 : self.missing + 1
                guard self.missing < 2 else { return self.end("Search isn't on the Mac any more") }
                do { try self.helper.send(AppleMessages.tabEvent(tab: 1)) } catch { self.end("the helper couldn't be written to") }
            }
        }
        timer.resume()
        nudging = timer
    }

    /// The file at `path`, never through a link: device and inode.
    nonisolated static func identity(of path: URL) -> (dev: dev_t, ino: ino_t)? {
        var info = stat()
        guard lstat(path.path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK else { return nil }
        return (info.st_dev, info.st_ino)
    }

    /// Whether the socket file is still the one this keeper bound.
    func socketIsOurs() -> Bool {
        guard let bound, let now = Self.identity(of: path) else { return false }
        return now.dev == bound.dev && now.ino == bound.ino
    }

    private func fromSearch(_ message: [String: Any]) {
        if let ask = message["keeper"] as? String {
            switch ask {
            case "hello":
                var answer = ["keeper": "hello", "helper": helperID]
                // Proof of the secret, over the asker's own fresh nonce.
                if let secret, let nonce = (message["nonce"] as? String).flatMap({ Data(base64Encoded: $0) }) {
                    answer["proof"] = Data(HMAC<SHA256>.authenticationCode(for: nonce, using: secret)).base64EncodedString()
                }
                client?.send(answer)
            case "keep":
                // The secret kept with the latest pairing: a Search picking
                // the pairing up gives the same one back, a new pairing a new one.
                if let given = (message["secret"] as? String).flatMap({ Data(base64Encoded: $0) }) {
                    secret = SymmetricKey(data: given)
                }
                keeping = true
            case "release":
                keeping = false
            case "stop": end("Search let go of the pairing")
            default: break
            }
            return
        }
        do { try helper.send(message) } catch { end("the helper couldn't be written to") }
    }

    private func fromHelper(_ message: [String: Any]) {
        client?.send(message)
        let command = message["cmd"] as? Int
        if command == AppleCommand.passwordsDisabled.rawValue || command == AppleCommand.reloginNeeded.rawValue {
            end("the helper said the pairing is over")
        }
    }

    func end(_ why: String) {
        guard !ended else { return }
        ended = true
        Self.log.notice("Keeper: ending, \(why, privacy: .public)")
        away?.cancel()
        nudging?.cancel()
        // The source's cancel handler closes the listener.
        if let accepting { accepting.cancel() } else if listener >= 0 { close(listener) }
        accepting = nil
        // Only its own socket: one put there since is another keeper's.
        if listener >= 0, socketIsOurs() { unlink(path.path) }
        listener = -1
        client?.close()
        client = nil
        helper.onEnd = nil
        try? helper.send(AppleMessages.end())
        helper.stop()
        onEnd()
    }
}

/// Search's side: the helper, through the keeper. Started when you choose
/// Connect, or found still running when Search starts.
@available(macOS 15.4, *)
final class KeeperLink: AppleLink {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    /// Which helper the keeper holds, once said hello to.
    private(set) var helperID = ""
    private let path: URL
    private let launch: (() throws -> () -> Bool)?
    private let admits: (Int32) -> Bool
    private var channel: KeeperChannel?
    private var waiting: [CheckedContinuation<String?, Never>] = []
    /// Sent with hello, fresh each time, and what the keeper proved over it.
    private let nonce = Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) })
    private var proof: Data?
    /// The keeper closed the connection (it turned this Search away, or
    /// ended): nothing more will be said on it.
    private var closed = false

    /// `launch`: how to start a keeper when none answers, saying whether it
    /// still runs; nil to only find one already running.
    init(socket: URL = AppleKeeper.socket, admits: @escaping (Int32) -> Bool = Signature.isSearch,
         launch: (() throws -> () -> Bool)?) {
        self.path = socket
        self.admits = admits
        self.launch = launch
    }

    /// A keeper started from this very program: it goes on when Search
    /// quits, in a session of its own (see KeeperProcess).
    static func launcher(program: URL? = nil) -> () throws -> () -> Bool {
        {
            guard let me = Bundle.main.executableURL else { throw ApplePasswordsError.gone }
            let process = try KeeperProcess(me, [AppleKeeper.flag] + (program.map { [$0.path] } ?? []))
            return { process.isRunning }
        }
    }

    /// Waited for without holding up the main thread: a keeper being
    /// started, or one asked to end.
    private static func pause() async { try? await Task.sleep(nanoseconds: 50_000_000) }

    func start() async throws {
        var fd = UnixSocket.connect(path)
        // Starting a pairing, a keeper Search can't vouch for is asked to
        // end and a new one started: most likely one an update left running
        // whose pairing was given up. Nothing secret is said to it.
        if let found = fd, launch != nil, !admits(found) {
            let stale = KeeperChannel(fd: found)
            stale.send(["keeper": "stop"])
            stale.close()
            fd = nil
            let until = Date().addingTimeInterval(3)
            while FileManager.default.fileExists(atPath: path.path), Date() < until { await Self.pause() }
            guard !FileManager.default.fileExists(atPath: path.path) else { throw ApplePasswordsError.notTheHelper }
        }
        if fd == nil, let launch {
            let running = try launch()
            let until = Date().addingTimeInterval(5)
            // A keeper that ends at once (its helper refused, idea 781) is
            // gone at once too, as the helper was.
            while fd == nil, Date() < until, running() {
                await Self.pause()
                fd = UnixSocket.connect(path)
            }
        }
        guard let fd else { throw ApplePasswordsError.gone }
        // One started here is checked by its signature. One found running is
        // known by its proof instead (proves): the program it runs may be
        // one an update has since deleted.
        guard launch == nil || admits(fd) else {
            Darwin.close(fd)
            throw ApplePasswordsError.notTheHelper
        }
        let channel = KeeperChannel(fd: fd)
        channel.onMessage = { [weak self] message in
            guard let self else { return }
            // The keeper's answer to hello: which helper it holds.
            if message["keeper"] as? String == "hello" {
                self.helperID = message["helper"] as? String ?? ""
                self.proof = (message["proof"] as? String).flatMap { Data(base64Encoded: $0) }
                MainActor.assumeIsolated { self.said() }
                return
            }
            self.onMessage?(message)
        }
        channel.onEnd = { [weak self] in
            self?.closed = true
            MainActor.assumeIsolated { self?.said() }
            self?.onEnd?()
        }
        self.channel = channel
        channel.start()
        channel.send(["keeper": "hello", "nonce": nonce.base64EncodedString()])
    }

    /// Which helper the keeper holds, once it says; nil if it doesn't say
    /// within `seconds`, or goes.
    @MainActor
    func identified(within seconds: TimeInterval = 3) async -> String? {
        if !helperID.isEmpty { return helperID }
        // Closed before this was asked: no answer is coming, so none is
        // waited for (a keeper turning a Search away cost the pick-up its
        // whole wait).
        guard channel != nil, !closed else { return nil }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                MainActor.assumeIsolated { self?.said() }
            }
        }
    }

    @MainActor
    private func said() {
        let id = helperID.isEmpty ? nil : helperID
        let all = waiting
        waiting = []
        all.forEach { $0.resume(returning: id) }
    }

    /// Whether the keeper proved it holds `secret`, given it by the Search
    /// that paired.
    func proves(_ secret: Data) -> Bool {
        guard let proof else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: nonce, using: SymmetricKey(data: secret))
    }

    func send(_ message: [String: Any]) throws {
        guard let channel, channel.send(message) else { throw ApplePasswordsError.gone }
    }

    /// Paired: the keeper outlives Search from now on, until let go, and
    /// knows `secret` when given.
    func keep(_ secret: Data?) {
        var message: [String: Any] = ["keeper": "keep"]
        if let secret { message["secret"] = secret.base64EncodedString() }
        channel?.send(message)
    }

    /// Stay connected switched off while paired: the keeper ends with this
    /// Search.
    func release() {
        channel?.send(["keeper": "release"])
    }

    /// Search quitting with the pairing kept: the keeper and its helper go
    /// on until the pairing is let go.
    func detach() {
        channel?.send(["keeper": "keep"])
        channel?.onEnd = nil
        channel?.close()
        channel = nil
    }

    /// This connection closed, nothing said: the keeper goes on, free for
    /// the next Search's connection.
    func close() {
        channel?.onEnd = nil
        channel?.close()
        channel = nil
    }

    /// The keeper ends, and the helper with it.
    func stop() {
        channel?.onEnd = nil
        channel?.send(["keeper": "stop"])
        channel?.close()
        channel = nil
    }
}

/// A link to a helper held by the keeper, which can outlive Search.
protocol KeptLink: AppleLink {
    /// Which helper the keeper holds: a kept pairing is good only with it.
    var helperID: String { get }
    /// The same, waited for: nil if the keeper doesn't say in time.
    @MainActor func identified(within seconds: TimeInterval) async -> String?
    /// Whether the keeper proved it holds the secret kept with the pairing.
    func proves(_ secret: Data) -> Bool
    /// Paired: the keeper outlives Search from now on, until let go, and
    /// is given the secret it will prove to the next one (nil: the one it
    /// has).
    func keep(_ secret: Data?)
    /// The keeper no longer outlives this Search.
    func release()
    /// Search quitting: the keeper and its helper go on without it.
    func detach()
    /// This connection closed, nothing said: the keeper goes on.
    func close()
}

@available(macOS 15.4, *)
extension KeeperLink: KeptLink {}

/// A pairing kept for the next Search: which helper, the session's name and
/// its secret, and the keeper's.
struct KeptPairing: Codable, Equatable {
    let helper: String
    let tid: String
    let base64: Bool
    let secret: Data
    let fillsCodes: Bool
    /// What the keeper was given, and proves it holds.
    let keeper: Data
}

protocol PairingStore: AnyObject {
    func load() -> KeptPairing?
    /// Whether it was kept: a copy built without Search's profile has no
    /// keychain to keep it in, and pairs at every launch as before.
    func save(_ pairing: KeptPairing) -> Bool
    func clear()
}

/// In the keychain's data protection half, under Search's own access group:
/// only apps signed as Search with its profile can read it.
final class KeychainPairings: PairingStore {
    static let shared = KeychainPairings()
    private let service = "com.officecommun.search.apple-passwords-pairing"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "pairing"]
    }

    /// A test world keeps it in a file of its own: a build without the
    /// profile has no keychain to keep it in, and a test never touches the
    /// keychain of whoever runs it.
    private var file: URL? {
        Store.world == nil ? nil : Store.file("AppleKeeper").appendingPathComponent("pairing.json")
    }

    func load() -> KeptPairing? {
        let data: Data?
        if let file {
            data = try? Data(contentsOf: file)
        } else {
            var asked = query
            asked[kSecReturnData as String] = true
            var found: CFTypeRef?
            data = SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
        }
        return data.flatMap { try? JSONDecoder().decode(KeptPairing.self, from: $0) }
    }

    func save(_ pairing: KeptPairing) -> Bool {
        guard let data = try? JSONEncoder().encode(pairing) else { return false }
        clear()
        if let file {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            return FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        }
        var item = query
        item[kSecValueData as String] = data
        // This Mac only, never in a backup or iCloud: the helper it goes
        // with is this Mac's, and ends with a restart anyway.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess {
            ApplePasswords.log.notice("The pairing wasn't kept for the next launch (keychain status \(status, privacy: .public))")
        }
        return status == errSecSuccess
    }

    func clear() {
        if let file { try? FileManager.default.removeItem(at: file); return }
        SecItemDelete(query as CFDictionary)
    }
}

/// Chrome's framing (four bytes of length, then JSON) over a socket, read on
/// the main queue.
@available(macOS 15.4, *)
final class KeeperChannel {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    private let fd: Int32
    private var buffer = Data()
    private var reading: DispatchSourceRead?
    private var closed = false

    init(fd: Int32) {
        // Quiet already: made by UnixSocket.connect, or handed over by a
        // listener of AgentControl.listen's.
        self.fd = fd
    }

    func start() {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in self?.read() }
        source.setCancelHandler { [fd] in Darwin.close(fd) }
        source.resume()
        reading = source
    }

    private func read() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let got = recv(fd, &chunk, chunk.count, 0)
            if got > 0 { buffer.append(contentsOf: chunk[0..<got]); continue }
            if got < 0, errno == EAGAIN || errno == EINTR { break }
            deliver()
            gone()
            return
        }
        deliver()
    }

    private func deliver() {
        while let messages = Self.take(&buffer), let first = messages.first {
            onMessage?(first)
            if closed { return }
        }
        if buffer.count > 4 + HostPipe.frameCap { gone() }
    }

    /// The first whole message at the front of `buffer`, taken out of it.
    private static func take(_ buffer: inout Data) -> [[String: Any]]? {
        guard buffer.count >= 4 else { return nil }
        let length = Int(buffer.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian })
        guard length <= HostPipe.frameCap, buffer.count >= 4 + length else { return nil }
        let body = buffer.subdata(in: 4..<(4 + length))
        buffer.removeSubrange(0..<(4 + length))
        let message = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        return [message ?? [:]]
    }

    @discardableResult
    func send(_ message: [String: Any]) -> Bool {
        guard !closed, let json = try? JSONSerialization.data(withJSONObject: message), json.count <= HostPipe.frameCap
        else { return false }
        var length = UInt32(json.count).littleEndian
        var frame = Data(bytes: &length, count: 4)
        frame.append(json)
        return frame.withUnsafeBytes { raw -> Bool in
            var sent = 0
            // A peer that reads nothing for this long is taken as gone.
            var stalled = 0
            while sent < raw.count {
                let wrote = Darwin.send(fd, raw.baseAddress! + sent, raw.count - sent, 0)
                if wrote > 0 { sent += wrote; continue }
                if wrote < 0, errno == EINTR { continue }
                if wrote < 0, errno == EAGAIN {
                    var ready = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    if poll(&ready, 1, 1000) == 0 { stalled += 1 }
                    if stalled < 5 { continue }
                }
                return false
            }
            return true
        }
    }

    private func gone() {
        guard !closed else { return }
        close()
        onEnd?()
    }

    func close() {
        guard !closed else { return }
        closed = true
        // Once reading, the source's cancel handler closes it.
        if let reading { reading.cancel() } else { Darwin.close(fd) }
        reading = nil
    }
}

/// Whether the process at the other end of a socket is signed as this one is:
/// Search itself, this build of it or any other the same signature admits.
enum Signature {
    private static let mine: String? = {
        var me: SecCode?
        var file: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &file) == errSecSuccess, let file,
              SecCodeCopyDesignatedRequirement(file, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text
        else { return nil }
        return text as String
    }()

    /// Read now rather than at the first connection.
    static func settle() { _ = mine }

    static func isSearch(_ fd: Int32) -> Bool {
        guard let mine, let token = AgentIdentity.token(of: fd), let code = AgentIdentity.code(token: token) else { return false }
        return AgentIdentity.passes(code, mine)
    }
}

/// A child in a session of its own (setsid), as a program going to the
/// background makes one: Foundation's Process gives it a process group of its
/// own but leaves it in Search's session, within reach of whatever is sent to
/// that session as Search goes. It gets Search's environment, nothing on its
/// standard input and outputs, and none of Search's open files.
final class KeeperProcess: @unchecked Sendable {
    let pid: pid_t
    private let lock = NSLock()
    private var gone = false
    private var exit: DispatchSourceProcess?

    init(_ program: URL, _ arguments: [String]) throws {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        // No signal held back or ignored because Search does.
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT
                                                    | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var argv: [UnsafeMutablePointer<CChar>?] = ([program.path] + arguments).map { strdup($0) } + [nil]
        var environment: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment
            .map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + environment).forEach { free($0) } }
        var child: pid_t = 0
        guard posix_spawn(&child, program.path, &actions, &attributes, &argv, &environment) == 0 else {
            throw ApplePasswordsError.gone
        }
        pid = child
        // Reaped as it ends, so none is left a zombie while Search runs on.
        let source = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: .global())
        // Told once, and a moment before the child can be collected: waited
        // for there, or it could stay uncollected.
        source.setEventHandler { [self] in collect(0) }
        lock.withLock { exit = source }
        source.resume()
        // Gone before it was watched.
        _ = isRunning
    }

    /// Whether it still runs; its end is collected on the way.
    var isRunning: Bool { !collect(WNOHANG) }

    /// Whether it has ended and been collected. Never asked about again once
    /// it has: its number may be another process's by then.
    @discardableResult
    private func collect(_ how: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !gone else { return true }
        var status: Int32 = 0
        var got: pid_t
        repeat { got = waitpid(pid, &status, how) } while got < 0 && errno == EINTR
        if got == 0 { return false }
        gone = true
        exit?.cancel()
        exit = nil
        return true
    }
}

/// A Unix socket in a folder of this user's.
enum UnixSocket {
    /// Why nobody answers at `path`, for the log. A keeper that ends takes its
    /// socket with it: one left there with nobody listening is a keeper
    /// killed, or one that crashed.
    @available(macOS 15.4, *)
    static func silence(_ path: URL) -> String {
        guard AppleKeeper.identity(of: path) != nil else { return "no keeper runs, and it took its socket with it: it ended by itself" }
        if let fd = connect(path) {
            Darwin.close(fd)
            return "a keeper answers only now"
        }
        return "no keeper runs, but its socket is still there: it was killed, or crashed"
    }

    static func sameUser(_ fd: Int32) -> Bool {
        var uid = uid_t(0), gid = gid_t(0)
        return getpeereid(fd, &uid, &gid) == 0 && uid == getuid()
    }

    /// Connected, or nil when nothing listens there. Blocking.
    static func connect(_ path: URL) -> Int32? {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        // Before it connects: a keeper that refuses hangs up at once, and
        // macOS won't take it after that (AgentControl.keepQuiet).
        AgentControl.keepQuiet(fd)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.path.utf8.count < room else { Darwin.close(fd); return nil }
        withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: room) { _ = strlcpy($0, path.path, room) }
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let done = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, size) }
        }
        guard done == 0, sameUser(fd) else { Darwin.close(fd); return nil }
        return fd
    }
}
