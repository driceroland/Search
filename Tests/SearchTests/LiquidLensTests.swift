import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class LiquidLensTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testGlassTargetsTheNewEndOfTheRunOnlyWhenItFits() {
        let last = CGRect(x: 376, y: 1.5, width: 186, height: 27)
        let previous = last.offsetBy(dx: -188, dy: 0)
        XCTAssertEqual(LiquidTab.target(last, runWidth: previous.maxX), previous)
        XCTAssertEqual(LiquidTab.target(previous, runWidth: last.maxX), previous)
        XCTAssertEqual(LiquidTab.target(last, runWidth: nil), last)
    }

    func testClosingFirstOfTwoTabsKeepsGlassInTheVacatedPlace() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass needs macOS 26") }
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.welcoming = false
        let original = (Motion.instant, Motion.testReduceMotion, browser.prefs.sidebar)
        defer { (Motion.instant, Motion.testReduceMotion, browser.prefs.sidebar) = original }
        Motion.instant = false
        Motion.testReduceMotion = false
        browser.prefs.sidebar = false
        let next = try XCTUnwrap(browser.active)
        let first = Search.Tab(configuration: Web.configuration(space: browser.spaceID))
        browser.prepare(first)
        browser.insert(first, at: 0)
        browser.select(first)
        // The pane's display link needs a screen to tick. NoWindows keeps
        // the window transparent.
        let host = NSHostingView(rootView: TabBar(browser: browser).environment(\.liquidTabs, true))
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1100, height: Metrics.strip),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        let glass = try XCTUnwrap(panes(host).first)
        let initial = glass.frame
        XCTAssertEqual(browser.tabs.count, 2)
        browser.close(first)
        XCTAssertEqual(browser.activeID, next.id)
        var travel: CGFloat = 0
        for _ in 0..<65 {
            try await Task.sleep(for: .milliseconds(8))
            let frame = try XCTUnwrap(glass.layer?.frame)
            travel = max(travel, abs(frame.maxX - initial.maxX))
        }
        XCTAssertLessThanOrEqual(travel, 1)
        XCTAssertEqual(glass.frame, initial)
    }

    func testScrollSpaceAndReducedMotionLandImmediately() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass needs macOS 26") }
        try await withLens { motion, glass, tab, space, host in
            XCTAssertEqual(glass.frame, CGRect(x: 10, y: 10, width: 160, height: 32))
            XCTAssertEqual(glass.cornerRadius, 9)
            XCTAssertEqual(glass.style, .clear)
            let scrolled = CGRect(x: 10, y: -8, width: 160, height: 32)
            motion.aim(scrolled, tab: tab, space: space)
            XCTAssertEqual(glass.frame, scrolled)

            let other = CGRect(x: 0, y: 0, width: 36, height: 36)
            let nextSpace = UUID()
            motion.aim(other, tab: UUID(), space: nextSpace)
            XCTAssertEqual(glass.frame, other)

            Motion.testReduceMotion = true
            let target = CGRect(x: 40, y: 0, width: 36, height: 36)
            motion.aim(target, tab: UUID(), space: nextSpace)
            XCTAssertEqual(glass.frame, target)
            XCTAssertEqual(panes(host), [glass])
        }
    }

    func testRetargetAndResizeMidGlideLeaveOnePaneAtTheLastTab() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass needs macOS 26") }
        try await withLens { motion, glass, _, space, host in
            motion.aim(glass.frame.offsetBy(dx: 0, dy: 90), tab: UUID(), space: space)
            motion.advance(by: 1.0 / 120)
            let travelling = panes(host)
            XCTAssertEqual(travelling.count, 2)
            let transform = try XCTUnwrap(glass.layer?.affineTransform())
            XCTAssertGreaterThan(transform.d, 1)
            XCTAssertLessThan(transform.a, 1)
            // The travelling pane starts at the first tick's position.
            // Compare the transformed frames in the two rooms.
            let above = try XCTUnwrap(travelling.first { $0 !== glass }?.layer)
            let below = try XCTUnwrap(glass.layer)
            XCTAssertEqual(above.frame.midY, below.frame.midY, accuracy: 0.01)
            XCTAssertEqual(above.frame.height, below.frame.height, accuracy: 0.01)

            let last = UUID()
            motion.aim(CGRect(x: 10, y: 0, width: 160, height: 32), tab: last, space: space)
            let target = CGRect(x: 8, y: -4, width: 140, height: 28)
            motion.aim(target, tab: last, space: space)
            XCTAssertEqual(panes(host), travelling)
            for _ in 0..<120 { motion.advance(by: 1.0 / 120) }
            XCTAssertEqual(glass.frame, target)
            XCTAssertEqual(glass.layer?.affineTransform(), .identity)
            XCTAssertEqual(panes(host), [glass])
        }
    }

    func testDetachingMidGlideStopsTheClockUntilTheRoomReturns() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("Liquid Glass needs macOS 26") }
        try await withLens { motion, glass, _, space, host in
            let window = try XCTUnwrap(host.window)
            let target = glass.frame.offsetBy(dx: 90, dy: 0)
            motion.aim(target, tab: UUID(), space: space)
            motion.advance(by: 1.0 / 60)
            let moving = try XCTUnwrap(glass.layer?.affineTransform())
            XCTAssertGreaterThan(moving.a, 1)
            window.contentView = nil
            for _ in 0..<60 { motion.advance(by: 1.0 / 60) }
            window.contentView = host
            XCTAssertEqual(glass.layer?.affineTransform(), moving)
            for _ in 0..<60 { motion.advance(by: 1.0 / 60) }
            XCTAssertEqual(glass.frame, target)
            XCTAssertEqual(panes(host), [glass])
        }
    }

    @available(macOS 26, *)
    private func panes(_ view: NSView) -> [NSGlassEffectView] {
        if let glass = view as? NSGlassEffectView { return [glass] }
        return view.subviews.flatMap { panes($0) }
    }

    @available(macOS 26, *)
    private func withLens(_ check: (LensMotion, NSGlassEffectView, UUID, UUID, NSView) throws -> Void) async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = UUID()
        let motion = LensMotion()
        let host = NSHostingView(rootView:
            Color.clear.frame(width: 160, height: 32)
                .anchorPreference(key: LiveLensKey.self, value: .bounds) { [LiveLensMark(tab: tab, anchor: $0)] }
                .padding(10)
                .liveLens(browser, motion: motion, spills: .horizontal))
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 180, height: 52),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        host.layoutSubtreeIfNeeded()
        for _ in 0..<50 where panes(host).isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let glass = try XCTUnwrap(panes(host).first)
        let original = (Motion.instant, Motion.testReduceMotion)
        defer { (Motion.instant, Motion.testReduceMotion) = original }
        Motion.instant = false
        Motion.testReduceMotion = false
        try check(motion, glass, tab, browser.spaceID, host)
    }
}
