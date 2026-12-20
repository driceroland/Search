import AppKit
import XCTest
@testable import Search

/// Idea 1633: every update lost some or all tabs of one or more of three
/// spaces. An update is a quit (Restart to Update, or the next ⌘Q) and a
/// launch of the new build. These go through what a quit writes
/// (Browsers.flush, as applicationWillTerminate) and what a launch reads,
/// with three spaces of loose tabs and pins, and check every space keeps
/// every tab, whichever spaces were brought into memory before the quit.
@MainActor
final class UpdateQuitTabsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var made: [Browser] = []
    private var restorePrefs: (() -> Void)?

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.usesSpaces, prefs.tabLife, prefs.sharesPins)
        restorePrefs = { (prefs.usesSpaces, prefs.tabLife, prefs.sharesPins) = before }
        prefs.usesSpaces = true
        prefs.tabLife = .never
        prefs.sharesPins = false
    }

    override func tearDown() {
        for browser in made {
            browser.closeAll()
        }
        made = []
        restorePrefs?()
        super.tearDown()
    }

    /// The first window of a launch: the session files' (record nil).
    private func launch() -> Browser {
        let browser = Browser(record: nil)
        made.append(browser)
        return browser
    }

    /// What applicationWillTerminate does for this window, then the app gone.
    private func quit(_ browser: Browser) {
        browser.flushSession()
        Disk.drain()
        browser.closeAll()
    }

    private func open(_ urls: [String], in browser: Browser) {
        for url in urls {
            if browser.tabs.last?.isBlank == false || browser.tabs.last?.pin != nil {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: url)!, title: url)
        }
        browser.writeSession(now: true)
    }

    /// A space's file, by address. The first space's is shared with the
    /// other suites of the run, so a space is checked for holding its tabs
    /// (none lost), not for holding only them.
    private func saved(_ space: UUID) -> [String] {
        Session.read(space: space).tabs.map(\.url)
    }

    /// Three spaces, each with a pin and loose tabs, written as a running
    /// Search writes them; the home space on screen at the quit.
    private func seed() -> (home: UUID, spaces: [UUID: [String]]) {
        let first = launch()
        let home = first.spaceID
        var spaces: [UUID: [String]] = [:]
        for (n, name) in ["Work", "Study"].enumerated() {
            first.addSpace(named: "\(name) \(UUID().uuidString.prefix(4))")
            let urls = (0..<3).map { "https://s\(n)-t\($0).example/" }
            open(urls, in: first)
            first.pin(try! XCTUnwrap(first.tabs.first { $0.address?.absoluteString == urls[0] }))
            first.writeSession(now: true)
            spaces[first.spaceID] = urls
        }
        first.switchSpace(to: home)
        let homeURLs = ["https://home-a.example/", "https://home-b.example/"]
        open(homeURLs, in: first)
        spaces[home] = homeURLs
        quit(first)
        for (space, urls) in spaces {
            XCTAssertTrue(Set(urls).isSubset(of: saved(space)), "seeded \(space)")
        }
        return (home, spaces)
    }

    /// Quit right after a launch, before the other spaces were brought into
    /// memory (Restart to Update soon after opening, or a window never
    /// shown): no space's file changes.
    func testQuitBeforeOtherSpacesLoadKeepsThem() {
        let (_, spaces) = seed()
        let second = launch()
        quit(second)
        for (space, urls) in spaces {
            XCTAssertTrue(Set(urls).isSubset(of: saved(space)), "after a quick quit: \(space)")
        }
        // And a third launch has them all in memory.
        let third = launch()
        third.preloadSpaces()
        for (space, urls) in spaces where space != third.spaceID {
            let row = third.parked[space]?.tabs.compactMap { ($0.pending ?? $0.address)?.absoluteString } ?? []
            XCTAssertEqual(Set(row), Set(urls), "loaded \(space)")
        }
        quit(third)
    }

    /// Quit with every space in memory (as after the window was shown a
    /// moment), and again after going to each: nothing lost.
    func testQuitWithEverySpaceLoadedKeepsThem() {
        let (home, spaces) = seed()
        let second = launch()
        second.preloadSpaces()
        quit(second)
        for (space, urls) in spaces {
            XCTAssertTrue(Set(urls).isSubset(of: saved(space)), "after a quit with all loaded: \(space)")
        }
        let third = launch()
        third.preloadSpaces()
        for space in spaces.keys where space != home {
            third.switchSpace(to: space)
        }
        third.switchSpace(to: home)
        quit(third)
        for (space, urls) in spaces {
            XCTAssertTrue(Set(urls).isSubset(of: saved(space)), "after going to each: \(space)")
        }
    }

    /// A row parked in memory holds a tab its file doesn't (an import put
    /// it there, asleep): the quit writes it, and the next launch has it.
    /// Before, the quit wrote only the space on screen.
    func testATabOnlyInAParkedRowIsWrittenAtQuit() throws {
        let (home, spaces) = seed()
        let second = launch()
        XCTAssertEqual(second.spaceID, home)
        second.preloadSpaces()
        let other = try XCTUnwrap(spaces.keys.first { $0 != home })
        let extra = Tab(space: other)
        extra.restore(url: URL(string: "https://brought-in.example/")!, title: "Brought in")
        second.parked[other]?.tabs.append(extra)
        quit(second)
        XCTAssertEqual(Set(saved(other)), Set(spaces[other]! + ["https://brought-in.example/"]))
        let third = launch()
        third.preloadSpaces()
        let row = third.parked[other]?.tabs.compactMap { ($0.pending ?? $0.address)?.absoluteString } ?? []
        XCTAssertTrue(row.contains("https://brought-in.example/"), "\(row)")
        quit(third)
    }

    /// A parked row that is empty in memory, while its file has tabs, is
    /// never written over the file at the quit: nothing you closed empties
    /// a row without writing it there and then.
    func testAnEmptyParkedRowNeverEmptiesItsFileAtQuit() throws {
        let (home, spaces) = seed()
        let second = launch()
        second.preloadSpaces()
        let other = try XCTUnwrap(spaces.keys.first { $0 != home })
        second.parked[other] = Parked(tabs: [], active: nil, splits: [])
        quit(second)
        XCTAssertEqual(Set(saved(other)), Set(spaces[other]!))
    }
}
