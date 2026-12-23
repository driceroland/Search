import AppKit
import XCTest
@testable import Search

/// Settings › Window buttons beside the tabs in full screen (idea 1679): off
/// unless turned on, and on, the room for the buttons stays in full screen
/// and Search lays its own there.
@MainActor
final class FullScreenLightsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndKeepsTheRoomOnlyWhenTurnedOn() {
        let keys = ["sidebar", "window.lightsFullScreen"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertFalse(browser.prefs.lightsInFullScreen)
        XCTAssertFalse(browser.lightsAway, "out of full screen the room is there")
        XCTAssertFalse(browser.ownLights)

        browser.fullScreen = true
        XCTAssertTrue(browser.lightsAway, "off, full screen lets the room go, as before")
        XCTAssertFalse(browser.ownLights)
        XCTAssertEqual(SideBar.lights(240, lightsAway: browser.lightsAway, fold: false, prefs: browser.prefs), 0)

        XCTAssertTrue(SettingsIndex.apply("window.lightsFullScreen", true, to: browser.prefs))
        XCTAssertTrue(Preferences().lightsInFullScreen, "kept")
        XCTAssertFalse(browser.lightsAway)
        XCTAssertTrue(browser.ownLights)
        XCTAssertEqual(SideBar.lights(240, lightsAway: browser.lightsAway, fold: false, prefs: browser.prefs),
                       SideBar.lights(240, lightsAway: false, fold: false, prefs: browser.prefs),
                       "the column keeps the room it has in a window")

        browser.fullScreen = false
        XCTAssertFalse(browser.ownLights, "out of full screen the buttons are macOS's again")
    }

    /// On, Search's own buttons stay out of sight in full screen until the
    /// pointer brings the top bar down, as in Safari; out of full screen
    /// there are none either way.
    func testOwnButtonsComeOutOnlyWithTheTopBarDown() {
        let saved = Store.settings.object(forKey: "window.lightsFullScreen")
        defer { Store.settings.set(saved, forKey: "window.lightsFullScreen") }
        Store.settings.removeObject(forKey: "window.lightsFullScreen")

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertTrue(SettingsIndex.apply("window.lightsFullScreen", true, to: browser.prefs))

        browser.revealInset = 60
        XCTAssertFalse(browser.showsOwnLights, "not in full screen")

        browser.fullScreen = true
        browser.revealInset = 0
        XCTAssertTrue(browser.ownLights)
        XCTAssertFalse(browser.showsOwnLights, "in full screen, hidden until the pointer goes up")

        browser.revealInset = 24
        XCTAssertTrue(browser.showsOwnLights, "shown while the top bar is down")

        browser.revealInset = 0
        XCTAssertFalse(browser.showsOwnLights, "hidden again once it goes")

        browser.fullScreen = false
        browser.revealInset = 24
        XCTAssertFalse(browser.showsOwnLights, "out of full screen the buttons are macOS's again")
    }

    func testFindable() {
        let row = SettingsIndex.item("window.lightsFullScreen")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.page, .appearance)
        // A line of The column, beside the card in full screen: no row of its
        // own (SettingsIndexTests.testHalfAsLong). That row shows with either layout.
        XCTAssertEqual(row?.within, "window.column")
        XCTAssertTrue(SettingsIndex.find("traffic lights full screen").contains { $0.id == "window.lightsFullScreen" })
    }

    /// The three are AppKit's, minimize off, laid where Lights puts macOS's:
    /// along the strip's middle, or stacked from Lights.stackTop down.
    func testTheRowLaysThemWhereLightsDoes() throws {
        let row = FullScreenLights.Row(vertical: false)
        row.frame = NSRect(x: 0, y: 0, width: 100, height: 40)
        row.layout()
        XCTAssertEqual(row.buttons.count, 3)
        XCTAssertEqual(row.buttons.map(\.isEnabled), [true, false, true])
        let centres = row.buttons.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        XCTAssertEqual(centres[0].x, Lights.centre.x, accuracy: 1)
        XCTAssertEqual(Set(centres.map { $0.y.rounded() }), [20])
        XCTAssertEqual(centres[1].x - centres[0].x, 20, accuracy: 1, "no window to read the spacing off: 20, as Lights")

        row.vertical = true
        row.layout()
        let stacked = row.buttons.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        XCTAssertEqual(Set(stacked.map { $0.x.rounded() }), [Lights.centre.x])
        XCTAssertEqual(stacked[0].y, Lights.stackTop, accuracy: 1)
        XCTAssertEqual(stacked[2].y - stacked[0].y, 40, accuracy: 1)
    }

    func testHoverShowsCloseAndExitFullScreenGlyphsWithoutInterceptingClicks() throws {
        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.enterExitEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                               windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        }

        for vertical in [false, true] {
            let row = FullScreenLights.Row(vertical: vertical)
            row.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
            row.layout()

            let glyphs = row.subviews.compactMap { $0 as? NSImageView }
            XCTAssertEqual(glyphs.count, 2)
            XCTAssertTrue(glyphs.allSatisfy { $0.isHidden && $0.image != nil })
            XCTAssertEqual(glyphs.map(\.frame), [row.buttons[0].frame, row.buttons[2].frame])

            let first = row.buttons[0].frame, second = row.buttons[1].frame
            let gap = CGPoint(x: (first.midX + second.midX) / 2, y: (first.midY + second.midY) / 2)
            XCTAssertFalse(first.contains(gap))
            XCTAssertFalse(second.contains(gap))
            XCTAssertTrue(row.trackingAreas.contains { $0.owner === row && $0.rect.contains(gap) })

            row.mouseEntered(with: try event(.mouseEntered, at: gap))
            XCTAssertTrue(glyphs.allSatisfy { !$0.isHidden })
            for glyph in glyphs {
                XCTAssertNil(glyph.hitTest(CGPoint(x: glyph.frame.midX, y: glyph.frame.midY)))
            }
            XCTAssertEqual(row.buttons.map(\.isEnabled), [true, false, true])

            row.mouseExited(with: try event(.mouseExited, at: .zero))
            XCTAssertTrue(glyphs.allSatisfy(\.isHidden))
        }
    }
}
