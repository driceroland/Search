import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A tab across the top is made again only when what it is drawn from
/// changes (StripSlot). A row that has been through every change that reaches
/// it must look as one made afresh does: anything the slot's key leaves out
/// shows here as a difference. Drawn in a borderless window far off every
/// screen, never activated.
@MainActor
final class StripSlotTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restore: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restore?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    func testARowThroughEveryChangeLooksAsOneMadeAfresh() async throws {
        let browser = makeBrowser(tabs: 8, groups: true)
        let tabs = browser.tabs
        let row = try strip(of: browser)
        browser.select(tabs[6])
        try await same(row, browser, "one tab picked")
        browser.select(tabs[7])
        try await same(row, browser, "another picked")

        browser.pair(tabs[1], with: tabs[0], onLeft: false)
        try await same(row, browser, "two tabs paired")
        browser.focusPane(tabs[0])
        try await same(row, browser, "the pair's first half")
        browser.focusPane(tabs[1])
        try await same(row, browser, "the pair's other half")

        let group = browser.addTabGroup(containing: tabs[3])
        browser.editingGroupID = nil
        try await same(row, browser, "a group")
        let at = try XCTUnwrap(browser.tabGroups.firstIndex { $0.id == group })
        browser.tabGroups[at].colour = 1
        try await same(row, browser, "the group in one colour")
        browser.tabGroups[at].colour = 4
        try await same(row, browser, "the group in another colour")

        browser.pin(tabs[5])
        try await same(row, browser, "a pin")
        browser.select(tabs[6])
        browser.close(tabs[4])
        try await same(row, browser, "one closed")
    }

    /// What a picture can't show: where a tab is carried along the run, and a
    /// refused address, which shakes the tab it was typed in and not the next
    /// one edited.
    func testEveryPlaceInTheRunIsInTheKey() {
        let pill = Namespace().wrappedValue
        let tab = Tab()
        func key(steps: [CGFloat] = [50, 50], band: TabGroup? = nil, focused: UUID? = nil, pinned: Bool = false, refusals: Int = 0) -> StripKey {
            StripKey(tab: ObjectIdentifier(tab), index: 1, steps: steps, each: 50, room: 400, group: band?.id, band: band,
                     last: false, pages: [], focused: focused, pinned: pinned, splitView: true, inPair: false, grouping: true,
                     editing: false, lettering: false, selected: false, refusals: refusals, pill: pill)
        }
        let group = TabGroup(id: UUID(), name: "Work", collapsed: false, colour: 1)
        var red = group
        red.colour = 2
        XCTAssertEqual(key(), key())
        XCTAssertNotEqual(key(), key(steps: [30, 50]), "a pin put down moves the rest, the count kept")
        XCTAssertNotEqual(key(band: group), key(band: red))
        XCTAssertNotEqual(key(focused: UUID()), key(focused: UUID()), "from one half of a pair to the other")
        XCTAssertNotEqual(key(), key(pinned: true))
        XCTAssertNotEqual(key(), key(refusals: 1))
    }

    func testAPickMakesOnlyTheTwoTabsItChanges() async throws {
        let browser = makeBrowser(tabs: 60, groups: false)
        _ = try strip(of: browser)
        browser.select(browser.tabs[2])
        try await Task.sleep(for: .milliseconds(700))
        let before = Bench.bodies["stripSlot", default: 0]
        browser.select(browser.tabs[3])
        try await Task.sleep(for: .milliseconds(700))
        let made = Bench.bodies["stripSlot", default: 0] - before
        XCTAssertGreaterThan(made, 0)
        XCTAssertLessThanOrEqual(made, 4, "the tab left and the tab picked, of sixty")
    }

    // MARK: -

    private func makeBrowser(tabs: Int, groups: Bool) -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins)
        restore = { (prefs.sidebar, prefs.usesTabGroups, prefs.splitView, prefs.listsPins, prefs.sharesPins) = before }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.closeAll()
        browser.welcoming = false
        browser.folded = false
        prefs.sidebar = false
        prefs.usesTabGroups = groups
        prefs.splitView = groups
        prefs.listsPins = false
        prefs.sharesPins = false
        for i in 0..<tabs {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://example.invalid/\(i)")!, title: "tab \(i)")
        }
        return browser
    }

    private func strip(of browser: Browser) throws -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1100, height: Metrics.strip),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ZStack { Color.white; TabBar(browser: browser) })
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        return window
    }

    private func same(_ row: NSWindow, _ browser: Browser, _ what: String, line: UInt = #line) async throws {
        try await Task.sleep(for: .milliseconds(1200))
        let fresh = try strip(of: browser)
        try await Task.sleep(for: .milliseconds(1200))
        let differ = try difference(pixels(row), pixels(fresh))
        if differ > 0.0005 {
            for (name, window) in [("row", row), ("fresh", fresh)] {
                let shot = XCTAttachment(data: try XCTUnwrap(pixels(window).representation(using: .png, properties: [:])), uniformTypeIdentifier: "public.png")
                shot.name = "\(what), \(name)"
                add(shot)
            }
        }
        XCTAssertLessThanOrEqual(differ, 0.0005, "\(what): the row isn't what a fresh one shows", line: line)
        fresh.contentView = nil
        fresh.close()
        windows.removeAll { $0 === fresh }
    }

    private func pixels(_ window: NSWindow) throws -> NSBitmapImageRep {
        let host = try XCTUnwrap(window.contentView)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    /// The share of pixels that differ by more than a rounding.
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) throws -> Double {
        XCTAssertEqual(a.pixelsWide, b.pixelsWide)
        XCTAssertEqual(a.pixelsHigh, b.pixelsHigh)
        let x = try XCTUnwrap(a.bitmapData), y = try XCTUnwrap(b.bitmapData)
        let count = min(a.bytesPerRow * a.pixelsHigh, b.bytesPerRow * b.pixelsHigh)
        var off = 0
        for i in 0..<count where abs(Int(x[i]) - Int(y[i])) > 6 { off += 1 }
        return Double(off) / Double(max(count, 1))
    }
}
