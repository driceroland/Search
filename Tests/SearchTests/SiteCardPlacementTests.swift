import AppKit
import SwiftUI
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
        guard let screen = NSScreen.screens.first else { return }
        let edge = NSRect(x: screen.visibleFrame.minX + 20, y: screen.visibleFrame.midY, width: 100, height: 28)
        let (origin, _) = SiteCardPanel.placement(card, under: edge, on: screen, trailing: true)
        XCTAssertGreaterThanOrEqual(origin.x, screen.visibleFrame.minX + 8)
    }
}

@MainActor
final class SiteCardAnchorTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testReusedRowTracksItsCurrentTabAndPreviewSetting() throws {
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 280, height: 280),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let a = UUID(), b = UUID()
        func row(_ id: UUID, previews: Bool, y: CGFloat) -> some View {
            Color.clear.frame(width: 180, height: 40)
                .modifier(SiteCardPanel.Square(id: id, on: previews, row: true))
                .offset(y: y)
                .frame(width: 280, height: 280)
        }
        let host = NSHostingView(rootView: row(a, previews: false, y: 0))
        let container = NSView(frame: window.contentLayoutRect)
        window.contentView = container
        host.frame = container.bounds
        container.addSubview(host)
        window.orderFrontRegardless()
        func show(_ id: UUID, previews: Bool, y: CGFloat) {
            host.rootView = row(id, previews: previews, y: y)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        func anchor(_ id: UUID) -> CGRect? { SiteCardPanel.pin(for: id, in: window)?.frame }

        show(a, previews: false, y: 0)
        XCTAssertNil(anchor(a))
        show(a, previews: true, y: 0)
        let initial = try XCTUnwrap(anchor(a))
        show(a, previews: true, y: 20)
        let moved = try XCTUnwrap(anchor(a))
        XCTAssertNotEqual(initial, moved)
        show(b, previews: true, y: 20)
        XCTAssertNil(anchor(a))
        XCTAssertEqual(anchor(b), moved)
        show(a, previews: false, y: 20)
        XCTAssertNil(anchor(a))
        XCTAssertNil(anchor(b))
        show(a, previews: true, y: 20)
        show(b, previews: true, y: 0)
        XCTAssertNil(anchor(a))
        XCTAssertEqual(anchor(b), initial)
    }
}
