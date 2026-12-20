import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Tabs across the top, so many that each is its mark alone (idea 1584):
/// the tab you're on wears its cross in its mark's place only once the
/// pointer has stayed there a moment, as the icons-only column's (idea
/// 1312). Picked by a click, the tab was under the pointer already, and a
/// cross there at once took the second click of a double-click. Drawn in a
/// borderless window far off every screen, never activated.
@MainActor
final class TabBarCrossTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        // Both widths depend on the exact number of tabs in the strip.
        Disk.drain()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Store.folder.path)) ?? []
            where name.hasPrefix("session") && name.hasSuffix(".json") {
            try? FileManager.default.removeItem(at: Store.folder.appendingPathComponent(name))
        }
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        for browser in browsers {
            browser.closeAll()
        }
        restore?()
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    func testANarrowTabPickedUnderThePointerWaitsForItsCross() async throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins)
        restore = { (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins) = before }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        prefs.sidebar = false
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.listsPins = false
        prefs.sharesPins = false
        for i in 0..<30 {
            if browser.tabs.last?.isBlank == false {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(i)")!, title: "tab \(i)")
        }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 700, height: Metrics.strip),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ZStack {
            Palette.ground
            TabBar(browser: browser)
        })
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        try await Task.sleep(for: .milliseconds(400))

        // Another tab, the pointer on it, then picked: as a click picks it.
        let picked = browser.tabs[5]
        XCTAssertNotEqual(browser.activeID, picked.id)
        let hover = try XCTUnwrap(Bench.hoverPills[picked.id], "the tab can be hovered from here")
        hover(true)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertNil(cross(of: picked.id, in: window), "another tab has no cross")
        browser.select(picked)
        try await Task.sleep(for: .milliseconds(120))
        let early = try XCTUnwrap(cross(of: picked.id, in: window), "a narrow tab: the cross in its mark's place")
        XCTAssertFalse(early.armed, "picked under the pointer: no cross yet for the second click to land on")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(try XCTUnwrap(cross(of: picked.id, in: window)).armed, "the pointer stayed: the cross")
        Bench.hoverPills[picked.id]?(false)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(try XCTUnwrap(cross(of: picked.id, in: window)).armed, "the pointer gone: no cross")
    }

    /// A narrow tab with room for its mark and the cross apart keeps the
    /// cross at its right, as a titled tab does, not over the mark in the
    /// middle, where a click to pick the address closed it (#2493).
    func testANarrowTabWithRoomKeepsItsCrossAtTheRight() async throws {
        XCTAssertFalse(Metrics.tabCrossBeside(span: Metrics.tabMinWidth))
        XCTAssertFalse(Metrics.tabCrossBeside(span: 59))
        XCTAssertTrue(Metrics.tabCrossBeside(span: 60))
        XCTAssertTrue(Metrics.tabCrossBeside(span: Metrics.tabTitled - 1))

        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins)
        restore = { (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins) = before }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        prefs.sidebar = false
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.listsPins = false
        prefs.sharesPins = false
        for i in 0..<8 {
            if browser.tabs.last?.isBlank == false {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(i)")!, title: "tab \(i)")
        }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: Metrics.strip),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ZStack {
            Palette.ground
            TabBar(browser: browser)
        })
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        let live = browser.tabs[3]
        browser.select(live)
        try await Task.sleep(for: .milliseconds(400))
        let cross = try XCTUnwrap(cross(of: live.id, in: window), "the tab you're on has its cross")
        XCTAssertEqual(cross.frame.width, 20, accuracy: 0.5, "beside the mark, at the right")
    }

    private func cross(of tab: UUID, in window: NSWindow) -> CloseClick.Cross? {
        func walk(_ view: NSView) -> CloseClick.Cross? {
            if let cross = view as? CloseClick.Cross, cross.tab == tab {
                return cross
            }
            for sub in view.subviews {
                if let found = walk(sub) {
                    return found
                }
            }
            return nil
        }
        return window.contentView.flatMap(walk)
    }
}
