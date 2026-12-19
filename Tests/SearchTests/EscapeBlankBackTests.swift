import AppKit
import XCTest
@testable import Search

/// Escape on a new tab never sent anywhere goes back to the tab touched
/// last, but not to a pin holding no page: with every tab closed, pins put
/// down and only a New Tab left, Escape woke the last pin (#2141).
@MainActor
final class EscapeBlankBackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func pin(_ name: String, at when: Date) -> Tab {
        _ = NSApplication.shared
        let tab = Tab()
        tab.restore(url: URL(string: "https://\(name).example/")!, title: name)
        tab.pin = name
        tab.rest()
        tab.touch(at: when)
        return tab
    }

    func testPinsPutDownAreNotWoken() {
        let gmail = pin("gmail", at: Date(timeIntervalSinceNow: -10))
        let classroom = pin("classroom", at: Date(timeIntervalSinceNow: -20))
        let blank = Tab()
        blank.touch()
        XCTAssertTrue(gmail.asleep)
        XCTAssertNil(
            Browser.escapeBack(from: blank, among: [gmail, classroom, blank]),
            "the New Tab stays, nothing opens"
        )
    }

    func testAnOpenTabIsStillGoneBackTo() {
        let gmail = pin("gmail", at: Date(timeIntervalSinceNow: -5))
        let open = Tab()
        open.restore(url: URL(string: "https://open.example/")!, title: "Open")
        open.touch(at: Date(timeIntervalSinceNow: -30))
        let blank = Tab()
        blank.touch()
        XCTAssertTrue(Browser.escapeBack(from: blank, among: [gmail, open, blank]) === open)
    }
}
