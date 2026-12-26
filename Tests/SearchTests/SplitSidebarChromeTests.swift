import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The two sidebar layouts share the same quiet outline and dividing line.
/// Draw the actual split item offscreen, not a reconstruction of its colours
/// or geometry. Both halves remain separate under simultaneous focus/hover.
@MainActor
final class SplitSidebarChromeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private struct Fixture: View {
        @Namespace var pill
        let browser: Browser
        let pages: [Search.Tab]
        let row: CGFloat
        let oneLine: Bool
        let live: Bool
        let hover: Bool
        let dark: Bool
        let arc: Bool
        var greys: Greys = .frame
        var ground: Color = Palette.frame

        var body: some View {
            SplitTabItem(browser: browser, prefs: browser.prefs, pages: pages,
                         width: nil, height: row, live: live, focusedID: pages[0].id,
                         interactive: true, pill: pill, hovered: hover ? pages[1].id : nil)
                .environment(\.greys, greys)
                .environment(\.arcSidebar, arc)
                .frame(width: 232, height: row * (oneLine ? 1 : CGFloat(pages.count)))
                .padding(5)
                .background(ground)
                .environment(\.colorScheme, dark ? .dark : .light)
        }
    }

    private func render(_ fixture: Fixture) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: fixture)
        host.appearance = NSAppearance(named: fixture.dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: 242, height: fixture.row * (fixture.oneLine ? 1 : CGFloat(fixture.pages.count)) + 10)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    /// Relative point coordinates survive Retina/non-Retina rendering.
    private func luma(_ image: NSBitmapImageRep, x: CGFloat, y: CGFloat) throws -> CGFloat {
        let px = min(image.pixelsWide - 1, max(0, Int(x * CGFloat(image.pixelsWide) / image.size.width)))
        let py = min(image.pixelsHigh - 1, max(0, Int(y * CGFloat(image.pixelsHigh) / image.size.height)))
        let color = try XCTUnwrap(image.colorAt(x: px, y: py)?.usingColorSpace(.sRGB))
        return color.redComponent * 0.2126 + color.greenComponent * 0.7152 + color.blueComponent * 0.0722
    }

    private func fixtureBrowser(_ words: [String]) -> (Browser, () -> Void) {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.sidebar, prefs.arcSidebar, prefs.roomyTabs, prefs.splitView,
                     prefs.splitsOnDrop, prefs.splitsSideBySide, prefs.showsAddress, prefs.showsReading)
        prefs.sidebar = true
        prefs.splitView = true
        prefs.splitsOnDrop = true
        prefs.showsAddress = false
        prefs.showsReading = false
        for word in words {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        browser.clearTabSelection()
        return (browser, {
            browser.closeAll()
            (prefs.sidebar, prefs.arcSidebar, prefs.roomyTabs, prefs.splitView,
             prefs.splitsOnDrop, prefs.splitsSideBySide, prefs.showsAddress, prefs.showsReading) = saved
        })
    }

    func testSidebarChromeRemainsIndependentInBothLayoutsAndAppearances() throws {
        let (browser, restore) = fixtureBrowser(["Left", "Right"])
        defer { restore() }
        let prefs = browser.prefs
        let pages = Array(browser.tabs.suffix(2))
        XCTAssertEqual(pages.count, 2)

        for dark in [false, true] {
            for arc in [false, true] {
                prefs.arcSidebar = arc
                for roomy in [false, true] {
                    prefs.roomyTabs = roomy
                    let row: CGFloat = roomy ? 36 : 28
                    for oneLine in [false, true] {
                        prefs.splitsSideBySide = oneLine
                        let label = "dark=\(dark) arc=\(arc) roomy=\(roomy) sideBySide=\(oneLine)"
                        func fixture(live: Bool, hover: Bool) -> Fixture {
                            Fixture(browser: browser, pages: pages, row: row, oneLine: oneLine,
                                    live: live, hover: hover, dark: dark, arc: arc)
                        }
                        let idle = try render(fixture(live: false, hover: false))
                        let live = try render(fixture(live: true, hover: false))
                        let both = try render(fixture(live: true, hover: true))
                        // Interior samples above the short titles, away from
                        // icons, crosses, line and outer corners.
                        let samples: [(CGFloat, CGFloat)] = oneLine
                            ? [(80, 10), (196, 10)] : [(178, 10), (178, row + 10)]
                        let ground = try luma(idle, x: 2, y: 2)
                        func interior(_ image: NSBitmapImageRep) throws -> [CGFloat] {
                            try samples.map { try luma(image, x: $0.0, y: $0.1) }
                        }
                        let inactive = try interior(idle), selected = try interior(live), hovering = try interior(both)
                        for value in inactive {
                            XCTAssertEqual(value, ground, accuracy: 0.012, "No shared inactive tile: \(label)")
                        }
                        // On either bitmap row orientation exactly one of the
                        // two samples changes on focus; the hovered neighbour
                        // gains its own distinct, ordinary hover fill.
                        let changes = selected.indices.map { abs(selected[$0] - inactive[$0]) }
                        let chosen = changes[0] > changes[1] ? 0 : 1
                        let other = 1 - chosen
                        XCTAssertGreaterThan(changes[chosen], 0.025, "Focused half: \(label)")
                        XCTAssertLessThan(changes[other], 0.012, "Other half stays plain: \(label)")
                        XCTAssertEqual(hovering[chosen], selected[chosen], accuracy: 0.012, "Hover does not change focus: \(label)")
                        XCTAssertGreaterThan(abs(hovering[other] - ground), 0.02, "Neighbour hover is visible: \(label)")
                        XCTAssertGreaterThan(abs(hovering[other] - selected[chosen]), 0.012, "Hover is distinct from active: \(label)")

                        // The dividing line lies at the exact centre of the
                        // group: sample its two edge pixels on either scale.
                        // Its contrast and group outline persist on the idle,
                        // focused and simultaneously hovered item.
                        let seam: [(CGFloat, CGFloat)] = [-0.5, 0, 0.5].map { offset in
                            (oneLine ? 121 + offset : 165, oneLine ? 5 + row / 2 : 5 + row + offset)
                        }
                        let idleLine = try seam.map { try luma(idle, x: $0.0, y: $0.1) }
                        let lineIndex = try XCTUnwrap(idleLine.indices.max { abs(idleLine[$0] - ground) < abs(idleLine[$1] - ground) })
                        let linePoint = seam[lineIndex]
                        XCTAssertGreaterThan(abs(idleLine[lineIndex] - ground), 0.025, "Dividing line is visible: \(label)")
                        for picture in [live, both] {
                            let line = try luma(picture, x: linePoint.0, y: linePoint.1)
                            XCTAssertEqual(line, idleLine[lineIndex], accuracy: 0.025,
                                           "Dividing line stays the same on either lit half: \(label)")
                        }
                        for picture in [idle, live, both] {
                            let edge = try luma(picture, x: 5.5, y: 5 + row / 2)
                            XCTAssertGreaterThan(abs(edge - ground), 0.02, "Outer rim remains visible: \(label)")
                        }
                    }
                }
            }
        }
    }

    /// Bold spaces and the plain palette used beside glass have tinted
    /// grounds. With three or four panes the outlines still stay visible,
    /// and the unselected panes must not gain a shared tile behind them.
    func testMultiPaneGroupsOnTintedGrounds() throws {
        let (browser, restore) = fixtureBrowser(["A", "B", "C", "D"])
        defer { restore() }
        let prefs = browser.prefs
        prefs.arcSidebar = false
        prefs.roomyTabs = true

        let row: CGFloat = 36
        for count in [3, 4] {
            let pages = Array(browser.tabs.suffix(count))
            for dark in [false, true] {
                for (greys, color) in [(Greys.bold, Color(red: 0.42, green: 0.25, blue: 0.66)),
                                       (Greys.white, Color(red: 0.22, green: 0.55, blue: 0.61))] {
                    for oneLine in [false, true] {
                        prefs.splitsSideBySide = oneLine
                        func fixture(live: Bool) -> Fixture {
                            Fixture(browser: browser, pages: pages, row: row, oneLine: oneLine,
                                    live: live, hover: false, dark: dark, arc: false, greys: greys, ground: color)
                        }
                        let idle = try render(fixture(live: false))
                        let live = try render(fixture(live: true))
                        let ground = try luma(idle, x: 2, y: 2)
                        let span = (232 - CGFloat(count - 1)) / CGFloat(count)
                        var changes: [CGFloat] = []
                        for index in 0..<count {
                            let x = oneLine ? 5 + (span + 1) * CGFloat(index) + span / 2 : 178
                            let y = oneLine ? 10 : 10 + row * CGFloat(index)
                            let resting = try luma(idle, x: x, y: y)
                            XCTAssertEqual(resting, ground, accuracy: 0.015)
                            changes.append(abs(try luma(live, x: x, y: y) - resting))
                        }
                        XCTAssertEqual(changes.filter { $0 > 0.025 }.count, 1)
                        for index in 1..<count {
                            let line = (span + 1) * CGFloat(index) + 4.5
                            // Intrinsic title/cross widths move the outer
                            // separators a few points in a four-page row.
                            // Sample their actual neighbourhood, not a
                            // fabricated exact equal-width layout.
                            let offsets = oneLine ? stride(from: -8.0, through: 8.0, by: 0.5).map { CGFloat($0) }
                                                  : [-0.5, 0, 0.5]
                            let samples = try offsets.map { offset in
                                try luma(idle, x: oneLine ? line + offset : 165,
                                         y: oneLine ? 5 + row / 2 : 5 + row * CGFloat(index) + offset)
                            }
                            XCTAssertGreaterThan(samples.map { abs($0 - ground) }.max() ?? 0, 0.015)
                        }
                    }
                }
            }
        }
    }
}
