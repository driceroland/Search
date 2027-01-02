import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Settings › Glass › Dark layer helps light text over a bright desktop. In
/// light mode the text is black, and the layer put it on near black: there
/// it is left out. Rendered offscreen, in a view never put in a window.
@MainActor
final class GlassDarkLayerTests: XCTestCase {
    private let keys = ["window.glass.dark", "window.glass.clear", "window.glass.grain", "window.glass.style"]
    private var saved: [(String, Any?)] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
    }

    override func tearDown() async throws {
        for (key, value) in saved { Store.settings.set(value, forKey: key) }
    }

    /// How light the glass comes out over white, with no colour or grain.
    private func lightness(layer: Double, dark: Bool) throws -> CGFloat {
        let prefs = Preferences()
        prefs.glassStyle = .frosted
        prefs.glassClear = 1
        prefs.glassGrain = 0
        prefs.glassDark = layer
        let host = NSHostingView(rootView: GlassGround(prefs: prefs, look: nil).frame(width: 20, height: 20).background(.white))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let middle = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)
        return try XCTUnwrap(middle?.usingColorSpace(.sRGB)).brightnessComponent
    }

    func testLightModeLeavesTheLayerOut() throws {
        _ = NSApplication.shared
        XCTAssertEqual(try lightness(layer: 0.75, dark: false), try lightness(layer: 0, dark: false), accuracy: 0.01)
    }

    func testDarkModeKeepsTheLayer() throws {
        _ = NSApplication.shared
        XCTAssertLessThan(try lightness(layer: 0.75, dark: true), try lightness(layer: 0, dark: true) - 0.05)
    }
}
