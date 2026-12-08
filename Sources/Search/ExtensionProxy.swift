import Foundation
import Network

// chrome.proxy.settings, acted on.
//
// An extension that sets the browser's proxy (Tailchrome, a VPN's, a
// proxy switcher) used to have the value kept and read back as its own, and
// nothing else: every page went straight out. Tailchrome had it worse: it
// waits for a request through its helper to be challenged with a 407 and
// answered by its own webRequest.onAuthRequired, and with no request
// ever reaching the helper it sat at "Preparing helper authentication"
// for good.
//
// WebKit takes a proxy per data store, and only an HTTP CONNECT or SOCKS5
// one with a fixed address: no PAC script, no rules per host. So when an
// extension is in control, every store and every session Search makes is
// pointed at a relay on this Mac (127.0.0.1, a port of the system's
// choosing), and the relay reads the extension's rules for each connection
// — its PAC script, or its fixed_servers and bypass list — and goes out
// directly, through an HTTP proxy with CONNECT (over TLS for an HTTPS one,
// as NordVPN's are), or through a SOCKS5 one, as they say. A proxy that
// asks for a sign-in (407) is answered by the extension's own
// onAuthRequired listeners, as Chrome asks them, over a native port its
// worker opens (ExtensionProxyAuth.swift).
//
// The proxy set in Settings › Privacy wins over an extension's: someone who
// typed one in asked for it, and the extension is told the setting is
// "not_controllable", as Chrome tells it when a policy holds the proxy.
// Among extensions, the last installed of those that set one is in control,
// as in Chrome. This Mac itself (localhost, 127.0.0.0/8, ::1) stays
// direct, as Chrome keeps it, unless the bypass list says "<-loopback>".
//
// The relay is a way into whatever the extension's proxy reaches, already
// signed in, and 127.0.0.1 is open to every app on this Mac. So WebKit
// signs in to it with a secret made at each launch, checked before
// anything else is read, and anything else is turned away with a 407. Its
// port is its own (no port reuse), so no other process can listen beside
// it. A private tab's store has a secret of its own, so the relay knows
// which requests came from one: private tabs go through an extension's
// proxy only when that extension is let into them, as in Chrome, and the
// relay turns a private tab's request away (403) otherwise. While the
// relay isn't listening (at launch, or if it can't), stores are pointed at
// a port that refuses: a VPN's rules are never gone around.
//
// A PAC script is the extension's code, run for every connection, so it
// runs outside Search, in a web page of its own that can load nothing
// (ExtensionPAC.swift), and is stopped by the clock. A video call is not
// carried: WebRTC sends its own traffic over UDP, and Settings says so.

/// One way out for a connection, as a PAC result or fixed_servers names it.
enum ProxyRoute: Equatable {
    case direct
    case http(String, UInt16)
    case https(String, UInt16)
    case socks5(String, UInt16)

    /// An HTTP proxy's address, and whether it is reached over TLS.
    var httpProxy: (host: String, port: UInt16, secure: Bool)? {
        switch self {
        case .http(let host, let port): return (host, port, false)
        case .https(let host, let port): return (host, port, true)
        default: return nil
        }
    }

    /// A PAC script's answer: "PROXY a:1; SOCKS5 b:2; DIRECT". Entries
    /// Search can't follow (QUIC, SOCKS4 proxies) are left out, so the
    /// next one is tried as Chrome tries the next when one fails. An answer
    /// with nothing usable in it is no way out at all, not direct: a script
    /// that only names a proxy meant everything to go through one.
    static func parse(pac answer: String) -> [ProxyRoute] {
        answer.split(separator: ";").compactMap { item -> ProxyRoute? in
            let words = item.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let kind = words.first?.uppercased() else { return nil }
            if kind == "DIRECT" { return .direct }
            let implied: UInt16 = kind.hasPrefix("SOCKS") ? 1080 : kind == "HTTPS" ? 443 : 80
            guard words.count >= 2, let (host, port) = hostPort(words[1], defaultPort: implied) else { return nil }
            switch kind {
            case "PROXY", "HTTP": return .http(host, port)
            case "HTTPS": return .https(host, port)
            case "SOCKS", "SOCKS5": return .socks5(host, port)
            default: return nil
            }
        }
    }

    /// "host:port", "[::1]:8080" or a bare host.
    static func hostPort(_ text: String, defaultPort: UInt16) -> (String, UInt16)? {
        var host = text, port = defaultPort
        if host.hasPrefix("[") {
            guard let close = host.firstIndex(of: "]") else { return nil }
            let rest = host[host.index(after: close)...]
            if rest.hasPrefix(":") { guard let p = UInt16(rest.dropFirst()), p > 0 else { return nil }; port = p }
            else if !rest.isEmpty { return nil }
            host = String(host[host.index(after: host.startIndex)..<close])
        } else if let colon = host.lastIndex(of: ":"), host.firstIndex(of: ":") == colon {
            guard let p = UInt16(host[host.index(after: colon)...]), p > 0 else { return nil }
            port = p
            host = String(host[..<colon])
        }
        guard usable(host: host) else { return nil }
        return (host, port)
    }

    /// A host is a name or an address, nothing else: no space, slash or @,
    /// and no longer than a name can be.
    static func usable(host: String) -> Bool {
        !host.isEmpty && host.utf8.count <= 255 && !host.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "@" })
    }

    /// "host", "host:8080" or "[::1]:8080": the port left out when it is
    /// the one the scheme implies.
    static func authority(_ host: String, _ port: UInt16, implied: UInt16? = nil) -> String {
        (host.contains(":") ? "[\(host)]" : host) + (port == implied ? "" : ":\(port)")
    }
}

/// What an extension set with chrome.proxy.settings.set, read once when it
/// is set. Nil for "system" (Search's own settings apply) and for a value
/// that can't be followed.
struct ExtensionProxyRules: @unchecked Sendable {
    enum Kind {
        case direct
        case fixed(single: ProxyRoute?, http: ProxyRoute?, https: ProxyRoute?, fallback: ProxyRoute?, bypass: [String])
        case pac(PACScript)
    }

    let kind: Kind
    /// A PAC script that fails stops everything, rather than going direct.
    let mandatory: Bool

    /// Why a value is refused, for chrome.runtime.lastError.
    struct Refused: Error, LocalizedError {
        let why: String
        var errorDescription: String? { why }
    }

    /// Throws for a value Search can't act on, so the extension hears so at
    /// once instead of believing it is in control; nil for "system".
    static func read(_ value: Any?) throws -> ExtensionProxyRules? {
        guard let value = value as? [String: Any] else { return nil }
        switch value["mode"] as? String ?? "" {
        case "system", "auto_detect":
            return nil
        case "direct":
            return ExtensionProxyRules(kind: .direct, mandatory: false)
        case "fixed_servers":
            let rules = value["rules"] as? [String: Any] ?? [:]
            func server(_ key: String) -> ProxyRoute? {
                guard let entry = rules[key] as? [String: Any], let host = entry["host"] as? String, !host.isEmpty else { return nil }
                let scheme = (entry["scheme"] as? String ?? "http").lowercased()
                // A port outside 1–65535 is refused, never clamped to
                // another one; a host is a name or an address, nothing else.
                let given = entry["port"].map { ($0 as? NSNumber)?.intValue ?? -1 }
                if let given, !(1...65535).contains(given) { return nil }
                guard ProxyRoute.usable(host: host) else { return nil }
                switch scheme {
                case "http": return .http(host, UInt16(given ?? 80))
                case "https": return .https(host, UInt16(given ?? 443))
                case "socks5": return .socks5(host, UInt16(given ?? 1080))
                default: return nil
                }
            }
            let named = ["singleProxy", "proxyForHttp", "proxyForHttps", "fallbackProxy"].filter { rules[$0] != nil }
            let single = server("singleProxy"), http = server("proxyForHttp"), https = server("proxyForHttps"), fallback = server("fallbackProxy")
            if named.isEmpty || [single, http, https, fallback].allSatisfy({ $0 == nil }) {
                throw Refused(why: "Search can use an HTTP or SOCKS5 proxy, and none was given.")
            }
            // Any one named that can't be followed is refused too, rather
            // than its connections quietly taking another way out.
            if let bad = named.first(where: { server($0) == nil }) {
                throw Refused(why: "Search can't use the proxy given for \(bad): an HTTP or SOCKS5 server with a port from 1 to 65535.")
            }
            let bypass = (rules["bypassList"] as? [Any] ?? []).compactMap { $0 as? String }
            return ExtensionProxyRules(kind: .fixed(single: single, http: http, https: https, fallback: fallback, bypass: bypass), mandatory: false)
        case "pac_script":
            let pac = value["pacScript"] as? [String: Any] ?? [:]
            var data = pac["data"] as? String
            if data == nil, let address = pac["url"] as? String, address.hasPrefix("data:") {
                // Base64 is a third longer than what it holds: one this
                // long is too big however it's written.
                guard address.utf8.count <= PACScript.largest * 2 else { throw Refused(why: PACScript.tooBig) }
                if let url = URL(string: address), let bytes = try? Data(contentsOf: url) {
                    data = String(data: bytes, encoding: .utf8)
                }
            }
            guard let script = data, !script.isEmpty else {
                throw Refused(why: "Search runs a PAC script given as pacScript.data; one at a web address isn't fetched.")
            }
            guard script.utf8.count <= PACScript.largest else { throw Refused(why: PACScript.tooBig) }
            return ExtensionProxyRules(kind: .pac(PACScript(script)), mandatory: pac["mandatory"] as? Bool ?? false)
        default:
            throw Refused(why: "Unknown proxy mode.")
        }
    }

    /// Checks a value chrome.proxy.settings.set is given, before it is
    /// kept: what read(_:) refuses is refused. fixed_servers is followed
    /// now, so a well-formed one is kept, as "system", "auto_detect" and
    /// "direct" are.
    static func checkWhenSet(_ value: Any?) throws {
        _ = try read(value)
    }

    /// The ways out for one connection, in the order to try them. `url` is
    /// what Chrome hands a PAC script: for https, the scheme and host alone.
    func routes(url: String, host: String) async -> [ProxyRoute] {
        switch kind {
        case .direct:
            return [.direct]
        case .fixed(let single, let http, let https, let fallback, let bypass):
            if Self.bypassed(host, by: bypass) { return [.direct] }
            if let single { return [single] }
            let plain = http ?? fallback, secure = https ?? fallback
            // A CONNECT doesn't say its scheme, only its port: what goes
            // through it may be http or https whatever the port. So when
            // the two ways differ, the one that is set is taken, never
            // direct; with both set, an http:// address (a CONNECT to port
            // 80) is http's, port 443 https's, and any other port refused.
            if plain == secure { return [plain ?? .direct] }
            guard let plain else { return [secure!] }
            guard let secure else { return [plain] }
            let address = URLComponents(string: url)
            if address?.scheme == "http" { return [plain] }
            return (address?.port ?? 443) == 443 ? [secure] : []
        case .pac(let script):
            // This Mac itself stays direct here too, as in Chrome.
            if Self.loopback(host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))) { return [.direct] }
            switch await script.ask(url: url, host: host) {
            case .answer(let text):
                return ProxyRoute.parse(pac: text)
            case .failed:
                return mandatory ? [] : [.direct]
            case .stopped:
                // Chrome goes direct when an optional script fails, but
                // one stopped by the clock may be a VPN's that hung: going
                // direct then would go around it.
                return []
            }
        }
    }

    /// A fixed_servers bypass list: "<local>" for plain names, a CIDR block,
    /// or a host with * wildcards ("*.example.com", "example.com"); a scheme
    /// or port on an entry is ignored rather than making it match nothing.
    static func bypassed(_ rawHost: String, by list: [String]) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        // This Mac itself stays direct, as Chrome keeps it, unless the list
        // says "<-loopback>".
        if !list.contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "<-loopback>" }), loopback(host) { return true }
        for raw in list {
            var entry = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if entry == "<local>" { if !host.contains(".") && !host.contains(":") { return true }; continue }
            if entry == "<-loopback>" { continue }
            if let scheme = entry.range(of: "://") { entry = String(entry[scheme.upperBound...]) }
            if entry.contains("/"), let block = CIDR(entry) { if block.contains(host) { return true }; continue }
            if let colon = entry.lastIndex(of: ":"), entry.firstIndex(of: ":") == colon { entry = String(entry[..<colon]) }
            entry = entry.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if entry.hasPrefix(".") { entry = "*" + entry }
            if Self.glob(entry, host) { return true }
            // "*.example.com" leaves out example.com itself in a glob; Chrome
            // counts the domain too.
            if entry.hasPrefix("*."), host == String(entry.dropFirst(2)) { return true }
        }
        return false
    }

    /// localhost, a name under .localhost, 127.0.0.0/8 or ::1.
    static func loopback(_ host: String) -> Bool {
        host == "localhost" || host.hasSuffix(".localhost") || CIDR("127.0.0.0/8")!.contains(host) || CIDR("::1/128")!.contains(host)
    }

    /// Shell-style * and ? against a whole string, as a bypass entry's wildcards read.
    static func glob(_ pattern: String, _ text: String) -> Bool {
        let p = Array(pattern), t = Array(text)
        var pi = 0, ti = 0, star = -1, mark = 0
        while ti < t.count {
            if pi < p.count, p[pi] == "?" || p[pi] == t[ti] { pi += 1; ti += 1 }
            else if pi < p.count, p[pi] == "*" { star = pi; mark = ti; pi += 1 }
            else if star >= 0 { pi = star + 1; mark += 1; ti = mark }
            else { return false }
        }
        while pi < p.count, p[pi] == "*" { pi += 1 }
        return pi == p.count
    }

    /// An address block, v4 or v6.
    struct CIDR {
        let bytes: [UInt8]
        let bits: Int

        init?(_ text: String) {
            let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2, let bits = Int(parts[1]), let bytes = CIDR.address(parts[0]) else { return nil }
            guard bits >= 0, bits <= bytes.count * 8 else { return nil }
            self.bytes = bytes
            self.bits = bits
        }

        static func address(_ text: String) -> [UInt8]? {
            let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            var v4 = in_addr()
            if inet_pton(AF_INET, bare, &v4) == 1 { return withUnsafeBytes(of: v4) { Array($0) } }
            var v6 = in6_addr()
            if inet_pton(AF_INET6, bare, &v6) == 1 { return withUnsafeBytes(of: v6) { Array($0) } }
            return nil
        }

        func contains(_ host: String) -> Bool {
            guard let other = CIDR.address(host), other.count == bytes.count else { return false }
            var left = bits
            for (a, b) in zip(bytes, other) where left > 0 {
                let mask: UInt8 = left >= 8 ? 0xff : ~(0xff >> UInt8(left))
                if a & mask != b & mask { return false }
                left -= 8
            }
            return true
        }
    }
}

// MARK: - the relay

/// A proxy's sign-in, as onAuthRequired answers one.
struct ProxyCredentials: Equatable, Sendable {
    let username: String
    let password: String

    var header: String {
        "Proxy-Authorization: Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }
}

/// What the relay asks when a proxy wants a sign-in.
struct ProxyChallenge: Sendable {
    let url: String
    let method: String
    let proxyHost: String
    let proxyPort: UInt16
    let realm: String
    let scheme: String
    /// From a private tab: only extensions let into them may hear of it.
    var inPrivate = false
}

/// The proxy every store and session is pointed at while an extension holds
/// the proxy. It speaks just enough HTTP to read where a connection is for
/// — CONNECT host:port, or a plain request with its full address — then
/// asks the rules and joins the two ends.
final class ExtensionProxyRelay: @unchecked Sendable {
    private let queue = DispatchQueue(label: "search.proxy-relay")
    private let lock = NSLock()
    private var listener: NWListener?
    private var current: ExtensionProxyRules?
    private var credentials: [String: ProxyCredentials] = [:]
    private var live: [ObjectIdentifier: NWConnection] = [:]
    /// Connections that haven't signed in yet, oldest first, with when
    /// each came.
    private var waiting: [(connection: NWConnection, since: Date)] = []
    /// How long a connection has to send its request. WebKit sends it at
    /// once; anyone else on this Mac who connects and says nothing is let
    /// go after this.
    var headTime: TimeInterval = 10
    /// Each connection not yet signed in holds a file descriptor, and anyone
    /// on this Mac may open them. Past `mostWaiting`, a newcomer lets go of
    /// the ones that have said nothing for `silentFor`: WebKit's request
    /// comes at once, so a burst of its own (a page with many hosts, tabs
    /// coming back) is never cut short. Past `mostAtAll`, a newcomer is
    /// turned away, so whoever opens them faster than that can't run Search
    /// out of file descriptors either.
    var mostWaiting = 64
    var mostAtAll = 512
    var silentFor: TimeInterval = 1
    /// Asked when a proxy answers 407; nil means no sign-in.
    let authenticate: @Sendable (ProxyChallenge) async -> ProxyCredentials?
    /// What WebKit signs in to the relay with (see the top of this file):
    /// one secret for ordinary tabs, one for private tabs.
    static let username = "search"
    let secret = UUID().uuidString
    let privateSecret = UUID().uuidString
    private var lettingPrivate = false

    /// Whether the extension in control is let into private tabs: if not,
    /// a request signed in with the private tabs' secret is turned away.
    var privateLetIn: Bool {
        get { lock.withLock { lettingPrivate } }
        set { lock.withLock { lettingPrivate = newValue } }
    }

    init(authenticate: @escaping @Sendable (ProxyChallenge) async -> ProxyCredentials? = { _ in nil }) {
        self.authenticate = authenticate
    }

    /// Sign-ins are kept across a change of rules: they are kept by proxy,
    /// and one a proxy turns down is forgotten and asked for again.
    /// Tailchrome sets its rules again each time its state changes, and
    /// its helper would otherwise be signed in to over and over.
    var rules: ExtensionProxyRules? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    /// When another extension takes over the proxy: what the last one
    /// signed in to isn't the new one's to use.
    func forgetSignIns() {
        lock.withLock { credentials = [:] }
    }

    /// Which of Search's own sign-ins a request carries: false for an
    /// ordinary tab's, true for a private tab's, nil for neither.
    func signedIn(_ head: Data) -> Bool? {
        let text = String(decoding: head, as: UTF8.self)
        for line in text.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("proxy-authorization:") {
            let given = "Proxy-Authorization: " + line.dropFirst("proxy-authorization:".count).trimmingCharacters(in: .whitespaces)
            if Self.same(given, ProxyCredentials(username: Self.username, password: secret).header) { return false }
            if Self.same(given, ProxyCredentials(username: Self.username, password: privateSecret).header) { return true }
        }
        return nil
    }

    /// Compared byte for byte without stopping at the first difference, so
    /// how long a wrong guess takes says nothing about the secret.
    static func same(_ a: String, _ b: String) -> Bool {
        let (x, y) = (Array(a.utf8), Array(b.utf8))
        guard x.count == y.count else { return false }
        return zip(x, y).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// Starts listening on 127.0.0.1 and says the port once it is known.
    func start(ready: @escaping @Sendable (UInt16?) -> Void) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: parameters) else { ready(nil); return }
        self.listener = listener
        let told = Once()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: told.run { ready(listener.port?.rawValue) }
            case .failed, .cancelled: told.run { ready(nil) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        let open = lock.withLock { () -> [NWConnection] in
            defer { live = [:]; waiting = [] }
            return Array(live.values)
        }
        open.forEach { $0.cancel() }
    }

    private func hold(_ connection: NWConnection) {
        lock.withLock { live[ObjectIdentifier(connection)] = connection }
    }

    private func drop(_ connection: NWConnection) {
        lock.withLock {
            live[ObjectIdentifier(connection)] = nil
            waiting.removeAll { $0.connection === connection }
        }
        connection.cancel()
    }

    /// How many connections haven't signed in yet.
    var waitingCount: Int { lock.withLock { waiting.count } }

    /// Answers the client with a status of the relay's own and lets it go.
    private func refuse(_ client: NWConnection, _ status: String, also: String = "") async {
        try? await client.sendAll(Data("HTTP/1.1 \(status)\r\n\(also)Connection: close\r\nContent-Length: 0\r\n\r\n".utf8))
        drop(client)
    }

    private func accept(_ client: NWConnection) {
        let now = Date()
        let (welcome, silent) = lock.withLock { () -> (Bool, [NWConnection]) in
            var silent: [NWConnection] = []
            while waiting.count >= mostWaiting, let oldest = waiting.first, now.timeIntervalSince(oldest.since) >= silentFor {
                silent.append(waiting.removeFirst().connection)
            }
            guard waiting.count < mostAtAll else { return (false, silent) }
            waiting.append((client, now))
            return (true, silent)
        }
        silent.forEach(drop)
        guard welcome else { client.cancel(); return }
        hold(client)
        client.start(queue: queue)
        Task { await self.serve(client) }
    }

    /// One request's head, read.
    struct Head {
        let method: String
        let host: String
        let port: UInt16
        /// What the PAC script is given.
        let url: String
        /// For a plain request: the head to send on, in origin form, without
        /// the Proxy- headers that were for this relay.
        let forward: Data?
        /// Signed in with a private tab's secret.
        var inPrivate = false

        static func read(_ data: Data) -> Head? {
            guard let text = String(data: data, encoding: .isoLatin1) else { return nil }
            var lines = text.components(separatedBy: "\r\n")
            let request = lines.first?.split(separator: " ").map(String.init) ?? []
            guard request.count == 3, ["HTTP/1.1", "HTTP/1.0"].contains(request[2]) else { return nil }
            let method = request[0].uppercased(), target = request[1]
            if method == "CONNECT" {
                guard let (host, port) = ProxyRoute.hostPort(target, defaultPort: 443) else { return nil }
                let implied: UInt16 = port == 80 ? 80 : 443
                let url = (port == 80 ? "http://" : "https://") + ProxyRoute.authority(host, port, implied: implied) + "/"
                return Head(method: method, host: host, port: port, url: url, forward: nil)
            }
            guard let address = URLComponents(string: target), address.scheme?.lowercased() == "http",
                  let host = address.host, !host.isEmpty else { return nil }
            let port = UInt16(clamping: address.port ?? 80)
            var path = address.percentEncodedPath.isEmpty ? "/" : address.percentEncodedPath
            if let query = address.percentEncodedQuery { path += "?" + query }
            lines[0] = "\(request[0]) \(path) \(request[2])"
            // One request per connection, as inside a tunnel to port 80: the
            // client's next request on a kept-alive connection could be for
            // another host, which would go where the rules sent this one.
            let upgrade = lines.contains { $0.lowercased().hasPrefix("upgrade:") }
            lines = lines.filter { line in
                let name = line.lowercased()
                return !name.hasPrefix("proxy-") && (upgrade || !(name.hasPrefix("connection:") || name.hasPrefix("keep-alive:")))
            }
            while lines.last == "" { lines.removeLast() }
            if !upgrade { lines.append("Connection: close") }
            lines += ["", ""]
            let url = "http://" + ProxyRoute.authority(host, port, implied: 80) + path
            return Head(method: method, host: host, port: port, url: url,
                        forward: lines.joined(separator: "\r\n").data(using: .isoLatin1))
        }

        /// The request inside a tunnel to port 80, read as one sent straight,
        /// for the CONNECT's own host and port only.
        static func inside(_ data: Data, host: String, port: UInt16) -> Head? {
            guard let text = String(data: data, encoding: .isoLatin1) else { return nil }
            var lines = text.components(separatedBy: "\r\n")
            var request = lines.first?.split(separator: " ").map(String.init) ?? []
            guard request.count == 3 else { return nil }
            if request[1].hasPrefix("/") { request[1] = "http://" + ProxyRoute.authority(host, port, implied: 80) + request[1] }
            lines[0] = request.joined(separator: " ")
            guard let absolute = lines.joined(separator: "\r\n").data(using: .isoLatin1),
                  let head = read(absolute), head.method != "CONNECT",
                  head.host.lowercased() == host.lowercased(), head.port == port else { return nil }
            return head
        }
    }

    private func serve(_ client: NWConnection) async {
        // A client that opens a connection and says nothing is let go.
        let said = Once()
        queue.asyncAfter(deadline: .now() + headTime) { [weak self] in said.run { self?.drop(client) } }
        let read = try? await client.readHead()
        said.run {}
        guard let (headData, after) = read else {
            await refuse(client, "400 Bad Request")
            return
        }
        // The sign-in comes first: a stranger hears 407 whatever it sent.
        guard let inPrivate = signedIn(headData) else {
            await refuse(client, "407 Proxy Authentication Required", also: "Proxy-Authenticate: Basic realm=\"Search\"\r\n")
            return
        }
        // A private tab's store is only given the relay when the extension
        // is let into private tabs; one that comes anyway is turned away.
        if inPrivate, !privateLetIn {
            await refuse(client, "403 Forbidden")
            return
        }
        lock.withLock { waiting.removeAll { $0.connection === client } }
        guard var head = Head.read(headData) else {
            await refuse(client, "400 Bad Request")
            return
        }
        var rest = after
        // A tunnel to port 80 is an http:// page. Chrome hands a PAC script
        // its whole address, and Tailchrome's sends only its probe, by it,
        // to its helper: so the request inside is read first, in the time
        // the CONNECT had, and goes on as one sent straight.
        if head.forward == nil, head.port == 80 {
            do {
                try await client.sendAll(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
                var read = Self.split(rest)
                if rest.range(of: Data("\r\n\r\n".utf8)) == nil {
                    try await answered(client) { read = try await client.readHead(after: rest) }
                }
                guard let inside = Head.inside(read.0, host: head.host, port: head.port) else {
                    await refuse(client, "400 Bad Request")
                    return
                }
                (head, rest) = (inside, read.1)
            } catch {
                drop(client)
                return
            }
        }
        head.inPrivate = inPrivate
        // No rules is no way out, not direct: the relay is only listened to
        // while an extension's proxy is followed.
        let routes = await rules?.routes(url: head.url, host: head.host) ?? []
        // A plain http:// address goes to an HTTP proxy as Chrome sends it:
        // the request itself, its full address on the first line, not a
        // tunnel. Some proxies only take port 443 through a tunnel, and
        // Tailchrome's helper answers its sign-in probe
        // (http://tailchrome-proxy-auth.invalid/) only when asked that way.
        let plain = head.forward != nil
        var upstream: NWConnection?
        var refusal = "502 Bad Gateway"
        for route in routes {
            do {
                if plain, let proxy = route.httpProxy {
                    try await relayPlain(client, head: head, rest: rest, proxy: proxy)
                    return
                }
                upstream = try await open(route, to: head)
                break
            } catch let error as Refusal {
                refusal = error.status
            } catch {
                continue
            }
        }
        guard let upstream else {
            await refuse(client, refusal)
            return
        }
        hold(upstream)
        do {
            if let forward = head.forward {
                try await upstream.sendAll(forward + rest)
                try await passAnswer(from: upstream, to: client)
            } else {
                try await client.sendAll(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
                if !rest.isEmpty { try await upstream.sendAll(rest) }
            }
        } catch {
            drop(client); drop(upstream)
            return
        }
        join(client, upstream)
    }

    /// One plain HTTP request through an HTTP proxy, in absolute form, sent
    /// straight or read from inside a tunnel to port 80. The request goes
    /// with "Connection: close", so the next one on the same connection —
    /// which would come in origin form — comes on a new connection instead.
    /// Throws, so the next route is tried, only while nothing has been said
    /// to the client yet.
    private func relayPlain(_ client: NWConnection, head: Head, rest: Data,
                            proxy: (host: String, port: UInt16, secure: Bool)) async throws {
        let (host, port) = (proxy.host, proxy.port)
        let key = Self.signInKey(host, port, secure: proxy.secure, inPrivate: head.inPrivate)
        let endpoint = try Self.endpoint(host, port)
        let using = Self.parameters(secure: proxy.secure)
        var connection = NWConnection(to: endpoint, using: using)
        do { try await connection.ready(on: queue) } catch { connection.cancel(); throw error }
        let (request, body) = (head.forward ?? Data(), rest)
        var asked = 0
        while true {
            guard let sent = Self.absolute(request, host: head.host, port: head.port, credentials: credential(key)) else {
                connection.cancel()
                await refuse(client, "400 Bad Request")
                return
            }
            do {
                try await connection.sendAll(sent + body)
                let (answer, after) = try await connection.readHead()
                // Asked again only for a request whose body is all here: one
                // still arriving can't be sent twice.
                if Self.status(answer) == 407, Self.whole(request, body),
                   await signIn(after: answer, to: host, port, secure: proxy.secure, for: head, method: Self.method(request), asked: &asked) {
                    connection.cancel()
                    connection = NWConnection(to: endpoint, using: using)
                    try await connection.ready(on: queue)
                    continue
                }
                try await passAnswer(from: connection, to: client, read: (answer, after))
            } catch {
                connection.cancel(); drop(client)
                return
            }
            hold(connection)
            join(client, connection)
            return
        }
    }

    /// The answer to a plain request, passed on told to close. The request
    /// went with "Connection: close", but the server or proxy at the other
    /// end may keep the connection open all the same, and a client told
    /// nothing would send its next request, for any host, cookies and all,
    /// on to where the rules sent this one. Interim answers (100 Continue)
    /// go as they are, the final one closing; a 101 switches to a WebSocket
    /// and keeps its connection.
    private func passAnswer(from upstream: NWConnection, to client: NWConnection, read: (Data, Data)? = nil) async throws {
        var (answer, after) = if let read { read } else { try await upstream.readHead() }
        for _ in 0..<8 {
            let status = Self.status(answer)
            guard (100..<200).contains(status), status != 101 else { break }
            try await client.sendAll(answer)
            if after.range(of: Data("\r\n\r\n".utf8)) != nil {
                (answer, after) = Self.split(after)
            } else {
                (answer, after) = try await upstream.readHead(after: after)
            }
        }
        try await client.sendAll(Self.closing(answer) + after)
    }

    /// An answer's head with "Connection: close" in place of whatever it
    /// said about the connection; a 101 left as it is.
    static func closing(_ answer: Data) -> Data {
        guard status(answer) != 101, let text = String(data: answer, encoding: .isoLatin1) else { return answer }
        var lines = text.components(separatedBy: "\r\n")
        while lines.last == "" { lines.removeLast() }
        guard let first = lines.first else { return answer }
        let kept = lines.dropFirst().filter { line in
            let name = line.lowercased()
            return !(name.hasPrefix("connection:") || name.hasPrefix("keep-alive:") || name.hasPrefix("proxy-connection:"))
        }
        return ([first] + kept + ["Connection: close", "", ""]).joined(separator: "\r\n").data(using: .isoLatin1) ?? answer
    }

    /// A head and what came after its blank line.
    static func split(_ data: Data) -> (Data, Data) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return (data, Data()) }
        return (data.subdata(in: data.startIndex..<end.upperBound), data.subdata(in: end.upperBound..<data.endIndex))
    }

    static func method(_ request: Data) -> String {
        String(data: request.prefix(16), encoding: .isoLatin1)?.split(separator: " ").first.map(String.init) ?? "GET"
    }

    /// Whether a request's body has all arrived: none, or Content-Length of
    /// it here. A chunked one is never whole in advance.
    static func whole(_ request: Data, _ body: Data) -> Bool {
        let text = String(data: request, encoding: .isoLatin1)?.lowercased() ?? ""
        if text.contains("transfer-encoding:") { return false }
        for line in text.components(separatedBy: "\r\n") where line.hasPrefix("content-length:") {
            return Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0 <= body.count
        }
        return true
    }

    /// An origin-form request head made absolute for a proxy: its full
    /// address on the first line, the sign-in if there is one, and
    /// "Connection: close" unless it asks for an upgrade (a WebSocket).
    static func absolute(_ request: Data, host: String, port: UInt16, credentials: ProxyCredentials? = nil) -> Data? {
        guard let text = String(data: request, encoding: .isoLatin1) else { return nil }
        var lines = text.components(separatedBy: "\r\n")
        while lines.last == "" { lines.removeLast() }
        let first = lines.first?.split(separator: " ").map(String.init) ?? []
        guard first.count == 3, ["HTTP/1.1", "HTTP/1.0"].contains(first[2]) else { return nil }
        // The rules were asked about the CONNECT's host: a request inside
        // its tunnel for another one would go where they never said.
        if first[1].hasPrefix("http://") {
            guard let address = URLComponents(string: first[1]), address.host?.lowercased() == host.lowercased(),
                  UInt16(clamping: address.port ?? 80) == port else { return nil }
        } else if !first[1].hasPrefix("/") {
            return nil
        }
        let target = first[1].hasPrefix("/") ? "http://" + ProxyRoute.authority(host, port, implied: 80) + first[1] : first[1]
        let upgrade = lines.contains { $0.lowercased().hasPrefix("upgrade:") }
        var out = ["\(first[0]) \(target) \(first[2])"]
        for line in lines.dropFirst() {
            let name = line.lowercased()
            if name.hasPrefix("proxy-") { continue }
            if !upgrade, name.hasPrefix("connection:") || name.hasPrefix("keep-alive:") { continue }
            out.append(line)
        }
        if !upgrade { out.append("Connection: close") }
        if let credentials { out.append(credentials.header) }
        return (out.joined(separator: "\r\n") + "\r\n\r\n").data(using: .isoLatin1)
    }

    /// Where a sign-in to a proxy is kept: a private tab's apart from an
    /// ordinary one's, as Chrome keeps an incognito profile's, so one given
    /// in a private tab is never sent for an ordinary tab, or the other way.
    /// One given over TLS is kept apart too, never sent in the clear.
    static func signInKey(_ host: String, _ port: UInt16, secure: Bool = false, inPrivate: Bool) -> String {
        (inPrivate ? "private " : "") + (secure ? "https://" : "") + "\(host.lowercased()):\(port)"
    }

    private func credential(_ key: String) -> ProxyCredentials? {
        lock.withLock { credentials[key] }
    }

    private func keep(_ given: ProxyCredentials?, for key: String) {
        lock.withLock { credentials[key] = given }
    }

    /// After a proxy's 407: the sign-in it turned down is forgotten, and the
    /// listeners asked for one, twice per request at most, as Chrome stops
    /// asking after the same request fails again. True when one was given.
    private func signIn(after answer: Data, to host: String, _ port: UInt16, secure: Bool, for head: Head,
                        method: String, asked: inout Int) async -> Bool {
        let key = Self.signInKey(host, port, secure: secure, inPrivate: head.inPrivate)
        keep(nil, for: key)
        guard asked < 2 else { return false }
        let (scheme, realm) = Self.challenge(answer)
        // Only Basic is sent: a password asked for by Digest or NTLM would
        // otherwise go in the clear to where it was never to be sent so.
        guard scheme == "basic" else { return false }
        let challenge = ProxyChallenge(url: head.url, method: method, proxyHost: host, proxyPort: port, realm: realm,
                                       scheme: scheme, inPrivate: head.inPrivate)
        guard let given = await authenticate(challenge) else { return false }
        asked += 1
        keep(given, for: key)
        return true
    }

    /// A proxy's answer the client should see instead of a 502: a sign-in
    /// nobody could give is a 407.
    struct Refusal: Error { let status: String }

    private func open(_ route: ProxyRoute, to head: Head) async throws -> NWConnection {
        switch route {
        case .direct:
            let connection = NWConnection(to: try Self.endpoint(head.host, head.port), using: .tcp)
            do { try await connection.ready(on: queue) } catch { connection.cancel(); throw error }
            return connection
        case .socks5(let host, let port):
            let connection = NWConnection(to: try Self.endpoint(host, port), using: .tcp)
            do {
                try await connection.ready(on: queue)
                try await answered(connection) { try await Self.socks5(connection, to: head.host, port: head.port) }
                return connection
            } catch {
                connection.cancel()
                throw error
            }
        case .http, .https:
            guard let (host, port, secure) = route.httpProxy else { throw Refusal(status: "502 Bad Gateway") }
            let key = Self.signInKey(host, port, secure: secure, inPrivate: head.inPrivate)
            var asked = 0
            let target = ProxyRoute.authority(head.host, head.port)
            while true {
                let connection = NWConnection(to: try Self.endpoint(host, port), using: Self.parameters(secure: secure))
                do {
                    try await connection.ready(on: queue)
                    let authorization = credential(key).map { $0.header + "\r\n" } ?? ""
                    var answer = Data()
                    try await answered(connection) {
                        try await connection.sendAll(Data("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\(authorization)\r\n".utf8))
                        (answer, _) = try await connection.readHead()
                    }
                    let status = Self.status(answer)
                    if (200..<300).contains(status) { return connection }
                    connection.cancel()
                    guard status == 407 else { throw Refusal(status: "502 Bad Gateway") }
                    guard await signIn(after: answer, to: host, port, secure: secure, for: head, method: "GET", asked: &asked) else {
                        throw Refusal(status: "407 Proxy Authentication Required")
                    }
                } catch {
                    connection.cancel()
                    throw error
                }
            }
        }
    }

    /// A proxy that takes the connection and then says nothing would hold
    /// the page, and both connections, for good. It has as long to answer
    /// as a client has to ask; past that it is let go and the route fails.
    private func answered(_ connection: NWConnection, _ talk: () async throws -> Void) async throws {
        let late = Once()
        queue.asyncAfter(deadline: .now() + headTime) { late.run { connection.cancel() } }
        try await talk()
        var inTime = false
        late.run { inTime = true }
        guard inTime else { throw NWConnection.Closed() }
    }

    /// Where a connection goes. Port 0, which Network reads as any port,
    /// is refused, never swapped for another.
    /// TCP, or TLS for an HTTPS proxy: the system's own check of its
    /// certificate for the name it was reached by, never skipped, so a
    /// sign-in goes only to the proxy the extension named.
    static func parameters(secure: Bool) -> NWParameters {
        secure ? NWParameters(tls: NWProtocolTLS.Options()) : .tcp
    }

    static func endpoint(_ host: String, _ port: UInt16) throws -> NWEndpoint {
        guard port > 0, let port = NWEndpoint.Port(rawValue: port) else { throw Refusal(status: "502 Bad Gateway") }
        return .hostPort(host: .init(host), port: port)
    }

    static func status(_ head: Data) -> Int {
        let line = String(data: head.prefix(64), encoding: .isoLatin1)?.split(separator: "\r\n").first ?? ""
        let parts = line.split(separator: " ")
        return parts.count >= 2 ? Int(parts[1]) ?? 0 : 0
    }

    /// The scheme and realm of a Proxy-Authenticate header, Basic's if the
    /// proxy offers it among others.
    static func challenge(_ head: Data) -> (String, String) {
        let text = String(data: head, encoding: .isoLatin1) ?? ""
        var offered: [(String, String)] = []
        for line in text.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("proxy-authenticate:") {
            let value = line.dropFirst("proxy-authenticate:".count).trimmingCharacters(in: .whitespaces)
            let scheme = String(value.prefix(while: { $0 != " " })).lowercased()
            var realm = ""
            if let found = value.range(of: #"realm="([^"]*)""#, options: [.regularExpression, .caseInsensitive]) {
                realm = String(value[found].dropFirst(7).dropLast())
            }
            offered.append((scheme.isEmpty ? "basic" : scheme, realm))
        }
        return offered.first { $0.0 == "basic" } ?? offered.first ?? ("basic", "")
    }

    /// RFC 1928, no sign-in, the name sent as it is so the proxy resolves it.
    static func socks5(_ connection: NWConnection, to host: String, port: UInt16) async throws {
        try await connection.sendAll(Data([5, 1, 0]))
        let greeting = try await connection.readExactly(2)
        guard greeting == Data([5, 0]) else { throw Refusal(status: "502 Bad Gateway") }
        var request = Data([5, 1, 0])
        if let address = ExtensionProxyRules.CIDR.address(host) {
            request.append(address.count == 4 ? 1 : 4)
            request.append(contentsOf: address)
        } else {
            let name = Array(host.utf8)
            guard name.count < 256 else { throw Refusal(status: "502 Bad Gateway") }
            request.append(3)
            request.append(UInt8(name.count))
            request.append(contentsOf: name)
        }
        request.append(UInt8(port >> 8))
        request.append(UInt8(port & 0xff))
        try await connection.sendAll(request)
        let reply = try await connection.readExactly(4)
        guard reply[reply.startIndex] == 5, reply[reply.startIndex + 1] == 0 else { throw Refusal(status: "502 Bad Gateway") }
        switch reply[reply.startIndex + 3] {
        case 1: _ = try await connection.readExactly(4 + 2)
        case 4: _ = try await connection.readExactly(16 + 2)
        case 3:
            let length = try await connection.readExactly(1)
            _ = try await connection.readExactly(Int(length[length.startIndex]) + 2)
        default: throw Refusal(status: "502 Bad Gateway")
        }
    }

    /// Both ways at once until both ends are done; an end that closes is
    /// passed on as a close, so a request that ends with its sender's half
    /// still gets its answer.
    private func join(_ a: NWConnection, _ b: NWConnection) {
        let finished = Finished(count: 2) { [weak self] in self?.drop(a); self?.drop(b) }
        pump(from: a, to: b, done: finished)
        pump(from: b, to: a, done: finished)
    }

    private final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var left: Int
        private let then: () -> Void
        init(count: Int, then: @escaping () -> Void) { left = count; self.then = then }
        func one() { if lock.withLock({ left -= 1; return left == 0 }) { then() } }
        func all() { if lock.withLock({ defer { left = 0 }; return left > 0 }) { then() } }
    }

    private func pump(from source: NWConnection, to sink: NWConnection, done: Finished) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            if let data, !data.isEmpty {
                sink.send(content: data, completion: .contentProcessed { sent in
                    if sent != nil { done.all(); return }
                    if complete { sink.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent); done.one(); return }
                    self?.pump(from: source, to: sink, done: done)
                })
                return
            }
            if error != nil { done.all(); return }
            if complete {
                sink.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                done.one()
                return
            }
            self?.pump(from: source, to: sink, done: done)
        }
    }
}

// MARK: - NWConnection, awaited

extension NWConnection {
    struct Closed: Error {}

    /// How many local port clashes one connection gets past.
    private final class Clashes: @unchecked Sendable {
        private let lock = NSLock()
        private var left = 3
        func another() -> Bool { lock.withLock { left -= 1; return left >= 0 } }
    }

    /// Starts the connection and waits until it can be used, or 15 s.
    /// "Address already in use" is the local port the system picked being
    /// taken for the same two ends, so it is tried again (a few times) from
    /// another; any other wait is a failure.
    func ready(on queue: DispatchQueue) async throws {
        let once = Once()
        let clashes = Clashes()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: once.run { done.resume() }
                case .failed(let error): once.run { done.resume(throwing: error) }
                case .waiting(.posix(.EADDRINUSE)) where clashes.another(): self?.restart()
                case .waiting(let error): once.run { done.resume(throwing: error) }
                case .cancelled: once.run { done.resume(throwing: Closed()) }
                default: break
                }
            }
            start(queue: queue)
            queue.asyncAfter(deadline: .now() + 15) { [weak self] in
                once.run { done.resume(throwing: Closed()) }
                self?.stateUpdateHandler = nil
            }
        }
    }

    func sendAll(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    func receiveSome() async throws -> Data? {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data?, Error>) in
            receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, complete, error in
                if let data, !data.isEmpty { done.resume(returning: data); return }
                if let error { done.resume(throwing: error); return }
                done.resume(returning: complete ? nil : Data())
            }
        }
    }

    func readExactly(_ count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, Error>) in
            receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count { done.resume(returning: data); return }
                done.resume(throwing: error ?? Closed())
            }
        }
    }

    /// An HTTP head up to its blank line, and whatever came after it in the
    /// same read. 64 KB at most: anything longer is no proxy request.
    func readHead(after start: Data = Data()) async throws -> (Data, Data) {
        var buffer = start
        let end = Data("\r\n\r\n".utf8)
        while buffer.count < 64 * 1024 {
            guard let more = try await receiveSome() else { throw Closed() }
            buffer.append(more)
            if let found = buffer.range(of: end) {
                return (buffer.subdata(in: buffer.startIndex..<found.upperBound), buffer.subdata(in: found.upperBound..<buffer.endIndex))
            }
        }
        throw Closed()
    }
}

/// Runs its work once, whichever of several callbacks comes first.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ work: () -> Void) {
        if lock.withLock({ defer { done = true }; return !done }) { work() }
    }
}
