import XCTest
@testable import Search

/// A window-centred field moves only far enough to clear the sidebar, not
/// half a column in a single frame when crossing the clearance threshold.
final class WindowFieldColumnTests: XCTestCase {
    func testFieldWidthFitsItsRoom() {
        XCTAssertEqual(Omnibox.width(in: 1400), Metrics.fieldWidth)
        XCTAssertEqual(Omnibox.width(in: 400), 372)
        XCTAssertEqual(Omnibox.width(in: 10), 0)
    }

    func testWideWindowCentresOnTheWindow() {
        XCTAssertEqual(Omnibox.columnInset(window: 1400, column: 260), 0)
    }

    func testRecordedThresholdDoesNotJump() {
        // 1180pt window / 560pt field / 14pt clearance: threshold 296.
        XCTAssertEqual(Omnibox.columnInset(window: 1180, column: 296), 0)
        XCTAssertEqual(Omnibox.columnInset(window: 1180, column: 297), 2)
        XCTAssertEqual(Omnibox.columnInset(window: 1180, column: 304), 16)
        XCTAssertEqual(Omnibox.columnInset(window: 1180, column: 295), 0)
    }

    func testNarrowWindowFitsToThePage() {
        XCTAssertEqual(Omnibox.columnInset(window: 752, column: 260), 260)
        XCTAssertEqual(Omnibox.width(in: 752 - 260), 464)
    }

    func testNoColumnNeverPads() {
        XCTAssertEqual(Omnibox.columnInset(window: 300, column: 0), 0)
    }

    func testClearanceAndSymmetryThroughoutResizing() {
        for window: CGFloat in [640, 752, 900, 1180, 1400, 1800] {
            for scale: CGFloat in [0.8, 1, 1.2] {
                for column in stride(from: CGFloat(120), through: min(460, window - 40), by: 1) {
                    let inset = Omnibox.columnInset(window: window, column: column, scale: scale)
                    let width = Omnibox.width(in: window - inset, scale: scale)
                    let left = (window + inset - width) / 2
                    let right = (window - inset + width) / 2
                    XCTAssertGreaterThanOrEqual(left + 0.0001, column + 14)
                    XCTAssertLessThanOrEqual(right - 0.0001, window - column - 14)
                    XCTAssertLessThanOrEqual(inset, column)
                    XCTAssertGreaterThanOrEqual(inset, 0)
                }
            }
        }
    }

    func testRapidReversingDragCannotMoveCentreFasterThanPointer() {
        let widths: [CGFloat] = [232, 280, 296, 310, 285, 332, 296, 297, 296, 170, 380, 240]
        for window: CGFloat in [752, 900, 1180, 1400] {
            for (a, b) in zip(widths, widths.dropFirst()) {
                let leftBefore = Omnibox.columnInset(window: window, column: a) / 2
                let leftAfter = Omnibox.columnInset(window: window, column: b) / 2
                XCTAssertLessThanOrEqual(abs(leftAfter - leftBefore), abs(b - a) + 0.0001)
            }
        }
    }

    func testWindowResizeCrossesThresholdContinuously() {
        let column: CGFloat = 260
        let threshold = Metrics.fieldWidth + 2 * (column + 14)
        XCTAssertEqual(Omnibox.columnInset(window: threshold, column: column), 0)
        XCTAssertEqual(Omnibox.columnInset(window: threshold - 1, column: column), 1)
        XCTAssertEqual(Omnibox.columnInset(window: threshold + 1, column: column), 0)
    }
}
