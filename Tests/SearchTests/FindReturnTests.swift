import AppKit
import XCTest
@testable import Search

/// ⇧Return in Find on Page goes to the match before, Return to the next (#1873).
final class FindReturnTests: XCTestCase {
    private func key(_ flags: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        )
    }

    @MainActor func testShiftReturnGoesBack() {
        XCTAssertTrue(FindBar.forward(key([])))
        XCTAssertFalse(FindBar.forward(key(.shift)))
        XCTAssertTrue(FindBar.forward(nil))
    }
}
