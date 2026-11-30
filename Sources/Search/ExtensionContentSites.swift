import WebKit

/// Only content-script hosts of live frames need native injection buffers.
/// Explicit host permissions remain available to the worker from launch.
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

    final class Page {
        weak var tab: Tab?
        var frames: [String: Frame] = [:]
        var pending: [String: Frame] = [:]
        var held: [String: Int] = [:]
        var generation = 0
        var scanning = false
        var scanQueued = false
        var scanAgain = false
        var ready: [() -> Void] = []
        init(_ tab: Tab) { self.tab = tab }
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

    static func declared(in context: WKWebExtensionContext) -> Set<WKWebExtension.MatchPattern> {
        guard available else { return [] }
        if let cached = declarations.object(forKey: context) { return cached.value }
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
                    if let info = node.value(forKey: "info") as? WKFrameInfo, let id = key(info) {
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
                  let browser = web.navigationDelegate as? Browser,
                  let tab = browser.popupTab(for: web), Extensions.shared.contentSiteTracking else { return }
            Extensions.shared.scanContentFrames(tab)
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
        for web in Web.pages.allObjects {
            guard let browser = web.navigationDelegate as? Browser, let tab = browser.popupTab(for: web) else { continue }
            let controller = web.configuration.userContentController
            if !controller.userScripts.contains(where: { $0.source == ExtensionContentSites.script }) {
                controller.addUserScript(Armed.script(ExtensionContentSites.script, .atDocumentStart,
                                                       mainFrameOnly: false, in: Web.world))
            }
            await withCheckedContinuation { continuation in
                scanContentFrames(tab) { continuation.resume() }
            }
            ExtensionContentSites.evaluate(ExtensionContentSites.script, in: web)
        }
    }

    func forgetContentState(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        guard contentSiteStates[id]?.context === context else { return }
        contentSiteStates[id] = nil
        contentSiteTracking = contentSiteStates.values.contains { $0.context != nil && !$0.patterns.isEmpty }
        if !contentSiteTracking {
            for web in Web.pages.allObjects {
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
            contentSites.removeAll()
            contentSiteLastHosts = nil
        }
    }

    /// Every navigation approval in this turn waits for the same refresh.
    /// WebKit updates its injected content synchronously in the grant setter,
    /// before we return any of these policy decisions to the page process.
    func contentWillNavigate(_ tab: Tab, to url: URL?, frame: WKFrameInfo, then: @escaping () -> Void) {
        guard contentSiteTracking, let id = ExtensionContentSites.key(frame) else { then(); return }
        let page = contentSites[tab.id] ?? ExtensionContentSites.Page(tab)
        contentSites[tab.id] = page
        if page.frames[id] == nil {
            page.frames[id] = .init(host: ExtensionContentSites.host(frame.request.url), main: frame.isMainFrame)
        }
        page.pending[id] = .init(host: ExtensionContentSites.host(url), main: frame.isMainFrame)
        page.held[id, default: 0] += 1
        scheduleContentSiteRefresh {
            page.held[id, default: 1] -= 1
            if page.held[id] == 0 { page.held[id] = nil }
            then()
            self.scanContentFrames(tab)
        }
    }

    func contentDidCommit(_ tab: Tab, to url: URL?) {
        guard contentSiteTracking else { return }
        let page = contentSites[tab.id] ?? ExtensionContentSites.Page(tab)
        contentSites[tab.id] = page
        page.generation += 1
        scanContentFrames(tab)
    }

    func scanContentFrames(_ tab: Tab, then: (() -> Void)? = nil) {
        guard contentSiteTracking, let web = tab.built else { then?(); return }
        let page = contentSites[tab.id] ?? ExtensionContentSites.Page(tab)
        contentSites[tab.id] = page
        if let then { page.ready.append(then) }
        if page.scanning { page.scanAgain = true; return }
        guard !page.scanQueued else { return }
        page.scanQueued = true
        DispatchQueue.main.async { [weak self, weak tab, weak web] in
            guard let self, let tab, let web else {
                let ready = page.ready; page.ready = []; ready.forEach { $0() }; return
            }
            page.scanQueued = false
            guard tab.built === web, contentSites[tab.id] === page else {
                let ready = page.ready; page.ready = []; ready.forEach { $0() }; return
            }
            page.scanning = true
            let generation = page.generation
            let pending = page.pending
            let ready = page.ready
            page.ready = []
            contentSiteCounts.scans += 1
            ExtensionContentSites.readFrames(in: web) { [weak self, weak tab, weak web] frames in
                guard let self, let tab, let web, tab.built === web, contentSites[tab.id] === page else {
                    ready.forEach { $0() }; return
                }
                page.scanning = false
                if generation != page.generation {
                    page.ready += ready
                    page.scanAgain = true
                } else {
                    if let frames {
                        page.frames = frames
                        for (id, old) in pending where page.held[id] == nil {
                            // Preserve a newer policy decision made while
                            // this snapshot was in flight.
                            guard page.pending[id]?.host == old.host else { continue }
                            if frames[id] == nil || frames[id]?.host == old.host { page.pending[id] = nil }
                        }
                        scheduleContentSiteRefresh()
                    }
                    ready.forEach { $0() }
                }
                if page.scanAgain || !page.ready.isEmpty {
                    page.scanAgain = false
                    scanContentFrames(tab)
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

    func collectedContentSites() -> ExtensionContentSites.Hosts {
        var hosts = ExtensionContentSites.Hosts()
        for page in contentSites.values {
            guard let tab = page.tab, tab.built != nil,
                  !tab.shy || tab.carriesExtensions else { continue }
            if tab.shy { hosts.shy.formUnion(page.hosts) }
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
        let previous = contentSiteGrants[id] ?? []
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
