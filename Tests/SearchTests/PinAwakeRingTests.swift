import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A tab whose site is kept awake on its card wears a thin ring of its
/// icon's colours in the column while it holds its page, round a row's mark
/// or a pinned square, told from the one you're on (open look) and from one
/// put down or asleep (no ring).
@MainActor
final class PinAwakeRingTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.closeAll()
        }
        restore?()
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(200))
        try await super.tearDown()
    }

    /// The ring is a ring: the icon's colours on the edge, and the square's
    /// own grey left in the middle.
    func testTheRingLeavesTheMiddle() async throws {
        _ = NSApplication.shared
        let red = icon(.red)
        _ = await IconBackdrop.border(of: red)
        let host = try show(
            PinRing(icon: red, radius: 9, line: 1.25)
                .frame(width: 34, height: 34)
                .background(Color.white),
            width: 34,
            height: 34,
            dark: false
        )
        let picture = try await picture(host, "ring")
        close(host)

        let rep = picture.rep
        let scale = CGFloat(rep.pixelsWide) / 34
        let middle = try XCTUnwrap(rep.colorAt(x: Int(17 * scale), y: Int(17 * scale))?.usingColorSpace(.sRGB))
        let edge = try XCTUnwrap(rep.colorAt(x: Int(17 * scale), y: Int(0.5 * scale))?.usingColorSpace(.sRGB))
        XCTAssertLessThan(redness(middle), 0.02, "the square's own ground stays")
        XCTAssertGreaterThan(redness(edge), 0.2, "its icon's colours on the edge")
    }

    /// A pinned square on a site kept awake wears the ring while it holds
    /// its page; turned off, or put down with ⌘W, it loses it while its icon
    /// stays as it was.
    func testTheRingFollowsKeepThisSiteAwake() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (
            prefs.sidebar,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.sideWidth,
            prefs.glass,
            prefs.liquidTabs,
            prefs.pinColours,
            prefs.glyph,
            prefs.listsPins,
            prefs.keepsSitesAwake,
            prefs.awakeSites,
            prefs.ringsKeptAwakeTabs
        )
        restore = {
            (
                prefs.sidebar,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.sideWidth,
                prefs.glass,
                prefs.liquidTabs,
                prefs.pinColours,
                prefs.glyph,
                prefs.listsPins,
                prefs.keepsSitesAwake,
                prefs.awakeSites,
                prefs.ringsKeptAwakeTabs
            ) = before
        }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.sideWidth = Metrics.side
        prefs.glass = false
        prefs.liquidTabs = false
        prefs.pinColours = false
        prefs.glyph = .icons
        prefs.listsPins = false
        prefs.keepsSitesAwake = true
        prefs.awakeSites = []
        prefs.ringsKeptAwakeTabs = true

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let pins = ["one.example", "two.example", "three.example"].enumerated().map { i, host -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "https://\(host)/")!)
            tab.pin = ["M", "Y", "S"][i]
            tab.pinID = UUID()
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        // The first in front; the second holds its page behind it and is
        // kept awake; the third holds its page, not kept.
        browser.select(pins[0])
        browser.select(pins[1])
        browser.select(pins[0])

        let red = icon(.red)
        for tab in pins {
            tab.icon = red
        }
        _ = await IconBackdrop.border(of: red)

        let host = try show(Column(browser: browser, prefs: prefs), width: Metrics.side, height: 260, dark: false)
        browser.keepAwake(true, for: pins[1])
        let kept = try await picture(host, "kept-awake")
        browser.keepAwake(false, for: pins[1])
        let plain = try await picture(host, "not-kept")
        XCTAssertGreaterThan(
            count(kept, beyond: plain) { self.redness($0) > 0.25 },
            100,
            "the ring comes with Keep This Site Awake"
        )
        prefs.ringsKeptAwakeTabs = false
        browser.keepAwake(true, for: pins[1])
        let switchedOff = try await picture(host, "ring-off")
        prefs.ringsKeptAwakeTabs = true
        XCTAssertLessThan(
            count(switchedOff, beyond: plain) { self.redness($0) > 0.25 },
            20,
            "off, the ring does not show"
        )
        browser.keepAwake(false, for: pins[1])

        pins[1].rest()
        let asleep = try await picture(host, "put-down")
        browser.keepAwake(true, for: pins[1])
        let asleepKept = try await picture(host, "put-down-kept")
        close(host)
        XCTAssertLessThan(
            count(asleepKept, beyond: asleep) { self.redness($0) > 0.25 },
            20,
            "put down, it keeps no ring"
        )
    }

    /// Pinned rows and ordinary rows too: the row you're on keeps its open
    /// look without a ring, one kept awake behind it wears its icon's
    /// colours, and the ring doesn't need Pinned squares in colour.
    func testRowsWearTheRingToo() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (
            prefs.sidebar,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.sideWidth,
            prefs.glass,
            prefs.liquidTabs,
            prefs.pinColours,
            prefs.glyph,
            prefs.listsPins,
            prefs.keepsSitesAwake,
            prefs.awakeSites,
            prefs.ringsKeptAwakeTabs
        )
        restore = {
            (
                prefs.sidebar,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.sideWidth,
                prefs.glass,
                prefs.liquidTabs,
                prefs.pinColours,
                prefs.glyph,
                prefs.listsPins,
                prefs.keepsSitesAwake,
                prefs.awakeSites,
                prefs.ringsKeptAwakeTabs
            ) = before
        }
        prefs.sidebar = true
        prefs.sideHides = false
        prefs.sidePosition = .left
        prefs.sideWidth = Metrics.side
        prefs.glass = false
        prefs.liquidTabs = false
        prefs.pinColours = false
        prefs.glyph = .icons
        prefs.listsPins = true
        prefs.keepsSitesAwake = true
        prefs.awakeSites = []
        prefs.ringsKeptAwakeTabs = true

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        let pins = ["one.example", "two.example"].enumerated().map { i, host -> Search.Tab in
            let tab = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
            tab.setAddressOptimistically(URL(string: "https://\(host)/")!)
            tab.pin = ["M", "Y"][i]
            tab.listed = true
            tab.pinID = UUID()
            browser.prepare(tab)
            browser.insert(tab, at: i)
            return tab
        }
        // A regular tab, as Google Chat is: not a pin, kept awake too.
        let loose = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
        loose.setAddressOptimistically(URL(string: "https://chat.example/")!)
        browser.prepare(loose)
        browser.insert(loose, at: pins.count)
        browser.select(pins[0])

        let red = icon(.red)
        for tab in pins + [loose] {
            tab.icon = red
        }
        _ = await IconBackdrop.border(of: red)

        let host = try show(Column(browser: browser, prefs: prefs), width: Metrics.side, height: 260, dark: false)
        let base = try await picture(host, "rows-base")
        browser.keepAwake(true, for: pins[0])
        let liveKept = try await picture(host, "rows-live-kept")
        XCTAssertLessThan(
            count(liveKept, beyond: base) { self.redness($0) > 0.25 },
            20,
            "the row you're on keeps its open look"
        )

        browser.keepAwake(false, for: pins[0])
        browser.keepAwake(true, for: pins[1])
        let pinKept = try await picture(host, "rows-pin-kept")
        XCTAssertGreaterThan(
            count(pinKept, beyond: base) { self.redness($0) > 0.25 },
            80,
            "a pinned row behind it wears the ring"
        )

        browser.keepAwake(true, for: loose)
        let looseKept = try await picture(host, "rows-loose-kept")
        close(host)
        XCTAssertGreaterThan(
            count(looseKept, beyond: pinKept) { self.redness($0) > 0.25 },
            80,
            "so does a regular row"
        )
    }

    // MARK: - drawing

    private struct Column: View {
        let browser: Browser
        @ObservedObject var prefs: Preferences
        var body: some View {
            ZStack {
                Palette.ground
                SideBar(browser: browser, prefs: prefs, onDrag: { _ in })
            }
        }
    }

    private struct Picture { let rep: NSBitmapImageRep }

    private func show<V: View>(_ view: V, width: CGFloat, height: CGFloat, dark: Bool) throws -> NSHostingView<V> {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        windows.append(window)
        return host
    }

    private func close(_ host: NSView) {
        guard let window = host.window else {
            return
        }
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
        if let name, let folder = ProcessInfo.processInfo.environment["SEARCH_RENDER_DIR"] {
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("pin-ring-\(name).png"))
        }
        return picture
    }

    private func count(_ a: Picture, beyond b: Picture, where so: (NSColor) -> Bool) -> Int {
        guard a.rep.pixelsWide == b.rep.pixelsWide, a.rep.pixelsHigh == b.rep.pixelsHigh else {
            return 0
        }
        func at(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
            rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB).map(so) ?? false
        }
        var count = 0
        for y in 0..<a.rep.pixelsHigh {
            for x in 0..<a.rep.pixelsWide where at(a.rep, x, y) && !at(b.rep, x, y) {
                count += 1
            }
        }
        return count
    }

    private func redness(_ colour: NSColor) -> CGFloat {
        colour.redComponent - max(colour.greenComponent, colour.blueComponent)
    }

    private func icon(_ colour: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            colour.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill()
            return true
        }
    }
}
