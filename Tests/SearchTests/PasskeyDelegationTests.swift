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

    private func page(_ frames: String) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        web.loadHTMLString("<html><body>\(frames)</body></html>", baseURL: URL(string: "https://business.example/"))
        let deadline = Date().addingTimeInterval(10)
        while web.isLoading || web.url == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        return web
    }

    private func allowed(_ frames: String, for origin: String, index: Int = 0) async throws -> Bool {
        let web = try await page(frames)
        let value = try await web.callAsyncJavaScript(
            Passkeys.delegationScript,
            arguments: ["origin": origin, "index": index],
            contentWorld: Web.world
        )
        return value as? Bool == true
    }

    /// Only the very iframe that asked counts: not a frame of the same site
    /// beside it that was allowed.
    func testTheFrameThatAskedNotItsNeighbour() async throws {
        let meta = "https://accounts.example"
        let frames = #"<iframe srcdoc="x" src="https://accounts.example/a"></iframe>"#
            + #"<iframe srcdoc="x" src="https://accounts.example/b" allow="publickey-credentials-get"></iframe>"#
        var result = try await allowed(frames, for: meta, index: 0)
        XCTAssertFalse(result, "its neighbour was allowed, not it")
        result = try await allowed(frames, for: meta, index: 1)
        XCTAssertTrue(result)
        result = try await allowed(frames, for: meta, index: 5)
        XCTAssertFalse(result, "no such frame")
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get https://ACCOUNTS.example/"></iframe>"#,
            for: meta
        )
        XCTAssertTrue(result, "an origin in the list is read as an address")
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get 'SRC'"></iframe>"#,
            for: meta
        )
        XCTAssertTrue(result, "'src' in any case")
    }

    /// The frame's own place: the page's frames only, never the page itself
    /// nor a frame inside a frame.
    func testOnlyTheFramesOfThePageItself() async throws {
        let web =
            try await page(#"<iframe srcdoc="a"></iframe><iframe srcdoc="<iframe srcdoc='c'></iframe>"></iframe>"#)
        let deadline = Date().addingTimeInterval(10)
        func place(_ path: String) async throws -> Int? {
            let value = try await web.callAsyncJavaScript(
                "const w = \(path); if (!w || !w.document || !w.document.body) return null; return w.Function(body)();",
                arguments: ["body": Passkeys.frameIndexScript],
                contentWorld: Web.world
            )
            return (value as? NSNumber)?.intValue
        }
        var nested: Int?
        while nested == nil, Date() < deadline {
            nested = try await place("window.frames[1] && window.frames[1].frames[0]")
            if nested == nil {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        XCTAssertEqual(nested, -1, "a frame inside a frame")
        let page = try await place("window")
        XCTAssertEqual(page, -1, "the page itself")
        let first = try await place("window.frames[0]")
        XCTAssertEqual(first, 0)
        let second = try await place("window.frames[1]")
        XCTAssertEqual(second, 1)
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
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get 'none'"></iframe>"#,
            for: meta
        )
        XCTAssertFalse(result, "'none'")
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get https://else.example"></iframe>"#,
            for: meta
        )
        XCTAssertFalse(result, "a list that doesn't name it")
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="camera; publickey-credentials-get *"></iframe>"#,
            for: meta
        )
        XCTAssertTrue(result, "a list that allows everyone")
        result = try await allowed(
            #"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-create"></iframe>"#,
            for: meta
        )
        XCTAssertFalse(result, "making a passkey isn't signing in")
    }
}
