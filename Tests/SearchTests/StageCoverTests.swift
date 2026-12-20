import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The picture over a page waking or landing is that tab's alone: going to
/// another tab takes it off at once, rather than fading it out over the next
/// tab, which showed a ghost of the last page over a new tab (idea 1563).
/// The stage is one Page from tab to tab (App.swift). Drawn in a hosting
/// view that is never in a window.
@MainActor
final class StageCoverTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private final class Shown: ObservableObject {
        @Published var tab: Search.Tab
        init(_ tab: Search.Tab) {
            self.tab = tab
        }
    }

    private struct Stage: View {
        @ObservedObject var shown: Shown
        var body: some View {
            Page(tab: shown.tab, holdsPage: false).frame(width: 200, height: 150)
        }
    }

    func testTheLastTabsPictureDoesNotFadeOverTheNext() throws {
        _ = NSApplication.shared
        let left = Search.Tab(), next = Search.Tab()
        let red = NSImage(size: NSSize(width: 200, height: 150), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        left.cover(with: red)
        let shown = Shown(left)
        let host = NSHostingView(rootView: Stage(shown: shown))
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 150)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(isRed(host), "the picture is up over its own tab")

        shown.tab = next
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(isRed(host), "gone at once with the tab it belongs to")

        // Its own tab's picture still comes off with its fade, as before:
        // only the change of tab skips it.
        XCTAssertNotNil(left.cover)
        left.uncover()
        XCTAssertNil(left.cover)
    }

    private func isRed(_ view: NSView) -> Bool {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return false
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let colour = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB)
        else {
            return false
        }
        return colour.redComponent > 0.8 && colour.greenComponent < 0.3 && colour.alphaComponent > 0.5
    }
}
