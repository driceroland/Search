import AppKit
import XCTest
@testable import Search

/// A private page in a small window shows a script nothing (Scripting.swift,
/// #1977): no tabs, and missing value for its current tab, space and
/// profile, as a browser window with a private tab in front. Nothing opens
/// one today, so Tests/little_scripting.py can't; called directly. A small
/// window of the same browser beside it answers, so the private one's
/// nothing is its privacy, not a window scripts can't see.
@MainActor
final class ScriptLittleWindowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    func testAPrivatePageInASmallWindowShowsNothing() throws {
        let browser = Browser(record: WindowRecord())
        func open(_ tab: Tab) throws -> (LittleWindow, NSWindow) {
            LittleWindow.show(tab, for: browser, front: false)
            let little = try XCTUnwrap(LittleWindow.holding(tab.id))
            return (little, try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber)))
        }
        let (plain, seen) = try open(Tab())
        defer { plain.close() }
        let (shy, unseen) = try open(Tab(shy: true))
        defer { shy.close() }

        XCTAssertEqual(seen.scriptTabs.count, 1)
        XCTAssertEqual(seen.scriptSpace, browser.space.name)
        XCTAssertTrue(unseen.scriptTabs.isEmpty)
        XCTAssertNil(unseen.scriptCurrentTab)
        XCTAssertNil(unseen.scriptSpace)
        XCTAssertNil(unseen.scriptProfile)
    }
}
