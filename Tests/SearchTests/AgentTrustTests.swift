import Foundation
import XCTest
@testable import Search

/// "Allow Until It Quits" for a coding agent (AgentTrust): the yes is for
/// one running program, as the kernel names it, under one name, in one
/// profile; the same for every agent; kept in memory; gone at a Stop, a no,
/// or when that program or Search quits.
@MainActor
final class AgentTrustTests: XCTestCase {
    private var started: [Process] = []
    private let home = UUID(), work = UUID()

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() {
        for process in started where process.isRunning { process.terminate(); process.waitUntilExit() }
        started = []
        super.tearDown()
    }

    @discardableResult
    private func run(_ path: String, _ arguments: [String], input: Pipe = Pipe()) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = Pipe()
        try process.run()
        started.append(process)
        return process
    }

    private func quit(_ process: Process) {
        process.terminate()
        process.waitUntilExit()
    }

    private func wait(_ what: String, until check: () -> Bool) {
        let end = Date().addingTimeInterval(5)
        while !check(), Date() < end { usleep(20_000) }
        XCTAssertTrue(check(), what)
    }

    /// A socket to connect to, as AgentControl's.
    private func listening(_ body: (_ path: String, _ accept: () throws -> Int32) throws -> Void) throws {
        let path = "/tmp/agent-trust-\(getpid())-\(UInt32.random(in: 0...9999)).sock"
        unlink(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(listener); unlink(path) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        _ = withUnsafeMutablePointer(to: &address.sun_path) { sun in
            sun.withMemoryRebound(to: CChar.self, capacity: 104) { strlcpy($0, path, 104) }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(Darwin.listen(listener, 4), 0)
        try body(path) {
            var ready = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            try XCTSkipUnless(poll(&ready, 1, 5000) == 1, "nc didn't connect")
            return Darwin.accept(listener, nil, nil)
        }
    }

    // MARK: - which program

    func testARunningProcessIsNamedByMoreThanItsPid() throws {
        let me = try XCTUnwrap(AgentProcess.running(getpid()))
        XCTAssertTrue(me.alive)
        XCTAssertFalse(AgentProcess(pid: me.pid, version: me.version &+ 1).alive, "the pid alone isn't enough")
        XCTAssertNil(AgentProcess.running(0))
        XCTAssertNil(AgentProcess.running(-1))

        let sleeper = try run("/bin/sleep", ["30"])
        let first = try XCTUnwrap(AgentProcess.running(sleeper.processIdentifier))
        quit(sleeper)
        XCTAssertFalse(first.alive, "quit")
        XCTAssertNil(AgentProcess.running(first.pid))
    }

    /// Another program run in its place keeps the pid, and is another one.
    func testAnotherProgramInItsPlaceIsAnother() throws {
        let input = Pipe()
        let shell = try run("/bin/sh", ["-c", "read x; exec /bin/sleep 30"], input: input)
        let before = try XCTUnwrap(AgentProcess.running(shell.processIdentifier))
        input.fileHandleForWriting.write(Data("go\n".utf8))
        wait("the shell became sleep") { !before.alive }
        let after = try XCTUnwrap(AgentProcess.running(shell.processIdentifier))
        XCTAssertEqual(after.pid, before.pid)
        XCTAssertNotEqual(after, before)
    }

    /// The whole chain, as a connection gives it: what is covered is the
    /// process that started the client, and two started by it are alike.
    func testTheProgramThatStartedTheClientIsCovered() throws {
        try listening { path, accept in
            let me = try XCTUnwrap(AgentProcess.running(getpid()))
            let client = try run("/usr/bin/nc", ["-U", path])
            let fd = try accept()
            defer { close(fd) }
            let token = try XCTUnwrap(AgentIdentity.token(of: fd))
            XCTAssertEqual(AgentProcess(token).pid, client.processIdentifier, "the token names the client")
            XCTAssertEqual(AgentIdentity.covered(token), me)

            try run("/usr/bin/nc", ["-U", path])
            let again = try accept()
            defer { close(again) }
            XCTAssertEqual(AgentIdentity.covered(try XCTUnwrap(AgentIdentity.token(of: again))), me, "its next client too")

            // The same client, started by some other program: another one.
            let shell = try run("/bin/sh", ["-c", "/usr/bin/nc -U \(path); true"])
            let other = try accept()
            defer { close(other) }
            let found = try XCTUnwrap(AgentIdentity.covered(try XCTUnwrap(AgentIdentity.token(of: other))))
            XCTAssertEqual(found.pid, shell.processIdentifier)
            XCTAssertNotEqual(found, me)

            quit(client)
            XCTAssertNil(AgentIdentity.covered(token), "a client that is gone covers nothing")
        }
    }

    /// Left to launchd, which takes in every orphan: covered alone.
    func testAnOrphanIsCoveredAlone() throws {
        try listening { path, accept in
            let shell = try run("/bin/sh", ["-c", "/usr/bin/nc -d -U \(path) >/dev/null 2>&1 &"])
            shell.waitUntilExit()
            let fd = try accept()
            defer { close(fd) }
            let token = try XCTUnwrap(AgentIdentity.token(of: fd))
            let client = AgentProcess(token)
            defer { kill(client.pid, SIGTERM) }
            XCTAssertEqual(AgentIdentity.covered(token), client)
        }
    }

    // MARK: - the yes

    private func allowed(_ process: AgentProcess, in trust: AgentTrust, as client: String = "Codex") {
        trust.remember(client: client, process: process, profile: home, program: "python3, started by codex")
    }

    func testLetBackInOnlyAsTheSameProgramNameAndProfile() throws {
        let trust = AgentTrust()
        let me = try XCTUnwrap(AgentProcess.running(getpid()))
        let other = try XCTUnwrap(AgentProcess.running(try run("/bin/sleep", ["30"]).processIdentifier))
        XCTAssertNil(trust.match(client: "Codex", process: me, profile: home), "nobody at first")
        allowed(me, in: trust)
        XCTAssertNotNil(trust.match(client: "Codex", process: me, profile: home))
        XCTAssertNil(trust.match(client: "Codex", process: other, profile: home), "the same name, another program")
        XCTAssertNil(trust.match(client: "Claude Code", process: me, profile: home), "another name")
        XCTAssertNil(trust.match(client: "Codex", process: me, profile: work), "another profile")
        XCTAssertNil(trust.match(client: "Codex", process: nil, profile: home), "a program that can't be read")
        XCTAssertNil(trust.match(client: "Codex", process: AgentProcess(pid: me.pid, version: me.version &+ 1), profile: home),
                     "its pid, given to someone else")
    }

    /// Every agent alike: no list of makers, no signature asked for.
    func testEveryAgentIsOfferedTheSame() throws {
        let trust = AgentTrust()
        let me = try XCTUnwrap(AgentProcess.running(getpid()))
        for name in ["Claude Code", "Codex", "opencode", "T3 Code", "A program"] {
            allowed(me, in: trust, as: name)
            XCTAssertNotNil(trust.match(client: name, process: me, profile: home), name)
        }
        allowed(me, in: trust)
        XCTAssertEqual(trust.remembered.count, 5, "allowed twice, listed once")
    }

    func testItEndsWithTheProgram() throws {
        let trust = AgentTrust()
        let sleeper = try run("/bin/sleep", ["30"])
        let process = try XCTUnwrap(AgentProcess.running(sleeper.processIdentifier))
        allowed(process, in: trust)
        XCTAssertNotNil(trust.match(client: "Codex", process: process, profile: home))
        quit(sleeper)
        XCTAssertNil(trust.match(client: "Codex", process: process, profile: home))
        trust.prune()
        XCTAssertTrue(trust.remembered.isEmpty)
    }

    func testStopAndNoTakeBackEveryYesOfThatProgram() throws {
        let trust = AgentTrust()
        let me = try XCTUnwrap(AgentProcess.running(getpid()))
        let other = try XCTUnwrap(AgentProcess.running(try run("/bin/sleep", ["30"]).processIdentifier))
        allowed(me, in: trust)
        allowed(me, in: trust, as: "Codex 2")
        trust.remember(client: "Codex", process: me, profile: work, program: "")
        allowed(other, in: trust)
        trust.withdraw(nil)
        XCTAssertEqual(trust.remembered.count, 4)
        trust.withdraw(me)
        XCTAssertEqual(trust.remembered.map(\.process), [other], "another running agent keeps its own")

        // Stop is by the name on the card too: none under it comes back.
        allowed(me, in: trust)
        allowed(me, in: trust, as: "Claude Code")
        trust.withdraw(other, client: "Codex")
        XCTAssertEqual(trust.remembered.map(\.client), ["Claude Code"])
        trust.withdraw(nil, client: "Claude Code")
        XCTAssertTrue(trust.remembered.isEmpty, "a program that couldn't be read, by its name")
    }

    func testForgotten() throws {
        let trust = AgentTrust()
        let me = try XCTUnwrap(AgentProcess.running(getpid()))
        allowed(me, in: trust)
        allowed(me, in: trust, as: "Claude Code")
        trust.forget(try XCTUnwrap(trust.remembered.first).id)
        XCTAssertEqual(trust.remembered.map(\.client), ["Claude Code"])
        trust.forgetAll()
        XCTAssertTrue(trust.remembered.isEmpty)
    }

    /// The switch in Settings, turned off or on, forgets everyone.
    func testTheSwitchForgets() throws {
        let prefs = Preferences()
        let was = prefs.agents
        defer { prefs.agents = was; AgentTrust.shared.forgetAll() }
        allowed(try XCTUnwrap(AgentProcess.running(getpid())), in: .shared)
        prefs.agents.toggle()
        XCTAssertTrue(AgentTrust.shared.remembered.isEmpty)
    }

    /// Nothing is written down, and nothing written is read: a second one,
    /// as after a relaunch, knows nobody.
    func testKeptInMemoryOnly() throws {
        let trust = AgentTrust()
        allowed(try XCTUnwrap(AgentProcess.running(getpid())), in: trust)
        XCTAssertTrue(AgentTrust().remembered.isEmpty)
        let source = try self.source("AgentTrust.swift")
        for writer in ["SecItemAdd", "SecItemUpdate", "SecItemCopyMatching", "Store.settings", "UserDefaults", "FileManager", "Codable"] {
            XCTAssertFalse(source.contains(writer), writer)
        }
    }

    // MARK: - in AgentControl

    private func source(_ name: String) throws -> String {
        try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/SearchTests/AgentTrustTests.swift",
                                                                   with: "Sources/Search/\(name)"), encoding: .utf8)
    }

    /// Your open tabs never come with it, and neither way out leaves it.
    /// The behaviour itself is checked in a hidden probe (agent_control.py).
    func testWhatAgentControlDoesWithIt() throws {
        let control = try source("AgentControl.swift")
        XCTAssertTrue(control.contains("session.consent.answer(allow: true, seesTabs: false)"))
        XCTAssertTrue(control.contains(#"if why.hasPrefix("stopped"), was == .allowed { AgentTrust.shared.withdraw(session.process, client: session.client) }"#))
        XCTAssertTrue(control.contains("if one == nil { AgentTrust.shared.forgetAll() }"))
        // Announced, never brought forward, and never by asking macOS for leave.
        XCTAssertFalse(control.contains("requestAuthorization"))
        XCTAssertFalse(control.contains("NSApp.activate"))
    }

    func testTheQuestionSaysWhatEachYesMeans() {
        let both = AgentQuestion.choices(keep: true), once = AgentQuestion.choices(keep: false)
        XCTAssertTrue(both.hasPrefix(once))
        XCTAssertTrue(both.contains("Allow Until It Quits"))
        XCTAssertFalse(once.contains("Until"), "not explained when it isn't offered")
        for word in ["this profile", "without your open tabs", "Stop", "Search quits"] { XCTAssertTrue(both.contains(word), word) }
    }
}
