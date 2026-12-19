import XCTest
@testable import Search

@MainActor
final class InWindowFullScreenTests: XCTestCase {
    func testAvailableOnCurrentMac() {
        _ = InWindowFullScreen.available
    }

    func testKeyMatchesSettingsRow() {
        XCTAssertEqual(InWindowFullScreen.key, "fullscreen.inWindow")
    }
}
