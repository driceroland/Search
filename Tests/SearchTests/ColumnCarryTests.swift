import AppKit
import XCTest
@testable import Search

/// Off to another profile's space in full screen: the leaving column is a
/// picture on Core Animation, sliding out on the render server while the
/// switch holds the main thread, its real rows parked out of sight under it.
/// Played in a stand-in full-screen window; nothing reaches the screen.
@MainActor
final class ColumnCarryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var kept: (sidebar: Bool, side: SidebarPosition, motion: Bool?)?

    override func setUp() {
        super.setUp()
        let prefs = Shared.prefs
        kept = (prefs.sidebar, prefs.sidePosition, Motion.testReduceMotion)
        prefs.sidebar = true
        prefs.sidePosition = .left
        Motion.testReduceMotion = false
    }

    override func tearDown() {
        ColumnCarry.pending = nil
        if let kept {
            Shared.prefs.sidebar = kept.sidebar
            Shared.prefs.sidePosition = kept.side
            Motion.testReduceMotion = kept.motion
        }
        super.tearDown()
    }

    /// A browser shown in a slot of a window in full screen, or not.
    private func shown(full: Bool = true) -> (Browser, WindowSlot) {
        let browser = Browser(record: WindowRecord())
        let window = OneWindowFullScreenTests.Stand(false, full: full)
        let slot = WindowSlot(browser)
        window.contentView = slot
        slot.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        slot.shown.first?.frame = slot.bounds
        browser.window = window
        browser.columnRows = nil
        addTeardownBlock { ColumnCarry.cancel(in: slot) }
        return (browser, slot)
    }

    func testOnlyTheRowsBandIsPictured() throws {
        let (browser, slot) = shown()
        browser.columnRows = CGRect(x: 10, y: 100, width: 200, height: 300)
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        let clip = try XCTUnwrap(overlays(slot).first)
        let width = browser.prefs.columnWidth
        // The view fills the slot; flipped or not, the band is 100 down from the top.
        XCTAssertEqual(clip.frame, CGRect(x: 0, y: slot.isFlipped ? 100 : 600 - 400, width: width - 1, height: 300))
    }

    func testTheRowsBandOnTheRight() throws {
        Shared.prefs.sidePosition = .right
        let (browser, slot) = shown()
        browser.columnRows = CGRect(x: 600, y: 100, width: 200, height: 300)
        XCTAssertTrue(ColumnCarry.start(browser, step: -1, speed: nil))
        let clip = try XCTUnwrap(overlays(slot).first)
        let width = browser.prefs.columnWidth
        XCTAssertEqual(
            clip.frame,
            CGRect(x: 800 - width + 1, y: slot.isFlipped ? 100 : 200, width: width - 1, height: 300)
        )
    }

    func testNoRowsBandMeansTheWholeColumn() throws {
        let (browser, slot) = shown()
        browser.columnRows = CGRect(x: 0, y: 40, width: 200, height: 0)
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        let clip = try XCTUnwrap(overlays(slot).first)
        XCTAssertEqual(clip.frame.height, 600)
    }

    private func overlays(_ slot: WindowSlot) -> [CALayer] {
        slot.layer?.sublayers?.filter { $0.zPosition == 1000 } ?? []
    }

    /// The layer that moves: the one with the spring on it.
    private func picture(_ slot: WindowSlot) -> CALayer? {
        overlays(slot).first?.sublayers?.first { $0.animation(forKey: "carry") != nil }
    }

    /// The moving picture's ancestor clips it to the column, wherever it goes.
    private func assertClipped(
        _ slot: WindowSlot,
        to rect: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let moving = picture(slot), let clip = moving.superlayer else {
            return XCTFail("no moving picture", file: file, line: line)
        }
        XCTAssertTrue(clip.masksToBounds, file: file, line: line)
        XCTAssertEqual(clip.frame, rect, file: file, line: line)
        XCTAssertTrue(clip.superlayer === slot.layer, file: file, line: line)
    }

    func testLeftColumnGoingRightStaysInTheColumn() {
        let (browser, slot) = shown()
        let width = browser.prefs.columnWidth
        XCTAssertTrue(ColumnCarry.start(browser, step: -1, speed: nil))
        assertClipped(slot, to: CGRect(x: 0, y: 0, width: width - 1, height: 600))
    }

    /// The hairline on the column's inner edge stays put: it is never
    /// under the picture, so none of it slides across.
    func testTheInnerEdgeStaysOutOfThePicture() throws {
        let (browser, slot) = shown()
        let width = browser.prefs.columnWidth
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        let clip = try XCTUnwrap(overlays(slot).first)
        XCTAssertEqual(clip.frame.maxX, width - 1, "the hairline's point, width - 1 ..< width, is bare")
    }

    func testRightColumnGoingLeftStaysInTheColumn() {
        Shared.prefs.sidePosition = .right
        let (browser, slot) = shown()
        let width = browser.prefs.columnWidth
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        assertClipped(slot, to: CGRect(x: 800 - width + 1, y: 0, width: width - 1, height: 600))
    }

    /// The turn before the switch: another ⌃N or menu pick does nothing.
    func testASecondGoWhileTheSwitchIsPendingDoesNothing() {
        let (browser, _) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        XCTAssertNotNil(ColumnCarry.pending)
        let heading = UUID()
        browser.spaceHeading = heading
        browser.goToSpace(UUID())
        XCTAssertEqual(browser.spaceHeading, heading, "not acted on")
        XCTAssertEqual(browser.spaceSwipe, SpaceSwipe.parked(browser, step: 1), "rows still parked")
    }

    /// Switched away meanwhile: the picture comes down and the rows come
    /// back, the switch never made.
    func testTheDeferredSwitchGivesUpOnStaleState() {
        let (browser, slot) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        var switched = false
        ColumnCarry.afterTurn(browser) { switched = true }
        browser.tucked = true
        let done = expectation(description: "one turn")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertFalse(switched)
        XCTAssertNil(ColumnCarry.pending)
        XCTAssertTrue(overlays(slot).isEmpty)
        XCTAssertEqual(browser.spaceSwipe, 0)
    }

    func testTheDeferredSwitchGoesOnWhenNothingChanged() {
        let (browser, _) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        var switched = false
        ColumnCarry.afterTurn(browser) { switched = true }
        let done = expectation(description: "one turn")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertTrue(switched)
        XCTAssertNil(ColumnCarry.pending)
    }

    func testStartPutsOneOverlayOverTheColumnAndParksTheRows() throws {
        let (browser, slot) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        let layer = try XCTUnwrap(overlays(slot).first)
        XCTAssertEqual(overlays(slot).count, 1)
        let width = browser.prefs.columnWidth
        XCTAssertEqual(layer.bounds.size, CGSize(width: width - 1, height: 600))
        XCTAssertNotNil(picture(slot)?.contents)
        XCTAssertEqual(browser.spaceSwipe, -1 * 4 * SpaceSwipe.page(browser))
        XCTAssertTrue(ColumnCarry.sliding)
    }

    func testTheOverlaySpringsOutTheWayOfTheStep() throws {
        let (browser, slot) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: -400))
        let layer = try XCTUnwrap(picture(slot))
        let spring = try XCTUnwrap(layer.animation(forKey: "carry") as? CASpringAnimation)
        XCTAssertEqual(spring.keyPath, "position.x")
        XCTAssertEqual(spring.stiffness, 1156)
        XCTAssertEqual(spring.damping, 68)
        XCTAssertEqual(spring.mass, 1)
        XCTAssertEqual(spring.duration, spring.settlingDuration)
        let width = browser.prefs.columnWidth
        XCTAssertEqual(spring.initialVelocity, 400 / width, accuracy: 0.0001, "the fingers' speed, toward the step")
        XCTAssertEqual(layer.position.x, (width - 1) / 2 - width, accuracy: 0.5, "past the column, the -step side")
        XCTAssertEqual(layer.superlayer?.frame.minX ?? -1, 0, accuracy: 0.5)
    }

    func testASecondStartReplacesTheFirst() {
        let (browser, slot) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        XCTAssertTrue(ColumnCarry.start(browser, step: -1, speed: nil))
        XCTAssertEqual(overlays(slot).count, 1)
    }

    func testNoOverlayOutOfFullScreenFoldedOrReduced() {
        let (windowed, inWindow) = shown(full: false)
        XCTAssertFalse(ColumnCarry.start(windowed, step: 1, speed: nil))
        XCTAssertTrue(overlays(inWindow).isEmpty)
        XCTAssertEqual(windowed.spaceSwipe, 0, "rows left as they are")

        let (folded, foldedSlot) = shown()
        folded.folded = true
        XCTAssertFalse(ColumnCarry.start(folded, step: 1, speed: nil))
        XCTAssertTrue(overlays(foldedSlot).isEmpty)

        let (reduced, reducedSlot) = shown()
        Motion.testReduceMotion = true
        XCTAssertFalse(ColumnCarry.start(reduced, step: 1, speed: nil))
        XCTAssertTrue(overlays(reducedSlot).isEmpty)
        Motion.testReduceMotion = false

        let (barred, barredSlot) = shown()
        Shared.prefs.sidebar = false
        XCTAssertFalse(ColumnCarry.start(barred, step: 1, speed: nil))
        XCTAssertTrue(overlays(barredSlot).isEmpty)
    }

    func testRetireRemovesTheOverlay() {
        let (browser, slot) = shown()
        Browsers.register(browser)
        XCTAssertTrue(ColumnCarry.start(browser, step: 1, speed: nil))
        Browsers.discard(browser)
        XCTAssertTrue(overlays(slot).isEmpty)
        XCTAssertFalse(ColumnCarry.sliding)
    }

    func testRightColumnSlidesFromTheRight() throws {
        Shared.prefs.sidePosition = .right
        let (browser, slot) = shown()
        XCTAssertTrue(ColumnCarry.start(browser, step: -1, speed: nil))
        let clip = try XCTUnwrap(overlays(slot).first)
        let layer = try XCTUnwrap(picture(slot))
        let width = browser.prefs.columnWidth
        XCTAssertEqual(clip.frame, CGRect(x: 800 - width + 1, y: 0, width: width - 1, height: 600))
        XCTAssertEqual(layer.position.x, (width - 1) / 2 + width, accuracy: 0.5, "out past the right edge")
        XCTAssertEqual(browser.spaceSwipe, 4 * SpaceSwipe.page(browser))
    }

    /// Task 1's rule: a trade's leaving view still showing keeps its rows
    /// out; otherwise they come back to their place.
    func testRowsStayOutOnlyWhileATradesLeavingViewShows() {
        XCTAssertTrue(SpaceSwipe.rowsStayOut(tucked: true, revealing: true))
        XCTAssertFalse(SpaceSwipe.rowsStayOut(tucked: true, revealing: false))
        XCTAssertFalse(SpaceSwipe.rowsStayOut(tucked: false, revealing: true))
    }
}
