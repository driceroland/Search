import WebKit

/// A DOM owned by an extension, never a browser tab. Creation, discovery and
/// teardown use the same record, including while its first page is loading.
@available(macOS 15.4, *)
@MainActor
final class ExtensionOffscreen: NSObject, WKNavigationDelegate, WKUIDelegate, WKWebExtensionTab {
    private static var documents: [String: ExtensionOffscreen] = [:]

    static func create(_ path: String, reasons: [String] = [], for context: WKWebExtensionContext) async throws {
        let id = Extensions.owner(of: context)?.scoped(context.uniqueIdentifier) ?? context.uniqueIdentifier
        guard documents[id] == nil else {
            throw ExtensionShims.Unsupported(what: "Only a single offscreen document may be created.")
        }
        guard let url = ExtensionShims.page(path, in: context),
              url.user == nil,
              url.password == nil,
              let configuration = context.webViewConfiguration,
              let preferences = configuration.preferences.copy() as? WKPreferences
        else {
            throw ExtensionShims.Unsupported(what: "The offscreen document must belong to this extension.")
        }

        // This page has no window by design. Let its DOM and message replies
        // keep working, with WebKit's background CPU throttling still in place.
        preferences.inactiveSchedulingPolicy = .throttle
        // One made to record from the microphone may start while nobody sees
        // it, as in Chrome: WebKit would otherwise hold the request until the
        // page is on screen, which this one never is. Search still asks first,
        // and the pill says it is listening.
        if reasons.contains("USER_MEDIA") {
            ExtensionCapture.set(
                "_setGetUserMediaRequiresFocus:",
                false,
                in: preferences
            )
        }
        configuration.preferences = preferences
        ExtensionSandbox.attach(configuration, for: context)
        let document = ExtensionOffscreen(
            context: context,
            url: url,
            reasons: Set(reasons),
            configuration: configuration
        )
        // Reserve the slot before yielding, so simultaneous creates cannot
        // leave two pages alive for one extension.
        documents[id] = document
        // WebKit needs a tab adapter to identify content scripts in this
        // page's iframes. Only its owner knows it, and it is never inserted
        // into Browser.tabs or the window's list of visible tabs.
        context.didOpenTab(document)
        try await document.load()
    }

    static func close(for id: String) {
        documents[id]?.close(error: ExtensionShims.Unsupported(what: "The offscreen document was closed."))
    }

    static func hasDocument(for id: String) -> Bool {
        documents[id] != nil
    }

    /// Why the document showing in this view was made — nil for any other
    /// view — for ExtensionCapture, which lends a recording one to the pill.
    static func reasons(of web: WKWebView) -> Set<String>? {
        documents.values.first { $0.web === web }?.reasons
    }

    /// Made to record: the microphone, the camera or the screen.
    private var records: Bool {
        !reasons.isDisjoint(with: ["USER_MEDIA", "DISPLAY_MEDIA"])
    }

    /// Where it is now, for the extension's list of its own pages.
    static func url(for id: String) -> URL? {
        documents[id].flatMap { $0.ready ? $0.web.url : nil }
    }

    static func send(_ message: Any, sender: [String: Any], token: String, for id: String) async throws -> Any {
        guard let document = documents[id], !token.isEmpty, token.count <= 128 else {
            return ["handled": false]
        }
        // Its own frames load with it, and speak before it has finished:
        // they wait for it, as they would in Chrome, rather than go unheard.
        guard (try? await document.whenReady()) != nil,
              documents[id] === document,
              let frame = sender["frameId"] as? Int,
              frame > 0,
              let tab = sender["tab"] as? [String: Any],
              let tabID = document.tabID,
              tab["id"] as? Int == tabID,
              // Where the document is now: a hash or a move inside the
              // extension doesn't make its frames anyone else's.
              let at = document.web.url,
              at.scheme == document.url.scheme,
              at.host == document.url.host,
              tab["url"] as? String == at.absoluteString else {
            return ["handled": false]
        }
        // A worker and several extension pages may hear the same relay.
        // They share one delivery and one reply, never repeat its side effects.
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any, Error>) in
            if var existing = document.deliveries[token] {
                if let reply = existing.reply {
                    continuation.resume(with: reply)
                } else {
                    existing.waiters.append(continuation)
                    document.deliveries[token] = existing
                }
                return
            }
            document.deliveries[token] = Delivery(waiters: [continuation])
            // A callback with a weak owner lets close release the view and
            // reject all callers immediately, even if page code never replies.
            document.web.callAsyncJavaScript(
                "return await globalThis.__searchOffscreenDispatch(message, sender);",
                arguments: ["message": message, "sender": sender],
                in: nil,
                in: .page
            ) { [weak document] result in
                MainActor.assumeIsolated { document?.replied(to: token, with: result) }
            }
        }
    }

    static func contexts(for id: String, matching filter: [String: Any]) -> [[String: Any]] {
        guard let document = documents[id], document.ready else {
            return []
        }
        let value = document.context
        let fields = [
            "contextIds": "contextId",
            "contextTypes": "contextType",
            "documentIds": "documentId",
            "documentOrigins": "documentOrigin",
            "documentUrls": "documentUrl",
            "frameIds": "frameId",
            "tabIds": "tabId",
            "windowIds": "windowId",
        ]
        for (plural, singular) in fields {
            guard let asked = filter[plural] else {
                continue
            }
            guard let choices = asked as? NSArray,
                  let actual = value[singular],
                  choices.contains(actual) else {
                return []
            }
        }
        if let incognito = filter["incognito"] as? Bool, incognito {
            return []
        }
        return [value]
    }

    private let extensionID: String
    private let extensionContext: WKWebExtensionContext
    private let url: URL
    private let contextID = UUID().uuidString
    private let documentID = UUID().uuidString
    private let web: WKWebView
    private var loading: CheckedContinuation<Void, Error>?
    private var deadline: Task<Void, Never>?
    private var closed = false
    private var ready = false
    private var readiness: [CheckedContinuation<Void, Error>] = []

    private func whenReady() async throws {
        if ready {
            return
        }
        guard !closed else {
            throw ExtensionShims.Unsupported(what: "The offscreen document was closed.")
        }
        try await withCheckedThrowingContinuation { readiness.append($0) }
    }
    private var tabID: Int?
    private struct Delivery {
        var reply: Result<Any, Error>?
        var waiters: [CheckedContinuation<Any, Error>]
    }
    private var deliveries: [String: Delivery] = [:]
    private var deliveryOrder: [String] = []

    private func replied(to token: String, with result: Result<Any, Error>) {
        guard let pending = deliveries[token], pending.reply == nil else {
            return
        }
        deliveries[token] = Delivery(reply: result, waiters: [])
        deliveryOrder.append(token)
        // Pending deliveries must stay indexed until settled; otherwise a
        // second relay could repeat their side effects while the first waits.
        if deliveryOrder.count > 128 {
            deliveries[deliveryOrder.removeFirst()] = nil
        }
        pending.waiters.forEach { $0.resume(with: result) }
    }

    private var context: [String: Any] {
        [
            "contextId": contextID,
            "contextType": "OFFSCREEN_DOCUMENT",
            "documentId": documentID,
            "documentUrl": url.absoluteString,
            "documentOrigin": "\(url.scheme ?? "")://\(url.host ?? "")\(url.port.map { ":\($0)" } ?? "")",
            "frameId": 0,
            "tabId": -1,
            "windowId": -1,
            "incognito": false,
        ]
    }

    private let reasons: Set<String>

    // While the document is open, its extension's worker is kept from going
    // idle (#2169). WebKit unloads an idle worker after about 30 seconds and
    // starts the next one in the process of a page the extension already
    // has, and this page keeps that process alive. Each start there left the
    // last one's document and global scope behind: Tampermonkey's process
    // grew about 5 MB a restart, to 2.9 GB in 3.5 hours (WebKit bug 334662).
    // Giving the document a process of its own doesn't help: WebKit still
    // starts the next worker beside it. So the document asks the worker
    // Search's own question (`__searchPing`, which only the worker answers
    // and the extension's listeners never see) 20 seconds after its last
    // answer, giving up on one after 10 seconds so at most one is ever in
    // flight, as Chrome keeps a worker up while events reach it. Nothing is
    // restarted, nothing piles up. Extensions without an offscreen document
    // keep WebKit's idle unload.
    private var awake: Task<Void, Never>?
    nonisolated static let awakeEvery: Duration = .seconds(20)
    private static let ping = """
    const runtime = globalThis.chrome && chrome.runtime;
    if (!runtime) return false;
    const asked = Object.getPrototypeOf(runtime).sendMessage.call(runtime, { __searchPing: true });
    const late = new Promise((done) => setTimeout(() => done("late"), 10000));
    return await Promise.race([asked.catch(() => "failed"), late]) === "pong";
    """

    private func keepWorkerAwake() {
        awake?.cancel()
        awake = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.awakeEvery)
                } catch {
                    return
                }
                guard let web = self?.web, self?.closed == false else {
                    return
                }
                // The next ping waits for this one's answer, or its 10 s
                // timeout: a worker that never answers can't pile them up.
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    web.callAsyncJavaScript(Self.ping, in: nil, in: .page) { _ in done.resume() }
                }
            }
        }
    }

    private init(
        context: WKWebExtensionContext,
        url: URL,
        reasons: Set<String>,
        configuration: WKWebViewConfiguration
    ) {
        extensionContext = context
        extensionID = Extensions.owner(of: context)?.scoped(context.uniqueIdentifier) ?? context.uniqueIdentifier
        self.url = url
        self.reasons = reasons
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
    }

    private func load() async throws {
        try await withCheckedThrowingContinuation { continuation in
            loading = continuation
            deadline = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    return
                }
                self?.close(error: ExtensionShims.Unsupported(what: "The offscreen document did not finish loading."))
            }
            web.load(URLRequest(url: url))
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        deadline?.cancel()
        deadline = nil
        let waiting = readiness
        readiness = []
        waiting.forEach { $0.resume(with: result) }
        let continuation = loading
        loading = nil
        continuation?.resume(with: result)
    }

    private func close(error: Error) {
        guard !closed else {
            return
        }
        closed = true
        awake?.cancel()
        awake = nil
        if Self.documents[extensionID] === self {
            Self.documents[extensionID] = nil
        }
        extensionContext.didCloseTab(self, windowIsClosing: false)
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.stopLoading()
        let waiters = deliveries.values.flatMap(\.waiters)
        deliveries.removeAll()
        deliveryOrder.removeAll()
        waiters.forEach { $0.resume(throwing: error) }
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !closed, !ready else {
            return
        }
        // Use the native method: the popup compatibility shim deliberately
        // hides current tabs with no index. An ID distinguishes this page
        // from a visible tab at the same URL, and from a previous document.
        web.callAsyncJavaScript(
            "return (await Object.getPrototypeOf(chrome.tabs).getCurrent.call(chrome.tabs)).id;",
            in: nil,
            in: .page
        ) { [weak self] result in
            guard let self, !self.closed else {
                return
            }
            switch result {
            case .success(let value):
                guard let id = value as? Int else {
                    self
                        .close(
                            error: ExtensionShims
                                .Unsupported(what: "The offscreen document has no page identifier.")
                        )
                    return
                }
                self.tabID = id
                self.ready = true
                self.keepWorkerAwake()
                self.finish(.success(()))
            case .failure(let error):
                self.close(error: error)
            }
        }
    }

    // The document itself stays on the extension's own pages, as Chrome
    // keeps it: a site loaded in its place would run hidden, for as long as
    // it liked, with the extension's configuration. Its frames may go
    // anywhere; reading sites in them is what it is for. Nothing is saved
    // from it: no one asked for a file from a page no one sees.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            return decisionHandler(.cancel)
        }
        guard navigationAction.targetFrame?.isMainFrame != false else {
            return decisionHandler(.allow)
        }
        let to = navigationAction.request.url
        decisionHandler(to?.scheme == url.scheme && to?.host == url.host ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    // Only its first page failing ends it: once it is there, a later
    // navigation that fails or is called off leaves it where it was.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if !ready {
            close(error: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if !ready {
            close(error: error)
        }
    }

    // The camera or the microphone: asked on the card of the window in
    // front, naming the extension, as for its popup — and only for a
    // document made to record (USER_MEDIA, DISPLAY_MEDIA). Anything else is
    // refused: WebKit would otherwise put its own question up for a page
    // that has no window.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        guard records,
              let browser = Extensions.owner(of: extensionContext)?.browser else {
            return decisionHandler(.deny)
        }
        browser.askedForCapture(webView, origin: origin, frame: frame, type: type, decisionHandler: decisionHandler)
    }

    /// navigator.permissions for the camera or microphone: what was answered
    /// for the extension (Browser.extensionPermission, #2122).
    @objc(_webView:queryPermission:forOrigin:completionHandler:)
    func webView(
        _ webView: WKWebView,
        queryPermission name: String,
        forOrigin origin: WKSecurityOrigin,
        completionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        completionHandler(records ? Browser.extensionPermission(name, origin: origin, in: webView) : .prompt)
    }

    /// Recording the screen: only Search's own call (ExtensionCapture), with
    /// the page lent to the pill; never the extension's on its own.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func displayCapture(
        _ web: WKWebView,
        origin: WKSecurityOrigin,
        frame: WKFrameInfo,
        systemAudio: Bool,
        decisionHandler: @escaping (Int) -> Void
    ) {
        decisionHandler(ExtensionCapture.shared.displayDecision(for: web))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close(error: ExtensionShims.Unsupported(what: "The offscreen document's web process exited."))
    }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        nil
    }
    func indexInWindow(for context: WKWebExtensionContext) -> Int {
        NSNotFound
    }
    func webView(for context: WKWebExtensionContext) -> WKWebView? {
        web
    }
    func title(for context: WKWebExtensionContext) -> String? {
        web.title
    }
    func url(for context: WKWebExtensionContext) -> URL? {
        web.url
    }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool {
        !web.isLoading
    }
    func isSelected(for context: WKWebExtensionContext) -> Bool {
        false
    }
    func close(for context: WKWebExtensionContext) async throws {
        Self.close(for: extensionID)
    }
}
