import AppKit
import XCTest
@testable import Search

@MainActor
final class SidebarTintTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndKeepsTheChosenColour() {
        let restore = keepSettings(["sidebar.tint", "sidebar.tint.colour"])
        defer { restore() }
        Store.settings.removeObject(forKey: "sidebar.tint")
        Store.settings.removeObject(forKey: "sidebar.tint.colour")

        let prefs = Preferences()
        XCTAssertFalse(prefs.sidebarTint)
        XCTAssertEqual(prefs.sidebarTintColour, Preferences.sidebarTintDefault)
        XCTAssertNil(prefs.sidebarTintWash)
        XCTAssertNil(Store.settings.object(forKey: "sidebar.tint"))
        XCTAssertNil(Store.settings.object(forKey: "sidebar.tint.colour"))

        prefs.sidebarTintColour = "#176B83"
        prefs.sidebarTint = true
        XCTAssertNotNil(prefs.sidebarTintWash)
        let reopened = Preferences()
        XCTAssertTrue(reopened.sidebarTint)
        XCTAssertEqual(reopened.sidebarTintColour, "#176B83")

        prefs.sidebarTint = false
        XCTAssertNil(prefs.sidebarTintWash)
        XCTAssertEqual(Preferences().sidebarTintColour, "#176B83")
    }

    func testRereadAppliesBothSettings() {
        let restore = keepSettings(["sidebar.tint", "sidebar.tint.colour"])
        defer { restore() }
        let prefs = Preferences()

        Store.settings.set(true, forKey: "sidebar.tint")
        Store.settings.set("#B34B4B", forKey: "sidebar.tint.colour")
        prefs.reread()
        XCTAssertTrue(prefs.sidebarTint)
        XCTAssertEqual(prefs.sidebarTintColour, "#B34B4B")

        Store.settings.set(false, forKey: "sidebar.tint")
        prefs.reread()
        XCTAssertNil(prefs.sidebarTintWash)
        XCTAssertEqual(prefs.sidebarTintColour, "#B34B4B")
    }

    func testTintStaysOnTheOpaqueSidebar() {
        _ = NSApplication.shared
        let originalPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(originalPolicy) }

        let restore = keepSettings(["sidebar", "sidebar.tint", "home.theme", "home.theme.behindSidebar", "window.glass", "spaces"])
        defer { restore() }
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.sidebarTint, prefs.homeTheme, prefs.homeThemeBehindSidebar, prefs.glass, prefs.usesSpaces)
        defer {
            (prefs.sidebar, prefs.sidebarTint, prefs.homeTheme, prefs.homeThemeBehindSidebar, prefs.glass, prefs.usesSpaces) = previous
        }
        prefs.sidebar = true
        prefs.sidebarTint = true
        prefs.homeTheme = .off
        prefs.homeThemeBehindSidebar = false
        prefs.glass = false
        prefs.usesSpaces = false

        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        browser.closeAll()
        browser.showRow([], active: nil, blank: true)
        browser.folded = false
        XCTAssertNotNil(browser.sidebarTintWash)

        prefs.sidebar = false
        XCTAssertNil(browser.sidebarTintWash, "leave the top strip alone")
        prefs.sidebar = true

        prefs.glass = true
        XCTAssertFalse(browser.columnGround)
        XCTAssertNil(browser.sidebarTintWash, "leave Glass alone")
        prefs.glass = false

        prefs.homeTheme = .solid
        prefs.homeThemeBehindSidebar = true
        XCTAssertTrue(browser.homeBehindChrome)
        XCTAssertNil(browser.sidebarTintWash, "leave the Home background behind attached tabs")
        browser.folded = true
        XCTAssertNotNil(browser.sidebarTintWash, "the folded sidebar has its own opaque ground")
        browser.folded = false
        prefs.homeThemeBehindSidebar = false

        prefs.usesSpaces = true
        browser.spaces = [Space(id: browser.spaceID, name: "Personal", colour: 2)]
        XCTAssertNotNil(browser.wash)
        XCTAssertNil(browser.sidebarTintWash, "a space's colour takes precedence")
        prefs.usesSpaces = false
        XCTAssertNotNil(browser.sidebarTintWash)
    }

    func testFindSidebarTintInThemes() {
        let keys = SettingsIndex.item("home.theme")?.keys ?? []
        XCTAssertTrue(keys.contains("sidebar.tint"))
        XCTAssertTrue(keys.contains("sidebar.tint.colour"))
        for query in ["sidebar tint", "sidebar colour", "sidebar color"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == "home.theme" }, query)
        }
    }

    private func keepSettings(_ keys: [String]) -> () -> Void {
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        return {
            for (key, value) in saved {
                if let value { Store.settings.set(value, forKey: key) }
                else { Store.settings.removeObject(forKey: key) }
            }
        }
    }
}
