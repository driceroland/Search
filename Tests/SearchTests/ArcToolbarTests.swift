import XCTest
@testable import Search

/// View › Show Toolbar, Show only the site, and a toolbar on each page in
/// Split View: all off until chosen, and Show Toolbar is the address above
/// the page, on and off.
@MainActor
final class ArcToolbarTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndShowToolbarToggles() throws {
        let keys = ["address.siteOnly", "address.paneToolbars", "address.shown", "address.place", "sidebar"]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { Store.settings.set(value, forKey: key) } }
        for key in keys { Store.settings.removeObject(forKey: key) }

        let prefs = Preferences()
        XCTAssertFalse(prefs.siteOnlyAddress)
        XCTAssertFalse(prefs.paneToolbars)

        prefs.sidebar = true
        prefs.addressLine = false
        prefs.addressPlace = .side
        prefs.toggleToolbar()
        XCTAssertTrue(prefs.toolbar)
        XCTAssertEqual(prefs.addressPlace, .page)
        prefs.toggleToolbar()
        XCTAssertFalse(prefs.toolbar)
        XCTAssertFalse(prefs.addressLine)
        XCTAssertNotNil(Command.named("view.toolbar"))

        prefs.siteOnlyAddress = true
        prefs.paneToolbars = true
        let again = Preferences()
        XCTAssertTrue(again.siteOnlyAddress)
        XCTAssertTrue(again.paneToolbars)

        let pane = try XCTUnwrap(SettingsIndex.item("address.paneToolbars"))
        prefs.splitView = true
        XCTAssertFalse(SettingsIndex.applies(pane, prefs))
        prefs.toggleToolbar()
        XCTAssertTrue(SettingsIndex.applies(pane, prefs))
        XCTAssertEqual(pane.within, "address.shown")

        // Tabs across the top: no page-top address, so Show Toolbar leaves things be.
        prefs.addressLine = false
        prefs.sidebar = false
        prefs.toggleToolbar()
        XCTAssertFalse(prefs.addressLine)
        XCTAssertFalse(prefs.toolbar)
    }

    func testPageTintInkFollowsTheColour() {
        XCTAssertTrue(PageTint.dark(NSColor(srgbRed: 0.05, green: 0.07, blue: 0.09, alpha: 1)))
        XCTAssertFalse(PageTint.dark(.white))
    }

    func testTheCommonColourIgnoresALogo() throws {
        let image = NSImage(size: NSSize(width: 40, height: 2), flipped: false) { rect in
            NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1).setFill(); rect.fill()
            NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 6, height: 2).fill()
            return true
        }
        let color = try XCTUnwrap(Tab.commonColor(in: image)?.usingColorSpace(.sRGB))
        XCTAssertLessThan(color.redComponent + color.greenComponent + color.blueComponent, 0.05)
    }
}
