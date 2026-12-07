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

    func testNamedKeysAreLeftAsTheyWere() {
        for key in ["left", "up", "space", "f5"] {
            XCTAssertTrue(KeyCombo(key).suitsExtensions, key)
        }
    }

    func testOtherCharactersDoNot() {
        for key in [";", "'", "[", "]", "/", "\\", "-", "`", "+", "é"] {
            XCTAssertFalse(KeyCombo(key, command: true, shift: false).suitsExtensions, key)
        }
    }
}
