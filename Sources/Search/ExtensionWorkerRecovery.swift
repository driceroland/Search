import WebKit

/// Passive port subscriptions, scoped to the native background they belong to.
/// Neither this bridge nor its messages can initiate recovery or call APIs.
/// `hold`, for a worker with a port to an app, only keeps one that runs.
@available(macOS 15.4, *)
@MainActor
final class ExtensionWorkerRecovery {
    private let controllers = NSHashTable<WKUserContentController>.weakObjects()
    private var handlers: [String: Handler] = [:]
    private var contexts: [String: WeakContext] = [:]
    private var backgrounds: [String: Background] = [:]
    private var generations: [String: Int] = [:]
    private struct Observation {
        var lifetime: UUID?
        let reply: (Int?) -> Void
    }
    private var waiting: [String: [String: Observation]] = [:]
    static let observerLimit = 4096
    /// Every profile's, to tell whether a web process is also another's.
    private static let all = NSHashTable<ExtensionWorkerRecovery>.weakObjects()

    init() { Self.all.add(self) }

    private final class WeakContext {
        weak var value: WKWebExtensionContext?
        init(_ value: WKWebExtensionContext) { self.value = value }
    }
    private final class Background {
        weak var view: WKWebView?
        let lifetime = UUID()
        /// By a clock that stands still while the Mac sleeps: a start the
        /// lid was closed on hasn't hung.
        let began = ProcessInfo.processInfo.systemUptime
        /// Its start, followed (see `follow`), hasn't been heard to finish.
        var starting = false
        /// Its web process, by number and when that began: a number alone
        /// may have gone to another process.
        var process: (pid: pid_t, born: UInt64)?
        init(_ view: WKWebView) { self.view = view }
    }

    /// Written into newly installed shims. Worker-only wake does not advance
    /// it: a new page must not mistake earlier idle wakes for its own restart.
    func generation(for id: String) -> Int { generations[id, default: 0] }

    func attach(_ controller: WKUserContentController) {
        guard !controllers.contains(controller) else { return }
        controllers.add(controller)
        for handler in handlers.values { handler.attach(controller) }
    }

    /// Registration precedes controller.load because its first background
    /// callback can be synchronous. The caller rolls back if loading fails.
    func register(_ context: WKWebExtensionContext) -> @MainActor () -> Void {
        let id = context.uniqueIdentifier
        let previous = contexts[id], previousBackground = backgrounds[id]
        let addedHandler = handlers[id] == nil
        contexts[id] = WeakContext(context)
        if addedHandler {
            let handler = Handler(id: id, owner: self)
            handlers[id] = handler
            for controller in controllers.allObjects { handler.attach(controller) }
        }
        return { [weak self, weak context] in
            guard let self, let context, self.contexts[id]?.value === context else { return }
            if addedHandler { self.unregister(id) }
            self.contexts[id] = previous
            self.backgrounds[id] = previousBackground
        }
    }

    /// A replacement/removal must not carry this extension's bridge into
    /// future tabs. Automatic same-context recovery deliberately keeps it.
    func unregister(_ id: String) {
        if let handler = handlers.removeValue(forKey: id) {
            for controller in controllers.allObjects { handler.detach(controller) }
        }
        contexts[id] = nil
        backgrounds[id] = nil
        let replies = waiting.removeValue(forKey: id) ?? [:]
        replies.values.forEach { $0.reply(nil) }
    }

    private func lifetime(for id: String) -> UUID? {
        guard let context = contexts[id]?.value, context.isLoaded else { return nil }
        // Public loadBackgroundContent returns only an error, not whether
        // it replaced anything. WebKit's read-only view identity distinguishes
        // a running background from a connect that is about to wake a new one.
        let selector = NSSelectorFromString("_backgroundWebView")
        guard context.responds(to: selector),
              let view = context.perform(selector)?.takeUnretainedValue() as? WKWebView else { return nil }
        created(view, in: context)
        return backgrounds[id]?.lifetime
    }

    /// The worker running now, if one is.
    func worker(of id: String) -> UUID? { lifetime(for: id) }

    /// Gives a running worker its 30 idle seconds again. WebKit counts them
    /// from the last time it was asked for its background, and asking for
    /// one that runs does nothing else. Only for the worker named: one that
    /// has gone, or been replaced, isn't started again by this.
    func hold(_ id: String, worker: UUID) {
        guard lifetime(for: id) == worker else { return }
        contexts[id]?.value?.loadBackgroundContent { _ in }
    }

    /// How long a start may take before it counts as hung: what WebKit
    /// allows one too, from the version that asks at all (its 328395@main).
    static let longestStart: TimeInterval = 60
    /// Well inside the 30 seconds after which WebKit unloads a background.
    private static let startHeldEvery: TimeInterval = 20

    /// A background WebKit has just begun to start, followed until it runs.
    /// Unloaded while its worker's imports still load, a start leaves its
    /// web process unable to finish any other: 1Password's popup stayed
    /// blank, until that process crashed letting go of the imports (#2592).
    /// WebKit's idle timer does that to a start slower than 30 seconds, so
    /// it is held off meanwhile. One that takes longer than `longestStart`
    /// has hung, and its process is ended, for the next to have a new one.
    func follow(_ context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        guard !context.webExtension.hasPersistentBackgroundContent,
              contexts[id]?.value === context, let background = backgrounds[id] else { return }
        background.starting = true
        // WebKit says so before it asks the view for anything.
        DispatchQueue.main.async { [weak self] in
            self?.noteProcess(of: background)
            self?.holdStart(of: id, background)
        }
    }

    /// WebKit has a number for the process only once it is up.
    private func noteProcess(of background: Background) {
        guard background.starting, background.process == nil, let view = background.view else { return }
        if let pid = WebProcess.id(of: view), let born = Stuck.started(pid) {
            background.process = (pid, born)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak background] in
            if let background { self?.noteProcess(of: background) }
        }
    }

    private func holdStart(of id: String, _ background: Background) {
        // Asked of any other background, WebKit would start one, and a
        // failed one would only be kept from being cleared away.
        guard background.starting, lifetime(for: id) == background.lifetime,
              let context = contexts[id]?.value, !startFailed(context) else { return }
        guard ProcessInfo.processInfo.systemUptime - background.began < Self.longestStart else {
            // Ended here, not left to the fresh start, which may have to
            // wait its turn (ExtensionWorkerRestarts).
            endUnfinishedStart(of: id)
            Extensions.owner(of: context)?.revive(id, because: "its worker was still starting after a minute", checkFirst: false)
            return
        }
        context.loadBackgroundContent { [weak background] error in
            MainActor.assumeIsolated { if error == nil { background?.starting = false } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startHeldEvery) { [weak self, weak background] in
            guard let self, let background else { return }
            self.holdStart(of: id, background)
        }
    }

    /// WebKit takes a failed start off the context's errors as it begins
    /// another, so one found there is the last one's.
    private func startFailed(_ context: WKWebExtensionContext) -> Bool {
        Extensions.startFailed(in: context.value(forKey: "errors"))
    }

    /// Whether its background is still starting, neither failed nor hung:
    /// one to wait for, not to start afresh.
    func isStarting(_ id: String) -> Bool {
        guard let background = backgrounds[id], background.starting, lifetime(for: id) == background.lifetime,
              let context = contexts[id]?.value else { return false }
        return ProcessInfo.processInfo.systemUptime - background.began < Self.longestStart && !startFailed(context)
    }

    /// Ends the web process of a background still starting, about to be
    /// unloaded or given up on: the next one would hang in it. True if there
    /// was one. A background that runs, or failed by itself, is left alone.
    /// The extension's own open pages share that process and go with it; a
    /// process anything else of Search's is in is never ended.
    @discardableResult
    func endUnfinishedStart(of id: String) -> Bool {
        guard let background = backgrounds[id], background.starting, let view = background.view,
              let context = contexts[id]?.value, !startFailed(context) else { return false }
        noteProcess(of: background)
        // The one WebKit has the background in now, and still the process
        // that had that number then.
        guard let process = background.process, WebProcess.id(of: view) == process.pid,
              process.pid != getpid(), PACPage.isWebContent(process.pid),
              !Self.sharedBeyond(id, view, process.pid),
              Stuck.started(process.pid) == process.born else { return false }
        background.starting = false
        // Killed, not asked to end, as WebKit would: a worker that loops
        // never hears it, and the next start fails while it is there.
        kill(process.pid, SIGKILL)
        return true
    }

    /// Whether a page that isn't this extension's own, or any other
    /// background, is in the process. WebKit gives each extension one of its
    /// own; were it ever to put two together, the hang is the lesser harm.
    private static func sharedBeyond(_ id: String, _ view: WKWebView, _ pid: pid_t) -> Bool {
        let others = all.allObjects.flatMap { $0.backgrounds.values.compactMap(\.view) }
        if others.contains(where: { $0 !== view && WebProcess.id(of: $0) == pid }) { return true }
        return Web.pages.allObjects.contains { $0 !== view && !isPage($0.url, of: id) && WebProcess.id(of: $0) == pid }
    }

    /// Whether an address is one of the extension's own pages.
    static func isPage(_ url: URL?, of id: String) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased() else { return false }
        return [Extensions.scheme, Extensions.formerScheme].contains(scheme) && url.host()?.lowercased() == id.lowercased()
    }

    func observe(_ id: String, generation: Int, token: String) async -> Int? {
        await withCheckedContinuation { done in
            observe(id, generation: generation, token: token, lifetime: lifetime(for: id)) { done.resume(returning: $0) }
        }
    }

    func observe(_ id: String, generation: Int, token: String, lifetime: UUID?, reply: @escaping (Int?) -> Void) {
        let current = self.generation(for: id)
        guard !token.isEmpty, token.count <= 128, generation >= 0, generation <= current else { reply(nil); return }
        if generation < current { reply(current) }
        else {
            cancel(id, token: token)
            guard waiting[id, default: [:]].count < Self.observerLimit else { reply(nil); return }
            waiting[id, default: [:]][token] = Observation(lifetime: lifetime, reply: reply)
        }
    }

    func cancel(_ id: String, token: String) {
        waiting[id]?.removeValue(forKey: token)?.reply(nil)
        if waiting[id]?.isEmpty == true { waiting[id] = nil }
    }

    func restarted(_ id: String, replacingContext: Bool = true) {
        let generation = generation(for: id) + (replacingContext ? 1 : 0)
        generations[id] = generation
        backgrounds[id] = nil
        let replies = waiting.removeValue(forKey: id) ?? [:]
        replies.values.forEach { $0.reply(generation) }
    }

    func created(_ view: WKWebView, in context: WKWebExtensionContext) {
        let id = context.uniqueIdentifier
        guard contexts[id]?.value === context, context.isLoaded,
              backgrounds[id]?.view !== view else { return }
        let background = Background(view)
        backgrounds[id] = background
        watchRetirement(of: view, id: id, lifetime: background.lifetime)
        // The worker before this one is gone, and its hosts with it.
        let scope = Extensions.owner(of: context)?.scoped(id) ?? id
        ExtensionNative.stopWorkerHosts(of: scope)
        ExtensionWatch.workerGone(of: scope)
        ExtensionProxyAuth.workerGone(of: scope)
        createdWorker(id, lifetime: background.lifetime)
    }

    nonisolated(unsafe) private static var sentinelKey: UInt8 = 0

    /// Released with the background view it hangs on: WebKit closes and drops
    /// that view when the worker unloads, before any replacement exists.
    private final class Sentinel {
        let gone: @MainActor () -> Void
        init(_ gone: @escaping @MainActor () -> Void) { self.gone = gone }
        deinit { let gone = gone; Task { @MainActor in gone() } }
    }

    /// WebKit closes and releases a worker's view when it unloads it after
    /// idling; nothing tells the content scripts' ports. The sentinel goes
    /// with the view, so they hear onDisconnect then, as in Chrome.
    func watchRetirement(of view: AnyObject, id: String, lifetime: UUID) {
        objc_setAssociatedObject(view, &Self.sentinelKey, Sentinel { [weak self] in
            self?.retired(id, lifetime: lifetime)
        }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// The worker that `lifetime` names is gone. As in Chrome, its ports
    /// hear onDisconnect now, not when something later wakes a new worker.
    func retired(_ id: String, lifetime: UUID) {
        if backgrounds[id]?.lifetime == lifetime { backgrounds[id] = nil }
        var replies: [(Int?) -> Void] = []
        for (token, observation) in waiting[id] ?? [:] where observation.lifetime == lifetime {
            waiting[id]?.removeValue(forKey: token)
            replies.append(observation.reply)
        }
        if waiting[id]?.isEmpty == true { waiting[id] = nil }
        replies.forEach { $0(generation(for: id)) }
    }

    func createdWorker(_ id: String, lifetime: UUID) {
        var replies: [(Int?) -> Void] = []
        for (token, var observation) in waiting[id] ?? [:] {
            if observation.lifetime == nil {
                // The caller connected while no background existed. It is
                // waiting for this one; it did not belong to the retired one.
                observation.lifetime = lifetime
                waiting[id]?[token] = observation
            } else if observation.lifetime != lifetime {
                waiting[id]?.removeValue(forKey: token)
                replies.append(observation.reply)
            }
        }
        // Remove old observers before callbacks can register fresh ports.
        replies.forEach { $0(generation(for: id)) }
    }

    @MainActor
    private final class Handler: NSObject, WKScriptMessageHandlerWithReply {
        let id: String
        weak var owner: ExtensionWorkerRecovery?
        let world: WKContentWorld
        /// Beside it in the same world, with the same life: a content
        /// script's own script that a page's policy refused (see
        /// ExtensionPageScript).
        let pageScript: ExtensionPageScript.Handler

        init(id: String, owner: ExtensionWorkerRecovery) {
            self.id = id
            self.owner = owner
            pageScript = ExtensionPageScript.Handler(id: id)
            // WebKit uses this shared named world for isolated scripts.
            // Retained through recovery; no website main-world handler is added.
            world = .world(name: "WebExtension-" + id)
            super.init()
        }

        func attach(_ controller: WKUserContentController) {
            controller.addScriptMessageHandler(self, contentWorld: world, name: "searchWorkerRecovery")
            pageScript.attach(controller)
        }

        func detach(_ controller: WKUserContentController) {
            controller.removeScriptMessageHandler(forName: "searchWorkerRecovery", contentWorld: world)
            pageScript.detach(controller)
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
            guard let request = message.body as? [String: Any], let token = request["token"] as? String,
                  !token.isEmpty, token.count <= 128 else { replyHandler(nil, "Invalid observer"); return }
            guard let owner, owner.handlers[id] === self else {
                replyHandler(nil, "Extension registration was replaced")
                return
            }
            if request["cancel"] as? Bool == true {
                owner.cancel(id, token: token)
                replyHandler(nil, nil)
                return
            }
            guard owner.contexts[id]?.value?.isLoaded == true else {
                replyHandler(nil, "Extension context is not loaded")
                return
            }
            guard let generation = request["generation"] as? Int, generation >= 0,
                  generation <= owner.generation(for: id) else { replyHandler(nil, "Invalid worker generation"); return }
            owner.observe(id, generation: generation, token: token, lifetime: owner.lifetime(for: id)) { replyHandler($0, nil) }
        }
    }
}
