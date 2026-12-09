import Foundation
import Network
import XCTest
@testable import Search

/// chrome.proxy.settings as Search follows it (ExtensionProxy.swift): the
/// rules read from what an extension set, and the relay that every store
/// is pointed at while an extension holds the proxy.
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

    func testRequestHeads() throws {
        let connect = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data("CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n".utf8)))
        XCTAssertEqual(connect.host, "example.com")
        XCTAssertEqual(connect.port, 443)
        XCTAssertEqual(connect.url, "https://example.com/")
        let v6 = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data("CONNECT [fd7a:115c:a1e0::1]:8443 HTTP/1.1\r\n\r\n".utf8)))
        XCTAssertEqual(v6.host, "fd7a:115c:a1e0::1")
        XCTAssertEqual(v6.url, "https://[fd7a:115c:a1e0::1]:8443/")
        XCTAssertNil(ExtensionProxyRelay.Head.read(Data("GET http://nas.local:8080/a HTTP/1.1\r\n\r\n".utf8)), "CONNECT only")
        XCTAssertNil(ExtensionProxyRelay.Head.read(Data("GET / HTTP/1.1\r\n\r\n".utf8)))
        // The host asked for is a name or an address, as a proxy's is, and
        // no port is swapped for another.
        for target in ["user@example.com:443", "example.com/x:443", String(repeating: "a", count: 256) + ":443", ":443", "example.com:0"] {
            XCTAssertNil(ExtensionProxyRelay.Head.read(Data("CONNECT \(target) HTTP/1.1\r\n\r\n".utf8)), target)
        }
        XCTAssertThrowsError(try ExtensionProxyRelay.endpoint("example.com", 0))
        for version in ["HTTP/2", "HTTP/1.1x", "http/1.1", "SPDY/3"] {
            XCTAssertNil(ExtensionProxyRelay.Head.read(Data("CONNECT example.com:443 \(version)\r\n\r\n".utf8)), version)
        }
        XCTAssertNotNil(ExtensionProxyRelay.Head.read(Data("CONNECT example.com:443 HTTP/1.0\r\n\r\n".utf8)))
    }

    /// A CONNECT says a port, not a scheme. With only one of http and https
    /// set, that one is taken for every port, never direct; with both set
    /// and different, 80 is http's, 443 https's, and any other port refused.
    func testTheSchemeIsNeverGuessedIntoDirect() async throws {
        let onlyHTTP = try XCTUnwrap(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "proxyForHttp": ["host": "h.example", "port": 3128]]]))
        for url in ["http://site.example/", "https://site.example/", "https://site.example:8080/"] {
            let routes = await onlyHTTP.routes(url: url, host: "site.example")
            XCTAssertEqual(routes, [.http("h.example", 3128)], url)
        }
        let both = try XCTUnwrap(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "proxyForHttp": ["host": "h.example", "port": 3128],
            "proxyForHttps": ["scheme": "socks5", "host": "s.example", "port": 1080]]]))
        var routes = await both.routes(url: "http://site.example/", host: "site.example")
        XCTAssertEqual(routes, [.http("h.example", 3128)])
        routes = await both.routes(url: "https://site.example/", host: "site.example")
        XCTAssertEqual(routes, [.socks5("s.example", 1080)])
        routes = await both.routes(url: "https://site.example:8080/", host: "site.example")
        XCTAssertEqual(routes, [], "can't tell: refused")
        let withFallback = try XCTUnwrap(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "proxyForHttp": ["host": "h.example", "port": 3128], "fallbackProxy": ["host": "f.example", "port": 8080]]]))
        routes = await withFallback.routes(url: "https://site.example:8443/", host: "site.example")
        XCTAssertEqual(routes, [], "http's and the fallback differ: refused")
    }

    /// This Mac itself stays direct, as in Chrome, unless "<-loopback>".
    func testThisMacStaysDirect() async throws {
        let rules = try XCTUnwrap(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "p.example", "port": 8080]]]))
        for host in ["localhost", "app.localhost", "127.0.0.1", "127.9.8.7", "::1"] {
            let routes = await rules.routes(url: "https://\(host)/", host: host)
            XCTAssertEqual(routes, [.direct], host)
        }
        let routes = await rules.routes(url: "https://localhost.example/", host: "localhost.example")
        XCTAssertEqual(routes, [.http("p.example", 8080)])
        let strict = try XCTUnwrap(try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "p.example", "port": 8080], "bypassList": ["<-loopback>"]]]))
        let through = await strict.routes(url: "https://localhost/", host: "localhost")
        XCTAssertEqual(through, [.http("p.example", 8080)])
    }

    // MARK: - the relay, end to end

    /// A TCP server on 127.0.0.1 that runs `handle` for each connection.
    final class Server: @unchecked Sendable {
        let listener: NWListener
        let queue = DispatchQueue(label: "test-server")
        var port: UInt16 = 0
        var connections: [NWConnection] = []

        init(_ handle: @escaping @Sendable (NWConnection) async -> Void) throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                self?.connections.append(connection)
                connection.start(queue: self?.queue ?? .main)
                Task { await handle(connection) }
            }
        }

        func start() async throws {
            let ready = Once()
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready: ready.run { done.resume() }
                    case .failed(let error): ready.run { done.resume(throwing: error) }
                    default: break
                    }
                }
                listener.start(queue: queue)
            }
            port = listener.port?.rawValue ?? 0
        }

        deinit { listener.cancel(); connections.forEach { $0.cancel() } }
    }

    /// Answers whatever it is sent with the same bytes.
    private func echo() async throws -> Server {
        let server = try Server { connection in
            while let data = try? await connection.receiveSome(), !data.isEmpty {
                try? await connection.sendAll(data)
            }
        }
        try await server.start()
        return server
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var heads: [String] = []
        func add(_ head: String) { lock.withLock { heads.append(head) } }
        var all: [String] { lock.withLock { heads } }
    }

    private func start(_ relay: ExtensionProxyRelay) async throws -> UInt16 {
        let port: UInt16? = await withCheckedContinuation { done in relay.start { done.resume(returning: $0) } }
        return try XCTUnwrap(port)
    }

    /// What WebKit signs in to a relay with.
    private func signIn(_ relay: ExtensionProxyRelay) -> String {
        ProxyCredentials(username: ExtensionProxyRelay.username, password: relay.secret).header + "\r\n"
    }

    /// Opens a tunnel through the relay and says "ping" down it.
    private func ping(through relay: UInt16, to target: String, signIn: String) async throws -> (String, String) {
        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: relay)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        try await client.sendAll(Data("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\(signIn)\r\n".utf8))
        let (head, _) = try await client.readHead()
        let status = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
        guard status.contains(" 200 ") else { return (status, "") }
        try await client.sendAll(Data("ping".utf8))
        let back = try await client.readExactly(4)
        return (status, String(decoding: back, as: UTF8.self))
    }

    func testNoSignInIsA407AndARouteThroughAProxyIsA502() async throws {
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        var (status, _) = try await ping(through: port, to: "example.com:443", signIn: "")
        XCTAssertTrue(status.contains("407"), status)
        // Not followed yet: refused, never taken directly instead.
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": 1]]])
        (status, _) = try await ping(through: port, to: "blocked.example:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("502"), status)
    }

    func testNoRulesIsNoWayOut() async throws {
        let echo = try await echo()
        let relay = ExtensionProxyRelay()
        let port = try await start(relay)
        defer { relay.stop() }
        let (status, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertTrue(status.contains("502"), status)
        XCTAssertEqual(back, "")
    }

    func testDirect() async throws {
        let echo = try await echo()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["scheme": "socks5", "host": "127.0.0.1", "port": 1], "bypassList": ["127.0.0.1"]]])
        let port = try await start(relay)
        defer { relay.stop() }
        var (_, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "bypassed: direct")
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        (_, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "direct mode")
    }

    /// 127.0.0.1 is open to every app on this Mac: only Search, signed in
    /// with the relay's secret, is let through.
    func testOnlySearchMayUseTheRelay() async throws {
        let seen = Counter()
        let target = try Server { connection in
            seen.add("connected")
            while let data = try? await connection.receiveSome(), !data.isEmpty { try? await connection.sendAll(data) }
        }
        try await target.start()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }

        var (status, _) = try await ping(through: port, to: "127.0.0.1:\(target.port)", signIn: "")
        XCTAssertTrue(status.contains("407"), status)
        let stranger = ProxyCredentials(username: ExtensionProxyRelay.username, password: "guess").header + "\r\n"
        (status, _) = try await ping(through: port, to: "127.0.0.1:\(target.port)", signIn: stranger)
        XCTAssertTrue(status.contains("407"), status)
        XCTAssertEqual(seen.all, [], "nothing is reached")

        _ = try await ping(through: port, to: "127.0.0.1:\(target.port)", signIn: signIn(relay))
        XCTAssertEqual(seen.all.count, 1)
    }

    /// Sends `bytes` and reads what comes back until the relay closes.
    private func say(_ bytes: Data, to port: UInt16) async throws -> String {
        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        if !bytes.isEmpty { try await client.sendAll(bytes) }
        var back = Data()
        while let more = try? await client.receiveSome(), !more.isEmpty { back.append(more) }
        return String(decoding: back, as: UTF8.self)
    }

    /// The sign-in is checked before anything else is read: a stranger
    /// hears 407 whatever it sent.
    func testAStrangerHears407WhateverItSends() async throws {
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        for junk in ["NONSENSE\r\n\r\n", "GET / HTTP/1.1\r\n\r\n", "CONNECT x:443 HTTP/9\r\n\r\n"] {
            let back = try await say(Data(junk.utf8), to: port)
            XCTAssertTrue(back.hasPrefix("HTTP/1.1 407"), back)
        }
        let back = try await say(Data("NONSENSE\r\n\(signIn(relay))\r\n".utf8), to: port)
        XCTAssertTrue(back.hasPrefix("HTTP/1.1 400"), "signed in, then read: \(back)")
    }

    func testAConnectionThatSaysNothingIsLetGo() async throws {
        let relay = ExtensionProxyRelay()
        relay.headTime = 0.3
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        let started = Date()
        let back = try await say(Data(), to: port)
        XCTAssertTrue(back.isEmpty || back.hasPrefix("HTTP/1.1 400"), back)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testAHeadPast64KBIsRefused() async throws {
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        let long = "CONNECT example.com:443 HTTP/1.1\r\n" + String(repeating: "X-Filler: \(String(repeating: "a", count: 100))\r\n", count: 700)
        let back = try await say(Data(long.utf8), to: port)
        XCTAssertFalse(back.contains(" 200 "), back)
    }

    /// A burst of Search's own connections all get through: none waits
    /// long enough to be let go.
    func testABurstOfSearchsOwnGetsThrough() async throws {
        let echo = try await echo()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        let sign = signIn(relay)
        let through = await withTaskGroup(of: Bool.self) { group -> Int in
            for _ in 0..<150 {
                group.addTask { (try? await self.ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: sign))?.1 == "ping" }
            }
            var count = 0
            for await ok in group where ok { count += 1 }
            return count
        }
        XCTAssertEqual(through, 150)
    }

    /// Connections that say nothing are let go once they have been silent
    /// a while and others come, and past the ceiling newcomers are turned
    /// away, so they can't run Search out of file descriptors.
    func testSilentConnectionsAreBounded() async throws {
        let echo = try await echo()
        let relay = ExtensionProxyRelay()
        relay.mostWaiting = 8
        relay.mostAtAll = 12
        relay.silentFor = 0.2
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        func silent(_ count: Int) async throws -> [NWConnection] {
            var made: [NWConnection] = []
            for _ in 0..<count {
                let connection = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
                try await connection.ready(on: .global())
                made.append(connection)
            }
            return made
        }
        let quiet = try await silent(20)
        defer { quiet.forEach { $0.cancel() } }
        for _ in 0..<100 where relay.waitingCount < 12 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(relay.waitingCount, 12, "the ceiling")
        try await Task.sleep(nanoseconds: 300_000_000)
        let (_, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "the silent ones are let go for a newcomer")
        XCTAssertLessThan(relay.waitingCount, 8)
    }

    func testTheSecretIsComparedWhole() {
        XCTAssertTrue(ExtensionProxyRelay.same("abc", "abc"))
        XCTAssertFalse(ExtensionProxyRelay.same("abc", "abd"))
        XCTAssertFalse(ExtensionProxyRelay.same("abc", "abcd"))
    }
}
