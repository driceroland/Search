import Foundation
import XCTest
@testable import Search

/// A PAC script as Search runs it (ExtensionPAC.swift): apart from Search,
/// with the helpers PAC expects, and stopped by the clock.
final class ExtensionPACTests: XCTestCase {
    /// What Tailchrome sets while its helper's sign-in is still to come:
    /// everything to a port nothing listens on, but its probe to the helper.
    static let tailchrome = #"""
    function FindProxyForURL(url, host) {
      if (host === "tailchrome-proxy-auth.invalid") return "PROXY 127.0.0.1:62351";
      host = host.toLowerCase().replace(/\.$/, "");
      if (host.charAt(0) === "[" && host.charAt(host.length - 1) === "]") host = host.slice(1, -1);
      var proxy = "PROXY 127.0.0.1:1";
      var isIPv4 = /^\d{1,3}(?:\.\d{1,3}){3}$/.test(host);
      if (dnsDomainIs(host, ".tail0000.ts.net") || host === "tail0000.ts.net") return proxy;
      if (isIPv4 && isInNet(host, "100.64.0.0", "255.192.0.0")) return proxy;
      return "DIRECT";
    }
    """#

    func testTailchromesPACScript() async throws {
        let rules = try XCTUnwrap(try ExtensionProxyRules.read([
            "mode": "pac_script",
            "pacScript": ["data": Self.tailchrome, "mandatory": true],
        ]))
        XCTAssertTrue(rules.mandatory)
        var routes = await rules.routes(
            url: "http://tailchrome-proxy-auth.invalid/",
            host: "tailchrome-proxy-auth.invalid"
        )
        XCTAssertEqual(routes, [.http("127.0.0.1", 62351)])
        routes = await rules.routes(url: "https://nas.tail0000.ts.net/", host: "nas.tail0000.ts.net")
        XCTAssertEqual(routes, [.http("127.0.0.1", 1)])
        routes = await rules.routes(url: "https://100.80.1.2/", host: "100.80.1.2")
        XCTAssertEqual(routes, [.http("127.0.0.1", 1)])
        routes = await rules.routes(url: "https://example.com/", host: "example.com")
        XCTAssertEqual(routes, [.direct])
    }

    func testABrokenMandatoryScriptStopsEverythingAndAnOptionalOneGoesDirect() async throws {
        let broken = "function FindProxyForURL(url, host) { throw new Error('no'); }"
        let mandatory = try XCTUnwrap(try ExtensionProxyRules.read([
            "mode": "pac_script",
            "pacScript": ["data": broken, "mandatory": true],
        ]))
        let optional = try XCTUnwrap(try ExtensionProxyRules.read([
            "mode": "pac_script",
            "pacScript": ["data": broken],
        ]))
        let none = await mandatory.routes(url: "https://example.com/", host: "example.com")
        let direct = await optional.routes(url: "https://example.com/", host: "example.com")
        XCTAssertEqual(none, [])
        XCTAssertEqual(direct, [.direct])
    }

    /// An optional script that runs out of time doesn't go direct: it may be
    /// a VPN's that hung, and its rules would be gone around.
    func testAnOptionalScriptStoppedByTheClockDoesntGoDirect() async throws {
        let looping = "function FindProxyForURL(url, host) { while (true) {} }"
        let optional = try XCTUnwrap(try ExtensionProxyRules.read([
            "mode": "pac_script",
            "pacScript": ["data": looping],
        ]))
        let routes = await optional.routes(url: "https://example.com/", host: "example.com")
        XCTAssertEqual(routes, [])
    }

    func testPACHelpers() async {
        let script = PACScript("""
        function FindProxyForURL(url, host) {
          return [isPlainHostName(host), dnsDomainIs(host, ".example.com"), shExpMatch(url, "*://*.example.com/*"),
                  localHostOrDomainIs(host, "www.example.com"), dnsDomainLevels(host),
                  isInNet("192.168.1.20", "192.168.0.0", "255.255.0.0"), isInNet("10.0.0.1", "192.168.0.0", "255.255.0.0"),
                  typeof myIpAddress(), weekdayRange("SUN", "SAT"), timeRange(0, 23)].join(",");
        }
        """)
        let answer = await script.ask(url: "https://a.example.com/x", host: "a.example.com")
        XCTAssertEqual(
            answer,
            .answer("false,true,true,false,2,true,false,string,true,true")
        )
        let plain = await script.ask(url: "http://www/", host: "www")
        guard case .answer(let text) = plain else {
            return XCTFail("no answer")
        }
        XCTAssertEqual(text.prefix(5), "true,")
        let broken = await PACScript("not javascript (").ask(url: "https://a/", host: "a")
        XCTAssertEqual(broken, .failed)
        let number = await PACScript("function FindProxyForURL() { return 1; }").ask(url: "https://a/", host: "a")
        XCTAssertEqual(number, .failed)
    }

    /// Anything bigger than 1 MB is refused as it is set.
    func testABigPACScriptIsRefused() {
        let big = "function FindProxyForURL() { return \"DIRECT\"; }\n" + String(
            repeating: " ",
            count: PACScript.largest
        )
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["data": big]]))
        XCTAssertNoThrow(try ExtensionProxyRules.read([
            "mode": "pac_script",
            "pacScript": ["data": "function FindProxyForURL() { return \"DIRECT\"; }"],
        ]))
        let address = "data:application/x-ns-proxy-autoconfig;base64," + String(
            repeating: "A",
            count: PACScript.largest * 2
        )
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["url": address]]))
    }

    /// A script that never returns is stopped by the clock, its process
    /// with it, and a fresh page answers the next question.
    func testALoopingPACScriptIsStopped() async throws {
        let script = PACScript("""
        function FindProxyForURL(url, host) {
          if (host === "loop") { while (true) {} }
          return "DIRECT";
        }
        """)
        let warm = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(warm, .answer("DIRECT"))
        let first = await script.process
        // Only a web content process is ever killed: never Search, nor a
        // number some other process took after the page's ended.
        if let first {
            XCTAssertTrue(PACPage.isWebContent(first))
        }
        XCTAssertFalse(PACPage.isWebContent(getpid()))
        XCTAssertFalse(PACPage.isWebContent(1))
        let started = Date()
        let looped = await script.ask(url: "https://loop/", host: "loop")
        XCTAssertEqual(looped, .stopped)
        XCTAssertLessThan(Date().timeIntervalSince(started), PACScript.limit + 0.5)
        if let first {
            try await Task.sleep(nanoseconds: 500_000_000)
            XCTAssertNotEqual(kill(first, 0), 0, "the looping process is gone, not left spinning")
        }
        let after = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(after, .answer("DIRECT"))
        let second = await script.process
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, second, "the looping page's process was ended")
    }

    /// One that loops as it loads is given up on for good: it would only
    /// loop again at every connection.
    func testAScriptThatLoopsAsItLoadsIsGivenUpOn() async throws {
        let script = PACScript("while (true) {}\nfunction FindProxyForURL() { return \"DIRECT\"; }")
        let started = Date()
        let first = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(first, .stopped)
        let second = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(second, .stopped)
        XCTAssertLessThan(Date().timeIntervalSince(started), PACScript.limit * 2 + 1)
    }

    /// A lookup that hangs is given up on at the answer's deadline, however
    /// often the script asks.
    func testASlowLookupIsGivenUpOn() async throws {
        let script = PACScript("""
        function FindProxyForURL(url, host) {
          for (var i = 0; i < 5; i++) { if (dnsResolve("slow.example")) return "PROXY a:1"; }
          return "DIRECT";
        }
        """)
        script.lookUp = { _ in
            Thread.sleep(forTimeInterval: 10)
            return "10.0.0.1"
        }
        let started = Date()
        let answer = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(answer, .answer("DIRECT"))
        XCTAssertLessThan(Date().timeIntervalSince(started), PACScript.limit + 1)
    }

    /// dnsResolve still answers, from Search, across the process line.
    func testALookupIsAnsweredFromSearch() async throws {
        let script = PACScript("function FindProxyForURL(url, host) { return String(dnsResolve(host)); }")
        script.lookUp = { $0 == "known.example" ? "10.1.2.3" : nil }
        let known = await script.ask(url: "https://known.example/", host: "known.example")
        XCTAssertEqual(known, .answer("10.1.2.3"))
        let unknown = await script.ask(url: "https://nope.example/", host: "nope.example")
        XCTAssertEqual(unknown, .answer("null"))
    }

    /// The script runs in a web content process, not in Search, and its page
    /// can't fetch, frame or navigate anywhere.
    func testThePACScriptRunsApartAndReachesNothing() async throws {
        let script = PACScript("""
        function FindProxyForURL(url, host) {
          var reached = [];
          try { var x = new XMLHttpRequest(); x.open("GET", "http://127.0.0.1:9/", false); x.send(); reached.push("xhr"); } catch (e) {}
          try { if (typeof importScripts === "function") { importScripts("http://127.0.0.1:9/x.js"); reached.push("import"); } } catch (e) {}
          return reached.length ? "PROXY leaked:1" : "DIRECT; " + location.href;
        }
        """)
        let answer = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(answer, .answer("DIRECT; about:blank"))
        let process = await script.process
        XCTAssertNotNil(process)
        XCTAssertNotEqual(process, getpid())
    }

    /// WebRTC isn't held by the page's Content-Security-Policy: a STUN
    /// server would be a way out of a page that may load nothing.
    func testThePACScriptHasNoPeerConnection() async throws {
        let script = PACScript("""
        function FindProxyForURL(url, host) {
          var found = [typeof RTCPeerConnection, typeof webkitRTCPeerConnection];
          try {
            var f = document.createElement("iframe"); document.documentElement.appendChild(f);
            found.push(f.contentWindow ? typeof f.contentWindow.RTCPeerConnection : "none");
          } catch (e) { found.push("none"); }
          return "DIRECT; " + found.join(",");
        }
        """)
        let answer = await script.ask(url: "https://a/", host: "a")
        XCTAssertEqual(answer, .answer("DIRECT; undefined,undefined,undefined"))
    }
}
