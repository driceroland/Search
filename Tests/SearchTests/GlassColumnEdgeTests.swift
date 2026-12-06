import XCTest
@testable import Search

/// Idea 1829: with Glass on and The page as a card off, the column drew its
/// light hairline down its inner edge, a white border beside a dark page.
/// On the glass the line goes; edge to edge without glass, folded out over
/// the page, and with Home behind the tabs it stays.
@MainActor
final class GlassColumnEdgeTests: XCTestCase {
    func testNoHairlineOnTheGlassBesideThePage() {
        XCTAssertFalse(SideBar.edgeLine(onFrame: false, onGlass: true, homeBehind: false, folded: false))
    }

    func testHairlineEdgeToEdgeWithoutGlass() {
        XCTAssertTrue(SideBar.edgeLine(onFrame: false, onGlass: false, homeBehind: false, folded: false))
    }

    func testHairlineFoldedOutOverThePage() {
        // Folded, the column isn't on the glass (Browser.glassUnder).
        XCTAssertTrue(SideBar.edgeLine(onFrame: false, onGlass: false, homeBehind: false, folded: true))
    }

    func testNoHairlineBesideTheCard() {
        XCTAssertFalse(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: false, folded: false))
        XCTAssertFalse(SideBar.edgeLine(onFrame: true, onGlass: true, homeBehind: false, folded: false))
    }

    func testHomeBehindTheTabsKeepsItsLine() {
        XCTAssertTrue(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: true, folded: false))
        XCTAssertFalse(SideBar.edgeLine(onFrame: true, onGlass: false, homeBehind: true, folded: true))
    }
}
