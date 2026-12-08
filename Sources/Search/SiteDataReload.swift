import AppKit
import WebKit

/// A reset for the site in front, in the store that page uses.
@MainActor
enum SiteDataReload {
    nonisolated static let command = "view.clearSiteAndReload"
    nonisolated static let title = "Clear Site Data and Reload…"
    private enum StoreKey: Hashable {
        case persistent(UUID?)
        case ephemeral(ObjectIdentifier)
    }
    private static var clearing: Set<StoreKey> = []

    static func site(at address: URL?) -> String? {
        guard let address, let scheme = address.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = address.host(percentEncoded: false), !host.isEmpty else { return nil }
        return domain(host)
    }

    /// WebKit groups its website data records by registrable domain.
    static func includes(_ host: String, in site: String) -> Bool {
        domain(host) == site
    }

    private static func domain(_ host: String) -> String {
        let ascii = Hosts.ascii(host)
        return Hosts.isAddress(ascii) ? ascii.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                                     : Vault.registrable(ascii)
    }

    static func clear(_ site: String, in store: WKWebsiteDataStore) async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await SessionCookies.clearingSite(site, in: store) {
            let records = await store.dataRecords(ofTypes: types).filter { includes($0.displayName, in: site) }
            if !records.isEmpty { await store.removeData(ofTypes: types, for: records) }
        }
    }

    static func run(site: String, in store: WKWebsiteDataStore, over web: WKWebView,
                    prefs: Preferences, stillThere: @escaping @MainActor () -> Bool,
                    reload: @escaping @MainActor () -> Void,
                    present: @MainActor (NSAlert, WKWebView, @escaping (NSApplication.ModalResponse) -> Void) -> Void = {
                        Dialogs.show($0, over: $1, then: $2)
                    }) {
        let key: StoreKey = store.isPersistent ? .persistent(store.identifier) : .ephemeral(ObjectIdentifier(store))
        guard web.window?.attachedSheet == nil, clearing.insert(key).inserted else { return }
        let go: (Bool) -> Void = { skipNext in
            guard stillThere() else { clearing.remove(key); return }
            if skipNext { prefs.confirmsSiteDataReload = false }
            Task { @MainActor in
                defer { clearing.remove(key) }
                guard stillThere() else { return }
                await clear(site, in: store)
                if stillThere() { reload() }
            }
        }
        guard prefs.confirmsSiteDataReload else { return go(false) }
        let alert = NSAlert()
        alert.messageText = "Clear site data for \(site) and reload?"
        alert.informativeText = "This removes cookies, storage and cached files for this site. It may sign you out in other tabs that share these sign-ins, and unsaved work may be lost."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear and Reload").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.buttons.first?.keyEquivalent = ""
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again"
        present(alert, web) { answer in
            guard answer == .alertFirstButtonReturn else { clearing.remove(key); return }
            go(alert.suppressionButton?.state == .on)
        }
    }
}
