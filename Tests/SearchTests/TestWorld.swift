import Foundation
import XCTest
import NoWindows
@testable import Search

/// The unit tests' world: one for the whole run, in a temporary folder, and
/// gone when the run ends.
///
/// Store.world and Store.folder are read once, so every test of a run lives
/// in whichever world was asked for first — the run is one world however
/// many test classes name their own. It used to be a folder under
/// ~/Library/Application Support, "Search (<first class>-<pid>)", left
/// behind by every run. And since no test brings back last launch's windows,
/// the run never left "launching": each Browsers.save() wrote the windows
/// open and then everything already in windows.json again (see
/// Browsers.save), so the file doubled up from save to save — 42,970 records
/// of 19 windows, 8 MB rewritten on every change, a test that takes 2 s
/// alone taking 30 min, and every other write behind it on the Disk queue
/// late enough to fail tests that read a file back.
///
/// Every test class that needs the world calls `TestWorld.enter()` in its
/// class setUp, in place of setting SEARCH_PROBE itself.
enum TestWorld {
    /// Where the run's home is: Store.folder is under it. In /tmp rather
    /// than the per-user temporary folder, whose long path would put the
    /// agent socket (Agent/agent.sock in Store.folder) past the 104 bytes a
    /// Unix socket's path can have.
    static let home = URL(fileURLWithPath: "/tmp/search-unit-\(getpid())", isDirectory: true)
    nonisolated(unsafe) private static var entered = false

    static func enter() {
        // Never a window on the person's screen (Tests/NoWindows). Already
        // in place since the bundle loaded; named here so it stays linked.
        NoWindowsInstall()
        guard !entered else { return }
        entered = true
        // Before anything reads Store: its folder is under this home, never
        // the person's own Library.
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("CFFIXED_USER_HOME", home.path, 1)
        setenv("SEARCH_PROBE", "unit-\(getpid())", 1)
        // The first Browser checks for updates. A real release arriving
        // mid-test can announce itself in the window under measurement.
        // Respect an explicit feed for tests of the updater itself.
        setenv("SEARCH_FEED", home.appendingPathComponent("appcast.json").absoluteString, 0)
        precondition(Store.testing && Store.folder.resolvingSymlinksInPath().path
                        .hasPrefix(home.resolvingSymlinksInPath().path + "/"),
                     "the unit tests' world must be in \(home.path), not \(Store.folder.path)")
        MainActor.assumeIsolated {
            // A clean windows.json, and last launch's windows brought back —
            // none — so saving writes the windows open and nothing more.
            try? FileManager.default.removeItem(at: Store.file("windows.json"))
            Browsers.restoreOnce()
        }
        XCTestObservationCenter.shared.addTestObserver(Cleanup.shared)
        sweepEarlierRuns()
    }

    /// The world removed once the run is over: its folder, and its settings,
    /// which macOS keeps in ~/Library/Preferences whatever the home.
    private final class Cleanup: NSObject, XCTestObservation {
        static let shared = Cleanup()

        /// A class done: the windows, pins and rows it left go, so the next
        /// starts as it does run alone. A pin one of them left (by
        /// ClosedWindowsHistoryTests) came first in every window made after
        /// it, and IconColumnTests and others counted one tab too many.
        func testSuiteDidFinish(_ testSuite: XCTestSuite) {
            guard testSuite.tests.contains(where: { $0 is XCTestCase }) else { return }
            MainActor.assumeIsolated {
                for browser in Browsers.all { Browsers.discard(browser) }
                Pins.forget(Space.firstID)
                Pins.forgetShared(of: Profile.personalID)
                Disk.drain()
                for name in (try? FileManager.default.contentsOfDirectory(atPath: Store.folder.path)) ?? []
                where name == "windows.json" || (name.hasPrefix("session") && name.hasSuffix(".json")) {
                    try? FileManager.default.removeItem(at: Store.file(name))
                }
            }
        }

        func testBundleDidFinish(_ testBundle: Bundle) {
            Disk.drain()
            try? FileManager.default.removeItem(at: home)
            if let world = Store.world {
                let suite = "com.officecommun.search.test.\(world)"
                UserDefaults.standard.removePersistentDomain(forName: suite)
                CFPreferencesAppSynchronize(suite as CFString)
                // The emptied file too, from the real home: this run's own.
                // cfprefsd writes the emptied domain back a moment later, so
                // removing it once left a 42-byte file behind most runs —
                // thousands of them. Removed until it stays gone.
                if let preferences {
                    let plist = preferences.appendingPathComponent("\(suite).plist")
                    var quiet = 0
                    for _ in 0..<30 where quiet < 5 {
                        if FileManager.default.fileExists(atPath: plist.path) {
                            try? FileManager.default.removeItem(at: plist)
                            quiet = 0
                        } else {
                            quiet += 1
                        }
                        Thread.sleep(forTimeInterval: 0.1)
                    }
                }
            }
        }
    }

    /// The real ~/Library/Preferences, whatever CFFIXED_USER_HOME says.
    private static var preferences: URL? {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: dir)).appendingPathComponent("Library/Preferences", isDirectory: true)
    }

    /// Settings files of earlier runs that never reached their cleanup (a
    /// crash, a run stopped by hand): com.officecommun.search.test.unit-<pid>
    /// whose process is gone. A run still going keeps its own.
    private static func sweepEarlierRuns() {
        guard let preferences,
              let names = try? FileManager.default.contentsOfDirectory(atPath: preferences.path) else { return }
        let prefix = "com.officecommun.search.test.unit-", suffix = ".plist"
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(suffix) {
            let digits = name.dropFirst(prefix.count).dropLast(suffix.count)
            guard let pid = pid_t(digits), String(pid) == digits, pid != getpid() else { continue }
            guard kill(pid, 0) != 0, errno == ESRCH else { continue }
            try? FileManager.default.removeItem(at: preferences.appendingPathComponent(name))
        }
    }
}
