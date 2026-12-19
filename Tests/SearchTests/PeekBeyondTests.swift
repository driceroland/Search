import WebKit
import XCTest
@testable import Search

/// Another profile's tabs drawn for a swipe (PeekBeyond.swift) are pictures:
/// they never open that profile's store, with its cookies.
@MainActor
final class PeekBeyondTests: XCTestCase {
    func testADrawnTabHasAnEmptyStoreOfNoProfile() {
        let one = Tab(drawing: ()), two = Tab(drawing: ())
        XCTAssertFalse(one.store.isPersistent)
        XCTAssertTrue(one.store === two.store)
        XCTAssertFalse(one.store === Store.websites)
    }

    func testTheFileRowIsMadeOfDrawnTabsOnly() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/Search/PeekBeyond.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(source.contains("Tab(space:"), "a drawn row never takes a space's store")
        XCTAssertTrue(source.contains("Tab(drawing: ())"))
    }
}
