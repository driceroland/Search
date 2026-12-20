import AppKit
import Foundation
import WebKit
import XCTest
@testable import Search

/// Which frames Forms.script takes up (idea 1655): a frame of the page's own
/// origin, every frame up to the page of it too, and none other — a
/// captcha's frames on a sign-in page (reCAPTCHA on my.airdroid.com) are
/// left alone, and asked about without touching the page above them. Served
/// from a scheme of the test's own, two hosts for two origins; no network,
/// no keychain, no window.
@MainActor
final class FormFrameTests: XCTestCase {
    private var holding: [NSObject] = []

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        holding = []
        try await super.tearDown()
    }

    func testOnlyFramesOfThePagesOwnOriginTakeTheFormsScript() async throws {
        let (heard, reached) = try await frames(pages: [
            "/": "<!doctype html><title>page</title><input type=password>"
                + "<iframe src='fr1655://site-a/same'></iframe>"
                + "<iframe src='fr1655://site-b/other'></iframe>",
            "/same": "<!doctype html><input type=password><iframe src='fr1655://site-a/nested'></iframe>",
            "/nested": "<!doctype html><input type=password>",
            "/other": "<!doctype html><input type=password><iframe src='fr1655://site-a/back'></iframe>",
            "/back": "<!doctype html><input type=password>",
        ], expect: 5)
        XCTAssertEqual(heard["fr1655://site-a/"], true, "\(heard)")
        XCTAssertEqual(heard["fr1655://site-a/same"], true, "\(heard)")
        XCTAssertEqual(heard["fr1655://site-a/nested"], true, "\(heard)")
        // Another site's frame — a captcha's — is never taken up…
        XCTAssertEqual(heard["fr1655://site-b/other"], false, "\(heard)")
        // …nor one of the page's own origin inside it.
        XCTAssertEqual(heard["fr1655://site-a/back"], false, "\(heard)")
        // …and asked about without reaching for the page above it: WebKit
        // writes "Blocked a frame with origin …" in the page's console for
        // another site's frameElement, and the captcha's frames looked
        // broken there (idea 1655).
        XCTAssertEqual(reached["fr1655://site-b/other"], 0, "\(reached)")
        XCTAssertEqual(reached["fr1655://site-a/back"], 0, "\(reached)")
    }

    /// Each frame's address, whether the forms script took it up, and how
    /// many times it read frameElement, as told by scripts around it in
    /// Search's world.
    private func frames(pages: [String: String], expect: Int) async throws -> ([String: Bool], [String: Int]) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let served = Served(pages: pages)
        configuration.setURLSchemeHandler(served, forURLScheme: "fr1655")
        let told = Told(expect: expect)
        let controller = configuration.userContentController
        controller.add(Quiet(), contentWorld: Web.world, name: FormRelay.name)
        controller.add(told, contentWorld: Web.world, name: "fr1655")
        controller.addUserScript(WKUserScript(source: """
        (function () {
          var own = Object.getOwnPropertyDescriptor(window, 'frameElement')
            || Object.getOwnPropertyDescriptor(Window.prototype, 'frameElement');
          window.__reached = 0;
          Object.defineProperty(window, 'frameElement', { configurable: true,
            get: function () { window.__reached++; return own.get.call(window); } });
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Web.world))
        controller.addUserScript(WKUserScript(
            source: FormRelay.script,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false,
            in: Web.world
        ))
        controller.addUserScript(WKUserScript(source: """
        webkit.messageHandlers.fr1655.postMessage({ at: location.href, forms: !!window.__officeForms, reached: window.__reached });
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        holding += [served, told, web]
        web.load(URLRequest(url: URL(string: "fr1655://site-a/")!))
        return try await told.wait()
    }

    private final class Served: NSObject, WKURLSchemeHandler {
        let pages: [String: String]
        init(pages: [String: String]) {
            self.pages = pages
        }

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            let url = task.request.url!
            let path = url.path.isEmpty ? "/" : url.path
            let body = Data((pages[path] ?? "").utf8)
            task.didReceive(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8"]
            )!)
            task.didReceive(body)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    }

    private final class Quiet: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    private final class Told: NSObject, WKScriptMessageHandler {
        private let expect: Int
        private var heard: [String: Bool] = [:]
        private var reached: [String: Int] = [:]
        private var continuation: CheckedContinuation<([String: Bool], [String: Int]), Error>?
        init(expect: Int) {
            self.expect = expect
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let at = body["at"] as? String else {
                return
            }
            heard[at] = body["forms"] as? Bool ?? false
            reached[at] = body["reached"] as? Int ?? -1
            if heard.count >= expect {
                continuation?.resume(returning: (heard, reached))
                continuation = nil
            }
        }

        func wait() async throws -> ([String: Bool], [String: Int]) {
            if heard.count >= expect {
                return (heard, reached)
            }
            let timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, let waiting = self.continuation else {
                    return
                }
                self.continuation = nil
                waiting.resume(returning: (self.heard, self.reached))
            }
            defer { timeout.cancel() }
            return try await withCheckedThrowingContinuation { self.continuation = $0 }
        }
    }
}
