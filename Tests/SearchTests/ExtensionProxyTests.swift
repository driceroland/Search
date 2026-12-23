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
        XCTAssertEqual(ProxyRoute.parse(pac: "HTTPS secure.example:90; PROXY [::1]:3128"),
                       [.https("secure.example", 90), .http("::1", 3128)])
        XCTAssertEqual(ProxyRoute.parse(pac: "HTTPS secure.example"), [.https("secure.example", 443)])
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
            "proxyForHttp": ["host": "h.example", "port": 3128], "proxyForHttps": ["scheme": "socks4", "host": "s.example", "port": 1080]]]))
    }

    /// chrome.proxy.settings.get's levelOfControl while another extension
    /// holds the proxy: one installed later may take over, as in Chrome.
    @available(macOS 15.4, *)
    func testOneInstalledLaterMayTakeTheProxyOver() {
        let order = ["tailchrome", "nordvpn"]
        XCTAssertFalse(ExtensionShims.heldAbove("nordvpn", by: "tailchrome", order: order))
        XCTAssertTrue(ExtensionShims.heldAbove("tailchrome", by: "nordvpn", order: order))
        XCTAssertFalse(ExtensionShims.heldAbove("a", by: "a", order: ["a"]))
        XCTAssertFalse(ExtensionShims.heldAbove("a", by: nil, order: ["a"]))
    }

    func testAnHTTPSProxyIsFollowed() throws {
        let rules = try XCTUnwrap(ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["scheme": "https", "host": "s.example"]]]))
        guard case .fixed(let single, _, _, _, _) = rules.kind else { return XCTFail() }
        XCTAssertEqual(single, .https("s.example", 443))
    }

    /// What chrome.proxy.settings.set keeps: a well-formed fixed_servers,
    /// now that it is followed, and the modes Search answers itself.
    func testFixedServersIsKeptWhenSetNowThatSearchRoutesIt() {
        let fixed: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["host": "p.example", "port": 8080]]]
        XCTAssertNoThrow(try ExtensionProxyRules.checkWhenSet(fixed))
        for mode in ["system", "auto_detect", "direct"] {
            XCTAssertNoThrow(try ExtensionProxyRules.checkWhenSet(["mode": mode]), mode)
        }
        XCTAssertNoThrow(try ExtensionProxyRules.checkWhenSet(nil))
        XCTAssertThrowsError(try ExtensionProxyRules.checkWhenSet(["mode": "pac_script", "pacScript": ["url": "https://example.com/proxy.pac"]]))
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
        XCTAssertNil(connect.forward)
        let v6 = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data("CONNECT [fd7a:115c:a1e0::1]:8443 HTTP/1.1\r\n\r\n".utf8)))
        XCTAssertEqual(v6.host, "fd7a:115c:a1e0::1")
        XCTAssertEqual(v6.url, "https://[fd7a:115c:a1e0::1]:8443/")
        let plain = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data(
            "GET http://nas.local:8080/a?b=1 HTTP/1.1\r\nHost: nas.local:8080\r\nProxy-Connection: keep-alive\r\n\r\n".utf8)))
        XCTAssertEqual(plain.url, "http://nas.local:8080/a?b=1")
        XCTAssertEqual(String(decoding: try XCTUnwrap(plain.forward), as: UTF8.self),
                       "GET /a?b=1 HTTP/1.1\r\nHost: nas.local:8080\r\nConnection: close\r\n\r\n",
                       "origin form, the Proxy- headers left behind, one request per connection")
        let kept = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data(
            "GET http://h/ HTTP/1.1\r\nHost: h\r\nConnection: keep-alive\r\nKeep-Alive: timeout=5\r\n\r\n".utf8)))
        XCTAssertEqual(String(decoding: try XCTUnwrap(kept.forward), as: UTF8.self),
                       "GET / HTTP/1.1\r\nHost: h\r\nConnection: close\r\n\r\n", "a kept-alive connection could carry a request for another host")
        let socket = try XCTUnwrap(ExtensionProxyRelay.Head.read(Data(
            "GET http://h/ws HTTP/1.1\r\nHost: h\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n".utf8)))
        XCTAssertEqual(String(decoding: try XCTUnwrap(socket.forward), as: UTF8.self),
                       "GET /ws HTTP/1.1\r\nHost: h\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n", "an upgrade keeps its connection")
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

    /// An HTTP CONNECT proxy that wants Basic user:secret, and tunnels to
    /// the echo server whatever is asked for.
    private func signedProxy(to echo: UInt16, seen: Counter) async throws -> Server {
        let server = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            let text = String(decoding: head, as: UTF8.self)
            seen.add(text)
            let expected = "Proxy-Authorization: Basic " + Data("user:secret".utf8).base64EncodedString()
            guard text.hasPrefix("CONNECT "), text.contains(expected) else {
                try? await connection.sendAll(Data("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"helper\"\r\nContent-Length: 0\r\n\r\n".utf8))
                connection.cancel()
                return
            }
            let onward = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: echo)!), using: .tcp)
            guard (try? await onward.ready(on: .global())) != nil else { connection.cancel(); return }
            try? await connection.sendAll(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
            Task { while let d = try? await connection.receiveSome(), !d.isEmpty { try? await onward.sendAll(d) } }
            while let d = try? await onward.receiveSome(), !d.isEmpty { try? await connection.sendAll(d) }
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
    private func signIn(_ relay: ExtensionProxyRelay, private inPrivate: Bool = false) -> String {
        ProxyCredentials(username: ExtensionProxyRelay.username, password: inPrivate ? relay.privateSecret : relay.secret).header + "\r\n"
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

    func testNoSignInIsA407AndABlockedRouteIsA502() async throws {
        let echo = try await echo()
        let proxy = try await signedProxy(to: echo.port, seen: Counter())
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": proxy.port]]])
        let port = try await start(relay)
        defer { relay.stop() }
        var (status, _) = try await ping(through: port, to: "example.com:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("407"), status)
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": 1]]])
        (status, _) = try await ping(through: port, to: "blocked.example:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("502"), status)
    }

    /// The relay asks the PAC script, across the process line, for each
    /// connection: one host to the proxy, another to a port that refuses.
    func testThePACScriptPicksTheWayForEachConnection() async throws {
        let echo = try await echo()
        let proxy = try await signedProxy(to: echo.port, seen: Counter())
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["data": """
            function FindProxyForURL(url, host) {
              return host === "blocked.example" ? "PROXY 127.0.0.1:1" : "PROXY 127.0.0.1:\(proxy.port)";
            }
            """, "mandatory": true]])
        let port = try await start(relay)
        defer { relay.stop() }
        var (status, _) = try await ping(through: port, to: "example.com:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("407"), status)
        (status, _) = try await ping(through: port, to: "blocked.example:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("502"), status)
    }

    /// A proxy that wants a sign-in is answered by the extension, as
    /// onAuthRequired answers in Chrome, and the sign-in is kept for it.
    func testRelayAsksTheExtensionWhenItsProxyWantsASignIn() async throws {
        let echo = try await echo()
        let seen = Counter()
        let proxy = try await signedProxy(to: echo.port, seen: seen)
        let asked = Counter()
        let relay = ExtensionProxyRelay { challenge in
            asked.add("\(challenge.proxyHost):\(challenge.proxyPort) \(challenge.realm) \(challenge.url)")
            return ProxyCredentials(username: "user", password: "secret")
        }
        relay.rules = try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": [
            "data": "function FindProxyForURL(url, host) { return 'PROXY 127.0.0.1:\(proxy.port)'; }", "mandatory": true]])
        let port = try await start(relay)
        defer { relay.stop() }

        var (status, back) = try await ping(through: port, to: "tailchrome-proxy-auth.invalid:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("200"), status)
        XCTAssertEqual(back, "ping")
        XCTAssertEqual(asked.all, ["127.0.0.1:\(proxy.port) helper https://tailchrome-proxy-auth.invalid/"])
        XCTAssertEqual(seen.all.count, 2, "once without a sign-in, once with")

        // The sign-in is kept for that proxy: the next tunnel isn't asked about.
        (status, back) = try await ping(through: port, to: "nas.tail0000.ts.net:443", signIn: signIn(relay))
        XCTAssertEqual(back, "ping")
        XCTAssertEqual(asked.all.count, 1)
        XCTAssertTrue(seen.all.last?.hasPrefix("CONNECT nas.tail0000.ts.net:443 ") == true)
    }

    /// A sign-in isn't handed on when another extension takes the proxy.
    func testSignInsAreForgottenOnHandover() async throws {
        let echo = try await echo()
        let proxy = try await signedProxy(to: echo.port, seen: Counter())
        let asked = Counter()
        let relay = ExtensionProxyRelay { _ in
            asked.add("asked")
            return ProxyCredentials(username: "user", password: "secret")
        }
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": Int(proxy.port)]]])
        let port = try await start(relay)
        defer { relay.stop() }
        _ = try await ping(through: port, to: "a.example:443", signIn: signIn(relay))
        _ = try await ping(through: port, to: "b.example:443", signIn: signIn(relay))
        XCTAssertEqual(asked.all.count, 1)
        relay.forgetSignIns()
        let (_, back) = try await ping(through: port, to: "c.example:443", signIn: signIn(relay))
        XCTAssertEqual(back, "ping")
        XCTAssertEqual(asked.all.count, 2)
    }

    /// A private tab's sign-in to a proxy is kept apart from an ordinary
    /// tab's.
    func testOnlyAnExtensionWithChromesPermissionsMayAnswerASignIn() {
        guard #available(macOS 15.4, *) else { return }
        XCTAssertTrue(ExtensionProxyAuth.mayAnswer(["webRequest", "webRequestAuthProvider"]))
        XCTAssertTrue(ExtensionProxyAuth.mayAnswer(["webRequest", "webRequestBlocking"]))
        XCTAssertFalse(ExtensionProxyAuth.mayAnswer(["webRequestAuthProvider"]), "webRequest itself is needed, as in Chrome")
        XCTAssertFalse(ExtensionProxyAuth.mayAnswer(["webRequestBlocking", "proxy"]))
        XCTAssertFalse(ExtensionProxyAuth.mayAnswer(["webRequest", "proxy", "<all_urls>"]))
    }

    func testOnlyAnExtensionThatReachesTheAddressHearsOfASignIn() {
        guard #available(macOS 15.4, *) else { return }
        // The one in control included, as Chrome gates a blocking listener.
        XCTAssertTrue(ExtensionProxyAuth.hears(access: true, inPrivate: false, letIntoPrivate: false))
        XCTAssertFalse(ExtensionProxyAuth.hears(access: false, inPrivate: false, letIntoPrivate: true))
        XCTAssertFalse(ExtensionProxyAuth.hears(access: true, inPrivate: true, letIntoPrivate: false))
        XCTAssertTrue(ExtensionProxyAuth.hears(access: true, inPrivate: true, letIntoPrivate: true))
    }

    func testSignInsAreKeptApartForPrivateTabs() {
        XCTAssertNotEqual(ExtensionProxyRelay.signInKey("p.example", 8080, inPrivate: true),
                          ExtensionProxyRelay.signInKey("p.example", 8080, inPrivate: false))
        XCTAssertEqual(ExtensionProxyRelay.signInKey("P.example", 8080, inPrivate: false),
                       ExtensionProxyRelay.signInKey("p.example", 8080, inPrivate: false))
    }

    func testChallengeRealm() {
        let head = Data("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"tailchrome\"\r\n\r\n".utf8)
        XCTAssertEqual(ExtensionProxyRelay.status(head), 407)
        let (scheme, realm) = ExtensionProxyRelay.challenge(head)
        XCTAssertEqual(scheme, "basic")
        XCTAssertEqual(realm, "tailchrome")
        let both = Data("HTTP/1.1 407 x\r\nProxy-Authenticate: Digest realm=\"d\"\r\nProxy-Authenticate: Basic realm=\"b\"\r\n\r\n".utf8)
        XCTAssertEqual(ExtensionProxyRelay.challenge(both).0, "basic")
        XCTAssertEqual(ExtensionProxyRelay.challenge(both).1, "b")
    }

    /// An HTTPS proxy is spoken to over TLS from the first byte: neither
    /// the CONNECT nor a sign-in ever goes in the clear, and one that
    /// doesn't answer as TLS is no way out, never the same in plain TCP.
    func testAnHTTPSProxyIsReachedOnlyOverTLS() async throws {
        let seen = Counter()
        let fake = try Server { connection in
            guard let data = try? await connection.receiveSome() else { return }
            seen.add(data.prefix(3).map { String(format: "%02x", $0) }.joined()
                     + (String(decoding: data, as: UTF8.self).contains("CONNECT") ? " CONNECT" : ""))
            try? await connection.sendAll(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
            connection.cancel()
        }
        try await fake.start()
        let relay = ExtensionProxyRelay { _ in ProxyCredentials(username: "user", password: "secret") }
        relay.rules = try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": [
            "data": "function FindProxyForURL(url, host) { return 'HTTPS localhost:\(fake.port)'; }", "mandatory": true]])
        let port = try await start(relay)
        defer { relay.stop() }
        let (status, _) = try await ping(through: port, to: "a.example:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("502"), status)
        XCTAssertFalse(seen.all.isEmpty)
        // 16 03: a TLS handshake.
        XCTAssertTrue(seen.all.allSatisfy { $0.hasPrefix("1603") && !$0.contains("CONNECT") }, "\(seen.all)")
    }

    /// A proxy that asks only for Digest isn't sent a Basic sign-in, which
    /// would carry the password in the clear: its 407 is passed on.
    func testAProxyAskingOnlyForDigestIsntSentAPassword() async throws {
        let seen = Counter()
        let proxy = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            seen.add(String(decoding: head, as: UTF8.self))
            try? await connection.sendAll(Data("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Digest realm=\"d\", nonce=\"n\"\r\nContent-Length: 0\r\n\r\n".utf8))
            connection.cancel()
        }
        try await proxy.start()
        let asked = Counter()
        let relay = ExtensionProxyRelay { _ in
            asked.add("asked")
            return ProxyCredentials(username: "user", password: "secret")
        }
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": Int(proxy.port)]]])
        let port = try await start(relay)
        defer { relay.stop() }
        let (status, _) = try await ping(through: port, to: "a.example:443", signIn: signIn(relay))
        XCTAssertTrue(status.contains("407"), status)
        XCTAssertEqual(asked.all, [])
        XCTAssertEqual(seen.all.count, 1)
        XCTAssertFalse(seen.all.first?.contains("Proxy-Authorization") ?? true)
    }

    func testAProxyThatSaysNothingIsLetGo() async throws {
        let silent = try Server { _ in }
        try await silent.start()
        let relay = ExtensionProxyRelay()
        relay.headTime = 0.3
        let started = Date()
        for scheme in ["http", "socks5"] {
            relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
                "singleProxy": ["scheme": scheme, "host": "127.0.0.1", "port": silent.port]]])
            let port = try await start(relay)
            let (status, _) = try await ping(through: port, to: "example.com:443", signIn: signIn(relay))
            relay.stop()
            XCTAssertTrue(status.contains("502"), "\(scheme): \(status)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testTheRelaysSignInNeverGoesUpstream() async throws {
        let echo = try await echo()
        let seen = Counter()
        let proxy = try await signedProxy(to: echo.port, seen: seen)
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": proxy.port]]])
        let port = try await start(relay)
        defer { relay.stop() }
        _ = try await ping(through: port, to: "example.com:443", signIn: signIn(relay))
        XCTAssertEqual(seen.all.count, 1)
        for head in seen.all {
            XCTAssertFalse(head.contains(relay.secret))
            XCTAssertFalse(head.lowercased().contains("proxy-authorization"), head)
        }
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

    func testAbsoluteForm() throws {
        let made = try XCTUnwrap(ExtensionProxyRelay.absolute(
            Data("HEAD / HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\nConnection: keep-alive\r\n\r\n".utf8),
            host: "tailchrome-proxy-auth.invalid", port: 80))
        XCTAssertEqual(String(decoding: made, as: UTF8.self),
                       "HEAD http://tailchrome-proxy-auth.invalid/ HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\n"
                       + "Connection: close\r\n\r\n")
        let socket = try XCTUnwrap(ExtensionProxyRelay.absolute(
            Data("GET /ws HTTP/1.1\r\nHost: h:8080\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n".utf8),
            host: "h", port: 8080))
        XCTAssertTrue(String(decoding: socket, as: UTF8.self).hasPrefix("GET http://h:8080/ws HTTP/1.1\r\n"))
        XCTAssertTrue(String(decoding: socket, as: UTF8.self).contains("Connection: Upgrade"), "an upgrade keeps its connection")
        // Only the host the tunnel was asked for, and only HTTP/1.x.
        XCTAssertNotNil(ExtensionProxyRelay.absolute(Data("GET http://H/a HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(ExtensionProxyRelay.absolute(Data("GET http://other/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(ExtensionProxyRelay.absolute(Data("GET http://h:81/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(ExtensionProxyRelay.absolute(Data("GET / HTTP/2\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(ExtensionProxyRelay.absolute(Data("GET * HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
    }

    /// A plain http:// page, which WebKit asks for with CONNECT to port 80,
    /// reaches an HTTP proxy as Chrome sends it: the request in absolute
    /// form.
    func testPlainHTTPGoesToTheProxyInAbsoluteForm() async throws {
        let seen = Counter()
        let proxy = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            let text = String(decoding: head, as: UTF8.self)
            seen.add(text.components(separatedBy: "\r\n").first ?? "")
            try? await connection.sendAll(Data("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n".utf8))
            connection.cancel()
        }
        try await proxy.start()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": proxy.port]]])
        let port = try await start(relay)
        defer { relay.stop() }

        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        try await client.sendAll(Data("CONNECT tailchrome-proxy-auth.invalid:80 HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid:80\r\n\(signIn(relay))\r\n".utf8))
        let (tunnel, _) = try await client.readHead()
        XCTAssertTrue(String(decoding: tunnel, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
        try await client.sendAll(Data("HEAD / HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\n\r\n".utf8))
        let (answer, _) = try await client.readHead()
        XCTAssertTrue(String(decoding: answer, as: UTF8.self).hasPrefix("HTTP/1.1 204"), String(decoding: answer, as: UTF8.self))
        XCTAssertEqual(seen.all, ["HEAD http://tailchrome-proxy-auth.invalid/ HTTP/1.1"])
    }

    /// A PAC script is given a plain page's whole address, path and query
    /// too, as Chrome gives it, though WebKit asks for the page with a
    /// CONNECT to port 80: Tailchrome's sends only its probe, by its full
    /// address, to its helper, and blocks everything else on that host.
    func testThePACScriptIsGivenAPlainPagesWholeAddress() async throws {
        let seen = Counter()
        let proxy = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            seen.add(String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n").first ?? "")
            try? await connection.sendAll(Data("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n".utf8))
            connection.cancel()
        }
        try await proxy.start()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": ["data": """
            function FindProxyForURL(url, host) {
              if (url === "http://probe.invalid/?prepare=x") return "PROXY 127.0.0.1:\(proxy.port)";
              return "HTTPS 127.0.0.1:1";
            }
            """, "mandatory": true]])
        let port = try await start(relay)
        defer { relay.stop() }

        func ask(_ path: String) async throws -> String {
            let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
            defer { client.cancel() }
            try await client.ready(on: .global())
            try await client.sendAll(Data("CONNECT probe.invalid:80 HTTP/1.1\r\nHost: probe.invalid:80\r\n\(signIn(relay))\r\n".utf8))
            let (tunnel, _) = try await client.readHead()
            XCTAssertTrue(String(decoding: tunnel, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
            try await client.sendAll(Data("HEAD \(path) HTTP/1.1\r\nHost: probe.invalid\r\n\r\n".utf8))
            let (answer, _) = try await client.readHead()
            return String(decoding: answer, as: UTF8.self)
        }
        let probe = try await ask("/?prepare=x")
        XCTAssertTrue(probe.hasPrefix("HTTP/1.1 204"), probe)
        let other = try await ask("/other")
        XCTAssertTrue(other.hasPrefix("HTTP/1.1 502"), other)
        XCTAssertEqual(seen.all, ["HEAD http://probe.invalid/?prepare=x HTTP/1.1"])
    }

    /// The request inside a tunnel to port 80 is for the CONNECT's own host
    /// and port, and HTTP/1.x, or it isn't read.
    func testTheRequestInsideATunnelIsForItsOwnHost() throws {
        typealias Head = ExtensionProxyRelay.Head
        let head = try XCTUnwrap(Head.inside(Data("GET /a?b HTTP/1.1\r\nHost: h\r\nProxy-X: y\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertEqual(head.url, "http://h/a?b")
        XCTAssertEqual(String(decoding: head.forward ?? Data(), as: UTF8.self), "GET /a?b HTTP/1.1\r\nHost: h\r\nConnection: close\r\n\r\n")
        XCTAssertEqual(Head.inside(Data("GET /x HTTP/1.1\r\n\r\n".utf8), host: "h", port: 8080)?.url, "http://h:8080/x")
        XCTAssertNotNil(Head.inside(Data("GET http://H/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(Head.inside(Data("GET http://other/ HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(Head.inside(Data("GET / HTTP/2\r\n\r\n".utf8), host: "h", port: 80))
        XCTAssertNil(Head.inside(Data("CONNECT h:80 HTTP/1.1\r\n\r\n".utf8), host: "h", port: 80))
    }

    /// A plain request that meets a 407 is signed in to and sent again:
    /// how Tailchrome's helper answers its probe.
    func testAPlainRequestIsSignedInAfterA407() async throws {
        let seen = Counter()
        let proxy = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            let text = String(decoding: head, as: UTF8.self)
            seen.add(text.components(separatedBy: "\r\n").first ?? "")
            let signed = text.contains("Proxy-Authorization: Basic " + Data("user:secret".utf8).base64EncodedString())
            let answer = signed
                ? "HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n"
                : "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"Tailchrome\"\r\nContent-Length: 0\r\n\r\n"
            try? await connection.sendAll(Data(answer.utf8))
            connection.cancel()
        }
        try await proxy.start()
        let relay = ExtensionProxyRelay { challenge in
            challenge.realm == "Tailchrome" ? ProxyCredentials(username: "user", password: "secret") : nil
        }
        relay.rules = try ExtensionProxyRules.read(["mode": "pac_script", "pacScript": [
            "data": "function FindProxyForURL(url, host) { return 'PROXY 127.0.0.1:\(proxy.port)'; }", "mandatory": true]])
        let port = try await start(relay)
        defer { relay.stop() }

        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        try await client.sendAll(Data("CONNECT tailchrome-proxy-auth.invalid:80 HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid:80\r\n\(signIn(relay))\r\n".utf8))
        let (tunnel, _) = try await client.readHead()
        XCTAssertTrue(String(decoding: tunnel, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
        try await client.sendAll(Data("HEAD / HTTP/1.1\r\nHost: tailchrome-proxy-auth.invalid\r\n\r\n".utf8))
        let (answer, _) = try await client.readHead()
        XCTAssertTrue(String(decoding: answer, as: UTF8.self).hasPrefix("HTTP/1.1 204"), String(decoding: answer, as: UTF8.self))
        XCTAssertEqual(seen.all, Array(repeating: "HEAD http://tailchrome-proxy-auth.invalid/ HTTP/1.1", count: 2))
    }

    /// The sign-in goes on a plain request, and only a request whose body
    /// is all here is sent again.
    func testTheSignInGoesOnAPlainRequest() throws {
        let made = try XCTUnwrap(ExtensionProxyRelay.absolute(
            Data("HEAD / HTTP/1.1\r\nHost: h\r\n\r\n".utf8), host: "h", port: 80,
            credentials: ProxyCredentials(username: "u", password: "p")))
        XCTAssertEqual(String(decoding: made, as: UTF8.self),
                       "HEAD http://h/ HTTP/1.1\r\nHost: h\r\nConnection: close\r\nProxy-Authorization: Basic dTpw\r\n\r\n")
        XCTAssertTrue(ExtensionProxyRelay.whole(Data("POST / HTTP/1.1\r\nContent-Length: 3\r\n\r\n".utf8), Data("abc".utf8)))
        XCTAssertFalse(ExtensionProxyRelay.whole(Data("POST / HTTP/1.1\r\nContent-Length: 9\r\n\r\n".utf8), Data("abc".utf8)))
        XCTAssertFalse(ExtensionProxyRelay.whole(Data("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8), Data()))
    }

    /// A client that opens the tunnel to port 80 and then says nothing is
    /// let go, as one that says nothing at all is, and nothing reaches the
    /// proxy.
    func testASilentTunnelToPort80IsLetGo() async throws {
        let seen = Counter()
        let proxy = try Server { connection in
            if let (head, _) = try? await connection.readHead() { seen.add(String(decoding: head, as: UTF8.self)) }
            connection.cancel()
        }
        try await proxy.start()
        let relay = ExtensionProxyRelay()
        relay.headTime = 0.3
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": proxy.port]]])
        let port = try await start(relay)
        defer { relay.stop() }

        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        try await client.sendAll(Data("CONNECT example.com:80 HTTP/1.1\r\nHost: example.com:80\r\n\(signIn(relay))\r\n".utf8))
        let (tunnel, _) = try await client.readHead()
        XCTAssertTrue(String(decoding: tunnel, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
        let started = Date()
        let more = try? await client.receiveSome()
        XCTAssertNil(more ?? nil, "closed")
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertTrue(seen.all.isEmpty)
    }

    func testAnswerToAPlainRequestCloses() throws {
        let closed = String(decoding: ExtensionProxyRelay.closing(Data(
            "HTTP/1.1 200 OK\r\nConnection: keep-alive\r\nKeep-Alive: timeout=5\r\nProxy-Connection: keep-alive\r\nContent-Length: 2\r\n\r\n".utf8)), as: UTF8.self)
        XCTAssertEqual(closed, "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n")
        let upgrade = Data("HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n".utf8)
        XCTAssertEqual(ExtensionProxyRelay.closing(upgrade), upgrade, "a WebSocket keeps its connection")
    }

    /// A plain request sent straight to a server that keeps the connection
    /// open anyway: the client is told to close, so its next request, for
    /// another host, can't go to that server.
    func testAPlainRequestSentStraightIsAnsweredClosing() async throws {
        let seen = Counter()
        let origin = try Server { connection in
            guard let (head, _) = try? await connection.readHead() else { return }
            seen.add(String(decoding: head, as: UTF8.self))
            try? await connection.sendAll(Data("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nConnection: keep-alive\r\nContent-Length: 2\r\n\r\nok".utf8))
            // Kept open, as a server that ignores "Connection: close" would.
            while let more = try? await connection.receiveSome(), !more.isEmpty { seen.add(String(decoding: more, as: UTF8.self)) }
        }
        try await origin.start()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "p.invalid", "port": 8080], "bypassList": ["127.0.0.1"]]])
        let port = try await start(relay)
        defer { relay.stop() }

        let client = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!), using: .tcp)
        defer { client.cancel() }
        try await client.ready(on: .global())
        try await client.sendAll(Data("GET http://127.0.0.1:\(origin.port)/a HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\(signIn(relay))\r\n".utf8))
        let (interim, after) = try await client.readHead()
        XCTAssertTrue(String(decoding: interim, as: UTF8.self).hasPrefix("HTTP/1.1 100"))
        var rest = after
        while rest.range(of: Data("\r\n\r\n".utf8)) == nil, let more = try await client.receiveSome(), !more.isEmpty { rest.append(more) }
        let answer = String(decoding: rest, as: UTF8.self)
        XCTAssertTrue(answer.hasPrefix("HTTP/1.1 200 OK\r\n"), answer)
        XCTAssertTrue(answer.contains("Connection: close\r\n"), answer)
        XCTAssertFalse(answer.contains("keep-alive"), answer)
        XCTAssertEqual(seen.all.first?.components(separatedBy: "\r\n").first, "GET /a HTTP/1.1")
        XCTAssertFalse(seen.all.first?.contains("Proxy-Authorization") ?? true, "the relay's secret stays here")
    }

    func testDirectAndSOCKS5() async throws {
        let echo = try await echo()
        // A SOCKS5 server without sign-in that joins every request to echo.
        let socks = try Server { connection in
            guard let hello = try? await connection.readExactly(3), hello == Data([5, 1, 0]) else { return }
            try? await connection.sendAll(Data([5, 0]))
            guard let head = try? await connection.readExactly(5) else { return }
            _ = try? await connection.readExactly(Int(head[4]) + 2)
            let onward = NWConnection(to: .hostPort(host: "127.0.0.1", port: .init(rawValue: echo.port)!), using: .tcp)
            guard (try? await onward.ready(on: .global())) != nil else { connection.cancel(); return }
            try? await connection.sendAll(Data([5, 0, 0, 1, 127, 0, 0, 1, 0, 0]))
            Task { while let d = try? await connection.receiveSome(), !d.isEmpty { try? await onward.sendAll(d) } }
            while let d = try? await onward.receiveSome(), !d.isEmpty { try? await connection.sendAll(d) }
        }
        try await socks.start()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["scheme": "socks5", "host": "127.0.0.1", "port": socks.port], "bypassList": ["127.0.0.1"]]])
        let port = try await start(relay)
        defer { relay.stop() }
        var (_, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "direct")
        (_, back) = try await ping(through: port, to: "somewhere.example:443", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "through SOCKS5")
    }

    /// 127.0.0.1 is open to every app on this Mac: only Search, signed in
    /// with the relay's secret, is let through.
    func testOnlySearchMayUseTheRelay() async throws {
        let echo = try await echo()
        let seen = Counter()
        let proxy = try await signedProxy(to: echo.port, seen: seen)
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "fixed_servers", "rules": [
            "singleProxy": ["host": "127.0.0.1", "port": proxy.port]]])
        let port = try await start(relay)
        defer { relay.stop() }

        var (status, _) = try await ping(through: port, to: "nas.tail0000.ts.net:443", signIn: "")
        XCTAssertTrue(status.contains("407"), status)
        let stranger = ProxyCredentials(username: ExtensionProxyRelay.username, password: "guess").header + "\r\n"
        (status, _) = try await ping(through: port, to: "nas.tail0000.ts.net:443", signIn: stranger)
        XCTAssertTrue(status.contains("407"), status)
        XCTAssertEqual(seen.all, [], "the extension's proxy is never reached")

        _ = try await ping(through: port, to: "nas.tail0000.ts.net:443", signIn: signIn(relay))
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

    /// An extension's proxy is followed only once its user was told about
    /// it: "proxy" among what they said yes to. One added before Search
    /// asked has its setting kept and is asked about first.
    func testAProxyIsFollowedOnlyOnceItWasAllowed() {
        let before = Installed(id: "a", name: "A", version: "1", enabled: true, fromStore: true, permissions: ["proxy", "site:<all_urls>"])
        let after = Installed(id: "b", name: "B", version: "1", enabled: true, fromStore: true, permissions: ["proxy", "search:proxy"])
        XCTAssertFalse(BrowserProxy.allowed(before))
        XCTAssertTrue(BrowserProxy.allowed(after))
    }

    /// An extension added before Search asked about the proxy hasn't
    /// "search:proxy", so an update or reload isn't asking for more for it,
    /// and saying yes to one doesn't turn the proxy on: the proxy question
    /// alone does.
    func testAnUpdateIsntHeldForTheProxyQuestion() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("extensions need macOS 15.4") }
        let wants = ["proxy", "search:proxy", "site:<all_urls>"]
        XCTAssertEqual(Extensions.unasked(wants, had: ["proxy", "site:<all_urls>"]), ["proxy", "site:<all_urls>"])
        XCTAssertEqual(Extensions.unasked(wants, had: ["proxy", "search:proxy", "site:<all_urls>"]), wants)
        XCTAssertEqual(Extensions.unasked(["tabs"], had: []), ["tabs"])
    }

    /// A no is kept, so the extension isn't asked at every launch, until
    /// it is removed.
    func testANoIsKeptUntilTheExtensionIsRemoved() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "proxy-declined-\(UUID().uuidString)"))
        XCTAssertFalse(BrowserProxy.declined("a", in: defaults))
        BrowserProxy.decline("a", in: defaults)
        BrowserProxy.decline("a", in: defaults)
        XCTAssertTrue(BrowserProxy.declined("a", in: defaults))
        XCTAssertFalse(BrowserProxy.declined("b", in: defaults))
        BrowserProxy.forgetDeclined("a", in: defaults)
        XCTAssertFalse(BrowserProxy.declined("a", in: defaults))
        XCTAssertNil(defaults.stringArray(forKey: "extensions.proxy.declined"))
    }

    /// A private tab's sign-in is only let through while the extension is
    /// let into private tabs.
    func testPrivateTabsGetThroughOnlyWhenLetIn() async throws {
        let echo = try await echo()
        let relay = ExtensionProxyRelay()
        relay.rules = try ExtensionProxyRules.read(["mode": "direct"])
        let port = try await start(relay)
        defer { relay.stop() }
        var (status, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay, private: true))
        XCTAssertTrue(status.contains("403"), status)
        (status, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay))
        XCTAssertEqual(back, "ping", "an ordinary tab's")
        relay.privateLetIn = true
        (status, back) = try await ping(through: port, to: "127.0.0.1:\(echo.port)", signIn: signIn(relay, private: true))
        XCTAssertEqual(back, "ping", status)
    }

    func testTheSecretIsComparedWhole() {
        XCTAssertTrue(ExtensionProxyRelay.same("abc", "abc"))
        XCTAssertFalse(ExtensionProxyRelay.same("abc", "abd"))
        XCTAssertFalse(ExtensionProxyRelay.same("abc", "abcd"))
    }
}
