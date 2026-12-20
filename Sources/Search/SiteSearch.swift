import Foundation

// Search a site from the address field, as in Arc (Settings › General):
// type the start of a site's name — "red", "yout", "chat" — and the list
// offers "Search Reddit"; Tab puts the site in the field as a small chip,
// and what is typed after it goes to that site's search. A short list of
// popular sites comes built in; a site you have been to that says where its
// search is (OpenSearch, as Chrome reads it) joins it by itself. Your own
// words ("yt cats", Settings › General › Site shortcuts) go on working
// as before, whether this is on or off.

struct SearchSite: Codable, Identifiable, Equatable {
    var id: String {
        host
    }
    let name: String
    /// The site, without its www.
    let host: String
    /// Where the words go: http or https, %s once (see Keyword.accepts).
    let template: String
    /// Other beginnings that name it: "yt" for YouTube, "so" for Stack Overflow.
    var aliases: [String] = []

    func url(for words: String) -> URL? {
        Engine.url(for: words, template: template)
    }
}

@MainActor
enum SiteSearch {
    /// Checked by hand on 28 Sep 2026, each opened with a word to find: the
    /// search comes back, or the site's sign-in or consent page does and
    /// goes on to it after (X, Claude, Google Maps).
    ///
    /// Made once: the field reads the list for every row on every key, and
    /// each making asked the system for the languages and region again.
    static var builtIn: [SearchSite] {
        made
    }
    private static let made: [SearchSite] = {
        [
            SearchSite(name: "Google", host: "google.com", template: "https://www.google.com/search?q=%s"),
            SearchSite(name: "Reddit", host: "reddit.com", template: "https://www.reddit.com/search/?q=%s"),
            SearchSite(
                name: "YouTube",
                host: "youtube.com",
                template: "https://www.youtube.com/results?search_query=%s",
                aliases: ["yt"]
            ),
            SearchSite(name: "X", host: "x.com", template: "https://x.com/search?q=%s", aliases: ["twitter"]),
            SearchSite(
                name: "ChatGPT",
                host: "chatgpt.com",
                template: "https://chatgpt.com/?q=%s",
                aliases: ["gpt", "openai"]
            ),
            SearchSite(name: "Claude", host: "claude.ai", template: "https://claude.ai/new?q=%s"),
            SearchSite(name: "Perplexity", host: "perplexity.ai", template: "https://www.perplexity.ai/search?q=%s"),
            SearchSite(
                name: "Wikipedia",
                host: "wikipedia.org",
                template: "https://\(language).wikipedia.org/w/index.php?search=%s",
                aliases: ["wiki"]
            ),
            SearchSite(name: "GitHub", host: "github.com", template: "https://github.com/search?q=%s", aliases: ["gh"]),
            SearchSite(
                name: "Stack Overflow",
                host: "stackoverflow.com",
                template: "https://stackoverflow.com/search?q=%s",
                aliases: ["so"]
            ),
            SearchSite(
                name: "MDN",
                host: "developer.mozilla.org",
                template: "https://developer.mozilla.org/search?q=%s"
            ),
            SearchSite(name: "Amazon", host: amazon, template: "https://www.\(amazon)/s?k=%s"),
            SearchSite(
                name: "Google Maps",
                host: "google.com/maps",
                template: "https://www.google.com/maps/search/%s",
                aliases: ["maps"]
            ),
            SearchSite(name: "IMDb", host: "imdb.com", template: "https://www.imdb.com/find/?q=%s"),
            SearchSite(name: "Spotify", host: "open.spotify.com", template: "https://open.spotify.com/search/%s"),
            SearchSite(
                name: "Figma Community",
                host: "figma.com/community",
                template: "https://www.figma.com/community/search?resource_type=mixed&sort_by=relevancy&query=%s"
            ),
        ]
    }()

    /// Wikipedia in the Mac's first language.
    private static var language: String {
        let code = Locale.preferredLanguages.first
            .map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
        return code.allSatisfy(\.isLetter) && code.count <= 3 ? code : "en"
    }

    /// Amazon's own shop for the Mac's region.
    private static var amazon: String {
        switch Locale.current.region?.identifier {
        case "FR":
            "amazon.fr"
        case "DE", "AT":
            "amazon.de"
        case "GB", "IE":
            "amazon.co.uk"
        case "IT":
            "amazon.it"
        case "ES":
            "amazon.es"
        case "NL":
            "amazon.nl"
        case "BE":
            "amazon.com.be"
        case "JP":
            "amazon.co.jp"
        case "CA":
            "amazon.ca"
        case "AU":
            "amazon.com.au"
        case "IN":
            "amazon.in"
        case "BR":
            "amazon.com.br"
        case "MX":
            "amazon.com.mx"
        default:
            "amazon.com"
        }
    }

    /// The site the words typed so far begin the name of, if any, two
    /// letters at least. A built-in one by the start of its name, its
    /// address or one of its other names; a site shortcut from Settings by
    /// its keyword; a learned one by the start of its address only — never
    /// by the name it gives itself, which could be anyone's ("Google", a
    /// bank's). Words with a space in them name only a site whose name has
    /// one: "google m" is Google Maps, "red panda" nothing.
    ///
    /// Which, when several begin that way: one the words name whole ("google",
    /// "yt"); else the one with the shortest name they begin — "goo" is Google,
    /// not Google Maps, which only "google m" or "maps" names — a built-in
    /// one before a learned one, and at a tie the one you go to most. A site
    /// you go to far more often still wins over a shorter name (`visits`:
    /// how often each has been visited, from the window's own history).
    /// `learnedToo`: the sites learned from visits are Personal's (see
    /// Profiles.swift); another profile's window is offered the built-in
    /// ones only, so no profile's field says where another has been.
    static func match(
        _ typed: String,
        learnedToo: Bool = true,
        keywords: [Keyword] = [],
        visits: ([SearchSite]) -> [String: Int] = { _ in [:] }
    ) -> SearchSite? {
        let word = typed.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard word.count >= 2, !word.contains("/") else {
            return nil
        }
        let spaced = word.contains(" ")
        func names(_ site: SearchSite) -> [String] {
            if spaced {
                return site.name.contains(" ") ? [site.name.lowercased()] : []
            }
            let host = site.host.hasPrefix("www.") ? String(site.host.dropFirst(4)) : site.host
            return [site.name.lowercased().replacingOccurrences(of: " ", with: ""), host] + site.aliases
        }
        struct Found { let site: SearchSite
            let length: Int
            let whole: Bool
            let builtIn: Bool
        }
        var found: [Found] = []
        for site in builtIn {
            let fits = names(site).filter { $0.hasPrefix(word) }
            guard let length = fits.map(\.count).min() else {
                continue
            }
            found.append(Found(site: site, length: length, whole: fits.contains(word), builtIn: true))
        }
        for keyword in keywords where Keyword.accepts(keyword.template) {
            let key = keyword.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let host = keyword.name
            let name = host.split(separator: ".").first
                .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() } ?? key
            let site = SearchSite(
                name: name,
                host: host,
                template: keyword.template,
                aliases: [key]
            )
            let fits = names(site).filter { $0.hasPrefix(word) }
            guard let length = fits.map(\.count).min() else {
                continue
            }
            found.append(Found(site: site, length: length, whole: fits.contains(word), builtIn: true))
        }
        if learnedToo, !spaced {
            for site in learned where site.host.hasPrefix(word) {
                let label = site.host.split(separator: ".").first.map(String.init) ?? site.host
                // Measured by its whole address, so a built-in name as short
                // stays first; named whole by it or by its first part.
                found.append(Found(
                    site: site,
                    length: site.host.count,
                    whole: word == site.host || word == label,
                    builtIn: false
                ))
            }
        }
        guard found.count > 1 else {
            return found.first?.site
        }
        let whole = found.filter(\.whole)
        let pool = whole.isEmpty ? found : whole
        guard pool.count > 1 else {
            return pool.first?.site
        }
        // History is read only when it has something to decide.
        let seen = visits(pool.map(\.site))
        func count(_ one: Found) -> Int {
            seen[one.site.host] ?? 0
        }
        let ranked = pool.sorted { a, b in
            if a.builtIn != b.builtIn {
                return a.builtIn
            }
            if a.length != b.length {
                return a.length < b.length
            }
            return count(a) > count(b)
        }
        guard let first = ranked.first else {
            return nil
        }
        // Ten visits at least, and three times the other's: a habit, not a
        // page seen once. Never over a site the words name whole.
        if whole.isEmpty,
           let busiest = ranked.max(by: { count($0) < count($1) }),
           count(busiest) >= 10,
           count(busiest) >= 3 * count(first) {
            return busiest.site
        }
        return first.site
    }

    // MARK: - what was searched there before

    /// The words a search page of this site was asked, read back out of its
    /// address, or nil when the address isn't one of the site's searches.
    static func words(in url: URL, searchedOn site: SearchSite) -> String? {
        guard let words = Shape(site.template)?.words(in: url)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !words.isEmpty,
              words.count <= 200,
              !words.contains(where: \.isNewline) else {
            return nil
        }
        return words
    }

    /// The words this site was searched for before, newest first and each
    /// once, read back out of the search pages in the history: where the
    /// site's template puts them, a query's value ("?q=%s") or the end of
    /// the path ("/search/%s"). Nothing is asked of anyone: a site with no
    /// suggestions of its own (Reddit, GitHub) still has what you searched
    /// it for.
    static func pastSearches(on site: SearchSite, in traces: [History.Trace], most: Int = 50) -> [String] {
        guard let shape = Shape(site.template) else {
            return []
        }
        var seen: Set<String> = []
        var out: [String] = []
        for trace in traces {
            guard let words = shape.words(in: trace.url) else {
                continue
            }
            let clean = words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty,
                  clean.count <= 200,
                  !clean.contains(where: \.isNewline),
                  seen.insert(clean.lowercased()).inserted else {
                continue
            }
            out.append(clean)
            if out.count == most {
                break
            }
        }
        return out
    }

    /// Where a template puts the words, to find them again in an address.
    private struct Shape {
        let host: String
        let port: Int?
        let path: String
        /// The query item that holds them, or nil when the path ends with them.
        let item: String?

        init?(_ template: String) {
            guard let parts = URLComponents(string: template.replacingOccurrences(of: "%s", with: "SEARCHWORDS")),
                  let host = parts.host?.lowercased() else {
                return nil
            }
            self.host = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            self.port = Self.nonstandardPort(in: parts)
            if let item = parts.queryItems?.first(where: { $0.value == "SEARCHWORDS" }) {
                path = parts.path
                self.item = item.name
            } else if parts.percentEncodedPath.hasSuffix("SEARCHWORDS") {
                path = String(parts.percentEncodedPath.dropLast("SEARCHWORDS".count))
                item = nil
            } else {
                return nil
            }
        }

        func words(in url: URL) -> String? {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  var host = parts.host?.lowercased() else {
                return nil
            }
            if host.hasPrefix("www.") {
                host = String(host.dropFirst(4))
            }
            guard host == self.host, Self.nonstandardPort(in: parts) == port else {
                return nil
            }
            if let item {
                guard parts.path == path || parts.path == path + "/" || path == parts.path + "/" else {
                    return nil
                }
                // A form's own submit writes spaces as +.
                return parts.percentEncodedQueryItems?.first(where: { $0.name == item })?.value?
                    .replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            }
            guard parts.percentEncodedPath.hasPrefix(path) else {
                return nil
            }
            let rest = String(parts.percentEncodedPath.dropFirst(path.count))
            guard !rest.isEmpty, !rest.contains("/") else {
                return nil
            }
            return rest.removingPercentEncoding
        }

        /// An explicit default port is the same as leaving it off.
        private static func nonstandardPort(in parts: URLComponents) -> Int? {
            let scheme = parts.scheme?.lowercased()
            guard let port = parts.port,
                  !(scheme == "http" && port == 80),
                  !(scheme == "https" && port == 443) else {
                return nil
            }
            return port
        }
    }

    // MARK: - learned from sites you visit (OpenSearch)

    private static var file: URL {
        Store.file("search-sites.json")
    }
    private static var loaded: [SearchSite]?
    /// Never more than this many: the oldest go first.
    static let most = 40

    static var learned: [SearchSite] {
        if let loaded {
            return loaded
        }
        let read = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([SearchSite].self, from: $0) } ?? []
        // Named by their address, whatever an earlier build wrote.
        let kept = read.filter { Keyword.accepts($0.template) && sameSite($0.template, $0.host) }
            .map { SearchSite(name: $0.host, host: $0.host, template: $0.template) }
        loaded = kept
        return kept
    }

    /// What a page's `<link rel="search">` asks, in Search's own world: the
    /// description's address, only on the page's own site and over https.
    static let lookup = """
    (function () {
      var link = document.querySelector('link[rel~="search"][type="application/opensearchdescription+xml"][href]');
      return link ? link.href : null;
    })();
    """

    /// A site's own home page, open in an ordinary tab, has said where its
    /// search is: the description is read from that site — https only, 64 KB
    /// at most, without the browser's cookies — and the site joins the list.
    /// Nothing is ever fetched for a site not visited, in the background or
    /// from a private tab (see Browser, where this is called).
    static func learn(from page: URL, description: URL) {
        guard page.scheme == "https",
              description.scheme == "https",
              let host = siteHost(page.absoluteString),
              sameSite(description.absoluteString, host),
              !builtIn.contains(where: { Vault.registrable(bare($0.host)) == Vault.registrable(host) }),
              !learned.contains(where: { $0.host == host }) else {
            return
        }
        var request = URLRequest(url: description, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        // Redirected only within the site: nothing is read from one not visited.
        let configuration = URLSessionConfiguration.ephemeral
        // Read for a page of Personal's: it goes the way that page did.
        ProxyNetwork.stamp(configuration, for: Profile.personalID)
        let session = URLSession(
            configuration: configuration,
            delegate: SameSiteRedirects(host: host),
            delegateQueue: .main
        )
        session.dataTask(with: request) { data, response, _ in
            defer { session.finishTasksAndInvalidate() }
            guard let data,
                  data.count <= 64 * 1024,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let found = OpenSearch.parse(data) else {
                return
            }
            let template = found.template
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    adopt(host: host, template: template)
                }
            }
        }.resume()
    }

    /// A learned site kept: named by its address, the only name it can't
    /// choose for itself, so the row and the chip say where the words go.
    /// (Its description's own name is left unread for that reason.)
    static func adopt(host: String, template: String) {
        guard Keyword.accepts(template),
              sameSite(template, host),
              !learned.contains(where: { $0.host == host }) else {
            return
        }
        var list = learned + [SearchSite(name: host, host: host, template: template)]
        if list.count > most {
            list.removeFirst(list.count - most)
        }
        loaded = list
        let snapshot = list
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
    }

    /// Forgotten, all of them: with the history (Browser.clearHistory).
    static func forget() {
        loaded = []
        try? FileManager.default.removeItem(at: file)
    }

    private static func bare(_ host: String) -> String {
        let first = host.split(separator: "/").first.map(String.init) ?? host
        return first.hasPrefix("www.") ? String(first.dropFirst(4)) : first
    }

    /// An address's host, without its www — a template's with its %s filled.
    private static func siteHost(_ address: String) -> String? {
        guard let url = URL(string: address.replacingOccurrences(of: "%s", with: "x")),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host()?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// `address` is on the same site as `host` — the same registrable
    /// domain, as the public suffix list has it, so foo.github.io can't name
    /// github.io — and so the words go where the page said they would.
    static func sameSite(_ address: String, _ host: String) -> Bool {
        guard let other = siteHost(address) else {
            return false
        }
        let mine = bare(host)
        return other == mine || Vault.registrable(other) == Vault.registrable(mine)
    }
}

/// An OpenSearch description: its short name, and the address its HTML
/// results come from, with the words as %s. Anything it asks for besides
/// the words — a page number, a language — is left out if optional, and the
/// description refused if not.
enum OpenSearch {
    static func parse(_ data: Data) -> (name: String, template: String)? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), var template = reader.template else {
            return nil
        }
        template = template.replacingOccurrences(of: "{searchTerms}", with: "%s")
        // Optional parameters, {name?}, go; any other left means a value
        // this can't supply.
        template = template.replacingOccurrences(of: #"\{[^{}]*\?\}"#, with: "", options: .regularExpression)
        guard !template.contains("{"), template.components(separatedBy: "%s").count == 2 else {
            return nil
        }
        return (reader.name, template)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var name = ""
        var template: String?
        private var inName = false

        func parser(
            _ parser: XMLParser,
            didStartElement element: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "ShortName" {
                inName = true
            }
            if local == "Url",
               template == nil,
               (attributes["type"] ?? "").lowercased() == "text/html",
               (attributes["method"] ?? "get").lowercased() == "get",
               let found = attributes["template"] {
                template = found
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inName {
                name += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "ShortName" {
                inName = false
            }
        }
    }
}

/// A description's fetch, redirected only within the site it was asked of.
private final class SameSiteRedirects: NSObject, URLSessionTaskDelegate {
    let host: String
    init(host: String) {
        self.host = host
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let next = request.url
        let allowed = next?.scheme == "https" && next.map { url in
            MainActor.assumeIsolated { SiteSearch.sameSite(url.absoluteString, host) }
        } == true
        completionHandler(allowed ? request : nil)
    }
}
