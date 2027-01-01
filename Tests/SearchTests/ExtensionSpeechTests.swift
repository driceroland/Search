import AVFoundation
import XCTest
@testable import Search

/// What extensions read aloud with (chrome.tts, ExtensionShims). Nothing is
/// spoken here.
@available(macOS 15.4, *)
@MainActor
final class ExtensionSpeechTests: XCTestCase {
    /// Chrome's rate multiplies the usual pace; the synthesizer's doesn't.
    func testTheRateIsChromes() {
        XCTAssertEqual(ExtensionShims.pace(1), AVSpeechUtteranceDefaultSpeechRate)
        XCTAssertEqual(ExtensionShims.pace(1.5), 0.5833, accuracy: 0.001)
        XCTAssertEqual(ExtensionShims.pace(2), 0.6667, accuracy: 0.001)
        XCTAssertEqual(ExtensionShims.pace(0.75), 0.25, accuracy: 0.001)
        XCTAssertEqual(ExtensionShims.pace(10), AVSpeechUtteranceMaximumSpeechRate)
        XCTAssertEqual(ExtensionShims.pace(0.1), AVSpeechUtteranceMinimumSpeechRate)
        XCTAssertEqual(ExtensionShims.pace(.nan), AVSpeechUtteranceDefaultSpeechRate)
    }

    /// Each voice has a name of its own to be picked by.
    func testNoTwoVoicesShareANameAcrossLanguages() {
        let byName = Dictionary(grouping: ExtensionShims.voices(), by: \.name)
        for (name, voices) in byName {
            XCTAssertEqual(Set(voices.map(\.voice.language)).count, 1, name)
        }
    }
}
