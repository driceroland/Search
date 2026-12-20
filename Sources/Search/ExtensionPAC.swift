import Foundation
import WebKit

/// A PAC script, run where it can't reach Search: in a web page of its own,
/// in WebKit's sandboxed web content process, with nothing but the helpers
/// every PAC script expects. The page has a data store of its own, kept in
/// memory, so the process is its own too, never a tab's; it may load
/// nothing and go nowhere. dnsResolve and myIpAddress are asked of Search
/// through prompt(), which waits as they must, and answered here.
///
/// Every step is given `limit` seconds on the clock. A script still running
/// then (a loop, at the top or in FindProxyForURL) has its process ended,
/// and the next answer starts a fresh page. WebKit's page is the main
/// thread's, so the relay hops there and back for each answer.
final class PACScript: @unchecked Sendable {
    let source: String
    /// How dnsResolve looks a name up; a test puts a slow one in.
    nonisolated(unsafe) var lookUp: @Sendable (String) -> String? = { PACScript.resolve($0) }
    @MainActor private var page: PACPage?
    /// A script whose loading ran out of time: it would only do so again.
    @MainActor private var hopeless = false

    init(_ source: String) {
        self.source = source
    }

    /// The longest a script may run for one step, in seconds: loading, or one
    /// answer, lookups included. One that loops would otherwise hold every
    /// connection waiting on an answer until the extension is turned off.
    static let limit = 2.0

    /// The longest script taken, in bytes, as pacScript.data or a data: URL.
    static let largest = 1_000_000
    static let tooBig = "A PAC script can be up to 1 MB."

    enum Found: Equatable { case answer(String), failed, stopped }

    /// FindProxyForURL's answer; failed when the script throws or answers
    /// something that isn't a string, stopped when it ran out of time.
    @MainActor
    func ask(url: String, host: String) async -> Found {
        guard !hopeless else {
            return .stopped
        }
        let page = self.page ?? PACPage(lookUp: lookUp)
        self.page = page
        switch await page.answer(source: source, url: url, host: host) {
        case .answered(let text):
            return .answer(text)
        case .failed:
            return .failed
        case .stopped(let loading):
            if self.page === page {
                self.page = nil
            }
            if loading {
                hopeless = true
            }
            return .stopped
        }
    }

    /// The page's process, for tests.
    @MainActor var process: pid_t? {
        page?.process
    }
}

/// The page a PAC script runs in, one step at a time, so each has the whole
/// limit.
@MainActor
final class PACPage: NSObject, WKUIDelegate, WKNavigationDelegate {
    enum Outcome { case answered(String), failed, stopped(loading: Bool) }

    private var web: WKWebView?
    private var loaded = false
    private var opened: CheckedContinuation<Bool, Never>?
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var due = DispatchTime.now()
    private let lookUp: @Sendable (String) -> String?
    /// The page, and its process, go after this long without a question.
    private var idle: DispatchWorkItem?
    static let rest = 120.0

    /// No address to load from, no script but the ones given here, nothing
    /// to fetch, frame or connect to. eval stays, for scripts that use it.
    static let html = """
    <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-eval'">
    """

    /// What the prompts carry: the helpers below are the only callers meant,
    /// and a script that prompts itself gets no more than they would.
    static let resolveAsk = "search.pac.dnsResolve", addressAsk = "search.pac.myIpAddress"
    static let bridge = """
    function dnsResolve(host) { return prompt("\(resolveAsk)", String(host)); }
    function myIpAddress() { return prompt("\(addressAsk)", "") || "127.0.0.1"; }
    """

    /// Run before the script: no WebRTC in the page, nor in a frame of it.
    static let sealedCheck = """
    (function () {
      var f = document.createElement("iframe"); document.documentElement.appendChild(f);
      var w = f.contentWindow, names = ["RTCPeerConnection", "webkitRTCPeerConnection"];
      var open = names.some(function (n) { return typeof window[n] !== "undefined" || (w && typeof w[n] !== "undefined"); });
      f.remove();
      return open ? "open" : "sealed";
    })()
    """

    init(lookUp: @escaping @Sendable (String) -> String?) {
        self.lookUp = lookUp
    }

    var process: pid_t? {
        guard let web,
              web.responds(to: NSSelectorFromString("_webProcessIdentifier")),
              let pid = web.value(forKey: "_webProcessIdentifier") as? Int,
              pid > 0 else {
            return nil
        }
        return pid_t(pid)
    }

    func answer(source: String, url: String, host: String) async -> Outcome {
        if busy {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            busy = true
        }
        defer {
            if waiting.isEmpty {
                busy = false
            } else {
                waiting.removeFirst().resume()
            }
            rested()
        }
        if !loaded {
            switch await load(source) {
            case .failed:
                return .failed
            case .stopped:
                return .stopped(loading: true)
            case .answered:
                break
            }
        }
        let outcome = await run { web, done in
            web.callAsyncJavaScript(
                "return FindProxyForURL(url, host)",
                arguments: ["url": url, "host": host],
                in: nil,
                in: .page
            ) { result in
                done((try? result.get()) as? String)
            }
        }
        if case .stopped = outcome {
            return .stopped(loading: false)
        }
        return outcome
    }

    private func load(_ source: String) async -> Outcome {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        // The Content-Security-Policy doesn't hold WebRTC (a STUN server is a
        // way out) or DNS prefetching (a name looked up is a word sent): both
        // off, as WebKit's own preferences allow.
        for (key, setter) in [
            ("peerConnectionEnabled", "_setPeerConnectionEnabled:"),
            ("DNSPrefetchingEnabled", "_setDNSPrefetchingEnabled:"),
        ]
            where configuration.preferences.responds(to: NSSelectorFromString(setter)) {
            configuration.preferences.setValue(false, forKey: key)
        }
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.uiDelegate = self
        web.navigationDelegate = self
        self.web = web
        let opened = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            self.opened = done
            web.loadHTMLString(Self.html, baseURL: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + PACScript.limit) { [weak self] in self?.open(false) }
        }
        guard opened, self.web === web else {
            stop()
            return .stopped(loading: true)
        }
        // Where WebKit has no such preference, or ignores it, a peer
        // connection would be there all the same: the script isn't run.
        let sealed = await run { web, done in
            web.evaluateJavaScript(Self.sealedCheck) { value, _ in done(value as? String) }
        }
        guard case .answered("sealed") = sealed else {
            stop()
            return .stopped(loading: true)
        }
        // The script's own last value is no answer: void 0 keeps it from
        // being one WebKit can't hand back.
        for code in [PACScript.helpers + "\n" + Self.bridge + "\n;void 0", source + "\n;void 0"] {
            let outcome = await run { web, done in
                web.evaluateJavaScript(code) { _, _ in done("") }
            }
            if case .stopped = outcome {
                return outcome
            }
        }
        loaded = true
        return .answered("")
    }

    private func open(_ fine: Bool) {
        opened?.resume(returning: fine)
        opened = nil
    }

    private func run(_ work: (WKWebView, @escaping (String?) -> Void) -> Void) async -> Outcome {
        guard let web else {
            return .stopped(loading: !loaded)
        }
        due = .now() + PACScript.limit
        return await withCheckedContinuation { (done: CheckedContinuation<Outcome, Never>) in
            var finished = false
            work(web) { text in
                guard !finished else {
                    return
                }
                finished = true
                done.resume(returning: text.map(Outcome.answered) ?? .failed)
            }
            DispatchQueue.main.asyncAfter(deadline: due) { [weak self] in
                guard !finished else {
                    return
                }
                finished = true
                self?.stop()
                done.resume(returning: .stopped(loading: false))
            }
        }
    }

    /// Ends the page's process, as the clock, not the script, decides.
    func stop() {
        idle?.cancel()
        guard let web else {
            return
        }
        let pid = process
        self.web = nil
        loaded = false
        web.uiDelegate = nil
        web.navigationDelegate = nil
        // WebKit's own way to end it asks the process, which never hears
        // while it loops. The process is the page's alone: no tab is in it.
        // Only while that number is still a web content process: one that
        // ended by itself may have handed its number on.
        if let pid, pid != getpid(), Self.isWebContent(pid) {
            Darwin.kill(pid, SIGKILL)
        }
        let ask = NSSelectorFromString("_killWebContentProcess")
        if web.responds(to: ask) {
            web.perform(ask)
        }
    }

    nonisolated static func isWebContent(_ pid: pid_t) -> Bool {
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else {
            return false
        }
        return String(cString: path).contains("com.apple.WebKit.WebContent")
    }

    private func rested() {
        idle?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.busy else {
                return
            }
            self.stop()
        }
        idle = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: item)
    }

    // MARK: going nowhere

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        open(true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        open(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        open(false)
    }

    /// The blank page it starts on, and nothing after.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(
            opened != nil && navigationAction.request.url?
                .absoluteString == "about:blank" ? .allow : .cancel
        )
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web else {
            return
        }
        web = nil
        loaded = false
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        completionHandler(false)
    }

    /// dnsResolve and myIpAddress. A lookup waits no longer than the step's
    /// deadline; one still going then is left to finish on its own.
    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        switch prompt {
        case Self.addressAsk:
            completionHandler(PACScript.myAddress())
        case Self.resolveAsk:
            // A little before the step's own deadline, so a script that
            // gives up on a name can still answer.
            let due = self.due - 0.25, lookUp = self.lookUp, host = defaultText ?? ""
            guard DispatchTime.now() < due, !host.isEmpty else {
                completionHandler(nil)
                return
            }
            final class Once: @unchecked Sendable {
                private let lock = NSLock()
                private var said = false
                func first() -> Bool {
                    lock.withLock {
                        defer { said = true }
                        return !said
                    }
                }
            }
            let once = Once()
            let answer: @Sendable (String?) -> Void = { address in
                guard once.first() else {
                    return
                }
                DispatchQueue.main.async { MainActor.assumeIsolated { completionHandler(address) } }
            }
            DispatchQueue.global().async { answer(lookUp(host)) }
            DispatchQueue.global().asyncAfter(deadline: due) { answer(nil) }
        default:
            completionHandler(nil)
        }
    }
}

extension PACScript {
    static func resolve(_ host: String) -> String? {
        if ExtensionProxyRules.CIDR.address(host)?.count == 4 {
            return host
        }
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_INET,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &found) == 0, let first = found else {
            return nil
        }
        defer { freeaddrinfo(found) }
        return first.pointee.ai_addr.flatMap(text)
    }

    private static func text(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer -> String? in
            var addr = pointer.pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
                return nil
            }
            return String(cString: buffer)
        }
    }

    /// This Mac's first IPv4 address off loopback, as myIpAddress answers.
    static func myAddress() -> String {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else {
            return "127.0.0.1"
        }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor {
            defer { cursor = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  item.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  item.pointee.ifa_flags & UInt32(IFF_UP) != 0
            else {
                continue
            }
            if let found = text(address) {
                return found
            }
        }
        return "127.0.0.1"
    }

    /// The functions a PAC script may call, as Netscape defined them and
    /// Chrome provides them. Dates and times are the Mac's local ones.
    static let helpers = #"""
    function isPlainHostName(host) { return host.indexOf(".") < 0 && host.indexOf(":") < 0; }
    function dnsDomainIs(host, domain) {
      host = String(host).toLowerCase(); domain = String(domain).toLowerCase();
      return host.length >= domain.length && host.substring(host.length - domain.length) === domain;
    }
    function localHostOrDomainIs(host, hostdom) {
      return host === hostdom || hostdom.lastIndexOf(host + ".", 0) === 0;
    }
    function isResolvable(host) { return dnsResolve(host) !== null; }
    function convert_addr(ipchars) {
      var bytes = ipchars.split(".");
      return ((bytes[0] & 0xff) << 24) | ((bytes[1] & 0xff) << 16) | ((bytes[2] & 0xff) << 8) | (bytes[3] & 0xff);
    }
    function isInNet(ipaddr, pattern, maskstr) {
      if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(ipaddr)) { ipaddr = dnsResolve(ipaddr); if (ipaddr === null) return false; }
      var host = convert_addr(ipaddr), pat = convert_addr(pattern), mask = convert_addr(maskstr);
      return (host & mask) === (pat & mask);
    }
    function dnsDomainLevels(host) { return host.split(".").length - 1; }
    function shExpMatch(url, pattern) {
      pattern = String(pattern).replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".");
      return new RegExp("^" + pattern + "$").test(url);
    }
    var __days = { SUN: 0, MON: 1, TUE: 2, WED: 3, THU: 4, FRI: 5, SAT: 6 };
    var __months = { JAN: 0, FEB: 1, MAR: 2, APR: 3, MAY: 4, JUN: 5, JUL: 6, AUG: 7, SEP: 8, OCT: 9, NOV: 10, DEC: 11 };
    function __gmt(args) { return args.length && args[args.length - 1] === "GMT"; }
    function weekdayRange() {
      var a = Array.prototype.slice.call(arguments), gmt = __gmt(a); if (gmt) a.pop();
      var now = new Date(), d = gmt ? now.getUTCDay() : now.getDay();
      var w1 = __days[a[0]], w2 = a.length > 1 ? __days[a[1]] : w1;
      if (w1 === undefined || w2 === undefined) return false;
      return w1 <= w2 ? d >= w1 && d <= w2 : d >= w1 || d <= w2;
    }
    function dateRange() {
      var a = Array.prototype.slice.call(arguments), gmt = __gmt(a); if (gmt) a.pop();
      var now = new Date();
      var day = gmt ? now.getUTCDate() : now.getDate(), month = gmt ? now.getUTCMonth() : now.getMonth(),
          year = gmt ? now.getUTCFullYear() : now.getFullYear();
      function value(x) {
        if (typeof x === "string" && __months[x] !== undefined) return { m: __months[x] };
        var n = Number(x); return n > 31 ? { y: n } : { d: n };
      }
      var parts = a.map(value);
      function key(p, ref) { return [p.y !== undefined ? p.y : ref.y, p.m !== undefined ? p.m : ref.m, p.d !== undefined ? p.d : ref.d]; }
      function cmp(x, y) { for (var i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] < y[i] ? -1 : 1; return 0; }
      if (parts.length === 1) {
        var p = parts[0];
        return (p.y === undefined || p.y === year) && (p.m === undefined || p.m === month) && (p.d === undefined || p.d === day);
      }
      var half = Math.floor(parts.length / 2), from = {}, to = {};
      for (var i = 0; i < half; i++) for (var k in parts[i]) from[k] = parts[i][k];
      for (var j = half; j < parts.length; j++) for (var l in parts[j]) to[l] = parts[j][l];
      var lo = key(from, { y: year, m: from.d !== undefined && from.m === undefined ? month : 0, d: 1 });
      var hi = key(to, { y: year, m: to.d !== undefined && to.m === undefined ? month : 11, d: 31 });
      var now3 = [year, month, day];
      return cmp(lo, hi) <= 0 ? cmp(now3, lo) >= 0 && cmp(now3, hi) <= 0 : cmp(now3, lo) >= 0 || cmp(now3, hi) <= 0;
    }
    function timeRange() {
      var a = Array.prototype.slice.call(arguments), gmt = __gmt(a); if (gmt) a.pop();
      var now = new Date(), h = gmt ? now.getUTCHours() : now.getHours(), m = gmt ? now.getUTCMinutes() : now.getMinutes(),
          s = gmt ? now.getUTCSeconds() : now.getSeconds(), t = h * 3600 + m * 60 + s;
      if (a.length === 1) return h === Number(a[0]);
      var lo, hi;
      if (a.length === 2) { lo = a[0] * 3600; hi = a[1] * 3600 + 3599; }
      else if (a.length === 4) { lo = a[0] * 3600 + a[1] * 60; hi = a[2] * 3600 + a[3] * 60 + 59; }
      else if (a.length === 6) { lo = a[0] * 3600 + a[1] * 60 + Number(a[2]); hi = a[3] * 3600 + a[4] * 60 + Number(a[5]); }
      else return false;
      return lo <= hi ? t >= lo && t <= hi : t >= lo || t <= hi;
    }
    function alert(message) {}
    """#
}
