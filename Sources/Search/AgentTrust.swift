import Foundation
import OSLog
import Security

// "Allow Until It Quits": an agent's yes that outlives its connection, so
// one that connects again — after five idle minutes, or for its next task —
// isn't asked about each time. The same choice for every agent, whoever
// makes it and however it is signed.
//
// What the yes covers is a running program, not a name and not a kind of
// program: the very process that started the client (Claude Code, Codex, an
// app that hosts several agents), as the kernel knows it. The client is
// named by the audit token of its socket (LOCAL_PEERTOKEN), its parent is
// read from the kernel, and that parent's own pid and pid version are what
// is kept. The version is new for every process and every exec, so neither
// a pid given to someone else, nor the same program opened again, nor
// another program run in its place is the one you said yes to. A client
// whose parent is gone, or can't be read, is covered alone.
//
// With it, the name the client gives (its own word: never enough, only one
// more thing that must match) and the profile it was let into.
//
// What this can't tell: which of the things that running program starts is
// the agent's client. Anything it starts directly, giving the same name, is
// let in as it would be. For an agent in a terminal that is the agent's own
// doing; for an app that runs others' code, an editor with extensions, it is
// whatever that app starts. Nor can it tell what goes on inside that
// program, or who asked it to do something. That is why the yes ends with
// that process, is for one profile, never carries "Let it see my open
// tabs", and is gone at the first Stop or Don't Allow.
//
// Kept in memory and nowhere else: Search quitting forgets everyone, and
// nothing another program writes, in the defaults or a file, adds anybody.
// Turning the setting off, or on, forgets everyone too.
//
// Let in this way it is the same connection as any: its card with Stop is
// there for as long as it is, it works in tabs of its own, and every limit
// in AgentControl holds.

/// One running process, as the kernel names it: its pid, and the version
/// that tells it from any other that has had that pid, or that program.
struct AgentProcess: Equatable, Hashable {
    let pid: pid_t
    let version: UInt32

    init(pid: pid_t, version: UInt32) {
        self.pid = pid
        self.version = version
    }

    init(_ token: audit_token_t) {
        self.init(pid: pid_t(bitPattern: token.val.5), version: token.val.7)
    }

    /// The process that has this pid now; nil when there is none, or it
    /// isn't this user's to ask about.
    static func running(_ pid: pid_t) -> AgentProcess? {
        var port = mach_port_name_t(MACH_PORT_NULL)
        guard pid > 0, task_name_for_pid(mach_task_self_, pid, &port) == KERN_SUCCESS else { return nil }
        defer { mach_port_deallocate(mach_task_self_, port) }
        var token = audit_token_t()
        let words = MemoryLayout<audit_token_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let status = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: words) {
                task_info(port, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        guard status == KERN_SUCCESS, Int(count) == words else { return nil }
        let found = AgentProcess(token)
        return found.pid == pid ? found : nil
    }

    /// Still running, and still the same program.
    var alive: Bool { AgentProcess.running(pid) == self }
}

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

    /// A running process's code, by its audit token.
    static func code(token: audit_token_t) -> SecCode? {
        var token = token
        let data = Data(bytes: &token, count: MemoryLayout<audit_token_t>.size)
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: data] as CFDictionary, [], &code) == errSecSuccess else { return nil }
        return code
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

    private static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// The running program a yes to this client covers: the process that
    /// started it, or the client alone when that one is gone or can't be
    /// read. Nil once the client itself is gone.
    static func covered(_ token: audit_token_t) -> AgentProcess? {
        let client = AgentProcess(token)
        guard client.alive, let before = parent(of: client.pid) else { return nil }
        // 1 is launchd, which takes in every orphan: nobody's agent.
        let starter = before > 1 ? AgentProcess.running(before) : nil
        // Read again: a parent that died in between left the client to
        // launchd, and its pid may be someone else's by now.
        let after = parent(of: client.pid)
        guard client.alive else { return nil }
        return after == before ? starter ?? client : client
    }
}

/// Search's own access group in the keychain's data protection half.
enum KeychainVault {
    /// Named outright: the application identifier this copy is signed with
    /// (TEAM.com.officecommun.search), from its own entitlements. A copy
    /// without one has no group, and keeps nothing there.
    static let group: String? = {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil)
        else { return nil }
        return value as? String
    }()

    /// Earlier versions kept the agents you always allowed here. Nobody is
    /// kept on disk now: what they left is taken away.
    static func clearKeptAgents() {
        guard let group else { return }
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecUseDataProtectionKeychain as String: true,
                       kSecAttrService as String: "com.officecommun.search.agents.trusted",
                       kSecAttrAccount as String: Store.world.map { "trusted (\($0))" } ?? "trusted",
                       kSecAttrAccessGroup as String: group] as CFDictionary)
    }
}

// MARK: - what is remembered

/// One agent you allowed until it quits.
struct RememberedAgent: Equatable, Identifiable {
    let id = UUID()
    /// The name it gave itself, as shown ("Claude Code").
    let client: String
    /// The running program the yes is for (AgentIdentity.covered).
    let process: AgentProcess
    /// The profile it was let into, and the only one it is let back into.
    let profile: UUID
    /// "python3, started by claude": shown, never checked.
    let program: String
    /// When it was last let in.
    var used: Date
}

@MainActor
final class AgentTrust: ObservableObject {
    static let shared = AgentTrust()

    @Published private(set) var remembered: [RememberedAgent] = []

    /// Allowed until it quits, from now on.
    func remember(client: String, process: AgentProcess, profile: UUID, program: String, now: Date = Date()) {
        prune()
        remembered.removeAll { $0.client == client && $0.process == process && $0.profile == profile }
        remembered.append(RememberedAgent(client: client, process: process, profile: profile, program: program, used: now))
    }

    /// The yes that lets a connection in without asking, if there is one:
    /// the same running program, the same name, the same profile.
    func match(client: String, process: AgentProcess?, profile: UUID) -> RememberedAgent? {
        guard let process, process.alive else { return nil }
        return remembered.first { $0.process == process && $0.client == client && $0.profile == profile }
    }

    /// Stopped, or told no: every yes that running program had, whatever
    /// the name or the profile. With `client`, every yes under that name
    /// too, whichever program it was for: Stop on "Claude Code" means none
    /// comes back unasked, and a program that couldn't be read is known by
    /// nothing else.
    func withdraw(_ process: AgentProcess?, client: String? = nil) {
        let left = remembered.filter { $0.process != process && $0.client != client }
        guard left.count != remembered.count else { return }
        remembered = left
        AgentIdentity.log.notice("asked about again from now on")
    }

    /// Asked again from now on: one line in Settings.
    func forget(_ id: RememberedAgent.ID) { remembered.removeAll { $0.id == id } }

    func forgetAll() { if !remembered.isEmpty { remembered = [] } }

    /// Last let in now.
    func used(_ id: RememberedAgent.ID, now: Date = Date()) {
        guard let index = remembered.firstIndex(where: { $0.id == id }) else { return }
        remembered[index].used = now
    }

    /// Those whose program has quit go from the list. They could let nobody
    /// in any more: their process never comes back.
    func prune() {
        let left = remembered.filter(\.process.alive)
        if left.count != remembered.count { remembered = left }
    }
}
