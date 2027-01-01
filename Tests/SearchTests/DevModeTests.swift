import SwiftUI
import XCTest
@testable import Search

/// Developer Mode site by site (DevMode.swift): on by itself for a site on
/// this Mac only, a choice by hand kept per site and dropped once it says
/// what the site would do by itself, private tabs keeping nothing.
@MainActor
final class DevModeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func mode(local: Bool = true) -> (DevMode, UserDefaults) {
        let suite = "devmode.tests.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        let mode = DevMode(store: store)
        mode.localOverride = local
        return (mode, store)
    }

    func testLocalHosts() {
        for host in ["localhost", "LOCALHOST", "127.0.0.1", "127.1.2.3", "::1", "[::1]", "app.localhost",
                     "shop.test", "0.0.0.0", "localhost."] {
            XCTAssertTrue(DevMode.isLocal(host), host)
        }
        for host in ["example.com", "localhost.com", "mytest", "test.example.com", "127.0.0.1.example.com",
                     "128.0.0.1", "127.0.0", "127.0.0.256", "10.0.0.1", "testing", "contest"] {
            XCTAssertFalse(DevMode.isLocal(host), host)
        }
    }

    func testOnByItselfForLocalSitesOnly() {
        let (mode, _) = mode()
        XCTAssertTrue(mode.isOn(URL(string: "http://localhost:3000/"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "http://[::1]:8080/a?b=c"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "https://app.test/"), shy: true))
        XCTAssertFalse(mode.isOn(URL(string: "https://example.com/"), shy: false))
        // Not a web page: never.
        XCTAssertFalse(mode.isOn(URL(string: "file:///tmp/a.html"), shy: false))
        XCTAssertFalse(mode.isOn(nil, shy: false))

        let (off, _) = self.mode(local: false)
        XCTAssertFalse(off.isOn(URL(string: "http://localhost:3000/"), shy: false))
    }

    func testChoicesKeptPerSiteAndDroppedWhenDefault() {
        let (mode, store) = mode()
        let local = URL(string: "http://localhost:5173/")!
        let site = URL(string: "https://staging.example.com/x")!

        mode.set(true, for: site, shy: false)
        XCTAssertTrue(mode.isOn(site, shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "https://staging.example.com/other"), shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey) as? [String: Bool], ["staging.example.com": true])

        mode.set(false, for: local, shy: false)
        XCTAssertFalse(mode.isOn(local, shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey)?["localhost"] as? Bool, false)

        // Back to what each does by itself: nothing kept.
        mode.set(true, for: local, shy: false)
        mode.set(false, for: site, shy: false)
        XCTAssertNil(store.object(forKey: DevMode.sitesKey))
        XCTAssertTrue(mode.isOn(local, shy: false))
        XCTAssertFalse(mode.isOn(site, shy: false))
    }

    func testPrivateTabsKeepNothing() {
        let (mode, store) = mode()
        let site = URL(string: "https://example.org/")!
        mode.set(true, for: site, shy: true)
        XCTAssertTrue(mode.isOn(site, shy: true))
        XCTAssertFalse(mode.isOn(site, shy: false))
        XCTAssertNil(store.object(forKey: DevMode.sitesKey))
    }

    func testCacheOffPerSite() {
        let (mode, _) = mode()
        let page = URL(string: "http://localhost:3000/a")!
        XCTAssertFalse(mode.skipsCache(page))
        mode.setSkipsCache(true, for: page)
        XCTAssertTrue(mode.skipsCache(URL(string: "http://localhost:3000/b")))
        XCTAssertFalse(mode.skipsCache(URL(string: "https://example.com/")))
        mode.setSkipsCache(false, for: page)
        XCTAssertFalse(mode.skipsCache(page))
    }

    func testBarRemembersItsCorner() {
        let (mode, store) = mode()
        XCTAssertFalse(mode.barLeft)
        mode.moveBar(toLeft: true)
        XCTAssertTrue(mode.barLeft)
        XCTAssertTrue(DevMode(store: store).barLeft)
        // Back where it starts: nothing kept.
        mode.moveBar(toLeft: false)
        XCTAssertFalse(mode.barLeft)
        XCTAssertNil(store.object(forKey: DevMode.barLeftKey))
    }

    func testCarriedBarSettlesInTheNearerCorner() {
        // 700 points of page to slide across.
        let right = DevBarSlide(left: false, bar: 300, page: 1000)
        XCTAssertFalse(right.endsLeft(-340))
        XCTAssertTrue(right.endsLeft(-360))
        let left = DevBarSlide(left: true, bar: 300, page: 1000)
        XCTAssertTrue(left.endsLeft(340))
        XCTAssertFalse(left.endsLeft(360))
    }

    func testCarriedBarStaysInsideThePage() {
        let right = DevBarSlide(left: false, bar: 300, page: 1000)
        XCTAssertEqual(right.offset(-200), -200)
        XCTAssertEqual(right.offset(-900), -700)
        XCTAssertEqual(right.offset(50), 0)
        let left = DevBarSlide(left: true, bar: 300, page: 1000)
        XCTAssertEqual(left.offset(900), 700)
        XCTAssertEqual(left.offset(-50), 0)
    }

    func testBarWithNoRoomToSlideStaysPut() {
        for start in [true, false] {
            let slide = DevBarSlide(left: start, bar: 400, page: 380)
            XCTAssertEqual(slide.offset(-200), 0)
            XCTAssertEqual(slide.offset(200), 0)
            XCTAssertEqual(slide.endsLeft(-200), start)
            XCTAssertEqual(slide.endsLeft(200), start)
        }
    }

    func testLinkBubbleClearsTheBarOnItsSideOnly() {
        let (mode, _) = mode()
        let local = URL(string: "http://localhost:5173/")
        XCTAssertTrue(mode.barStands(onRight: true, of: local, shy: false))
        XCTAssertFalse(mode.barStands(onRight: false, of: local, shy: false))
        mode.moveBar(toLeft: true)
        XCTAssertFalse(mode.barStands(onRight: true, of: local, shy: false))
        XCTAssertTrue(mode.barStands(onRight: false, of: local, shy: false))
        XCTAssertFalse(mode.barStands(onRight: false, of: URL(string: "https://example.com/"), shy: false))
    }

    /// The real bar in a window off every screen, pressed and carried.
    func testBarIsCarriedByItsEmptyPartsAndItsMark() async throws {
        _ = NSApplication.shared
        let mode = DevMode.shared
        mode.localOverride = true
        mode.moveBar(toLeft: false)
        let tab = Tab(drawing: ())
        let page = URL(string: "http://localhost:5173/it/")!
        tab.restore(url: page, title: "it")
        let browser = Browser(record: WindowRecord())
        let size = NSSize(width: 900, height: 300)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20_000, y: -20_000), size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DevBar(browser: browser, tab: tab)
            .frame(width: size.width, height: size.height))
        window.orderFrontRegardless()
        defer {
            window.close()
            mode.moveBar(toLeft: false)
            mode.setSkipsCache(false, for: page)
            mode.localOverride = nil
        }
        try await Task.sleep(for: .milliseconds(300))

        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(20))
        }
        func drag(from x: CGFloat, _ y: CGFloat, by way: CGFloat) async throws {
            try await send(.leftMouseDown, x, y)
            for step in 1...6 { try await send(.leftMouseDragged, x + way * CGFloat(step) / 6, y) }
            try await send(.leftMouseUp, x + way, y)
            try await Task.sleep(for: .milliseconds(500))
        }

        // The strip above the tools, near the bar's right end.
        try await drag(from: size.width - 70, 42, by: -60)
        XCTAssertFalse(mode.barLeft, "a short way goes back")
        try await drag(from: size.width - 70, 42, by: -700)
        XCTAssertTrue(mode.barLeft, "carried across by its empty part")
        try await drag(from: 70, 42, by: 700)
        XCTAssertFalse(mode.barLeft, "carried back by its empty part")
        try await drag(from: size.width - 70, 42, by: -700)
        XCTAssertTrue(mode.barLeft)
        // The </> mark, now at the page's left.
        try await drag(from: 32, 27, by: 60)
        XCTAssertTrue(mode.barLeft, "a short way goes back")
        try await drag(from: 32, 27, by: 700)
        XCTAssertFalse(mode.barLeft, "carried back by its mark")

        // The cache switch, second from the end, still takes its click.
        try await send(.leftMouseDown, size.width - 54, 27)
        try await send(.leftMouseUp, size.width - 54, 27)
        XCTAssertTrue(mode.skipsCache(page))
        XCTAssertFalse(mode.barLeft)
    }

    func testShortcutAndSettings() {
        let command = Command.named("view.developerMode")
        XCTAssertNotNil(command)
        XCTAssertEqual(ShortcutStore.shared.display("view.developerMode"), "⌥⇧⌘I")
        XCTAssertNotNil(SettingsIndex.items.first { $0.id == "developer.local" })
    }

    /// The bar's address: the host it emphasises is the one the address
    /// really goes to, whole, and the three pieces are the copied address.
    func testBarAddressHost() {
        func parts(_ raw: String) -> DevAddress { DevAddress(URL(string: raw)!) }
        XCTAssertEqual(parts("https://paypal.com.evil.example/login?next=/#x"),
                       DevAddress(lead: "https://", host: "paypal.com.evil.example", rest: "/login?next=/#x"))
        // A name before an @ is not the site, and is not shown at all.
        XCTAssertEqual(parts("https://paypal.com@evil.example/"),
                       DevAddress(lead: "https://", host: "evil.example", rest: "/"))
        XCTAssertEqual(parts("https://user:pw@evil.example:8443/a"),
                       DevAddress(lead: "https://", host: "evil.example:8443", rest: "/a"))
        XCTAssertEqual(parts("https://:pw@evil.example/").lead, "https://")
        XCTAssertEqual(parts("https://a:b@c.example:1/d?e#f").joined, "https://c.example:1/d?e#f")
        XCTAssertEqual(parts("http://localhost:5173").host, "localhost:5173")
        XCTAssertEqual(parts("http://localhost:5173"),
                       DevAddress(lead: "http://", host: "localhost:5173", rest: ""))
        XCTAssertEqual(parts("http://[::1]:8080/a").host, "[::1]:8080")
        XCTAssertEqual(parts("http://[::1]/a").host, "[::1]")
        // An IDN stays as WebKit has it, punycode, never prettified here.
        XCTAssertEqual(parts("https://xn--pypal-4ve.com/").host, "xn--pypal-4ve.com")
        XCTAssertEqual(parts("https://shop.test?q=a/b").host, "shop.test")
        // Without a user name, the shown address is the copied one exactly.
        for raw in ["https://paypal.com.evil.example/login?next=/#x", "https://c.example:1/d?e#f",
                    "http://[::1]:8080/a", "https://xn--pypal-4ve.com/", "http://localhost:5173",
                    "https://example.com/" + String(repeating: "long/", count: 80)] {
            let url = URL(string: raw)!
            XCTAssertEqual(DevAddress(url).joined, url.absoluteString, raw)
        }
    }
}
