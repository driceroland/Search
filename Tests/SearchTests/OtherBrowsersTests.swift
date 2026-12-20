import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class OtherBrowsersTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func app(_ name: String, _ id: String) -> OtherBrowsers.App {
        .init(id: id, name: name, path: URL(fileURLWithPath: "/Applications/\(name).app"))
    }

    func testOffByDefaultAndFindable() {
        let key = "menu.otherBrowsers"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.offersOtherBrowsers)
        XCTAssertNil(Store.settings.object(forKey: key))
        prefs.offersOtherBrowsers = true
        XCTAssertTrue(Preferences().offersOtherBrowsers)
        for word in ["another browser", "Firefox", "Chrome"] {
            XCTAssertTrue(SettingsIndex.find(word).contains { $0.page == .keyboard && $0.keys.contains(key) })
        }
    }

    func testPrivateOrNonWebAddressesNeverLookUpApps() {
        let tab = Tab()
        let url = URL(string: "https://example.com/")
        func unexpected() -> [OtherBrowsers.App] {
            XCTFail("No browser lookup expected")
            return []
        }
        XCTAssertNil(OtherBrowsers(url, from: tab, enabled: false, installed: unexpected))
        XCTAssertNil(OtherBrowsers(url, from: Tab(shy: true), enabled: true, installed: unexpected))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        XCTAssertNil(OtherBrowsers(url, from: Tab(configuration: config), enabled: true, installed: unexpected))
        for address in [
            "about:blank",
            "search://settings",
            "file:///test.html",
            "javascript:void(0)",
            "https:///noHost",
            "https://name:password@example.com",
            "http://name@example.com",
        ] {
            XCTAssertNil(OtherBrowsers(URL(string: address), from: tab, enabled: true, installed: unexpected), address)
        }
    }

    func testWebKitMenuUsesOnlyTheLinkFromThisRightClick() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let before = browser.prefs.offersOtherBrowsers
        defer {
            browser.prefs.offersOtherBrowsers = before
            browser.closeAll()
        }
        let tab = browser.benchOpen(try XCTUnwrap(URL(string: "about:blank")))
        let link = try XCTUnwrap(URL(string: "https://example.com/target"))
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        func offered() -> Bool {
            let menu = NSMenu()
            let open = NSMenuItem()
            open.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierOpenLinkInNewWindow")
            menu.addItem(open)
            tab.web.willOpenMenu(menu, with: event)
            return menu.item(withTitle: "Open Link in Another Browser")?.submenu != nil
        }
        browser.prefs.offersOtherBrowsers = false
        tab.web.menuLink = (link, Date())
        XCTAssertFalse(offered())
        browser.prefs.offersOtherBrowsers = true
        tab.web.menuLink = (link, Date(timeIntervalSinceNow: -3))
        XCTAssertFalse(offered())
        tab.web.menuLink = (link, Date())
        XCTAssertEqual(offered(), OtherBrowsers(link, from: tab, enabled: true) != nil)
        XCTAssertFalse(offered())
    }

    func testOnlyOtherAppsOnceEachAndTheChosenOneGetsTheAddress() throws {
        _ = NSApplication.shared
        let tab = Tab()
        let url = try XCTUnwrap(URL(string: "http://example.com:8080/a%20b?x=1#c"))
        let ours = app("Search", "com.officecommun.search")
        let safari = app("Safari", "com.apple.Safari")
        let firefox = app("Firefox", "org.mozilla.firefox")
        XCTAssertNil(OtherBrowsers(url, from: tab, enabled: true) { [ours] })
        let options = try XCTUnwrap(OtherBrowsers(url, from: tab, enabled: true) {
            [safari, ours, firefox, app("Safari Copy", safari.id)]
        })
        XCTAssertEqual(options.url, url)
        let menu = try XCTUnwrap(options.linkItem.submenu)
        XCTAssertEqual(menu.items.map(\.title), ["Firefox", "Safari"])
        let before = Browser.handedOff
        defer { Browser.handedOff = before }
        menu.performActionForItem(at: 0)
        XCTAssertEqual(Browser.handedOff, before + ["browser: org.mozilla.firefox"])
    }
}
