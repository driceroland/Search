import Foundation
import XCTest
@testable import Search

/// chrome.privacy.network.webRTCIPHandlingPolicy: WebRTC kept to the proxy
/// is refused when set, since Search's relay carries none and calls are
/// kept working; the other policies are taken as before.
@available(macOS 15.4, *)
final class ExtensionWebRTCPolicyTests: XCTestCase {
    func testWebRTCKeptToTheProxyIsRefusedWhenSet() {
        let name = "privacy.network.webRTCIPHandlingPolicy"
        XCTAssertThrowsError(try ExtensionShims.checkWhenSet(name, "disable_non_proxied_udp")) { error in
            XCTAssertTrue(error.localizedDescription.contains("WebRTC"))
        }
        for kept in ["default", "default_public_interface_only", "default_public_and_private_interfaces"] {
            XCTAssertNoThrow(try ExtensionShims.checkWhenSet(name, kept), kept)
        }
        XCTAssertNoThrow(try ExtensionShims.checkWhenSet(name, nil), "cleared")
        XCTAssertNoThrow(try ExtensionShims.checkWhenSet("privacy.network.networkPredictionEnabled", "disable_non_proxied_udp"),
                         "only that setting")
    }
}
