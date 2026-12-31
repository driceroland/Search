import AppKit
import XCTest
@testable import Search

/// With the tabs across the top and hidden, the strip waited 0.15 s on its
/// edge where a column hidden for good waits 0.05 s, and was felt as slow
/// (idea 1253). Both wait the same now; the strip's edge, which is also the
/// way to the menu bar, starts its wait again while the pointer still rises.
final class FoldDwellTests: XCTestCase {
    func testOnlyTheColumnInFrontTrustsThePointersPosition() {
        XCTAssertTrue(Fold.frontColumn(sidebar: true, key: true, main: false))
        XCTAssertTrue(Fold.frontColumn(sidebar: true, key: false, main: true))
        XCTAssertFalse(Fold.frontColumn(sidebar: true, key: false, main: false))
        XCTAssertFalse(Fold.frontColumn(sidebar: false, key: true, main: true))
    }

    func testTheStripWaitsNoLongerThanTheColumn() {
        XCTAssertEqual(Fold.dwell, 0.05, accuracy: 0.0001)
    }

    func testOnlyTheFrontFullScreenStripCanComeFromBehindTheMenuBar() {
        let size = CGSize(width: 1200, height: 800)
        func at(_ y: CGFloat, x: CGFloat = 400, full: Bool = true, key: Bool = true, through: CGFloat = 0) -> Bool {
            Fold.menuEdge(NSPoint(x: x, y: y), in: size, fullScreen: full, key: key, through: through)
        }
        XCTAssertTrue(at(800))
        XCTAssertTrue(at(799))
        XCTAssertFalse(at(800, full: false))
        XCTAssertFalse(at(800, key: false))
        XCTAssertFalse(at(801))
        XCTAssertFalse(at(800, x: -1))
        XCTAssertFalse(at(800, x: 1200))
        // Passing over the menu doesn't bring the tabs out. Crossing it
        // on the way back to the tabs already out keeps them there.
        XCTAssertFalse(at(770))
        XCTAssertTrue(at(770, through: 63))
        XCTAssertTrue(at(737, through: 63))
        XCTAssertFalse(at(736, through: 63))
        // Resting a few points short of the edge brings them too.
        XCTAssertTrue(at(795))
        XCTAssertFalse(at(793))
        // With the camera's band over the window, the menu bar is up there:
        // its top edge brings the tabs, its middle doesn't.
        func notch(_ y: CGFloat, through: CGFloat = 0) -> Bool {
            Fold.menuEdge(NSPoint(x: 400, y: y), in: size, above: 37, fullScreen: true, key: true, through: through)
        }
        XCTAssertTrue(notch(837))
        XCTAssertFalse(notch(820))
        XCTAssertTrue(notch(820, through: 28))
        XCTAssertFalse(notch(838))
        XCTAssertEqual(Fold.menuOverlap(menuBar: 24, above: 0), 24)
        XCTAssertEqual(Fold.menuOverlap(menuBar: 37, above: 37), 0)
        // Desktop windows only trigger when the menu bar is auto-hidden and the pointer reaches the screen top.
        XCTAssertTrue(Fold.desktopMenuTrigger(NSPoint(x: 400, y: 800), in: size, above: 0, autoHiddenMenuBar: true, menuBar: 30, key: true))
        XCTAssertFalse(Fold.desktopMenuTrigger(NSPoint(x: 400, y: 800), in: size, above: 0, autoHiddenMenuBar: false, menuBar: 30, key: true))
        XCTAssertFalse(Fold.desktopMenuTrigger(NSPoint(x: 400, y: 785), in: size, above: 0, autoHiddenMenuBar: true, menuBar: 30, key: true))
        XCTAssertFalse(Fold.desktopMenuTrigger(NSPoint(x: 400, y: 800), in: size, above: 30, autoHiddenMenuBar: true, menuBar: 30, key: true))
    }

    func testAPointerStillRisingIsOnItsWayToTheMenuBar() {
        // Window coordinates, y up: from 2 points under the top to 1.
        XCTAssertTrue(Fold.rising(from: NSPoint(x: 400, y: 797), to: NSPoint(x: 402, y: 799)))
    }

    /// A pointer crossing the window's side on its way to the one beside it
    /// keeps the wait starting again; settled, or turning back, it runs.
    func testAPointerStillHeadingOutWaits() {
        XCTAssertTrue(Fold.outward(from: NSPoint(x: 27, y: 400), to: NSPoint(x: 15, y: 402), right: false))
        XCTAssertFalse(Fold.outward(from: NSPoint(x: 15, y: 400), to: NSPoint(x: 15, y: 410), right: false))
        XCTAssertFalse(Fold.outward(from: NSPoint(x: 15, y: 400), to: NSPoint(x: 18, y: 400), right: false))
        XCTAssertTrue(Fold.outward(from: NSPoint(x: 1180, y: 400), to: NSPoint(x: 1190, y: 400), right: true))
        XCTAssertFalse(Fold.outward(from: nil, to: NSPoint(x: 15, y: 400), right: false))
    }

    /// The window under the pointer holds the column out only when it is a
    /// panel of the column's own, not Search's other window beside it.
    @MainActor func testAnotherWindowDoesntHoldTheColumnOut() {
        TestWorld.enter()
        func window() -> NSWindow {
            let made = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 200),
                                styleMask: .borderless, backing: .buffered, defer: false)
            made.isReleasedWhenClosed = false
            made.orderFrontRegardless()
            return made
        }
        let mine = window(), beside = window(), panel = window(), theirs = window()
        let first = Browser(record: WindowRecord()), second = Browser(record: WindowRecord())
        first.window = mine
        second.window = beside
        Browsers.register(first)
        Browsers.register(second)
        defer {
            for shown in [panel, theirs] { shown.parent?.removeChildWindow(shown); shown.close() }
            Browsers.discard(second)
            Browsers.discard(first)
        }
        XCTAssertFalse(Fold.ownPanel(mine.windowNumber, of: mine))
        XCTAssertFalse(Fold.ownPanel(beside.windowNumber, of: mine), "the other window")
        XCTAssertTrue(Fold.ownPanel(panel.windowNumber, of: mine), "a panel standing alone")
        mine.addChildWindow(panel, ordered: .above)
        beside.addChildWindow(theirs, ordered: .above)
        XCTAssertTrue(Fold.ownPanel(panel.windowNumber, of: mine))
        XCTAssertFalse(Fold.ownPanel(theirs.windowNumber, of: mine), "the other window's own")
    }

    func testAPointerAtRestOrAlongTheEdgeWaitsOutTheDwell() {
        // Pinned against the screen's top, it can't rise any further.
        XCTAssertFalse(Fold.rising(from: NSPoint(x: 400, y: 799), to: NSPoint(x: 400, y: 799)))
        // Along the edge, or settling back down onto it.
        XCTAssertFalse(Fold.rising(from: NSPoint(x: 400, y: 798), to: NSPoint(x: 460, y: 798)))
        XCTAssertFalse(Fold.rising(from: NSPoint(x: 400, y: 799), to: NSPoint(x: 400, y: 797)))
        // The first sample has nothing before it.
        XCTAssertFalse(Fold.rising(from: nil, to: NSPoint(x: 400, y: 799)))
    }

    /// The edge is watched on drags too: a drag in the page that reached it
    /// (a selection, Airtable's own sidebar edge 6 points in) brought the
    /// column out over the page mid-drag. Not with the left button held.
    func testTheEdgeWaitsForTheButtonToBeLetGo() {
        XCTAssertTrue(Fold.edgeBrings(pressed: 0))
        XCTAssertFalse(Fold.edgeBrings(pressed: 1))
        XCTAssertFalse(Fold.edgeBrings(pressed: 1 | 4))
        // The right or middle button alone is no drag in the page.
        XCTAssertTrue(Fold.edgeBrings(pressed: 2))
        XCTAssertTrue(Fold.edgeBrings(pressed: 4))
    }

    /// Airtable's collapsed sidebar has its button 6–12 points in, inside
    /// the hidden column's 28-point band: resting there brought the column
    /// out over it and the click went to the column (idea 1308). Off the
    /// very edge, over something of the page's, only the edge itself does.
    func testTheBandIsThePagesWhereItHasSomethingToPress() {
        XCTAssertEqual(Fold.trueEdge, 4)
        XCTAssertLessThan(Fold.trueEdge, Fold.hiddenEdge)
        // The very edge always.
        XCTAssertEqual(Fold.edgeComes(distance: 0, pageHas: true), true)
        XCTAssertEqual(Fold.edgeComes(distance: 3.9, pageHas: nil), true)
        // Off it: over a button, never; over plain page, yes; not yet
        // answered, wait.
        XCTAssertEqual(Fold.edgeComes(distance: 8, pageHas: true), false)
        XCTAssertEqual(Fold.edgeComes(distance: 8, pageHas: false), true)
        XCTAssertNil(Fold.edgeComes(distance: 8, pageHas: nil))
        XCTAssertEqual(Fold.edgeComes(distance: 27, pageHas: false), true)
    }

    /// Against the screen's edge the pointer can't overshoot, so the edge
    /// itself brings the column: the 28-point band came out over the back
    /// button on the way to it (#1901). Away from it, the band stays (#1583).
    func testTheHiddenColumnComesFromTheScreensEdgeItself() {
        XCTAssertEqual(Fold.hiddenZone(againstScreen: true), 2)
        XCTAssertLessThan(Fold.hiddenZone(againstScreen: true), Fold.trueEdge)
        XCTAssertEqual(Fold.hiddenZone(againstScreen: false), 28)
    }

    /// With another display beside the screen, the pointer doesn't stop at
    /// the screen's edge: it goes on to the other display, and sailed past
    /// the 2 points. The band stays there (#1988); only where the pointer is
    /// stopped is the edge itself enough (#1901).
    func testAScreenBesideKeepsTheBand() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let leftOf = CGRect(x: -1920, y: -98, width: 1920, height: 1080)
        let rightOf = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let above = CGRect(x: 0, y: 982, width: 1920, height: 1080)
        // The window against the main screen's left edge.
        let window = CGRect(x: 0, y: 100, width: 1200, height: 800)
        func zone(_ screens: [CGRect], right: Bool = false, window: CGRect = window, at y: CGFloat = 500) -> CGFloat {
            Fold.hiddenZone(window: window, screen: main, screens: screens, right: right, at: y)
        }
        // Alone: the screen stops the pointer, the edge itself.
        XCTAssertEqual(zone([main]), Fold.screenEdge)
        // A display on the left: the pointer crosses over, the band.
        XCTAssertEqual(zone([main, leftOf]), Fold.hiddenEdge)
        // One on the right or above leaves the left edge a wall.
        XCTAssertEqual(zone([main, rightOf]), Fold.screenEdge)
        XCTAssertEqual(zone([main, above]), Fold.screenEdge)
        // The column on the right, the window against that edge.
        let atRight = CGRect(x: 312, y: 100, width: 1200, height: 800)
        XCTAssertEqual(zone([main, leftOf], right: true, window: atRight), Fold.screenEdge)
        XCTAssertEqual(zone([main, rightOf], right: true, window: atRight), Fold.hiddenEdge)
        // A display beside only part of the side: where it lies the band,
        // past its bottom the edge stops the pointer again.
        let short = CGRect(x: -1280, y: 400, width: 1280, height: 720)
        XCTAssertEqual(zone([main, short], at: 600), Fold.hiddenEdge)
        XCTAssertEqual(zone([main, short], at: 200), Fold.screenEdge)
        // Off the screen's edge, the band as before; on no screen, too.
        XCTAssertEqual(zone([main], window: window.offsetBy(dx: 40, dy: 0)), Fold.hiddenEdge)
        XCTAssertEqual(Fold.hiddenZone(window: window, screen: nil, screens: [], right: false, at: 500), Fold.hiddenEdge)
    }
}
