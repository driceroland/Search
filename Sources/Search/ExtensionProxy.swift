import Foundation

// chrome.proxy.settings, checked.
//
// An extension that sets the browser's proxy (Tailchrome, a VPN's, a
// proxy switcher) used to have the value kept and read back as its own, and
// nothing else: every page went straight out.
//
// WebKit takes a proxy per data store, and only an HTTP CONNECT or SOCKS5
// one with a fixed address: no PAC script, no rules per host. So what Search
// can follow is an extension's direct or fixed_servers, with its bypass list.
// This file reads what an extension sets, refuses when set what Search
// couldn't follow, so the extension hears so at once, and works out the way
// out for a connection from the rules. Nothing is routed by them yet, and
// pages still go straight out: the relay that will carry them comes next.

/// One way out for a connection, as a PAC result or fixed_servers names it.
enum ProxyRoute: Equatable {
    case direct
    case http(String, UInt16)
    case socks5(String, UInt16)

    /// A PAC script's answer: "PROXY a:1; SOCKS5 b:2; DIRECT". Entries
    /// Search can't follow (HTTPS, QUIC, SOCKS4 proxies) are left out, so the
    /// next one is tried as Chrome tries the next when one fails. An answer
    /// with nothing usable in it is no way out at all, not direct: a script
    /// that only names a proxy meant everything to go through one.
    static func parse(pac answer: String) -> [ProxyRoute] {
        answer.split(separator: ";").compactMap { item -> ProxyRoute? in
            let words = item.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let kind = words.first?.uppercased() else { return nil }
            if kind == "DIRECT" { return .direct }
            guard words.count >= 2, let (host, port) = hostPort(words[1], defaultPort: kind.hasPrefix("SOCKS") ? 1080 : 80)
            else { return nil }
            switch kind {
            case "PROXY", "HTTP": return .http(host, port)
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
        guard !host.isEmpty else { return nil }
        return (host, port)
    }
}

/// What an extension set with chrome.proxy.settings.set, read once when it
/// is set. Nil for "system" (Search's own settings apply) and for a value
/// that can't be followed.
struct ExtensionProxyRules: @unchecked Sendable {
    enum Kind {
        case direct
        case fixed(single: ProxyRoute?, http: ProxyRoute?, https: ProxyRoute?, fallback: ProxyRoute?, bypass: [String])
    }

    let kind: Kind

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
            return ExtensionProxyRules(kind: .direct)
        case "fixed_servers":
            let rules = value["rules"] as? [String: Any] ?? [:]
            func server(_ key: String) -> ProxyRoute? {
                guard let entry = rules[key] as? [String: Any], let host = entry["host"] as? String, !host.isEmpty else { return nil }
                let scheme = (entry["scheme"] as? String ?? "http").lowercased()
                // A port outside 1–65535 is refused, never clamped to
                // another one; a host is a name or an address, nothing else.
                let given = entry["port"].map { ($0 as? NSNumber)?.intValue ?? -1 }
                if let given, !(1...65535).contains(given) { return nil }
                guard host.utf8.count <= 255, !host.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "@" }) else { return nil }
                switch scheme {
                case "http": return .http(host, UInt16(given ?? 80))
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
            return ExtensionProxyRules(kind: .fixed(single: single, http: http, https: https, fallback: fallback, bypass: bypass))
        case "pac_script":
            // Not followed yet: refused, so the extension knows to set
            // fixed_servers instead of believing it is in control.
            throw Refused(why: "Search doesn't run PAC scripts yet.")
        default:
            throw Refused(why: "Unknown proxy mode.")
        }
    }

    /// Checks a value chrome.proxy.settings.set is given, before it is
    /// kept. Until Search routes an extension's proxy, fixed_servers is
    /// refused too, even a well-formed one: kept, the extension would believe
    /// its pages go through its proxy while they go straight out. "system",
    /// "auto_detect" and "direct" are accepted as before (what Search does
    /// anyway); anything else refused by read(_:) stays refused.
    static func checkWhenSet(_ value: Any?) throws {
        if case .fixed? = try read(value)?.kind {
            throw Refused(why: "Search doesn't route an extension's proxy yet.")
        }
    }

    /// The ways out for one connection, in the order to try them. `url` is
    /// the connection's address: for https, the scheme and host alone.
    func routes(url: String, host: String) async -> [ProxyRoute] {
        switch kind {
        case .direct:
            return [.direct]
        case .fixed(let single, let http, let https, let fallback, let bypass):
            if Self.bypassed(host, by: bypass) { return [.direct] }
            let secure = url.lowercased().hasPrefix("https:")
            let chosen = single ?? (secure ? https : http) ?? fallback
            return [chosen ?? .direct]
        }
    }

    /// A fixed_servers bypass list: "<local>" for plain names, a CIDR block,
    /// or a host with * wildcards ("*.example.com", "example.com"); a scheme
    /// or port on an entry is ignored rather than making it match nothing.
    static func bypassed(_ rawHost: String, by list: [String]) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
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
