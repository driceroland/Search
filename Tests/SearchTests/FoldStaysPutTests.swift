import XCTest
@testable import Search

/// Only ⌘S brings the folded column back: with it on, a column folded by
/// hand no longer comes out when the pointer reaches the window's edge or is
/// flung past it. Everything else the edge does is left as it was.
final class FoldStaysPutTests: XCTestCase {
    func testOffTheEdgeIsWatchedAsBefore() {
        XCTAssertTrue(Fold.edgeWatched(sidebar: true, hides: false, staysPut: false, peeking: false))
    }

    func testOnAColumnFoldedByHandStaysFolded() {
        XCTAssertFalse(Fold.edgeWatched(sidebar: true, hides: false, staysPut: true, peeking: false))
    }

    func testAColumnAlreadyOutStillGoesWhenThePointerLeaves() {
        XCTAssertTrue(Fold.edgeWatched(sidebar: true, hides: false, staysPut: true, peeking: true))
    }

    func testAColumnHiddenUntilTheEdgeStillComesFromTheEdge() {
        XCTAssertTrue(Fold.edgeWatched(sidebar: true, hides: true, staysPut: true, peeking: false))
    }

    func testTheStripAcrossTheTopIsUnchanged() {
        XCTAssertTrue(Fold.edgeWatched(sidebar: false, hides: false, staysPut: true, peeking: false))
    }

    func testTheSwitchIsInSettings() {
        let entry = SettingsIndex.items.first { $0.id == "sidebar.foldStays" }
        XCTAssertNotNil(entry)
        XCTAssertEqual(entry?.keys, ["sidebar.foldStays"])
    }
}
