import Foundation
import WebKit

// A site in Developer Mode may reach servers on this Mac, if you say so:
// LangGraph's Studio, an https page, works on the dev server you run at
// http://127.0.0.1:2024.
//
// WebKit blocks that as mixed content, where Chrome and Firefox let an https
// page ask localhost. Its own way out (LocalNetworkAccessEnabled, with a
// question to the app) isn't in a shipping macOS yet: on 27.2 the flag is
// there, and turning it on still leaves every request blocked.
//
// So on a site with this on, the page's fetch, XMLHttpRequest and
// EventSource to http://localhost, 127.0.0.0/8 or [::1] are given another
// scheme, which Search answers by asking the server itself. WebKit still
// holds the answer to CORS, so a server that doesn't name the site stays
// unread. It sends no preflight to a scheme of ours, though, so that is
// asked here, before the request it is about.
//
// Off for every site until its site card says otherwise, and then for that
// https site's own page only: never a frame of another site in it. No
// cookies go or are kept. Not covered: web sockets, a page's workers, and a
// site whose Content-Security-Policy lists the local addresses it may reach.

@MainActor
final class LocalServers: NSObject, WKURLSchemeHandler {
    static let shared = LocalServers()
    nonisolated static let scheme = "search-local"

    /// Told to WebKit the first time a site is let through, not before: until
    /// then the scheme is as blocked as http is, on every page.
    private static let opened: Bool = {
        let secure = NSSelectorFromString("_registerURLSchemeAsSecure:")
        guard Web.pool.responds(to: secure) else {
            return false
        }
        _ = Web.pool.perform(secure, with: scheme)
        return true
    }()

    /// Whether to offer the switch: this WebKit can be told.
    static var possible: Bool {
        Web.pool.responds(to: NSSelectorFromString("_registerURLSchemeAsSecure:"))
    }

    /// localhost, 127.0.0.0/8 written out, and ::1. Not .test or .localhost
    /// names, which DNS could point at another machine.
    nonisolated static func reaches(_ host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host == "localhost" || host == "::1" {
            return true
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127"
            && parts.allSatisfy { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isASCII) && UInt8($0) != nil }
    }

    /// The server's own address for one of ours.
    nonisolated static func target(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == scheme,
              let host = url.host(percentEncoded: false),
              reaches(host),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil,
              parts.password == nil
        else {
            return nil
        }
        parts.scheme = "http"
        return parts.url
    }

    /// Whether a request with this Origin, from the page at `page`, is the
    /// page's own: an https site's, and not a frame of another's.
    nonisolated static func own(origin: String?, page: URL?) -> Bool {
        guard let origin = origin.flatMap(URL.init(string:)),
              let page,
              origin.scheme?.lowercased() == "https",
              page.scheme?.lowercased() == "https",
              let host = origin.host()?.lowercased(),
              !host.isEmpty
        else {
            return false
        }
        return host == page.host()?.lowercased() && (origin.port ?? 443) == (page.port ?? 443)
    }

    // MARK: - the page's side

    /// The page's script, on a site that has this on; nil everywhere else.
    static func script(for url: URL?, shy: Bool) -> String? {
        guard DevMode.shared.reachesLocal(url, shy: shy), opened else {
            return nil
        }
        return page
    }

    private static let page = """
    (() => {
      const local = (h) => h === "localhost" || h === "[::1]" || /^127\\.\\d+\\.\\d+\\.\\d+$/.test(h);
      const moved = (address) => {
        try {
          const url = new URL(address, document.baseURI);
          if (url.protocol === "http:" && local(url.hostname) && !url.username && !url.password)
            return "\(scheme)" + url.href.slice(4);
        } catch (e) {}
        return null;
      };
      const fetch = window.fetch;
      window.fetch = async function (input, init) {
        const request = input instanceof Request;
        const address = request ? input.url : String(input);
        const to = moved(address);
        if (!to) return fetch.call(this, input, init);
        let from = init;
        if (request) {
          // A Request's address can't be changed: the same one again, its
          // body read out, with what init says on top.
          const whole = new Request(input, init);
          const body = whole.method === "GET" || whole.method === "HEAD" ? undefined : await whole.arrayBuffer();
          from = { method: whole.method, headers: whole.headers, body, signal: whole.signal, mode: whole.mode,
                   credentials: whole.credentials, cache: whole.cache, redirect: whole.redirect };
        }
        const response = await fetch.call(this, to, from);
        try { Object.defineProperty(response, "url", { value: new URL(address, document.baseURI).href }); } catch (e) {}
        return response;
      };
      const open = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function (method, address, ...rest) {
        return open.call(this, method, moved(address) || address, ...rest);
      };
      const Source = window.EventSource;
      if (Source) window.EventSource = new Proxy(Source, {
        construct: (target, [address, ...rest], made) => Reflect.construct(target, [moved(address) || address, ...rest], made),
      });
    })();
    """

    // MARK: - Search's side

    private final class Exchange {
        let task: WKURLSchemeTask
        let request: URLRequest
        /// Still asking the server whether it takes the request.
        var asking = false
        var data: URLSessionDataTask?
        init(task: WKURLSchemeTask, request: URLRequest) {
            self.task = task
            self.request = request
        }
    }

    private var open: [ObjectIdentifier: Exchange] = [:]

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        // This Mac is never asked through a proxy.
        config.connectionProxyDictionary = [:]
        // A stream can be quiet for as long as the server thinks.
        config.timeoutIntervalForRequest = 24 * 60 * 60
        // Each open stream holds a connection.
        config.httpMaximumConnectionsPerHost = 64
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let origin = task.request.value(forHTTPHeaderField: "Origin")
        // Asked again for every request: the switch turned off counts at once
        // on a page already open.
        guard let url = task.request.url,
              let target = Self.target(url),
              Self.own(origin: origin, page: webView.url),
              DevMode.shared.reachesLocal(webView.url, shy: !webView.configuration.websiteDataStore.isPersistent)
        else {
            task.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        var request = task.request
        request.url = target
        request.mainDocumentURL = nil
        request.timeoutInterval = 24 * 60 * 60
        request.setValue(nil, forHTTPHeaderField: "Cookie")
        let exchange = Exchange(task: task, request: request)
        open[ObjectIdentifier(task)] = exchange
        if let preflight = Self.preflight(for: request) {
            exchange.asking = true
            send(preflight, for: exchange)
        } else {
            send(request, for: exchange)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        open.removeValue(forKey: ObjectIdentifier(task))?.data?.cancel()
    }

    private func send(_ request: URLRequest, for exchange: Exchange) {
        let data = session.dataTask(with: request)
        exchange.data = data
        data.resume()
    }

    private func exchange(of task: URLSessionTask) -> Exchange? {
        open.values.first { $0.data === task }
    }

    private func fail(_ exchange: Exchange, _ error: Error) {
        guard open.removeValue(forKey: ObjectIdentifier(exchange.task)) != nil else {
            return
        }
        exchange.data?.cancel()
        exchange.task.didFailWithError(error)
    }

    // MARK: - CORS's preflight

    /// What only the browser says itself: a page can't set these.
    private nonisolated static let plain: Set<String> = [
        "accept-encoding",
        "user-agent",
        "origin",
        "referer",
        "host",
        "connection",
        "content-length",
    ]

    /// Whether a header a page may set goes without asking: Fetch's
    /// CORS-safelisted request-headers, values included, and the cache and
    /// priority values the browser adds itself (a page writing others asks).
    nonisolated static func safe(_ name: String, _ value: String) -> Bool {
        guard value.utf8.count <= 128 else {
            return false
        }
        let unsafe = value.unicodeScalars.contains { c in
            (c.value < 0x20 && c != "\t") || c.value == 0x7F || "\"():<>?@[\\]{}".unicodeScalars.contains(c)
        }
        let words = value.unicodeScalars.allSatisfy { c in
            c.isASCII && (CharacterSet.alphanumerics.contains(c) || " *,-.;=".unicodeScalars.contains(c))
        }
        switch name {
        case "accept":
            return !unsafe
        case "accept-language", "content-language":
            return words
        case "content-type":
            let type = value.split(separator: ";").first
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            return !unsafe && ["text/plain", "multipart/form-data", "application/x-www-form-urlencoded"].contains(type)
        case "cache-control":
            return ["no-cache", "max-age=0"].contains(value.lowercased())
        case "pragma":
            return value.lowercased() == "no-cache"
        case "priority":
            return value.range(of: #"^u=[0-7](, ?i)?$|^i$"#, options: .regularExpression) != nil
        default:
            return false
        }
    }

    /// The headers a server has to agree to first, in lower case, sorted.
    nonisolated static func asked(_ request: URLRequest) -> [String] {
        (request.allHTTPHeaderFields ?? [:]).compactMap { name, value in
            let name = name.lowercased()
            if plain.contains(name) || name.hasPrefix("sec-") || safe(name, value) {
                return nil
            }
            return name
        }.sorted()
    }

    /// The question to ask before `request`, where CORS wants one.
    nonisolated static func preflight(for request: URLRequest) -> URLRequest? {
        let method = request.httpMethod ?? "GET"
        let headers = asked(request)
        guard let url = request.url, !headers.isEmpty || !["GET", "HEAD", "POST"].contains(method) else {
            return nil
        }
        var ask = URLRequest(url: url)
        ask.httpMethod = "OPTIONS"
        ask.setValue("*/*", forHTTPHeaderField: "Accept")
        ask.setValue(request.value(forHTTPHeaderField: "Origin"), forHTTPHeaderField: "Origin")
        ask.setValue(method, forHTTPHeaderField: "Access-Control-Request-Method")
        if !headers.isEmpty {
            ask.setValue(
                headers.joined(separator: ","),
                forHTTPHeaderField: "Access-Control-Request-Headers"
            )
        }
        return ask
    }

    /// Whether the server's answer lets `request` be sent. Whether the page
    /// may read what comes back is WebKit's to say, from the answer to the
    /// request itself.
    nonisolated static func agrees(_ response: HTTPURLResponse, to request: URLRequest) -> Bool {
        func list(_ name: String) -> [String] {
            (response.value(forHTTPHeaderField: name) ?? "").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        guard (200..<300).contains(response.statusCode),
              let origin = response.value(forHTTPHeaderField: "Access-Control-Allow-Origin"),
              origin == "*" || origin == request.value(forHTTPHeaderField: "Origin")
        else {
            return false
        }
        let method = request.httpMethod ?? "GET"
        let methods = list("Access-Control-Allow-Methods")
        guard ["GET", "HEAD", "POST"].contains(method) || methods.contains(method) || methods.contains("*")
        else {
            return false
        }
        let headers = Set(list("Access-Control-Allow-Headers").map { $0.lowercased() })
        // Authorization has to be named: * doesn't cover it.
        return asked(request).allSatisfy { headers.contains($0) || ($0 != "authorization" && headers.contains("*")) }
    }
}

extension LocalServers: @preconcurrency URLSessionDataDelegate {
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let exchange = exchange(of: dataTask),
              let http = response as? HTTPURLResponse,
              let url = exchange.task.request.url
        else {
            completionHandler(.cancel)
            return
        }
        if exchange.asking {
            completionHandler(.cancel)
            guard Self.agrees(http, to: exchange.request) else {
                fail(exchange, URLError(.noPermissionsToReadFile))
                return
            }
            exchange.asking = false
            send(exchange.request, for: exchange)
            return
        }
        // Already unpacked by URLSession, so neither is true any more; and
        // what it sets is kept nowhere.
        var headers = http.allHeaderFields as? [String: String] ?? [:]
        for name in headers.keys
            where ["content-encoding", "content-length", "set-cookie", "cache-control"].contains(name.lowercased()) {
            headers[name] = nil
        }
        // WebKit takes an answer from a scheme of ours as fresh for good: the
        // same GET a while later was never asked again.
        headers["Cache-Control"] = "no-store"
        guard let answer = HTTPURLResponse(
            url: url,
            statusCode: http.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )
        else {
            completionHandler(.cancel)
            fail(exchange, URLError(.badServerResponse))
            return
        }
        exchange.task.didReceive(answer)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        exchange(of: dataTask)?.task.didReceive(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // A preflight's own end is nobody's: by then its request is the one kept.
        guard let exchange = exchange(of: task) else {
            return
        }
        if let error {
            fail(exchange, error)
            return
        }
        open.removeValue(forKey: ObjectIdentifier(exchange.task))
        exchange.task.didFinish()
    }

    /// Only within the same server: a hop elsewhere would take the page
    /// somewhere it was never let reach. A preflight follows none.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let exchange = exchange(of: task) else {
            completionHandler(nil)
            return
        }
        let from = exchange.request.url, to = request.url
        guard !exchange.asking, to?.scheme == "http", to?.host() == from?.host(), to?.port == from?.port else {
            completionHandler(nil)
            fail(exchange, URLError(.redirectToNonExistentLocation))
            return
        }
        completionHandler(request)
    }
}
