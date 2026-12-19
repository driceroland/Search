import AppKit
import XCTest
@testable import Search

/// A tab the bench opens is signed in as its own window is, not as the
/// window last in front: the bench opens into the first window, or the
/// one `--window N` names, without bringing it forward, so the space in
/// front can belong to another profile. No window is shown: the browser
/// here has none.
@MainActor
final class BenchOpenStoreTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testABenchTabUsesItsWindowsProfileStore() throws {
        _ = NSApplication.shared
        let work = Profiles.shared.add(named: "Bench Store Work")
        defer { Profiles.shared.delete(work.id) }
        let current = Spaces.current
        defer { Spaces.current = current }
        let browser = Browser(record: WindowRecord(space: work.home))
        defer { browser.closeAll() }
        XCTAssertEqual(browser.profileID, work.id)
        // A Personal window was the last one in front.
        Spaces.current = Space.firstID

        let tab = browser.benchOpen(try XCTUnwrap(URL(string: "about:blank")))
        defer { tab.close() }
        XCTAssertEqual(
            tab.web.configuration.websiteDataStore.identifier,
            work.id,
            "the tab takes its window's profile store, not Personal's"
        )
    }
}
