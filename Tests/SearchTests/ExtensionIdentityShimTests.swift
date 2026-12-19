import JavaScriptCore
import XCTest
@testable import Search

/// chrome.identity is there only for an extension that asks for it, as in
/// Chrome; Safari has none. A Safari app's extension whose code shares a
/// Chrome build's took the Chrome sign-in when it found chrome.identity, and
/// its server refused the chromiumapp.org address (idea 1520).
@available(macOS 15.4, *)
final class ExtensionIdentityShimTests: XCTestCase {
    /// The whole shim, as an extension's own page runs it, with `manifest`.
    private func page(_ manifest: [String: Any]) throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        let json = String(data: try JSONSerialization.data(withJSONObject: manifest), encoding: .utf8)!
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        chrome.runtime.id = "abcdefghijklmnopabcdefghijklmnop";
        chrome.runtime.getManifest = () => (\(json));
        """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    func testNoIdentityForOneThatNeverAsks() throws {
        let js = try page(["manifest_version": 3, "permissions": ["storage", "tabs"]])
        XCTAssertEqual(js.evaluateScript("typeof chrome.identity")?.toString(), "undefined")
    }

    func testIdentityForOneThatAsks() throws {
        let js = try page(["manifest_version": 3, "permissions": ["identity"]])
        XCTAssertEqual(js.evaluateScript("typeof chrome.identity.launchWebAuthFlow")?.toString(), "function")
        XCTAssertEqual(
            js.evaluateScript("chrome.identity.getRedirectURL('cb')")?.toString(),
            "https://abcdefghijklmnopabcdefghijklmnop.chromiumapp.org/cb"
        )
        XCTAssertEqual(js.evaluateScript("chrome.identity.AccountStatus.ANY")?.toString(), "ANY")
    }

    func testIdentityForOneThatMayAskLater() throws {
        let js = try page(["manifest_version": 3, "optional_permissions": ["identity"]])
        XCTAssertEqual(js.evaluateScript("typeof chrome.identity.getRedirectURL")?.toString(), "function")
    }

    func testOAuthCallbackUsesOnlyTheExtensionsOwnHTTPSOrigin() throws {
        let id = "abcdefghijklmnopabcdefghijklmnop"
        let host = id + ".chromiumapp.org"
        let valid = ["https://\(host)/callback?code=fixture", "https://\(host.uppercased()):443/#state"]
        let invalid = [
            "http://\(host)/",
            "https://\(host):444/",
            "https://fixture@\(host)/",
            "https://\(host).example.test/",
            "https://other.chromiumapp.org/",
            "https://\(host)./",
            "https://sub.\(host)/",
            "https://chromiumapp.org/",
            "https://example.test/\(host)",
        ]
        for address in valid {
            XCTAssertTrue(ExtensionAuth.callback(try XCTUnwrap(URL(string: address)), for: id), address)
        }
        for address in invalid {
            XCTAssertFalse(ExtensionAuth.callback(try XCTUnwrap(URL(string: address)), for: id), address)
        }
    }
}
