import XCTest
@testable import Search

final class OwnPageMetricsTests: XCTestCase {
    func testListWidthStaysCenteredComfortableColumn() {
        XCTAssertEqual(OwnPageMetrics.listWidth(card: 560, in: 1400), 624)
        XCTAssertEqual(OwnPageMetrics.listWidth(card: 600, in: 1400), 664)
        XCTAssertEqual(OwnPageMetrics.listWidth(card: 600, in: 800), 664)
        XCTAssertEqual(OwnPageMetrics.listWidth(card: 560, in: 500), 444)
    }

    func testSettingsWidthCapsWithoutFillingThePane() {
        XCTAssertEqual(OwnPageMetrics.settingsWidth(in: 1400), 680)
        XCTAssertEqual(OwnPageMetrics.settingsWidth(in: 700), 644)
        XCTAssertEqual(OwnPageMetrics.settingsWidth(in: 500), 600)
    }
}
