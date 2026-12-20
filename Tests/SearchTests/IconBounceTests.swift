import XCTest
@testable import Search

/// The icons of the space bar and the spaces' tray grow, shrink and spring
/// back only while animations are allowed: Reduce animations, or the Mac's
/// Reduce Motion, keeps them at their own size.
@MainActor
final class IconBounceTests: XCTestCase {
    private var kept: (instant: Bool, reduce: Bool?) = (false, nil)

    override func setUp() {
        kept = (Motion.instant, Motion.testReduceMotion)
        Motion.testReduceMotion = false
        Motion.instant = false
    }

    override func tearDown() {
        Motion.instant = kept.instant
        Motion.testReduceMotion = kept.reduce
    }

    func testMovesWithAnimationsOn() {
        XCTAssertFalse(IconBounce.still(on: true))
    }

    func testStillWithReduceAnimations() {
        Motion.instant = true
        XCTAssertTrue(IconBounce.still(on: true))
    }

    func testStillWithReduceMotion() {
        Motion.testReduceMotion = true
        XCTAssertTrue(IconBounce.still(on: true))
    }

    func testStillWhenTurnedOffForTheButton() {
        XCTAssertTrue(IconBounce.still(on: false))
    }
}

/// Which of the tray's icons move their own way under the pointer, and
/// that each one that runs on comes back to rest at a whole turn.
final class IconMotionTests: XCTestCase {
    func testEachPlaceHasItsMotion() {
        XCTAssertEqual(IconMotion(symbol: "clock"), .clockBack)
        XCTAssertEqual(IconMotion(symbol: "archivebox"), .lid)
        XCTAssertEqual(IconMotion(symbol: "gearshape"), .spin)
        XCTAssertEqual(IconMotion(symbol: "arrow.down.circle"), .drop)
        XCTAssertEqual(IconMotion(symbol: "bookmark"), .tilt)
        XCTAssertEqual(IconMotion(symbol: "rectangle.split.3x1"), .split)
        XCTAssertEqual(IconMotion(symbol: "square.on.square"), .stack)
        XCTAssertNil(IconMotion(symbol: "plus"))
    }

    func testOnlyTheRunningOnesHaveAPeriod() {
        XCTAssertNotNil(IconMotion.clockBack.period)
        XCTAssertNotNil(IconMotion.spin.period)
        XCTAssertNotNil(IconMotion.tilt.period)
        XCTAssertNil(IconMotion.lid.period)
        XCTAssertNil(IconMotion.split.period)
        // Downloads' arrow dips once and Spaces' squares part: no turns.
        XCTAssertNil(IconMotion.drop.period)
        XCTAssertNil(IconMotion.stack.period)
    }
}
