import XCTest
@testable import Search

/// Narrow to icons, on unless turned off (Advanced): the column is never drawn under the line with titles, and pulled
/// under it is the strip of icons until it is pulled back out. On the
/// model only.
@MainActor
final class NarrowStripTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = ["sidebar", "sidebar.icons", "sidebar.narrowIcons", "sidebar.narrowed", "sidebar.width"]
    private var saved: [(String, Any?)] = []

    override func setUp() async throws {
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        keys.forEach(Store.settings.removeObject(forKey:))
        Store.settings.set(true, forKey: "sidebar")
    }

    override func tearDown() async throws {
        for (key, value) in saved {
            Store.settings.set(value, forKey: key)
        }
    }

    /// On for everyone who never touched it; since 1 Dec 2026 a switch again,
    /// under Advanced beside the sidebar button (idea 1583), so an off line is
    /// followed in every world and the row is no longer an earlier choice.
    func testOnForEveryoneAndASwitch() {
        XCTAssertTrue(Preferences().narrowsToIcons)
        Store.settings.set(false, forKey: "sidebar.narrowIcons")
        XCTAssertFalse(Preferences().narrowsToIcons, "an off line is followed")
        Retired.honoured = false
        defer { Retired.honoured = true }
        XCTAssertFalse(Preferences().narrowsToIcons, "a switch, not a retired line")
        XCTAssertFalse(Retired.switches.contains { $0.key == "sidebar.narrowIcons" })
        let row = SettingsIndex.items.first { $0.id == "sidebar.narrowIcons" }
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.findOnly, false)
        XCTAssertEqual(row?.within, "window.column")
        Store.settings.removeObject(forKey: "sidebar.narrowIcons")
        let prefs = Preferences()
        prefs.sideWidth = Metrics.sideMin - 30
        XCTAssertEqual(prefs.columnWidth, Metrics.sideMin)
    }

    /// Back, forward and reload in the strip, under the lights as icons
    /// only has them (X, 15 Dec): off unless turned on, a line under The
    /// column, meaning something only with the strip and the doors beside
    /// the tabs.
    func testBackForwardAndReloadInTheStripIsASwitch() throws {
        Store.settings.removeObject(forKey: "sidebar.narrowIcons.helm")
        defer { Store.settings.removeObject(forKey: "sidebar.narrowIcons.helm") }
        XCTAssertFalse(Preferences().stripHelm)
        let prefs = Preferences()
        prefs.stripHelm = true
        XCTAssertTrue(Preferences().stripHelm, "kept")
        let row = try XCTUnwrap(SettingsIndex.items.first { $0.id == "sidebar.narrowIcons.helm" })
        XCTAssertEqual(row.keys, ["sidebar.narrowIcons.helm"])
        XCTAssertEqual(row.within, "window.column")
        XCTAssertTrue(row.advanced)
        prefs.narrowsToIcons = true
        prefs.sideIcons = false
        XCTAssertEqual(SettingsIndex.applies(row, prefs), !prefs.toolbar && prefs.helmDoors > 0)
        prefs.sideIcons = true
        XCTAssertFalse(SettingsIndex.applies(row, prefs), "icons only has them already")
        prefs.sideIcons = false
        prefs.narrowsToIcons = false
        XCTAssertFalse(SettingsIndex.applies(row, prefs), "no strip to put them in")
    }

    func testNeverUnderTheLineWithTitles() {
        let prefs = Preferences()
        prefs.narrowsToIcons = true
        prefs.sideWidth = Metrics.sideMin - 30
        XCTAssertEqual(prefs.columnWidth, Metrics.sideMin)
        prefs.sideWidth = 300
        XCTAssertEqual(prefs.columnWidth, 300)
    }

    func testNarrowedIsTheStripAndKeepsTheWidthForLater() {
        let prefs = Preferences()
        prefs.narrowsToIcons = true
        prefs.sideWidth = 260
        prefs.narrowed = true
        XCTAssertTrue(prefs.narrowStrip)
        XCTAssertTrue(prefs.iconColumn)
        XCTAssertEqual(prefs.columnWidth, Metrics.iconColumn)
        XCTAssertTrue(Preferences().narrowStrip, "still a strip after a relaunch")
        prefs.narrowed = false
        XCTAssertEqual(prefs.columnWidth, 260)
    }

    func testTheEdgeHeldNarrowsAtTheLineAndBack() {
        // Off: clamped as it always was, never the strip.
        XCTAssertEqual(SideBar.held(100, narrows: false).width, Metrics.sideMin)
        XCTAssertFalse(SideBar.held(100, narrows: false).narrow)
        // On: under the line is the strip, at it and past it titles, held at
        // the least width until pulled out past it, then any width at all
        // down to the least, as Chrome's vertical tabs go (no jump from 200).
        XCTAssertLessThan(Metrics.narrowLine, Metrics.sideMin)
        XCTAssertTrue(SideBar.held(Metrics.narrowLine - 1, narrows: true).narrow)
        XCTAssertNil(SideBar.held(Metrics.narrowLine - 1, narrows: true).width)
        XCTAssertEqual(SideBar.held(Metrics.narrowLine, narrows: true).width, Metrics.sideMin)
        XCTAssertFalse(SideBar.held(Metrics.sideMin - 1, narrows: true).narrow)
        XCTAssertEqual(SideBar.held(Metrics.sideMin - 1, narrows: true).width, Metrics.sideMin)
        for wanted in stride(from: Metrics.sideMin, through: 200, by: 10) {
            XCTAssertEqual(SideBar.held(wanted, narrows: true).width, wanted, "\(Int(wanted)) is held as it is")
        }
        XCTAssertEqual(SideBar.held(1000, narrows: true).width, Metrics.sideMax)
        // Taken from the strip, a short pull brings titles back.
        let fromStrip = Metrics.narrowLine - SideBar.stripPull
        XCTAssertTrue(SideBar.held(fromStrip + SideBar.stripPull - 1, narrows: true).narrow)
        XCTAssertFalse(SideBar.held(fromStrip + SideBar.stripPull, narrows: true).narrow)
    }

    func testIconsOnlyIsNotTheStrip() {
        let prefs = Preferences()
        prefs.narrowsToIcons = true
        prefs.narrowed = true
        prefs.sideIcons = true
        XCTAssertFalse(prefs.narrowStrip, "icons only keeps back, forward and reload")
        XCTAssertTrue(prefs.iconColumn)
        prefs.sideIcons = false
        prefs.sidebar = false
        XCTAssertFalse(prefs.narrowStrip)
        XCTAssertFalse(prefs.iconColumn)
    }
}
