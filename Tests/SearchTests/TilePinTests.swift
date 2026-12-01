import AppKit
import XCTest
@testable import Search

/// A new tab's site tile goes to the pin already kept for its page in this
/// space, rather than opening the page a second time (#1854).
@MainActor
final class TilePinTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testATileFindsThePinForItsPage() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let pinsBefore = Pins.defs(browser.spaceID)
        defer {
            browser.closeAll()
            Pins.set(browser.spaceID, pinsBefore, from: browser)
        }
        let before = browser.tabs.filter { $0.pin == nil }.count
        let pin = Tab()
        pin.pin = "Y"
        pin.home = URL(string: "https://youtube.com/")
        browser.insert(pin, at: browser.tabs.count)
        let loose = Tab()
        loose.setAddressOptimistically(URL(string: "https://example.com")!)
        browser.insert(loose, at: browser.tabs.count)

        XCTAssertTrue(browser.pinned(at: URL(string: "https://youtube.com")!) === pin, "its home, give or take a slash")
        XCTAssertNil(browser.pinned(at: URL(string: "https://example.com")!), "a loose tab isn't a pin")
        XCTAssertNil(browser.pinned(at: URL(string: "https://vimeo.com")!))

        browser.openTile(URL(string: "https://youtube.com")!, behind: false)
        XCTAssertEqual(browser.activeID, pin.id, "the tile went to the pin")
        XCTAssertEqual(browser.tabs.filter { $0.pin == nil }.count, before + 1, "no second YouTube tab")
    }
}
