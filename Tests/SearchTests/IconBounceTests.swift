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
