import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Right-clicking or double-clicking the Bookmarks button opens the full
/// Bookmarks tab, and the same on the Extensions puzzle button opens
/// Settings › Extensions, closing either button's dropdown if it was open.
/// Plain single clicks keep opening the dropdown with no delay (idea 1007, #1426).
@MainActor
final class BookmarkExtensionsDoorTests: XCTestCase {
    private var browsers: [Browser] = []
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testBookmarkDoorRightClickAndDoubleClickOpenBookmarksTab() throws {
        let browser = makeBrowser()
        let (window, catcher) = try hostAndFindCatcher(BookmarkDoor(browser: browser, arrowEdge: .bottom))
        defer { window.close() }

        // Right-click opens Bookmarks directly without leaving the dropdown open.
        browser.bookmarksOpen = true
        let rightEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: NSPoint(x: 13, y: 13),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        catcher.rightMouseDown(with: rightEvent)
        XCTAssertTrue(browser.bookmarking, "right-click opens the full Bookmarks tab")
        XCTAssertFalse(browser.bookmarksOpen, "dropdown closes when jumping straight to the tab")

        // Put Bookmarks away, simulate click 1 having opened the dropdown,
        // then send click 2 (double-click) through Catcher.
        browser.bookmarking = false
        browser.bookmarksOpen = true
        XCTAssertFalse(browser.bookmarking)

        let doubleEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: 13, y: 13),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 2,
            pressure: 1
        ))
        catcher.mouseDown(with: doubleEvent)
        XCTAssertTrue(browser.bookmarking, "double-click opens the full Bookmarks tab")
        XCTAssertFalse(browser.bookmarksOpen, "dropdown closes on double-click")
    }

    func testSingleLeftClickOnDoorDoesNotTriggerAlternate() throws {
        var singleCount = 0
        var alternateCount = 0
        let door = Door(icon: "bookmark", help: "Bookmarks", alternate: { alternateCount += 1 }) {
            singleCount += 1
        }
        let (window, catcher) = try hostAndFindCatcher(door)
        defer { window.close() }

        let singleEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: 13, y: 13),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 3,
            clickCount: 1,
            pressure: 1
        ))
        catcher.mouseDown(with: singleEvent)
        XCTAssertEqual(alternateCount, 0, "a single click must not trigger the alternate action")
        XCTAssertEqual(singleCount, 0)
    }

    @available(macOS 15.4, *)
    func testExtensionsOpenManagerClosesMenuAndOpensExtensionsSettings() {
        let browser = makeBrowser()
        let extensions = Extensions.shared
        let key = Extensions.menuKey(browser)

        // Start on a different Settings section to confirm it switches to Extensions.
        browser.show(InternalPage(.settings, SettingsPanel.Page.general.rawValue))
        extensions.menuOwner = key

        extensions.openManager(in: browser)

        XCTAssertNil(extensions.menuOwner, "extensions dropdown closes")
        XCTAssertTrue(browser.tuning, "Settings tab is open")
        XCTAssertEqual(browser.active?.page, InternalPage(.settings, SettingsPanel.Page.extensions.rawValue))
        XCTAssertEqual(browser.settingsPage, .extensions)
    }

    // MARK: - Helpers

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        return browser
    }

    private func hostAndFindCatcher<V: View>(_ view: V) throws -> (NSWindow, RightClick.Catcher) {
        let host = NSHostingView(rootView: view.frame(width: 40, height: 40))
        host.frame = NSRect(x: 0, y: 0, width: 40, height: 40)
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 40, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let catcher = try XCTUnwrap(findCatcher(in: host), "expected RightClick.Catcher overlay on Door")
        return (window, catcher)
    }

    private func findCatcher(in view: NSView) -> RightClick.Catcher? {
        if let catcher = view as? RightClick.Catcher {
            return catcher
        }
        for subview in view.subviews {
            if let found = findCatcher(in: subview) {
                return found
            }
        }
        return nil
    }
}
