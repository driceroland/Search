import WebKit

/// Content-script matches can name hundreds of sites without asking for host
/// permissions. Giving all of them to WebKit at launch copies the scripts for
/// every grant into every page process, even when none of those sites is open.
@available(macOS 15.4, *)
@MainActor
enum ExtensionContentSites {
    final class Page {
        weak var tab: Tab?
        var hosts: Set<String> = []
        var pendingHost: String?
        init(_ tab: Tab) { self.tab = tab }
    }

    static func declared(in context: WKWebExtensionContext) -> Set<WKWebExtension.MatchPattern> {
        let explicit = context.webExtension.requestedPermissionMatchPatterns
        return context.webExtension.allRequestedMatchPatterns.filter { pattern in
            !Extensions.withheld(pattern) && !explicit.contains { $0.matches(pattern, options: .ignorePaths) }
        }
    }

    static func logical(in context: WKWebExtensionContext) -> Set<WKWebExtension.MatchPattern> {
        guard SiteAccess.of(context.uniqueIdentifier).mode == .all else { return [] }
        return declared(in: context).filter { pattern in
            let status = context.permissionStatus(for: pattern)
            return status != .deniedExplicitly && status != .deniedImplicitly
        }
    }

    static func contains(_ text: String, in context: WKWebExtensionContext) -> Bool {
        guard let pattern = try? WKWebExtension.MatchPattern(string: text), !Extensions.withheld(pattern) else { return false }
        let status = context.permissionStatus(for: pattern)
        guard status != .deniedExplicitly && status != .deniedImplicitly else { return false }
        return logical(in: context).contains { $0.matches(pattern, options: .ignorePaths) }
    }

    static func patterns(in context: WKWebExtensionContext, hosts: Set<String>) -> [WKWebExtension.MatchPattern] {
        let content = declared(in: context)
        var patterns: [String: WKWebExtension.MatchPattern] = [:]
        for host in hosts {
            for pattern in SiteAccess.patterns(content, on: host, subdomains: false) {
                patterns[pattern.string] = pattern
            }
        }
        return patterns.values.filter { pattern in
            !patterns.values.contains { other in
                other.string != pattern.string && other.scheme == pattern.scheme
                    && other.matches(pattern) && (!pattern.matches(other) || other.string < pattern.string)
            }
        }
    }
}

@available(macOS 15.4, *)
extension Extensions {
    /// Before WebKit starts a permitted document, including a subframe. The
    /// scripts still run at their manifest's run_at, with WebKit checking the
    /// original paths, exclusions, execution world and frame rules.
    func contentWillNavigate(_ tab: Tab, to url: URL?, mainFrame: Bool) {
        let page = contentSites[tab.id] ?? ExtensionContentSites.Page(tab)
        if mainFrame { page.pendingHost = nil }
        if let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host() {
            if mainFrame { page.pendingHost = host.lowercased() }
            else { page.hosts.insert(host.lowercased()) }
        }
        contentSites[tab.id] = page
        for context in contexts.values { refreshContentSites(in: context) }
    }

    func contentDidCommit(_ tab: Tab, to url: URL?) {
        guard let page = contentSites[tab.id] else { return }
        page.hosts = []
        if let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host() {
            page.hosts.insert(host.lowercased())
        }
        page.pendingHost = nil
        for context in contexts.values { refreshContentSites(in: context) }
    }

    func forgetContentSites(_ tab: Tab) {
        guard contentSites.removeValue(forKey: tab.id) != nil else { return }
        for context in contexts.values { refreshContentSites(in: context) }
    }

    func activeContentSitePatterns(in context: WKWebExtensionContext) -> [WKWebExtension.MatchPattern] {
        guard SiteAccess.of(context.uniqueIdentifier).mode == .all else { return [] }
        let hosts = Set(contentSites.values.filter { page in
            guard let tab = page.tab, tab.built != nil else { return false }
            return seen(tab, for: context)
        }.flatMap { $0.hosts.union($0.pendingHost.map { [$0] } ?? []) })
        return ExtensionContentSites.patterns(in: context, hosts: hosts)
    }

    func refreshContentSites(in context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        let previous = contentSiteGrants[id] ?? []
        let patterns = activeContentSitePatterns(in: context)
        var held = context.grantedPermissionMatchPatterns
        let existing = Set(held.keys.map(\.string)).subtracting(previous)
        let wanted = patterns.filter { pattern in
            let status = context.permissionStatus(for: pattern)
            return !existing.contains(pattern.string) && status != .deniedExplicitly && status != .deniedImplicitly
        }
        let next = Set(wanted.map(\.string))
        guard next != previous || !next.isSubset(of: Set(held.keys.map(\.string))) else { return }
        held = held.filter { !previous.subtracting(next).contains($0.key.string) }
        for pattern in wanted where !held.keys.contains(where: { $0.string == pattern.string }) {
            held[pattern] = .distantFuture
        }
        context.grantedPermissionMatchPatterns = held
        contentSiteGrants[id] = next
    }
}
