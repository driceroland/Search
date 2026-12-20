import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class ReopenHistoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testShiftCommandTRestoresHistoryAndStopsWhenEmpty() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        ShortcutStore.shared.resetAll()
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let usesSpaces = browser.prefs.usesSpaces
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
            ShortcutStore.shared.resetAll()
            browser.prefs.usesSpaces = usesSpaces
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAll()
        }

        for number in 1...2 {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://key\(number).example")!, title: "Key \(number)")
        }
        browser.closeTab(browser.tabs[0])

        let id = ObjectIdentifier(browser)
        for _ in 0..<50 where ContentView.keyHooks[id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(ContentView.keyHooks[id])
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "T",
            charactersIgnoringModifiers: "t",
            isARepeat: false,
            keyCode: 17
        ))

        XCTAssertNil(take(event))
        XCTAssertEqual(browser.tabs.compactMap(\.address).map(\.host), ["key1.example", "key2.example"])
        XCTAssertNil(take(event))
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertTrue(
            ColumnMenu.make(for: browser, strip: true).items.first { $0.title == "Reopen Closed Tab" }?
                .isEnabled == true
        )
    }
}
