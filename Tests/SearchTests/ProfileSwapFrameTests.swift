import AppKit
import XCTest
@testable import Search

/// A profile's window taking another's place in one window keeps that
/// place as it comes in (ideas 1704, 1672): a resize from anything but a
/// hand on its edge, in the moment after, is undone before it is drawn;
/// once the moment is over, the window is anyone's to size again.
@MainActor
final class ProfileSwapFrameTests: XCTestCase {
    private func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1400, height: 860),
            styleMask: [.titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        return window
    }

    func testAResizeAsItComesInIsUndone() {
        let window = window()
        defer { window.close() }
        let place = window.frame
        FrameHold.hold(window, at: place)
        XCTAssertTrue(FrameHold.isHeld(window))
        // As SwiftUI or macOS sizing it again as it came on screen did.
        window.setFrame(NSRect(x: place.minX + 60, y: place.minY + 40, width: 1180, height: 780), display: false)
        XCTAssertEqual(window.frame, place, "put straight back")
    }

    func testOnceTheMomentIsOverTheWindowIsFree() async throws {
        let window = window()
        defer { window.close() }
        let place = window.frame
        FrameHold.hold(window, at: place, for: 0.1)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(FrameHold.isHeld(window))
        let smaller = NSRect(x: place.minX, y: place.minY, width: 1000, height: 700)
        window.setFrame(smaller, display: false)
        XCTAssertEqual(window.frame, smaller, "a resize later is kept")
    }
}
