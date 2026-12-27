import JavaScriptCore
import XCTest
@testable import Search

/// An extension that opens its port again the moment it closes doesn't go
/// round as fast as the Mac can when its worker can't start (#2825).
@available(macOS 15.4, *)
final class ExtensionPortHurryTests: XCTestCase {
    /// The whole shim, in a page (or a website, `content`), with React
    /// Developer Tools' own way of keeping a port, and a clock to turn.
    private func page(content: Bool) throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + (try String(contentsOf: fixture, encoding: .utf8)))
        js.evaluateScript("const fixture = recoveryFixture(\(content)); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        js.evaluateScript("""
            fixture.timers.length = 0;
            const native = fixture.nativePorts;
            const heard = []; let current = null, gone = 0;
            const connectPort = () => {
              const port = chrome.runtime.connect({ name: 'proxy' });
              current = port;
              port.onMessage.addListener((m) => heard.push(m));
              port.onDisconnect.addListener(() => { gone++; if (gone < 5000) connectPort(); });
            };
            const keyOf = (p) => p.connectName.split('\\u2060search-port:')[1];
            let spoken = 0;
            const say = (p, m) => {
              const keyed = { __searchKey: keyOf(p), message: m };
              // Between the extension's own ends, numbered too.
              p.onMessage.fire(\(content) ? keyed : { __searchPort: ['worker', ++spoken], message: keyed });
            };
            // WebKit closes every port that opened and is still open.
            let closed = 0;
            const closeAll = () => { for (let n = 0; closed < native.length && n < 2000; n++) native[closed++].nativeDisconnect.fire(); };
            const turn = (ms, each) => {
              for (const end = fixture.now + ms; fixture.now < end;) {
                fixture.now += 50;
                for (const t of fixture.timers.splice(0)) {
                  t.at ??= fixture.now - 50 + (t.delay || 0);
                  if (t.at <= fixture.now) t.callback(); else fixture.timers.push(t);
                }
                each && each();
              }
            };
            """)
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func int(_ js: JSContext, _ what: String) -> Int { Int(js.evaluateScript(what)?.toInt32() ?? -1) }

    func testAPortOpenedAgainTheMomentItClosesSlowsDown() throws {
        for content in [true, false] {
            let js = try page(content: content)
            js.evaluateScript("connectPort(); closeAll(); turn(60000, closeAll);")
            XCTAssertNil(js.exception?.toString())
            let opened = int(js, "native.length")
            // Five at once, then 0.25, 0.5, 1, 2, 4, 8, 15, 15 s apart.
            XCTAssertGreaterThan(opened, 8, "It is still tried")
            XCTAssertLessThan(opened, 20, "content: \(content)")
        }
    }

    func testAWorkerThatComesBackGetsWhatWasPostedMeanwhile() throws {
        for content in [true, false] {
            let js = try page(content: content)
            js.evaluateScript("connectPort(); closeAll();")
            XCTAssertEqual(int(js, "native.length"), 5)
            js.evaluateScript("current.postMessage('hello'); turn(300);")
            XCTAssertEqual(int(js, "native.length"), 6)
            XCTAssertEqual(int(js, "native[5].posts.length"), 1, "Posted before it opened, sent once it has")
            js.evaluateScript("say(native[5], 'hi');")
            XCTAssertEqual(js.evaluateScript("heard.join()")?.toString(), "hi")
            // Heard from: closed later, the next opens at once.
            js.evaluateScript("turn(5000); closed = 5; closeAll();")
            XCTAssertEqual(int(js, "native.length"), 11, "One, and the five spared again")
            XCTAssertNil(js.exception?.toString())
        }
    }

    func testPortsUsedOnceEachNeverWait() throws {
        let js = try page(content: true)
        // Closed by the extension, as fast as it likes; and by the worker,
        // one now and then, each without an answer.
        js.evaluateScript("for (let i = 0; i < 2000; i++) { const p = chrome.runtime.connect(); p.postMessage(i); p.disconnect(); } closed = native.length;")
        XCTAssertEqual(int(js, "native.length"), 2000)
        js.evaluateScript("""
            for (let i = 0; i < 50; i++) { chrome.runtime.connect().postMessage(i); closeAll(); turn(2000); }
            """)
        XCTAssertEqual(int(js, "native.length"), 2050)
        XCTAssertNil(js.exception?.toString())
    }

    func testAPortAskedForWithoutEndOpensAFewOnly() throws {
        let js = try page(content: true)
        // A timer that asks 20 times a second whatever happens.
        js.evaluateScript("turn(60000, () => { chrome.runtime.connect(); closeAll(); });")
        XCTAssertNil(js.exception?.toString())
        XCTAssertLessThan(int(js, "native.length"), 700)
        // One given up while it waits never opens.
        let other = try page(content: true)
        other.evaluateScript("connectPort(); closeAll(); const before = native.length; current.disconnect(); turn(60000, closeAll);")
        XCTAssertEqual(int(other, "native.length - before"), 0)
    }

    func testWhatWaitsGoesInOrderAsItWasPostedOrNotAtAll() throws {
        let js = try page(content: true)
        js.evaluateScript("""
            connectPort(); closeAll();
            const m = { n: 0 };
            for (; m.n < 1000; m.n++) current.postMessage(m);
            m.n = 'changed';
            turn(300);
            const sent = native[5].posts.map((p) => p.message.n);
            const keys = new Set(native.map(keyOf)), whose = native[5].posts.every((p) => p.__searchKey === keyOf(native[5]));
            """)
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("sent.length === 1000 && sent.every((n, i) => n === i)")?.toBool(), true)
        XCTAssertEqual(js.evaluateScript("keys.size === native.length && whose")?.toBool(), true, "A key of its own for each port")
        // One more than is kept: the port closes, and nothing of it is sent.
        let over = try page(content: true)
        over.evaluateScript("connectPort(); closeAll(); for (let i = 0; i <= 1000; i++) current.postMessage(i); const before = gone; turn(300);")
        XCTAssertNil(over.exception?.toString())
        XCTAssertEqual(int(over, "gone - before"), 1)
        XCTAssertEqual(int(over, "native.slice(5).reduce((n, p) => n + p.posts.length, 0)"), 0)
        let bad = try page(content: true)
        bad.evaluateScript("connectPort(); closeAll(); const ring = {}; ring.ring = ring; let threw = false; try { current.postMessage(ring); } catch (e) { threw = true; }")
        XCTAssertEqual(bad.evaluateScript("threw")?.toBool(), true)
    }

    func testAPortForEachRequestIsNeverHeldUpForLong() throws {
        let js = try page(content: true)
        // Forty at a time, each answered then closed by the worker.
        js.evaluateScript("""
            let asked = 0, slowest = 0;
            const answer = () => { for (; closed < native.length; closed++) { say(native[closed], 'ok'); native[closed].nativeDisconnect.fire(); } };
            for (let round = 0; round < 40; round++) {
              for (let i = 0; i < 40; i++) {
                const at = fixture.now, p = chrome.runtime.connect(); p.postMessage(i);
                p.onMessage.addListener(() => { asked++; slowest = Math.max(slowest, fixture.now - at); });
              }
              turn(400, answer);
            }
            """)
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(int(js, "asked"), 1600)
        XCTAssertLessThanOrEqual(int(js, "slowest"), 400)
    }

    func testAPortSaidSomethingOnThenGivenUpWhileItWaitsStillSaysIt() throws {
        for content in [true, false] {
            let js = try page(content: content)
            js.evaluateScript("connectPort(); closeAll(); const p = chrome.runtime.connect(); p.postMessage('last'); p.disconnect(); current.disconnect(); turn(300);")
            XCTAssertNil(js.exception?.toString())
            XCTAssertEqual(int(js, "native.length"), 6, "The silent one never opened")
            XCTAssertTrue(js.evaluateScript("JSON.stringify(native[5].posts)")?.toString().contains("last") == true)
            XCTAssertEqual(js.evaluateScript("let threw = false; try { p.postMessage(1); } catch (e) { threw = true; } threw")?.toBool(), true)
        }
    }

    /// One of the extension's own pages hears its worker close a port as a
    /// goodbye in words, not from WebKit (#2858): it slows down all the same.
    func testAnOwnPagesPortClosedInWordsSlowsDownToo() throws {
        let js = try page(content: false)
        js.evaluateScript("""
            const goodbye = () => { for (let n = 0; closed < native.length && n < 2000; n++) {
              const p = native[closed++]; p.onMessage.fire({ __searchPort: ['w' + closed, 1], message: { __searchKey: keyOf(p), __searchBye: true } });
            } };
            connectPort(); goodbye(); turn(60000, goodbye);
            """)
        XCTAssertNil(js.exception?.toString())
        XCTAssertGreaterThan(int(js, "native.length"), 8)
        XCTAssertLessThan(int(js, "native.length"), 20)
    }
}
