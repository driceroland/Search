import AppKit
import XCTest
@testable import Search

/// With Settings › Window buttons beside the tabs in full screen on, macOS's
/// bar with its own buttons stays up and only the menu bar comes down
/// (FullScreenReveal, idea 1679). Played with a stand-in window whose full
/// screen is a flag; nothing reaches the screen.
@MainActor
final class FullScreenTitleBarTests: XCTestCase {
    /// In full screen as macOS has it: the window's close button is no
    /// longer its title bar's, which went to a window of its own, but the
    /// first one found in it, Search's own (FullScreenLights).
    final class Stand: NSWindow {
        var full = false
        var ours: NSButton?
        override var styleMask: NSWindow.StyleMask {
            get { full ? super.styleMask.union(.fullScreen) : super.styleMask }
            set { super.styleMask = newValue.subtracting(.fullScreen) }
        }
        override func standardWindowButton(_ b: NSWindow.ButtonType) -> NSButton? {
            full && b == .closeButton ? ours : super.standardWindowButton(b)
        }
    }

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyMacOSsBarIsKeptUpAndComesBackOnTheWayOut() throws {
        let key = "window.lightsFullScreen"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }

        let window = Stand(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let titleBar = try XCTUnwrap(window.standardWindowButton(.closeButton)?.superview?.superview)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertTrue(SettingsIndex.apply(key, true, to: browser.prefs))

        // On the way in, before Search's own buttons are there.
        let reveal = FullScreenReveal.of(window, browser: browser)
        reveal.entering()
        let row = FullScreenLights.Row(vertical: false)
        try XCTUnwrap(window.contentView).addSubview(row)
        window.ours = row.buttons.first
        window.full = true
        browser.fullScreen = true
        reveal.measure()
        XCTAssertTrue(titleBar.isHidden, "macOS's bar with its buttons stays up")
        XCTAssertFalse(row.isHiddenOrHasHiddenAncestor, "Search's own buttons stay")

        XCTAssertTrue(SettingsIndex.apply(key, false, to: browser.prefs))
        reveal.measure()
        XCTAssertFalse(titleBar.isHidden, "switched off, macOS's bar comes down again")

        XCTAssertTrue(SettingsIndex.apply(key, true, to: browser.prefs))
        reveal.measure()
        XCTAssertTrue(titleBar.isHidden)
        window.full = false
        browser.fullScreen = false
        reveal.leaving()
        XCTAssertFalse(titleBar.isHidden, "out of full screen the window has its title bar again")
    }
}
