import WebKit

/// Defer native injection buffers only for eligible content-only extensions.
/// Background/API-capable extensions and declared extension UI retain eager
/// host grants; their requests must work even without an open website.
@available(macOS 15.4, *)
@MainActor
enum ExtensionContentSites {
    static let name = "officeContentSites"

    // WKFrameInfo is a transient snapshot, not a stable object identity.
    // These guarded frame APIs already supply the tree used by PageView's
    // swipe handling. Without them, retain the original eager grants.
    static let available = WKFrameInfo.instancesRespond(to: NSSelectorFromString("_handle"))
        && WKWebView.instancesRespond(to: NSSelectorFromString("_frames:"))
        && WKNavigationResponse.instancesRespond(to: NSSelectorFromString("_frame"))
        && (NSClassFromString("_WKFrameHandle") as? NSObject.Type)?
            .instancesRespond(to: NSSelectorFromString("frameID")) == true

    struct Frame {
        let host: String?
        let main: Bool
    }

    struct Hosts: Equatable {
        var regular: Set<String> = []
        var shy: Set<String> = []
    }

    @MainActor
    final class Page {
        let id: UUID
        weak var tab: Tab?
        weak var web: WKWebView?
        let shy: Bool
        var frames: [String: Frame] = [:]
        var pending: [String: Frame] = [:]
        var held: [String: Int] = [:]
        var retireFallbacks: Set<String> = []
        var generation = 0
        var scanning = false
        var scanQueued = false
        var scanAgain = false
        var ready: [() -> Void] = []
        init(_ tab: Tab) {
            id = tab.id; self.tab = tab; web = tab.built; shy = tab.shy
        }
        init(_ web: WKWebView) {
            id = UUID(); self.web = web; shy = !web.configuration.websiteDataStore.isPersistent
        }
        var hosts: Set<String> { Set((Array(frames.values) + Array(pending.values)).compactMap(\.host)) }
    }

    @MainActor
    final class State {
        weak var context: WKWebExtensionContext?
        let patterns: Set<WKWebExtension.MatchPattern>
        var hosts: Set<String>?
        init(_ context: WKWebExtensionContext) {
            self.context = context
            patterns = declared(in: context)
        }
    }

    struct Counts {
        var turns = 0
        var refreshes = 0
        var writes = 0
        var scans = 0
    }

    private final class Patterns {
        let value: Set<WKWebExtension.MatchPattern>
        init(_ value: Set<WKWebExtension.MatchPattern>) { self.value = value }
    }

    private static let declarations = NSMapTable<WKWebExtensionContext, Patterns>(
        keyOptions: .weakMemory, valueOptions: .strongMemory)

    /// Fetch has no separate permission. Any background script can use it;
    /// cookies, request observers and DNR can also need hosts without a page.
    /// Optional API permissions count before the extension asks for them.
    static func requiresEagerSites(_ item: WKWebExtension) -> Bool {
        if item.hasBackgroundContent { return true }
        // Extension UI can make background requests too, without a worker.
        let manifest = item.manifest
        if ["options_page", "options_ui", "devtools_page", "side_panel", "chrome_url_overrides"]
            .contains(where: { manifest[$0] != nil }) { return true }
        for key in ["action", "browser_action", "page_action"] {
            if let action = manifest[key] as? [String: Any],
               let popup = action["default_popup"] as? String, !popup.isEmpty { return true }
        }
        let APIs: Set<String> = ["cookies", "webRequest", "webRequestBlocking", "webRequestAuthProvider",
                                 "declarativeNetRequest", "declarativeNetRequestWithHostAccess",
                                 "declarativeNetRequestFeedback"]
        return !APIs.isDisjoint(with: Set(item.requestedPermissions.union(item.optionalPermissions).map(\.rawValue)))
    }

    static func declared(in context: WKWebExtensionContext) -> Set<WKWebExtension.MatchPattern> {
        guard available else { return [] }
        if let cached = declarations.object(forKey: context) { return cached.value }
        if requiresEagerSites(context.webExtension) {
            declarations.setObject(Patterns([]), forKey: context)
            return []
        }
        let explicit = context.webExtension.requestedPermissionMatchPatterns
        let found = context.webExtension.allRequestedMatchPatterns.filter { pattern in
            !Extensions.withheld(pattern) && !explicit.contains { $0.matches(pattern, options: .ignorePaths) }
        }
        declarations.setObject(Patterns(found), forKey: context)
        return found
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

    static func host(_ url: URL?) -> String? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url.host()?.lowercased()
    }

    static func key(_ frame: WKFrameInfo) -> String? {
        let selector = NSSelectorFromString("_handle")
        guard frame.responds(to: selector),
              let handle = frame.perform(selector)?.takeUnretainedValue() as? NSObject,
              handle.responds(to: NSSelectorFromString("frameID")),
              let value = handle.value(forKey: "frameID") as? NSNumber else { return nil }
        return value.stringValue
    }

    static func responseFrame(_ response: WKNavigationResponse) -> WKFrameInfo? {
        let selector = NSSelectorFromString("_frame")
        guard response.responds(to: selector) else { return nil }
        return response.perform(selector)?.takeUnretainedValue() as? WKFrameInfo
    }

    static func readFrames(in web: WKWebView, done: @escaping ([String: Frame]?) -> Void) {
        let selector = NSSelectorFromString("_frames:")
        guard web.responds(to: selector) else { done(nil); return }
        typealias Read = @convention(c) (AnyObject, Selector, @escaping @convention(block) (AnyObject?) -> Void) -> Void
        let read = unsafeBitCast(web.method(for: selector), to: Read.self)
        read(web, selector) { root in
            MainActor.assumeIsolated {
                guard let root else { done(nil); return }
                var nodes = [root]
                var result: [String: Frame] = [:]
                while let node = nodes.popLast() {
                    if let info = node.value(forKey: "info") as? WKFrameInfo {
                        let missing = Store.testing && Extensions.shared.contentForceMissingKey
                        let id = (missing ? nil : key(info)) ?? "snapshot:\(result.count)"
                        result[id] = Frame(host: host(info.request.url), main: info.isMainFrame)
                    }
                    nodes += (node.value(forKey: "childFrames") as? [AnyObject]) ?? []
                }
                done(result)
            }
        }
    }

    static func evaluate(_ source: String, in web: WKWebView) {
        let selector = NSSelectorFromString("_frames:")
        guard web.responds(to: selector) else { return }
        typealias Read = @convention(c) (AnyObject, Selector, @escaping @convention(block) (AnyObject?) -> Void) -> Void
        let read = unsafeBitCast(web.method(for: selector), to: Read.self)
        read(web, selector) { [weak web] root in
            MainActor.assumeIsolated {
                guard let web, source != off || !Extensions.shared.contentSiteTracking else { return }
                var nodes: [AnyObject] = root.map { [$0] } ?? []
                while let node = nodes.popLast() {
                    if let info = node.value(forKey: "info") as? WKFrameInfo {
                        web.evaluateJavaScript(source, in: info, in: Web.world) { _ in }
                    }
                    nodes += (node.value(forKey: "childFrames") as? [AnyObject]) ?? []
                }
            }
        }
    }

    final class Handler: NSObject, WKScriptMessageHandler {
        static let shared = Handler()
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            // The isolated script supplies no hosts, IDs or permission data.
            // The fresh tree and every origin come from WebKit itself.
            guard message.body as? Int == 0, let web = message.webView,
                  Extensions.shared.contentSiteTracking else { return }
            Extensions.shared.scanContentFrames(web)
        }
    }

    static let script = """
    (() => {
      if (globalThis.__officeContentSites) return;
      let queued = false, stopped = false, count = window.length;
      const tell = () => {
        if (queued || stopped) return;
        queued = true;
        queueMicrotask(() => {
          queued = false;
          if (!stopped) window.webkit.messageHandlers.officeContentSites.postMessage(0);
        });
      };
      const loaded = event => {
        if (event.target === document || event.target === window ||
            event.target instanceof HTMLIFrameElement || event.target instanceof HTMLFrameElement) tell();
      };
      const observer = new MutationObserver(() => {
        const next = window.length;
        if (next !== count) { count = next; tell(); }
      });
      observer.observe(document, { childList: true, subtree: true });
      addEventListener('load', loaded, true);
      addEventListener('pageshow', tell);
      addEventListener('pagehide', tell);
      globalThis.__officeContentSites = () => {
        stopped = true;
        observer.disconnect();
        removeEventListener('load', loaded, true);
        removeEventListener('pageshow', tell);
        removeEventListener('pagehide', tell);
        delete globalThis.__officeContentSites;
      };
      tell();
    })();
    """

    static let off = "globalThis.__officeContentSites?.(); void 0"
}

@available(macOS 15.4, *)
extension Extensions {
    func prepareContentSites(in context: WKWebExtensionContext) async {
        let state = ExtensionContentSites.State(context)
        contentSiteStates[context.uniqueIdentifier] = state
        guard !state.patterns.isEmpty else { return }
        guard !contentSiteTracking else { return }
        contentSiteTracking = true
        // Also covers installing/enabling into documents already open.
        for web in Web.pages.allObjects + contentAuxiliaryViews.allObjects {
            let page: ExtensionContentSites.Page
            if let browser = web.navigationDelegate as? Browser, let tab = browser.popupTab(for: web) {
                page = contentPage(tab)
            } else if contentAuxiliaryViews.contains(web) {
                if let existing = contentSites.values.first(where: { $0.web === web }) { page = existing }
                else {
                    page = ExtensionContentSites.Page(web)
                    contentSites[page.id] = page
                }
            } else { continue }
            let controller = web.configuration.userContentController
            if !controller.userScripts.contains(where: { $0.source == ExtensionContentSites.script }) {
                controller.addUserScript(Armed.script(ExtensionContentSites.script, .atDocumentStart,
                                                       mainFrameOnly: false, in: Web.world))
            }
            await withCheckedContinuation { continuation in
                scanContentFrames(page) { continuation.resume() }
            }
            ExtensionContentSites.evaluate(ExtensionContentSites.script, in: web)
        }
    }

    func forgetContentState(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        guard contentSiteStates[id]?.context === context else { return }
        contentSiteStates[id] = nil
        contentSiteGrants[id] = nil
        contentSiteIndependentGrants[id] = nil
        contentSiteTracking = contentSiteStates.values.contains { $0.context != nil && !$0.patterns.isEmpty }
        if !contentSiteTracking {
            for web in Web.pages.allObjects + contentAuxiliaryViews.allObjects {
                let controller = web.configuration.userContentController
                // Materialize the filtered array before mutating WebKit's
                // live NSArray-backed userScripts collection.
                let scripts = controller.userScripts.filter { $0.source != ExtensionContentSites.script }
                if scripts.count != controller.userScripts.count {
                    controller.removeAllUserScripts()
                    scripts.forEach(controller.addUserScript)
                }
                ExtensionContentSites.evaluate(ExtensionContentSites.off, in: web)
            }
            // The separate weak auxiliary registry is enough to rediscover
            // panels on enable. In-flight reads must not repopulate the old
            // ledger after the final deferred context is disabled.
            contentSites.removeAll()
            contentSiteLastHosts = nil
        }
    }

    private func contentPage(_ tab: Tab) -> ExtensionContentSites.Page {
        if let page = contentSites[tab.id], page.web === tab.built { return page }
        let page = ExtensionContentSites.Page(tab)
        contentSites[page.id] = page
        return page
    }

    func contentViewIsOpen(_ web: WKWebView) -> Bool { contentAuxiliaryViews.contains(web) }

    /// Website panels and document PiP have their own delegates and lifetimes.
    /// Remember them even before a content-only extension is enabled.
    func trackContentSites(_ web: WKWebView) {
        contentAuxiliaryViews.add(web)
        if contentSiteTracking, !contentSites.values.contains(where: { $0.web === web }) {
            let page = ExtensionContentSites.Page(web)
            contentSites[page.id] = page
        }
        let controller = web.configuration.userContentController
        controller.removeScriptMessageHandler(forName: ExtensionContentSites.name, contentWorld: Web.world)
        controller.add(ExtensionContentSites.Handler.shared, contentWorld: Web.world, name: ExtensionContentSites.name)
        if contentSiteTracking, !controller.userScripts.contains(where: { $0.source == ExtensionContentSites.script }) {
            controller.addUserScript(Armed.script(ExtensionContentSites.script, .atDocumentStart,
                                                   mainFrameOnly: false, in: Web.world))
        }
    }

    /// Every navigation approval in this turn waits for the same refresh.
    /// WebKit updates injected content synchronously in the grant setter,
    /// before the policy decisions reach the page process.
    func contentWillNavigate(_ tab: Tab, to url: URL?, frame: WKFrameInfo, then: @escaping () -> Void) {
        guard contentSiteTracking else { then(); return }
        contentWillNavigate(contentPage(tab), to: url, frame: frame, then: then)
    }

    func contentWillNavigate(_ web: WKWebView, to url: URL?, frame: WKFrameInfo, then: @escaping () -> Void) {
        guard let page = contentSites.values.first(where: { $0.web === web }) else { then(); return }
        contentWillNavigate(page, to: url, frame: frame, then: then)
    }

    private func contentWillNavigate(_ page: ExtensionContentSites.Page, to url: URL?, frame: WKFrameInfo,
                                     then: @escaping () -> Void) {
        guard contentSiteTracking else { then(); return }
        // A transient frame snapshot can lack its handle. Grant before the
        // approval anyway; the next native tree supplies the live owner.
        // No wall-clock expiry: a slow response still needs document-start
        // injection. Unconfirmed owners retire on the next main commit or
        // when the view closes.
        let missing = contentForceMissingKey && Store.testing
        let id = (missing ? nil : ExtensionContentSites.key(frame)) ?? "pending:" + UUID().uuidString
        if !id.hasPrefix("pending:"), page.frames[id] == nil {
            page.frames[id] = .init(host: ExtensionContentSites.host(frame.request.url), main: frame.isMainFrame)
        }
        page.pending[id] = .init(host: ExtensionContentSites.host(url), main: frame.isMainFrame)
        page.held[id, default: 0] += 1
        scheduleContentSiteRefresh {
            page.held[id, default: 1] -= 1
            if page.held[id] == 0 { page.held[id] = nil }
            if id.hasPrefix("pending:"), page.held[id] == nil,
               let entry = page.pending.removeValue(forKey: id) {
                // Concurrent approvals keep distinct keys until granted;
                // afterwards one provisional owner per host is enough.
                let key = "pending:host:\(page.generation):\(entry.host ?? "")"
                page.pending[key] = entry
            }
            then()
            self.scanContentFrames(page)
        }
    }

    func contentDidCommit(_ tab: Tab, to url: URL?) {
        guard contentSiteTracking else { return }
        let page = contentPage(tab)
        page.retireFallbacks.formUnion(page.pending.keys.filter { $0.hasPrefix("pending:") })
        page.generation += 1
        scanContentFrames(page)
    }

    func contentDidCommit(_ web: WKWebView) {
        guard let page = contentSites.values.first(where: { $0.web === web }) else { return }
        page.retireFallbacks.formUnion(page.pending.keys.filter { $0.hasPrefix("pending:") })
        page.generation += 1
        scanContentFrames(page)
    }

    func scanContentFrames(_ web: WKWebView) {
        guard let page = contentSites.values.first(where: { $0.web === web }) else { return }
        scanContentFrames(page)
    }

    private func scanContentFrames(_ page: ExtensionContentSites.Page, then: (() -> Void)? = nil) {
        guard contentSiteTracking, let web = page.web else { then?(); return }
        if let then { page.ready.append(then) }
        if page.scanning { page.scanAgain = true; return }
        guard !page.scanQueued else { return }
        page.scanQueued = true
        DispatchQueue.main.async { [weak self, weak web] in
            page.scanQueued = false
            guard let self, let web, contentSites[page.id] === page else {
                let ready = page.ready; page.ready = []; ready.forEach { $0() }; return
            }
            page.scanning = true
            let generation = page.generation
            let pending = page.pending
            let retire = page.retireFallbacks
            let ready = page.ready
            page.ready = []
            contentSiteCounts.scans += 1
            ExtensionContentSites.readFrames(in: web) { [weak self, weak web] frames in
                page.scanning = false
                guard let self, web != nil, contentSites[page.id] === page else {
                    ready.forEach { $0() }; return
                }
                if generation != page.generation {
                    page.ready += ready
                    page.scanAgain = true
                } else {
                    if let frames {
                        page.frames = frames
                        for (id, old) in pending where page.held[id] == nil {
                            guard page.pending[id]?.host == old.host else { continue }
                            if id.hasPrefix("pending:") {
                                if retire.contains(id) || old.host == nil || frames.values.contains(where: { $0.host == old.host }) {
                                    page.pending[id] = nil
                                }
                            } else if frames[id] == nil || frames[id]?.host == old.host { page.pending[id] = nil }
                        }
                        page.retireFallbacks.subtract(retire)
                        scheduleContentSiteRefresh()
                    }
                    ready.forEach { $0() }
                }
                if page.scanAgain || !page.ready.isEmpty {
                    page.scanAgain = false
                    scanContentFrames(page)
                }
            }
        }
    }

    func scheduleContentSiteRefresh(_ then: (() -> Void)? = nil) {
        if let then { contentSiteReady.append(then) }
        guard !contentSiteRefreshQueued else { return }
        contentSiteRefreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            contentSiteRefreshQueued = false
            let ready = contentSiteReady
            contentSiteReady = []
            contentSiteCounts.turns += 1
            let hosts = collectedContentSites()
            if hosts != contentSiteLastHosts {
                contentSiteCounts.refreshes += 1
                contentSiteLastHosts = hosts
                for context in contexts.values where contentSiteStates[context.uniqueIdentifier]?.patterns.isEmpty == false {
                    refreshContentSites(in: context, collected: hosts)
                }
            }
            ready.forEach { $0() }
        }
    }

    func forgetContentSites(_ tab: Tab) {
        guard contentSites.removeValue(forKey: tab.id) != nil else { return }
        scheduleContentSiteRefresh()
    }

    func forgetContentSites(_ web: WKWebView) {
        contentAuxiliaryViews.remove(web)
        for page in contentSites.values.filter({ $0.web === web }) { contentSites[page.id] = nil }
        scheduleContentSiteRefresh()
    }

    func collectedContentSites() -> ExtensionContentSites.Hosts {
        var hosts = ExtensionContentSites.Hosts()
        for page in contentSites.values {
            guard let web = page.web,
                  web.configuration.webExtensionController != nil else { continue }
            if let tab = page.tab, tab.built !== web { continue }
            if page.shy { hosts.shy.formUnion(page.hosts) }
            else { hosts.regular.formUnion(page.hosts) }
        }
        return hosts
    }

    func activeContentSitePatterns(in context: WKWebExtensionContext,
                                   collected: ExtensionContentSites.Hosts? = nil) -> [WKWebExtension.MatchPattern] {
        guard SiteAccess.of(context.uniqueIdentifier).mode == .all else { return [] }
        let all = collected ?? collectedContentSites()
        let hosts = context.hasAccessToPrivateData ? all.regular.union(all.shy) : all.regular
        return ExtensionContentSites.patterns(in: context, hosts: hosts)
    }

    func refreshContentSites(in context: WKWebExtensionContext,
                             collected: ExtensionContentSites.Hosts? = nil) {
        let id = context.uniqueIdentifier
        let all = collected ?? collectedContentSites()
        let hosts = context.hasAccessToPrivateData ? all.regular.union(all.shy) : all.regular
        if let state = contentSiteStates[id], collected != nil, state.hosts == hosts { return }
        contentSiteStates[id]?.hosts = hosts
        let heldNames = Set(context.grantedPermissionMatchPatterns.keys.map(\.string))
        let independent = (contentSiteIndependentGrants[id] ?? []).intersection(heldNames)
        contentSiteIndependentGrants[id] = independent
        let clicked = Set((clickGrants[id] ?? [:]).values.flatMap(\.patterns))
        // Ownership may move to a click or an explicit permission request
        // even when WebKit already held the identical physical pattern.
        let previous = (contentSiteGrants[id] ?? []).subtracting(independent.union(clicked))
        contentSiteGrants[id] = previous
        let patterns = activeContentSitePatterns(in: context, collected: all)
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
        contentSiteCounts.writes += 1
        context.grantedPermissionMatchPatterns = held
        contentSiteGrants[id] = next
    }
}
