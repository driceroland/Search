import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A plain new tab's address field (New tab in a floating field off) keeps
/// keyboard focus when a departing page or SwiftUI host view tries to take
/// first responder unasked, while yielding to explicit clicks, Tab, Find, or
/// another text field (#1841).
@MainActor
final class NewTabFieldFocusTests: XCTestCase {
    private var browsers: [Browser] = []
    private var activationPolicy: NSApplication.ActivationPolicy?
    private var restorePrefs: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.window = nil
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        restorePrefs?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testPlainNewTabFieldReclaimsKeysFromUnaskedNonTextResponder() async throws {
        let browser = makePlainNewTabBrowser()
        XCTAssertFalse(browser.editing, "plain new tab does not set browser.editing")
        XCTAssertTrue(browser.fieldShowing, "plain new tab shows the address field")

        let (window, field, otherView) = try await hostField(for: browser)
        defer { window.close() }

        // Focus field and type some characters with caret at index 3.
        window.makeFirstResponder(field)
        guard let editor = field.currentEditor() as? NSTextView else {
            return XCTFail("expected active field editor")
        }
        editor.string = "sea"
        editor.selectedRange = NSRange(location: 3, length: 0)

        // Simulate macOS 27 SwiftUI view teardown moving first responder
        // unasked to a non-text container NSView (not window itself).
        XCTAssertTrue(window.makeFirstResponder(otherView))
        XCTAssertTrue(window.firstResponder === otherView)

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNotNil(field.currentEditor(), "plain new tab field must reclaim focus from unasked non-text responder")
        XCTAssertEqual((field.currentEditor() as? NSTextView)?.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testPlainNewTabFieldYieldsToAnotherTextField() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, _) = try await hostField(for: browser)
        defer { window.close() }

        let otherText = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        window.contentView?.addSubview(otherText)

        window.makeFirstResponder(field)
        XCTAssertNotNil(field.currentEditor())

        // Focusing another text field (e.g. Find bar or tab rename) must stick.
        XCTAssertTrue(window.makeFirstResponder(otherText))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNotNil(otherText.currentEditor(), "other text field must keep focus")
        XCTAssertNil(field.currentEditor())
    }

    func testPlainNewTabFieldYieldsWhenHandedOffToHomeTiles() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, otherView) = try await hostField(for: browser)
        defer { window.close() }

        window.makeFirstResponder(field)
        XCTAssertNotNil(field.currentEditor())

        field.handedOff = true
        XCTAssertTrue(window.makeFirstResponder(otherView))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertTrue(window.firstResponder === otherView, "explicit handoff (Tab to Home tiles) must keep focus")
        XCTAssertNil(field.currentEditor())
    }

    func testPageViewRefusesUnclickedFocusStealOnPlainNewTab() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, _) = try await hostField(for: browser)
        defer { window.close() }

        window.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.string = "git"
            editor.selectedRange = NSRange(location: 3, length: 0)
        }

        // Attach the previous web tab's PageView in the same window and ask it
        // to become first responder without a mouse click.
        let page = browser.tabs[0].web
        page.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        window.contentView?.addSubview(page)

        // End editing to simulate AppKit stripping firstResponder before
        // calling PageView.becomeFirstResponder().
        window.makeFirstResponder(nil)
        XCTAssertFalse(page.becomeFirstResponder(), "unclicked PageView must not steal keys from a plain new tab field")

        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(field.currentEditor(), "plain new tab field must get keys back via keepsKeys")
    }

    /// CursorGroundView resets the cursor to the arrow on cursorUpdate and
    /// registers a tracking area without intercepting clicks (#2039).
    func testCursorGroundResetsIBeamToArrowAndPassesHitsThrough() throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 800, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let ground = CursorGroundView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(ground)
        ground.updateTrackingAreas()

        XCTAssertNil(ground.hitTest(NSPoint(x: 100, y: 100)), "CursorGroundView must let clicks pass through")
        XCTAssertTrue(ground.trackingAreas.contains { $0.options.contains(.cursorUpdate) },
                      "CursorGroundView must install a cursorUpdate tracking area")

        NSCursor.iBeam.set()
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: NSPoint(x: 100, y: 100),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
        ground.cursorUpdate(with: event)
        XCTAssertEqual(NSCursor.current, NSCursor.arrow, "leaving the address field onto CursorGround must restore the arrow cursor")
    }

    // MARK: - Helpers

    private func makePlainNewTabBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let prev = prefs.floatingNewTab
        restorePrefs = { prefs.floatingNewTab = prev }
        prefs.floatingNewTab = false
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        browsers.append(browser)
        browser.tabs[0].restore(url: URL(string: "https://example.com")!, title: "Example")
        browser.newTab()
        return browser
    }

    private func hostField(for browser: Browser) async throws -> (NSWindow, AddressField.Field, NSView) {
        let host = NSHostingView(rootView: AddressField(browser: browser, tab: browser.activeID, size: 14).frame(width: 300, height: 32))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 80)

        let focusable = FocusableView(frame: NSRect(x: 0, y: 40, width: 100, height: 30))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 80))
        container.addSubview(host)
        container.addSubview(focusable)

        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 320, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = container
        browser.window = window
        host.layoutSubtreeIfNeeded()
        // Let AddressField's initial async focus request finish before tests move focus.
        try await Task.sleep(for: .milliseconds(40))

        let field = try XCTUnwrap(findField(in: host), "expected AddressField.Field")
        return (window, field, focusable)
    }

    private func findField(in view: NSView) -> AddressField.Field? {
        if let f = view as? AddressField.Field { return f }
        for sub in view.subviews {
            if let f = findField(in: sub) { return f }
        }
        return nil
    }
}

private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
