import AppKit
import WebKit
import XCTest
@testable import Search

/// The Return that picks a composed word (Zhuyin, Pinyin, Kana) never
/// reaches the page's own handlers: WebKit gives it as `key` "Enter" with
/// `isComposing` false and `keyCode` 229, which pages checking
/// `isComposing` alone took as "send" (idea 1562). Any other Return is the
/// page's. A page in a plain web view, off every screen.
@MainActor
final class CompositionReturnTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var holding: [AnyObject] = []

    func testComposingReturnStaysAwayFromThePage() async throws {
        let web = try await page()
        // The page counts what it hears, as Threads' box does: Return with
        // isComposing false is "send".
        _ = try await call(web, """
        window.sent = 0; window.ups = 0; window.keys = 0;
        document.getElementById('box').addEventListener('keydown', function (e) {
          window.keys++;
          if (e.key === 'Enter' && !e.isComposing) window.sent++;
        });
        document.getElementById('box').addEventListener('keyup', function (e) {
          if (e.key === 'Enter') window.ups++;
        });
        window.press = function (type, code, composing) {
          var e = new KeyboardEvent(type, { key: 'Enter', code: 'Enter', keyCode: code, which: code, bubbles: true, cancelable: true, isComposing: !!composing });
          document.getElementById('box').dispatchEvent(e);
          return e.defaultPrevented;
        };
        window.letter = function () {
          var e = new KeyboardEvent('keydown', { key: 'a', code: 'KeyA', keyCode: 65, which: 65, bubbles: true });
          document.getElementById('box').dispatchEvent(e);
        };
        return true;
        """)

        // The word's Return: the input method used it (keyCode 229).
        let prevented = try await call(web, "var p = press('keydown', 229); press('keyup', 13); return p;") as? Bool
        XCTAssertEqual(prevented, false, "Nothing is prevented: the input method has put the word in")
        var heard = try await call(web, "return [sent, ups, keys];") as? [Int]
        XCTAssertEqual(heard, [0, 0, 0], "Neither its keydown nor its keyup reaches the page")

        // Still composing, as Chrome says it: kept away too.
        _ = try await call(web, "press('keydown', 13, true); return true;")
        heard = try await call(web, "return [sent, ups, keys];") as? [Int]
        XCTAssertEqual(heard, [0, 0, 0])

        // A plain Return after it is the page's: it sends.
        _ = try await call(web, "letter(); press('keydown', 13); press('keyup', 13); return true;")
        heard = try await call(web, "return [sent, ups, keys];") as? [Int]
        XCTAssertEqual(heard, [1, 1, 2], "A Return of the page's own is heard, keyup and all")
    }

    private func page() async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: CompositionReturn.script,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false,
                in: Web.world
            )
        )
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let loaded = Loaded()
        holding += [loaded, web]
        web.navigationDelegate = loaded
        web.loadHTMLString(
            "<!doctype html><meta charset=utf-8><body><div id=box contenteditable></div></body>",
            baseURL: URL(string: "https://threads.example.test/")
        )
        try await loaded.wait()
        return web
    }

    private func call(_ web: WKWebView, _ body: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false

        func wait() async throws {
            if done {
                return
            }
            try await withCheckedThrowingContinuation { self.continuation = $0 }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            done = true
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
