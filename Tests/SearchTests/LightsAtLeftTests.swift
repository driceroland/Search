import XCTest
@testable import Search

/// Settings › Appearance › Always show the address bar › Window buttons
/// always at the top left (idea 1736): when the row above the page has them,
/// and what the column and full screen make of it.
@MainActor
final class LightsAtLeftTests: XCTestCase {
    private var browser: Browser!
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let was = (prefs.sidebar, prefs.sidePosition, prefs.addressLine, prefs.addressPlace, prefs.lightsAtLeft, prefs.lightsInFullScreen)
        restore = {
            (prefs.sidebar, prefs.sidePosition, prefs.addressLine, prefs.addressPlace, prefs.lightsAtLeft, prefs.lightsInFullScreen) = was
        }
        prefs.sidebar = true
        prefs.sidePosition = .left
        prefs.addressLine = true
        prefs.addressPlace = .page
        prefs.lightsAtLeft = true
        prefs.lightsInFullScreen = false
    }

    override func tearDown() async throws {
        restore?()
        browser.closeAll()
        browser = nil
    }

    func testOffUnlessAsked() {
        browser.prefs.lightsAtLeft = false
        browser.folded = true
        XCTAssertFalse(browser.lightsInToolbar)
        browser.prefs.sidePosition = .right
        XCTAssertFalse(browser.lightsInToolbar)
        XCTAssertFalse(browser.lightsAway)
    }

    func testHiddenOrOnTheRightOnly() {
        XCTAssertFalse(browser.lightsInToolbar, "a column on the left has them in its corner already")
        browser.folded = true
        XCTAssertTrue(browser.lightsInToolbar)
        browser.folded = false
        browser.prefs.sidePosition = .right
        XCTAssertTrue(browser.lightsInToolbar)
        XCTAssertTrue(browser.lightsAway, "the column on the right keeps no room for them")
        browser.folded = true
        XCTAssertTrue(browser.lightsInToolbar)
    }

    func testNotWithoutTheRowAboveThePage() {
        browser.folded = true
        browser.prefs.addressPlace = .side
        XCTAssertFalse(browser.lightsInToolbar)
        browser.prefs.addressPlace = .page
        browser.prefs.addressLine = false
        XCTAssertFalse(browser.lightsInToolbar)
        browser.prefs.addressLine = true
        browser.prefs.sidebar = false
        XCTAssertFalse(browser.lightsInToolbar)
    }

    func testAHiddenColumnComesOutUnderTheRow() async throws {
        browser.folded = true
        XCTAssertFalse(browser.columnUnderRow, "not while it still slides away")
        browser.peeking = true
        XCTAssertTrue(browser.columnUnderRow)
        XCTAssertTrue(browser.lightsAway)
        browser.peeking = false
        XCTAssertTrue(browser.columnUnderRow)
        browser.folded = false
        XCTAssertFalse(browser.columnUnderRow)
        XCTAssertFalse(browser.lightsAway)
        browser.folded = true
        try await Task.sleep(for: .seconds(Motion.columnAway + 0.4))
        XCTAssertTrue(browser.columnUnderRow, "there before the pointer brings it out")
    }

    func testOnTheRightTheColumnKeepsItsHeight() {
        browser.prefs.sidePosition = .right
        browser.folded = true
        browser.peeking = true
        XCTAssertFalse(browser.columnUnderRow)
    }

    func testFullScreenHoldsThemOnlyWhereSearchDrawsThem() {
        browser.folded = true
        XCTAssertTrue(Toolbar.holdsLights(browser))
        browser.fullScreen = true
        XCTAssertFalse(Toolbar.holdsLights(browser), "macOS has them in its own bar")
        browser.prefs.lightsInFullScreen = true
        XCTAssertTrue(Toolbar.holdsLights(browser))
    }
}
