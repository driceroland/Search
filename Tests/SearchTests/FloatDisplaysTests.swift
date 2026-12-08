import AppKit
import XCTest
@testable import Search

final class FloatDisplaysTests: XCTestCase {
    // Two displays side by side, the second a little lower.
    private let left = NSRect(x: 0, y: 0, width: 1512, height: 982)
    private let right = NSRect(x: 1512, y: -200, width: 1920, height: 1080)

    func testPushingAtTheSideWithADisplayPastItGoesOver() {
        let moved = NSRect(x: 1300, y: 300, width: 440, height: 247)
        let spot = NSPoint(x: 1512 - 6 - 440, y: 300)
        XCTAssertTrue(Float.crossing(moved, kept: spot, from: left, toward: [left, right]))
        // And back the other way.
        let back = NSRect(x: 1400, y: 300, width: 440, height: 247)
        XCTAssertTrue(Float.crossing(back, kept: NSPoint(x: 1518, y: 300), from: right, toward: [left, right]))
    }

    func testPushingAtASideWithNothingPastItIsHeld() {
        // The left display's left side, and its top: nothing beyond either.
        let off = NSRect(x: -60, y: 300, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(off, kept: NSPoint(x: 6, y: 300), from: left, toward: [left, right]))
        let up = NSRect(x: 300, y: 900, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(up, kept: NSPoint(x: 300, y: 700), from: left, toward: [left, right]))
        // Alone, nothing is ever past an edge.
        let side = NSRect(x: 1300, y: 300, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(side, kept: NSPoint(x: 1066, y: 300), from: left, toward: [left]))
        // Not pushed at all.
        XCTAssertFalse(Float.crossing(side, kept: side.origin, from: left, toward: [left, right]))
    }

    func testOnlyTheStretchOfEdgeTheWindowIsAlongCounts() {
        // The second display reaches only up to y = -200 + 1080 = 880 on the
        // right; a window pushed right above that has nothing past it.
        let high = NSRect(x: 1300, y: 900, width: 440, height: 60)
        XCTAssertFalse(Float.crossing(high, kept: NSPoint(x: 1066, y: 900), from: left, toward: [left, right]))
    }
}
