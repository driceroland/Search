import AppKit
import XCTest
@testable import Search

/// With When Search opens on a New Tab page, the window brought back after
/// the last one was closed is fresh, as a launch leaves it: pins and named
/// tabs stay, the others go, a New Tab is in front (#2130).
@MainActor
final class FreshAgainTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testLooseTabsGoPinsAndNamedStay() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.tabs[0].restore(url: URL(string: "https://loose.example/")!, title: "Loose")
        browser.newTab()
        browser.active?.restore(url: URL(string: "https://named.example/")!, title: "Named")
        browser.active?.name = "Mine"
        browser.newTab()
        browser.active?.restore(url: URL(string: "https://pinned.example/")!, title: "Pinned")
        browser.active?.pin = "P"
        browser.newTab()
        browser.active?.restore(url: URL(string: "https://front.example/")!, title: "Front")

        browser.startFreshAgain()

        let addresses = Set(browser.tabs.compactMap { $0.address?.host })
        XCTAssertEqual(addresses, ["named.example", "pinned.example"])
        XCTAssertEqual(browser.active?.isBlank, true, "a New Tab in front")
        XCTAssertEqual(browser.tabs.filter(\.isBlank).count, 1)
    }
}
