import WebKit
import XCTest
@testable import Search

/// A page lets a frame of another site sign in with a passkey only through
/// the frame's allow="publickey-credentials-get" (#1862). The page's own
/// markup is read, in Search's world; nothing is loaded from the network
/// (each frame has a srcdoc, which wins over its src).
@MainActor
final class PasskeyDelegationTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func allowed(_ frames: String, for origin: String) async throws -> Bool {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        web.loadHTMLString("<html><body>\(frames)</body></html>", baseURL: URL(string: "https://business.example/"))
        let deadline = Date().addingTimeInterval(10)
        while web.isLoading || web.url == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        let value = try await web.callAsyncJavaScript(Passkeys.delegationScript, arguments: ["origin": origin],
                                                      contentWorld: Web.world)
        return value as? Bool == true
    }

    func testOnlyAFrameThePageAllowed() async throws {
        let meta = "https://accounts.example"
        let allowedFrame = #"<iframe srcdoc="x" src="https://accounts.example/login" allow="publickey-credentials-get"></iframe>"#
        var result = try await allowed(allowedFrame, for: meta)
        XCTAssertTrue(result)
        result = try await allowed(allowedFrame, for: "https://other.example")
        XCTAssertFalse(result, "another site's frame isn't the one allowed")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/login"></iframe>"#, for: meta)
        XCTAssertFalse(result, "no allow attribute")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get 'none'"></iframe>"#, for: meta)
        XCTAssertFalse(result, "'none'")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get https://else.example"></iframe>"#, for: meta)
        XCTAssertFalse(result, "a list that doesn't name it")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="camera; publickey-credentials-get *"></iframe>"#, for: meta)
        XCTAssertTrue(result, "a list that allows everyone")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-create"></iframe>"#, for: meta)
        XCTAssertFalse(result, "making a passkey isn't signing in")
    }
}
