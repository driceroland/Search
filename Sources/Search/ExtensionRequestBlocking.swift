import AppKit
import WebKit

// Request blocking for full uBlock Origin: off unless turned on
// (Settings › Extensions).
//
// WebKit tells a Manifest V2 extension of each request and takes no answer:
// uBlock Origin's listener says "cancel" and the request goes out anyway
// (Extensions.blocking). Web Inspector can hold a page's request before it
// is sent. With the switch on, a regular tab's page is given an inspector that
// stays out of sight, and that inspector's own page asks the extension's
// listener about each HTTP(S) request the main frame makes. A request the
// listener cancels is cancelled; one it only takes a tracking parameter off
// goes out without it.
//
// Only the place is WebKit's. Web Inspector itself is stopped there before
// its first line runs (`quiet`), and what runs instead is the few messages
// that hold a request and let it go (`client`). All armed tabs in a profile
// share one hardened (`usesSingleWebProcess`, no JIT) inspector WebContent
// process (about 16 MB total across ten tabs instead of one process per tab),
// and the page is asked for its requests and given one short script that keeps
// its preloads working (`mend`), nothing else.
//
// Off, none of this runs. A load reads `chosen`, finds it empty and goes on
// within the same call: no inspector is asked for, no shared process pool is
// created, no page is given a handler, and no request waits
// (Tests/extension_blocking_off.py). A navigation WebKit asks about reads
// `orphans` the same way, and is answered at once.
//
// On, it fails open and heals automatically. A page whose inspector isn't
// ready within two seconds loads without it. A request the extension hasn't
// answered within a second is sent, and after three of those in a row it isn't
// asked for half a minute. If the shared inspector process crashes or stops
// answering (`watch`), every waiting request is sent at once, the stalled
// process is dropped, and armed tabs automatically re-arm on a fresh shared
// process (up to three crash waves a minute, after which Settings warns and
// stays off until toggled). Settings says so, once, under the switch.
//
// On, WebKit still treats a page whose requests can be held as one being
// looked into. It shares no download between two uses of one address, so an
// icon a page shows sixty times is asked for sixty times; what the page was
// sent stays in the page's own memory, where it would otherwise lean on the
// cache's file; and a copy of each response is kept for the inspector, which
// this makes it drop (`empty` in `client`). None of the three can be asked
// for apart from holding requests.
//
// A page has one inspector. Web Inspector opened on a tab takes this one's
// place (`yield`), its cached frontend is evicted so WebKit builds Web
// Inspector whole in its own default process pool, and that tab is left alone
// for as long as it is open. Other armed tabs in the profile keep blocking.
//
// A page's process can end under it. Search loads the page again in a new
// one, and that page is armed where its first navigation waits for leave to
// go ahead, before its request is sent (`revive`).
//
// Left alone, and sent as they would be without the switch: private tabs,
// small windows and Peek, a tab with Web Inspector open, a frame's own
// requests, workers, what a page asks for once a service worker answers for it,
// what a page asks for while it is being left for one on another site or its
// tab is closing (its last beacons), sockets, the later hops of a redirect,
// and a tab a page opened by itself until that tab is reloaded. A link's `ping`
// is not sent at all: WebKit ends one that is held. Nothing is done to a response.
//
// WebKit answers for its inspector only through names outside the public
// framework, so each is asked for before it is used (see Inspector.swift).
// If shared-process configuration names are absent, this falls back cleanly
// to one inspector process per tab.
@available(macOS 15.4, *)
@MainActor
final class ExtensionRequestBlocking: NSObject, WKScriptMessageHandlerWithReply {
    static let key = "extensions.requestBlockingID"
    private static let handler = "searchRequestDecision"
    /// How long a page waits for its inspector, and a request for its answer.
    private static let armingLimit: TimeInterval = 2
    private static let answerLimit: TimeInterval = 1
    /// Unanswered requests in a row before the extension is left unasked
    /// for `rest` seconds. A test shortens the rest.
    private static let patience = 3
    static var rest: TimeInterval = 30
    /// How often an armed tab's inspector process is asked for a sign of life
    /// (`watch`), and per-tab cap on concurrently waiting requests.
    private static let beat: TimeInterval = 2
    private static let maxWaiting = 256
    static var healWindow: TimeInterval = 60
    static var maxHealWaves = 3

    /// The profiles with the switch on. While it is empty a load does
    /// nothing more here than read it.
    private static var chosen: Set<UUID> = []
    /// One hardened single-process pool per enabled profile (`WKProcessPool`,
    /// held dynamically so deprecated SDK declarations aren't referenced).
    private static var pools: [UUID: AnyObject] = [:]
    /// Set synchronously around our own `inspector.connect()` so real Web
    /// Inspector never receives the shared process pool.
    private static weak var configuring: WKWebView?
    private static var configuringProfile: UUID?
    private static let live = NSHashTable<ExtensionRequestBlocking>.weakObjects()
    private static var slot: UInt8 = 0
    /// Views whose inspector WebKit would not close when asked, each with
    /// its tab (`reclaimed`).
    private static let orphans = NSMapTable<WKWebView, Tab>.weakToWeakObjects()
    private static var pulse: Timer?
    private static var beatCursor = 0
    private struct ProcessKey: Hashable {
        let profile: UUID
        let pid: Int
        let fallback: ObjectIdentifier?
    }
    private struct ProcessProbe {
        let since: TimeInterval
        var settling: Bool
    }
    private static var probes: [ProcessKey: ProcessProbe] = [:]
    private struct WeakTarget {
        let pageID: ObjectIdentifier
        weak var tab: Tab?
        weak var page: PageView?
    }
    private static var crashWaves: [UUID: [Date]] = [:]
    private static var pendingHeal: [UUID: [WeakTarget]] = [:]
    private static var healTasks: [UUID: Task<Void, Never>] = [:]

    /// What has been done since launch, for the bench: tabs armed,
    /// inspectors connected, requests put to the extension, how often
    /// something went unchecked, healed inspector tabs, and the last reason.
    private(set) static var tally = (armed: 0, inspectors: 0, asked: 0, missed: 0, recovered: 0, last: "")

    private static let poolClass: AnyClass? = NSClassFromString("WKProcessPool")
    private static let processPoolGetter = NSSelectorFromString("processPool")

    /// True when WebKit exposes the private configuration types needed to
    /// host all hidden inspectors of a profile in one WebContent process.
    static let canShareProcess: Bool = {
        guard let configClass = NSClassFromString("_WKInspectorConfiguration") as? NSObject.Type,
              let poolConfigClass = NSClassFromString("_WKProcessPoolConfiguration") as? NSObject.Type,
              let poolClass = poolClass as? NSObject.Type else { return false }
        return configClass.instancesRespond(to: NSSelectorFromString("setProcessPool:")) &&
            poolConfigClass.instancesRespond(to: NSSelectorFromString("setUsesSingleWebProcess:")) &&
            poolClass.instancesRespond(to: NSSelectorFromString("_initWithConfiguration:"))
    }()

    private weak var tab: Tab?
    private weak var page: PageView?
    private weak var owner: Extensions?
    private weak var context: WKWebExtensionContext?
    private weak var adapter: ExtensionTab?
    private weak var frontend: WKWebView?
    private weak var pool: AnyObject?
    private weak var background: WKWebView?
    private weak var inspector: NSObject?
    /// Its inspector is the one this connected, and still is as far as it
    /// knows: only that one is ever closed from here.
    private var connectedHere = false
    private let token = UUID().uuidString
    private var tabID: Int?
    private var arming: Task<Void, Never>?
    private var ready = false
    private var unanswered = 0
    private var resting: Date?
    private typealias Reply = @MainActor (Any?, String?) -> Void
    private var waiting: [UUID: Reply] = [:]

    private static func setFlag(_ name: String, _ value: Bool, on target: NSObject) -> Bool {
        let selector = NSSelectorFromString(name)
        guard target.responds(to: selector) else { return false }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(target.method(for: selector), to: Setter.self)(target, selector, value)
        return true
    }

    /// Creates a per-profile single-process pool with JIT and caches disabled
    /// for minimal memory and attack surface; falls back cleanly to nil if SPI changes.
    private static func makeSharedPool() -> AnyObject? {
        guard let poolClass, let poolConfigClass = NSClassFromString("_WKProcessPoolConfiguration") as? NSObject.Type else { return nil }
        let config = poolConfigClass.init()
        guard setFlag("setUsesSingleWebProcess:", true, on: config) else { return nil }
        _ = setFlag("setJITEnabled:", false, on: config)
        _ = setFlag("setPageCacheEnabled:", false, on: config)
        _ = setFlag("setUsesWebProcessCache:", false, on: config)
        _ = setFlag("setPrewarmsProcessesAutomatically:", false, on: config)
        let allocSel = NSSelectorFromString("alloc")
        let initSel = NSSelectorFromString("_initWithConfiguration:")
        typealias AllocFn = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
        typealias InitFn = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
        guard let meta: AnyClass = object_getClass(poolClass),
              let allocIMP = class_getMethodImplementation(meta, allocSel),
              let initIMP = class_getMethodImplementation(poolClass, initSel),
              let raw = unsafeBitCast(allocIMP, to: AllocFn.self)(poolClass, allocSel),
              let initialized = unsafeBitCast(initIMP, to: InitFn.self)(raw, initSel, config) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(initialized).takeRetainedValue()
    }

    private static func pool(for profile: UUID) -> AnyObject? {
        guard canShareProcess else { return nil }
        if let existing = pools[profile] { return existing }
        guard let created = makeSharedPool() else { return nil }
        pools[profile] = created
        return created
    }

    /// Always returns a valid `_WKInspectorConfiguration` object (`UIDelegate`
    /// dereferences it unconditionally). Attaches the shared pool only while
    /// our own `connect()` is asking for this view's inspector.
    static func inspectorConfiguration(for webView: WKWebView) -> AnyObject {
        let configClass = (NSClassFromString("_WKInspectorConfiguration") as? NSObject.Type) ?? NSObject.self
        let config = configClass.init()
        guard configuring === webView, let profile = configuringProfile, let shared = pool(for: profile) else {
            return config
        }
        let setter = NSSelectorFromString("setProcessPool:")
        if config.responds(to: setter) {
            typealias PoolSetter = @convention(c) (AnyObject, Selector, AnyObject) -> Void
            unsafeBitCast(config.method(for: setter), to: PoolSetter.self)(config, setter, shared)
        }
        return config
    }

    private static func poolOf(_ view: WKWebView) -> AnyObject? {
        guard view.configuration.responds(to: processPoolGetter) else { return nil }
        return view.configuration.perform(processPoolGetter)?.takeUnretainedValue()
    }

    /// Forces WebKit (`WKInspectorViewController`) to drop its 60 s cached
    /// frontend page immediately without killing the underlying WebContent process,
    /// so Web Inspector handoff and crash recovery always get a fresh pool.
    private static func evictFrontend(_ frontend: WKWebView) {
        frontend.navigationDelegate?.webViewWebContentProcessDidTerminate?(frontend)
    }

    /// When Web Inspector closes while request blocking is enabled, drop its
    /// cached default-pool frontend right after close finishes so the tab's next
    /// load rejoins the profile's shared blocking process instead of racing two
    /// `Show()` calls. Does nothing while request blocking is off or when closing
    /// one of our own shared-pool frontends (already managed by `disconnect()`).
    static func willCloseInspector(_ inspector: AnyObject) {
        guard !chosen.isEmpty, canShareProcess, let inspectorObj = inspector as? NSObject else { return }
        let frontendGetter = NSSelectorFromString("inspectorWebView")
        guard inspectorObj.responds(to: frontendGetter),
              let frontend = inspectorObj.perform(frontendGetter)?.takeUnretainedValue() as? WKWebView else { return }
        if let currentPool = poolOf(frontend), pools.values.contains(where: { $0 === currentPool }) { return }
        DispatchQueue.main.async { [weak inspectorObj, weak frontend] in
            guard let inspectorObj, let frontend,
                  flag("isConnected", on: inspectorObj) != true,
                  flag("isVisible", on: inspectorObj) != true else { return }
            evictFrontend(frontend)
        }
    }

    /// Something went unchecked: said under the switch, the first time.
    private static func miss(_ reason: String, in owner: Extensions?) {
        tally.missed += 1
        tally.last = reason
        owner?.missedRequest(reason)
    }

    // MARK: - the switch

    static func chose(_ id: String?, in owner: Extensions) {
        if id == nil {
            chosen.remove(owner.profile)
            healTasks.removeValue(forKey: owner.profile)?.cancel()
            pendingHeal.removeValue(forKey: owner.profile)
            crashWaves.removeValue(forKey: owner.profile)
            pools.removeValue(forKey: owner.profile)
        } else {
            chosen.insert(owner.profile)
            crashWaves.removeValue(forKey: owner.profile)
        }
    }

    /// The copy the switch is offered for. This reads the shape of its
    /// manifest: it doesn't say who published it.
    static func supports(_ item: Installed, in owner: Extensions) -> Bool {
        guard ["uBlock Origin", "uBlock Origin development build"].contains(item.name),
              let manifest = owner.contexts[item.id]?.webExtension.manifest,
              manifest["manifest_version"] as? Int == 2,
              (manifest["background"] as? [String: Any])?["page"] as? String == "background.html",
              let permissions = manifest["permissions"] as? [Any] else { return false }
        return Set(permissions.compactMap { $0 as? String }).isSuperset(of: ["tabs", "webRequest", "webRequestBlocking"])
    }

    /// Every tab of this profile let go: the switch turned, or the extension
    /// unloaded. What was waiting is sent.
    static func stop(in owner: Extensions) {
        healTasks.removeValue(forKey: owner.profile)?.cancel()
        pendingHeal.removeValue(forKey: owner.profile)
        crashWaves.removeValue(forKey: owner.profile)
        for bridge in live.allObjects where bridge.owner === owner { bridge.disconnect() }
        pools.removeValue(forKey: owner.profile)
    }

    /// The page's process has gone, or (`closing`) its view is going, the
    /// tab closed or put to sleep: then what the page was waiting to send is
    /// dropped with it, not sent.
    static func release(_ view: WKWebView?, closing: Bool = false) {
        guard live.count > 0, let view else { return }
        bridge(of: view)?.disconnect(dropping: closing)
    }

    /// A page whose process ended is loaded again in a new one, and WebKit
    /// has nothing to connect an inspector to before that process is there:
    /// by then the load is on its way. So the page's first navigation waits
    /// here, where WebKit asks whether it may go ahead and its request has
    /// not been sent (Browser's decidePolicyFor), as a load waits in
    /// `prepare`. `answer` runs once: now, for any view but such a one.
    static func revive(_ view: WKWebView, url: URL?, then answer: @escaping @MainActor () -> Void) {
        guard orphans.count > 0, let tab = orphans.object(forKey: view) else { return answer() }
        guard reclaimed(view), let page = view as? PageView, tab.built === page else { return answer() }
        prepare(tab, view: page, url: url, then: answer)
    }

    /// WebKit keeps an inspector whose page has lost its process and takes
    /// no "close" for it until the page has a process again, and through it
    /// hears no more of the page: asked again here. True once the view has
    /// no such inspector left.
    private static func reclaimed(_ view: WKWebView) -> Bool {
        guard orphans.count > 0, orphans.object(forKey: view) != nil else { return true }
        let close = NSSelectorFromString("close")
        // One on show since is somebody's to look at, and stays.
        if let inspector = inspector(of: view), flag("isConnected", on: inspector) == true {
            guard flag("isVisible", on: inspector) == false, inspector.responds(to: close) else { return false }
            inspector.perform(close)
            guard flag("isConnected", on: inspector) != true else { return false }
        }
        orphans.removeObject(forKey: view)
        return true
    }

    /// An extension is sending this tab elsewhere, and that is how uBlock
    /// Origin blocks a whole page: it sends the tab to a page of its own and
    /// answers that the request is refused, in either order. The tab's view
    /// goes on the way, and WebKit sends what a page's inspector holds as
    /// the page goes: sooner than a cancel on its way there through the
    /// inspector's page arrives. So what the tab holds is cancelled first,
    /// and this returns when the inspector's page has passed that on, which
    /// puts an answer already given ahead of it too (ExtensionTab.loadURL).
    static func drop(_ view: WKWebView?) async {
        guard live.count > 0, let view, let bridge = bridge(of: view), bridge.ready, let frontend = bridge.frontend else { return }
        let outstanding = bridge.waiting
        bridge.waiting.removeAll()
        for reply in outstanding.values { reply(["cancel": true], nil) }
        _ = await says(frontend, "return globalThis.__searchRequestBlocking?.drop() === true;", [:])
    }

    static func bridge(of view: WKWebView) -> ExtensionRequestBlocking? {
        objc_getAssociatedObject(view, &slot) as? ExtensionRequestBlocking
    }

    /// The extension to ask on this tab's behalf: the chosen copy, loaded,
    /// and only for a regular tab.
    private static func choice(for tab: Tab) -> (owner: Extensions, context: WKWebExtensionContext)? {
        guard !tab.shy, tab.carriesExtensions else { return nil }
        let owner = tab.extensionOwner
        guard owner.inRow(tab), let id = owner.blockingID, let item = owner.installed.first(where: { $0.id == id && $0.enabled }),
              supports(item, in: owner), let context = owner.contexts[id], context.isLoaded else { return nil }
        return (owner, context)
    }

    private static func background(in context: WKWebExtensionContext) -> WKWebView? {
        let getter = NSSelectorFromString("_backgroundWebView")
        guard context.responds(to: getter),
              let view = context.perform(getter)?.takeUnretainedValue() as? WKWebView,
              view.url?.scheme == context.baseURL.scheme, view.url?.host == context.baseURL.host else { return nil }
        return view
    }

    /// Web Inspector is about to open on this page: the inspector out of
    /// sight lets go first, and what it held is sent. Called where Search
    /// opens Web Inspector (Inspector.swift, PageView.inspectFromPage).
    static func yield(_ view: WKWebView) {
        guard live.count > 0 || orphans.count > 0 else { return }
        bridge(of: view)?.disconnect()
        _ = reclaimed(view)
        orphans.removeObject(forKey: view)
    }

    private static func inspector(of view: WKWebView) -> NSObject? {
        let getter = NSSelectorFromString("_inspector")
        guard view.responds(to: getter) else { return nil }
        return view.perform(getter)?.takeUnretainedValue() as? NSObject
    }

    private static func inspected(_ view: WKWebView) -> Bool {
        inspector(of: view).flatMap { flag("isConnected", on: $0) } == true
    }

    // MARK: - before a load

    /// `load` runs once: now, with the switch off or nothing to ask; else
    /// when the page's inspector is ready, or after `armingLimit`.
    static func prepare(_ tab: Tab, view: PageView, url: @autoclosure () -> URL?, then load: @escaping @MainActor () -> Void) {
        guard !chosen.isEmpty else { return load() }
        guard let url = url(), ["http", "https"].contains(url.scheme), let (owner, context) = choice(for: tab),
              context.hasAccess(to: url, in: owner.adapter(for: tab)) else { return load() }
        if let old = Self.bridge(of: view) {
            if old.holds(context, for: tab, in: owner) { return load() }
            if old.ready, !old.connected {
                Self.miss("Request blocking stopped on a tab. Its requests went unchecked until it loaded again.", in: owner)
            }
            old.disconnect()
        }
        // Web Inspector is open on this tab, or a package's tools are: a
        // page has one inspector, and that one is not this's to use. So is
        // one of this's own that WebKit won't close yet (`reclaimed`).
        guard reclaimed(view), !inspected(view) else { return load() }
        let bridge = ExtensionRequestBlocking(tab: tab, page: view, context: context, owner: owner)
        objc_setAssociatedObject(view, &slot, bridge, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        var waiting = true
        let finish: @MainActor () -> Void = { [weak bridge, weak view, weak owner] in
            guard waiting else { return }
            waiting = false
            if let bridge, !bridge.ready, let view, Self.bridge(of: view) === bridge {
                Self.miss("Request blocking couldn’t start on a tab. Reload it to try again.", in: owner)
                bridge.disconnect()
            }
            load()
        }
        bridge.arming = Task { [weak bridge] in
            await bridge?.connect()
            bridge?.arming = nil
            finish()
        }
        // A WebKit process that doesn't answer must not hold the page back.
        DispatchQueue.main.asyncAfter(deadline: .now() + armingLimit) { finish() }
    }

    private init(tab: Tab, page: PageView, context: WKWebExtensionContext, owner: Extensions) {
        self.tab = tab
        self.page = page
        self.context = context
        self.owner = owner
        super.init()
        Self.live.add(self)
        Self.tally.armed += 1
    }

    /// Still good for another load: the same extension, its background page
    /// and the inspector's page all as they were when this was armed.
    private func holds(_ context: WKWebExtensionContext, for tab: Tab, in owner: Extensions) -> Bool {
        guard ready, connected, self.context === context, adapter === owner.adapter(for: tab),
              let frontend, Self.inspectorPage(frontend.url),
              let background, background === Self.background(in: context) else { return false }
        return true
    }

    /// False once the inspector has been closed under this, as WebKit
    /// closes one whose process has gone: it then holds nothing for the tab.
    private var connected: Bool {
        guard let inspector else { return false }
        return Self.flag("isConnected", on: inspector) != false
    }

    private func connect() async {
        guard let page, let context, let tab, let owner else { return }
        // The page's process first: the inspector connects to a running one.
        _ = try? await page.evaluateJavaScript("void 0")
        let connect = NSSelectorFromString("connect")
        let frontendGetter = NSSelectorFromString("inspectorWebView")
        guard !Task.isCancelled, Self.bridge(of: page) === self, let inspector = Self.inspector(of: page),
              inspector.responds(to: connect), inspector.responds(to: frontendGetter),
              // Opened while this waited: Web Inspector's, and left alone.
              Self.flag("isConnected", on: inspector) != true else { return }
        // WebKit keeps a closed inspector's page for a minute and loads it
        // again on the next connect. Until it has, the page there is last
        // time's: only one loaded from now will do.
        let since = (Date().timeIntervalSince1970 * 1000).rounded(.down) - 2
        self.inspector = inspector
        let expectedPool = Self.pool(for: owner.profile)
        Self.configuring = page
        Self.configuringProfile = owner.profile
        inspector.perform(connect)
        Self.configuring = nil
        Self.configuringProfile = nil
        connectedHere = true
        Self.tally.inspectors += 1
        // WebKit has made the inspector's page and not yet asked it to load,
        // so Web Inspector is stopped in it before it starts. Only for this
        // load: the page WebKit keeps is Web Inspector's again right after.
        // If WebKit reused a cached Web Inspector frontend from the last 60 s,
        // evict that cached frontend and reconnect onto our shared pool.
        guard var view = inspector.perform(frontendGetter)?.takeUnretainedValue() as? WKWebView, view !== page else { return }
        if let expectedPool, Self.poolOf(view) !== expectedPool {
            Self.evictFrontend(view)
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled, Self.bridge(of: page) === self,
                  Self.flag("isConnected", on: inspector) != true else { return }
            Self.configuring = page
            Self.configuringProfile = owner.profile
            inspector.perform(connect)
            Self.configuring = nil
            Self.configuringProfile = nil
            guard !Task.isCancelled, Self.bridge(of: page) === self,
                  let refreshed = inspector.perform(frontendGetter)?.takeUnretainedValue() as? WKWebView,
                  refreshed !== page else { return }
            view = refreshed
        }
        self.pool = Self.poolOf(view)
        let scripts = view.configuration.userContentController
        scripts.addUserScript(WKUserScript(source: quiet, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        defer { unquiet(view) }
        frontend = view
        scripts.addScriptMessageHandler(self, contentWorld: .page, name: Self.handler)
        // WebKit's number for this tab, once per view and extension, through
        // the devtools matcher, which refuses a tab it can't tell apart.
        for _ in 0..<60 {
            guard !Task.isCancelled, Self.bridge(of: page) === self, Self.choice(for: tab)?.context === context,
                  frontend === view, inspector.perform(frontendGetter)?.takeUnretainedValue() === view else { return }
            if tabID == nil, let asked = Self.background(in: context),
               context.openTabs.contains(owner.adapter(for: tab)),
               let places = await Self.answer(asked, "if (!globalThis.__searchBlockingReady) return []; " + ExtensionDevtools.probeScript,
                                              [:]) as? [[String: Any]] {
                let matches = places.filter { ExtensionShims.located($0, context: context, owner: owner) === tab }
                if matches.count == 1 {
                    adapter = owner.adapter(for: tab)
                    tabID = matches.first?["id"] as? Int
                    background = asked
                }
            }
            guard !Task.isCancelled, frontend === view else { return }
            if tabID != nil, Self.inspectorPage(view.url), await Self.says(view, Self.client, ["since": since, "budget": Self.keeps]) {
                guard !Task.isCancelled, frontend === view, let tabID, let background else { return }
                let registered = await Self.says(background, "return globalThis.__searchBlockingTab?.(id, token, true) === true;",
                                                 ["id": tabID, "token": token])
                ready = !Task.isCancelled && frontend === view && registered
                if ready {
                    keepAwake(view)
                    Self.watch()
                }
                return
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// This's `quiet` taken off the inspector's page again: not one put
    /// there since for the tab's next load, which WebKit gives the same
    /// page, and nothing else that may have been put there.
    private func unquiet(_ view: WKWebView) {
        let scripts = view.configuration.userContentController
        let others = scripts.userScripts.filter { $0.source != quiet }
        guard others.count != scripts.userScripts.count else { return }
        scripts.removeAllUserScripts()
        others.forEach(scripts.addUserScript)
    }

    /// WebKit puts the process of a page nobody can see to sleep after a few
    /// idle seconds, and an inspector out of sight is such a page. Asleep, it
    /// is not told of the page's next request, which waits held until
    /// something wakes it: fifteen seconds, measured, for the first click
    /// after reading a page. WebKit keeps a process awake while it owes an
    /// answer, so one call is left open for as long as the tab is armed
    /// (`stop` in `client` answers it). Should it end any other way, the
    /// inspector's page has gone, and the tab with it.
    private func keepAwake(_ view: WKWebView) {
        view.callAsyncJavaScript("await new Promise(rest => { globalThis.__searchRequestBlocking.rest = rest; });",
                                 arguments: [:], in: nil, in: .page) { [weak self, weak view] _ in
            guard let self, let view, self.frontend === view else { return }
            let lostTab = self.tab, lostPage = self.page, lostOwner = self.owner, deadPool = self.pool
            // Whatever is in the inspector's place now isn't this's to close.
            self.connectedHere = false
            self.disconnect()
            // Evict the crashed frontend immediately rather than waiting for
            // WebKit's termination delegate callback, so `performHeal` sees
            // `isConnected == false` deterministically.
            Self.evictFrontend(view)
            Self.scheduleHeal(tab: lostTab, page: lostPage, in: lostOwner, deadPool: deadPool)
        }
    }

    /// Everything that decides for a held request runs in the inspector's
    /// page, and WebKit holds the request until that page says what to do
    /// with it. A process that has ended is heard of (`keepAwake`); one that
    /// has only stopped running is not, and the tab's requests, and its next
    /// page on another site, would wait on it for good. So each distinct
    /// inspector process in a profile is asked once every `beat` (rotating
    /// across its armed tabs), and one that has owed an answer for two ticks
    /// fails open all affected tabs and restarts blocking on a fresh pool.
    private static func watch() {
        guard pulse == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: beat, repeats: true) { _ in
            MainActor.assumeIsolated {
                let armed = live.allObjects.filter { $0.ready && $0.frontend != nil && $0.owner != nil }
                guard !armed.isEmpty else {
                    probes.removeAll()
                    pulse?.invalidate()
                    pulse = nil
                    return
                }
                var groups: [ProcessKey: [ExtensionRequestBlocking]] = [:]
                for bridge in armed {
                    guard let owner = bridge.owner else { continue }
                    let pid = bridge.frontend?.value(forKey: "_webProcessIdentifier") as? Int ?? 0
                    let key = ProcessKey(profile: owner.profile, pid: pid, fallback: pid > 0 ? nil : ObjectIdentifier(bridge))
                    groups[key, default: []].append(bridge)
                }
                probes = probes.filter { groups[$0.key] != nil }
                beatCursor &+= 1
                let now = ProcessInfo.processInfo.systemUptime
                for (key, group) in groups {
                    if let probe = probes[key] {
                        guard now - probe.since >= beat * 1.5, !probe.settling else { continue }
                        probes[key]?.settling = true
                        let since = probe.since
                        // Search itself may have been napping, and the answer is then
                        // waiting its turn behind this: it gets a moment.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            guard probes[key]?.since == since else { return }
                            probes.removeValue(forKey: key)
                            let affected = live.allObjects.filter { b in
                                guard b.ready, let bOwner = b.owner, bOwner.profile == key.profile else { return false }
                                if let fb = key.fallback { return ObjectIdentifier(b) == fb }
                                let bPid = b.frontend?.value(forKey: "_webProcessIdentifier") as? Int ?? 0
                                return bPid == key.pid
                            }
                            guard !affected.isEmpty else { return }
                            let deadPool = pools[key.profile]
                            for b in affected {
                                let t = b.tab, p = b.page, o = b.owner, bPool = b.pool
                                b.disconnect()
                                scheduleHeal(tab: t, page: p, in: o, deadPool: deadPool ?? bPool)
                            }
                        }
                    } else {
                        let rep = group[beatCursor % group.count]
                        guard let frontend = rep.frontend else { continue }
                        probes[key] = ProcessProbe(since: now, settling: false)
                        frontend.callAsyncJavaScript("return 1;", arguments: [:], in: nil, in: .page) { _ in
                            if probes[key]?.since == now { probes.removeValue(forKey: key) }
                        }
                    }
                }
            }
        }
        timer.tolerance = beat / 4
        pulse = timer
    }

    /// Coalesces crash/stall fallout from a dead shared process over 100 ms
    /// so every affected tab is counted as one crash wave and recovered onto
    /// a single fresh shared process.
    private static func scheduleHeal(tab: Tab?, page: PageView?, in owner: Extensions?, deadPool: AnyObject?) {
        guard let owner, chosen.contains(owner.profile) else { return }
        if let deadPool, pools[owner.profile] === deadPool {
            pools.removeValue(forKey: owner.profile)
        }
        if let tab, let page {
            let pageID = ObjectIdentifier(page)
            var list = pendingHeal[owner.profile] ?? []
            if !list.contains(where: { $0.pageID == pageID }) {
                list.append(WeakTarget(pageID: pageID, tab: tab, page: page))
                pendingHeal[owner.profile] = list
            }
        }
        guard healTasks[owner.profile] == nil else { return }
        healTasks[owner.profile] = Task { [weak owner] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let owner else { return }
            await performHeal(in: owner)
        }
    }

    private static func performHeal(in owner: Extensions) async {
        healTasks.removeValue(forKey: owner.profile)
        let targets = pendingHeal.removeValue(forKey: owner.profile) ?? []
        guard chosen.contains(owner.profile) else { return }
        let now = Date()
        var waves = (crashWaves[owner.profile] ?? []).filter { now.timeIntervalSince($0) <= healWindow }
        waves.append(now)
        crashWaves[owner.profile] = waves
        if waves.count > maxHealWaves {
            miss("Request blocking stopped after repeated crashes. Turn it off and on to try again.", in: owner)
            return
        }
        miss("Request blocking restarted after its inspector stopped. Some requests went unchecked.", in: owner)
        let eligible: [(tab: Tab, page: PageView, context: WKWebExtensionContext)] = targets.compactMap { target in
            guard let tab = target.tab, let page = target.page, tab.built === page,
                  bridge(of: page) == nil, reclaimed(page), !inspected(page),
                  let (foundOwner, context) = choice(for: tab), foundOwner === owner,
                  let url = page.url ?? tab.address, ["http", "https"].contains(url.scheme),
                  context.hasAccess(to: url, in: owner.adapter(for: tab)) else { return nil }
            return (tab, page, context)
        }
        guard !eligible.isEmpty else { return }
        var pairs: [(bridge: ExtensionRequestBlocking, page: PageView)] = []
        for entry in eligible {
            let bridge = ExtensionRequestBlocking(tab: entry.tab, page: entry.page, context: entry.context, owner: owner)
            objc_setAssociatedObject(entry.page, &slot, bridge, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            pairs.append((bridge, entry.page))
        }
        @MainActor
        func connectBridge(_ bridge: ExtensionRequestBlocking, on page: PageView) async {
            var waiting = true
            let task = Task { [weak bridge, weak page] in
                await bridge?.connect()
                bridge?.arming = nil
                guard waiting else { return }
                waiting = false
                guard let bridge, let page else { return }
                if bridge.ready {
                    tally.recovered += 1
                } else if Self.bridge(of: page) === bridge {
                    bridge.disconnect()
                }
            }
            bridge.arming = task
            DispatchQueue.main.asyncAfter(deadline: .now() + armingLimit) { [weak bridge, weak page] in
                guard waiting else { return }
                waiting = false
                if let bridge, !bridge.ready, let page, Self.bridge(of: page) === bridge {
                    bridge.disconnect()
                }
            }
            await task.value
        }
        // Connect the first tab first so the new pool's single WebContent
        // process is registered before the rest connect to it.
        if let first = pairs.first {
            await connectBridge(first.bridge, on: first.page)
        }
        for pair in pairs.dropFirst() {
            Task { @MainActor in
                await connectBridge(pair.bridge, on: pair.page)
            }
        }
    }

    /// What a page's script answered, if it did soon: a page that doesn't
    /// answer is asked again on the next round, not waited for.
    private static func answer(_ view: WKWebView, _ script: String, _ arguments: [String: Any]) async -> Any? {
        await withCheckedContinuation { continuation in
            var answered = false
            let answer: @MainActor (Any?) -> Void = { value in
                guard !answered else { return }
                answered = true
                continuation.resume(returning: value)
            }
            view.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { result in answer(try? result.get()) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { answer(nil) }
        }
    }

    private static func says(_ view: WKWebView, _ script: String, _ arguments: [String: Any]) async -> Bool {
        await answer(view, script, arguments) as? Bool == true
    }

    private static func flag(_ name: String, on inspector: NSObject) -> Bool? {
        let selector = NSSelectorFromString(name)
        guard inspector.responds(to: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(inspector.method(for: selector), to: Getter.self)(inspector, selector)
    }

    private func removeHandler(dropping: Bool = false) {
        guard let frontend else { return }
        self.frontend = nil
        frontend.evaluateJavaScript("window.__searchRequestBlocking?.stop(\(dropping))")
        frontend.configuration.userContentController.removeScriptMessageHandler(forName: Self.handler, contentWorld: .page)
        unquiet(frontend)
    }

    /// Lets the tab go: what was waiting is sent, and the inspector this
    /// opened is closed. `dropping`, for a page whose view is going, what
    /// was waiting is cancelled instead: uBlock Origin blocks a whole page
    /// by sending its tab to a page of its own, which closes the tab the
    /// request was held in, and sending the request then is what it had
    /// just refused. `shown`, its page is in a window and closed all the same.
    func disconnect(dropping: Bool = false, shown: Bool = false) {
        arming?.cancel()
        ready = false
        let oldFrontend = frontend
        let owner = self.owner
        let outstanding = waiting
        waiting.removeAll()
        for reply in outstanding.values { reply(dropping ? ["cancel": true] : nil, nil) }
        if let tabID, let background {
            background.callAsyncJavaScript("globalThis.__searchBlockingTab?.(id, token, false);",
                                           arguments: ["id": tabID, "token": token], in: nil, in: .page, completionHandler: nil)
        }
        tabID = nil
        removeHandler(dropping: dropping)
        // One on show is taken for Web Inspector, unless this page said the
        // window it is in is its own (`handOver`).
        if connectedHere, let inspector, shown || Self.flag("isVisible", on: inspector) == false {
            let close = NSSelectorFromString("close")
            // WebKit sends what an inspector holds as it closes: after the
            // cancels, then, where there are any. The view going takes the
            // inspector with it sooner.
            if dropping {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak inspector, weak oldFrontend] in
                    guard let inspector, inspector.responds(to: close) else { return }
                    inspector.perform(close)
                    if let oldFrontend, Self.flag("isConnected", on: inspector) != true,
                       Self.flag("isVisible", on: inspector) != true {
                        Self.evictFrontend(oldFrontend)
                    }
                }
            } else if inspector.responds(to: close) {
                inspector.perform(close)
                // Not taken: the page has no process (`reclaimed`).
                if Self.flag("isConnected", on: inspector) == true, let page, let tab {
                    Self.orphans.setObject(tab, forKey: page)
                } else if let oldFrontend {
                    Self.evictFrontend(oldFrontend)
                }
            }
        }
        connectedHere = false
        pool = nil
        if let page, Self.bridge(of: page) === self {
            objc_setAssociatedObject(page, &Self.slot, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        Self.live.remove(self)
        if let owner, !Self.live.allObjects.contains(where: { $0.owner === owner }) {
            Self.pools.removeValue(forKey: owner.profile)
        }
    }

    /// WebKit's own inspector page, and nothing that only says it is.
    private static func inspectorPage(_ address: URL?) -> Bool {
        guard let address, address.lastPathComponent == "Main.html" else { return false }
        if address.scheme == "inspector-resource" { return address.host()?.isEmpty != false && address.path == "/Main.html" }
        return address.isFileURL && address.path.hasPrefix("/System/") && address.path.contains("/WebInspectorUI.framework/")
    }

    // MARK: - a request held

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard message.webView === frontend, message.frameInfo.isMainFrame, Self.inspectorPage(message.frameInfo.request.url),
              let tab, let owner, let context, let tabID, let page, page === tab.built, Self.bridge(of: page) === self,
              let request = message.body as? [String: String] else { return replyHandler(nil, nil) }
        if request["missed"] != nil {
            Self.miss("Some requests went out without an answer from uBlock Origin.", in: owner)
            return replyHandler(nil, nil)
        }
        if request["stopped"] != nil {
            // A page the rule could not be put on, or kept on: the tab is
            // let go whole, and its next load starts again.
            Self.miss("Request blocking stopped on a tab. Reload it to start again.", in: owner)
            replyHandler(nil, nil)
            return disconnect()
        }
        if request["shown"] != nil {
            replyHandler(nil, nil)
            return handOver()
        }
        guard let address = request["url"], let sent = URL(string: address) else {
            Self.miss("Some requests went out without an answer from uBlock Origin.", in: owner)
            return replyHandler(nil, nil)
        }
        // A name and password in an address are not the extension's to
        // read: it is asked about the address without them, and of such a
        // request it may only say no.
        guard let asking = request["documentURL"].flatMap(URL.init(string:)), let top = tab.address.map(Self.bare) else {
            return replyHandler(nil, nil)
        }
        let url = Self.bare(sent), document = Self.bare(asking), named = url != sent
        guard granted(url, document: document, top: top) else { return replyHandler(nil, nil) }
        var question = request
        if named { question["url"] = url.absoluteString }
        if document != asking { question["documentURL"] = document.absoluteString }
        guard let background, Self.background(in: context) === background else {
            Self.miss("uBlock Origin’s background page stopped. Reload the tab to start again.", in: owner)
            disconnect()
            return replyHandler(nil, nil)
        }
        // It has just left several unanswered: not asked for a while.
        if let resting {
            guard Date() >= resting else { return replyHandler(nil, nil) }
            self.resting = nil
        }
        // The deadline is kept here: timers in an inspector out of sight can
        // be slowed. Whichever comes first, it or the answer, takes the
        // reply; the other finds it gone.
        guard waiting.count < Self.maxWaiting else {
            Self.miss("Too many requests waited on a tab at once. Some went out unchecked.", in: owner)
            return replyHandler(nil, nil)
        }
        let key = UUID()
        waiting[key] = replyHandler
        Self.tally.asked += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerLimit) { [weak self] in
            guard let self, let reply = self.waiting.removeValue(forKey: key) else { return }
            reply(nil, nil)
            self.unanswered += 1
            Self.miss("uBlock Origin took too long to answer. Some requests went out unchecked.", in: self.owner)
            // An extension that has stopped answering must not cost every
            // request a second: the tab goes on without it for a while, and
            // then it is asked again.
            if self.unanswered >= Self.patience {
                self.unanswered = 0
                self.resting = Date().addingTimeInterval(Self.rest)
            }
        }
        background.callAsyncJavaScript("return await globalThis.__searchRequestDecision?.(request, tabID);",
                                       arguments: ["request": question, "tabID": tabID], in: nil, in: .page) { [weak self, weak background] result in
            guard let self, let replyHandler = self.waiting.removeValue(forKey: key) else { return }
            // Asked again: a permission may have been taken back meanwhile.
            guard let context = self.context, let background, Self.background(in: context) === background,
                  self.granted(url, document: document, top: top) else { return replyHandler(nil, nil) }
            guard let decision = (try? result.get()) as? [String: Any], decision["unavailable"] == nil else {
                Self.miss("uBlock Origin didn’t answer a request. Reload the tab to start again.", in: self.owner)
                return replyHandler(nil, nil)
            }
            self.unanswered = 0
            var verdict = Self.verdict(decision, for: url, method: request["method"], own: context.baseURL)
            if named, verdict?["cancel"] == nil { verdict = nil }
            replyHandler(verdict, nil)
        }
    }

    /// WebKit has put this page in Web Inspector's window: it was asked for
    /// by a way that doesn't come through `yield`. The window is closed and
    /// opened again, and this time what loads in it is Web Inspector.
    private func handOver() {
        let inspector = inspector, show = NSSelectorFromString("show")
        disconnect(shown: true)
        DispatchQueue.main.async {
            if let inspector, inspector.responds(to: show) { inspector.perform(show) }
        }
    }

    /// What the inspector's page is told to do with the request: cancel it,
    /// send it to `url` instead, or (nil) send it as it is. `own` is where
    /// the extension's own files are.
    static func verdict(_ decision: [String: Any], for url: URL, method: String?, own: URL) -> [String: Any]? {
        if decision["cancel"] as? Bool == true { return ["cancel": true] }
        guard let target = (decision["redirect"] as? String).flatMap(URL.init(string:)) else { return nil }
        if let rewritten = queryRewrite(from: url, to: target, method: method) { return ["url": rewritten.absoluteString] }
        // uBlock Origin answers a request it blocks with one of its own
        // files where it has a stand-in for it. The file can't be served
        // from here; the request it stands in for is still blocked.
        if let host = own.host, target.scheme == own.scheme, target.host == host { return ["cancel": true] }
        // Any other address: the request can't be replayed there without
        // carrying its headers to another place. It goes as it was.
        return nil
    }

    /// The extension may see the request, the document asking and the page
    /// in the tab, all three, by Runs on and by WebKit's own account.
    private func granted(_ url: URL, document: URL, top: URL) -> Bool {
        guard let tab, let owner, let page, Self.bridge(of: page) === self, page === tab.built, !tab.shy,
              let context, context.isLoaded, let adapter, adapter === owner.adapter(for: tab),
              adapter.indexInWindow(for: context) != NSNotFound else { return false }
        let access = owner.siteAccess(context.uniqueIdentifier)
        let click = owner.clickGrants[context.uniqueIdentifier]?[tab.id]?.host
        return [url, document, top].allSatisfy { address in
            guard let host = SiteAccess.site(of: address), address.user == nil, address.password == nil else { return false }
            return (access.covers(host) || host == click) && context.hasAccess(to: address, in: adapter)
        }
    }

    /// `from` with `to`'s query, where the query is all `to` changes, for a
    /// request that carries no body: the one rewrite applied to a request
    /// in flight. What is sent is built from the request's own address and
    /// takes the query alone from the extension's, so WebKit reads nothing
    /// else the extension wrote.
    static func queryRewrite(from: URL, to: URL, method: String?) -> URL? {
        guard method == "GET" || method == "HEAD", var original = URLComponents(url: from, resolvingAgainstBaseURL: false),
              let replacement = URLComponents(url: to, resolvingAgainstBaseURL: false),
              replacement.user == nil, replacement.password == nil,
              original.percentEncodedQuery != replacement.percentEncodedQuery else { return nil }
        original.percentEncodedQuery = replacement.percentEncodedQuery
        return original == replacement ? original.url : nil
    }

    /// An address without the name and password it may carry.
    static func bare(_ url: URL) -> URL {
        guard url.user != nil || url.password != nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.user = nil
        parts.password = nil
        return parts.url ?? url
    }

    // MARK: - the bench

    /// For Tests/extension_blocking_off.py and its neighbours: what this has
    /// done since launch, and what one view carries now.
    static func state(of view: WKWebView?) -> [String: Any] {
        var state: [String: Any] = ["armed": tally.armed, "inspectors": tally.inspectors, "asked": tally.asked,
                                    "missed": tally.missed, "recovered": tally.recovered, "lastMissed": tally.last,
                                    "live": live.allObjects.count, "on": !chosen.isEmpty, "sharedProcess": canShareProcess]
        guard let view else { return state }
        state["bridge"] = bridge(of: view)?.ready ?? false
        if let inspector = inspector(of: view) {
            state["inspectorConnected"] = flag("isConnected", on: inspector) ?? false
            state["inspectorVisible"] = flag("isVisible", on: inspector) ?? false
            let page = NSSelectorFromString("inspectorWebView")
            if inspector.responds(to: page), let frontend = inspector.perform(page)?.takeUnretainedValue() as? WKWebView {
                state["inspectorProcess"] = frontend.value(forKey: "_webProcessIdentifier") as? Int ?? 0
            }
        }
        return state
    }

    /// A view's inspector told `name` behind this's back: "close", as
    /// WebKit closes one, or "show", as it opens one for a page's own
    /// Inspect Element.
    static func tellInspector(of view: WKWebView, _ name: String) {
        let selector = NSSelectorFromString(name)
        guard ["close", "show"].contains(name), let inspector = inspector(of: view), inspector.responds(to: selector) else { return }
        inspector.perform(selector)
    }

    /// What is in the inspector's place for one view: `whole` when it is
    /// Web Inspector, and what this's own page has counted (see `client`).
    static func counts(of view: WKWebView) async -> [String: Any] {
        let page = NSSelectorFromString("inspectorWebView")
        guard let inspector = inspector(of: view), inspector.responds(to: page),
              let frontend = inspector.perform(page)?.takeUnretainedValue() as? WKWebView else { return [:] }
        let counts = try? await frontend.callAsyncJavaScript(
            "const m = globalThis.__searchRequestBlocking; return {whole: typeof WI === 'object', ...(m ? {asked: m.asked, refused: m.refused, passed: m.passed, emptied: m.emptied, slipped: m.slipped, why: m.why, held: m.held()} : {})};",
            arguments: [:], contentWorld: .page)
        return counts as? [String: Any] ?? [:]
    }

    /// How much of what a tab's page was sent WebKit may keep for the
    /// inspector before it is made to let go (`empty` in `client`), in
    /// bytes. A test lowers it.
    static var keeps = 32 * 1024 * 1024

    // MARK: - in the inspector's page

    /// Run in the inspector's page as it starts, in the place of everything
    /// Web Inspector would load there. Each tab's load puts its own there,
    /// told apart by what follows it.
    private var quiet: String { "window.stop(); globalThis.__searchQuiet = true; // " + token }

    /// Run in the inspector's page once `quiet` has kept it empty. WebKit
    /// hands that page what the tab's page says and takes what it answers,
    /// as it would Web Inspector's; this speaks only as much of it as holds
    /// each HTTP(S) request of the page and lets it go: asked of Search for
    /// the main frame, sent on at once for anything else.
    private static let client = #"""
    if (performance.timeOrigin < since) return false;
    if (globalThis.__searchRequestBlocking) return globalThis.__searchRequestBlocking.ready;
    const host = globalThis.InspectorFrontendHost;
    const post = window.webkit?.messageHandlers?.searchRequestDecision;
    if (!globalThis.__searchQuiet || globalThis.WI || typeof host?.sendMessageToBackend !== 'function' ||
        typeof host.loaded !== 'function' || !post) return false;
    const rule = {url: '^https?://[^/]', stage: 'request', isRegex: true, caseSensitive: true};
    const types = {Document: 'main_frame', StyleSheet: 'stylesheet', Image: 'image', Font: 'font', Script: 'script',
                   XHR: 'xmlhttprequest', Fetch: 'xmlhttprequest', EventSource: 'xmlhttprequest', Ping: 'ping', Beacon: 'ping'};
    const mode = {active: true, asked: 0, refused: 0, passed: 0, emptied: 0, slipped: 0, why: [], held: () => paused.size};
    const pages = new Map();        // pages holding the rule → what is known of each
    const calls = new Map();        // commands sent → what takes each answer
    const pending = new Map();      // requests announced, not yet held
    const paused = new Map();       // requests held → what lets each go
    const coming = new Set();       // pages WebKit is preparing in the tab's place
    const resting = new Map();      // pages → what waits for them to hold nothing
    let showing = null;             // the page the tab shows
    let carried = null;             // a document on its way → {key, url, sent, rewritten, until} (`except`)
    let next = 1, reported = false;
    function tellSearch(what) {
        try { post.postMessage({[what]: 'true'}).catch(() => {}); } catch {}
    }
    // `why`, for the bench: the first few reasons are kept.
    function missed(why) {
        if (mode.why.length < 20) mode.why.push(String(why));
        if (reported || !mode.active) return;
        reported = true;
        tellSearch('missed');
    }
    const soon = (promise, ms = 500) => Promise.race([promise, new Promise((_, no) => setTimeout(no, ms))]);
    // What a command to a page that has gone fails with (`gone`).
    const lost = new Error('gone');
    // To WebKit, which passes on what is for a page (`tell`).
    function send(method, params = {}, page) {
        const id = next++;
        return new Promise((answered, failed) => {
            calls.set(id, {answered, failed, page});
            try { host.sendMessageToBackend(JSON.stringify({id, method, params})); } catch (error) { calls.delete(id); failed(error); }
        });
    }
    function tell(page, method, params = {}) {
        const id = next++;
        return new Promise((answered, failed) => {
            calls.set(id, {answered, failed, page});
            send('Target.sendMessageToTarget', {targetId: page, message: JSON.stringify({id, method, params})}, page)
                .catch(error => { calls.delete(id); failed(error); });
        });
    }
    function settle(message) {
        const call = calls.get(message.id);
        if (!call) return;
        calls.delete(message.id);
        if (message.error) call.failed(message.error); else call.answered(message.result ?? {});
    }
    // `unsure`, it was held while the page's network tools went off and on
    // (`empty`): WebKit may have sent it already, and then says so.
    const go = (page, requestId, unsure) =>
        tell(page, 'Network.interceptContinue', {requestId, stage: 'request'}).catch(() => { if (unsure) mode.slipped++; });
    // A page come back from WebKit's back/forward cache has the rule from
    // before it left: told again, WebKit says it is there already, which
    // is as good.
    const had = error => { if (!/already (enabled|exists)/.test(error?.message ?? '')) throw error; };
    const arm = page => [tell(page, 'Network.enable'), tell(page, 'Network.setInterceptionEnabled', {enabled: true}).catch(had),
                         tell(page, 'Network.addInterception', pages.get(page)?.narrow ?? rule).catch(had)];
    // WebKit can move a load to another process after its answer has begun
    // to arrive: an answer that asks for a browsing context of its own does
    // that (Cross-Origin-Opener-Policy, as on YouTube), and the page WebKit
    // prepares then takes over the request the old page sent. Held there,
    // the request is sent afresh instead, its answer asks for the same
    // again, and so on for good: the page never loads, and a form is posted
    // over and over. So while a document is on its way, sent and not yet
    // answered, a page WebKit prepares is held for every address but that
    // one, which was already allowed to go out. Once that page has its
    // answer it is held for every address like any other (`widen`). WebKit
    // ends the old page's request, or the old page, a moment before or
    // after it says the new page is there: `grace` covers both orders.
    const grace = 5000;
    const plain = address => String(address).replace(/#.*$/, '');
    const except = address => ({...rule, url: '^(?!' + plain(address).replace(/[.*+?^${}()|[\]\\\/]/g, '\\$&')
                                              + '(?:#.*)?$)https?://[^/]'});
    function widen(page, known) {
        const narrow = known.narrow;
        if (!narrow || pages.get(page) !== known) return;
        known.narrow = null;
        clearTimeout(known.widening);
        tell(page, 'Network.addInterception', rule).catch(had)
            .then(() => tell(page, 'Network.removeInterception', narrow).catch(() => {}), () => drop(page, known));
    }
    function disarm(page) {
        tell(page, 'Page.setBootstrapScript').catch(() => {});
        tell(page, 'Page.disable').catch(() => {});
        tell(page, 'Network.removeInterception', rule).catch(() => {});
        tell(page, 'Network.setInterceptionEnabled', {enabled: false}).catch(() => {});
        tell(page, 'Network.disable').catch(() => {});
    }
    // The rule may be there all the same: taken off, and whatever it holds
    // meanwhile is sent (`heard`). Search lets the whole tab go, so that its
    // next load starts again.
    function drop(page, known) {
        clearTimeout(known.timer);
        clearTimeout(known.widening);
        if (pages.get(page) === known) { pages.delete(page); if (mode.active) tellSearch('stopped'); }
        disarm(page);
    }
    // WebKit refuses to preload an address it may hold a request for, which
    // with this rule is every address: a `<link rel="preload">` says "error"
    // where it would have said "load", and a page that waits for that load
    // to apply a stylesheet never applies it. So the page is given this to
    // run ahead of its own scripts, in each of its frames: such a link's
    // error is turned into the load, and what the page asks for next is
    // asked for the usual way, and held.
    const mend = `addEventListener('error', event => {
        const link = event.target;
        if (link?.localName !== 'link' || !(link.relList?.contains('preload') || link.relList?.contains('modulepreload'))) return;
        event.stopImmediatePropagation();
        link.dispatchEvent(new Event('load'));
    }, true);`;
    // A page left for one on another site sends its last requests as WebKit
    // takes it away: a beacon on `pagehide`, say. By then WebKit no longer
    // passes on what that page says, so a request held there would have
    // nobody to answer for it, and would never be sent. So once WebKit is
    // preparing the next page, the one being left is not held any more:
    // after what it holds has its answers, and before the next page is let
    // start. Should the next page not come after all, it is held again.
    function holdsNone(page) {
        const prefix = page + ':';
        for (const key of paused.keys()) if (key.startsWith(prefix)) return false;
        return true;
    }
    function settled(page) {
        if (holdsNone(page)) return Promise.resolve();
        return new Promise(done => { resting.set(page, [...(resting.get(page) ?? []), done]); });
    }
    function freed(page) {
        const waiting = resting.get(page);
        if (!waiting || !holdsNone(page)) return;
        resting.delete(page);
        for (const done of waiting) done();
    }
    function leave() {
        const known = pages.get(showing);
        if (!known || known.left || !mode.active) return;
        known.left = true;
        tell(showing, 'Network.setInterceptionEnabled', {enabled: false}).catch(() => {});
    }
    function stay() {
        const page = showing, known = pages.get(page);
        if (!known?.left || coming.size || !mode.active) return;
        known.left = false;
        tell(page, 'Network.setInterceptionEnabled', {enabled: true}).catch(() => drop(page, known));
    }
    // The rule goes to a page ahead of anything else it is sent. WebKit
    // holds a page it is preparing in a new process, as after a link to
    // another site, until it is told to let it start (`held`): told right
    // behind the rule, that page's first request finds the rule there.
    async function install(page, held) {
        const known = {frame: null, fresh: held === true, left: false, kept: 0, started: performance.now(), emptying: false,
                       emptied: -Infinity, timer: 0, narrow: null, widening: 0};
        if (coming.has(page) && carried && carried.sent && performance.now() < carried.until) {
            known.narrow = except(carried.url);
            if (carried.rewritten) carried = null;
        }
        pages.set(page, known);
        const armed = Promise.all(arm(page));
        tell(page, 'Page.enable').catch(() => {});
        tell(page, 'Page.setBootstrapScript', {source: mend}).catch(() => {});
        // Which frame is the page's own is WebKit's to say, and a request
        // held before it has waits for that (`heard`), half a second at most.
        const tree = tell(page, 'Page.getResourceTree').then(told => { known.frame = told?.frameTree?.frame?.id ?? known.frame; });
        known.rooted = soon(tree).catch(() => {});
        const leaving = coming.has(page) && pages.has(showing) ? settled(showing).then(() => { if (coming.has(page)) leave(); })
                                                               : Promise.resolve();
        if (held) Promise.allSettled([armed, leaving]).then(() => send('Target.resume', {targetId: page})).catch(() => {});
        try {
            // A page held at its start answers once its process is up,
            // however long that takes, and starts nothing before it has.
            await (held ? armed : soon(armed, 2000));
            await known.rooted;
            return mode.active && pages.get(page) === known;
        } catch {
            drop(page, known);
            return false;
        }
    }
    // WebKit keeps for an inspector what a page is sent: every response
    // until the page goes elsewhere, up to 200 MB of them and the room that
    // takes, in the page's own process. Nothing here reads them. Past
    // `budget` they are let go the one way there is, the page's network
    // tools turned off and straight on again, rule and all. A request that
    // starts between those commands is not held, so they wait for a page
    // that has started none for a while and has none held here; one that
    // never rests keeps what WebKit lets it.
    const quiet = 250;
    function plan(page, known, wait) {
        if (known.timer || known.emptying || !mode.active) return;
        known.timer = setTimeout(() => { known.timer = 0; empty(page, known); }, wait);
    }
    function empty(page, known) {
        if (!mode.active || known.emptying || known.left || pages.get(page) !== known || known.kept < budget) return;
        const rested = performance.now() - known.started;
        if (rested < quiet) return plan(page, known, quiet - rested);
        const prefix = page + ':';
        for (const key of paused.keys()) if (key.startsWith(prefix)) return plan(page, known, quiet);
        known.emptying = true;
        known.kept = 0;
        for (const key of [...pending.keys()]) if (key.startsWith(prefix)) pending.delete(key);
        mode.emptied++;
        soon(Promise.all([tell(page, 'Network.disable'), ...arm(page)]), 2000)
            .then(() => { known.emptying = false; known.emptied = performance.now(); }, () => drop(page, known));
    }
    function intercepted(page, known, key, data) {
        const requestId = data.requestId, url = data.request?.url;
        const info = pending.get(key);
        pending.delete(key);
        const unsure = known.emptying || performance.now() - known.emptied < 1000;
        // A frame's own requests are not asked about.
        if (info && known.frame && info.frameId !== known.frame) { mode.passed++; return go(page, requestId, unsure); }
        // One that started while the network tools were off was never
        // announced: whose it is can't be told, and it is sent.
        if (!info && unsure) {
            mode.slipped++;
            missed('started while the network tools were off');
            if (carried?.key === key) carried = null;
            return go(page, requestId);
        }
        if (!info || !url || !known.frame || paused.size >= 256 || paused.has(key)) {
            missed(!info ? 'held unannounced' : !url ? 'no address' : !known.frame ? 'no frame known' : paused.has(key) ? 'held twice' : 'too many held');
            if (carried?.key === key) carried = null;
            return go(page, requestId);
        }
        let timer;
        const finish = decision => {
            if (paused.get(key) !== finish) return;
            paused.delete(key);
            clearTimeout(timer);
            freed(page);
            if (decision === 'drop') return;
            // A page that went before it answered took the request with
            // it: one refused outright goes that way, and it is no miss.
            // Nor is a request WebKit says has ended by itself, as a link's
            // ping does when its page moves on.
            const fallback = error => {
                if (error === lost || known.left || /already been processed/.test(error?.message ?? '')) return;
                if (unsure) mode.slipped++;
                missed('answer not taken: ' + (error?.message ?? error));
                if (carried?.key === key) carried = null;
                return go(page, requestId);
            };
            if (mode.active && decision?.cancel === true) {
                mode.refused++;
                if (carried?.key === key) carried = null;
                return tell(page, 'Network.interceptRequestWithError', {requestId, errorType: 'General'}).catch(fallback);
            }
            if (mode.active && typeof decision?.url === 'string') {
                if (carried?.key === key) { carried.sent = true; carried.rewritten = true; }
                return tell(page, 'Network.interceptWithRequest', {requestId, url: decision.url}).catch(fallback);
            }
            if (carried?.key === key) {
                if (mode.active && pages.get(page) === known && !known.left) carried.sent = true;
                else carried = null;
            }
            return go(page, requestId, unsure);
        };
        paused.set(key, finish);
        const failed = () => { if (paused.get(key) === finish) { missed('Search did not answer'); finish(); } };
        // Search keeps the real deadline; this is for a message it never got.
        timer = setTimeout(failed, 1500);
        try {
            const type = types[info.type] ?? 'other';
            mode.asked++;
            post.postMessage({requestId: String(requestId), url, type, method: String(data.request.method ?? 'GET'),
                              documentURL: type === 'main_frame' ? url : info.documentURL || url}).then(finish, failed);
        } catch { failed(); }
    }
    // What a page says of its requests. One it holds is never left held:
    // whatever goes wrong here, it is sent.
    function heard(page, method, data) {
        if (!data || typeof method !== 'string' || !method.startsWith('Network.')) return;
        const known = pages.get(page), key = page + ':' + data.requestId;
        if (method === 'Network.requestIntercepted') {
            // Held, so not on its way yet (`except`).
            if (carried?.key === key) carried.sent = false;
            if (!mode.active || !known || known.left) {
                if (carried?.key === key) carried = null;
                return go(page, data.requestId);
            }
            known.started = performance.now();
            known.rooted.then(() => {
                if (!mode.active || pages.get(page) !== known || known.left) {
                    if (carried?.key === key) carried = null;
                    return go(page, data.requestId);
                }
                try { intercepted(page, known, key, data); } catch (error) {
                    paused.delete(key);
                    freed(page);
                    missed('failed: ' + error);
                    if (carried?.key === key) carried = null;
                    go(page, data.requestId);
                }
            });
        } else if (!known) {
            return;
        } else if (method === 'Network.requestWillBeSent') {
            known.started = performance.now();
            if (known.narrow && !known.widening) known.widening = setTimeout(() => widen(page, known), grace);
            // A page WebKit held at its start has asked for nothing before
            // this: its first document is its main frame's, should WebKit
            // not have said. With a new document there WebKit starts its
            // keeping again.
            if (data.type === 'Document') {
                if (!known.frame && known.fresh) known.frame = data.frameId;
                if (data.frameId === known.frame) known.kept = 0;
                // On its way once allowed, through each hop of a redirect,
                // until it is answered (`except`). Should the main frame
                // not be known yet, any frame's document is taken for it:
                // that leaves one address unheld that needn't have been.
                if (data.frameId === known.frame || !known.frame) {
                    const address = data.request?.url;
                    const already = Boolean(data.redirectResponse) ||
                        Boolean(known.narrow && carried?.sent && plain(carried.url) === plain(address));
                    carried = {key, url: address, sent: already, rewritten: false, until: Infinity};
                }
            }
            pending.set(key, {frameId: data.frameId, type: data.type, documentURL: data.documentURL});
            if (pending.size > 2048) pending.delete(pending.keys().next().value);
        } else if (method === 'Network.responseReceived') {
            if (carried?.key === key) { carried = null; widen(page, known); }
        } else if (method === 'Network.dataReceived') {
            known.kept += Number(data.dataLength) || 0;
            if (known.kept >= budget) plan(page, known, quiet);
        } else if (method === 'Network.loadingFinished' || method === 'Network.loadingFailed') {
            pending.delete(key);
            // WebKit ends the old page's request as it prepares the new
            // page, and says so a moment after it says the page is there.
            if (carried?.key === key) {
                if (carried.sent) carried.until = Math.min(carried.until, performance.now() + (carried.rewritten ? 500 : grace));
                else carried = null;
            }
        }
    }
    function gone(page, destroyed) {
        clearTimeout(pages.get(page)?.timer);
        clearTimeout(pages.get(page)?.widening);
        pages.delete(page);
        const prefix = page + ':';
        // Its document may be taken over by the page WebKit prepares next.
        if (carried?.key.startsWith(prefix)) {
            if (carried.sent) carried.until = Math.min(carried.until, performance.now() + (carried.rewritten ? 500 : grace));
            else carried = null;
        }
        for (const [key, release] of [...paused]) if (key.startsWith(prefix)) release(destroyed ? 'drop' : undefined);
        for (const key of [...pending.keys()]) if (key.startsWith(prefix)) pending.delete(key);
        for (const [id, call] of [...calls]) if (call.page === page) { calls.delete(id); call.failed(lost); }
    }
    let first;
    const started = new Promise(told => { first = told; });
    function receive(message) {
        if (!message || typeof message !== 'object') return;
        if ('id' in message) return settle(message);
        const said = message.params ?? {};
        if (message.method === 'Target.targetCreated') {
            const info = said.targetInfo ?? {};
            if (info.type === 'page') { if (info.isProvisional) coming.add(info.targetId); else showing = info.targetId; }
            if (info.type === 'page' && mode.active) install(info.targetId, info.isPaused).then(ok => { if (!info.isProvisional) first(ok); });
            // Anything else WebKit holds for its inspector is let start.
            else if (info.isPaused) send('Target.resume', {targetId: info.targetId}).catch(() => {});
        } else if (message.method === 'Target.targetDestroyed') {
            gone(said.targetId, true);
            if (coming.delete(said.targetId)) stay();
        } else if (message.method === 'Target.didCommitProvisionalTarget') {
            coming.delete(said.newTargetId);
            showing = said.newTargetId;
            gone(said.oldTargetId, false);
            const known = pages.get(showing);
            if (known) widen(showing, known);
        } else if (message.method === 'Target.dispatchMessageFromTarget') {
            const inner = JSON.parse(said.message);
            if ('id' in inner) settle(inner); else heard(said.targetId, inner.method, inner.params);
        }
    }
    // The page is on its way out: what it holds is cancelled, not sent. The
    // cancels have left for WebKit by the time this answers (`drop` in Search).
    mode.drop = () => {
        for (const release of [...paused.values()]) release({cancel: true});
        return true;
    };
    // `dropping`, the page is closing: the same, as far as there is time.
    mode.stop = dropping => {
        if (dropping) mode.drop();
        for (const release of [...paused.values()]) release();
        mode.active = false;
        mode.rest?.();
        send('Target.setPauseOnStart', {pauseOnStart: false}).catch(() => {});
        for (const [page, known] of pages) { clearTimeout(known.timer); clearTimeout(known.widening); disarm(page); }
        pages.clear();
        pending.clear();
        carried = null;
    };
    // WebKit calls these on Web Inspector. It is told of each message, and
    // of the window: this page was never meant to be in one (`handOver`).
    const quietly = work => (...said) => { try { return work(...said); } catch {} return null; };
    let shown = false;
    const called = {
        dispatchMessageAsync: quietly(receive),
        dispatchMessage: quietly(message => receive(typeof message === 'string' ? JSON.parse(message) : message)),
        dispatch: quietly(signature => {
            if (shown || !mode.active || signature?.[0] !== 'setIsVisible' || signature[1] !== true) return;
            shown = true;
            tellSearch('shown');
        }),
    };
    globalThis.InspectorFrontendAPI = new Proxy(called, {get: (kept, name) => name in kept ? kept[name] : () => null});
    globalThis.__searchRequestBlocking = mode;
    mode.ready = (async () => {
        try {
            send('Target.setPauseOnStart', {pauseOnStart: true}).catch(() => {});
            // From here WebKit hands over what it kept: the tab's page first.
            host.loaded();
            if (await Promise.race([started, new Promise((_, no) => setTimeout(no, 2500))])) return true;
        } catch {}
        mode.stop();
        return false;
    })();
    return mode.ready;
    """#
}
