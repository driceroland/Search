import WebKit
import XCTest
@testable import Search

/// Request blocking (ExtensionRequestBlocking.swift): what a
/// load costs with the switch off, and what is done with each answer of the
/// extension's. The rest needs a page and its inspector:
/// Tests/extension_blocking_off.py, extension_blocking_lifecycle.py.
@available(macOS 15.4, *)
@MainActor
final class ExtensionRequestBlockingTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    /// Off, a load goes on within the call: the address isn't read, the view
    /// is given nothing, no inspector is asked for.
    func testOffALoadGoesOnAtOnceAndNothingIsMade() throws {
        XCTAssertEqual(ExtensionRequestBlocking.state(of: nil)["on"] as? Bool, false, "no profile here has the switch on")
        let tab = Tab()
        defer { tab.close() }
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        let before = ExtensionRequestBlocking.tally
        var read = 0, loaded = 0
        func address() -> URL? {
            read += 1
            return URL(string: "https://example.com/")
        }
        ExtensionRequestBlocking.prepare(tab, view: page, url: address()) { loaded += 1 }
        XCTAssertEqual(loaded, 1, "within the call, not a turn of the run loop later")
        XCTAssertEqual(read, 0, "the address isn't even read")
        XCTAssertNil(ExtensionRequestBlocking.bridge(of: page))
        let after = ExtensionRequestBlocking.tally
        XCTAssertTrue(after == before, "nothing armed, connected or asked")
        let state = ExtensionRequestBlocking.state(of: page)
        XCTAssertEqual(state["live"] as? Int, 0)
        XCTAssertEqual(state["bridge"] as? Bool, false)
        XCTAssertNotEqual(state["inspectorConnected"] as? Bool, true, "the page's Web Inspector is not connected")
        // Letting go of a view that was never held is nothing too.
        ExtensionRequestBlocking.release(page)
        ExtensionRequestBlocking.release(nil)
    }

    /// Off, a navigation WebKit asks about is answered within the call:
    /// the one place a page's load waits while the switch is on for it and
    /// its process has ended (Browser's decidePolicyFor).
    func testOffANavigationIsAnsweredAtOnce() throws {
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        let before = ExtensionRequestBlocking.tally
        var answered = 0
        ExtensionRequestBlocking.revive(page, url: URL(string: "https://example.com/")) { answered += 1 }
        XCTAssertEqual(answered, 1, "within the call, not a turn of the run loop later")
        XCTAssertNil(ExtensionRequestBlocking.bridge(of: page))
        XCTAssertTrue(ExtensionRequestBlocking.tally == before, "nothing armed, connected or asked")
        XCTAssertNotEqual(ExtensionRequestBlocking.state(of: page)["inspectorConnected"] as? Bool, true)
    }

    func testAnswers() throws {
        let own = try XCTUnwrap(URL(string: "webkit-extension://0123abcd/"))
        let url = try XCTUnwrap(URL(string: "https://a.test/file.js?track=1&keep=2"))
        func verdict(_ decision: [String: Any], method: String = "GET") -> [String: Any]? {
            ExtensionRequestBlocking.verdict(decision, for: url, method: method, own: own)
        }
        XCTAssertEqual(verdict(["cancel": true])?["cancel"] as? Bool, true)
        XCTAssertEqual(verdict(["cancel": true, "redirect": "https://a.test/file.js?keep=2"])?["cancel"] as? Bool, true, "cancel first")
        XCTAssertNil(verdict([:]), "no word: sent as it is")
        XCTAssertNil(verdict(["cancel": false]))
        XCTAssertNil(verdict(["cancel": "true"]), "only true itself cancels")
        // A parameter taken off: the same request, without it.
        let cleaned = verdict(["redirect": "https://a.test/file.js?keep=2"])
        XCTAssertEqual(cleaned?["url"] as? String, "https://a.test/file.js?keep=2")
        XCTAssertNil(cleaned?["cancel"])
        XCTAssertNil(verdict(["redirect": "https://a.test/file.js?keep=2"], method: "POST"), "a body isn't replayed")
        // Its own stand-in for a request it blocks: blocked, not served.
        let standIn = verdict(["redirect": "webkit-extension://0123abcd/web_accessible_resources/noop.js?secret=x"])
        XCTAssertEqual(standIn?["cancel"] as? Bool, true)
        XCTAssertNil(standIn?["url"])
        // Anywhere else: the request is not sent there, and goes as it was.
        for elsewhere in ["https://b.test/file.js", "http://a.test/file.js?keep=2", "webkit-extension://another/noop.js",
                          "data:text/javascript,1", "file:///etc/hosts", "not an address", ""] {
            XCTAssertNil(verdict(["redirect": elsewhere]), elsewhere)
        }
        XCTAssertNil(verdict(["redirect": 7]))
    }

    func testQueryRewriteKeepsRequestIdentity() throws {
        let source = try XCTUnwrap(URL(string: "https://a.test/file?first=1&second=2"))
        func rewritten(_ target: String, method: String = "GET") -> String? {
            URL(string: target).flatMap { ExtensionRequestBlocking.queryRewrite(from: source, to: $0, method: method) }?.absoluteString
        }
        let cleaned = "https://a.test/file?second=2"
        XCTAssertEqual(rewritten(cleaned), cleaned)
        XCTAssertEqual(rewritten("https://a.test/file", method: "HEAD"), "https://a.test/file")
        XCTAssertNil(rewritten(cleaned, method: "POST"))
        for target in [source.absoluteString, "http://a.test/file", "https://b.test/file",
                       "https://a.test:8443/file", "https://a.test/other", "https://a.test/file#fragment",
                       "https://user:pass@a.test/file", "https://a.test/%66ile"] {
            XCTAssertNil(rewritten(target), target)
        }
        // Addresses two readers could take differently. Whatever is made of
        // one, what goes out is the request's own address with a new query:
        // nothing else the extension wrote is in it.
        for odd in ["https://a.test\\@b.test/file?second=2", "https://a.test\t.b.test/file?second=2", "https://@a.test/file?second=2",
                    "https://a.test:/file?second=2", "https://a.test./file?second=2", "https://A.TEST/file?second=2",
                    "https://a.test:443/file?second=2", "https://b.test#@a.test/file?second=2", "https://a.test/file?second=2#@b.test"] {
            if let sent = rewritten(odd) { XCTAssertTrue(sent.hasPrefix("https://a.test/file?"), "\(odd) → \(sent)") }
        }
    }

    func testAddressWithoutItsNameAndPassword() throws {
        func bare(_ address: String) throws -> String { ExtensionRequestBlocking.bare(try XCTUnwrap(URL(string: address))).absoluteString }
        XCTAssertEqual(try bare("https://a.test/file?x=1#y"), "https://a.test/file?x=1#y", "untouched without them")
        XCTAssertEqual(try bare("https://user:pass@a.test:8443/file?x=1#y"), "https://a.test:8443/file?x=1#y")
        XCTAssertEqual(try bare("https://user@a.test/"), "https://a.test/")
        XCTAssertEqual(try bare("https://:pass@a.test/"), "https://a.test/")
    }

    func testSharedProcessConfigurationRequiresExplicitOptIn() throws {
        XCTAssertTrue(ExtensionRequestBlocking.canShareProcess, "macOS 15.4+ exposes local inspector configuration")
        let page = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        let config = ExtensionRequestBlocking.inspectorConfiguration(for: page)
        XCTAssertEqual(NSStringFromClass(type(of: config)), "_WKInspectorConfiguration")
        let selector = NSSelectorFromString("processPool")
        XCTAssertTrue(config.responds(to: selector))
        let pool = (config as AnyObject).perform(selector)?.takeUnretainedValue()
        XCTAssertNil(pool, "real Web Inspector never receives the shared blocking pool")
    }
}
