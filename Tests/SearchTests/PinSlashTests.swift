import XCTest
@testable import Search

/// A pinned row away from its page can wear a slash after its icon, as
/// Arc's pinned tabs do, off unless turned on (Preferences.pinSlash): the
/// switch, its line in Settings, which pins count as away, and the row
/// told when a pin's page moves.
@MainActor
final class PinSlashTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefault() {
        let saved = Store.settings.object(forKey: "pins.slash")
        defer { Store.settings.set(saved, forKey: "pins.slash") }
        Store.settings.removeObject(forKey: "pins.slash")
        XCTAssertFalse(Preferences().pinSlash)
        XCTAssertNil(Store.settings.object(forKey: "pins.slash"), "nothing written for the default")
        Preferences().pinSlash = true
        XCTAssertTrue(Preferences().pinSlash, "turned on, it stays on")
    }

    func testItsRowInSettings() throws {
        let item = try XCTUnwrap(SettingsIndex.item("pins.slash"))
        XCTAssertEqual(item.keys, ["pins.slash"])
        // A line under Pinned rows, the switch it needs (#2938): no row of
        // its own on the page (SettingsIndexTests.testHalfAsLong).
        XCTAssertEqual(item.within, "pins.list")
        XCTAssertFalse(item.advanced)
        for words in ["slash", "arc pinned row"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "pins.slash" }, words)
        }
        // Rows are what wear it: nothing to switch without them.
        let prefs = Preferences()
        let before = (prefs.sidebar, prefs.listsPins)
        defer { (prefs.sidebar, prefs.listsPins) = before }
        (prefs.sidebar, prefs.listsPins) = (true, true)
        XCTAssertTrue(SettingsIndex.applies(item, prefs))
        prefs.listsPins = false
        XCTAssertFalse(SettingsIndex.applies(item, prefs))
    }

    /// A row counts as away by its address against the page it was pinned
    /// at, a trailing slash aside; a square, and a tab that is no pin, never.
    func testWhichPinsAreAway() throws {
        let home = try XCTUnwrap(URL(string: "https://example.com/inbox"))
        let tab = Tab(bench: true)
        tab.restore(url: try XCTUnwrap(URL(string: "https://example.com/inbox/42")), title: "Forty-two")
        XCTAssertFalse(PinIconHome.wandered(tab), "not a pin")
        tab.pin = "E"
        tab.home = home
        XCTAssertFalse(PinIconHome.wandered(tab), "a square wears no title to set apart")
        tab.listed = true
        XCTAssertTrue(PinIconHome.wandered(tab))
        tab.restore(url: try XCTUnwrap(URL(string: "https://example.com/inbox/")), title: "Inbox")
        XCTAssertFalse(PinIconHome.wandered(tab), "home, give or take a trailing slash")
    }

    /// The home moving is said to the row, which watches nothing else that
    /// Replace Pinned Page with Current URL changes; the same home is not.
    func testAHomeThatMovesIsSaid() throws {
        let tab = Tab(bench: true)
        var said = 0
        let watch = tab.objectWillChange.sink { said += 1 }
        defer { watch.cancel() }
        tab.home = try XCTUnwrap(URL(string: "https://example.com/a"))
        XCTAssertEqual(said, 1)
        tab.home = try XCTUnwrap(URL(string: "https://example.com/a"))
        XCTAssertEqual(said, 1, "the same page: nothing to draw again")
        tab.home = try XCTUnwrap(URL(string: "https://example.com/b"))
        XCTAssertEqual(said, 2)
    }
}
