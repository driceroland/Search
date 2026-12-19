import WebKit
import XCTest
@testable import Search

@MainActor
final class WebFontPreferencesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testNewPagesUseOnlySystemAndWebFonts() throws {
        let setter = NSSelectorFromString("_setShouldAllowUserInstalledFonts:")
        let getter = NSSelectorFromString("_shouldAllowUserInstalledFonts")
        for shy in [false, true] {
            let preferences = Web.configuration(shy: shy).preferences
            guard preferences.responds(to: setter), preferences.responds(to: getter) else {
                throw XCTSkip("This WebKit does not expose the user-installed font preference")
            }
            XCTAssertEqual(
                preferences.value(forKey: "_shouldAllowUserInstalledFonts") as? Bool,
                false,
                shy ? "private page" : "regular page"
            )
        }
    }
}
