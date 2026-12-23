import XCTest
@testable import Search

/// One button per space › Spaces of every profile (#2737).
@MainActor
final class SpaceButtonsEveryProfileTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheRowShowsThoseAroundTheOneOnScreen() {
        XCTAssertEqual(SpaceButtons.around(2, of: 4, room: 9), 0 ..< 4)
        XCTAssertEqual(SpaceButtons.around(0, of: 15, room: 5), 0 ..< 5)
        XCTAssertEqual(SpaceButtons.around(7, of: 15, room: 5), 5 ..< 10)
        XCTAssertEqual(SpaceButtons.around(14, of: 15, room: 5), 10 ..< 15)
        XCTAssertEqual(SpaceButtons.around(3, of: 15, room: 1), 3 ..< 4)
    }

    func testOffOrWithOneProfileTheRowIsThisProfiles() {
        let browser = Browser(record: WindowRecord())
        let was = browser.prefs.spaceButtonsEveryProfile
        defer { browser.prefs.spaceButtonsEveryProfile = was; browser.closeAll() }
        for on in [false, true] {
            browser.prefs.spaceButtonsEveryProfile = on
            XCTAssertEqual(browser.buttonSpaces.map(\.id), browser.spaces.map(\.id))
            XCTAssertEqual(SpaceButtons.shown(for: browser).map(\.id), browser.spaces.map(\.id))
        }
    }
}
