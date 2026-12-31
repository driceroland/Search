import XCTest
@testable import Search

/// The space's name above the tabs (#2156): off unless asked for, kept as
/// asked, and only drawn with spaces on.
@MainActor
final class SpaceHeadingTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndOnlyWithSpaces() {
        let saved = (Store.settings.object(forKey: Preferences.spaceHeadingKey), Store.settings.object(forKey: "spaces"))
        defer {
            Store.settings.set(saved.0, forKey: Preferences.spaceHeadingKey)
            Store.settings.set(saved.1, forKey: "spaces")
        }
        Store.settings.removeObject(forKey: Preferences.spaceHeadingKey)
        let prefs = Preferences()
        XCTAssertFalse(prefs.spaceHeading, "off unless turned on")
        XCTAssertFalse(prefs.showsSpaceHeading)

        prefs.spaceHeading = true
        XCTAssertTrue(Preferences().spaceHeading, "kept once turned on")
        prefs.usesSpaces = false
        XCTAssertFalse(prefs.showsSpaceHeading, "not without spaces")
        prefs.usesSpaces = true
        XCTAssertTrue(prefs.showsSpaceHeading)
    }

    /// A window without pins names its space, but only while there are
    /// spaces: turned off, "Personal" stayed over the tabs.
    func testAWindowWithoutPinsNamesNoSpaceWithSpacesOff() {
        XCTAssertTrue(SideBar.headed(asked: false, bare: true, spaces: true))
        XCTAssertFalse(SideBar.headed(asked: false, bare: true, spaces: false))
        XCTAssertFalse(SideBar.headed(asked: false, bare: false, spaces: true))
        XCTAssertTrue(SideBar.headed(asked: true, bare: false, spaces: true))
    }
}
