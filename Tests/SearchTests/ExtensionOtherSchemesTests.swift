import JavaScriptCore
import XCTest
@testable import Search

/// permissions.request naming ftp:, ws: or wss: beside every website, as
/// Proton VPN's first step does: WebKit throws such a request away whole.
@available(macOS 15.4, *)
final class ExtensionOtherSchemesTests: XCTestCase {
    /// The shim in a page, over a WebKit that refuses what the real one
    /// does and keeps what it was asked in `asked`.
    private func page(hosts: [String]) throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let js = try XCTUnwrap(JSContext())
        let manifest: [String: Any] = ["manifest_version": 3, "permissions": ["proxy", "storage"], "host_permissions": hosts]
        let json = String(data: try JSONSerialization.data(withJSONObject: manifest), encoding: .utf8)!
        js.evaluateScript("const console = { log() {}, error() {} };\n" + (try String(contentsOf: fixture, encoding: .utf8)))
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        chrome.runtime.id = "abcdefghijklmnopabcdefghijklmnop";
        chrome.runtime.getManifest = () => (\(json));
        globalThis.asked = [];
        const webkit = (name) => ({ permissions = [], origins = [] }) => {
          asked.push([name, permissions, origins]);
          return origins.some((o) => /^(ftp|wss?):/.test(o))
            ? Promise.reject(new Error("The 'origins' value is invalid")) : Promise.resolve(true);
        };
        chrome.permissions = { contains: webkit("contains"), request: webkit("request"),
          getAll: () => Promise.resolve({ permissions: [], origins: [] }), remove: webkit("remove") };
        """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    /// The answer of `call`, or what it failed with.
    private func answer(_ js: JSContext, _ call: String) -> String? {
        js.evaluateScript("globalThis.said = 'nothing'; asked.length = 0; \(call).then((v) => { said = String(v); }, (e) => { said = 'error: ' + e.message; });")
        return js.evaluateScript("said")?.toString()
    }

    func testProtonVPNsFirstStepIsAskedWithoutThem() throws {
        let js = try page(hosts: ["https://*/", "http://*/", "ftp://*/", "wss://*/", "ws://*/"])
        let sites = "['https://account.proton.me/*', 'ftp://*/*', 'ws://*/*', 'WSS://*/*']"
        XCTAssertEqual(answer(js, "chrome.permissions.request({ permissions: ['proxy'], origins: \(sites) })"), "true")
        XCTAssertEqual(js.evaluateScript("JSON.stringify(asked)")?.toString(),
                       #"[["request",[],["https://account.proton.me/*"]]]"#)
        XCTAssertEqual(answer(js, "chrome.permissions.contains({ origins: \(sites) })"), "true")
        XCTAssertEqual(js.evaluateScript("JSON.stringify(asked)")?.toString(),
                       #"[["contains",[],["https://account.proton.me/*"]]]"#)
    }

    /// One the manifest never names is refused, and WebKit isn't asked for
    /// the rest of it either.
    func testASchemeTheManifestNeverNamesIsRefused() throws {
        let js = try page(hosts: ["https://*/", "wss://*/"])
        XCTAssertEqual(answer(js, "chrome.permissions.request({ origins: ['https://example.com/*', 'ftp://*/*'] })"), "false")
        XCTAssertEqual(answer(js, "chrome.permissions.contains({ origins: ['ws://*/*'] })"), "false")
        XCTAssertEqual(js.evaluateScript("asked.length")?.toInt32(), 0)
        XCTAssertEqual(answer(js, "chrome.permissions.request({ origins: ['wss://*/*'] })"), "true")
        XCTAssertEqual(js.evaluateScript("asked.length")?.toInt32(), 0)
    }
}
