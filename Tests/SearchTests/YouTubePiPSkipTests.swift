import JavaScriptCore
import XCTest
@testable import Search

final class YouTubePiPSkipTests: XCTestCase {
    private let hosts = ["www.youtube.com"]

    private func context() throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, error in XCTFail(error?.toString() ?? "JavaScript error") }
        context.evaluateScript("""
        var window = this;
        var location = { hostname: 'www.youtube.com' };
        var ad = true, disabled = false, laidOut = true, occupied = false;
        var visibility = 'visible', opacity = '1';
        var key = null, label = '⌃⌥9', listener = null, timeout = null;
        var player = { querySelectorAll: function () { return [button]; } };
        var button = {
          parentElement: player,
          closest: function () { return disabled ? this : null; },
          getBoundingClientRect: function () { return { width: laidOut ? 80 : 0, height: 30 }; },
          get accessKeyLabel() { return label; },
          getAttribute: function () { return key; },
          setAttribute: function (_, value) { key = value; },
          removeAttribute: function () { key = null; },
          addEventListener: function (_, callback) { listener = callback; },
          removeEventListener: function () { listener = null; }
        };
        var floated = true;
        var video = {
          closest: function () { return ad ? player : null; }
        };
        var document = {
          querySelector: function (selector) {
            if (selector === 'video[data-office-float]') return floated ? video : null;
            return occupied || key === '9' ? button : null;
          }
        };
        function getComputedStyle() { return { visibility: visibility, opacity: opacity, pointerEvents: 'auto' }; }
        function setTimeout(callback) { timeout = callback; return 1; }
        function clearTimeout() { timeout = null; }
        """)
        return context
    }

    func testFloatingWindowOffersOnlyTheFloatedPlayersEnabledSkipButton() throws {
        let context = try context()
        let available = YouTubePiPSkip.floating(hosts: hosts)
        let arm = YouTubePiPSkip.floating(hosts: hosts, arm: true)
        context.evaluateScript("visibility = 'hidden'") // Float's own stylesheet
        XCTAssertTrue(context.evaluateScript(available).toBool())
        XCTAssertTrue(context.evaluateScript("key === null").toBool())
        for condition in [
            "ad = false",
            "disabled = true",
            "laidOut = false",
            "opacity = '0'",
            "floated = false",
            "occupied = true",
            "location.hostname = 'accounts.youtube.com'",
        ] {
            context
                .evaluateScript(
                    "ad = true; disabled = false; laidOut = true; opacity = '1'; floated = true; occupied = false; " +
                        condition
                )
            XCTAssertFalse(context.evaluateScript(arm).toBool(), condition)
        }
        XCTAssertTrue(context.evaluateScript("key === null").toBool())
    }

    func testAccessKeyIsTemporaryAndOnlyTrustedActivationClearsItEarly() throws {
        let context = try context()
        let arm = YouTubePiPSkip.floating(hosts: hosts, arm: true)
        context.evaluateScript("key = 'x'")
        XCTAssertEqual(context.evaluateScript(arm).toString(), "control-option")
        context.evaluateScript("listener({isTrusted: false})")
        XCTAssertEqual(context.evaluateScript("key").toString(), YouTubePiPSkip.accessKey)
        context.evaluateScript("listener({isTrusted: true})")
        XCTAssertTrue(context.evaluateScript("key === 'x' && listener === null && timeout === null").toBool())
        context.evaluateScript("key = null; label = '⌃9'")
        XCTAssertEqual(context.evaluateScript(arm).toString(), "control")
        context.evaluateScript("timeout()")
        XCTAssertTrue(context.evaluateScript("key === null && listener === null").toBool())
    }

    func testUnrecognizedAccessKeyModifiersLeaveTheButtonAlone() throws {
        let context = try context()
        context.evaluateScript("label = ''; key = 'x'")
        XCTAssertFalse(context.evaluateScript(YouTubePiPSkip.floating(hosts: hosts, arm: true)).toBool())
        XCTAssertTrue(context.evaluateScript("key === 'x' && listener === null && timeout === null").toBool())
    }
}
