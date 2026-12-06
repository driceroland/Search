import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Folding and unfolding the column with ⌘S: the page expands and narrows
/// smoothly with the column instead of jumping before or overshooting the
/// window and snapping once the slide ends.
@MainActor
final class FoldUnfoldTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(50))
        try await super.tearDown()
    }

    func testFoldingAndUnfoldingSmoothlyTrackColumnWithoutOvershootingWindow() async throws {
        let previousMotion = Motion.testReduceMotion
        Motion.testReduceMotion = false
        defer { Motion.testReduceMotion = previousMotion }

        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.sideWidth = Metrics.side
        let width: CGFloat = 1000
        let height: CGFloat = 600
        let window = makeWindow(root: ContentView(browser: browser), width: width, height: height)
        browser.window = window

        try await Task.sleep(for: .milliseconds(200))
        let startWeb = try XCTUnwrap(webFrame(in: window))
        XCTAssertEqual(startWeb.minX, prefs.sideWidth, accuracy: 1)
        XCTAssertEqual(startWeb.maxX, width - Metrics.cardGap, accuracy: 1)

        // 1st ⌘S: expands smoothly with the column instead of jumping to full width first.
        browser.toggleFold()
        XCTAssertTrue(browser.folded)
        XCTAssertTrue(browser.foldFollowing, "first ⌘S expands page smoothly with the column")

        var foldWidths: [CGFloat] = []
        var foldMaxRight: CGFloat = 0
        for _ in 0..<18 {
            try await Task.sleep(for: .milliseconds(16))
            if let rect = webFrame(in: window) {
                foldMaxRight = max(foldMaxRight, rect.maxX)
                foldWidths.append(rect.width)
            }
        }
        XCTAssertLessThanOrEqual(foldMaxRight, width + 1, "web view must not overshoot window while expanding")
        XCTAssertTrue(foldWidths.contains { $0 > startWeb.width + 10 && $0 < width - 10 },
                      "web view expands through intermediate widths during first ⌘S")

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(browser.foldFollowing)
        let foldedWeb = try XCTUnwrap(webFrame(in: window))
        XCTAssertEqual(foldedWeb.minX, 0, accuracy: 1, "folded: page starts at the left edge")
        XCTAssertEqual(foldedWeb.maxX, width, accuracy: 1, "folded: page covers the full window")

        // 2nd ⌘S: narrows smoothly with the column without overshooting the right edge.
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertTrue(browser.foldFollowing, "second ⌘S narrows page smoothly with the column")

        var maxRight: CGFloat = 0
        var minWidths: [CGFloat] = []
        for _ in 0..<18 {
            try await Task.sleep(for: .milliseconds(16))
            if let rect = webFrame(in: window) {
                maxRight = max(maxRight, rect.maxX)
                minWidths.append(rect.width)
            }
        }
        XCTAssertLessThanOrEqual(maxRight, width + 1, "web view must not overshoot the window's right edge while unfolding")
        XCTAssertTrue(minWidths.contains { $0 < width - 10 }, "web view narrows during the slide rather than snapping after")

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(browser.foldFollowing, "foldFollowing settles back to false once the slide ends")
        let finalWeb = try XCTUnwrap(webFrame(in: window))
        XCTAssertEqual(finalWeb.minX, prefs.sideWidth, accuracy: 1)
        XCTAssertEqual(finalWeb.maxX, width - Metrics.cardGap, accuracy: 1)
    }

    func testPeekDoesNotSetFoldFollowingAndMidToggleReversesCleanly() async throws {
        let previousMotion = Motion.testReduceMotion
        Motion.testReduceMotion = false
        defer { Motion.testReduceMotion = previousMotion }

        let browser = makeBrowser()
        browser.folded = true

        browser.peek(true)
        XCTAssertTrue(browser.peeking)
        XCTAssertFalse(browser.foldFollowing, "peeking at the edge does not resize the page")

        // ⌘S while peeking docks the column and narrows smoothly.
        browser.toggleFold()
        XCTAssertFalse(browser.peeking)
        XCTAssertFalse(browser.folded)
        XCTAssertTrue(browser.foldFollowing)

        // Pressing ⌘S again mid-toggle reverses cleanly.
        browser.toggleFold()
        XCTAssertTrue(browser.folded)
        XCTAssertTrue(browser.foldFollowing)
    }

    func testSplitViewFoldingAndUnfoldingStayWithinWindow() async throws {
        let previousMotion = Motion.testReduceMotion
        Motion.testReduceMotion = false
        defer { Motion.testReduceMotion = previousMotion }

        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.splitView = true
        prefs.sideWidth = Metrics.side
        let left = try XCTUnwrap(browser.active)
        browser.startSplit()
        browser.editing = false
        let right = try XCTUnwrap(browser.active)
        right.go(to: URL(string: "about:blank#right")!)
        browser.focusPane(left)

        let width: CGFloat = 1000
        let height: CGFloat = 600
        let window = makeWindow(root: ContentView(browser: browser), width: width, height: height)
        browser.window = window

        try await Task.sleep(for: .milliseconds(250))
        let startFrames = webFrames(in: window)
        XCTAssertEqual(startFrames.count, 2, "both split panes are visible")

        // 1st ⌘S: both panes expand cleanly with the column.
        browser.toggleFold()
        XCTAssertTrue(browser.folded)
        XCTAssertTrue(browser.foldFollowing)

        var foldMaxRight: CGFloat = 0
        for _ in 0..<18 {
            try await Task.sleep(for: .milliseconds(16))
            for rect in webFrames(in: window) { foldMaxRight = max(foldMaxRight, rect.maxX) }
        }
        XCTAssertLessThanOrEqual(foldMaxRight, width + 1)

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(browser.foldFollowing)
        let foldedFrames = webFrames(in: window).sorted { $0.minX < $1.minX }
        XCTAssertEqual(foldedFrames.first?.minX ?? -1, 0, accuracy: 1)
        XCTAssertEqual(foldedFrames.last?.maxX ?? -1, width, accuracy: 1)

        // 2nd ⌘S: both panes narrow smoothly without overshooting the right edge.
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertTrue(browser.foldFollowing)

        var unfoldMaxRight: CGFloat = 0
        var narrowed = false
        for _ in 0..<18 {
            try await Task.sleep(for: .milliseconds(16))
            let rects = webFrames(in: window).sorted { $0.minX < $1.minX }
            for rect in rects { unfoldMaxRight = max(unfoldMaxRight, rect.maxX) }
            if let last = rects.last, last.maxX < width - 2 { narrowed = true }
        }
        XCTAssertLessThanOrEqual(unfoldMaxRight, width + 1)
        XCTAssertTrue(narrowed, "right split pane narrows during the slide")

        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(browser.foldFollowing)
        let finalFrames = webFrames(in: window).sorted { $0.minX < $1.minX }
        XCTAssertEqual(finalFrames.first?.minX ?? -1, prefs.sideWidth, accuracy: 1)
        XCTAssertEqual(finalFrames.last?.maxX ?? -1, width - Metrics.cardGap, accuracy: 1)
    }

    func testReduceMotionDoesNotSetFoldFollowing() {
        let previousMotion = Motion.testReduceMotion
        Motion.testReduceMotion = true
        defer { Motion.testReduceMotion = previousMotion }

        let browser = makeBrowser()
        browser.folded = true
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertFalse(browser.foldFollowing)
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.cards, prefs.addressLine)
        restorePreferences = {
            (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.cards, prefs.addressLine) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.splitView = false
        browser.prefs.sideHides = false
        browser.prefs.cards = true
        browser.prefs.addressLine = false
        browser.folded = false
        browser.welcoming = false
        _ = browser.open(URL(string: "about:blank#unfold")!, foreground: true)
        return browser
    }

    private func makeWindow<V: View>(root: V, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    private func webFrame(in window: NSWindow) -> CGRect? {
        webFrames(in: window).first
    }

    private func webFrames(in window: NSWindow) -> [CGRect] {
        func find(_ view: NSView) -> [WKWebView] {
            if let web = view as? WKWebView { return [web] }
            return view.subviews.flatMap(find)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        guard let root = window.contentView else { return [] }
        return find(root).filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.convert($0.bounds, to: nil) }
    }
}
