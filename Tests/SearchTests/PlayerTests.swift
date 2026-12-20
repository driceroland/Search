import AppKit
import WebKit
import XCTest
@testable import Search

/// Which tab the player at the foot of the sidebar is for (Player.swift),
/// from the tabs' own sound and pause, without a page playing anything.
@MainActor
final class PlayerTests: XCTestCase {
    private var browser: Browser!
    private var sidebar = false
    private var shows = false

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        sidebar = browser.prefs.sidebar
        shows = browser.prefs.showsPlayer
        browser.prefs.sidebar = true
        browser.prefs.showsPlayer = true
    }

    override func tearDown() {
        browser.closeAll()
        browser.prefs.showsPlayer = shows
        browser.prefs.sidebar = sidebar
        browser = nil
    }

    private func tab(_ url: String) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(shy: false, configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        browser.prepare(tab)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }

    func testTheNewestOutOfSight() {
        let a = tab("https://a.example"), b = tab("https://b.example"), c = tab("https://c.example")
        browser.activeID = a.id
        a.noisy = true
        XCTAssertNil(browser.player, "Playing on screen: nothing to show")
        browser.activeID = b.id
        XCTAssertTrue(browser.player === a)
        c.noisy = true
        XCTAssertTrue(browser.player === c, "The newest to start")
        browser.activeID = c.id
        XCTAssertTrue(browser.player === a, "The newest one on screen: the one before")
        c.noisy = false
        browser.activeID = b.id
        XCTAssertTrue(browser.player === a, "The newest gone quiet: the one before")
        a.noisy = false
        XCTAssertNil(browser.player, "Nothing plays")
    }

    func testTwoRequestsForOneTabHoldItsRowUntilBothAnswer() {
        var holds = PlayerHolds()
        let a = UUID(), b = UUID()
        holds.begin(a)
        holds.begin(a)
        holds.begin(b)
        holds.end(a)
        XCTAssertTrue(holds.held(a))
        holds.end(b)
        XCTAssertFalse(holds.held(b), "Another tab need not wait")
        holds.end(a)
        XCTAssertFalse(holds.held(a))
    }

    /// The page has sound but no video. While WebKit looks, the music
    /// already playing in another tab keeps its row.
    func testAudioGetsItsRowWhenThereIsNothingToFloat() async throws {
        let prefs = browser.prefs
        let saved = (prefs.floatsOnLeave, prefs.floatStyle)
        defer { (prefs.floatsOnLeave, prefs.floatStyle) = saved }
        prefs.floatsOnLeave = true
        prefs.floatStyle = .search
        let music = tab("https://music.example"), audio = tab("https://audio.example"),
            other = tab("https://other.example")
        browser.activeID = audio.id
        music.noisy = true
        audio.noisy = true
        browser.select(other)
        XCTAssertTrue(browser.playerHolds.held(audio.id))
        XCTAssertEqual(browser.players.map(\.id), [music.id], "Only the tab just left waits")
        for _ in 0..<150 {
            if browser.player === audio {
                break
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(browser.players.map(\.id), [audio.id, music.id], "Both heard, newest first")
        XCTAssertNil(browser.floating)
    }

    func testPausedFromThePlayerStays() {
        let a = tab("https://a.example"), b = tab("https://b.example")
        browser.activeID = b.id
        a.noisy = true
        a.stilled = true
        a.noisy = false
        XCTAssertTrue(browser.player === a, "Paused from the player: kept, to play again")
        a.stilled = false
        XCTAssertNil(browser.player, "Put away: gone")
        a.noisy = true
        XCTAssertTrue(browser.player === a, "Playing again: back")
    }

    func testOnlyWithTheSwitchAndTheColumn() {
        let a = tab("https://a.example"), b = tab("https://b.example")
        browser.activeID = b.id
        a.noisy = true
        XCTAssertTrue(browser.player === a)
        browser.prefs.showsPlayer = false
        XCTAssertNil(browser.player, "The switch off")
        browser.prefs.showsPlayer = true
        browser.prefs.sidebar = false
        XCTAssertNil(browser.player, "The tabs across the top")
        browser.prefs.sidebar = true
        XCTAssertTrue(browser.player === a)
        browser.close(a)
        XCTAssertNil(browser.player, "A closed tab has nothing to show")
    }
}

/// Several tabs playing at once, as in idea 1332 (music, two videos one of
/// them pinned, a stream, one of them left in another space): every one out
/// of sight is listed, the newest first, not only the newest.
@MainActor
final class PlayerStackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testEveryTabPlayingOutOfSightIsListed() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let sidebar = browser.prefs.sidebar, shows = browser.prefs.showsPlayer
        let usesSpaces = browser.prefs.usesSpaces, spaces = browser.spaces
        defer {
            browser.closeAll()
            browser.prefs.sidebar = sidebar
            browser.prefs.showsPlayer = shows
            browser.prefs.usesSpaces = usesSpaces
            browser.spaces = spaces
        }
        browser.prefs.sidebar = true
        browser.prefs.showsPlayer = true
        browser.prefs.usesSpaces = true
        let first = browser.spaceID, second = UUID()
        browser.spaces = [Space(id: first, name: "First", colour: 0), Space(id: second, name: "Second", colour: 1)]
        browser.closeAll()
        browser.showRow([], active: nil, blank: true)

        func tab(_ url: String) -> Tab {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Tab(shy: false, configuration: configuration)
            tab.setAddressOptimistically(URL(string: url)!)
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            return tab
        }

        // Left playing in the first space.
        let stream = tab("https://stream.example")
        stream.noisy = true
        browser.switchSpace(to: second)
        XCTAssertEqual(browser.spaceID, second)
        let music = tab("https://music.example"), video = tab("https://video.example")
        let pinned = tab("https://pinned.example"), here = tab("https://here.example")
        browser.pin(pinned)
        browser.activeID = here.id
        music.noisy = true
        video.noisy = true
        pinned.noisy = true
        here.noisy = true

        XCTAssertEqual(
            browser.players.map(\.id),
            [pinned.id, video.id, music.id, stream.id],
            "Every tab playing but the one on screen, newest first"
        )
        XCTAssertTrue(browser.player === pinned, "The newest still leads")
        video.noisy = false
        XCTAssertEqual(browser.players.map(\.id), [pinned.id, music.id, stream.id])
        browser.prefs.showsPlayer = false
        XCTAssertTrue(browser.players.isEmpty, "The switch off")
    }
}

/// Profiles in one window (idea 1511): music left playing in one profile's
/// window keeps its row when a space of another profile is chosen, as
/// that profile's window takes the first one's place and tucks it behind;
/// a click on the row brings the first one back, at the tab.
@MainActor
final class PlayerOtherProfileTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testATabPlayingInATuckedProfileWindowKeepsItsRow() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let sidebar = prefs.sidebar, shows = prefs.showsPlayer, oneWindow = prefs.profilesInOneWindow
        let work = Profiles.shared.add(named: "Player Work")
        let previous = Front.shared.browser
        let personal = Browser(record: WindowRecord(space: Space.firstID))
        let other = Browser(record: WindowRecord(space: work.home))
        defer {
            personal.closeAll()
            other.closeAll()
            Browsers.discard(other)
            Browsers.discard(personal)
            Front.shared.set(previous)
            Profiles.shared.delete(work.id)
            prefs.sidebar = sidebar
            prefs.showsPlayer = shows
            prefs.profilesInOneWindow = oneWindow
        }
        prefs.sidebar = true
        prefs.showsPlayer = true
        prefs.profilesInOneWindow = true
        // Registered, not opened: no window is ever made or shown.
        Browsers.register(personal)
        Browsers.register(other)
        let merge = UUID()
        personal.mergeID = merge
        other.mergeID = merge

        func tab(_ url: String, in browser: Browser) -> Tab {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Tab(shy: false, configuration: configuration)
            tab.setAddressOptimistically(URL(string: url)!)
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            return tab
        }

        // Music in front in Personal, then Work's window comes over it.
        let music = tab("https://music.example", in: personal)
        personal.activeID = music.id
        music.noisy = true
        XCTAssertTrue(personal.players.isEmpty, "On screen: nothing to show")
        let page = tab("https://work.example", in: other)
        other.activeID = page.id
        personal.tucked = true
        other.tucked = false

        XCTAssertEqual(
            other.players.map(\.id),
            [music.id],
            "Tucked behind, its tab in front plays out of sight: the row stays"
        )
        let video = tab("https://video.example", in: other)
        video.noisy = true
        XCTAssertEqual(other.players.map(\.id), [video.id, music.id], "This window's own first")
        video.noisy = false

        // The switch off: each window on its own again, its own rows only.
        prefs.profilesInOneWindow = false
        XCTAssertTrue(other.players.isEmpty)
        prefs.profilesInOneWindow = true
        personal.mergeID = merge
        other.mergeID = merge
        personal.tucked = true

        // A click on the row: Personal's window back in front, at the music.
        other.goToPlayer(music)
        XCTAssertFalse(personal.tucked)
        XCTAssertTrue(other.tucked)
        XCTAssertEqual(personal.activeID, music.id)
        XCTAssertTrue(personal.players.isEmpty, "On screen again: no row")
        XCTAssertTrue(other.players.isEmpty, "Work's window has nothing playing")
    }
}
