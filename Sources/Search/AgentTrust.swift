import Foundation
import OSLog
import Security
import CommonCrypto

// "Always allow": an agent remembered, so its question isn't asked again.
//
// What is remembered is never the name a client gives itself, which is its
// own word. It is the program that started the client — Claude Code's
// `claude`, which runs ./search-mcp under Python — as its code signature
// says: the designated requirement macOS checks it against (for `claude`,
// its identifier and Anthropic's Developer ID team), with the name the
// client gave beside it. Python itself is never enough: anything can run it.
//
// How the program is found: the client's audit token, from the socket
// (LOCAL_PEERTOKEN), names the very process that connected, never a pid
// some other process has since been given. Its parent is looked up by pid,
// which has no token to be had; the chain is read again once the parent's
// signature has been checked: the client still alive by its token, its
// parent the same pid, started at the same moment. A parent that died
// leaves its children to launchd, so a pid given to someone else no longer
// reads as the parent.
//
// Offered only for a parent on a short list of agents' own programs, each
// signed by its maker's team (AgentLauncher.allowed: Claude Code's
// `claude`) — never a terminal, an editor, an interpreter or a shell, which
// run whatever they are given. Checked again on every connection: the
// parent must pass the requirement remembered, and the client give the same
// name; anything else and the question is asked. Stop suspends it (asked
// again until you tick "Always allow" again), and it runs out by itself 30
// days after it was granted or 7 days after it was last used. It never
// carries "Let it see my open tabs": let in without asking, an agent sees
// only its own tabs.
//
// Kept in the keychain's data protection half, under Search's own access
// group, as the switch's mark is (SwitchMark): only an app signed as Search
// with its profile reads or writes it, so another program writing the
// defaults, or a file, adds nobody. A copy of Search built without the
// profile has nowhere safe to keep it, and doesn't offer it. Turning the
// setting off — or on — forgets everyone.
//
// Even remembered, it is the same connection: Stop shows for
// as long as it is there ("allowed automatically"), it works in tabs of its
// own, and every limit in AgentControl holds.

/// The program that started an agent's client, as its code signature says.
struct AgentLauncher: Equatable {
    /// Its executable, as it ran.
    var path = ""
    var identifier = ""
    var team = ""
    /// Who signed it, from its certificate: "Developer ID Application: Anthropic PBC (Q6L2SF6YDW)".
    var signer = ""
    /// Its designated requirement, as text.
    var requirement = ""
    var adhoc = false
    var signed = false
    /// Why it can't be remembered, or nil when it can (AgentLauncher.refusal).
    var unrememberable: String?

    var name: String { (path as NSString).lastPathComponent }

    /// The signer as a person would say it: "Anthropic PBC".
    var who: String {
        var text = signer
        for prefix in ["Developer ID Application: ", "Apple Development: ", "Apple Distribution: ", "Mac Developer: "]
        where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if let open = text.range(of: " (", options: .backwards), text.hasSuffix(")") { text = String(text[..<open.lowerBound]) }
        return text.isEmpty ? team : text
    }

    /// The only programs an agent can be remembered as started by: their
    /// signing identifier, and the team that must have signed it. Not a list
    /// of what to keep out — terminals, editors, Electron helpers, tmux,
    /// interpreters and shells all run anything they are given — but of what
    /// to let in: agents' own command-line programs, each signed by its
    /// maker. Codex's CLI isn't here: it ships unsigned through npm and
    /// Homebrew, so there is no signature to remember it by.
    static let allowed: [String: String] = [
        "com.anthropic.claude-code": "Q6L2SF6YDW",
    ]

    /// What each of them is checked against, and what is remembered: written
    /// here, never the program's own designated requirement, which is the
    /// program's word. Claude Code's: its identifier, a Developer ID
    /// certificate from Apple, Anthropic's team.
    static let requirements: [String: String] = [
        "com.anthropic.claude-code": #"identifier "com.anthropic.claude-code" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "Q6L2SF6YDW""#,
    ]

    /// The requirement this launcher is remembered by: the allowlist's own
    /// for its identifier, once it has passed it (AgentIdentity.describe).
    var allowlisted: String? { unrememberable == nil ? Self.requirements[identifier] : nil }

    /// Why a launcher can't be remembered, or nil when it can.
    static func refusal(signed: Bool, adhoc: Bool, team: String, identifier: String, path: String) -> String? {
        let name = (path as NSString).lastPathComponent
        let called = name.isEmpty ? "the program that started it" : name
        guard signed else { return "\(called), which started it, isn't signed" }
        guard !adhoc, !team.isEmpty else { return "\(called), which started it, isn't signed by a named developer" }
        guard let expected = allowed[identifier], expected == team else {
            return "it was started by \(called), which isn't an agent's own program Search knows"
        }
        return nil
    }
}

// MARK: - the signature

enum AgentIdentity {
    static let log = Logger(subsystem: "com.officecommun.search", category: "Agent")

    /// The audit token of the process at the other end of a Unix socket: the
    /// process that connected, as the kernel knows it (pid and its version).
    static func token(of fd: Int32) -> audit_token_t? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        // SOL_LOCAL, LOCAL_PEERTOKEN.
        guard getsockopt(fd, 0, 0x006, &token, &size) == 0, size == socklen_t(MemoryLayout<audit_token_t>.size) else { return nil }
        return token
    }

    static func pid(_ token: audit_token_t) -> pid_t { pid_t(bitPattern: token.val.5) }

    /// A running process's code: by its audit token, or by pid.
    static func code(token: audit_token_t) -> SecCode? {
        var token = token
        let data = Data(bytes: &token, count: MemoryLayout<audit_token_t>.size)
        return guest([kSecGuestAttributeAudit: data])
    }

    static func code(pid: pid_t) -> SecCode? { guest([kSecGuestAttributePid: NSNumber(value: pid)]) }

    private static func guest(_ attributes: [CFString: Any]) -> SecCode? {
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code) == errSecSuccess else { return nil }
        return code
    }

    /// A process's parent and the moment it started.
    static func process(_ pid: pid_t) -> (parent: pid_t, started: timeval)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        return (info.kp_eproc.e_ppid, info.kp_proc.p_starttime)
    }

    /// Whether running code passes a requirement written as text: its
    /// signature valid now, in the kernel's eyes and on disk, and the
    /// requirement met.
    static func passes(_ code: SecCode, _ requirement: String) -> Bool {
        var made: SecRequirement?
        guard !requirement.isEmpty, SecRequirementCreateWithString(requirement as CFString, [], &made) == errSecSuccess,
              let made else { return false }
        return SecCodeCheckValidity(code, [], made) == errSecSuccess
    }

    /// What a running process's signature says.
    static func describe(_ code: SecCode) -> AgentLauncher {
        var out = AgentLauncher()
        out.signed = SecCodeCheckValidity(code, [], nil) == errSecSuccess
        var staticCode: SecStaticCode?
        if SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode {
            var path: CFURL?
            if SecCodeCopyPath(staticCode, [], &path) == errSecSuccess, let path { out.path = (path as URL).path }
            var info: CFDictionary?
            if SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
               let info = info as? [String: Any] {
                out.identifier = info[kSecCodeInfoIdentifier as String] as? String ?? ""
                out.team = info[kSecCodeInfoTeamIdentifier as String] as? String ?? ""
                let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
                out.adhoc = flags & SecCodeSignatureFlags.adhoc.rawValue != 0
                if let leaf = (info[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first {
                    out.signer = SecCertificateCopySubjectSummary(leaf) as String? ?? ""
                }
            }
            var requirement: SecRequirement?
            var text: CFString?
            if SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement,
               SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text {
                out.requirement = text as String
            }
        }
        if out.requirement.isEmpty { out.signed = false }
        out.unrememberable = AgentLauncher.refusal(signed: out.signed, adhoc: out.adhoc, team: out.team,
                                                   identifier: out.identifier, path: out.path)
        // What it says it is, checked against what Search says that is.
        if out.unrememberable == nil,
           !(AgentLauncher.requirements[out.identifier].map { passes(code, $0) } ?? false) {
            out.unrememberable = "\(out.name), which started it, isn't signed as \(out.identifier) must be"
        }
        return out
    }

    /// The program that started the client at the other end of `token`, and
    /// which of `requirements` it passes — or nil when the chain can't be
    /// read, or changed while it was being read. Slow (the signature is
    /// checked on disk): never on the main thread.
    static func examine(_ token: audit_token_t, against requirements: [String]) -> (launcher: AgentLauncher, passed: Set<String>)? {
        let peer = pid(token)
        // The client by its token: alive, and the very process that connected.
        guard peer > 0, code(token: token) != nil, let before = process(peer), before.parent > 1,
              let parentBefore = process(before.parent), let parent = code(pid: before.parent) else { return nil }
        let launcher = describe(parent)
        let passed = Set(requirements.filter { passes(parent, $0) })
        // The same chain afterwards: the client still the one that
        // connected, its parent the same pid, started at the same moment.
        guard code(token: token) != nil, let after = process(peer), after.parent == before.parent,
              let parentAfter = process(before.parent),
              parentAfter.started.tv_sec == parentBefore.started.tv_sec,
              parentAfter.started.tv_usec == parentBefore.started.tv_usec else {
            log.notice("the program that started an agent changed while it was being checked")
            return nil
        }
        return (launcher, passed)
    }
}

// MARK: - what is remembered

/// One agent you said to always allow.
struct RememberedAgent: Codable, Equatable, Identifiable {
    /// The name it gave itself, as shown ("Claude Code").
    var client: String
    /// The designated requirement the program that started it passed.
    var requirement: String
    var team: String
    var identifier: String
    /// "Anthropic PBC".
    var signer: String
    /// Where that program was, the last time: shown, not checked — an update
    /// moves it (~/.local/share/claude/versions/<version>).
    var path: String
    var added: Date
    var used: Date
    /// Stopped: asked again, until you tick "Always allow" for it
    /// again in the question.
    var suspended: Bool?
    /// Put there by the bench in a probe's world (`agents trust`), for a
    /// program that couldn't otherwise be remembered. Never honoured outside
    /// a test run.
    var simulated: Bool?

    var id: String { client + "\n" + requirement }

    /// Remembered for this long after it was granted…
    static let lasts: TimeInterval = 30 * 86_400
    /// …and for this long after it was last let in, whichever ends first.
    static let idleLasts: TimeInterval = 7 * 86_400

    /// When it is forgotten by itself.
    var expires: Date { min(added.addingTimeInterval(Self.lasts), used.addingTimeInterval(Self.idleLasts)) }
    func expired(at now: Date) -> Bool { now >= expires }
}

/// Where the remembered agents are kept.
protocol AgentVault {
    /// There is somewhere safe to keep them.
    var usable: Bool { get }
    func read() -> Data?
    @discardableResult func write(_ data: Data) -> Bool
    @discardableResult func erase() -> Bool
}

/// The keychain's data protection half, under Search's own access group: what
/// SwitchMark keeps the switch's mark in.
struct KeychainVault: AgentVault {
    let service: String
    let account: String

    /// Search's own access group, named outright: the application identifier
    /// this copy is signed with (TEAM.com.officecommun.search), from its own
    /// entitlements. A copy without one has no group, and nowhere to keep this.
    static let group: String? = {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil)
        else { return nil }
        return value as? String
    }()

    static let agents = KeychainVault(service: "com.officecommun.search.agents.trusted",
                                      account: Store.world.map { "trusted (\($0))" } ?? "trusted")

    private var query: [String: Any] {
        var out: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecUseDataProtectionKeychain as String: true,
                                  kSecAttrService as String: service,
                                  kSecAttrAccount as String: account]
        if let group = Self.group { out[kSecAttrAccessGroup as String] = group }
        return out
    }

    /// A copy built without Search's profile has no access group: no.
    var usable: Bool {
        guard Self.group != nil else { return false }
        var asked = query
        asked[kSecReturnAttributes as String] = true
        let status = SecItemCopyMatching(asked as CFDictionary, nil)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    func read() -> Data? {
        var asked = query
        asked[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    func write(_ data: Data) -> Bool {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Nothing left to keep: an empty vault. A copy with no access group
    /// has no durable store to empty — that reads as empty, not as a reset
    /// that failed, so the switch can still be turned on over nothing.
    /// An entitled vault that refuses the delete is a real failure.
    @discardableResult func erase() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement
    }
}

/// For the tests: somewhere in memory.
final class MemoryVault: AgentVault {
    var data: Data?
    var usable = true
    /// Every write fails, as a keychain might.
    var refuses = false
    init(_ data: Data? = nil) { self.data = data }
    func read() -> Data? { usable ? data : nil }
    func write(_ data: Data) -> Bool {
        guard usable, !refuses else { return false }
        self.data = data
        return true
    }
    /// Mirrors the keychain: a vault with no store to keep anything in is
    /// empty, not a reset that failed; one that refuses the delete is.
    @discardableResult func erase() -> Bool {
        guard !refuses else { return false }
        data = nil
        return true
    }
}

@MainActor
final class AgentTrust: ObservableObject {
    static let shared = AgentTrust(vault: KeychainVault.agents)

    @Published private(set) var remembered: [RememberedAgent] = []
    private let vault: AgentVault
    /// Whether this copy can keep anyone, asked once.
    let usable: Bool

    init(vault: AgentVault, now: Date = Date()) {
        self.vault = vault
        usable = vault.usable
        if usable, let data = vault.read(),
           let found = try? JSONDecoder().decode([RememberedAgent].self, from: data) {
            remembered = found
            // What has run out is forgotten for good.
            if found.contains(where: { $0.expired(at: now) }) { _ = save(found.filter { !$0.expired(at: now) }) }
        }
    }

    /// Remembered as allowed, from now on: the client by its name, the
    /// program that started it by its signature. Only a launcher that can be.
    @discardableResult
    func remember(client: String, launcher: AgentLauncher, now: Date = Date()) -> Bool {
        guard usable, let requirement = launcher.allowlisted else { return false }
        let entry = RememberedAgent(client: client, requirement: requirement, team: launcher.team,
                                    identifier: launcher.identifier, signer: launcher.who, path: launcher.path,
                                    added: now, used: now)
        return keep(entry)
    }

    /// Stopped: asked again from now on, until you tick "Always allow" for
    /// it again in the question. Every entry under the name it gave, and the
    /// one that let it in if another. Fails closed: if the keychain won't
    /// take it, it holds here until Search quits.
    func suspend(client: String, also id: RememberedAgent.ID? = nil) {
        let next = remembered.map { entry in
            var entry = entry
            if entry.client == client || entry.id == id { entry.suspended = true }
            return entry
        }
        guard next != remembered else { return }
        if !save(next) {
            remembered = next
            AgentIdentity.log.error("a stopped agent's suspension couldn't be kept in the keychain; it holds until Search quits")
        }
    }

    /// "Always allow" ticked again in the question: what was suspended
    /// under that name is let in again next time.
    func resume(client: String) {
        guard remembered.contains(where: { $0.client == client && $0.suspended == true }) else { return }
        _ = save(remembered.map { entry in
            var entry = entry
            if entry.client == client { entry.suspended = nil }
            return entry
        })
    }

    /// The bench's, in a probe's world only: a requirement remembered for a
    /// launcher that couldn't otherwise be — a test harness's own.
    @discardableResult
    func rememberSimulated(client: String, requirement: String, added: Date = Date()) -> Bool {
        guard Store.testing, usable else { return false }
        return keep(RememberedAgent(client: client, requirement: requirement, team: "TESTTEAM", identifier: "probe",
                                    signer: "a probe", path: "", added: added, used: added, simulated: true))
    }

    private func keep(_ entry: RememberedAgent) -> Bool {
        var next = remembered.filter { $0.id != entry.id }
        next.append(entry)
        return save(next)
    }

    /// Asked again from now on.
    func forget(_ id: RememberedAgent.ID) {
        _ = save(remembered.filter { $0.id != id })
    }

    /// Asked again from now on. The durable reset happens first, and the
    /// in-memory state is cleared only when it lands — a failed reset
    /// leaves the entries usable, in here and across a relaunch, rather
    /// than silently half-clearing them.
    @discardableResult func forgetAll() -> Bool {
        guard vault.erase() else { return false }
        remembered = []
        return true
    }

    /// Last let in now.
    func used(_ entry: RememberedAgent, now: Date = Date()) {
        guard let index = remembered.firstIndex(where: { $0.id == entry.id }) else { return }
        var next = remembered
        next[index].used = now
        next[index].path = entry.path
        _ = save(next)
    }

    private func save(_ next: [RememberedAgent]) -> Bool {
        guard usable, let data = try? JSONEncoder().encode(next) else { return false }
        if next.isEmpty {
            vault.erase()
        } else if !vault.write(data) {
            return false
        }
        remembered = next
        return true
    }

    /// The requirements to check a client by, before it is let in: those
    /// remembered under the name it gave.
    func requirements(for client: String, now: Date = Date()) -> [String] {
        remembered.filter { $0.client == client && $0.suspended != true && !$0.expired(at: now) }.map(\.requirement)
    }

    /// The entry that lets a connection in without asking, if one does: the
    /// same name, and the program that started it passing that entry's
    /// requirement (`passed`, from AgentIdentity.examine) and still one that
    /// could be remembered. Nothing read, nothing let in.
    static func match(client: String, launcher: AgentLauncher?, passed: Set<String>,
                      among remembered: [RememberedAgent], testing: Bool = Store.testing, now: Date = Date()) -> RememberedAgent? {
        guard let launcher else { return nil }
        return remembered.first { entry in
            guard entry.client == client, passed.contains(entry.requirement),
                  entry.suspended != true, !entry.expired(at: now) else { return false }
            if entry.simulated == true { return testing }
            return launcher.unrememberable == nil
        }
    }
}

// MARK: - remembered access (opt-in, named connectors)

/// One connector enrolled for remembered access: a named local connector
/// authenticated by a credential generated and stored in the keychain.
///
/// Unlike RememberedAgent (which trusts the program that launched the
/// client by code signature), this trusts a secret the connector presents
/// at hello. Each connector has its own credential; knowing one never
/// grants access under another's name.
///
/// Enrollment requires the developer switch to be on and a human
/// confirmation (the Settings UI or the bench's `agents trust` command).
/// The credential is generated by `SecRandomCopyBytes` (system secure
/// randomness) and stored in the keychain (system secure storage). There
/// is no fallback to file storage when the keychain is unavailable: if
/// `usable` is false, enrollment fails and remembered access is off.
struct RememberedCredential: Codable, Equatable, Identifiable {
    /// The connector's name, as given at enrollment.
    var name: String
    /// Hex-encoded SHA-256 of the credential (32 bytes = 64 hex chars).
    /// The raw credential is never stored; only its digest.
    var digest: String
    /// When it was enrolled.
    var added: Date
    /// When it was last successfully used.
    var used: Date
    /// Revoked: will not match, even with the right credential.
    var revoked: Bool?
    /// The profile the grant was made in — the profile whose window was in
    /// front at enrollment. The remembered connection admits only in this
    /// profile; nil means no window was open, so nothing is bound and the
    /// grant is not honoured (profile-scoped acceptance stays blocked).
    var profileID: UUID?
    /// Put there by the bench in a probe's world. Never honoured outside
    /// a test run.
    var simulated: Bool?

    var id: String { name }

    /// Remembered for this long after it was enrolled…
    static let lasts: TimeInterval = 30 * 86_400
    /// …and for this long after it was last used, whichever ends first.
    static let idleLasts: TimeInterval = 7 * 86_400

    /// When it is forgotten by itself.
    var expires: Date { min(added.addingTimeInterval(Self.lasts), used.addingTimeInterval(Self.idleLasts)) }
    func expired(at now: Date) -> Bool { now >= expires }
}

/// Where the remembered credentials are kept.
protocol CredentialVault {
    /// There is somewhere safe to keep them.
    var usable: Bool { get }
    func read() -> Data?
    @discardableResult func write(_ data: Data) -> Bool
    @discardableResult func erase() -> Bool
}

/// The keychain's data protection half, under Search's own access group.
struct KeychainCredentialVault: CredentialVault {
    let service: String
    let account: String

    static let group: String? = KeychainVault.group

    static let credentials = KeychainCredentialVault(
        service: "com.officecommun.search.credentials",
        account: Store.world.map { "credentials (\($0))" } ?? "credentials"
    )

    private var query: [String: Any] {
        var out: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                  kSecUseDataProtectionKeychain as String: true,
                                  kSecAttrService as String: service,
                                  kSecAttrAccount as String: account]
        if let group = Self.group { out[kSecAttrAccessGroup as String] = group }
        return out
    }

    var usable: Bool {
        guard Self.group != nil else { return false }
        var asked = query
        asked[kSecReturnAttributes as String] = true
        let status = SecItemCopyMatching(asked as CFDictionary, nil)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    func read() -> Data? {
        var asked = query
        asked[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    func write(_ data: Data) -> Bool {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Nothing left to keep: an empty vault. A copy with no access group
    /// has no durable store to empty — that reads as empty, not as a reset
    /// that failed, so the switch can still be turned on over nothing.
    /// An entitled vault that refuses the delete is a real failure.
    @discardableResult func erase() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement
    }
}

/// For the tests: somewhere in memory.
final class MemoryCredentialVault: CredentialVault {
    var data: Data?
    var usable = true
    /// Every write fails, as a keychain might.
    var refuses = false
    init(_ data: Data? = nil) { self.data = data }
    func read() -> Data? { usable ? data : nil }
    func write(_ data: Data) -> Bool {
        guard usable, !refuses else { return false }
        self.data = data
        return true
    }
    /// Mirrors the keychain: a vault with no store to keep anything in is
    /// empty, not a reset that failed; one that refuses the delete is.
    @discardableResult func erase() -> Bool {
        guard !refuses else { return false }
        data = nil
        return true
    }
}

/// What came of an enrollment: the credential, or the one thing wrong.
///
/// Every failure names itself. A bare "it failed" leaves the person
/// guessing between a name to change, a window to open and a keychain
/// that will not take the write.
enum Enrollment {
    /// The credential, shown once and never again.
    case enrolled(String)
    /// No name, or nothing but whitespace in it.
    case noName
    /// A connector by that name is already enrolled.
    case alreadyEnrolled(String)
    /// No window in front, so there is no profile to bind the grant to.
    case noProfile
    /// Nowhere to keep it: Search cannot get at its Keychain from here.
    case nowhereToKeepIt
    /// There is somewhere to keep it, and the write did not come back true.
    /// All that is known: not that it was accepted and then lost.
    case wouldNotPersist
    /// The system's randomness could not be had.
    case noRandomness(Int)

    /// The credential on success, nil on any failure.
    var credential: String? {
        if case .enrolled(let credential) = self { return credential }
        return nil
    }

    /// What to tell the person, said as something to do about.
    var problem: String? {
        switch self {
        case .enrolled: return nil
        case .noName: return "Give the connector a name, like my-mac"
        case .alreadyEnrolled(let name): return "\(name) is already enrolled — forget it first, or give this one another name"
        case .noProfile: return "Open a window first: a connector is bound to the profile of the window in front"
        case .nowhereToKeepIt: return "Remembered access is unavailable because Search cannot access its Keychain. Use a properly signed and provisioned build."
        // Only that the write did not come back true is known, so only that
        // is said — not that it was taken and then lost.
        case .wouldNotPersist: return "Search couldn’t save the credential to the Keychain. Try again."
        case .noRandomness(let status): return "Search could not get randomness from the system (\(status))"
        }
    }
}

@MainActor
final class ConnectorTrust: ObservableObject {
    static let shared: ConnectorTrust = {
        let keychain = KeychainCredentialVault.credentials
        if keychain.usable { return ConnectorTrust(vault: keychain) }
        // In a test world without the app's entitlements, the keychain is
        // not available. Fall back to in-process memory — the same trust
        // level as the running process. This is not insecure storage: it
        // is the process's own memory, which lives and dies with it.
        if Store.testing { return ConnectorTrust(vault: MemoryCredentialVault()) }
        return ConnectorTrust(vault: keychain)  // not usable, but honest
    }()

    @Published private(set) var credentials: [RememberedCredential] = []
    private let vault: CredentialVault
    /// Whether this copy can keep anyone, asked once.
    let usable: Bool

    init(vault: CredentialVault, now: Date = Date()) {
        self.vault = vault
        usable = vault.usable
        if usable, let data = vault.read(),
           let found = try? JSONDecoder().decode([RememberedCredential].self, from: data) {
            credentials = found
            if found.contains(where: { $0.expired(at: now) }) { _ = save(found.filter { !$0.expired(at: now) }) }
        }
    }

    /// Generate a credential for a named connector, store its digest, and
    /// hand back the raw credential (shown once, never again).
    ///
    /// The raw credential is 32 bytes of system secure randomness,
    /// hex-encoded. Only its SHA-256 digest is stored.
    ///
    /// A failure says which one it was, so the person can act on it rather
    /// than being told nothing happened.
    @discardableResult
    func enroll(name: String, profileID: UUID?, now: Date = Date()) -> Enrollment {
        guard usable else { return .nowhereToKeepIt }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .noName }
        if credentials.contains(where: { $0.name == trimmed }) { return .alreadyEnrolled(trimmed) }
        if profileID == nil { return .noProfile }
        // System secure randomness: 32 bytes.
        var raw = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, raw.count, &raw)
        guard status == errSecSuccess else { return .noRandomness(Int(status)) }
        let hex = raw.map { String(format: "%02x", $0) }.joined()
        let digest = Self.sha256hex(Data(hex.utf8))
        let entry = RememberedCredential(name: trimmed, digest: digest, added: now, used: now, profileID: profileID)
        let next = credentials + [entry]
        guard save(next) else { return .wouldNotPersist }
        return .enrolled(hex)
    }

    /// Verify a connector's credential. Returns the matched entry on
    /// success, nil on absent/wrong/revoked/expired credential.
    ///
    /// Fails closed: what the vault holds is checked first, so a reset
    /// whose durable write failed cannot leave a grant usable here or
    /// across a relaunch.
    func verify(name: String, credential: String, profileID: UUID?, now: Date = Date()) -> RememberedCredential? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // What the vault holds is the truth. The in-memory copy is a
        // fallback only for a vault that can't be read at all (unusable);
        // a usable vault that reads empty is authoritative empty, so a
        // reset that landed can't be undone by a stale in-memory entry.
        let stored: [RememberedCredential]
        if !usable {
            stored = credentials
        } else if let data = vault.read() {
            stored = (try? JSONDecoder().decode([RememberedCredential].self, from: data)) ?? []
        } else {
            stored = []
        }
        guard let entry = stored.first(where: { $0.name == trimmed }),
              entry.revoked != true, !entry.expired(at: now) else { return nil }
        // The grant is bound to the profile it was made in. A grant with no
        // bound profile (enrolled with no window in front) is not honoured
        // at all, so profile-scoped acceptance stays blocked until it is
        // re-enrolled with a window in front.
        guard let bound = entry.profileID, bound == profileID else { return nil }
        let presented = Self.sha256hex(Data(credential.utf8))
        guard presented == entry.digest else { return nil }
        return entry
    }

    /// Record a successful use.
    func used(_ entry: RememberedCredential, now: Date = Date()) {
        guard let index = credentials.firstIndex(where: { $0.id == entry.id }) else { return }
        var next = credentials
        next[index].used = now
        _ = save(next)
    }

    /// Revoke: the connector will not match, even with the right
    /// credential. Active sessions under this connector are ended by
    /// the caller (AgentControl.terminateCredential).
    ///
    /// Returns false if the durable write failed — the in-memory state
    /// is unchanged, so the grant remains usable until the write succeeds.
    @discardableResult
    func revoke(name: String) -> Bool {
        guard let index = credentials.firstIndex(where: { $0.name == name }) else { return false }
        var next = credentials
        next[index].revoked = true
        return save(next)
    }

    /// Remove entirely.
    ///
    /// Returns false if the durable write failed.
    @discardableResult
    func forget(_ name: String) -> Bool {
        save(credentials.filter { $0.name != name })
    }

    /// Turned off, or on afresh: nobody is remembered. The durable reset
    /// happens first, and the in-memory state is cleared only when it
    /// lands — a failed reset leaves the grants usable, in here and
    /// across a relaunch, rather than silently half-clearing them.
    @discardableResult func forgetAll() -> Bool {
        guard vault.erase() else {
            AgentIdentity.log.error("the credential reset couldn't be kept in the keychain; the grants stand")
            return false
        }
        credentials = []
        return true
    }

    private func save(_ next: [RememberedCredential]) -> Bool {
        guard usable, let data = try? JSONEncoder().encode(next) else { return false }
        // An empty list is an erase, and an erase that will not land is a
        // failed save: reporting success would leave the grants usable in
        // here while the vault still holds them.
        if next.isEmpty {
            guard vault.erase() else { return false }
        } else if !vault.write(data) {
            return false
        }
        credentials = next
        return true
    }

    /// SHA-256 of `data`, hex-encoded (lowercase, 64 chars).
    static func sha256hex(_ data: Data) -> String {
        // Use CommonCrypto via the Security framework.
        var hash = [UInt8](repeating: 0, count: 32)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            _ = CC_SHA256(bytes.baseAddress, CC_LONG(bytes.count), &hash)
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}
