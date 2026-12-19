import AppKit
import XCTest
@testable import Search

/// A page's alert() up over the window, and its tab closed with ⌘W: the tab
/// went and the alert stayed, a page no longer there still asking, until its
/// OK was pressed. Now it goes with its tab, answered as dismissed; another
/// tab's question stays where it is.
@MainActor
final class ClosedTabQuestionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAnAlertUpOverTheWindowGoesWithItsTab() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = try XCTUnwrap(browser.active)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let alert = NSAlert()
        alert.messageText = "localhost"
        alert.addButton(withTitle: "OK")
        var answers: [NSApplication.ModalResponse] = []
        alert.beginSheetModal(for: window) { answers.append($0) }
        browser.askedOver[tab.id] = alert
        XCTAssertTrue(window.attachedSheet === alert.window)

        // Another tab's page going leaves this one's question alone.
        browser.dropQuestions(for: UUID())
        XCTAssertTrue(window.attachedSheet === alert.window)
        XCTAssertTrue(answers.isEmpty)

        browser.dropQuestions(for: tab.id)
        XCTAssertNil(window.attachedSheet, "the alert goes with its tab")
        XCTAssertEqual(answers, [.cancel], "answered once, as dismissed")
        XCTAssertNil(browser.askedOver[tab.id])
    }
}
