import Foundation

// A redirect supplies a block. A redirect-rule only supplies a response
// for an existing block. Neither lets a list supply code or a destination.
struct FilterResponses: Codable, Equatable, Sendable {
    private struct Resource: Codable, Equatable, Sendable {
        let mime: String
        let body: String

        init?(_ name: Substring) {
            switch name {
            case "noop.json", "noopjson":
                mime = "application/json"
            case "noop.txt", "nooptext":
                mime = "text/plain"
            case "noop.js", "noopjs", "abp-resource:blank-js":
                mime = "application/javascript"
            case "noop.css":
                mime = "text/css"
            case "noop.html", "noopframe":
                mime = "text/html"
            default:
                return nil
            }
            body = mime == "application/json" ? "{}" : ""
        }
    }

    private struct Target: Codable, Equatable, Sendable {
        let patterns: [String]
        let sensitive: Bool
        let resource: Resource
    }

    private var targets: [String: [Target]] = [:]
    private var commonExceptions = Set<String>()
    private var exceptions: [String: Set<String>] = [:]

    struct Builder {
        private struct Directive {
            let sites: Set<String>
            let target: Target
            let block: String?
        }

        private var directives: [String: Directive] = [:]
        private var installed = Set<String>()
        private var conditionalRules: [String: [String]] = [:]
        private var exceptions: [(Substring, FilterRules.Rule)] = []
        private var siteCount = 0

        mutating func allow(_ line: String, trigger: FilterRules.Rule) {
            guard (trigger["resource-type"] as? [String])?.contains("fetch") != false else {
                return
            }
            exceptions.append((FilterRules.networkParts(line.dropFirst(2)).pattern, trigger))
        }

        mutating func consider(_ line: String) {
            guard line.utf8.count <= 1024, line.contains("redirect"), directives[line] == nil else {
                return
            }
            let (pattern, options) = FilterRules.networkParts(line[...])
            var resource: Resource?
            var conditional = false
            var domains: Set<String>?
            var sensitive = false
            for option in options {
                switch option {
                case "xhr", "xmlhttprequest", "1p", "~third-party", "important":
                    break
                case "match-case":
                    sensitive = true
                case let value where value.hasPrefix("domain="):
                    let hosts = value.dropFirst(7).split(separator: "|", omittingEmptySubsequences: false)
                    guard domains == nil, hosts.allSatisfy(FilterRules.validDomain) else {
                        return
                    }
                    domains = Set(hosts.map(String.init))
                case let value where value.hasPrefix("redirect=") || value.hasPrefix("redirect-rule="):
                    guard resource == nil,
                          let name = value.split(separator: "=", maxSplits: 1).last,
                          let known = Resource(name) else {
                        return
                    }
                    resource = known
                    conditional = value.hasPrefix("redirect-rule=")
                default:
                    return
                }
            }
            // Only use the converter's generated patterns. No subscription
            // regex, wildcard host or unbounded sequence of wildcards.
            guard let resource,
                  !pattern.hasPrefix("/") || !pattern.hasSuffix("/"),
                  pattern.filter({ $0 == "*" }).count <= 1,
                  let patterns = FilterRules.patterns(for: pattern) else {
                return
            }
            let sites: Set<String>
            if pattern.hasPrefix("||") {
                let host = pattern.dropFirst(2).prefix { !"/^:|".contains($0) }
                guard FilterRules.validDomain(host), host.contains(".") else {
                    return
                }
                let destination = host.lowercased()
                if let domains {
                    // Intersect the page and destination scopes. Only
                    // same-origin requests can use a local response.
                    sites = Set(domains.compactMap { site in
                        if matches(site, destination) {
                            return destination
                        }
                        return matches(destination, site) ? site : nil
                    })
                } else {
                    sites = [destination]
                }
            } else {
                guard let domains, pattern.hasPrefix("/"), pattern.count > 1, !pattern.contains("*") else {
                    return
                }
                sites = domains
            }
            guard !sites.isEmpty, siteCount + sites.count <= 256 else {
                return
            }
            siteCount += sites.count
            let target = Target(patterns: patterns, sensitive: sensitive, resource: resource)
            let scope = sites.sorted().joined(separator: "|")
            let scoped = String(pattern) + "$xhr,domain=" + scope + (sensitive ? ",match-case" : "")
            directives[line] = Directive(sites: sites, target: target, block: conditional ? nil : scoped + ",1p")
            if conditional {
                conditionalRules[String(pattern), default: []].append(line)
            }
        }

        func block(for line: String) -> String {
            directives[line]?.block ?? line
        }

        // Called only for rules actually admitted to a chunk, including
        // when an ordinary block comes after its redirect-rule.
        mutating func installed(_ line: String, pattern: Substring, rules: [FilterRules.Rule]) {
            if directives[line]?.block != nil {
                installed.insert(line)
            }
            // Compare the actual WebKit trigger. Option order, XHR aliases
            // and additional resource types do not change the coverage.
            guard let candidates = conditionalRules[String(pattern)],
                  let trigger = rules.first?["trigger"] as? FilterRules.Rule,
                  (trigger["resource-type"] as? [String])?.contains("fetch") != false,
                  (trigger["load-type"] as? [String])?.contains("third-party") != true,
                  trigger["unless-domain"] == nil else {
                return
            }
            let domains = trigger["if-domain"] as? [String]
            for candidate in candidates {
                guard let rule = directives[candidate],
                      rule.target.sensitive || trigger["url-filter-is-case-sensitive"] as? Bool != true
                else {
                    continue
                }
                if let domains, !rule.sites.allSatisfy({ host in
                    domains.contains { matches(String($0.dropFirst()), host) }
                }) {
                    continue
                }
                installed.insert(candidate)
            }
        }

        func finish() -> (FilterResponses, Int) {
            var result = FilterResponses()
            var answered = 0
            for line in installed.sorted() {
                guard let directive = directives[line] else {
                    continue
                }
                if directive.block == nil {
                    answered += 1
                }
                for site in directive.sites {
                    result.targets[site, default: []].append(directive.target)
                }
            }
            for (pattern, trigger) in exceptions {
                if result.targets.isEmpty {
                    break
                }
                result.except(pattern, trigger: trigger)
            }
            return (result, answered)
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
                of: #"\\.|\[[^\]]*\]|.[*?]"#,
                with: " ",
                options: .regularExpression
            )
            literal = plain.split { !$0.isLetter && !$0.isNumber }.max { $0.count < $1.count }?.lowercased() ?? ""
        } else {
            literal = pattern.split { "*^|".contains($0) }.max { $0.count < $1.count }?.lowercased() ?? ""
        }
        // Most lists have the same unscoped exceptions on every site.
        // Keep one copy in memory and in the startup manifest.
        if domain == nil, include == nil, exclude == nil {
            if literal.isEmpty || literal == "/" || literal.utf8.count > 512 || commonExceptions.count >= 256 {
                self = FilterResponses()
            } else {
                commonExceptions.insert(literal)
            }
            return
        }
        for host in targets.keys {
            func overlaps(_ site: String) -> Bool {
                Self.matches(site, host) || Self.matches(host, site)
            }
            guard domain.map(overlaps) != false,
                  include?.contains(where: { overlaps(String($0.dropFirst())) }) != false,
                  exclude?.contains(where: { Self.matches(String($0.dropFirst()), host) }) != true else {
                continue
            }
            if literal.isEmpty || literal == "/" || literal.utf8.count > 512 || exceptions[host, default: []]
                .count >= 256 {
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
        guard !targets.isEmpty, FilterRules.validDomain(host[...]) else {
            return nil
        }
        var scopes: [String] = []
        var suffix = host[...]
        while !suffix.isEmpty {
            if targets[String(suffix)] != nil {
                scopes.append(String(suffix))
            }
            guard let dot = suffix.firstIndex(of: ".") else {
                break
            }
            suffix = suffix[suffix.index(after: dot)...]
        }
        guard !scopes.isEmpty else {
            return nil
        }
        let rules = scopes.flatMap { targets[$0] ?? [] }
        let allow = commonExceptions.union(scopes.flatMap { exceptions[$0] ?? [] }).sorted()
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(rules), let excluded = try? encoder.encode(allow) else {
            return nil
        }
        return """
        (() => {
          if (location.hostname !== '\(host)' || !/^https?:$/.test(location.protocol) || window !== top) return;
          const rules = \(String(decoding: data, as: UTF8.self));
          const allow = \(String(decoding: excluded, as: UTF8.self));
          for (const rule of rules) {
            rule.patterns = rule.patterns.map(p => new RegExp(p, rule.sensitive ? '' : 'i'));
          }
          let active = true;
          addEventListener('pagehide', () => { active = false; }, { once: true });
          addEventListener('search-disable-filter-responses', () => { active = false; }, { once: true });

          function match(input) {
            if (!active || (typeof input !== 'string' && !(input instanceof URL))) return;
            let url;
            try { url = new URL(input, document.baseURI); } catch { return; }
            if (url.protocol !== location.protocol || url.origin !== location.origin || url.username || url.password) return;
            url.hash = '';
            let resource;
            for (const rule of rules) {
              if (!rule.patterns.some(p => p.test(url.href))) continue;
              if (resource && resource.mime !== rule.resource.mime) return;
              resource = rule.resource;
            }
            if (!resource) return;
            const urls = (location.href + ' ' + url.href).toLowerCase();
            if (!allow.some(literal => urls.includes(literal))) return resource;
          }

          const original = window.fetch;
          window.fetch = function fetch(input, init) {
            const resource = match(input instanceof Request ? input.url : input);
            if (!resource) return Reflect.apply(original, this, arguments);
            let request;
            try { request = new Request(input, init); } catch (error) { return Promise.reject(error); }
            if (request.signal.aborted) return Promise.reject(request.signal.reason);
            const body = request.method === 'HEAD' ? null : resource.body;
            return Promise.resolve(new Response(body, {headers: {'Content-Type': resource.mime}}));
          };

          // Let WebKit handle XHR parsing, cancellation, events and CSP.
          const open = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function(method, url, ...rest) {
            const resource = match(url);
            if (!resource || rest.length > 1) return Reflect.apply(open, this, arguments);
            const local = 'data:' + resource.mime + ',' + encodeURIComponent(resource.body);
            return Reflect.apply(open, this, [method, local, ...rest]);
          };
        })();
        """
    }
}
