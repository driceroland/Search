import XCTest

/// #2486: WebKit refuses a page's webkitSpeechRecognition at once
/// (service-not-allowed) in an app whose Info.plist has no
/// NSSpeechRecognitionUsageDescription, so Google's voice search sent its
/// mic button to a support page. build.sh writes the plist; the sentence
/// must stay in it.
final class SpeechUsageSentenceTests: XCTestCase {
    func testThePlistHasTheSpeechRecognitionSentence() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = try String(contentsOf: root.appendingPathComponent("build.sh"), encoding: .utf8)
        XCTAssertTrue(script.contains("<key>NSSpeechRecognitionUsageDescription</key>"))
        XCTAssertTrue(
            script.contains("<key>NSMicrophoneUsageDescription</key>"),
            "speech needs the microphone sentence too"
        )
    }
}
