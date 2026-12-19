import AppKit
import XCTest
@testable import Search

/// Square window corners with the column folded away: the window's own
/// corners go square from the moment ⌘S gives the page the column's room,
/// and come back as macOS had them once the column is out again.
@MainActor
final class WindowCornersTests: XCTestCase {
    private var browser: Browser?
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        browser?.closeAll()
        restore?()
        try await super.tearDown()
    }

    private func window() -> NSWindow {
        _ = NSApplication.shared
        return NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 600, height: 400),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
    }

    func testSquareAndBackAtOnce() throws {
        let window = window()
        let natural = WindowCorners.radius(of: window)
        try XCTSkipIf(natural == 0, "this macOS has no _cornerRadius")
        WindowCorners.set(window, square: true, animated: false)
        XCTAssertLessThan(WindowCorners.radius(of: window), 0.1, "square")
        WindowCorners.set(window, square: true, animated: false)
        XCTAssertLessThan(WindowCorners.radius(of: window), 0.1, "asked again, still square")
        WindowCorners.set(window, square: false, animated: false)
        XCTAssertEqual(WindowCorners.radius(of: window), natural, accuracy: 0.001, "round as macOS had it")
    }

    func testWalkedThere() async throws {
        let window = window()
        let natural = WindowCorners.radius(of: window)
        try XCTSkipIf(natural == 0, "this macOS has no _cornerRadius")
        try XCTSkipIf(Motion.reduced, "Reduce Motion jumps")
        WindowCorners.set(window, square: true, animated: true)
        XCTAssertEqual(WindowCorners.radius(of: window), natural, accuracy: 0.001, "not jumped")
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertLessThan(WindowCorners.radius(of: window), 0.1, "square once walked")
        // Called back half way: it turns from where it is.
        WindowCorners.set(window, square: false, animated: true)
        try await Task.sleep(for: .seconds(0.05))
        let between = WindowCorners.radius(of: window)
        XCTAssertGreaterThan(between, 0.1)
        XCTAssertLessThan(between, natural)
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertEqual(WindowCorners.radius(of: window), natural, accuracy: 0.001)
    }

    /// Under Reduce Motion, or Search's own Reduce animations, the corners
    /// change at once even when asked to walk, as the column does.
    func testReduceMotionJumps() throws {
        let window = window()
        let natural = WindowCorners.radius(of: window)
        try XCTSkipIf(natural == 0, "this macOS has no _cornerRadius")
        let previous = Motion.testReduceMotion
        Motion.testReduceMotion = true
        defer { Motion.testReduceMotion = previous }
        WindowCorners.set(window, square: true, animated: true)
        XCTAssertLessThan(WindowCorners.radius(of: window), 0.1, "square at once")
        WindowCorners.set(window, square: false, animated: true)
        XCTAssertEqual(WindowCorners.radius(of: window), natural, accuracy: 0.001, "round at once")
    }

    func testOnlyFoldedWithTheSwitchOn() {
        let prefs = Shared.prefs
        let previous = (prefs.squareFolded, prefs.tabsLayout, prefs.sideHides)
        restore = { (prefs.squareFolded, prefs.tabsLayout, prefs.sideHides) = previous }
        prefs.tabsLayout = .left
        prefs.sideHides = false
        prefs.squareFolded = false
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.folded = true
        XCTAssertFalse(browser.squareCorners, "off unless turned on")
        prefs.squareFolded = true
        XCTAssertTrue(browser.squareCorners)
        browser.fullScreen = true
        XCTAssertFalse(browser.squareCorners, "full screen has no corners")
        browser.fullScreen = false
        browser.folded = false
        XCTAssertFalse(browser.squareCorners, "the column out")
        browser.foldingAway = true
        XCTAssertTrue(browser.squareCorners, "the page given the column's room, the column still to go")
        browser.foldingAway = false
        prefs.tabsLayout = .top
        browser.folded = true
        XCTAssertFalse(browser.squareCorners, "tabs across the top: nothing folds")
    }
}
