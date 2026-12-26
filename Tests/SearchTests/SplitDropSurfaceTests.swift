import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The two phases draw their real SwiftUI views here, on a neutral coloured
/// page and at a fixed size. Check the paint at the rim and at the corners:
/// a square stationary veil used to extend past its rounded outline.
@MainActor
final class SplitDropSurfaceTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let size = CGSize(width: 600, height: 400)
    private let ground = Color(red: 0.73, green: 0.25, blue: 0.42)

    private func render<V: View>(_ view: V, dark: Bool, name: String) throws -> NSBitmapImageRep {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: ZStack { ground; view }
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let picture = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        if let folder = ProcessInfo.processInfo.environment["SEARCH_SPLIT_RIM_SHOTS"] {
            try picture.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        return picture
    }

    private func rgb(_ image: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) throws -> [CGFloat] {
        let scale = CGFloat(image.pixelsWide) / size.width
        let colour = try XCTUnwrap(image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB))
        return [colour.redComponent, colour.greenComponent, colour.blueComponent]
    }

    private func difference(_ a: [CGFloat], _ b: [CGFloat]) -> CGFloat {
        zip(a, b).map { abs($0.0 - $0.1) }.max() ?? 0
    }

    private func checkLeftRim(_ image: NSBitmapImageRep, _ name: String) throws {
        let outside = try rgb(image, 0, 0)
        // The entire outer margin, including the selected preview's wash,
        // stays outside the common six-point inset.
        XCTAssertLessThan(try difference(rgb(image, 3, 100), outside), 0.025, name)
        XCTAssertLessThan(try difference(rgb(image, 6.5, 6.5), outside), 0.035, "rounded corner: " + name)
        let y: CGFloat = 100
        let first = try XCTUnwrap((0..<24).first { x in
            ((try? difference(rgb(image, CGFloat(x) + 0.5, y), outside)) ?? 0) > 0.035
        }, name)
        XCTAssertLessThanOrEqual(abs(first - Int(SplitDropSurface.inset)), 1, name)
    }

    func testAllDropStatesShareTheNeutralRim() throws {
        let owner = NSObject()
        for dark in [false, true] {
            let reference = try render(SplitDropSurface.rim.padding(SplitDropSurface.inset),
                                       dark: dark, name: "rim-\(dark)")
            let hint = try render(SplitDropHint(width: size.width, height: size.height),
                                  dark: dark, name: "neutral-hint-\(dark)")
            let chosen = try render(SplitDropPreview(preview: TabDrag.Preview(
                browserID: ObjectIdentifier(owner), targetID: UUID(), side: .left, sourceID: UUID()),
                tabs: []), dark: dark, name: "neutral-chosen-\(dark)")
            let stationary = try render(SplitDropPreview(preview: TabDrag.Preview(
                browserID: ObjectIdentifier(owner), targetID: UUID(), side: .right, sourceID: UUID()),
                tabs: []), dark: dark, name: "neutral-stationary-\(dark)")
            let sample = try rgb(reference, SplitDropSurface.inset + 1, 100)
            // Every state's solid core is the exact same grey, regardless
            // of the veil behind it. The rounded inset is covered separately.
            XCTAssertLessThan(abs(sample[0] - sample[1]), 0.04)
            XCTAssertLessThan(abs(sample[1] - sample[2]), 0.04)
            for picture in [hint, chosen, stationary] {
                XCTAssertLessThan(try difference(rgb(picture, SplitDropSurface.inset + 1, 100), sample), 0.04)
            }
        }
    }

    func testHintAndChosenPanesHaveTheSameRoundedOuterInset() throws {
        let owner = NSObject()
        let target = UUID(), source = UUID()
        for dark in [false, true] {
            let hint = try render(SplitDropHint(width: size.width, height: size.height), dark: dark,
                                  name: "hint-\(dark)")
            try checkLeftRim(hint, "hint")
            for edge in TabSplit.Edge.allCases {
                let preview = TabDrag.Preview(browserID: ObjectIdentifier(owner), targetID: target,
                                              side: edge, sourceID: source)
                let picture = try render(SplitDropPreview(preview: preview, tabs: []), dark: dark,
                                         name: "chosen-\(edge.rawValue)-\(dark)")
                try checkLeftRim(picture, edge.rawValue)
            }

            // Existing two pages, then a third and fourth, including a
            // lane stacked across the split's axis.
            let paired = TabSplit(tabs: [target, UUID()], axis: .vertical)
            let three = TabSplit(tabs: [target, UUID(), UUID()], lanes: [1, 2])
            for split in [paired, three] {
                let preview = TabDrag.Preview(browserID: ObjectIdentifier(owner), targetID: target,
                                              side: .left, sourceID: source)
                let picture = try render(SplitDropPreview(preview: preview, tabs: [], split: split),
                                         dark: dark, name: "existing-\(split.tabs.count)-\(dark)")
                try checkLeftRim(picture, "existing \(split.tabs.count)")
            }
        }
    }

    func testChosenPanesUseTheLiveStageGutterInEitherAxis() throws {
        let owner = NSObject()
        for dark in [false, true] {
            for edge in TabSplit.Edge.allCases {
                let preview = TabDrag.Preview(browserID: ObjectIdentifier(owner), targetID: UUID(),
                                              side: edge, sourceID: UUID())
                let picture = try render(SplitDropPreview(preview: preview, tabs: []), dark: dark,
                                         name: "gutter-\(edge.rawValue)-\(dark)")
                let across = edge.across
                let centre = across ? size.width / 2 : size.height / 2
                func at(_ distance: CGFloat) throws -> [CGFloat] {
                    across ? try rgb(picture, centre + distance, 100)
                           : try rgb(picture, 100, centre + distance)
                }
                let wash = try at(0)
                XCTAssertLessThan(difference(try at(-2), wash), 0.035)
                XCTAssertLessThan(difference(try at(2), wash), 0.035)
                // The old doubled padding extended the gap to ±7; the
                // stage-width gutter ends at ±3.5 in both directions.
                XCTAssertGreaterThan(difference(try at(-5), wash), 0.045)
                XCTAssertGreaterThan(difference(try at(5), wash), 0.045)
            }
        }
    }

    func testStationaryPageIsVeiledOnlyInsideItsOwnRoundedRim() throws {
        let owner = NSObject()
        // The carried page is on the right, so the left cell is stationary.
        let preview = TabDrag.Preview(browserID: ObjectIdentifier(owner), targetID: UUID(),
                                      side: .right, sourceID: UUID())
        for dark in [false, true] {
            let picture = try render(SplitDropPreview(preview: preview, tabs: []), dark: dark,
                                     name: "stationary-corner-\(dark)")
            // At 600pt with a seven-point preview gutter and six-point
            // outer margin, the left rim ends at 296.5. Near its rounded
            // inner corner only the stage wash should be visible.
            let wash = try rgb(picture, 300, 20)
            let corner = try rgb(picture, 296, 6.5)
            let interior = try rgb(picture, 280, 20)
            XCTAssertLessThan(difference(corner, wash), 0.045)
            XCTAssertGreaterThan(difference(interior, wash), 0.10)
        }
    }
}
