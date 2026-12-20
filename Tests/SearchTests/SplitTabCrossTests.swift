import AppKit
import SwiftUI
import XCTest
@testable import Search

/// #2108: a split across the top (tabs on top, Split View) had one cross,
/// laid over the end of the whole item for whichever half was under the
/// pointer: the left page's cross showed out on the right page, and the
/// right page's sat on its own title. Each half now shows its own cross at
/// its own end, in the row, taking its room from the title. Drawn in an
/// NSHostingView that is never put in a window; the cross is the AppKit
/// view (CloseClick.Cross) that takes its click.
@MainActor
final class SplitTabCrossTests: XCTestCase {
    private var browsers: [Browser] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.closeAll()
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    private struct Host: View {
        @Namespace private var pill
        let browser: Browser
        let pages: [Search.Tab]
        let width: CGFloat
        let hovered: Search.Tab.ID?

        var body: some View {
            SplitTabItem(
                browser: browser,
                prefs: browser.prefs,
                pages: pages,
                width: width,
                height: 36,
                live: true,
                focusedID: pages.first?.id,
                interactive: true,
                pill: pill,
                hovered: hovered
            )
        }
    }

    private func pages() -> (Browser, [Search.Tab]) {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        for word in ["a-rather-long-left-title", "a-rather-long-right-title"] {
            if browser.tabs.last?.isBlank == false {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(word)")!, title: word)
        }
        return (browser, Array(browser.tabs.suffix(2)))
    }

    /// The armed crosses drawn, each with its frame in the item's points.
    private func crosses(hovering index: Int?, width: CGFloat = 200) async throws -> (pages: [Search.Tab], shown: [(
        UUID?,
        NSRect
    )]) {
        let (browser, tabs) = pages()
        let host = NSHostingView(rootView: Host(
            browser: browser,
            pages: tabs,
            width: width,
            hovered: index.map { tabs[$0].id }
        ))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 36)
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(40))
        }
        var found: [(UUID?, NSRect)] = []
        func walk(_ view: NSView) {
            if let cross = view as? CloseClick.Cross, cross.armed {
                found.append((cross.tab, view.convert(view.bounds, to: host)))
            }
            view.subviews.forEach(walk)
        }
        walk(host)
        return (tabs, found)
    }

    func testTheLeftHalfShowsItsCrossOnItsOwnSide() async throws {
        let (tabs, shown) = try await crosses(hovering: 0)
        XCTAssertEqual(shown.count, 1, "one cross, the hovered half's")
        let (tab, frame) = try XCTUnwrap(shown.first)
        XCTAssertEqual(tab, tabs[0].id, "the cross closes the left page")
        XCTAssertLessThanOrEqual(frame.midX, 100, "and sits on the left half, not out on the right page")
        XCTAssertGreaterThan(frame.midX, 50, "at that half's end")
    }

    func testTheRightHalfShowsItsCrossAtTheEnd() async throws {
        let (tabs, shown) = try await crosses(hovering: 1)
        XCTAssertEqual(shown.count, 1)
        let (tab, frame) = try XCTUnwrap(shown.first)
        XCTAssertEqual(tab, tabs[1].id)
        XCTAssertGreaterThan(frame.midX, 150, "at the right half's end")
    }

    func testNoCrossWithThePointerElsewhere() async throws {
        let (_, shown) = try await crosses(hovering: nil)
        XCTAssertTrue(shown.isEmpty)
    }
}
