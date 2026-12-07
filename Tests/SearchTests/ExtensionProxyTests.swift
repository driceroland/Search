import Foundation
import XCTest
@testable import Search

/// chrome.proxy.settings as Search reads it (ExtensionProxy.swift): the
/// rules read from what an extension set, and what is refused when set.
final class ExtensionProxyTests: XCTestCase {

    // MARK: - rules

    func testPACAnswersAreReadInOrderAndWhatCantBeFollowedIsSkipped() {
        XCTAssertEqual(ProxyRoute.parse(pac: "PROXY 127.0.0.1:8080; SOCKS5 proxy.example:1080; DIRECT"),
                       [.http("127.0.0.1", 8080), .socks5("proxy.example", 1080), .direct])
        XCTAssertEqual(ProxyRoute.parse(pac: "HTTPS secure.example:443; PROXY [::1]:3128"), [.http("::1", 3128)])
        XCTAssertEqual(ProxyRoute.parse(pac: "SOCKS socks.example"), [.socks5("socks.example", 1080)])
        XCTAssertEqual(ProxyRoute.parse(pac: "QUIC q.example:443"), [], "nothing usable is no way out, not direct")
        XCTAssertEqual(ProxyRoute.parse(pac: "PROXY bad:port"), [])
    }

    func testSystemAndAutoDetectLeaveTheProxyToSearch() throws {
        XCTAssertNil(try ExtensionProxyRules.read(["mode": "system"]))
        XCTAssertNil(try ExtensionProxyRules.read(["mode": "auto_detect"]))
        XCTAssertNil(try ExtensionProxyRules.read(nil))
    }

    func testWhatCantBeFollowedIsRefusedWhenSet() {
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["url": "https://example.com/proxy.pac"]]))
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["data": "function FindProxyForURL() { return \"DIRECT\"; }"]]),
                             "no PAC script is run yet") { error in
            XCTAssertTrue(error.localizedDescription.contains("PAC"))
        }
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "quic", "host": "q"]]]))
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [:]]))
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "nonsense"]))
        // A port out of range is refused, never clamped to another.
        for port in [0, -1, 70000] {
            XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": ["singleProxy": ["host": "p.example", "port": port]]]), "\(port)")
        }
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": ["singleProxy": ["host": "p.example", "port": "80"]]]))
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": ["singleProxy": ["host": "a b@c/d", "port": 80]]]))
        // One usable and one not: refused, not half followed.
        XCTAssertThrowsError(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "proxyForHttp": ["host": "h.example", "port": 3128], "proxyForHttps": ["scheme": "https", "host": "s.example", "port": 443]]]))
    }

    /// What chrome.proxy.settings.set keeps: until Search routes an
    /// extension's proxy, even a well-formed fixed_servers is refused, so
    /// the extension never believes its pages go through it.
    func testFixedServersIsRefusedWhenSetUntilSearchRoutesIt() {
        let fixed: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["host": "p.example", "port": 8080]]]
        XCTAssertNoThrow(try ExtensionProxyRules.read(fixed), "well-formed")
        XCTAssertThrowsError(try ExtensionProxyRules.checkWhenSet(fixed)) { error in
            XCTAssertEqual(error.localizedDescription, "Search doesn't route an extension's proxy yet.")
        }
        for mode in ["system", "auto_detect", "direct"] {
            XCTAssertNoThrow(try ExtensionProxyRules.checkWhenSet(["mode": mode]), mode)
        }
        XCTAssertNoThrow(try ExtensionProxyRules.checkWhenSet(nil))
        XCTAssertThrowsError(try ExtensionProxyRules.checkWhenSet(["mode": "pac_script", "pacScript": ["data": "x"]]))
        XCTAssertThrowsError(try ExtensionProxyRules.checkWhenSet(["mode": "fixed_servers", "rules": ["singleProxy": ["host": "p.example", "port": 0]]]))
    }

    func testFixedServersWithBypassList() async throws {
        let rules = try XCTUnwrap(try ExtensionProxyRules.read([
            "mode": "fixed_servers",
            "rules": [
                "proxyForHttps": ["scheme": "socks5", "host": "s.example", "port": 1081],
                "proxyForHttp": ["host": "h.example", "port": 3128],
                "bypassList": ["<local>", "*.corp.example", "10.0.0.0/8", "intranet.example:8080"],
            ],
        ]))
        var routes = await rules.routes(url: "https://news.example/", host: "news.example")
        XCTAssertEqual(routes, [.socks5("s.example", 1081)])
        routes = await rules.routes(url: "http://news.example/", host: "news.example")
        XCTAssertEqual(routes, [.http("h.example", 3128)])
        for host in ["printer", "a.corp.example", "corp.example", "10.1.2.3", "intranet.example"] {
            routes = await rules.routes(url: "https://\(host)/", host: host)
            XCTAssertEqual(routes, [.direct], host)
        }
        routes = await rules.routes(url: "https://11.1.2.3/", host: "11.1.2.3")
        XCTAssertEqual(routes, [.socks5("s.example", 1081)])
    }
}
