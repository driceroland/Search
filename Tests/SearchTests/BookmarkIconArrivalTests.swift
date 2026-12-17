import AppKit
import Combine
import XCTest
@testable import Search

/// The bookmarks draw their icons from the cache: an icon that arrives says
/// so, so the bar and the column draw again, rather than keeping a letter
/// until the pointer goes over the bookmark (after Clear History, say).
@MainActor
final class BookmarkIconArrivalTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAnArrivingIconIsAnnounced() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        var told = 0
        let watch = icons.arrivals.objectWillChange.sink { told += 1 }
        defer { watch.cancel() }
        let before = icons.arrivals.count
        await icons.adopt(png, for: "bookmark-icon-arrival.example")
        XCTAssertNotNil(icons.cached("bookmark-icon-arrival.example"))
        XCTAssertEqual(icons.arrivals.count, before + 1, "the arrival is said")
        XCTAssertEqual(told, 1, "and whatever watches draws again")
    }
}
