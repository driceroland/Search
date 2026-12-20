import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Idea 1771: with the tabs across the top down to their marks, the tab
/// you're on wore Greys.wash (white 7.3% in a dark window) among marks on
/// the tile grey (about 4%), and in a dark window it looked like the others.
/// It wears the live pin's grey there now, in a dark window only: a light
/// window is as it was. Drawn in borderless windows that are never ordered
/// in, never activated. SEARCH_RENDER_DIR, when set, keeps the strip's
/// pictures there as PNGs.
@MainActor
final class ActiveMarkDarkTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The live mark's grey: the live pin's in a dark window, the plain live
    /// grey in a light one, on either ground.
    func testLiveMarkStandsApartInDarkOnly() throws {
        _ = NSApplication.shared
        for greys in [Greys.white, Greys.frame] {
            let light = (
                mark: try grey(greys.markLive, dark: false),
                wash: try grey(greys.wash, dark: false),
                tile: try grey(greys.tile, dark: false)
            )
            XCTAssertEqual(light.mark, light.wash, accuracy: 0.004, "a light window is as it was")
            let dark = (
                mark: try grey(greys.markLive, dark: true),
                wash: try grey(greys.wash, dark: true),
                tile: try grey(greys.tile, dark: true),
                pin: try grey(greys.pinLive, dark: true)
            )
            XCTAssertEqual(dark.mark, dark.pin, accuracy: 0.004, "the live pin's grey")
            XCTAssertGreaterThan(
                dark.mark - dark.tile,
                1.5 * (dark.wash - dark.tile),
                "in a dark window the live mark is well above the others"
            )
        }
    }

    /// The strip itself, a dozen tabs down to their marks, light and dark.
    func testStripPictures() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.glass, prefs.liquidTabs, prefs.glyph)
        defer { (prefs.sidebar, prefs.glass, prefs.liquidTabs, prefs.glyph) = before }
        prefs.sidebar = false
        prefs.glass = false
        prefs.liquidTabs = false

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        defer { browser.closeAll() }
        let tabs = (0..<12).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "about:blank#mark\(i)")!)
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        browser.select(tabs[4])
        for dark in [false, true] {
            let host = NSHostingView(rootView: ZStack {
                Palette.ground
                TabBar(browser: browser)
            })
            let window = NSWindow(
                contentRect: NSRect(x: -20_000, y: -20_000, width: 560, height: Metrics.strip),
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            defer {
                window.contentView = nil
                window.close()
            }
            try await Task.sleep(for: .milliseconds(450))
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            if let folder = ProcessInfo.processInfo.environment["SEARCH_RENDER_DIR"] {
                try? rep.representation(using: .png, properties: [:])?
                    .write(
                        to: URL(fileURLWithPath: folder)
                            .appendingPathComponent("active-mark-\(dark ? "dark" : "light").png")
                    )
            }
        }
    }

    /// A colour drawn over the window's ground, as a grey from 0 to 1.
    private func grey(_ colour: Color, dark: Bool) throws -> CGFloat {
        let size = NSSize(width: 20, height: 20)
        let host = NSHostingView(
            rootView: Rectangle().fill(colour).frame(width: size.width, height: size.height)
                .background(Palette.ground)
        )
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let c = try XCTUnwrap(rep.colorAt(x: 10, y: 10)?.usingColorSpace(.sRGB))
        return (c.redComponent + c.greenComponent + c.blueComponent) / 3
    }
}
