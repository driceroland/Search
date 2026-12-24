import AppKit
import WebKit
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
        let keys = ["address.siteOnly", "address.pageColour", "address.paneToolbars", "address.shown", "address.place", "sidebar"]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { Store.settings.set(value, forKey: key) } }
        for key in keys { Store.settings.removeObject(forKey: key) }

        let prefs = Preferences()
        XCTAssertFalse(prefs.siteOnlyAddress)
        XCTAssertFalse(prefs.paneToolbars)
        XCTAssertFalse(prefs.pageColourAddress)
        XCTAssertFalse(prefs.tintsAddress)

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
        prefs.pageColourAddress = true
        let again = Preferences()
        XCTAssertTrue(again.pageColourAddress)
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

    func testBackgroundPageGetsItsHeaderColourWhenAttached() async throws {
        try await headerColourWhenAttached(siteOnly: true)
    }

    /// The address bar in the page's colour samples the header as Show only
    /// the site does, with the whole address still shown.
    func testPageColourWithTheWholeAddress() async throws {
        try await headerColourWhenAttached(siteOnly: false)
    }

    private func headerColourWhenAttached(siteOnly: Bool) async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let old = (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.siteOnlyAddress, prefs.pageColourAddress)
        defer { (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.siteOnlyAddress, prefs.pageColourAddress) = old }
        prefs.sidebar = true
        prefs.addressLine = true
        prefs.addressPlace = .page
        prefs.siteOnlyAddress = siteOnly
        prefs.pageColourAddress = !siteOnly
        let server = try LocalPageServer(["/": .init(type: "text/html", body: """
            <!doctype html><style>body{margin:0;background:white}header{height:60px;background:black}</style>
            <header></header>
            """)])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = try XCTUnwrap(browser.active)
        let web = tab.web
        tab.go(to: server.url("/"))
        for _ in 0..<250 {
            if tab.painted && !web.isLoading && web.url == server.url("/") { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(tab.painted)
        XCTAssertNil(web.window)
        XCTAssertNil(tab.pageColor, "No provisional white tint while the header cannot be sampled")

        let window = PageRoom.shared.made()
        window.contentView?.addSubview(web)
        defer { web.removeFromSuperview() }
        for _ in 0..<200 {
            if let color = tab.pageColor, PageTint.dark(color) {
                // The next page on its way: no white row in between (#2729).
                tab.didCommit()
                XCTAssertEqual(tab.pageColor, color)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The toolbar should pick up the black header without another navigation")
    }

    func testPageTintInkFollowsTheColour() {
        XCTAssertTrue(PageTint.dark(NSColor(srgbRed: 0.05, green: 0.07, blue: 0.09, alpha: 1)))
        XCTAssertFalse(PageTint.dark(.white))
    }

    /// Mid greys take the ink with the better contrast ratio, not a plain
    /// half of the encoded luminance: dark ink reads better on 0.47 grey.
    func testPageTintInkOnMidGreys() {
        XCTAssertFalse(PageTint.dark(NSColor(white: 0.5, alpha: 1)))
        XCTAssertFalse(PageTint.dark(NSColor(srgbRed: 0.47, green: 0.47, blue: 0.47, alpha: 1)))
        XCTAssertTrue(PageTint.dark(NSColor(srgbRed: 0.44, green: 0.44, blue: 0.44, alpha: 1)))
        XCTAssertTrue(PageTint.dark(NSColor(srgbRed: 0.8, green: 0.0, blue: 0.0, alpha: 1)), "Red reads with white")
        XCTAssertFalse(PageTint.dark(NSColor(srgbRed: 1.0, green: 0.8, blue: 0.0, alpha: 1)), "Yellow reads with black")
    }

    /// A colour that isn't opaque is judged as drawn, over the window's ground.
    func testPageTintInkOverTheGround() {
        let faintBlack = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.2)
        XCTAssertFalse(PageTint.dark(faintBlack, over: 1), "A faint black over white is still light")
        XCTAssertTrue(PageTint.dark(faintBlack, over: PageTint.darkGround))
        let clear = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)
        XCTAssertTrue(PageTint.dark(clear, over: PageTint.darkGround), "A clear colour is the ground")
        XCTAssertFalse(PageTint.dark(clear, over: 1))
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
