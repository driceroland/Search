import AppKit
import WebKit
import XCTest
@testable import Search

/// With Dim sleeping tabs on, pins looked asleep although Settings says
/// pinned tabs stay awake. They do: neither the clock nor memory pressure
/// lets a pin in the space on screen go. But a pin brought back from the
/// last session holds no page until it is first opened, and that alone
/// faded it. A pin only waiting since launch now looks awake; a pin let go
/// of (⌘W, Put to Sleep, asleep in another space) still looks asleep.
@MainActor
final class PinLooksAwakeTests: XCTestCase {
    private let site = URL(string: "https://pinned.example/")!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func restored(pinned: Bool) -> Tab {
        _ = NSApplication.shared
        let tab = Tab()
        tab.restore(url: site, title: "Pinned")
        if pinned {
            tab.pin = "P"
        }
        return tab
    }

    func testAPinWaitingSinceLaunchLooksAwake() {
        let tab = restored(pinned: true)
        XCTAssertTrue(tab.asleep, "it holds no page yet")
        XCTAssertFalse(tab.looksAsleep, "but nothing let it go")
    }

    func testATabWaitingSinceLaunchStillLooksAsleep() {
        let tab = restored(pinned: false)
        XCTAssertTrue(tab.looksAsleep)
    }

    func testAPinPutDownLooksAsleep() {
        let tab = restored(pinned: true)
        tab.rest()
        XCTAssertTrue(tab.asleep)
        XCTAssertTrue(tab.looksAsleep, "⌘W on a pin puts it down")
    }

    func testAPinPutToSleepLooksAsleep() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(site)
        _ = tab.web
        tab.pin = "P"
        tab.sleep(picture: nil)
        XCTAssertTrue(tab.asleep)
        XCTAssertTrue(tab.looksAsleep)
    }

    /// Settings › Tabs › Dim pins not opened since launch (#2140), off
    /// unless chosen: then a pin waiting since launch looks asleep again.
    func testDimWaitingPinsSwitch() {
        XCTAssertFalse(Tab.looksAsleep(asleep: true, pinned: true, restored: true, dimsWaitingPins: false))
        XCTAssertTrue(Tab.looksAsleep(asleep: true, pinned: true, restored: true, dimsWaitingPins: true))
        XCTAssertFalse(
            Tab.looksAsleep(asleep: false, pinned: true, restored: false, dimsWaitingPins: true),
            "an open pin stays awake"
        )
        XCTAssertTrue(Tab.looksAsleep(asleep: true, pinned: false, restored: true, dimsWaitingPins: false))
    }

    func testDimWaitingPinsIsOffByDefault() {
        let prefs = Shared.prefs
        let before = prefs.dimsWaitingPins
        defer { prefs.dimsWaitingPins = before }
        prefs.dimsWaitingPins = true
        XCTAssertTrue(restored(pinned: true).looksAsleep)
        prefs.dimsWaitingPins = false
        XCTAssertFalse(restored(pinned: true).looksAsleep)
    }
}
