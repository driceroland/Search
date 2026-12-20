import AppKit
import Foundation
import Network
import os
import Security

// Wi-Fi that wants a sign-in first: a café, a hotel, a campus gateway.
//
// Off unless Settings turns it on (Preferences.detectsCaptivePortals): while
// off there is no watcher and no request. While on, a look is taken only when
// the network changes, when a page fails to load in the way such a network
// makes it fail (Browser.fail), when a page's certificate fails (Dialogs), and
// once, shortly after a page arrives while the sign-in bar is up. Never on a
// timer.
//
// A look is two requests, to fixed addresses:
//
//   • http://captive.apple.com/hotspot-detect.html. Apple's own page, which says
//     "Success". A network that redirects or answers http itself shows here.
//   • https://8.8.8.8/. A network that answers every https address with a
//     certificate of its own, as some campus gateways do, shows here as a
//     certificate that isn't Google's. (Some such networks let Apple's name
//     through, which is why that one alone is not enough.)
//
// Either showing a gateway is a sign-in network; both getting through is
// online. Nothing is read from either beyond that, and nothing is kept.

@MainActor
final class CaptivePortal: ObservableObject {
    static let shared = CaptivePortal()

    /// Where to sign in, while a sign-in is wanted and the bar has not been
    /// put away. Nil otherwise: that is what hides the bar.
    @Published private(set) var portalURL: URL?

    /// Behind a sign-in network right now, whether or not the bar is showing
    /// (it may have been put away with ✕). Cleared as soon as a look gets through.
    private(set) var isBehindPortal = false

    /// Offered when the network says nothing about where its sign-in is.
    static let fallbackURL = URL(string: "http://captive.apple.com/")!

    // MARK: The two fixed addresses

    private nonisolated static let plainProbe = URL(string: "http://captive.apple.com/hotspot-detect.html")!
    private nonisolated static let expectedBody = "success"
    private nonisolated static let secureProbe = URL(string: "https://8.8.8.8/")!

    private static let log = Logger(subsystem: "Search", category: "CaptivePortal")

    // MARK: State

    private var monitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "CaptivePortal.path")
    private var running: Task<Bool, Never>?
    private var lastRun = Date.distantPast
    private var pathUp = true
    private var started = false
    /// Where a tab opened from the bar first landed: the sign-in page worth
    /// offering again. In memory only: gone when the network is, and at quit.
    private var remembered: URL?
    /// Tabs opened from the bar.
    private var openedFromBar: Set<UUID> = []

    private init() {}

    // MARK: Lifecycle

    /// Switched on in Settings, and running.
    var isOn: Bool {
        started
    }

    func setEnabled(_ on: Bool) {
        if on {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        guard !started else {
            return
        }
        started = true
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.pathChanged(up: up)
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func stop() {
        guard started else {
            return
        }
        started = false
        monitor?.cancel()
        monitor = nil
        running?.cancel()
        running = nil
        remembered = nil
        openedFromBar = []
        clear()
    }

    private func pathChanged(up: Bool) {
        guard started else {
            return
        }
        pathUp = up
        if !up {
            // No network at all is not a sign-in; and what was learned was
            // about the network that has gone.
            remembered = nil
            clear()
            return
        }
        // A new network (or the same one coming back) is when a sign-in
        // appears. Let the interface settle, then look.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            _ = await self?.run(force: true)
        }
    }

    /// Look now: a page failed to load. Coalesced: one look at a time, none
    /// within 2 seconds of the last.
    func checkNow() {
        guard started else {
            return
        }
        Task { [weak self] in
            _ = await self?.run(force: false)
        }
    }

    /// Look once, a moment from now: a page has just arrived while the bar is up.
    func checkSoon() {
        guard started else {
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            _ = await self?.run(force: false)
        }
    }

    /// For a page whose certificate has failed: is this Mac behind a sign-in
    /// network? Looks, unless it has in the last two seconds. False when off,
    /// so the person gets the ordinary question.
    func confirm() async -> Bool {
        guard started, pathUp else {
            return false
        }
        if Date().timeIntervalSince(lastRun) < 2 {
            return isBehindPortal
        }
        return await run(force: false)
    }

    /// The failures a sign-in network makes: a held connection, a dropped one,
    /// a certificate that isn't the site's. Not "no such page".
    nonisolated static func looksLikeGateway(_ code: Int) -> Bool {
        tlsCodes.contains(code) || [
            NSURLErrorTimedOut,
            NSURLErrorCannotConnectToHost,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorCannotFindHost,
            NSURLErrorDNSLookupFailed,
        ].contains(code)
    }

    /// Could a sign-in network be what put this certificate there? Public
    /// names only: a router, a .local name or a bare hostname on this network
    /// really is its own, and the sign-in's own name is where you sign in.
    func mayBeIntercepted(_ host: String) -> Bool {
        let host = host.lowercased()
        guard host.contains("."), !isPortalHost(host) else {
            return false
        }
        // Addresses, of any kind: not names a gateway stands in for.
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) {
            return false
        }
        for suffix in [".local", ".lan", ".home", ".internal", ".localdomain", ".home.arpa"]
            where host.hasSuffix(suffix) {
            return false
        }
        return true
    }

    /// Is this the sign-in's own name: the one place a bad certificate must
    /// still get the ordinary question, since that is where the sign-in is?
    func isPortalHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return [portalURL, remembered, Self.fallbackURL]
            .contains { $0?.host?.lowercased() == host }
    }

    // MARK: Actions

    func openPortal(in browser: Browser) {
        let url = portalURL ?? remembered ?? Self.fallbackURL
        let tab = browser.open(url, foreground: true)
        openedFromBar.insert(tab.id)
    }

    /// Put the bar away without leaving the network: not shown again until a
    /// look has got through once and the network has come back to wanting one.
    func dismiss() {
        portalURL = nil
    }

    /// Online, or no network at all: nothing to sign in to.
    func clear() {
        openedFromBar = []
        isBehindPortal = false
        if portalURL != nil {
            portalURL = nil
        }
    }

    /// A page committed in a tab. If the bar sent that tab, where it landed
    /// first is the sign-in page to offer again, for this network only.
    func learn(from url: URL?, in tabID: UUID) {
        // While the network still wants a sign-in, the last page a tab opened from the bar
        // arrives at is the sign-in page itself, past any redirect the page makes.
        guard isBehindPortal, openedFromBar.contains(tabID), let url = Self.signInURL(url) else {
            return
        }
        remembered = url
    }

    /// A sign-in address worth opening: http or https, with a host. Nothing
    /// else a network might name (a file, an app's own scheme) is offered.
    private static func signInURL(_ url: URL?) -> URL? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    // MARK: Taking a look

    /// One look at a time; everyone who asks while one is out gets its answer.
    /// Returns whether this Mac is behind a sign-in network.
    @discardableResult
    private func run(force: Bool) async -> Bool {
        guard started, pathUp else {
            return false
        }
        if let running {
            return await running.value
        }
        if !force, Date().timeIntervalSince(lastRun) < 2 {
            return isBehindPortal
        }

        let task = Task { [weak self] () -> Bool in
            let outcome = await CaptivePortal.probe()
            guard let self, !Task.isCancelled else {
                return false
            }
            return self.apply(outcome)
        }
        running = task
        let behind = await task.value
        running = nil
        lastRun = Date()
        return behind
    }

    private func apply(_ outcome: Outcome) -> Bool {
        guard started else {
            return false
        }
        switch outcome {
        case .online:
            Self.log.debug("online")
            clear()
            return false
        case .unreachable:
            // Nothing answered either way: a dead network, not a sign-in.
            // What was known stays as it is rather than flickering.
            Self.log.debug("unreachable")
            return isBehindPortal
        case .portal(let redirect, let intercepted, let why):
            Self.log.debug("sign-in network (\(why, privacy: .public))")
            let wasBehind = isBehindPortal
            isBehindPortal = true
            // Where the network pointed; else where an earlier sign-in landed
            // on this network; else, for one that answers https itself, that
            // same address (the certificate question, then its page); else
            // Apple's. Only brought back up when the network is new to us:
            // ✕ stays put until a look has got through in between.
            if !wasBehind || portalURL != nil {
                portalURL = Self.signInURL(redirect) ?? remembered
                    ?? (intercepted ? Self.secureProbe : Self.fallbackURL)
            }
            return true
        }
    }

    // MARK: The look itself

    enum Outcome: Sendable {
        case online
        case portal(redirect: URL?, intercepted: Bool, why: String)
        case unreachable
    }

    private enum Leg: Sendable {
        case clear // the real answer came back
        case redirected(URL?) // sent to another host
        case wrongAnswer // an answer a gateway or proxy gives
        case intercepted // a certificate that isn't the site's
        case silent // timeout, refused, no route
    }

    private nonisolated static func probe() async -> Outcome {
        async let secure = leg(secureProbe, expecting: nil)
        async let plain = leg(plainProbe, expecting: expectedBody)
        let (https, http) = await (secure, plain)
        // A network that redirects http says where its sign-in is.
        if case .redirected(let url) = http {
            return .portal(redirect: url, intercepted: false, why: "http redirected")
        }
        // One that answers https with its own certificate: opening that same
        // address reaches it.
        if case .intercepted = https {
            return .portal(redirect: nil, intercepted: true, why: "https certificate isn't the site's")
        }
        if case .wrongAnswer = http {
            return .portal(redirect: nil, intercepted: false, why: "http answered by something else")
        }
        if case .clear = https {
            return .online
        }
        if case .clear = http {
            return .online
        }
        return .unreachable
    }

    /// One request. With `expecting`, the answer must be the 200 that has that
    /// word in it; without, only the certificate matters, and any answer
    /// through a trusted handshake is the real thing.
    private nonisolated static func leg(_ url: URL, expecting expected: String?) async -> Leg {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let watcher = LegWatcher(tracksRedirects: expected != nil)
        var request = URLRequest(url: url)
        request.setValue("Search/captive-probe", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request, delegate: watcher)
            if let redirect = watcher.redirect {
                return .redirected(redirect)
            }
            guard let http = response as? HTTPURLResponse else {
                return .wrongAnswer
            }
            guard let expected else {
                return .clear
            }
            let body = String(decoding: data.prefix(2048), as: UTF8.self)
            if http.statusCode == 200, body.lowercased().contains(expected) {
                return .clear
            }
            // 401, 403, 407 and 511 aren't anything Apple's page says: an
            // intermediary is. Another failure is that host having a bad moment.
            return [200, 401, 403, 407, 511].contains(http.statusCode) ? .wrongAnswer : .silent
        } catch {
            if let redirect = watcher.redirect {
                return .redirected(redirect)
            }
            let code = (error as NSError).code
            if watcher.untrusted || tlsCodes.contains(code) {
                return .intercepted
            }
            return .silent
        }
    }

    /// The ways URLSession says a certificate isn't right.
    nonisolated static let tlsCodes: Set<Int> = [
        NSURLErrorSecureConnectionFailed,
        NSURLErrorServerCertificateHasBadDate,
        NSURLErrorServerCertificateUntrusted,
        NSURLErrorServerCertificateHasUnknownRoot,
        NSURLErrorServerCertificateNotYetValid,
        NSURLErrorClientCertificateRejected,
        NSURLErrorClientCertificateRequired,
    ]
}

/// Watches one request: stops at a redirect to another host (when asked to
/// track them), and notes a certificate that fails (the connection is then
/// refused by the system's default handling, as for any page).
private final class LegWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let tracksRedirects: Bool
    private var _redirect: URL?
    private var _untrusted = false

    init(tracksRedirects: Bool) {
        self.tracksRedirects = tracksRedirects
    }

    var redirect: URL? {
        lock.withLock { _redirect }
    }
    var untrusted: Bool {
        lock.withLock { _untrusted }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard tracksRedirects else {
            completionHandler(nil)
            return
        }
        // To the same name (http to https, say) is the site's own tidying:
        // followed. To anywhere else is a network sending you to sign in:
        // noted, and not followed.
        let from = task.originalRequest?.url?.host?.lowercased()
        if let to = request.url, let host = to.host?.lowercased(), host == from {
            completionHandler(request)
            return
        }
        if let to = request.url {
            lock.withLock { _redirect = to }
        }
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if !SecTrustEvaluateWithError(trust, nil) {
            lock.withLock { _untrusted = true }
        }
        // Default handling still refuses it: nothing is ever sent to it.
        completionHandler(.performDefaultHandling, nil)
    }
}
