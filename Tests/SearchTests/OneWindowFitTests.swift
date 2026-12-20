import AppKit
import XCTest
@testable import Search

/// Profiles in one window, in full screen: the tucked windows kept at the
/// size and layout of the one on screen (OneWindow.fit), so a trade moves
/// each view on as it was, and back at their own once out of full screen.
@MainActor
final class OneWindowFitTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// Two merged windows as bring leaves them before a trade: `a` on
    /// screen, `b` tucked.
    private func merged() -> (Browser, Browser) {
        let (a, b) = tuckedPair()
        let group = UUID()
        a.mergeID = group
        b.mergeID = group
        a.tucked = false
        // Apart again before they are closed, as windows of their own.
        addTeardownBlock {
            a.mergeID = nil
            b.mergeID = nil
            a.tucked = true
            b.tucked = true
        }
        return (a, b)
    }

    /// `a` on screen in a window in full screen, `b` tucked in its own:
    /// a merged window in full screen.
    private func inFullScreen() throws -> (Browser, Browser, NSWindow) {
        let (a, b) = merged()
        let full = OneWindowFullScreenTests.Stand(true, full: true)
        full.contentView = Browsers.host(for: a)
        let own = try XCTUnwrap(a.window)
        a.window = full
        a.fullScreen = true
        addTeardownBlock { a.window = own }
        return (a, b, full)
    }

    /// The window out of sight takes the full-screen window's content size
    /// before the views move: neither live view is laid out again at
    /// another size as it goes.
    func testRehostSizesTheTuckedWindowAsTheShownOne() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        XCTAssertNotEqual(wb.contentView?.frame.size, wa.contentView?.frame.size)
        let shownFrame = wa.frame
        Browsers.rehost(b, over: a)
        XCTAssertEqual(wb.contentView?.frame.size, wa.contentView?.frame.size)
        XCTAssertEqual(wa.frame, shownFrame, "the one on screen untouched")
        XCTAssertFalse(wb.isVisible, "never ordered in")
    }

    /// Out of full screen, the tucked window takes back the frame it had
    /// before the trade made it the full-screen window's size, and that
    /// frame is the one written down meanwhile.
    func testLeavingFullScreenPutsTheTuckedWindowBack() throws {
        let (a, b) = merged()
        let wb = try XCTUnwrap(b.window)
        let own = wb.frame
        b.tucked = false
        a.tucked = true
        Browsers.rehost(b, over: a)
        XCTAssertNotEqual(wb.frame, own, "fitted")
        XCTAssertEqual(Browsers.record(of: a, rows: false).rect, own, "its own frame written down, not the fitted one")
        OneWindow.unfitTucked(around: b)
        XCTAssertEqual(wb.frame, own)
        XCTAssertFalse(wb.isVisible)
    }

    /// The setting turned off after a trade: the tucked window comes out a
    /// step from its own frame, not from the full-screen size.
    func testUnmergeAfterAFitCascadesFromTheOwnFrame() throws {
        let (a, b) = merged()
        let wb = try XCTUnwrap(b.window)
        let own = wb.frame
        b.tucked = false
        a.tucked = true
        Browsers.rehost(b, over: a)
        XCTAssertNotEqual(wb.frame.size, own.size)
        Browsers.unmerge()
        XCTAssertEqual(wb.frame.size, own.size)
    }

    /// The coming profile is laid out for full screen before it comes: in
    /// the same turn as the trade, before any dress in its new window, and
    /// the one leaving keeps its full-screen layout in the tucked window.
    func testTheComingBrowserIsLaidOutForFullScreen() throws {
        let (a, b, full) = try inFullScreen()
        XCTAssertFalse(b.fullScreen)
        XCTAssertNotNil(Browsers.slot(of: full)?.shown.first)
        b.tucked = false
        a.tucked = true
        Browsers.rehost(b, over: a)
        XCTAssertNotNil(Browsers.slot(of: full)?.shown.first { $0.browser === b })
        XCTAssertTrue(b.fullScreen, "full-screen layout as it is laid out")
        XCTAssertTrue(a.fullScreen)
        afterTheMove(in: full)
        XCTAssertTrue(a.fullScreen, "kept in the tucked window, for the way back")
        XCTAssertTrue(b.fullScreen)
    }

    /// Entering full screen, the tucked windows take its layout with its
    /// size; leaving it, their windowed one back with their frame.
    func testTuckedSiblingsFollowFullScreenLayout() throws {
        let (a, b, _) = try inFullScreen()
        OneWindow.fitTucked(around: a)
        XCTAssertTrue(b.fullScreen)
        OneWindow.unfitTucked(around: a)
        XCTAssertFalse(b.fullScreen)
    }

    /// The setting turned off in full screen: the tucked windows come out
    /// as windows, laid out as windows.
    func testUnmergeInFullScreenGivesWindowedLayout() throws {
        let (a, b, _) = try inFullScreen()
        OneWindow.fitTucked(around: a)
        XCTAssertTrue(b.fullScreen)
        Browsers.unmerge()
        XCTAssertFalse(b.fullScreen)
        XCTAssertTrue(a.fullScreen, "the one on screen as it is")
    }

    /// Brought in out of full screen (the windows swapped, no trade): its
    /// windowed layout, whatever it kept while tucked.
    func testBroughtInOutOfFullScreenIsLaidOutAsAWindow() throws {
        let (a, b) = merged()
        b.fullScreen = true
        Browsers.bring(b, over: a)
        XCTAssertFalse(b.fullScreen)
    }
}
