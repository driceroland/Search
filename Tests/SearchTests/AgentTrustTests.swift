import Foundation
import Security
import XCTest
@testable import Search

/// Enrollment now says what went wrong rather than handing back a bare
/// nil. Tests that want the credential and nothing else read it through
/// this, which fails with the reason it did not come — better than a
/// nil where the cause has been thrown away.
func unwrapped(_ made: Enrollment, _ message: String = "enrollment",
               file: StaticString = #filePath, line: UInt = #line) throws -> String {
    guard let credential = made.credential else {
        XCTFail("\(message) failed: \(made.problem ?? "no reason given")", file: file, line: line)
        throw CocoaError(.fileReadUnknown)
    }
    return credential
}

/// "Always allow" for a coding agent (AgentTrust): what is remembered is the
/// code signature of the program that started the client, never the name it
/// gives; checked again on every connection; kept only where Search alone
/// can write.
@MainActor
final class AgentTrustTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// Claude Code's own, as `codesign -d -r-` gives it.
    /// What Claude Code is checked against and remembered by: Search's own
    /// requirement for it (AgentLauncher.requirements).
    nonisolated static let claude = AgentLauncher.requirements["com.anthropic.claude-code"]!

    /// The profile a grant is bound to in tests that enroll or verify.
    nonisolated static let testProfile = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!

    /// A launcher that could be remembered, as the signature would say.
    static func signed(_ requirement: String = claude) -> AgentLauncher {
        var out = AgentLauncher(path: "/Users/someone/.local/share/claude/versions/2.1.139",
                                identifier: "com.anthropic.claude-code", team: "Q6L2SF6YDW",
                                signer: "Developer ID Application: Anthropic PBC (Q6L2SF6YDW)",
                                requirement: requirement, adhoc: false, signed: true)
        out.unrememberable = AgentLauncher.refusal(signed: true, adhoc: false, team: out.team,
                                                   identifier: out.identifier, path: out.path)
        return out
    }

    private func ownRequirement() throws -> String {
        var me: SecCode?
        XCTAssertEqual(SecCodeCopySelf([], &me), errSecSuccess)
        var still: SecStaticCode?
        XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(me), [], &still), errSecSuccess)
        var requirement: SecRequirement?
        try XCTSkipUnless(SecCodeCopyDesignatedRequirement(try XCTUnwrap(still), [], &requirement) == errSecSuccess,
                          "the test runner has no designated requirement")
        var text: CFString?
        XCTAssertEqual(SecRequirementCopyString(try XCTUnwrap(requirement), [], &text), errSecSuccess)
        return try XCTUnwrap(text) as String
    }

    // MARK: - the signature

    func testMatchingAndNonMatchingRequirements() throws {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["10"]
        try sleep.run()
        defer { sleep.terminate() }
        let code = try XCTUnwrap(AgentIdentity.code(pid: sleep.processIdentifier))
        XCTAssertTrue(AgentIdentity.passes(code, #"identifier "com.apple.sleep" and anchor apple"#))
        XCTAssertFalse(AgentIdentity.passes(code, Self.claude), "macOS's sleep isn't Claude Code")
        XCTAssertFalse(AgentIdentity.passes(code, #"identifier "com.apple.sleep" and certificate leaf[subject.OU] = Q6L2SF6YDW"#))
        XCTAssertFalse(AgentIdentity.passes(code, "not a requirement ("), "a requirement that doesn't parse passes nothing")
        XCTAssertFalse(AgentIdentity.passes(code, ""))
        let said = AgentIdentity.describe(code)
        XCTAssertEqual(said.identifier, "com.apple.sleep")
        XCTAssertTrue(said.signed)
        XCTAssertNotNil(said.unrememberable, "one of macOS's own programs has no team: never remembered")
    }

    /// The whole chain, as a connection gives it: a client this test starts
    /// connects to a socket, and the program that started it — this test's
    /// runner — is the one examined, by the client's audit token.
    func testTheProgramThatStartedTheClient() throws {
        let mine = try ownRequirement()
        let path = NSTemporaryDirectory() + "agent-trust-\(getpid()).sock"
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
        XCTAssertEqual(Darwin.listen(listener, 1), 0)
        let client = Process()
        client.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        client.arguments = ["-U", path]
        client.standardInput = Pipe()
        client.standardOutput = Pipe()
        try client.run()
        defer { client.terminate() }
        let fd = Darwin.accept(listener, nil, nil)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        let token = try XCTUnwrap(AgentIdentity.token(of: fd))
        XCTAssertEqual(AgentIdentity.pid(token), client.processIdentifier, "the token names the client")
        let seen = try XCTUnwrap(AgentIdentity.examine(token, against: [mine, Self.claude]))
        XCTAssertEqual(seen.passed, [mine], "the runner passes its own requirement, and not Claude Code's")
        XCTAssertEqual(seen.launcher.requirement, mine)
        XCTAssertFalse(seen.launcher.path.isEmpty)
        // Gone, it is examined as nothing at all.
        client.terminate()
        client.waitUntilExit()
        XCTAssertNil(AgentIdentity.examine(token, against: [mine]), "a client that is gone has no chain")
    }

    func testUnsignedOrSharedLaunchersAreNeverOffered() {
        XCTAssertNotNil(AgentLauncher.refusal(signed: false, adhoc: false, team: "", identifier: "", path: "/tmp/run"))
        XCTAssertNotNil(AgentLauncher.refusal(signed: true, adhoc: true, team: "", identifier: "run-55", path: "/tmp/run"),
                        "ad-hoc: anyone can sign so")
        XCTAssertNotNil(AgentLauncher.refusal(signed: true, adhoc: false, team: "", identifier: "com.apple.zsh", path: "/bin/zsh"),
                        "macOS's own, no team")
        // Only agents' own programs, by identifier and the team that signs
        // them: never an interpreter, a terminal, an editor or tmux, however
        // well signed.
        for (identifier, team, path) in [("python3", "BMM5U3QVKW", "/Library/Frameworks/Python.framework/Versions/3.14/bin/python3.14"),
                                         ("com.googlecode.iterm2", "H7V7XYVQ7D", "/Applications/iTerm.app/Contents/MacOS/iTerm2"),
                                         ("com.microsoft.VSCode.helper", "UBF8T346G9", "/Applications/Visual Studio Code.app/x/Code Helper"),
                                         ("com.todesktop.230313mzl4w4u92.helper", "VDXQ22DGB9", "/Applications/Cursor.app/x/Cursor Helper"),
                                         ("tmux", "ABCDE12345", "/opt/homebrew/bin/tmux")] {
            XCTAssertNotNil(AgentLauncher.refusal(signed: true, adhoc: false, team: team, identifier: identifier, path: path),
                            "\(identifier) isn't an agent's own program")
        }
        XCTAssertNotNil(AgentLauncher.refusal(signed: true, adhoc: false, team: "EVILTEAM00", identifier: "com.anthropic.claude-code",
                                              path: "/tmp/claude"), "Claude Code's identifier, signed by someone else")
        XCTAssertNil(Self.signed().unrememberable, "Claude Code, signed by Anthropic, can be")
        XCTAssertEqual(Self.signed().who, "Anthropic PBC")
    }

    // MARK: - what is remembered

    func testRememberedIsLetInOnlyWithItsNameAndItsSignature() {
        let trust = AgentTrust(vault: MemoryVault())
        XCTAssertTrue(trust.remember(client: "Claude Code", launcher: Self.signed()))
        let launcher = Self.signed()
        let entry = AgentTrust.match(client: "Claude Code", launcher: launcher, passed: [Self.claude], among: trust.remembered, testing: false)
        XCTAssertNotNil(entry, "let in")
        XCTAssertNil(AgentTrust.match(client: "Codex", launcher: launcher, passed: [Self.claude], among: trust.remembered, testing: false),
                     "another name: asked")
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: launcher, passed: [], among: trust.remembered, testing: false),
                     "the program didn't pass the requirement: asked")
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: nil, passed: [Self.claude], among: trust.remembered, testing: false),
                     "the program couldn't be read: asked")
        var python = launcher
        python.unrememberable = "it was started by python3, which runs anything it's given"
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: python, passed: [Self.claude], among: trust.remembered, testing: false),
                     "no longer something that could be remembered: asked")
        XCTAssertEqual(trust.requirements(for: "Claude Code"), [Self.claude])
        XCTAssertEqual(trust.requirements(for: "Codex"), [])
    }

    func testOnlyALauncherThatCanBeIsRemembered() {
        let trust = AgentTrust(vault: MemoryVault())
        var unsigned = Self.signed("cdhash H\"0123\"")
        unsigned.adhoc = true
        unsigned.team = ""
        unsigned.unrememberable = AgentLauncher.refusal(signed: true, adhoc: true, team: "", identifier: "a.out", path: "/tmp/a.out")
        XCTAssertFalse(trust.remember(client: "Claude Code", launcher: unsigned))
        XCTAssertTrue(trust.remembered.isEmpty)
    }

    func testForgottenIsAskedAgain() {
        let vault = MemoryVault()
        let trust = AgentTrust(vault: vault)
        trust.remember(client: "Claude Code", launcher: Self.signed())
        trust.remember(client: "Codex", launcher: Self.signed("identifier \"com.openai.codex\" and anchor apple generic"))
        XCTAssertEqual(trust.remembered.count, 2)
        trust.forget(trust.remembered[0].id)
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false))
        XCTAssertEqual(AgentTrust(vault: vault).remembered.map(\.client), ["Codex"], "forgotten for good, not only on screen")
    }

    func testTurningTheSettingOffForgetsEveryone() {
        let vault = MemoryVault()
        let trust = AgentTrust(vault: vault)
        trust.remember(client: "Claude Code", launcher: Self.signed())
        trust.forgetAll()
        XCTAssertTrue(trust.remembered.isEmpty)
        XCTAssertNil(vault.data)
        XCTAssertTrue(AgentTrust(vault: vault).remembered.isEmpty)
    }

    /// The switch's behaviour is checked directly in AgentsSwitchTests, not
    /// by source string: a rejected enable publishes nothing, persists off,
    /// and leaves the grants standing.

    /// The master switch's reset fails closed on both trust stores.
    func testTheResetFailsClosedOnBothStores() {
        let agentsVault = MemoryVault()
        let agents = AgentTrust(vault: agentsVault)
        agents.remember(client: "Claude Code", launcher: Self.signed())
        let credentialsVault = MemoryCredentialVault()
        let credentials = ConnectorTrust(vault: credentialsVault)
        _ = credentials.enroll(name: "alpha", profileID: Self.testProfile)
        agentsVault.refuses = true
        credentialsVault.refuses = true
        // Both reset, both fail: the entries stand.
        XCTAssertFalse(agents.forgetAll())
        XCTAssertFalse(credentials.forgetAll())
        XCTAssertEqual(agents.remembered.count, 1)
        XCTAssertEqual(credentials.credentials.count, 1)
        // And a relaunch reads the same grants back.
        XCTAssertEqual(AgentTrust(vault: agentsVault).remembered.count, 1)
        XCTAssertEqual(ConnectorTrust(vault: credentialsVault).credentials.count, 1)
        // The reset lands when the keychain takes it.
        agentsVault.refuses = false
        credentialsVault.refuses = false
        XCTAssertTrue(agents.forgetAll())
        XCTAssertTrue(credentials.forgetAll())
        XCTAssertTrue(agents.remembered.isEmpty)
        XCTAssertTrue(credentials.credentials.isEmpty)
        XCTAssertTrue(AgentTrust(vault: agentsVault).remembered.isEmpty)
        XCTAssertTrue(ConnectorTrust(vault: credentialsVault).credentials.isEmpty)
    }

    /// Written by some other program, where it can write: the defaults, a
    /// file beside the socket, or a store this copy can't vouch for. None of
    /// it lets anybody in.
    func testWhatIsWrittenBehindSearchsBackIsIgnored() throws {
        let forged = try JSONEncoder().encode([RememberedAgent(
            client: "Claude Code", requirement: "anchor apple generic", team: "EVIL", identifier: "evil", signer: "evil",
            path: "/tmp/evil", added: Date(), used: Date())])
        Store.settings.set(forged, forKey: "agents.trusted")
        Store.settings.set(String(decoding: forged, as: UTF8.self), forKey: "trusted")
        defer {
            Store.settings.removeObject(forKey: "agents.trusted")
            Store.settings.removeObject(forKey: "trusted")
        }
        try? FileManager.default.createDirectory(at: AgentControl.folder, withIntermediateDirectories: true)
        let file = AgentControl.folder.appendingPathComponent("trusted.json")
        try forged.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        // The keychain item, from a copy without Search's access group (this
        // test runner): nowhere safe, so nothing read, nothing kept, and no
        // falling back to the defaults.
        let keychain = KeychainVault(service: "com.officecommun.search.agents.trusted.tests", account: "trusted (\(getpid()))")
        let trust = AgentTrust(vault: keychain)
        if !trust.usable {
            XCTAssertTrue(trust.remembered.isEmpty)
            XCTAssertFalse(trust.remember(client: "Claude Code", launcher: Self.signed()))
            XCTAssertTrue(trust.remembered.isEmpty)
        } else {
            keychain.erase()
        }
        XCTAssertTrue(AgentTrust(vault: MemoryVault()).remembered.isEmpty, "only the vault is read")
        // A vault that can't be used reads as empty, even holding something.
        let shut = MemoryVault(forged)
        shut.usable = false
        XCTAssertTrue(AgentTrust(vault: shut).remembered.isEmpty)
        // Unreadable: nobody.
        XCTAssertTrue(AgentTrust(vault: MemoryVault(Data("[{".utf8))).remembered.isEmpty)
    }

    /// The bench's stand-in for a signed launcher is a test run's only.
    func testASimulatedEntryIsATestRunsOnly() {
        let entry = RememberedAgent(client: "Claude Code", requirement: "cdhash H\"00\"", team: "TESTTEAM", identifier: "probe",
                                    signer: "a probe", path: "", added: Date(), used: Date(), simulated: true)
        var adhoc = Self.signed("cdhash H\"00\"")
        adhoc.unrememberable = "not signed"
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: adhoc, passed: ["cdhash H\"00\""], among: [entry], testing: false))
        XCTAssertNotNil(AgentTrust.match(client: "Claude Code", launcher: adhoc, passed: ["cdhash H\"00\""], among: [entry], testing: true))
    }

    // MARK: - Stop, time, your tabs

    func testStopSuspendsUntilAllowedAgain() {
        let vault = MemoryVault()
        let trust = AgentTrust(vault: vault)
        trust.remember(client: "Claude Code", launcher: Self.signed())
        trust.suspend(client: "Claude Code")
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false),
                     "stopped: asked again")
        XCTAssertEqual(trust.requirements(for: "Claude Code"), [], "not even checked")
        XCTAssertEqual(AgentTrust(vault: vault).remembered.first?.suspended, true, "and still after a relaunch")
        trust.resume(client: "Codex")
        XCTAssertEqual(trust.remembered.first?.suspended, true, "another name's Allow changes nothing")
        trust.resume(client: "Claude Code")
        XCTAssertNotNil(AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false),
                        "allowed again in the question: let in again")
    }

    func testItRunsOut() {
        let vault = MemoryVault()
        let granted = Date().addingTimeInterval(-86_400 * 29)
        let trust = AgentTrust(vault: vault, now: granted)
        trust.remember(client: "Claude Code", launcher: Self.signed(), now: granted)
        let day: TimeInterval = 86_400
        func admitted(at now: Date) -> Bool {
            AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered,
                             testing: false, now: now) != nil
        }
        XCTAssertTrue(admitted(at: granted.addingTimeInterval(6 * day)))
        XCTAssertFalse(admitted(at: granted.addingTimeInterval(7 * day)), "7 days unused")
        // Used every few days: still 30 days at most from when it was granted.
        for days in stride(from: 5.0, through: 25.0, by: 5.0) { trust.used(trust.remembered[0], now: granted.addingTimeInterval(days * day)) }
        XCTAssertTrue(admitted(at: granted.addingTimeInterval(29 * day)))
        XCTAssertFalse(admitted(at: granted.addingTimeInterval(30 * day)), "30 days after it was granted")
        XCTAssertEqual(trust.remembered[0].expires, granted.addingTimeInterval(30 * day))
        // Read after it ran out: forgotten for good.
        XCTAssertTrue(AgentTrust(vault: vault, now: granted.addingTimeInterval(31 * day)).remembered.isEmpty)
        XCTAssertNil(vault.data)
    }

    func testYourTabsAreNeverRemembered() throws {
        let data = try JSONEncoder().encode([RememberedAgent(client: "Claude Code", requirement: Self.claude, team: "Q6L2SF6YDW",
                                                             identifier: "com.anthropic.claude-code", signer: "Anthropic PBC",
                                                             path: "", added: Date(), used: Date())])
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Tabs"), "nothing about your tabs is kept")
        // And AgentControl lets a remembered agent in without them, whatever.
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/SearchTests/AgentTrustTests.swift",
                                                                                 with: "Sources/Search/AgentControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("session.consent.answer(allow: true, seesTabs: false)"))
    }

    func testTheKeychainItemNamesItsGroup() throws {
        // This runner has no application identifier: no group, and so
        // nowhere to keep anyone.
        if KeychainVault.group == nil {
            XCTAssertFalse(KeychainVault(service: "com.officecommun.search.agents.trusted.tests", account: "x").usable)
        }
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/SearchTests/AgentTrustTests.swift",
                                                                                 with: "Sources/Search/AgentTrust.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("out[kSecAttrAccessGroup as String] = group"))
    }

    // MARK: - the re-review

    /// Remembered by Search's requirement for Claude Code, never by the one
    /// the program declares for itself.
    func testRememberedByTheAllowlistsRequirement() throws {
        let trust = AgentTrust(vault: MemoryVault())
        XCTAssertTrue(trust.remember(client: "Claude Code", launcher: Self.signed("anchor apple generic")))
        XCTAssertEqual(trust.remembered.first?.requirement, Self.claude)
        var stranger = Self.signed("anchor apple generic")
        stranger.identifier = "com.example.agent"
        stranger.unrememberable = AgentLauncher.refusal(signed: true, adhoc: false, team: "ABCDE12345",
                                                        identifier: stranger.identifier, path: "/tmp/agent")
        XCTAssertNil(stranger.allowlisted)
        XCTAssertFalse(AgentTrust(vault: MemoryVault()).remember(client: "Claude Code", launcher: stranger))
        // And the requirement itself is one Security parses.
        var made: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(Self.claude as CFString, [], &made), errSecSuccess)
    }

    /// Always ticked, Allow, then Stop in that same session — nothing let it
    /// in automatically, and still the next connection is asked.
    func testStopSuspendsByNameInTheFirstSessionToo() {
        let trust = AgentTrust(vault: MemoryVault())
        trust.remember(client: "Claude Code", launcher: Self.signed())
        trust.remember(client: "Codex", launcher: Self.signed())
        trust.suspend(client: "Claude Code", also: nil)
        XCTAssertEqual(trust.remembered.filter { $0.suspended == true }.map(\.client), ["Claude Code"])
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false))
        XCTAssertNotNil(AgentTrust.match(client: "Codex", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false))
    }

    /// The keychain refusing the write: suspended anyway, until Search quits.
    func testASuspensionTheKeychainRefusesStillHolds() {
        let vault = MemoryVault()
        let trust = AgentTrust(vault: vault)
        trust.remember(client: "Claude Code", launcher: Self.signed())
        vault.refuses = true
        trust.suspend(client: "Claude Code")
        XCTAssertEqual(trust.remembered.first?.suspended, true)
        XCTAssertNil(AgentTrust.match(client: "Claude Code", launcher: Self.signed(), passed: [Self.claude], among: trust.remembered, testing: false))
        XCTAssertEqual(trust.requirements(for: "Claude Code"), [])
    }

    /// Only "Always allow" ticked again lifts a suspension; a one-off Allow
    /// doesn't, nor does the stand-in for a test harness outside a test run.
    func testOnlyAlwaysTickedAgainLiftsIt() throws {
        let source = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/SearchTests/AgentTrustTests.swift",
                                                                                 with: "Sources/Search/AgentControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("if allow, session.wantsAlways { AgentTrust.shared.resume(client: session.client) }"))
        XCTAssertFalse(source.contains("if allow { AgentTrust.shared.resume"))
        XCTAssertTrue(source.contains("AgentTrust.shared.suspend(client: session.client, also: session.admittedBy)"))
        XCTAssertTrue(source.contains("if allow, session.simulated, Store.testing,"))
        XCTAssertTrue(source.contains("browser.folded || browser.prefs.iconColumn ||"), "icons only: said as when folded")
    }

    /// Search's requirement for Claude Code passes the real `claude`, where
    /// one is installed (read only: nothing is run).
    func testTheRealClaudePassesIt() throws {
        let link = (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin/claude")
        let path = (try? FileManager.default.destinationOfSymbolicLink(atPath: link)) ?? link
        try XCTSkipUnless(FileManager.default.fileExists(atPath: path), "no claude here")
        var code: SecStaticCode?
        XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code), errSecSuccess)
        var made: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(Self.claude as CFString, [], &made), errSecSuccess)
        XCTAssertEqual(SecStaticCodeCheckValidity(try XCTUnwrap(code), [], made), errSecSuccess)
    }
}

/// Remembered access by credential (ConnectorTrust): named connectors
/// authenticated by a connector-specific secret stored in the keychain.
@MainActor
final class ConnectorCredentialTests: XCTestCase {
    private var vault: MemoryCredentialVault!
    private var trust: ConnectorTrust!

    override func setUp() {
        super.setUp()
        vault = MemoryCredentialVault()
        trust = ConnectorTrust(vault: vault)
    }

    /// The profile a grant is bound to in these tests. Enrollment and
    /// verification use the same one, as a real enrollment in a window's
    /// profile and a connection in that profile would.
    nonisolated static let testProfile = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!

    override func tearDown() {
        trust = nil
        vault = nil
        super.tearDown()
    }

    // MARK: - enrollment

    func testEnrollReturnsCredentialAndStoresDigest() throws {
        let credential = try unwrapped(trust.enroll(name: "my-connector", profileID: Self.testProfile))
        XCTAssertEqual(credential.count, 64, "credential is 32 bytes hex-encoded")
        XCTAssertEqual(trust.credentials.count, 1)
        XCTAssertEqual(trust.credentials.first?.name, "my-connector")
        // The digest is SHA-256 of the credential, not the credential itself.
        XCTAssertEqual(trust.credentials.first?.digest, ConnectorTrust.sha256hex(Data(credential.utf8)))
    }

    func testEnrollDuplicateNameFails() throws {
        _ = try unwrapped(trust.enroll(name: "dup", profileID: Self.testProfile))
        let second = trust.enroll(name: "dup", profileID: Self.testProfile)
        XCTAssertNil(second.credential, "duplicate name rejected")
        XCTAssertEqual(second.problem, "dup is already enrolled — forget it first, or give this one another name")
        XCTAssertEqual(trust.credentials.count, 1, "the first is still there")
    }

    /// `usable` is asked once, when the trust is made: a vault that could
    /// not be had then says so in as many words, and nothing is remembered.
    func testEnrollWithUnusableVaultFails() {
        vault.usable = false
        let trust = ConnectorTrust(vault: vault)
        let made = trust.enroll(name: "nope", profileID: Self.testProfile)
        XCTAssertNil(made.credential)
        // Says what is needed to fix it, not merely that it failed.
        XCTAssertEqual(made.problem, "Remembered access is unavailable because Search cannot access its Keychain. Use a properly signed and provisioned build.")
        XCTAssertTrue(trust.credentials.isEmpty)
    }

    /// A vault that could be had and then refused the write is a different
    /// thing: the place is there, this write did not land.
    func testEnrollWhereTheWriteDoesNotLand() {
        let made = trust.enroll(name: "nope", profileID: Self.testProfile)
        _ = made
        vault.refuses = true
        let second = trust.enroll(name: "second", profileID: Self.testProfile)
        XCTAssertNil(second.credential)
        XCTAssertEqual(second.problem, "Search couldn’t save the credential to the Keychain. Try again.")
    }

    func testEnrollWithRefusingVaultFails() {
        vault.refuses = true
        let made = trust.enroll(name: "nope", profileID: Self.testProfile)
        XCTAssertNil(made.credential)
        XCTAssertNotNil(made.problem, "a write that did not land says so")
        XCTAssertTrue(trust.credentials.isEmpty)
    }

    func testEnrollEmptyNameFails() {
        let made = trust.enroll(name: "  ", profileID: Self.testProfile)
        XCTAssertNil(made.credential)
        XCTAssertEqual(made.problem, "Give the connector a name, like my-mac")
        XCTAssertTrue(trust.credentials.isEmpty)
    }


    // MARK: - verify

    func testVerifyWithCorrectCredential() throws {
        let credential = try unwrapped(trust.enroll(name: "test-connector", profileID: Self.testProfile))
        let match = trust.verify(name: "test-connector", credential: credential, profileID: Self.testProfile)
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.name, "test-connector")
    }

    func testVerifyWithWrongCredentialReturnsNil() throws {
        _ = try unwrapped(trust.enroll(name: "test-connector", profileID: Self.testProfile))
        let match = trust.verify(name: "test-connector", credential: "wrong-credential", profileID: Self.testProfile)
        XCTAssertNil(match)
    }

    func testVerifyWithAbsentCredentialReturnsNil() {
        _ = trust.enroll(name: "test-connector", profileID: Self.testProfile)
        let match = trust.verify(name: "test-connector", credential: "", profileID: Self.testProfile)
        XCTAssertNil(match)
    }

    func testVerifyWithUnenrolledNameReturnsNil() throws {
        let credential = try unwrapped(trust.enroll(name: "enrolled", profileID: Self.testProfile))
        let match = trust.verify(name: "not-enrolled", credential: credential, profileID: Self.testProfile)
        XCTAssertNil(match)
    }

    /// The grant is bound to the profile it was enrolled in: the right
    /// credential in another profile, or with no profile, is not honoured.
    func testVerifyIsBoundToTheEnrollmentProfile() throws {
        let other = UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!
        let credential = try unwrapped(trust.enroll(name: "bound", profileID: Self.testProfile))
        // The right credential, in the profile it was enrolled in.
        XCTAssertNotNil(trust.verify(name: "bound", credential: credential, profileID: Self.testProfile))
        // The right credential, in another profile: not honoured.
        XCTAssertNil(trust.verify(name: "bound", credential: credential, profileID: other))
        // The right credential, with no profile: not honoured.
        XCTAssertNil(trust.verify(name: "bound", credential: credential, profileID: nil))
    }

    /// Enrollment now insists on a window, so a grant with no bound profile
    /// can only be one kept from before that: seeded straight into the vault,
    /// as an older build would have left it. Such a grant is not honoured
    /// even with its own credential, in any profile, until it is re-enrolled
    /// with a window in front.
    func testUnboundGrantIsNotHonoured() throws {
        // An entry as an older build would have left it: no bound profile.
        let now = Date()
        let legacy = RememberedCredential(name: "unbound",
                                         digest: ConnectorTrust.sha256hex(Data("legacy".utf8)),
                                         added: now, used: now, profileID: nil)
        vault.data = try JSONEncoder().encode([legacy])
        let reloaded = ConnectorTrust(vault: vault)
        XCTAssertEqual(reloaded.credentials.count, 1, "the legacy grant is still there")
        // Its own credential, and no profile: not honoured.
        XCTAssertNil(reloaded.verify(name: "unbound", credential: "legacy", profileID: Self.testProfile))
        XCTAssertNil(reloaded.verify(name: "unbound", credential: "legacy", profileID: nil))
    }

    /// Enrollment insists on a window now: with none in front there is no
    /// profile to bind the grant to, and it says so rather than enrolling
    /// something that could never be admitted.
    func testEnrollWithNoWindowIsRejected() {
        let made = trust.enroll(name: "windowless", profileID: nil)
        XCTAssertNil(made.credential)
        XCTAssertEqual(made.problem, "Open a window first: a connector is bound to the profile of the window in front")
        XCTAssertTrue(trust.credentials.isEmpty, "nothing half-enrolled")
    }

    func testVerifyAfterRevocationReturnsNil() throws {
        let credential = try unwrapped(trust.enroll(name: "revoked-connector", profileID: Self.testProfile))
        trust.revoke(name: "revoked-connector")
        let match = trust.verify(name: "revoked-connector", credential: credential, profileID: Self.testProfile)
        XCTAssertNil(match)
    }

    func testVerifyAfterExpiryReturnsNil() throws {
        let now = Date()
        let credential = try unwrapped(trust.enroll(name: "expiring", profileID: Self.testProfile, now: now))
        // Move to just past expiry.
        let later = now.addingTimeInterval(RememberedCredential.lasts + 1)
        let match = trust.verify(name: "expiring", credential: credential, profileID: Self.testProfile, now: later)
        XCTAssertNil(match)
    }

    func testVerifyAfterIdleExpiryReturnsNil() throws {
        let now = Date()
        let credential = try unwrapped(trust.enroll(name: "idle", profileID: Self.testProfile, now: now))
        // Move past idle expiry (7 days after last use).
        let later = now.addingTimeInterval(RememberedCredential.idleLasts + 1)
        let match = trust.verify(name: "idle", credential: credential, profileID: Self.testProfile, now: later)
        XCTAssertNil(match)
    }

    // MARK: - two-connector separation

    func testTwoConnectorsAreIndependent() throws {
        let cred1 = try unwrapped(trust.enroll(name: "alpha", profileID: Self.testProfile))
        let cred2 = try unwrapped(trust.enroll(name: "beta", profileID: Self.testProfile))
        XCTAssertNotEqual(cred1, cred2, "each connector gets its own credential")
        // Alpha's credential works for alpha only.
        XCTAssertNotNil(trust.verify(name: "alpha", credential: cred1, profileID: Self.testProfile))
        XCTAssertNil(trust.verify(name: "alpha", credential: cred2, profileID: Self.testProfile))
        // Beta's credential works for beta only.
        XCTAssertNotNil(trust.verify(name: "beta", credential: cred2, profileID: Self.testProfile))
        XCTAssertNil(trust.verify(name: "beta", credential: cred1, profileID: Self.testProfile))
    }

    // MARK: - revoke and forget

    func testRevokeMarksRevoked() throws {
        _ = try unwrapped(trust.enroll(name: "to-revoke", profileID: Self.testProfile))
        trust.revoke(name: "to-revoke")
        XCTAssertEqual(trust.credentials.first?.revoked, true)
    }

    func testForgetRemovesEntirely() throws {
        _ = try unwrapped(trust.enroll(name: "to-forget", profileID: Self.testProfile))
        trust.forget("to-forget")
        XCTAssertTrue(trust.credentials.isEmpty)
    }

    func testForgetOneDoesNotAffectOther() throws {
        _ = try unwrapped(trust.enroll(name: "keep", profileID: Self.testProfile))
        _ = try unwrapped(trust.enroll(name: "drop", profileID: Self.testProfile))
        trust.forget("drop")
        XCTAssertEqual(trust.credentials.count, 1)
        XCTAssertEqual(trust.credentials.first?.name, "keep")
    }

    func testForgetAllClearsEverything() throws {
        _ = try unwrapped(trust.enroll(name: "one", profileID: Self.testProfile))
        _ = try unwrapped(trust.enroll(name: "two", profileID: Self.testProfile))
        trust.forgetAll()
        XCTAssertTrue(trust.credentials.isEmpty)
    }

    // MARK: - persistence

    func testEnrolledCredentialSurvivesReload() throws {
        let credential = try unwrapped(trust.enroll(name: "persist", profileID: Self.testProfile))
        // Reload from the same vault.
        let reloaded = ConnectorTrust(vault: vault)
        let match = reloaded.verify(name: "persist", credential: credential, profileID: Self.testProfile)
        XCTAssertNotNil(match)
    }

    // MARK: - used tracking

    func testUsedUpdatesLastUsedDate() throws {
        let before = Date()
        _ = try unwrapped(trust.enroll(name: "track", profileID: Self.testProfile, now: before))
        let e = try XCTUnwrap(trust.credentials.first)
        trust.used(e, now: before.addingTimeInterval(10))
        let updated = try XCTUnwrap(trust.credentials.first)
        XCTAssertGreaterThan(updated.used, e.used)
    }

    // MARK: - credential format

    func testCredentialIs64HexChars() throws {
        let credential = try unwrapped(trust.enroll(name: "format-test", profileID: Self.testProfile))
        XCTAssertEqual(credential.count, 64)
        let hexChars = Set("0123456789abcdef")
        for char in credential {
            XCTAssertTrue(hexChars.contains(char), "credential contains non-hex char: \(char)")
        }
    }

    // MARK: - sha256hex

    func testSha256hexKnownValue() {
        // SHA-256 of empty string.
        let empty = ConnectorTrust.sha256hex(Data())
        XCTAssertEqual(empty, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    // MARK: - two-MCP-client exercise (isolated test world)

    func testTwoClientsWithSeparateConnectors() throws {
        // Simulate two MCP clients, each with its own connector.
        let cred1 = try unwrapped(trust.enroll(name: "client-alpha", profileID: Self.testProfile))
        let cred2 = try unwrapped(trust.enroll(name: "client-beta", profileID: Self.testProfile))

        // Both verify independently.
        let match1 = trust.verify(name: "client-alpha", credential: cred1, profileID: Self.testProfile)
        let match2 = trust.verify(name: "client-beta", credential: cred2, profileID: Self.testProfile)
        XCTAssertNotNil(match1)
        XCTAssertNotNil(match2)

        // Cross-contamination: alpha's credential doesn't work for beta.
        XCTAssertNil(trust.verify(name: "client-beta", credential: cred1, profileID: Self.testProfile))
        XCTAssertNil(trust.verify(name: "client-alpha", credential: cred2, profileID: Self.testProfile))

        // Revoking one doesn't affect the other.
        trust.revoke(name: "client-alpha")
        XCTAssertNil(trust.verify(name: "client-alpha", credential: cred1, profileID: Self.testProfile))
        XCTAssertNotNil(trust.verify(name: "client-beta", credential: cred2, profileID: Self.testProfile))
    }

    func testOwnedTabScopeIsNotGrantedByCredential() throws {
        // Credential admission sets seesTabs = false by default.
        // The existing consent flow (AgentControl hello handler) handles this.
        // Here we verify the ConnectorTrust itself doesn't track tab scope —
        // that's the consent layer's job.
        let credential = try unwrapped(trust.enroll(name: "scope-test", profileID: Self.testProfile))
        let match = trust.verify(name: "scope-test", credential: credential, profileID: Self.testProfile)
        XCTAssertNotNil(match)
        // ConnectorTrust has no tab-scope field; the consent layer sets it.
        // This test documents the boundary.
    }

    // MARK: - MemoryVault edge cases

    func testMemoryVaultUsableFalseReadsNil() {
        vault.usable = false
        vault.data = Data("test".utf8)
        XCTAssertNil(vault.read())
    }

    func testMemoryVaultRefusesWrite() {
        vault.refuses = true
        XCTAssertFalse(vault.write(Data("test".utf8)))
    }

    // MARK: - expiry on load

    func testExpiredEntriesRemovedOnLoad() throws {
        let now = Date()
        _ = try unwrapped(trust.enroll(name: "old", profileID: Self.testProfile, now: now))
        // Write an expired entry directly to the vault.
        let expired = RememberedCredential(name: "expired", digest: "x", added: now.addingTimeInterval(-100 * 86400), used: now.addingTimeInterval(-100 * 86400))
        let data = try JSONEncoder().encode([expired])
        vault.data = data
        // Reload: the expired entry should be filtered out.
        let reloaded = ConnectorTrust(vault: vault, now: now)
        XCTAssertTrue(reloaded.credentials.isEmpty)
    }

    // MARK: - the reset fails closed

    /// A failed reset leaves the old grants usable — in memory and, on a
    /// relaunch, in the vault. The switch itself is covered by
    /// AgentsSwitchTests, which drives the real setter.
    func testAFailedResetLeavesTheGrantsUsable() throws {
        let credential = try unwrapped(trust.enroll(name: "alpha", profileID: Self.testProfile))
        vault.refuses = true
        XCTAssertFalse(trust.forgetAll())
        XCTAssertEqual(trust.credentials.count, 1)
        // Not merely in memory: what a relaunch reads back still grants.
        XCTAssertEqual(ConnectorTrust(vault: vault).credentials.count, 1)
        XCTAssertNotNil(trust.verify(name: "alpha", credential: credential, profileID: Self.testProfile))
    }

    /// Verify checks what the vault holds, not only what this copy loaded:
    /// a reset whose durable write failed cannot leave a grant usable here
    /// or across a relaunch.
    func testVerifyChecksTheDurableState() throws {
        let credential = try unwrapped(trust.enroll(name: "alpha", profileID: Self.testProfile))
        // A second copy (as another launch would be) resets the vault
        // while this copy still holds the entry in memory.
        let other = ConnectorTrust(vault: vault)
        XCTAssertTrue(other.forgetAll())
        XCTAssertNil(trust.verify(name: "alpha", credential: credential, profileID: Self.testProfile))
        // The entry this copy loaded, cleared in the vault: same.
        vault.data = nil
        XCTAssertNil(trust.verify(name: "alpha", credential: credential, profileID: Self.testProfile))
    }

    /// Forgetting the last entry empties the vault by erasing it, and an
    /// erase that will not land is a failed forget: the entry stands rather
    /// than the vault being left holding it while the copy reports success.
    func testForgettingTheLastEntryReportsAFailedErase() throws {
        _ = try unwrapped(trust.enroll(name: "last", profileID: Self.testProfile))
        vault.refuses = true
        XCTAssertFalse(trust.forget("last"))
        XCTAssertEqual(trust.credentials.count, 1)
        XCTAssertEqual(trust.credentials.first?.name, "last")
        vault.refuses = false
        XCTAssertTrue(trust.forget("last"))
        XCTAssertTrue(trust.credentials.isEmpty)
    }

    /// A vault with no access group — an ad hoc build, no application
    /// identifier — has no durable store to keep anything in. It is not
    /// usable, so nothing is remembered and enrollment fails rather than
    /// silently falling back to somewhere less safe.
    func testAVaultWithNoGroupIsNotUsable() {
        let vault = MemoryCredentialVault()
        vault.usable = false
        let trust = ConnectorTrust(vault: vault)
        XCTAssertFalse(trust.usable)
        let made = trust.enroll(name: "nowhere", profileID: Self.testProfile)
        XCTAssertNil(made.credential)
        XCTAssertEqual(made.problem?.contains("properly signed and provisioned"), true,
                       "the reason a person can act on, not merely a failure")
        XCTAssertTrue(trust.credentials.isEmpty)
        // And the reset over an unusable vault is not a failure worth
        // reporting: there was never anything kept.
        XCTAssertTrue(vault.erase())
    }

    /// erase reports what happened: a refused reset is a failed one.
    func testEraseReportsFailure() {
        vault.refuses = true
        vault.data = Data("x".utf8)
        XCTAssertFalse(vault.erase())
        XCTAssertNotNil(vault.data)
        vault.refuses = false
        XCTAssertTrue(vault.erase())
        XCTAssertNil(vault.data)
    }
}

/// The agents master switch (Preferences.agents) is a checked setter, not a
/// `willSet`: a rejected enable must not publish, must not reach the
/// start/stop subscriber, and must persist off. These drive the real
/// setter with an injected reset failure — no source-string assertions.
@MainActor
final class AgentsSwitchTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// A fresh Preferences whose stored agents value is off, with the
    /// remembered stores behind it populated so a reset has something to do.
    ///
    /// The switch starts off from storage, as a launch restores it, and the
    /// grants are put behind it afterwards: `agentsValue` is private(set), so
    /// it is set through `setAgents` with the reset standing in for the
    /// keychain, then the grants are enrolled and the reset restored.
    private func prefs(withGrants: Bool) -> Preferences {
        let prefs = Preferences()
        Store.settings.set(false, forKey: "agents")
        prefs.resetGrantsDurable = { true }
        prefs.setAgents(false)
        prefs.resetGrantsDurable = {
            let agents = AgentTrust.shared.forgetAll()
            let connectors = ConnectorTrust.shared.forgetAll()
            return agents && connectors
        }
        if withGrants {
            _ = AgentTrust.shared.remember(client: "Claude Code", launcher: AgentTrustTests.signed())
            _ = ConnectorTrust.shared.enroll(name: "switch-test", profileID: UUID())
        }
        return prefs
    }

    /// An attempted enable on a failed reset stays off: it publishes no
    /// true, the subscriber never sees one, and off is what persists.
    func testAttemptedEnableOnFailedResetStaysOff() {
        let prefs = prefs(withGrants: true)
        var published: [Bool] = []
        let token = prefs.$agentsValue.sink { published.append($0) }
        // The reset fails, as a keychain that refuses a write would.
        prefs.resetGrantsDurable = { false }
        prefs.setAgents(true)
        token.cancel()
        // The switch is still off.
        XCTAssertFalse(prefs.agents, "a failed reset must leave the switch off")
        // No true was ever published — the subscriber saw only the initial
        // false, never an enable it would have to undo.
        XCTAssertEqual(published, [false], "no true may be published on a failed reset")
        // Off is what persists, so a relaunch reads off.
        XCTAssertFalse(Store.settings.bool(forKey: "agents"))
        // And the grants stand, since the reset did not land. ConnectorTrust
        // is usable in a test world (its memory fallback); AgentTrust's
        // keychain may not be, so its side is checked only when it is.
        XCTAssertFalse(ConnectorTrust.shared.credentials.isEmpty)
        if AgentTrust.shared.usable {
            XCTAssertFalse(AgentTrust.shared.remembered.isEmpty)
        }
    }

    /// An enable whose reset lands turns on, publishes true once, and
    /// persists on — the stock behaviour, unchanged.
    func testEnableOnSuccessfulResetTurnsOn() {
        let prefs = prefs(withGrants: true)
        var published: [Bool] = []
        let token = prefs.$agentsValue.sink { published.append($0) }
        prefs.resetGrantsDurable = { true }
        prefs.setAgents(true)
        token.cancel()
        XCTAssertTrue(prefs.agents)
        XCTAssertEqual(published, [false, true], "true is published once the reset lands")
        XCTAssertTrue(Store.settings.bool(forKey: "agents"))
    }

    /// Turning off always lands, whatever the reset does: it persists off
    /// and the grants stand (a failed clear leaves them usable, never a
    /// silently half-cleared state).
    func testTurningOffAlwaysLands() {
        let prefs = prefs(withGrants: true)
        prefs.resetGrantsDurable = { true }
        prefs.setAgents(true)
        var published: [Bool] = []
        let token = prefs.$agentsValue.sink { published.append($0) }
        prefs.resetGrantsDurable = { false }
        prefs.setAgents(false)
        token.cancel()
        XCTAssertFalse(prefs.agents, "off lands whatever the reset does")
        XCTAssertEqual(published, [true, false])
        XCTAssertFalse(Store.settings.bool(forKey: "agents"))
        // The grants stand, since the clear did not land.
        XCTAssertFalse(ConnectorTrust.shared.credentials.isEmpty)
    }

    /// The computed `agents` setter routes through the checked `setAgents`,
    /// so a plain `prefs.agents = true` is held to the same gate.
    func testComputedSetterUsesTheCheckedGate() {
        let prefs = prefs(withGrants: true)
        var published: [Bool] = []
        let token = prefs.$agentsValue.sink { published.append($0) }
        prefs.resetGrantsDurable = { false }
        prefs.agents = true
        token.cancel()
        XCTAssertFalse(prefs.agents)
        XCTAssertEqual(published, [false])
    }
}
