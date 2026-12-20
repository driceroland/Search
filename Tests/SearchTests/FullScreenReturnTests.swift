import AppKit
import XCTest
@testable import Search

/// ⌘Tab away from a page in full screen and back (FullScreenReturn): the
/// window brought back is WebKit's full-screen window the app was left from,
/// not the browser's window with WebKit's placeholder in it. No window here
/// is ever ordered in: one that says it is on screen stands in.
@MainActor
final class FullScreenReturnTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// A window AppKit would call on screen, never put on one.
    private final class Shown: NSWindow {
        override var isVisible: Bool {
            true
        }
    }

    private func window(shown: Bool = true) -> NSWindow {
        let rect = NSRect(x: 0, y: 0, width: 200, height: 100)
        let made = shown ? Shown(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: true)
            : NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: true)
        made.isReleasedWhenClosed = false
        return made
    }

    func testBackToTheFullScreenWindowNotThePlaceholder() {
        _ = NSApplication.shared
        let browserWindow = window(), fullScreen = window()
        let fills: (NSWindow) -> Bool = { $0 === fullScreen }
        // Left from the video, come back with the browser's window made key:
        // the video's window again.
        XCTAssertTrue(
            FullScreenReturn
                .returning(left: fullScreen, key: browserWindow, clicked: false, fills: fills) === fullScreen
        )
        // Or with no window key yet.
        XCTAssertTrue(
            FullScreenReturn
                .returning(left: fullScreen, key: nil, clicked: false, fills: fills) === fullScreen
        )
    }

    func testOtherwiseLeftAsItIs() {
        _ = NSApplication.shared
        let browserWindow = window(), fullScreen = window()
        let fills: (NSWindow) -> Bool = { $0 === fullScreen }
        // Already key: nothing to do.
        XCTAssertNil(FullScreenReturn.returning(left: fullScreen, key: fullScreen, clicked: false, fills: fills))
        // Left from the browser's window (its own macOS full screen, or beside
        // a video kept in its Space): that is where it comes back.
        XCTAssertNil(FullScreenReturn.returning(left: browserWindow, key: browserWindow, clicked: false, fills: fills))
        XCTAssertNil(FullScreenReturn.returning(left: nil, key: browserWindow, clicked: false, fills: fills))
        // Brought back by a click, on the placeholder or anywhere: the click decides.
        XCTAssertNil(FullScreenReturn.returning(left: fullScreen, key: browserWindow, clicked: true, fills: fills))
        // The page has left full screen since (its window no longer holds one).
        XCTAssertNil(FullScreenReturn.returning(
            left: fullScreen,
            key: browserWindow,
            clicked: false,
            fills: { _ in false }
        ))
        // WebKit's window gone from the screen.
        let gone = window(shown: false)
        XCTAssertNil(FullScreenReturn.returning(left: gone, key: browserWindow, clicked: false, fills: { $0 === gone }))
    }

    /// A browser's own window, and any window no page has in full screen,
    /// is never taken for WebKit's full-screen window.
    func testABrowsersOwnWindowIsNeverTheFullScreenOne() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        XCTAssertFalse(FullScreenReturn.holdsFullScreenPage(window()))
        if let own = browser.window {
            XCTAssertFalse(FullScreenReturn.holdsFullScreenPage(own))
        }
        // Noted as the app is left, a window that holds no full-screen page
        // is not remembered: coming back changes nothing (and a test run
        // never fronts a window at all).
        FullScreenReturn.leaving(key: window())
        FullScreenReturn.back()
    }

    /// The tab on show chosen again in its window (idea 1046): its row or pin
    /// clicked, its number pressed. Only a page in WebKit's full-screen window
    /// sends you to it; any other tab is left to the click as before, and so
    /// is the key pressed in the full-screen window itself.
    func testChosenAgainOnlyForAPageInFullScreen() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        guard let tab = browser.active else {
            return XCTFail("no tab")
        }
        XCTAssertFalse(FullScreenReturn.front(tab))
        browser.select(index: 0)
        XCTAssertEqual(browser.activeID, tab.id)
        // As chosen from the browser's window, key: the video's window.
        let browserWindow = window(), fullScreen = window()
        let fills: (NSWindow) -> Bool = { $0 === fullScreen }
        XCTAssertTrue(
            FullScreenReturn
                .returning(left: fullScreen, key: browserWindow, clicked: false, fills: fills) === fullScreen
        )
        // ⌘1–⌘9 pressed over the video itself: already there.
        XCTAssertNil(FullScreenReturn.returning(left: fullScreen, key: fullScreen, clicked: false, fills: fills))
        // A page with no window, asleep or never built: nothing.
        XCTAssertNil(FullScreenReturn.returning(left: nil, key: browserWindow, clicked: false, fills: fills))
    }

    /// Landed on the browser's window some other way than a click (idea
    /// 1046): a swipe, Mission Control, ⌘`, the Window menu, the Dock. The
    /// tab in front has its page in WebKit's full-screen window: back to it.
    func testLandingOnThePlaceholderBringsTheVideoBack() {
        _ = NSApplication.shared
        let browserWindow = window(), fullScreen = window()
        let fills: (NSWindow) -> Bool = { $0 === fullScreen }
        XCTAssertTrue(FullScreenReturn.landing(
            front: fullScreen,
            key: browserWindow,
            clicked: false,
            keepsWindow: false,
            sinceLast: .infinity,
            fills: fills
        ) === fullScreen)
        // Just past the gap since the last time: again.
        XCTAssertTrue(FullScreenReturn.landing(
            front: fullScreen,
            key: browserWindow,
            clicked: false,
            keepsWindow: false,
            sinceLast: FullScreenReturn.gap,
            fills: fills
        ) === fullScreen)
        XCTAssertNil(FullScreenReturn.landing(
            front: fullScreen,
            key: browserWindow,
            clicked: false,
            keepsWindow: false,
            fullScreenInWindow: true,
            sinceLast: .infinity,
            fills: fills
        ))
    }

    func testLandingOtherwiseLeftAsItIs() {
        _ = NSApplication.shared
        let browserWindow = window(), fullScreen = window()
        let fills: (NSWindow) -> Bool = { $0 === fullScreen }
        func land(
            front: NSWindow? = nil,
            key: NSWindow? = nil,
            clicked: Bool = false,
            keepsWindow: Bool = false,
            sinceLast: TimeInterval = .infinity,
            fills: ((NSWindow) -> Bool)? = nil
        ) -> NSWindow? {
            FullScreenReturn.landing(
                front: front ?? fullScreen,
                key: key ?? browserWindow,
                clicked: clicked,
                keepsWindow: keepsWindow,
                sinceLast: sinceLast,
                fills: fills ?? { $0 === fullScreen }
            )
        }
        // Made key by a mouse-down in it: on the placeholder that ends full
        // screen, on a row the row decides.
        XCTAssertNil(land(clicked: true))
        // The window kept whole beside the video (Preferences.keepsWindow).
        XCTAssertNil(land(keepsWindow: true))
        // Brought back a moment ago: no chase between the two windows.
        XCTAssertNil(land(sinceLast: 0))
        XCTAssertNil(land(sinceLast: FullScreenReturn.gap / 2))
        // The video's window already key.
        XCTAssertNil(land(key: fullScreen))
        // The tab in front is a page in the browser's window itself, or none.
        XCTAssertNil(land(front: browserWindow))
        XCTAssertNil(FullScreenReturn.landing(
            front: nil,
            key: browserWindow,
            clicked: false,
            keepsWindow: false,
            sinceLast: .infinity,
            fills: fills
        ))
        // On its way out (Esc) or out already: nothing comes back.
        XCTAssertNil(land(fills: { _ in false }))
        // WebKit's window gone from the screen.
        let gone = window(shown: false)
        XCTAssertNil(land(front: gone, fills: { $0 === gone }))
    }

    /// No mouse-down in hand: a key change from a swipe or a menu is no click.
    func testNoEventIsNoClick() {
        _ = NSApplication.shared
        XCTAssertFalse(FullScreenReturn.mouseDown(in: window()))
    }
}
