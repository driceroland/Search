import AppKit
import XCTest
@testable import Search

/// Search's own full-screen transition: the window's own frame zooms, in
/// place of macOS's crossfade, which showed the window's content twice.
@MainActor
final class FullScreenTransitionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private final class Fake: NSObject, NSWindowDelegate {
        var askedToClose = 0
        func windowShouldClose(_ sender: NSWindow) -> Bool { askedToClose += 1; return false }
    }

    /// The alpha the code asked for: Tests/NoWindows keeps every window's
    /// own at 0, so the window can't be read for it.
    private final class Recording: NSWindow {
        var askedAlpha: CGFloat?
        /// Where the test puts the window is where it stays: AppKit would
        /// move a titled window clear of the Dock and the menu bar.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var alphaValue: CGFloat {
            get { super.alphaValue }
            set { askedAlpha = newValue; super.alphaValue = newValue }
        }
    }

    private func window() -> Recording {
        _ = NSApplication.shared
        let window = Recording(contentRect: NSRect(x: 100, y: 100, width: 600, height: 400),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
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

    func testExitWithoutAKnownFrameIsLeftToMacOS() {
        let window = window()
        FullScreenTransition.adopt(window)
        XCTAssertNil(window.delegate?.customWindowsToExitFullScreen?(for: window))
    }

    func testEnterRemembersTheFrame() {
        let window = window()
        FullScreenTransition.adopt(window)
        XCTAssertEqual(window.delegate?.customWindowsToEnterFullScreen?(for: window), [window])
        XCTAssertEqual(window.delegate?.customWindowsToExitFullScreen?(for: window), [window])
    }

    func testFailedTransitionShowsTheWindow() {
        let window = window()
        FullScreenTransition.adopt(window)
        window.alphaValue = 0
        window.delegate?.windowDidFailToExitFullScreen?(window)
        XCTAssertEqual(window.askedAlpha, 1)
    }

    /// The window's own frame moves there, seen all the way: no fade, no
    /// picture. `done` (where entering puts the mask) only once it is there.
    func testZoomEndsAtTheFrameSeenThenDone() {
        let window = window()
        window.alphaValue = 0
        let target = NSRect(x: 0, y: 0, width: 900, height: 700)
        var frameAtDone: NSRect?
        FullScreenTransition.zoom(window, to: target, within: 0.5) { frameAtDone = window.frame }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, frameAtDone == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(frameAtDone, target, "Done once there")
        XCTAssertEqual(window.frame, target)
        XCTAssertEqual(window.askedAlpha, 1, "Seen while it moves")
    }

    /// Ended before AppKit's own time is up, so didEnter and didExit find
    /// the window where it goes.
    func testZoomEndsInsideAppKitsTime() {
        let window = window()
        let target = NSRect(x: 0, y: 0, width: 900, height: 700)
        let started = Date()
        var took: TimeInterval?
        FullScreenTransition.zoom(window, to: target, within: 0.3) { took = Date().timeIntervalSince(started) }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, took == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNotNil(took)
        XCTAssertLessThan(took ?? .infinity, 0.3 + 0.1, "0.9 of AppKit's 0.3 s, give or take the run loop")
    }
}
