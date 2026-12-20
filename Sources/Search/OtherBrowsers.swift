import SwiftUI
import WebKit

/// The same destinations in a tab's and a bookmark's SwiftUI menu and in
/// WebKit's link menu. Ask macOS about a plain web address, so an app that
/// handles a particular site's links doesn't appear as a browser.
@MainActor
struct OtherBrowsers {
    struct App: Identifiable {
        let id: String
        let name: String
        let path: URL
    }

    let url: URL
    let apps: [App]

    init?(
        _ url: URL?,
        from tab: Tab?,
        enabled: Bool,
        installed: @MainActor () -> [App] = { OtherBrowsers.installedApps() }
    ) {
        guard enabled,
              let tab,
              !tab.shy,
              tab.store.isPersistent,
              let url,
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false,
              url.user == nil,
              url.password == nil else {
            return nil
        }
        var seen = Set<String>()
        let choices = installed().filter {
            $0.id != Bundle.main.bundleIdentifier && !$0.id.hasPrefix("com.officecommun.search")
                && seen.insert($0.id).inserted
        }
        guard !choices.isEmpty else {
            return nil
        }
        self.url = url
        apps = choices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func installedApps() -> [App] {
        let probe = URL(string: "https://example.com")!
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { path in
            guard let id = Bundle(url: path)?.bundleIdentifier else {
                return nil
            }
            let name = FileManager.default.displayName(atPath: path.path).replacingOccurrences(of: ".app", with: "")
            return App(id: id, name: name, path: path)
        }
    }

    private func open(_ app: App) {
        // Automated probes record the choice without launching another app.
        if getenv("SEARCH_PROBE") != nil {
            Browser.handedOff.append("browser: " + app.id)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app.path, configuration: NSWorkspace.OpenConfiguration())
    }

    var menu: some View {
        Menu("Open in Another Browser") {
            ForEach(apps) { app in
                Button(app.name) { open(app) }
            }
        }
    }

    var linkItem: NSMenuItem {
        let item = NSMenuItem(title: "Open Link in Another Browser", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for app in apps {
            menu.addItem(Pick(app.name) { open(app) })
        }
        item.submenu = menu
        return item
    }

    private final class Pick: NSMenuItem {
        private let run: () -> Void

        init(_ title: String, run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(pick), keyEquivalent: "")
            target = self
        }

        required init(coder: NSCoder) {
            fatalError()
        }

        @objc private func pick() {
            run()
        }
    }
}
