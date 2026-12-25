import JavaScriptCore
import XCTest
@testable import Search

@MainActor
final class YouTubePlaybackTests: XCTestCase {
    private func context(host: String = "www.youtube.com") throws -> JSContext {
        let c = try XCTUnwrap(JSContext())
        c.exceptionHandler = { _, e in XCTFail(e?.toString() ?? "JS error") }
        c.evaluateScript("""
        const location = {hostname: '\(host)'};
        const document = {addEventListener(name, fn) { this[name] = fn; }};
        class DOMException extends Error { constructor(message, name) { super(message); this.name = name; } }
        class HTMLMediaElement {
          constructor() {
            this.paused = true;
            this.preload = 'auto';
            this.isConnected = true;
            this.src = this.currentSrc = 'blob:ad';
            this.listeners = {};
            this.calls = [];
          }
          play() { this.calls.push('play'); this.paused = false; return Promise.resolve(); }
          pause() { this.calls.push('pause'); this.paused = true; }
          addEventListener(name, fn) { this.listeners[name] = fn; }
          removeEventListener(name) { delete this.listeners[name]; }
          fire(name) { if (this.listeners[name]) this.listeners[name](); }
        }
        class HTMLVideoElement extends HTMLMediaElement {
          closest() { return this.ad; }
        }
        const v = new HTMLVideoElement();
        function endAd() {
          v.ad = true;
          document.playing({target:v});
          v.src = 'blob:content';
          v.readyState = 0;
        }
        """)
        c.evaluateScript(YouTubePlayback.script(hosts: YouTubeAds.hosts))
        return c
    }

    func testPlayWaitsForBothEventsInEitherOrder() throws {
        for first in ["seeked", "canplay"] {
            let c = try context()
            c.evaluateScript("""
            endAd();
            let done = false;
            Promise.all([v.play(), v.play()]).then(() => done = true);
            v.currentSrc = v.src;
            v.seeking = '\(first)' === 'canplay';
            v.readyState = v.seeking ? 4 : 1;
            v.fire('\(first)');
            """)
            XCTAssertEqual(c.evaluateScript("v.calls.length")?.toInt32(), 0)
            c.evaluateScript("v.readyState = 4; v.seeking = false; v.fire('seeked'); v.fire('canplay')")
            XCTAssertEqual(c.evaluateScript("v.calls.join()")?.toString(), "play")
            XCTAssertTrue(c.evaluateScript("done && !Object.keys(v.listeners).length")?.toBool() == true)
        }
    }

    func testNoLatePlaybackAfterPauseOrReplacement() throws {
        for action in ["v.pause()", "v.src='blob:other'; v.fire('loadstart')",
                       "v.srcObject={}; v.fire('emptied')", "v.error={}; v.fire('error')", "v.isConnected=false"] {
            let c = try context()
            c.evaluateScript("""
            endAd();
            let error;
            v.play().catch(e => error = e.name);
            \(action);
            v.currentSrc = v.src;
            v.readyState = 4;
            v.fire('canplay');
            """)
            XCTAssertEqual(c.evaluateScript("error")?.toString(), "AbortError", action)
            XCTAssertTrue(c.evaluateScript("!v.calls.includes('play') && !Object.keys(v.listeners).length")?.toBool() == true)
        }
    }

    func testOrdinaryPlayIsImmediate() throws {
        for setup in ["", "endAd(); v.src='blob:ad'", "endAd(); v.readyState=4",
                      "endAd(); v.preload='none'", "endAd(); v.preload='metadata'",
                      "endAd(); v.srcObject={}", "endAd(); v.src='https://example.com/v'"] {
            let c = try context()
            c.evaluateScript("\(setup); v.play()")
            XCTAssertEqual(c.evaluateScript("v.calls.join()")?.toString(), "play", setup)
        }
    }

    func testOnlyTheAdVideoUntilItPlaysAgain() throws {
        let c = try context()
        c.evaluateScript("""
        const play = v.play, pause = v.pause;
        endAd();
        const other = new HTMLVideoElement();
        """)
        XCTAssertTrue(c.evaluateScript("other.play === play && other.pause === pause && v.play !== play")?.toBool() == true)
        c.evaluateScript("v.ad = false; document.playing({target:v})")
        XCTAssertTrue(c.evaluateScript("v.play === play && v.pause === pause")?.toBool() == true)
        let outside = try context(host: "www.youtube.com.example.org")
        XCTAssertTrue(outside.evaluateScript("!document.playing")?.toBool() == true)
    }

    func testNativePlayRejectionReachesCaller() throws {
        let c = try context()
        c.evaluateScript("""
        HTMLMediaElement.prototype.play = () => Promise.reject(new DOMException('Denied', 'NotAllowedError'));
        endAd();
        let error;
        v.play().catch(e => error = e.name);
        v.currentSrc = v.src;
        v.readyState = 4;
        v.fire('canplay');
        """)
        XCTAssertEqual(c.evaluateScript("error")?.toString(), "NotAllowedError")
    }
}
