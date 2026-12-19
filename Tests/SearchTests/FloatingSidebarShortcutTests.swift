import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class FloatingSidebarShortcutTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAssignedShortcutFloatsAndDismissesOnlyTheHiddenSidebar() async throws {
        _ = NSApplication.shared
        let store = ShortcutStore.shared
        store.resetAll()
        let prefs = Shared.prefs
        let layout = (prefs.sidebar, prefs.sidePosition, prefs.sideIcons)
        let reduced = Motion.testReduceMotion
        prefs.tabsLayout = .left
        Motion.testReduceMotion = false
        let browser = Browser(record: WindowRecord())
        try XCTUnwrap(browser.active).show(InternalPage(.history))
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderBack(nil)
        defer {
            store.resetAll()
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAll()
            (prefs.sidebar, prefs.sidePosition, prefs.sideIcons) = layout
            Motion.testReduceMotion = reduced
        }

        let id = ObjectIdentifier(browser)
        for _ in 0..<50 where ContentView.keyHooks[id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(ContentView.keyHooks[id])
        func key(
            _ code: UInt16,
            _ characters: String,
            flags: NSEvent.ModifierFlags = [],
            repeating: Bool = false
        ) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                characters: characters,
                charactersIgnoringModifiers: characters,
                isARepeat: repeating,
                keyCode: code
            ))
        }
        let flags: NSEvent.ModifierFlags = [.command, .control]
        let shortcut = try key(5, "g", flags: flags)
        let repeated = try key(5, "g", flags: flags, repeating: true)
        let escape = try key(53, "\u{1B}")

        browser.folded = true
        let command = try XCTUnwrap(Command.all.first { $0.id == Command.floatingSidebar })
        XCTAssertNil(command.defaultKey)
        XCTAssertNil(store.key(for: command.id))
        XCTAssertTrue(take(shortcut) === shortcut)

        store.assign(try XCTUnwrap(KeyCombo(event: shortcut)), to: command.id)
        XCTAssertNil(take(shortcut))
        XCTAssertTrue(browser.floatingSidebarHeld)
        XCTAssertTrue(browser.peeking)
        XCTAssertTrue(browser.folded)
        XCTAssertNil(take(repeated))
        XCTAssertTrue(browser.peeking)

        XCTAssertNil(take(shortcut))
        XCTAssertFalse(browser.peeking)
        XCTAssertTrue(browser.folded)

        XCTAssertNil(take(shortcut))
        XCTAssertNil(take(escape))
        XCTAssertFalse(browser.floatingSidebarHeld)
        XCTAssertFalse(browser.peeking)
        XCTAssertTrue(browser.folded)

        browser.peek(true)
        XCTAssertNil(take(shortcut))
        XCTAssertTrue(browser.floatingSidebarHeld)
        browser.toggleFold()
        XCTAssertFalse(browser.floatingSidebarHeld)
        XCTAssertFalse(browser.peeking)
        XCTAssertFalse(browser.folded)
        XCTAssertTrue(take(shortcut) === shortcut)

        prefs.tabsLayout = .top
        browser.folded = true
        XCTAssertTrue(take(shortcut) === shortcut)
        XCTAssertFalse(browser.peeking)
    }

    func testClosingDuringAReducedMotionRevealKeepsTheSidebarHidden() async {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let layout = (prefs.sidebar, prefs.sidePosition, prefs.sideIcons)
        let motion = (Motion.instant, Motion.testReduceMotion)
        let slides = Store.settings.object(forKey: Motion.slidesKey)
        prefs.tabsLayout = .left
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            (prefs.sidebar, prefs.sidePosition, prefs.sideIcons) = layout
            (Motion.instant, Motion.testReduceMotion) = motion
            Store.settings.set(slides, forKey: Motion.slidesKey)
        }
        Motion.instant = false
        Motion.testReduceMotion = true
        Store.settings.set(true, forKey: Motion.slidesKey)
        browser.folded = true

        browser.toggleFloatingSidebar()
        XCTAssertTrue(browser.floatingSidebarHeld)
        XCTAssertTrue(browser.dismissFloatingSidebar())
        await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { finished.resume() }
        }

        XCTAssertFalse(browser.floatingSidebarHeld)
        XCTAssertFalse(browser.peeking)
        XCTAssertTrue(browser.folded)
    }
}
