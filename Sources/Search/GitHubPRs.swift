import Foundation

// GitHub's pull request inbox (github.com/pulls/inbox) as a live folder.
//
// The inbox is not a feed: it is the open pull requests that ask for the
// person's review or involve them (authored, assigned or mentioned), and
// GitHub answers that only through its search API with a token. The URL is
// still what is typed into New Live Folder…; Feed.load hands it here.
//
// The token is kept in the macOS keychain under this app's own name, as
// saved passwords are, and is sent only to api.github.com over https, with
// no cookies, no cache and no redirect followed. A test run keeps its token
// in memory and may point the API at a loopback server of its own
// (github.testAPI); nothing else may.

enum GitHubPRs {
    /// The folder's feed address and its name.
    static let inbox = URL(string: "https://github.com/pulls/inbox")!
    static let name = "GitHub Pull Requests"

    /// Longer than an ordinary live folder's twelve posts: an inbox of
    /// review requests and pull requests waiting on others easily passes
    /// twelve, and none should be silently cut off.
    static let most = 50

    /// Whether an address is GitHub's pull request inbox.
    static func isInbox(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == "github.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil
        else { return false }
        var path = url.path(percentEncoded: false).lowercased()
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        return path == "/pulls/inbox"
    }

    /// The searches whose union is the inbox, in the order roles win when a
    /// pull request is in more than one: waiting for the person's review,
    /// assigned to them, authored by them, and the rest they're involved in
    /// (mentioned or commented on). Together they cover the inbox's Review
    /// requested, Assigned to me, Authored by me and Involves me.
    static let searches: [(query: String, role: FeedRole)] = [
        ("is:pr is:open review-requested:@me", .review),
        ("is:pr is:open assignee:@me", .assigned),
        ("is:pr is:open author:@me", .authored),
        ("is:pr is:open involves:@me", .involved),
    ]

    /// Where the API is. api.github.com, except in a test run with a
    /// loopback stand-in set in github.testAPI.
    static var apiBase: URL {
        if Store.testing, let text = Store.settings.string(forKey: "github.testAPI"), !text.isEmpty,
           let url = URL(string: text), url.scheme?.lowercased() == "http",
           ["127.0.0.1", "localhost", "::1"].contains(url.host()?.lowercased() ?? ""),
           url.user == nil, url.password == nil {
            return url
        }
        return URL(string: "https://api.github.com")!
    }

    /// One search's address, the query percent-encoded in q.
    static func searchURL(query: String, base: URL = apiBase) -> URL? {
        guard var parts = URLComponents(url: base.appendingPathComponent("search/issues"),
                                        resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "100"),
        ]
        return parts.url
    }

    /// A search request with the token in its Authorization header, never in
    /// the address.
    static func request(url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Search", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// One pull request as the API sent it, before the folder reads it.
    struct Found: Equatable {
        let title: String
        let link: URL
        let updated: String
        let state: PullRequestStatus
        let role: FeedRole
    }

    private struct Answer: Decodable {
        let items: [Raw]
    }

    private struct Raw: Decodable {
        let title: String?
        let htmlURL: String?
        let updatedAt: String?
        let state: String?
        let draft: Bool?
        let pullRequest: PullRequest?

        enum CodingKeys: String, CodingKey {
            case title
            case htmlURL = "html_url"
            case updatedAt = "updated_at"
            case state, draft
            case pullRequest = "pull_request"
        }
    }

    private struct PullRequest: Decodable {
        let mergedAt: String?

        enum CodingKeys: String, CodingKey {
            case mergedAt = "merged_at"
        }
    }

    /// What a search answered, as sent; `merge` orders them. Nil when the
    /// answer isn't GitHub's JSON.
    static func parse(_ data: Data, role: FeedRole) -> [Found]? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        return answer.items.compactMap { raw in
            guard let text = raw.htmlURL, let link = URL(string: text),
                  link.scheme?.lowercased() == "https", link.host()?.lowercased() == "github.com",
                  link.user == nil, link.password == nil,
                  PullRequestStatus.path(for: link) != nil
            else { return nil }
            let title = Feed.clean(raw.title ?? "", html: false)
            let state: PullRequestStatus
            if raw.pullRequest?.mergedAt != nil || raw.state?.lowercased() == "merged" {
                state = .merged
            } else if raw.state?.lowercased() == "closed" {
                state = .closed
            } else if raw.draft == true {
                state = .draft
            } else {
                state = .open
            }
            return Found(title: title.isEmpty ? link.path : title, link: link,
                         updated: raw.updatedAt ?? "", state: state, role: role)
        }
    }

    /// Review requests first, then what needs attention, each newest update
    /// first: an inbox with more pull requests than fit never lets an own
    /// pull request's update push a review request off the folder.
    private static func rank(_ role: FeedRole) -> Int {
        switch role {
        case .review: 0
        case .assigned: 1
        case .authored: 2
        case .involved: 3
        }
    }

    /// The searches' answers as one folder: a pull request once (its first
    /// role winning), reviews before attention, newest update first within
    /// each, at most fifty.
    static func merge(_ lists: [[Found]]) -> [FeedItem] {
        var seen = Set<String>()
        var all: [(found: Found, order: Int)] = []
        for list in lists {
            for found in list {
                let key = found.link.absoluteString.lowercased()
                guard seen.insert(key).inserted else { continue }
                all.append((found, all.count))
            }
        }
        all.sort {
            let left = rank($0.found.role), right = rank($1.found.role)
            if left != right { return left < right }
            if $0.found.updated != $1.found.updated { return $0.found.updated > $1.found.updated }
            return $0.order < $1.order
        }
        return all.prefix(most).map {
            FeedItem(id: UUID(), title: $0.found.title, link: $0.found.link,
                     state: $0.found.state, role: $0.found.role)
        }
    }

    private final class Client: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        /// A session that keeps nothing: no cookies, no cache, no credentials.
        lazy var session: URLSession = {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            return URLSession(configuration: config, delegate: self, delegateQueue: nil)
        }()

        /// Never follow a redirect with the token still on the request.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let client = Client()

    static func load(token: String) async -> Result<Feed.Read, Feed.Problem> {
        guard !token.isEmpty else { return .failure(.needsGitHubToken) }
        let base = apiBase
        var answers: [[Found]] = []
        for search in searches {
            guard let url = searchURL(query: search.query, base: base) else { return .failure(.notAFeed) }
            switch await fetch(request(url: url, token: token), role: search.role) {
            case .failure(let problem): return .failure(problem)
            case .success(let found): answers.append(found)
            }
        }
        let items = merge(answers)
        return .success(Feed.Read(title: name, feed: inbox, items: items))
    }

    private static func fetch(_ request: URLRequest, role: FeedRole) async -> Result<[Found], Feed.Problem> {
        do {
            let (data, response) = try await client.session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failure(.notAFeed) }
            if http.statusCode == 401 || http.statusCode == 403 { return .failure(.githubRefused) }
            guard (200..<300).contains(http.statusCode) else { return .failure(.network) }
            guard data.count <= Feed.maxBytes else { return .failure(.tooBig) }
            guard let found = parse(data, role: role) else { return .failure(.notAFeed) }
            return .success(found)
        } catch {
            return .failure(.network)
        }
    }

    /// Asks for a GitHub token, keeps it in the keychain, and says whether
    /// one was kept. Called when an inbox folder is made without one and
    /// from the folder's menu to replace it.
    @MainActor
    static func askToken(_ then: @escaping (Bool) -> Void) {
        Ask.name("GitHub Token",
                 detail: "A GitHub token that can read the pull requests to show — a classic token with repo, or a fine-grained one with read access to Pull requests. It is kept in the macOS keychain and sent only to api.github.com.",
                 placeholder: "ghp_… or github_pat_…", confirm: "Save", secure: true) { typed in
            switch GitHubToken.save(typed) {
            case .kept: then(true)
            case .unavailable:
                Ask.tell("No Keychain Access", detail: "This copy of Search can’t keep a GitHub token in the keychain.")
                then(false)
            case .failed:
                Ask.tell("Couldn’t Keep the Token", detail: "The GitHub token couldn’t be saved in the keychain.")
                then(false)
            }
        }
    }
}

/// The GitHub token, in the login keychain and nowhere else, as saved
/// passwords are kept (Vault). A test run keeps its own in memory for the
/// run.
enum GitHubToken {
    enum Saved { case kept, unavailable, failed }

    private static let service = "com.officecommun.search.github"
    private static let account = "token"
    nonisolated(unsafe) private static var rehearsal: String?

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ token: String) -> Saved {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return .failed }
        if Store.testing {
            rehearsal = token
            return .kept
        }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrSynchronizable as String] = false
        item[kSecAttrLabel as String] = "Search — GitHub token"
        item[kSecAttrComment as String] = String(token.suffix(4))
        switch SecItemAdd(item as CFDictionary, nil) {
        case errSecSuccess: return .kept
        case errSecMissingEntitlement: return .unavailable
        default: return .failed
        }
    }

    /// The token, for a request about to go out. Nil when there is none.
    static func key() -> String? {
        if Store.testing { return rehearsal }
        var asked = query
        asked[kSecReturnData as String] = true
        asked[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// "••••1a2b" for one that is kept, without reading the token itself.
    static func hint() -> String? {
        if Store.testing { return rehearsal.map { "••••" + $0.suffix(4) } }
        var asked = query
        asked[kSecReturnAttributes as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(asked as CFDictionary, &found) == errSecSuccess,
              let attributes = found as? [String: Any]
        else { return nil }
        return "••••" + (attributes[kSecAttrComment as String] as? String ?? "")
    }

    static func forget() {
        rehearsal = nil
        guard !Store.testing else { return }
        SecItemDelete(query as CFDictionary)
    }
}
