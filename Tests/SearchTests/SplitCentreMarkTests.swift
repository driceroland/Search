import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class SplitCentreMarkTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The centre ring is neutral on contrasting pages, covers the complete
    /// stage at the same six-point inset as the edge marks, and leaves the
    /// page alone inside and outside the rounded line.
    func testCentreRimIsNeutralAndDoesNotVeilPage() throws {
        _ = NSApplication.shared
        let size = CGSize(width: 600, height: 400)
        for dark in [false, true] {
            let ground = Color(red: 0.73, green: 0.25, blue: 0.42)
            let host = NSHostingView(rootView: ZStack { ground; SplitCentreMark() }
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, dark ? .dark : .light))
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            let scale = CGFloat(image.pixelsWide) / size.width
            func rgb(_ x: CGFloat, _ y: CGFloat) throws -> [CGFloat] {
                let colour = try XCTUnwrap(image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB))
                return [colour.redComponent, colour.greenComponent, colour.blueComponent]
            }
            func difference(_ a: [CGFloat], _ b: [CGFloat]) -> CGFloat {
                zip(a, b).map { abs($0.0 - $0.1) }.max() ?? 0
            }
            let outside = try rgb(0, 0)
            for point in [(3.5, 200.0), (6.5, 6.5), (300.0, 200.0)] {
                XCTAssertLessThan(try difference(rgb(point.0, point.1), outside), 0.035)
            }
            for point in [(7.0, 200.0), (593.0, 200.0), (300.0, 7.0), (300.0, 393.0)] {
                XCTAssertGreaterThan(try difference(rgb(point.0, point.1), outside), 0.1)
            }
        }
    }
}
