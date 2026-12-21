import AppKit
import XCTest
@testable import Search

/// Move to Space on the page in front takes the window with it, so that page
/// stays on screen in the space it went to; a background tab goes quietly.
@MainActor
final class MoveToSpaceFollowsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testMovingThePageInFrontFollowsItAndABackgroundTabDoesNot() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldEveryTime = browser.prefs.newTabEveryTime
        let oldSpaces = browser.spaces
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.prefs.newTabEveryTime = oldEveryTime
            browser.spaces = oldSpaces
        }
        browser.prefs.usesSpaces = true
        browser.prefs.newTabEveryTime = true
        let first = browser.spaceID
        let second = UUID()
        browser.spaces = [Space(id: first, name: "First", colour: 0),
                          Space(id: second, name: "Second", colour: 1)]
        browser.closeAll()
        browser.showRow([], active: nil, blank: true)

        let front = browser.newTab()
        let background = browser.newTab()
        browser.select(front)
        XCTAssertEqual(browser.activeID, front.id)

        browser.move(background, toSpace: second)
        XCTAssertEqual(browser.spaceID, first, "a background tab goes without the window")
        XCTAssertEqual(browser.activeID, front.id)
        XCTAssertFalse(browser.tabs.contains { $0.id == background.id })

        browser.move(front, toSpace: second)
        XCTAssertEqual(browser.spaceID, second, "the page in front takes the window with it")
        XCTAssertEqual(browser.activeID, front.id, "and stays the page in front there")
        XCTAssertTrue(browser.tabs.contains { $0.id == front.id })
        XCTAssertTrue(browser.tabs.contains { $0.id == background.id }, "the background tab is there too")
    }
}
