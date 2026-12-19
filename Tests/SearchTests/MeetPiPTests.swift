import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class MeetPiPTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testBackButtonChromeLayoutAndHoverReveal() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer {
            MeetPiPWindow.all.forEach { $0.close() }
            browser.closeAll()
        }
        let call = Tab(configuration: Web.configuration(space: browser.spaceID))
        browser.showRow([call], active: call.id)

        let pip = MeetPiPWindow(
            opener: call,
            browser: browser,
            configuration: WKWebViewConfiguration(),
            size: NSSize(width: 320, height: 240),
            host: "meet.google.com",
            auto: false
        )
        defer { pip.close() }

        XCTAssertFalse(pip.panel.isVisible)
        XCTAssertEqual(pip.panel.titleVisibility, .hidden)
        XCTAssertTrue(pip.panel.titlebarAppearsTransparent)
        XCTAssertEqual(pip.panel.standardWindowButton(.closeButton)?.isHidden, false)
        XCTAssertEqual(pip.panel.standardWindowButton(.miniaturizeButton)?.isHidden, true)
        XCTAssertEqual(pip.panel.standardWindowButton(.zoomButton)?.isHidden, true)
        XCTAssertTrue(pip.panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(pip.web.acceptsFirstMouse(for: nil))
        XCTAssertTrue(pip.backButton.acceptsFirstMouse(for: nil))
        XCTAssertEqual(pip.backButton.toolTip, "Back to tab")
        XCTAssertEqual(pip.backButton.accessibilityLabel(), "Back to tab")
        XCTAssertEqual(pip.container.subviews.last, pip.backButton)
        XCTAssertEqual(pip.state["backShown"] as? Bool, true)

        let initialBounds = pip.container.bounds
        XCTAssertEqual(pip.web.frame, initialBounds)
        XCTAssertGreaterThan(pip.backButton.frame.minX, initialBounds.midX)
        XCTAssertGreaterThan(pip.backButton.frame.minY, initialBounds.midY)
        XCTAssertEqual(pip.backButton.frame.maxX, initialBounds.width - 8, accuracy: 0.5)
        XCTAssertEqual(pip.backButton.frame.maxY, initialBounds.height - 8, accuracy: 0.5)

        // Resizing the panel keeps the button pinned to the top-right corner.
        pip.panel.setContentSize(NSSize(width: 480, height: 360))
        pip.container.layoutSubtreeIfNeeded()
        let resized = pip.container.bounds
        XCTAssertEqual(pip.web.frame, resized)
        XCTAssertEqual(pip.backButton.frame.maxX, resized.width - 8, accuracy: 0.5)
        XCTAssertEqual(pip.backButton.frame.maxY, resized.height - 8, accuracy: 0.5)

        // Hidden until hovered over the panel, then revealed cleanly.
        XCTAssertFalse(pip.container.controlsVisible)
        XCTAssertEqual(pip.backButton.alphaValue, 0, accuracy: 0.001)
        pip.container.setControlsVisible(true)
        XCTAssertTrue(pip.container.controlsVisible)
        XCTAssertEqual(pip.backButton.alphaValue, 1, accuracy: 0.001)
        pip.container.setControlsVisible(false)
        XCTAssertFalse(pip.container.controlsVisible)
        XCTAssertEqual(pip.backButton.alphaValue, 0, accuracy: 0.001)
    }

    func testBackButtonClosesPanelAndReturnsToMeetingTabAcrossSpaces() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldFloatsOnLeave = browser.prefs.floatsOnLeave
        let oldSpaces = browser.spaces
        defer {
            MeetPiPWindow.all.forEach { $0.close() }
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.prefs.floatsOnLeave = oldFloatsOnLeave
            browser.spaces = oldSpaces
        }
        browser.prefs.usesSpaces = true
        browser.prefs.floatsOnLeave = false
        let first = browser.spaceID
        let second = UUID()
        browser.spaces = [
            Space(id: first, name: "First", colour: 0),
            Space(id: second, name: "Second", colour: 1),
        ]
        browser.closeAll()

        let call = Tab(configuration: Web.configuration(space: first))
        let other = Tab(configuration: Web.configuration(space: first))
        browser.showRow([call, other], active: other.id)
        browser.switchSpace(to: second)
        XCTAssertEqual(browser.spaceID, second)

        let pip = MeetPiPWindow(
            opener: call,
            browser: browser,
            configuration: WKWebViewConfiguration(),
            size: NSSize(width: 300, height: 240),
            host: "meet.google.com",
            auto: true
        )

        // Untrusted JS back() without a recent click on the web view still does nothing.
        pip.back()
        XCTAssertTrue(MeetPiPWindow.all.contains { $0 === pip })
        XCTAssertEqual(browser.spaceID, second)

        // Clicking Search's native Back to tab button closes the panel and returns to the call tab.
        pip.backButton.performClick(nil)
        XCTAssertFalse(MeetPiPWindow.all.contains { $0 === pip })
        XCTAssertEqual(browser.spaceID, first)
        XCTAssertEqual(browser.activeID, call.id)
    }
}
