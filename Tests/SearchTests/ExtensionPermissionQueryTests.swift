import WebKit
import XCTest
@testable import Search

/// navigator.permissions.query from an extension's own page hears what was
/// answered for the extension, not "prompt" for ever (#2122).
@MainActor
final class ExtensionPermissionQueryTests: XCTestCase {
    func testAnExtensionHearsWhatWasAnsweredForIt() throws {
        let name = "ExtensionPermissionQueryTests.\(UUID().uuidString)"
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let id = "jkmiddddcigicjdkjnpbjmjbojfjibmk"
        func asked(
            _ permission: String,
            scheme: String = "chrome-extension",
            host: String = id,
            persistent: Bool = true
        ) -> WKPermissionDecision {
            Browser.extensionPermission(
                permission,
                scheme: scheme,
                host: host,
                persistent: persistent,
                settings: settings
            )
        }
        XCTAssertEqual(asked("microphone"), .prompt, "nothing answered yet")
        CaptureChoices.set(true, for: .microphone, origin: "chrome-extension://\(id)", in: settings)
        XCTAssertEqual(asked("microphone"), .grant)
        XCTAssertEqual(
            asked("microphone", scheme: "Chrome-Extension", host: id.uppercased()),
            .grant,
            "as askedForCapture keeps it, lowercased"
        )
        XCTAssertEqual(asked("camera"), .prompt, "the camera wasn't answered")
        XCTAssertEqual(asked("microphone", persistent: false), .prompt, "a private window's page")
        XCTAssertEqual(asked("geolocation"), .prompt, "any other permission")
        XCTAssertEqual(asked("microphone", host: "otherextensionidaaaaaaaaaaaaaaaa"), .prompt, "another extension")
        XCTAssertEqual(asked("microphone", scheme: "https", host: id), .prompt, "never a website")
        CaptureChoices.set(false, for: .camera, origin: "chrome-extension://\(id)", in: settings)
        XCTAssertEqual(asked("camera"), .deny)
    }
}
