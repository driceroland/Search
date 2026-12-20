import AppKit
import XCTest
@testable import Search

/// Profiles in one window, in full screen: the two windows stay where they
/// are and the browsers trade them (Browsers.rehost). Nothing reaches the
/// screen: the windows are tucked ones, never ordered in.
@MainActor
final class OneWindowRehostTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// What a window's slot draws, bottom to top.
    private func drawn(_ window: NSWindow) -> [Browser]? {
        Browsers.slot(of: window)?.shown.map(\.browser)
    }

    /// Each browser's live view in a window, bottom to top: the objects
    /// themselves, so a view made again would show.
    private func views(_ window: NSWindow) -> [ObjectIdentifier] {
        Browsers.slot(of: window)?.shown.map(ObjectIdentifier.init) ?? []
    }

    /// `next` and `current` traded, the leaving view's move done at once
    /// rather than on the next turn.
    private func trade(_ next: Browser, over current: Browser) {
        Browsers.rehost(next, over: current)
        next.window.flatMap(Browsers.slot(of:))?.endMove()
    }

    /// Well past the turn a move that went on would have taken: for one
    /// ended early, which leaves no window to watch.
    private func pastTheMove() {
        let done = expectation(description: "past the move's turn")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { done.fulfill() }
        wait(for: [done], timeout: 2)
    }

    /// `read` on the next turn of the main queue, right after what was
    /// queued before it: what rehost waits before moving the leaving view.
    private func nextTurn<T>(_ read: @escaping () -> T) -> T? {
        let done = expectation(description: "one turn")
        var value: T?
        DispatchQueue.main.async {
            value = read()
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
        return value
    }

    /// Counts the times a view it is put in comes into a window or leaves
    /// one, as a hosting view's onAppear and onDisappear do.
    private final class Moves: NSView {
        var count = 0
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            count += 1
        }
    }

    func testRehostTradesWindows() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let before = wa.contentView
        trade(b, over: a)
        XCTAssertTrue(b.window === wa && a.window === wb)
        XCTAssertTrue(wa.contentView === before, "the window keeps its host; its slot changes")
        XCTAssertEqual(drawn(wa), [b])
        XCTAssertEqual(drawn(wb), [a])
        XCTAssertEqual(wa.frame.width, 900, "windows don't move")
    }

    /// The window on screen takes b's own view, moved in under a's, and a's
    /// is hidden in the same turn: the next frame shows b alone, as the
    /// swap out of full screen does. a's web views stay in it, so the other
    /// window takes a's view on the next turn.
    func testRehostHidesTheLeavingViewAndMovesItNextTurn() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first),
            vb = try XCTUnwrap(Browsers.slot(of: wb)?.shown.first)
        Browsers.rehost(b, over: a)
        XCTAssertTrue(b.window === wa && a.window === wb, "the bookkeeping at once")
        XCTAssertEqual(drawn(wa), [b, a], "b's view under a's")
        XCTAssertEqual(views(wa), [ObjectIdentifier(vb), ObjectIdentifier(va)], "the same views, moved")
        XCTAssertTrue(va.isHidden, "a's hidden in the same turn")
        XCTAssertFalse(vb.isHidden)
        XCTAssertEqual(drawn(wb), [], "nothing of a's in the other window yet")
        let after = nextTurn { [self] in (views(wa), views(wb), va.isHidden) }
        XCTAssertEqual(after?.0, [ObjectIdentifier(vb)], "only b's on screen")
        XCTAssertEqual(after?.1, [ObjectIdentifier(va)], "a's own view, not a new one, after one turn")
        XCTAssertEqual(after?.2, false, "shown again where it went")
    }

    /// The one leaving stays put in the window on screen, hidden, until it
    /// moves on the next turn: taken out and put back, its view appeared
    /// there again, taking the keyboard and its key monitor back in a
    /// window that is no longer its browser's.
    func testTheLeavingViewStaysPutUntilItsMove() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        let moves = Moves()
        va.addSubview(moves)
        moves.count = 0
        Browsers.rehost(b, over: a)
        XCTAssertEqual(moves.count, 0, "a's view never left the window on screen")
        XCTAssertTrue(va.superview === Browsers.slot(of: wa))
        XCTAssertEqual(nextTurn { moves.count }, 2, "out of the window on screen and into the other, once")
    }

    /// Rows on their way in (SpaceSwipe.ready): the move waits for them to
    /// stand still rather than taking the main thread a turn later, which
    /// stalled their glide at its start; ended by their landing.
    func testTheMoveWaitsForTheRowsComingIn() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        b.spaceSwipe = 40
        defer { b.spaceSwipe = 0 }
        Browsers.rehost(b, over: a)
        XCTAssertFalse(va.isHidden, "a's over b's until b's first frame is drawn")
        XCTAssertEqual(nextTurn { [self] in views(wb) }, [], "not moved a turn later while the rows come")
        Browsers.slot(of: wa)?.revealComing()
        XCTAssertTrue(va.isHidden, "hidden as the rows set off")
        Browsers.slot(of: wa)?.endMove()
        XCTAssertEqual(views(wb), [ObjectIdentifier(va)], "moved once they stand still")
        XCTAssertFalse(va.isHidden)
    }

    /// The leaving rows stay out while the leaving view still shows over the
    /// coming one: put back in place then, they flashed in for a frame or two.
    /// They come back once the view is hidden, or moved if that came first.
    func testTheLeavingRowsStayOutWhileTheLeavingViewShows() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        a.spaceSwipe = -120
        b.spaceSwipe = 40
        defer {
            a.spaceSwipe = 0
            b.spaceSwipe = 0
        }
        Browsers.rehost(b, over: a)
        XCTAssertEqual(a.spaceSwipe, -120, "still out while its view shows")
        XCTAssertFalse(va.isHidden)
        Browsers.slot(of: wa)?.revealComing()
        XCTAssertTrue(va.isHidden)
        XCTAssertEqual(a.spaceSwipe, 0, "back in place once hidden")
    }

    /// The move before the reveal (a second trade, a close): the rows back in
    /// place as the view goes to the tucked window, shown there.
    func testTheLeavingRowsComeBackWhenTheMoveComesFirst() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        a.spaceSwipe = -120
        b.spaceSwipe = 40
        defer {
            a.spaceSwipe = 0
            b.spaceSwipe = 0
        }
        Browsers.rehost(b, over: a)
        Browsers.slot(of: wa)?.endMove()
        XCTAssertEqual(a.spaceSwipe, 0)
        XCTAssertEqual(views(wb), [ObjectIdentifier(va)])
        XCTAssertFalse(va.isHidden)
    }

    /// The move ended early (a second trade, a close): at once, the view
    /// shown again where it goes.
    func testEndingTheMoveMovesTheLeavingViewAtOnce() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        Browsers.rehost(b, over: a)
        Browsers.slot(of: wa)?.endMove()
        XCTAssertEqual(drawn(wa), [b])
        XCTAssertEqual(views(wb), [ObjectIdentifier(va)])
        XCTAssertFalse(va.isHidden, "never left hidden")
    }

    /// Switched back before the move's turn: the first move ends at once,
    /// the second waits its turn, and each browser ends in its own window
    /// with its own view, none made again and none left hidden.
    func testRehostBackBeforeTheMove() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first),
            vb = try XCTUnwrap(Browsers.slot(of: wb)?.shown.first)
        let before = (views(wa), views(wb))
        Browsers.rehost(b, over: a)
        Browsers.rehost(a, over: b)
        XCTAssertTrue(a.window === wa && b.window === wb)
        XCTAssertEqual(drawn(wa), [a, b], "a's view back under b's, b's hidden")
        XCTAssertFalse(va.isHidden, "a's shown again as it came back")
        XCTAssertTrue(vb.isHidden)
        XCTAssertEqual(drawn(wb), [])
        afterTheMove(in: wa)
        XCTAssertEqual(views(wa), before.0, "no view made again")
        XCTAssertEqual(views(wb), before.1)
        XCTAssertFalse(va.isHidden || vb.isHidden, "none left hidden")
    }

    /// The one leaving closed before its move (a deleted profile's): the
    /// move ends at once and puts nothing of it in the window it was given.
    func testRehostThenDiscardBeforeTheMove() throws {
        let (a, b) = tuckedPair()
        let wb = try XCTUnwrap(b.window)
        let wa = try XCTUnwrap(a.window)
        let va = try XCTUnwrap(Browsers.slot(of: wa)?.shown.first)
        Browsers.rehost(b, over: a)
        Browsers.discard(a)
        XCTAssertEqual(drawn(wa), [b], "the move ended at once")
        XCTAssertFalse(va.isHidden, "never left hidden, even going nowhere")
        XCTAssertEqual(drawn(wb), [])
        pastTheMove()
        XCTAssertEqual(drawn(wb), [])
    }

    /// Neither window keeps offering the other profile's page to Handoff:
    /// the moved view offers again only for a browser with a tab in front.
    func testRehostWithdrawsHandoff() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        wa.userActivity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        wb.userActivity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        Browsers.rehost(b, over: a)
        XCTAssertNil(wa.userActivity)
        XCTAssertNil(wb.userActivity)
    }

    func testRehostTwiceGoesBack() throws {
        let (a, b) = tuckedPair()
        let wa = try XCTUnwrap(a.window), wb = try XCTUnwrap(b.window)
        Browsers.rehost(b, over: a)
        Browsers.rehost(a, over: b)
        XCTAssertTrue(a.window === wa && b.window === wb)
    }

    func testRehostKeepsTuckedOnTheBrowsers() {
        let (a, b) = tuckedPair()
        a.tucked = false
        Browsers.rehost(b, over: a)
        XCTAssertFalse(a.tucked, "rehost leaves the browser flags to bring")
        XCTAssertTrue(b.tucked)
    }

    func testHoldGivesTheSceneAnotherBrowserAndBack() {
        let scene = SceneSlot.shared.browser
        let other = Browser(record: WindowRecord())
        SceneSlot.shared.hold(other)
        XCTAssertTrue(SceneSlot.shared.browser === other && other.inScene && !scene.inScene)
        SceneSlot.shared.hold(scene)
        XCTAssertTrue(SceneSlot.shared.browser === scene && scene.inScene && !other.inScene)
    }

    /// Through SwiftUI's window, both ways: the scene's browser leaving it
    /// (it is `current`), then coming back (it is `next`). The scene's own
    /// view is SwiftUI's and stays; the slot changes instead.
    func testRehostTradesTheSceneWindowBothWays() throws {
        let scene = SceneSlot.shared.browser
        let sceneWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        sceneWindow.isReleasedWhenClosed = false
        scene.window = sceneWindow
        defer { scene.window = nil }
        let (_, b) = tuckedPair()
        let wb = try XCTUnwrap(b.window)
        let sceneView = sceneWindow.contentView

        trade(b, over: scene)
        XCTAssertTrue(SceneSlot.shared.browser === b && b.inScene && !scene.inScene)
        XCTAssertTrue(b.window === sceneWindow && scene.window === wb)
        XCTAssertTrue(sceneWindow.contentView === sceneView, "SwiftUI's window keeps its own view")
        XCTAssertTrue(Browsers.slot(of: sceneWindow) === SceneSlot.shared)
        XCTAssertEqual(drawn(sceneWindow), [b])
        XCTAssertEqual(drawn(wb), [scene], "the scene's browser in b's window")

        trade(scene, over: b)
        XCTAssertTrue(SceneSlot.shared.browser === scene && scene.inScene && !b.inScene)
        XCTAssertTrue(scene.window === sceneWindow && b.window === wb)
        XCTAssertTrue(sceneWindow.contentView === sceneView)
        XCTAssertEqual(drawn(sceneWindow), [scene])
        XCTAssertEqual(drawn(wb), [b], "b back in its window")
    }
}

extension XCTestCase {
    /// Two tucked browsers: `open` makes their windows without showing them.
    /// Closed once the test is over as a deleted profile's are, after any
    /// teardown block added later.
    @MainActor func tuckedPair() -> (Browser, Browser) {
        let a = Browser(record: WindowRecord()), b = Browser(record: WindowRecord())
        a.tucked = true
        b.tucked = true
        Browsers.open(a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        Browsers.open(b, frame: NSRect(x: 50, y: 50, width: 700, height: 500))
        addTeardownBlock {
            for browser in [a, b] where Browsers.all.contains(where: { $0 === browser }) {
                Browsers.discard(browser)
            }
        }
        return (a, b)
    }

    /// Past the leaving view's move (Browsers.rehost): the window on screen
    /// down to one view again.
    @MainActor func afterTheMove(in window: NSWindow) {
        let done = expectation(description: "the move over")
        func check() {
            if (Browsers.slot(of: window)?.shown.count ?? 0) <= 1 {
                return done.fulfill()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check() }
        }
        check()
        wait(for: [done], timeout: 2)
    }
}
