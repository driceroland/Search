import Foundation

// Some lists pair a normal block with a request for an empty JSON response.
// Keep WebKit's block intact. Only answer literal, site-scoped fetches for
// which we installed the matching block in the very same conversion.
struct FilterResponses: Codable, Equatable, Sendable {
    private struct Target: Codable, Equatable, Sendable {
        let path: String
        let exact: Bool
        let anchored: Bool
    }

    private var targets: [String: [Target]] = [:]
    private var exceptions: [String: Set<String>] = [:]

    struct Builder {
        private var candidates: [String: Set<String>] = [:]
        private var paired = Set<String>()
        private var exceptions: [(Substring, FilterRules.Rule)] = []
        private var siteCount = 0
        private static let maxSites = 128
        private static let maxRuleBytes = 1024

        mutating func allow(_ line: String, trigger: FilterRules.Rule) {
            guard (trigger["resource-type"] as? [String])?.contains("fetch") != false else { return }
            exceptions.append((FilterRules.networkParts(line.dropFirst(2)).pattern, trigger))
        }

        mutating func consider(_ line: String) {
            guard line.utf8.count <= Self.maxRuleBytes, line.contains("redirect=noopjson") else { return }
            let (pattern, options) = FilterRules.networkParts(line[...])
            let scope = options.filter { $0 != "xhr" && $0 != "xmlhttprequest" && $0 != "redirect=noopjson" }
            guard options.contains("redirect=noopjson"), options.count == scope.count + 2,
                  options.contains("xhr") || options.contains("xmlhttprequest"),
                  let slash = pattern.firstIndex(of: "/") else { return }

            let sites: [Substring]
            if scope.isEmpty, pattern.hasPrefix("||") {
                sites = [pattern[..<slash].dropFirst(2)]
            } else if scope.count == 1, let domain = scope.first, domain.hasPrefix("domain="),
                      pattern.hasPrefix("/"), !pattern.hasSuffix("/") {
                sites = domain.dropFirst(7).split(separator: "|", omittingEmptySubsequences: false)
            } else { return }

            // Bound the response data even for a very large subscription.
            let path = pattern[slash...].dropLast(pattern.hasSuffix("|") ? 1 : 0)
            guard siteCount + sites.count <= Self.maxSites, path.count > 1,
                  sites.allSatisfy({ $0.contains(".") && FilterRules.validDomain($0) }),
                  path.utf8.allSatisfy({ (33...126).contains($0) }),
                  !path.contains(where: { "*^|#".contains($0) }) else { return }
            siteCount += sites.count
            candidates[String(pattern), default: []].formUnion(sites.map { $0.lowercased() })
        }

        mutating func installed(_ line: String) {
            guard !candidates.isEmpty else { return }
            let pattern: String
            if line.hasSuffix("$xhr") || line.hasSuffix("$xmlhttprequest") {
                pattern = String(line.prefix { $0 != "$" })
            } else {
                pattern = line
            }
            if candidates[pattern] != nil { paired.insert(pattern) }
        }

        func finish() -> (FilterResponses, Int) {
            var result = FilterResponses()
            for pattern in paired.sorted() {
                guard let slash = pattern.firstIndex(of: "/") else { continue }
                let exact = pattern.hasSuffix("|")
                let path = pattern[slash...].dropLast(exact ? 1 : 0).lowercased()
                guard path.count > 1 else { continue }
                let target = Target(path: path, exact: exact, anchored: pattern.hasPrefix("||"))
                for host in candidates[pattern] ?? [] {
                    result.targets[host, default: []].append(target)
                }
            }
            guard !result.targets.isEmpty else { return (result, 0) }
            for (pattern, trigger) in exceptions {
                result.except(pattern, trigger: trigger)
                if result.targets.isEmpty { return (result, 0) }
            }
            let answered = paired.filter { pattern in
                candidates[pattern]?.contains { result.targets[$0] != nil } == true
            }
            return (result, answered.count)
        }
    }

    // Leave possible exceptions to WebKit. A necessary substring is enough
    // to rule one out. A false positive here just keeps the native behavior.
    private mutating func except(_ filter: Substring, trigger: FilterRules.Rule) {
        let include = trigger["if-domain"] as? [String]
        let exclude = trigger["unless-domain"] as? [String]
        var pattern = filter
        var domain: String?
        if pattern.hasPrefix("||") {
            pattern = pattern.dropFirst(2)
            let host = pattern.prefix { !"/^*|:".contains($0) }
            if let end = pattern.dropFirst(host.count).first, "/^:".contains(end) {
                domain = host.lowercased()
                pattern = pattern.dropFirst(host.count)
            }
        }
        let literal: String
        if filter.hasPrefix("/"), filter.hasSuffix("/"), filter.count > 2 {
            // FilterRules admits only simple atoms without alternation.
            // Discard classes, escapes and optional atoms before picking a
            // required run. Never run a subscription regex in the page.
            let plain = filter.dropFirst().dropLast().replacingOccurrences(
                of: #"\\.|\[[^\]]*\]|.[*?]"#, with: " ", options: .regularExpression)
            literal = plain.split { !$0.isLetter && !$0.isNumber }.max { $0.count < $1.count }?.lowercased() ?? ""
        } else {
            literal = pattern.split { "*^|".contains($0) }.max { $0.count < $1.count }?.lowercased() ?? ""
        }
        for host in targets.keys {
            func applies(_ site: String) -> Bool { Self.matches(String(site.dropFirst()), host) }
            guard domain.map({ Self.matches($0, host) }) != false,
                  include?.contains(where: applies) != false, exclude?.contains(where: applies) != true else { continue }
            if literal.isEmpty || literal == "/" || literal.utf8.count > 512 || exceptions[host, default: []].count >= 256 {
                targets[host] = nil
                exceptions[host] = nil
            } else {
                exceptions[host, default: []].insert(literal)
            }
        }
    }

    private static func matches(_ domain: String, _ host: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    func script(for host: String) -> String? {
        guard let rules = targets[host], FilterRules.validDomain(host[...]) else { return nil }
        let allow = exceptions[host]?.sorted() ?? []
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(rules), let excluded = try? encoder.encode(allow) else { return nil }
        return """
        (() => {
          if (location.hostname !== '\(host)' || !/^https?:$/.test(location.protocol) || window !== top) return;
          const rules = \(String(decoding: data, as: UTF8.self));
          const allow = \(String(decoding: excluded, as: UTF8.self));
          const original = window.fetch;
          function matches(input, init) {
            const request = input instanceof Request;
            if (!request && typeof input !== 'string' && !(input instanceof URL)) return false;
            const method = init?.method ?? (request ? input.method : 'GET');
            if (typeof method !== 'string' || method.toUpperCase() !== 'POST') return false;
            let url;
            try { url = new URL(request ? input.url : input, document.baseURI); } catch { return false; }
            if (url.protocol !== location.protocol || url.origin !== location.origin || url.username || url.password) return false;
            const path = (url.pathname + url.search).toLowerCase();
            if (!rules.some(r => r.anchored ? !url.port && (r.exact ? path === r.path : path.startsWith(r.path))
                                           : r.exact ? path.endsWith(r.path) : path.includes(r.path))) return false;
            const urls = (location.href + ' ' + url.href).toLowerCase();
            return !allow.some(literal => urls.includes(literal));
          }
          let active = true;
          addEventListener('pagehide', () => { active = false; }, { once: true });
          addEventListener('search-disable-filter-responses', () => { active = false; }, { once: true });
          window.fetch = function fetch(input, init) {
            if (!active || !matches(input, init)) return Reflect.apply(original, this, arguments);
            let request;
            try { request = new Request(input, init); } catch (error) { return Promise.reject(error); }
            if (request.signal.aborted) return Promise.reject(request.signal.reason);
            return Promise.resolve(Response.json({}));
          };
        })();
        """
    }
}
