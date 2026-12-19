import XCTest
@testable import Search

/// Restart to Update comes back (Relaunch.swift, idea 1599). The command is
/// checked as built, and the shell's script is run for real with a stand-in
/// for `open` that only writes down that it was called: no app is opened.
/// The whole relaunch, swap included, is Tests/relaunch_probe.sh.
final class RelaunchTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("relaunch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testOpenCarriesOnlyTheTestRunsVariables() {
        XCTAssertEqual(
            Relaunch.open(bundle: "/Applications/Search.app", environment: ["HOME": "/Users/x", "PATH": "/bin"]),
            ["/usr/bin/open", "/Applications/Search.app"]
        )
        XCTAssertEqual(
            Relaunch.open(
                bundle: "/A/Search App.app",
                environment: ["SEARCH_PROBE": "w 1", "SEARCH_FEED": "file:///f", "OTHER": "x"]
            ),
            ["/usr/bin/open", "--env", "SEARCH_PROBE=w 1", "--env", "SEARCH_FEED=file:///f", "/A/Search App.app"]
        )
    }

    func testArgumentsPassEverythingAsArgumentsNotScript() {
        let open = ["/usr/bin/open", "/Apps/Se$(arch)arch \"x\".app"]
        let arguments = Relaunch.arguments(pid: 4242, bundleIdentifier: "com.officecommun.search", open: open)
        XCTAssertEqual(arguments, ["-c", Relaunch.script, "sh", "4242", "com.officecommun.search"] + open)
        // Nothing from the bundle's path ever lands in the script itself.
        XCTAssertFalse(Relaunch.script.contains("Apps"))
        XCTAssertEqual(Relaunch.arguments(pid: 1, bundleIdentifier: nil, open: ["/usr/bin/true"])[4], "")
    }

    /// The shell opens only once the process is gone.
    func testWaitsForTheProcessToEnd() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["1"]
        try sleeper.run()
        let started = Date()
        let (status, calls) = try run(pid: sleeper.processIdentifier, id: "", failures: 0)
        XCTAssertEqual(status, 0)
        XCTAssertEqual(calls.count, 1)
        XCTAssertFalse(sleeper.isRunning)
        XCTAssertGreaterThanOrEqual(calls[0].timeIntervalSince(started), 0.9)
    }

    /// `open` failing (the -600 of idea 1599) is tried again, and it stops
    /// once `open` works when there is no identifier to look for.
    func testRetriesAFailedOpen() throws {
        let (status, calls) = try run(pid: try gonePid(), id: "", failures: 2)
        XCTAssertEqual(status, 0)
        XCTAssertEqual(calls.count, 3)
    }

    /// An app LaunchServices never lists again is opened five times at
    /// most, then the shell gives up.
    func testGivesUpAfterFiveTries() throws {
        let (status, calls) = try run(
            pid: try gonePid(),
            id: "com.officecommun.search.never-\(UUID().uuidString)",
            failures: 0
        )
        XCTAssertEqual(status, 1)
        XCTAssertEqual(calls.count, 5)
    }

    // MARK: -

    /// A pid that was a process a moment ago and is no longer.
    private func gonePid() throws -> Int32 {
        let done = Process()
        done.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try done.run()
        done.waitUntilExit()
        return done.processIdentifier
    }

    /// Runs the script with a stand-in `open` that fails `failures` times,
    /// and returns the shell's status and when each call came.
    private func run(pid: Int32, id: String, failures: Int) throws -> (Int32, [Date]) {
        let log = folder.appendingPathComponent("calls")
        let count = folder.appendingPathComponent("count")
        let opener = folder.appendingPathComponent("open")
        try """
        #!/bin/sh
        date +%s.%N >> "\(log.path)"
        n=$(cat "\(count.path)" 2>/dev/null || echo 0); echo $((n+1)) > "\(count.path)"
        [ "$n" -ge \(failures) ]
        """.write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = Relaunch.arguments(pid: pid, bundleIdentifier: id, open: [opener.path])
        try shell.run()
        shell.waitUntilExit()
        let calls = (try? String(contentsOf: log, encoding: .utf8))?
            .split(separator: "\n").compactMap { Double($0).map(Date.init(timeIntervalSince1970:)) } ?? []
        return (shell.terminationStatus, calls)
    }
}
