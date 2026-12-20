import AppKit
import XCTest
@testable import Search

/// Where the site card goes under the address bar (#1967): from the bar
/// across the top, its right edge lined up with the bar's end, where the
/// Site Settings button is; anywhere else, as it was, its left edge 12
/// points before the field's.
@MainActor
final class SiteCardPlacementTests: XCTestCase {
    private let card = NSSize(width: 300, height: 400)
    private let bar = NSRect(x: 600, y: 900, width: 340, height: 28)

    func testAcrossTheTopItLinesUpWithTheButtonsEnd() {
        let (origin, above) = SiteCardPanel.placement(card, under: bar, on: nil, trailing: true)
        XCTAssertEqual(origin.x + card.width, bar.maxX)
        XCTAssertEqual(origin.y, bar.minY - 12 - card.height)
        XCTAssertFalse(above)
    }

    /// The bar above the page is as wide as the row across the top: its
    /// card goes under the button's end too (#2137).
    func testTheBarAboveThePageLinesUpAtTheEndToo() {
        XCTAssertTrue(Toolbar.cardAtEnd)
    }

    func testElsewhereItStaysAtTheStart() {
        let (origin, above) = SiteCardPanel.placement(card, under: bar, on: nil)
        XCTAssertEqual(origin.x, bar.minX - 12)
        XCTAssertEqual(origin.y, bar.minY - 12 - card.height)
        XCTAssertFalse(above)
    }

    func testItStaysOnTheScreen() {
        guard let screen = NSScreen.screens.first else {
            return
        }
        let edge = NSRect(x: screen.visibleFrame.minX + 20, y: screen.visibleFrame.midY, width: 100, height: 28)
        let (origin, _) = SiteCardPanel.placement(card, under: edge, on: screen, trailing: true)
        XCTAssertGreaterThanOrEqual(origin.x, screen.visibleFrame.minX + 8)
    }
}
