import AppKit
import XCTest
@testable import Search

/// The window's delegate in front of SwiftUI's: it forwards what it does not
/// answer, and leaves the way into and out of full screen to macOS.
@MainActor
final class FullScreenTransitionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private final class Fake: NSObject, NSWindowDelegate {
        var askedToClose = 0
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            askedToClose += 1
            return false
        }
    }

    private func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 600, height: 400),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        return window
    }

    func testAdoptKeepsTheDelegateAndForwards() {
        let window = window()
        let fake = Fake()
        window.delegate = fake
        FullScreenTransition.adopt(window)
        let transition = window.delegate as? FullScreenTransition
        XCTAssertNotNil(transition, "The transition takes the delegate's place")
        XCTAssertEqual(window.delegate?.windowShouldClose?(window), false, "What it does not do reaches the one before")
        XCTAssertEqual(fake.askedToClose, 1)
        FullScreenTransition.adopt(window)
        XCTAssertTrue(window.delegate === transition, "A second adopt does not wrap it again")
        XCTAssertEqual(window.delegate?.windowShouldClose?(window), false)
        XCTAssertEqual(fake.askedToClose, 2, "Still one hop to the fake, not two")
    }

    /// NSWindow keeps the list of what its delegate answers from when it was
    /// set: the one behind must live as long as the window, or a message on
    /// that list would reach the transition alone and crash.
    func testTheDelegateBehindLivesWithTheWindow() {
        let window = window()
        weak var gone: Fake?
        autoreleasepool {
            let fake = Fake()
            gone = fake
            window.delegate = fake
            FullScreenTransition.adopt(window)
        }
        XCTAssertNotNil(gone, "Kept alive behind the transition")
        XCTAssertEqual(window.delegate?.windowShouldClose?(window), false, "Still reached")
        XCTAssertEqual(gone?.askedToClose, 1)
    }

    /// macOS animates a picture of the window into full screen and out:
    /// Search's own zoom of the window's frame laid the page out at every
    /// step, and it caught up in jumps (10 Dec 2026).
    func testFullScreenIsLeftToMacOS() {
        let window = window()
        FullScreenTransition.adopt(window)
        XCTAssertNil(window.delegate?.customWindowsToEnterFullScreen?(for: window))
        XCTAssertNil(window.delegate?.customWindowsToExitFullScreen?(for: window))
    }

    /// Answering any of these takes full screen from macOS again. Put back
    /// only with a way in and out that has been watched on a real window:
    /// these tests can't see a page caught half laid out (#2081).
    func testNoCustomFullScreenAnimationIsAnswered() {
        let window = window()
        FullScreenTransition.adopt(window)
        let transition = window.delegate as? FullScreenTransition
        XCTAssertNotNil(transition)
        for name in [
            "customWindowsToEnterFullScreenForWindow:",
            "customWindowsToEnterFullScreenForWindow:onScreen:",
            "customWindowsToExitFullScreenForWindow:",
            "window:startCustomAnimationToEnterFullScreenWithDuration:",
            "window:startCustomAnimationToEnterFullScreenOnScreen:withDuration:",
            "window:startCustomAnimationToExitFullScreenWithDuration:",
        ] {
            XCTAssertFalse(transition?.responds(to: NSSelectorFromString(name)) ?? true, name)
        }
    }
}
