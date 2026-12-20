import XCTest
@testable import Search

/// An extension command's key is one WebKit takes: letters, digits, a comma
/// or a full stop, or a named key. ⌘; given to an extension's command
/// (Raindrop.io's side panel) made WebKit throw as Search handed it over,
/// and with it saved Search quit at every launch (reported by email).
final class ExtensionKeyWebKitTakesTests: XCTestCase {
    func testLettersDigitsCommaAndFullStopSuit() {
        for key in ["a", "z", "0", "9", ",", "."] {
            XCTAssertTrue(KeyCombo(key).suitsExtensions, key)
        }
    }

    /// A key's name is never handed to WebKit as it is: "left" is one
    /// character more than it takes, and it threw as ";" did.
    func testNamedKeysAreHandedOverAsWebKitsCharacters() {
        XCTAssertEqual(KeyCombo("left").webKitKey, "\u{F702}")
        XCTAssertEqual(KeyCombo("up").webKitKey, "\u{F700}")
        XCTAssertEqual(KeyCombo("space").webKitKey, " ")
        XCTAssertEqual(KeyCombo("f1").webKitKey, "\u{F704}")
        XCTAssertEqual(KeyCombo("f12").webKitKey, "\u{F70F}")
        for key in ["return", "tab", "escape", "delete", "f13", "f0"] {
            XCTAssertNil(KeyCombo(key).webKitKey, key)
            XCTAssertFalse(KeyCombo(key).suitsExtensions, key)
        }
        for key in ["a", "7", ",", "."] {
            XCTAssertEqual(KeyCombo(key).webKitKey, key)
        }
    }

    /// A manifest's key as WebKit read it ("Ctrl+Shift+Left", "Home") comes
    /// back as its character, and is handed back as it was.
    func testWebKitsOwnFunctionKeysAreKept() {
        for scalar: UInt32 in [0xF702, 0xF704, 0xF729, 0xF72B, 0xF72D] {
            let key = String(Character(Unicode.Scalar(scalar)!))
            XCTAssertEqual(KeyCombo(activation: key, flags: [.command])?.webKitKey, key)
        }
        XCTAssertNil(KeyCombo(activation: "\u{F72A}", flags: [.command])?.webKitKey, "Begin, not WebKit's")
    }

    func testOtherCharactersDoNot() {
        for key in [";", "'", "[", "]", "/", "\\", "-", "`", "+", "é"] {
            XCTAssertFalse(KeyCombo(key, command: true, shift: false).suitsExtensions, key)
        }
    }
}
