import AppKit

// What you type has to be a place. There is no search here, so this either
// hands back a URL or hands back nothing — and nothing is worth saying out
// loud, because the alternative is a browser that silently does something else
// with your keystrokes.
enum Address {
    /// Schemes the window can show itself. Anything else typed with a scheme —
    /// mailto:, a custom app link — is somebody else's job and gets refused
    /// here rather than opening a blank tab.
    private static let ours: Set<String> = ["http", "https", "file", "about", "data", InternalPage.scheme]

    /// An address typed for another app, as Safari takes vnc://, ssh:// or
    /// slack:// from its field: written with a scheme the window can't show,
    /// that some app on this Mac other than Search opens. Typed by hand, so
    /// it goes to that app without a question; nothing a page asks for
    /// comes this way (see Browser.handOff). Nil for anything else, which
    /// then goes on as before: a search for what was typed.
    static func otherApp(
        from typed: String,
        opener: (URL) -> URL? = { NSWorkspace.shared.urlForApplication(toOpen: $0) }
    ) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" "), let split = text.range(of: "://") else {
            return nil
        }
        let scheme = text[..<split.lowerBound].lowercased()
        guard !ours.contains(scheme),
              !["javascript", "blob", "search"].contains(scheme),
              scheme.first?.isLetter == true,
              scheme.allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) }),
              let url = URL(string: text),
              url.scheme?.lowercased() == scheme,
              let app = opener(url),
              Bundle(url: app)?.bundleIdentifier != Bundle.main.bundleIdentifier
        else {
            return nil
        }
        return url
    }

    /// Only committed navigation checks the disk; suggestions and dropped text never do.
    static func file(from typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (text.hasPrefix("/") && !text.hasPrefix("//")) || text.hasPrefix("~/") else {
            return nil
        }
        let path = (text as NSString).expandingTildeInPath
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular else {
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    static func url(from typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else {
            return nil
        }

        // Written with a scheme, it is taken at its word.
        if let split = text.range(of: "://") {
            let scheme = text[..<split.lowerBound].lowercased()
            guard ours.contains(scheme) else {
                return nil
            }
            return URL(string: text)
        }
        if text.lowercased().hasPrefix("about:") || text.lowercased().hasPrefix("data:") {
            return URL(string: text)
        }

        // Everything else has to look like a host before it gets a scheme put
        // in front of it. "hello world" is not a website, and neither is "todo".
        let head = text.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard !head.contains("@") else {
            return nil
        } // an email address
        // This Mac by its IPv6 address, [::1]:3000, is a place too.
        if head.hasPrefix("[::1]") {
            return URL(string: "http://" + text)
        }
        let host = (head.split(separator: ":").first ?? head).lowercased()
        guard looksLikeHost(host) else {
            return nil
        }

        // A local server almost never has a certificate, so https there is a
        // connection failure rather than a page. The same goes for a device
        // on the network by its name, printer.local or homeassistant.local.
        let local = host == "localhost"
            || host.hasSuffix(".localhost")
            || lanName(host)
            || host == "127.0.0.1"
            || host == "0.0.0.0"
            || privateRange(host)
        return URL(string: (local ? "http://" : "https://") + text)
    }

    /// A name that only means something on a home or office network: Bonjour
    /// (.local) and what routers hand out (.lan, .home, .home.arpa,
    /// .localdomain, .internal). No certificate authority names these, so
    /// https there is a failure, not a page.
    static func lanName(_ host: String) -> Bool {
        ["local", "lan", "home", "home.arpa", "localdomain", "internal"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The private ranges, where Docker and many offices put their machines.
    /// Four numbers and nothing more, as Dialogs.isLoopback has it: 10.io is
    /// a website, not 10.0.0.0/8.
    private static func privateRange(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard parts.count == 4, octets.count == 4 else {
            return false
        }
        return octets[0] == 10
            || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
    }

    /// Dev servers say they are listening on 0.0.0.0 — every address this
    /// Mac has — and print that as the address to open. WebKit refuses to go
    /// there and shows nothing at all, where Chrome opens this Mac, so it is
    /// opened as localhost, the same server.
    static func reachable(_ url: URL) -> URL? {
        guard url.host() == "0.0.0.0",
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        parts.host = "localhost"
        return parts.url
    }

    /// Bare youtube.com redirects every GET to www.youtube.com, and after that
    /// redirect YouTube can render the homepage as signed out (showing the EU
    /// cookie consent dialog until Reject forwards to www.youtube.com, where
    /// the session is signed in). Opening www.youtube.com directly avoids the
    /// redirect for bookmarks, pins, Home tiles, links and typed addresses.
    /// Only the bare apex host — subdomains (music., m., studio., accounts.)
    /// are left untouched.
    static func canonical(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host()?.lowercased() == "youtube.com",
              url.port == nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        parts.scheme = "https"
        parts.host = "www.youtube.com"
        return parts.url
    }

    private static func looksLikeHost(_ host: String) -> Bool {
        if host == "localhost" {
            return true
        }

        if InternationalDomain.available, InternationalDomain.isInternational(host) {
            guard let name = InternationalDomain.ascii(host) else {
                return false
            }
            let labels = name.split(separator: ".")
            guard labels.count >= 2, let tld = labels.last else {
                return false
            }
            return tld.hasPrefix("xn--") || (tld.count >= 2 && tld.allSatisfy(\.isLetter))
        }

        // Four numbers is an address on the local network as often as not.
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false)
        if numbers.count == 4, numbers.allSatisfy({ UInt8($0) != nil }) {
            return true
        }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else {
            return false
        }
        guard labels.allSatisfy({ label in
            !label.isEmpty
                && !label.hasPrefix("-")
                && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }) else {
            return false
        }

        // The last label carries the weight: a dotted thing ending in letters is
        // a domain, a dotted thing ending in digits is a version number.
        let tld = labels[labels.count - 1]
        return tld.count >= 2 && tld.allSatisfy { $0.isLetter }
    }

    /// What an address line shows. Change only the host's spelling, keeping
    /// ports, path escapes, and the URL used for navigation and copying intact.
    static func displayed(_ page: URL, siteOnly: Bool = false) -> String {
        let full = page.absoluteString
        if siteOnly, let host = URL(string: full)?.host(), !host.isEmpty {
            return withoutWWW(InternationalDomain.displayed(host) ?? host)
        }
        guard page.scheme?.lowercased() == "https" || page.scheme?.lowercased() == "http",
              full.range(of: "xn--", options: .caseInsensitive) != nil,
              let parts = URLComponents(url: page, resolvingAgainstBaseURL: true),
              parts.user == nil,
              parts.password == nil,
              let address = parts.string,
              address == full,
              let range = parts.rangeOfHost,
              let host = InternationalDomain.displayed(String(address[range])) else {
            return full
        }
        let shown = address.replacingCharacters(in: range, with: host)
        // The text is also editable. Use Unicode only if sending it back
        // through Foundation keeps the exact URL.
        return URL(string: shown)?.absoluteString == full ? shown : full
    }

    static func withoutCredentials(_ page: URL) -> URL? {
        guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: false),
              parts.user != nil || parts.password != nil else {
            return page
        }
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    /// A page's address as the field shows it for editing: something that,
    /// sent as it is, goes back to the same page. The scheme is left off only
    /// when the field would put that very scheme back, and a bare "/" only
    /// when nothing follows it — a port, a query, a fragment, plain http to
    /// somewhere that isn't this Mac or the local network, all stay.
    static func editable(_ page: URL) -> String {
        let full = page.absoluteString
        let shown = displayed(page)
        guard let scheme = page.scheme, shown.lowercased().hasPrefix(scheme.lowercased() + "://") else {
            return full
        }
        let short = String(shown.dropFirst(scheme.count + 3))
        var candidates = [short]
        if page.path() == "/", page.query() == nil, page.fragment() == nil, short.hasSuffix("/") {
            candidates.insert(String(short.dropLast()), at: 0)
        }
        for candidate in candidates {
            guard let back = url(from: candidate) else {
                continue
            }
            if back.absoluteString == full || back.absoluteString + "/" == full {
                return candidate
            }
        }
        return shown
    }

    /// The full address when the whole field shows its shortened form. A
    /// partial selection, or text the person has changed, keeps native copy.
    static func copied(_ text: String, selection: NSRange, from page: URL?) -> String? {
        guard let page,
              text == editable(page),
              selection.location == 0,
              selection.length == (text as NSString).length else {
            return nil
        }
        return page.absoluteString
    }

    /// An address as a row shows it: without a leading www.
    static func withoutWWW(_ address: String) -> String {
        address.lowercased().hasPrefix("www.") ? String(address.dropFirst(4)) : address
    }

    /// What the tab says before the page has told us its title: the address,
    /// with the parts nobody reads taken off.
    static func pretty(_ url: URL) -> String {
        guard let host = url.host() else {
            return url.absoluteString
        }
        let bare = withoutWWW(InternationalDomain.displayed(host) ?? host)
        let path = url.path()
        return path.isEmpty || path == "/" ? bare : bare + path
    }
}
