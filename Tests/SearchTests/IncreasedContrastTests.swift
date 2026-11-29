import AppKit
import SwiftUI
import XCTest
@testable import Search

/// With the Mac's Increase contrast on, the tab in front stands clear of the
/// others: a firmer grey and an edge of ink, down the column, on a pinned
/// square and across the top (idea 1443). With it off, nothing is drawn and
/// the column looks as it did. Drawn in borderless windows that are never
/// ordered in, never activated; the Mac's own setting is never touched,
/// only stood in for (IncreasedContrast.testOverride and SwiftUI's
/// colorSchemeContrast). SEARCH_RENDER_DIR, when set, keeps every picture
/// there as a PNG.
@MainActor
final class IncreasedContrastTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        restore?()
        IncreasedContrast.testOverride = nil
        IncreasedContrast.shared.refresh()
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(200))
        try await super.tearDown()
    }

    // MARK: - the edge itself

    /// The live ground against an unpicked row's (nothing, on the white):
    /// barely apart as it was, well apart with Increase contrast on; and the
    /// same picture as the plain grey with it off.
    func testEdgeOnlyWithIncreasedContrast() throws {
        _ = NSApplication.shared
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let ground: CGFloat = dark ? 0.11 : 1.0
            for increased in [false, true] {
                set(increased)
                let edged = try still(AnyView(Rectangle().fill(Greys.white.wash).overlay { LiveContrastEdge(radius: 9) }),
                                      increased: increased, dark: dark)
                let plain = try still(AnyView(Rectangle().fill(Greys.white.wash)), increased: increased, dark: dark)
                save(edged, "edge-\(increased ? "increased" : "standard")-\(look)")
                // Two points in, on the edge; the middle, on the fill.
                let rim = grey(edged, 1, 20)
                let middle = grey(edged, 40, 20)
                if increased {
                    XCTAssertGreaterThan(abs(rim - ground), 0.5, "\(look): an edge of ink against the white")
                    XCTAssertGreaterThan(abs(middle - ground), abs(grey(plain, 40, 20) - ground) + 0.04,
                                         "\(look): a firmer grey than the usual one")
                } else {
                    XCTAssertEqual(differs(edged, plain), 0, "\(look): off, nothing over the usual grey")
                    XCTAssertLessThan(abs(rim - ground), 0.1, "\(look): off, no edge")
                }
            }
        }
    }

    // MARK: - the column and the strip

    func testTabInFrontStandsClearInColumnAndStrip() async throws {
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass, prefs.liquidTabs)
        restore = { (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass, prefs.liquidTabs) = before }
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.glass = false
        prefs.liquidTabs = false

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let pins = (0..<3).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "about:blank#pin\(i)")!)
            tab.pin = ["M", "Y", "S"][i]
            tab.pinID = UUID()
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        let loose = (0..<3).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "about:blank#row\(i)")!)
            browser.prepare(tab)
            browser.insert(tab, at: pins.count + i)
            return tab
        }

        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (what, live) in [("row", loose[1]), ("pin", pins[1])] {
                browser.select(live)
                var column: [Bool: Picture] = [:]
                var strip: [Bool: Picture] = [:]
                for increased in [false, true] {
                    set(increased)
                    let mode = increased ? "increased" : "standard"
                    prefs.sidebar = true
                    prefs.sideWidth = Metrics.side
                    let side = try show(Column(browser: browser, prefs: prefs, increased: increased),
                                        width: Metrics.side, height: 260, dark: dark)
                    column[increased] = try await picture(side, "column-\(what)-\(mode)-\(look)")
                    close(side)

                    prefs.sidebar = false
                    let top = try show(Strip(browser: browser, prefs: prefs, increased: increased),
                                       width: 900, height: Metrics.strip, dark: dark)
                    strip[increased] = try await picture(top, "strip-\(what)-\(mode)-\(look)")
                    close(top)
                }
                // The edge is a ring of ink around the live ground: well over
                // a hundred pixels at twice the points, nothing else changed.
                XCTAssertGreaterThan(differs(column[false]!, column[true]!), 150,
                                     "\(look): the column's live \(what) gains its edge")
                XCTAssertGreaterThan(differs(strip[false]!, strip[true]!), 100,
                                     "\(look): the strip's live \(what) gains its edge")
            }
        }
    }

    /// Increase contrast turned on while the column is up: it follows.
    func testFollowsTheSettingLive() async throws {
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass, prefs.liquidTabs)
        restore = { (prefs.sidebar, prefs.sideHides, prefs.sidePosition, prefs.sideWidth, prefs.glass, prefs.liquidTabs) = before }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.sideWidth = Metrics.side
        prefs.glass = false
        prefs.liquidTabs = false

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let tabs = (0..<2).map { i -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "about:blank#live\(i)")!)
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        browser.select(tabs[0])

        set(false)
        // No colorSchemeContrast given: only the system's say-so changes.
        let side = try show(Column(browser: browser, prefs: prefs, increased: nil),
                            width: Metrics.side, height: 200, dark: false)
        let off = try await picture(side, nil)
        set(true)
        let on = try await picture(side, nil)
        set(false)
        let offAgain = try await picture(side, nil)
        close(side)
        XCTAssertGreaterThan(differs(off, on), 150, "the edge comes as the setting is turned on")
        XCTAssertEqual(differs(off, offAgain), 0, "and goes as it is turned off")
    }

    // MARK: - drawing

    private func set(_ increased: Bool) {
        IncreasedContrast.testOverride = increased
        IncreasedContrast.shared.refresh()
    }

    private struct Column: View {
        let browser: Browser
        @ObservedObject var prefs: Preferences
        let increased: Bool?
        var body: some View {
            ZStack {
                Palette.ground
                SideBar(browser: browser, prefs: prefs, onDrag: { _ in })
            }
            .modifier(Contrast(increased: increased))
        }
    }

    private struct Strip: View {
        let browser: Browser
        @ObservedObject var prefs: Preferences
        let increased: Bool?
        var body: some View {
            ZStack {
                Palette.ground
                TabBar(browser: browser)
            }
            .modifier(Contrast(increased: increased))
        }
    }

    private struct Contrast: ViewModifier {
        let increased: Bool?
        func body(content: Content) -> some View {
            if let increased {
                content.environment(\._colorSchemeContrast, increased ? .increased : .standard)
            } else {
                content
            }
        }
    }

    private struct Picture { let rep: NSBitmapImageRep }

    private func still(_ view: AnyView, increased: Bool, dark: Bool) throws -> Picture {
        let size = NSSize(width: 80, height: 40)
        let host = NSHostingView(rootView: view
            .environment(\._colorSchemeContrast, increased ? .increased : .standard)
            .frame(width: size.width, height: size.height)
            .background(Palette.ground))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return Picture(rep: rep)
    }

    private func show<V: View>(_ view: V, width: CGFloat, height: CGFloat, dark: Bool) throws -> NSHostingView<V> {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        windows.append(window)
        return host
    }

    private func close(_ host: NSView) {
        guard let window = host.window else { return }
        window.contentView = nil
        window.close()
        windows.removeAll { $0 === window }
    }

    private func picture(_ host: NSView, _ name: String?) async throws -> Picture {
        try await Task.sleep(for: .milliseconds(450))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let picture = Picture(rep: rep)
        if let name { save(picture, name) }
        return picture
    }

    private func save(_ picture: Picture, _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SEARCH_RENDER_DIR"] else { return }
        try? picture.rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("contrast-\(name).png"))
    }

    /// The grey at a point, in points from the top left.
    private func grey(_ picture: Picture, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let rep = picture.rep
        let scale = CGFloat(rep.pixelsWide) / rep.size.width
        let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) ?? .clear
        return (c.redComponent + c.greenComponent + c.blueComponent) / 3
    }

    private func differs(_ a: Picture, _ b: Picture) -> Int {
        guard a.rep.pixelsWide == b.rep.pixelsWide, a.rep.pixelsHigh == b.rep.pixelsHigh else { return Int.max }
        var count = 0
        for y in 0..<a.rep.pixelsHigh {
            for x in 0..<a.rep.pixelsWide {
                guard let p = a.rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      let q = b.rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if abs(p.redComponent - q.redComponent) + abs(p.greenComponent - q.greenComponent)
                    + abs(p.blueComponent - q.blueComponent) > 0.06 { count += 1 }
            }
        }
        return count
    }
}
