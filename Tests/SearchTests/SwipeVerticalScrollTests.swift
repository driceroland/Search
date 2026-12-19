import AppKit
import WebKit
import XCTest
@testable import Search

/// A vertical scroll that wobbles sideways for its first few points — common
/// when scrolling a grid on a trackpad — must not lock into a swipe back.
@MainActor
final class SwipeVerticalScrollTests: XCTestCase {
    private var oldTesting: Bool?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        oldTesting = Swipe.testing
        Swipe.testing = true
    }

    override func tearDown() {
        Swipe.testing = oldTesting
        super.tearDown()
    }

    private func makePage() -> PageView {
        let page = PageView(frame: CGRect(x: 0, y: 0, width: 600, height: 400), configuration: WKWebViewConfiguration())
        return page
    }

    private func wheel(phase: Int64, dx: Double = 0, dy: Double = 0, momentum: Int64 = 0) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(dy),
            wheel2: Int32(dx),
            wheel3: 0
        ))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx))
        return try XCTUnwrap(NSEvent(cgEvent: cg))
    }

    func testSidewaysWobbleThenVerticalScrollCancelsSwipe() throws {
        let page = makePage()
        var pulls: [Pull?] = []
        var left = false
        page.onPull = { pulls.append($0) }
        page.leave = { left = true }

        // Start slightly sideways (9 pt > 6 pt, 9 > 2 * 1.3), then scroll vertically
        // with natural slight rightward drift that would otherwise pass 70 pt.
        page.scrollWheel(with: try wheel(phase: 1))
        page.scrollWheel(with: try wheel(phase: 2, dx: 9, dy: -2))
        page.answer(free: true)
        for _ in 0..<20 {
            page.scrollWheel(with: try wheel(phase: 2, dx: 4, dy: -20))
        }
        page.scrollWheel(with: try wheel(phase: 4))

        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertFalse(left, "vertical scroll after sideways wobble must not swipe back")
        XCTAssertNil(pulls.last ?? nil, "any initial pull disc must be cleared once vertical scroll dominates")
    }

    func testBeganVerticalDeltaCountsTowardAxis() throws {
        let page = makePage()
        var pulls: [Pull?] = []
        var left = false
        page.onPull = { pulls.append($0) }
        page.leave = { left = true }

        // Trackpad delivers an initial vertical delta on .began before a slight
        // sideways wobble on .changed; total Y outweighs X so it stays vertical.
        page.scrollWheel(with: try wheel(phase: 1, dx: 0, dy: -10))
        page.scrollWheel(with: try wheel(phase: 2, dx: 8, dy: -2))
        page.answer(free: true)
        for _ in 0..<10 {
            page.scrollWheel(with: try wheel(phase: 2, dx: 8, dy: 0))
        }
        page.scrollWheel(with: try wheel(phase: 4))

        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertFalse(left, "gesture that began vertically must stay vertical")
        XCTAssertTrue(pulls.compactMap { $0 }.isEmpty)
    }

    func testPlainAndTiltedSidewaysSwipesStillArm() throws {
        let page = makePage()
        var lastPull: Pull?
        page.onPull = { lastPull = $0 }
        page.leave = {}

        // Plain sideways swipe.
        page.scrollWheel(with: try wheel(phase: 1))
        page.scrollWheel(with: try wheel(phase: 2, dx: 20, dy: 0))
        page.answer(free: true)
        for _ in 0..<5 {
            page.scrollWheel(with: try wheel(phase: 2, dx: 20, dy: 0))
        }
        XCTAssertEqual(lastPull?.armed, true)
        page.scrollWheel(with: try wheel(phase: 8)) // cancelled

        // Tilted 2:1 sideways swipe at rest (as in swipe_intent.py).
        lastPull = nil
        page.scrollWheel(with: try wheel(phase: 1))
        page.scrollWheel(with: try wheel(phase: 2, dx: 20, dy: -10))
        page.answer(free: true)
        for _ in 0..<6 {
            page.scrollWheel(with: try wheel(phase: 2, dx: 20, dy: -10))
        }
        XCTAssertEqual(lastPull?.armed, true)
        page.scrollWheel(with: try wheel(phase: 8))
    }

    func testTakenReplyDuringVerticalScrollDoesNotBlockNextSidewaysSwipe() throws {
        let page = makePage()
        var lastPull: Pull?
        page.onPull = { lastPull = $0 }
        page.leave = {}

        // Scroll vertically (axis == .down), receive a diagonal "taken" reply.
        page.scrollWheel(with: try wheel(phase: 1))
        page.scrollWheel(with: try wheel(phase: 2, dx: 1, dy: -20))
        page.answer(free: false)
        page.scrollWheel(with: try wheel(phase: 4))

        // Immediately start a plainly sideways swipe: must not be refused by
        // the vertical scroll's taken reply.
        page.scrollWheel(with: try wheel(phase: 1))
        for _ in 0..<6 {
            page.scrollWheel(with: try wheel(phase: 2, dx: 20, dy: 0))
        }
        page.answer(free: true)
        XCTAssertEqual(lastPull?.armed, true)
        page.scrollWheel(with: try wheel(phase: 8))
    }
}
