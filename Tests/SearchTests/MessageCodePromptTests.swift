import AppKit
import XCTest
@testable import Search

@MainActor
final class MessageCodePromptTests: XCTestCase {
    func testPromptShowsTheOriginAndStartsInAnEmptyProtectedField() {
        _ = NSApplication.shared
        for appearance in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua] {
            let prompt = MessageCodePrompt(origin: "https://example.test:8443")
            prompt.alert.window.appearance = NSAppearance(named: appearance)
            prompt.alert.layout()
            XCTAssertTrue(prompt.alert.messageText.contains("https://example.test:8443"))
            XCTAssertTrue(prompt.alert.accessoryView === prompt.input)
            XCTAssertTrue(prompt.alert.window.initialFirstResponder === prompt.input)
            XCTAssertEqual(prompt.input.contentType, .oneTimeCode)
            XCTAssertEqual(prompt.input.accessibilityLabel(), "Verification code")
            XCTAssertEqual(prompt.input.stringValue, "")
            XCTAssertFalse(prompt.alert.buttons[0].isEnabled)
            XCTAssertEqual(prompt.alert.buttons[1].keyEquivalent, "\u{1b}")
        }
    }

    func testOnlyExplicitNonemptyConfirmationWithACurrentTargetDeliversOnce() {
        _ = NSApplication.shared
        for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn, .abort, .cancel] {
            for current in [false, true] {
                for text in ["", " \n ", " 001234 ", "A2B3C4"] {
                    let prompt = MessageCodePrompt(origin: "https://example.test")
                    let expected = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    var received = [String]()
                    prompt.input.stringValue = text
                    prompt.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
                    XCTAssertEqual(prompt.alert.buttons[0].isEnabled, !expected.isEmpty)
                    prompt.finish(response, stillCurrent: { current }, deliver: { received.append($0) })
                    XCTAssertEqual(received, response == .alertFirstButtonReturn && current && !expected.isEmpty ? [expected] : [])
                    XCTAssertTrue(prompt.input.stringValue.isEmpty)
                    XCTAssertFalse(prompt.alert.buttons[0].isEnabled)
                    prompt.finish(.alertFirstButtonReturn, stillCurrent: { true }, deliver: { _ in XCTFail("Delivered twice") })
                }
            }
        }
    }

    func testInvalidatingWhileConfirmationIsInFlightDiscardsTheCode() {
        _ = NSApplication.shared
        let prompt = MessageCodePrompt(origin: "https://example.test")
        prompt.input.stringValue = "012345"
        prompt.invalidate()
        XCTAssertTrue(prompt.input.stringValue.isEmpty)
        prompt.input.stringValue = "654321" // A late field-editor update.
        prompt.finish(.alertFirstButtonReturn, stillCurrent: { true }, deliver: { _ in XCTFail("Revived a cancelled picker") })
        XCTAssertTrue(prompt.input.stringValue.isEmpty)
    }
}
