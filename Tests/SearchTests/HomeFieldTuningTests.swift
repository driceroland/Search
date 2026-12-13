import XCTest
@testable import Search

final class HomeFieldTuningTests: XCTestCase {
    func testOlderTuningKeepsTheUsualField() throws {
        let tuning = try XCTUnwrap(HomeTuning.read(#"{"intensity":0.5}"#))
        XCTAssertEqual(tuning.intensity, 0.5)
        XCTAssertEqual(tuning.fieldPosition, .centre)
        XCTAssertEqual(tuning.fieldSize, .medium)
        XCTAssertEqual(tuning.fieldClarity, 0)
    }

    func testFieldTuningRoundTrips() {
        var tuning = HomeTuning()
        tuning.fieldPosition = .upper
        tuning.fieldSize = .large
        tuning.fieldClarity = 0.4

        XCTAssertEqual(HomeTuning.read(tuning.text), tuning)
    }

    func testUnknownFieldSizeKeepsTheOtherSettings() throws {
        let tuning = try XCTUnwrap(HomeTuning.read(
            ##"{"fieldSize":"extraLarge","fieldPosition":"upper","fieldClarity":0.4,"solid":"#FFFFFF"}"##
        ))
        XCTAssertEqual(tuning.fieldSize, .medium)
        XCTAssertEqual(tuning.fieldPosition, .upper)
        XCTAssertEqual(tuning.fieldClarity, 0.4)
        XCTAssertEqual(tuning.solid, "#FFFFFF")
    }

    func testFieldSizeScales() {
        XCTAssertEqual(FieldSize.small.scale, 0.85)
        XCTAssertEqual(FieldSize.medium.scale, 1)
        XCTAssertEqual(FieldSize.large.scale, 1.25)
    }

    func testDefaultLayoutKeepsTheUsualWidthAndBottomEdge() {
        for width: CGFloat in [500, 800] {
            let page = CGSize(width: width, height: 600)
            let field = Omnibox.fieldLayout(in: page, tuning: HomeTuning())
            XCTAssertEqual(field.width, min(560, width - 28))
            XCTAssertNil(field.top)
            XCTAssertEqual(field.bottom, page.height / 2 - 30 + 25)
        }
    }

    func testUpperLargeLayoutUsesTheScaledHeightAndWidth() {
        var tuning = HomeTuning()
        tuning.fieldPosition = .upper
        tuning.fieldSize = .large

        for width: CGFloat in [500, 800] {
            let page = CGSize(width: width, height: 600)
            let field = Omnibox.fieldLayout(in: page, tuning: tuning)
            XCTAssertEqual(field.width, min(700, width - 28))
            XCTAssertEqual(field.top, page.height * 0.24)
            XCTAssertEqual(field.bottom, page.height * 0.24 + 50 * 1.25)
        }
    }
}
