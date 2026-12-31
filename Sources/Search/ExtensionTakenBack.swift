import WebKit

/// The scripts and styles a set of content scripts holds, as WebKit lists them.
@MainActor
struct HeldScripts {
    let scripts: [WKUserScript]
    /// WebKit's own `_WKUserStyleSheet`s, never looked into here.
    let sheets: [NSObject]

    init(_ controller: WKUserContentController) {
        // Copied one by one: what WebKit hands over is its own list, which
        // changes underneath (and stops the app if it shrinks while read).
        scripts = controller.userScripts.map { $0 }
        let list = "_userStyleSheets"
        sheets = controller.responds(to: NSSelectorFromString(list)) ? (controller.value(forKey: list) as? [NSObject] ?? []).map { $0 } : []
    }

    var ids: Set<ObjectIdentifier> { Set(scripts.map(ObjectIdentifier.init) + sheets.map(ObjectIdentifier.init)) }
}

/// What an extension registered and took back (chrome.scripting's
/// unregisterContentScripts, and what updateContentScripts replaces), kept
/// off the pages made after it.
///
/// WebKit takes such a script off every page there is, and out of the list
/// the extension reads, but not out of the list it fills a new page from
/// (m_injectedScriptsPerPatternMap): each new tab still got it, once for
/// every time it had been registered. That list is only made again with a
/// permission change, which also runs every script the extension still has
/// once more in all the open pages, so it is no way to clear it.
///
/// So one view that is there from before the extension could take anything
/// back is asked instead. It holds what a page of that age should: what was
/// taken back left it too. A new page keeps what that view has and drops the
/// rest, before it loads anything. The view is never loaded, so it has no
/// process, and it is made only for a profile with an extension that can
/// register scripts. It shares its scripts with the extensions' own pages,
/// which are filled again from the same list whenever the last of them
/// closes; with this one always there, they never are.
@available(macOS 15.4, *)
@MainActor
final class ExtensionTakenBack {
    private var keeper: WKWebView?

    /// Before the first extension that can register scripts is loaded.
    func keep(_ scripts: WKUserContentController, for controller: WKWebExtensionController, store: WKWebsiteDataStore) {
        guard keeper == nil else { return }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.processPool = Web.pool
        configuration.applicationNameForUserAgent = Web.userAgentName
        configuration.userContentController = scripts
        configuration.webExtensionController = controller
        keeper = WKWebView(frame: .zero, configuration: configuration)
    }

    var keeps: Bool { keeper != nil }

    /// The kept view's web process, 0 for none (for the tests).
    var process: Int { keeper?.value(forKey: "_webProcessIdentifier") as? Int ?? 0 }

    func drop() { keeper = nil }

    /// `had`: what the page's own controller held before WebKit filled it.
    /// Only what came since is looked at, so Search's own scripts stay.
    func clear(_ controller: WKUserContentController, had: HeldScripts) {
        guard let current = keeper?.configuration.userContentController, current !== controller else { return }
        let now = HeldScripts(controller)
        guard now.scripts.count > had.scripts.count || now.sheets.count > had.sheets.count else { return }
        let kept = had.ids.union(HeldScripts(current).ids)
        Self.remove(now.scripts.filter { !kept.contains(ObjectIdentifier($0)) }, "_removeUserScript:", from: controller)
        Self.remove(now.sheets.filter { !kept.contains(ObjectIdentifier($0)) }, "_removeUserStyleSheet:", from: controller)
    }

    private static func remove(_ items: [NSObject], _ name: String, from controller: WKUserContentController) {
        let selector = NSSelectorFromString(name)
        guard !items.isEmpty, controller.responds(to: selector) else { return }
        for item in items { controller.perform(selector, with: item) }
    }

    /// Whether an extension can register scripts, now or once it is given
    /// the permission it lists as optional.
    static func registers(_ found: WKWebExtension) -> Bool {
        !found.requestedPermissions.union(found.optionalPermissions).isDisjoint(with: [.scripting])
    }
}

@available(macOS 15.4, *)
extension Extensions {
    /// A page's view, made without the scripts extensions took back.
    static func page<View: WKWebView>(_ configuration: WKWebViewConfiguration, _ make: () -> View) -> View {
        guard let owner = configuration.webExtensionController?.delegate as? Extensions, owner.takenBack.keeps else { return make() }
        let had = HeldScripts(configuration.userContentController)
        let web = make()
        owner.takenBack.clear(web.configuration.userContentController, had: had)
        return web
    }
}
