import SwiftUI
import WebKit

/// Settings › Extensions: what is installed, and the two ways in — a Chrome
/// Web Store link, or a folder.
struct ExtensionsPage: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if #available(macOS 15.4, *) {
            Installer(browser: browser, extensions: Extensions.of(browser.profileID))
        } else {
            Card {
                Line("Chrome extensions", "Need macOS 15.4 or later — the version whose WebKit can run them.") { EmptyView() }
            }
        }
    }

    @available(macOS 15.4, *)
    private struct Installer: View {
        @ObservedObject var browser: Browser
        @ObservedObject var extensions: Extensions
        @State private var link = ""
        @ObservedObject private var profiles = Profiles.shared
        @ObservedObject private var prefs = Shared.prefs

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                if profiles.several {
                    Card {
                        Line("Separate extensions by profile", scope) {
                            Switch(on: $prefs.profileExtensions)
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text("Add from the Chrome Web Store")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            Pill("Open the Store") {
                                browser.open(Browser.webStore, foreground: true)
                            }
                        }
                        HStack(spacing: 8) {
                            ZStack(alignment: .leading) {
                                if link.isEmpty {
                                    Text("Paste a link to an extension, or its id")
                                        .foregroundStyle(Palette.muted.opacity(0.8))
                                }
                                TextField("", text: $link)
                                    .textFieldStyle(.plain)
                                    .foregroundStyle(Palette.ink)
                                    .onSubmit(add)
                            }
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            if !extensions.busy.isEmpty {
                                Ring(size: 12)
                            } else {
                                Pill("Add", filled: true, action: add)
                                    .disabled(Crx.id(in: link) == nil)
                            }
                        }
                        Text("Or find it in the store and press Add to Search on its page.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }

                if extensions.profile != Profile.personalID {
                    FromPersonal(personal: .shared, extensions: extensions,
                                 name: profiles.profile(Profile.personalID).name)
                }

                Card {
                    Line("From another browser", "What Chrome, Arc, Brave and the others added from the Chrome Web Store — installed fresh from the store, you say yes to each one") {
                        Pill("Bring them over…") {
                            browser.bringingExtensions = true
                            browser.lead(to: InternalPage(.importing))
                        }
                    }
                }

                if extensions.installed.isEmpty {
                    Card { Nothing("No extensions yet.") }
                } else {
                    Card {
                        ForEach(Array(extensions.installed.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { Rule() }
                            Row(item: item, extensions: extensions,
                                requestBlocking: extensions.blockingID == item.id && ExtensionRequestBlocking.supports(item, in: extensions))
                        }
                    }
                    Text("Each extension stays out of private tabs until you allow it in its … menu. One you allow can tell which tabs are private, but may still keep what you visit in them.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Recorders(extensions: extensions)

                // Only with full uBlock Origin installed: there is nothing
                // to turn on without it (ExtensionRequestBlocking.swift).
                ForEach(extensions.installed.filter { ExtensionRequestBlocking.supports($0, in: extensions) }, id: \.id) { item in
                    Card {
                        Line("Request blocking · \(item.name)", "Lets it cancel a regular tab’s requests and strip tracking parameters through Web Inspector. Slow answers go through; reload open tabs to apply.") {
                            Switch(on: Binding(get: { extensions.blockingID == item.id },
                                               set: { extensions.selectBlocker($0 ? item.id : nil) }))
                        }
                        if extensions.blockingID == item.id, let warning = extensions.blockingWarning {
                            Text(warning)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.unsafe)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 10)
                        }
                    }
                    Text("Not checked: private tabs, small windows and Peek, frames inside a page, workers, service workers, redirects, sockets and tabs with Web Inspector open. Shares one inspector process for this profile (about 16 MB), and repeated requests for one address aren’t shared.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Card {
                    Line("Load an unpacked extension", "A folder with a manifest.json — your own, or one exported from another browser. Reload picks up what you've changed in it since.") {
                        Pill("Choose…") { extensions.installFolder() }
                    }
                }

                Card {
                    Line("uBlock Origin", "The latest stable Manifest V2 release from gorhill/uBlock on GitHub — signature-checked and kept up to date. The Chrome Web Store only carries uBlock Origin Lite.") {
                        if extensions.busy.contains(ExtensionRelease.uBlockOrigin.id) {
                            Ring(size: 12)
                        } else if extensions.installed.contains(where: { $0.id == ExtensionRelease.uBlockOrigin.id }) {
                            Text("Installed")
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                        } else {
                            Pill("Install") {
                                Task { await extensions.installRelease(.uBlockOrigin) }
                            }
                        }
                    }
                }

                FromSafariApps(extensions: extensions, profiles: profiles)
            }
        }

        private var scope: String {
            let personal = profiles.profile(Profile.personalID).name
            if prefs.profileExtensions != Extensions.separate {
                return prefs.profileExtensions
                    ? "Restart Search to separate extensions. Existing ones stay in \(personal). Add extensions in each other profile."
                    : "Restart Search to share \(personal)’s extensions again. Each profile keeps its own data."
            }
            return Extensions.separate
                ? "Changes here apply only to \(profiles.profile(browser.profileID).name). Extensions may still use accounts from other apps on your Mac."
                : "All profiles use the same extensions and their data. Changing this takes effect after restarting Search."
        }

        private func add() {
            guard Crx.id(in: link) != nil else { return }
            extensions.install(from: link)
            link = ""
        }
    }

    /// Safari web extensions inside the apps on this Mac (SafariApps), off
    /// unless you turn it on: only then are the Applications folders looked
    /// through.
    @available(macOS 15.4, *)
    private struct FromSafariApps: View {
        @ObservedObject var extensions: Extensions
        @ObservedObject var profiles: Profiles
        @State private var destination: UUID?
        @State private var on = SafariApps.on
        @State private var found: [SafariApps.Found] = []

        var body: some View {
            Card {
                VStack(spacing: 0) {
                    Line("From Safari apps", "Safari extensions that came inside apps in Applications, added as unpacked extensions. Only their JavaScript runs: the app's own part doesn't, so anything that needs it (native messaging, content blockers) won't work.") {
                        Switch(on: $on)
                    }
                    if on {
                        if found.isEmpty {
                            Rule()
                            Nothing("No Safari extensions in your apps.")
                        } else {
                            ExtensionImportProfile(profiles: profiles, current: extensions.profile, choice: $destination)
                            if let target = Extensions.importTarget(destination, from: extensions.profile) {
                                SafariChoices(extensions: target, found: found)
                            }
                        }
                    }
                }
            }
            .onAppear { if on { look() } }
            .onChange(of: on) { _, now in
                Store.settings.set(now, forKey: SafariApps.key)
                if now { look() } else { found = [] }
            }
        }

        private func look() {
            // A test window lists only its fixture apps, never the user's.
            let places = Store.testing ? [Store.folder.appendingPathComponent("Applications")] : SafariApps.places
            Task.detached(priority: .userInitiated) {
                let all = SafariApps.scan(in: places)
                await MainActor.run { found = all }
            }
        }
    }

    @available(macOS 15.4, *)
    private struct SafariChoices: View {
        @ObservedObject var extensions: Extensions
        let found: [SafariApps.Found]

        var body: some View {
            ForEach(found, id: \.id) { item in
                Rule()
                Line(item.name, "In \(item.app)") {
                    if extensions.installed.contains(where: { $0.id == item.id }) {
                        Text("Added").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    } else if let twin = SafariApps.twin(of: item.name, id: item.id, among: extensions.installed) {
                        // The same extension, added another way: adding it again ran it twice.
                        Text(twin.fromStore ? "Added from the Chrome Web Store" : "Added already")
                            .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    } else {
                        Pill("Add") { SafariApps.add(item, to: extensions) }
                    }
                }
            }
        }
    }

    /// Install from the original source, asking again for access. Copying
    /// a running package would bring along its generated scripts.
    @available(macOS 15.4, *)
    private struct FromPersonal: View {
        @ObservedObject var personal: Extensions
        @ObservedObject var extensions: Extensions
        let name: String

        var body: some View {
            let candidates = personal.installed.filter { item in
                !extensions.installed.contains(where: { $0.id == item.id }) &&
                    (item.fromStore || (item.source != nil && item.fromApp == nil && item.sourceKeepsID))
            }
            if !candidates.isEmpty {
                Card {
                    Line("Add from \(name)", "Install a fresh copy here with its own permissions and data.") {
                        Menu("Choose…") {
                            ForEach(candidates) { item in
                                Button(item.name) {
                                    if item.fromStore {
                                        extensions.install(from: item.id)
                                    } else if let source = item.source {
                                        extensions.installFolder(at: URL(fileURLWithPath: source, isDirectory: true))
                                    }
                                }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    /// The extensions you let record your screen, each one to take back.
    @available(macOS 15.4, *)
    private struct Recorders: View {
        let extensions: Extensions
        @ObservedObject private var capture = ExtensionCapture.shared

        var body: some View {
            let ids = ExtensionCapture.allowedIDs(in: extensions)
            if !ids.isEmpty {
                Card {
                    VStack(spacing: 0) {
                        ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                            if index > 0 { Rule() }
                            Line(Browser.extensionName(id), "Can record your screen — macOS asks what to share each time") {
                                Pill("Remove") { ExtensionCapture.forget(id, in: extensions) }
                            }
                        }
                    }
                }
            }
        }
    }

    @available(macOS 15.4, *)
    private struct Row: View {
        let item: Installed
        @ObservedObject var extensions: Extensions
        let requestBlocking: Bool
        @State private var hovering = false

        var body: some View {
            let context = extensions.contexts[item.id]
            let sites = context.map(Extensions.asksForSites) == true
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Group {
                        if let icon = context?.webExtension.icon(for: CGSize(width: 32, height: 32)) {
                            Image(nsImage: icon).resizable().interpolation(.high)
                        } else {
                            Image(systemName: "puzzlepiece.extension").foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Text(detail(context))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                            .help(item.source ?? "")
                        // Switched on and not running: said as such, with
                        // WebKit's reason, not a row like any other (#1208).
                        if item.enabled, context == nil, let reason = extensions.notStarted[item.id] {
                            Text("Couldn’t start: \(reason)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.unsafe)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        // Running, but without what it is for (#1208).
                        if let limit = context.flatMap({ Extensions.cantDo($0.webExtension.manifest,
                                                                          requestBlocking: requestBlocking) }) {
                            Text(limit)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Palette.unsafe)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    Spacer(minLength: 8)
                    if sites {
                        RunsOn(item: item, extensions: extensions)
                    }
                    // Five pills don't fit beside the name in a settings page's
                    // width, and wrapped a letter at a time when they tried. One
                    // menu holds them all, there without hovering to find it.
                    Menu { actions(context) } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("More for \(item.name)")
                    .help("More for \(item.name)")
                    Switch(on: Binding(get: { item.enabled }, set: { extensions.setEnabled(item.id, $0) }))
                }
                if sites, extensions.siteAccess(item.id).restricted {
                    SiteList(item: item, extensions: extensions)
                        .padding(.leading, 34)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(hovering ? Palette.hover : .clear)
            .onHover { hovering = $0 }
            .contextMenu { actions(context) }
        }

        @ViewBuilder
        private func actions(_ context: WKWebExtensionContext?) -> some View {
            Button(item.pinned == true ? "Unpin" : "Pin to Toolbar") {
                extensions.setPinned(item.id, !(item.pinned ?? false))
            }
            if context?.overrideNewTabPageURL != nil {
                let on = extensions.newTabPageID == item.id
                Button(on ? "Stop Showing in New Tabs" : "Show in New Tabs") {
                    extensions.setNewTabPage(on ? nil : item.id)
                }
            }
            if context?.optionsPageURL != nil {
                Button("Options") { extensions.openOptions(item.id) }
            }
            if item.source != nil || !item.isAutoUpdated {
                Button("Reload") { extensions.reload(item.id) }
            }
            if item.isAutoUpdated, item.heldUpdate != nil {
                Button("Review Update…") { extensions.reviewUpdate(item.id) }
            }
            if let context {
                Divider()
                if (context.webExtension.manifest["incognito"] as? String) == "not_allowed" {
                    Text("Private Tabs Aren’t Supported")
                } else {
                    Toggle("Allow in Private Tabs", isOn: Binding(
                        get: { context.hasAccessToPrivateData },
                        set: { extensions.setPrivate(item.id, $0) }
                    ))
                    .accessibilityLabel("Allow \(item.name) in private tabs")
                    .help("Private tabs opened before any extension was allowed need reopening. Turned off, a script already running in one stops only when the page reloads.")
                }
            }
            Divider()
            Button("Remove", role: .destructive) { extensions.remove(item.id) }
        }

        /// Where it was loaded from, by the folder's name — the whole path
        /// is in the tooltip.
        private var folder: String {
            item.source.map { "From “\(URL(fileURLWithPath: $0).lastPathComponent)”" } ?? "From a folder"
        }

        private func detail(_ context: WKWebExtensionContext?) -> String {
            let source = item.fromStore ? "Chrome Web Store" : (item.fromRelease.map { "GitHub · \($0)" } ?? folder)
            var parts = ["Version \(item.version)", source]
            if let held = item.heldUpdate { parts.append("update \(held) waiting for your OK") }
            if item.enabled, context == nil, extensions.notStarted[item.id] == nil { parts.append("couldn't start") }
            if extensions.newTabPageID == item.id {
                parts.append("shows in new tabs")
            }
            if context?.hasAccessToPrivateData == true { parts.append("allowed in private tabs") }
            if let errors = context.map(Extensions.errors(of:)), !errors.isEmpty { parts.append("\(errors.count) warning\(errors.count == 1 ? "" : "s")") }
            return parts.joined(separator: " · ")
        }
    }
}

/// An extension's "Runs on": every site it asked for (the default), the
/// ones you name, or only where you click its button.
@available(macOS 15.4, *)
private struct RunsOn: View {
    let item: Installed
    @ObservedObject var extensions: Extensions

    var body: some View {
        let access = extensions.siteAccess(item.id)
        Menu {
            Picker("Runs on", selection: Binding(
                get: { access.mode },
                set: { extensions.setSiteAccess(item.id, SiteAccess(mode: $0, hosts: access.hosts)) }
            )) {
                Text("All Sites It Asks For").tag(SiteAccess.Mode.all)
                Text("Only Sites I Name").tag(SiteAccess.Mode.some)
                Text("Only When I Click It").tag(SiteAccess.Mode.click)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 3) {
                Text(access.mode.title)
                    .font(.system(size: 11.5))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(access.restricted ? Palette.ink : Palette.muted)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Palette.wash, in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("\(item.name) runs on")
        .accessibilityValue(access.mode.title)
        .help("Where \(item.name) runs. Fewer sites, less memory on the rest")
    }
}

/// Under an extension held to fewer sites: the sites you named, one to add,
/// and a word on what that means.
@available(macOS 15.4, *)
private struct SiteList: View {
    let item: Installed
    @ObservedObject var extensions: Extensions
    @State private var typed = ""

    var body: some View {
        let access = extensions.siteAccess(item.id)
        VStack(alignment: .leading, spacing: 6) {
            if access.mode == .some {
                ForEach(access.hosts, id: \.self) { host in
                    HStack(spacing: 6) {
                        Text(host)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Button {
                            extensions.setSiteAccess(item.id, access.removing(host))
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Palette.muted)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(host)")
                        .help("Remove \(host)")
                    }
                }
                HStack(spacing: 8) {
                    ZStack(alignment: .leading) {
                        if typed.isEmpty {
                            Text("Add a site, like example.com")
                                .foregroundStyle(Palette.muted.opacity(0.8))
                        }
                        TextField("", text: $typed)
                            .textFieldStyle(.plain)
                            .foregroundStyle(Palette.ink)
                            .onSubmit(add)
                            .accessibilityLabel("Add a site for \(item.name)")
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Pill("Add", action: add)
                        .disabled(SiteAccess.host(from: typed) == nil)
                }
            }
            Text(note(access))
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func add() {
        guard let host = SiteAccess.host(from: typed) else { return }
        extensions.setSiteAccess(item.id, extensions.siteAccess(item.id).adding(host))
        typed = ""
    }

    private func note(_ access: SiteAccess) -> String {
        var out = access.mode == .some
            ? "Subdomains included. Elsewhere it runs once you click its button, on that tab until it leaves the site."
            : "It runs on a page once you click its button there, on that tab until it leaves the site."
        if SiteAccess.needsEverySite(name: item.name, said: extensions.settings(for: item.id)) {
            out += " \(item.name) may need every site to fill in sign-ins."
        }
        return out
    }
}

/// On an extension's page in the Chrome Web Store, the offer to add it —
/// where the store's own button only says "Switch to Chrome".
struct StoreOffer: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if #available(macOS 15.4, *), let tab = browser.active {
            Watch(tab: tab, extensions: Extensions.of(browser.profileID))
        }
    }

    @available(macOS 15.4, *)
    private struct Watch: View {
        @ObservedObject var tab: Tab
        @ObservedObject var extensions: Extensions

        var body: some View {
            // Only where the page's own "Add to Search" isn't in place — a
            // store that has changed its markup still gets a way in.
            if let url = tab.address, let id = Crx.storeID(of: url),
               tab.storePlaced != id, !extensions.installed.contains(where: { $0.id == id }) {
                HStack(spacing: 12) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                    Text(extensions.busy.contains(id) ? "Adding…" : "Add this extension to Search")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink)
                    if extensions.busy.contains(id) {
                        Ring(size: 10)
                    } else {
                        Button("Add") { extensions.install(from: id) }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.ground)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Palette.ink, in: Capsule())
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 10)
                .padding(.vertical, 9)
                .background(Palette.ground, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    static func isStorePage(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil else { return false }
        let host = url.host()?.lowercased() ?? ""
        return host == "chromewebstore.google.com"
            || (host == "chrome.google.com" && url.path.hasPrefix("/webstore"))
    }
}

/// Settings › Browsing › Searching › Home page: what a new tab opens to, while an
/// extension offers a page for it. Search's own page with the address field
/// ready, or the page of an extension that asked to take its place, and
/// the way back from one that did. With nothing offered there is nothing to
/// pick, so the line isn't there at all, and neither is its hairline.
struct HomePageLine: View {
    let profile: UUID
    var body: some View {
        if #available(macOS 15.4, *) {
            Chooser(extensions: Extensions.of(profile))
        }
    }

    @available(macOS 15.4, *)
    private struct Chooser: View {
        @ObservedObject var extensions: Extensions

        var body: some View {
            let askers = extensions.newTabAskers
            let current = extensions.newTabPageID
            if !askers.isEmpty {
                Rule()
                SettingRow(icon: "house", title: "Home page", detail: detail(askers, current)) {
                    Picker("", selection: Binding(
                        get: { current ?? "" },
                        set: { extensions.setNewTabPage($0.isEmpty ? nil : $0) }
                    )) {
                        Text("Search's own").tag("")
                        Divider()
                        ForEach(askers) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
        }

        private func detail(_ askers: [Installed], _ current: String?) -> String {
            if let current, let name = askers.first(where: { $0.id == current })?.name {
                return "New tabs show \(name)'s page, since you let it replace them"
            }
            return askers.count == 1
                ? "New tabs open blank. \(askers[0].name) asked to show its page instead"
                : "New tabs open blank. \(askers.count) extensions asked to show their page instead"
        }
    }
}

/// A browser's source profile and the Search profile that receives its
/// extensions are independent choices. Only the latter is shared with Safari.
@available(macOS 15.4, *)
struct ExtensionImportProfile: View {
    @ObservedObject var profiles: Profiles
    let current: UUID
    @Binding var choice: UUID?

    var body: some View {
        let missing = !profiles.list.contains { $0.id == (choice ?? current) }
        if Extensions.separate && (profiles.several || missing) {
            Rule()
            Line("Add extensions to", "Only extensions go to the selected Search profile.") {
                Picker("Search profile", selection: Binding(
                    get: { choice ?? current },
                    set: { choice = $0 }
                )) {
                    if missing { Text("Choose a profile…").tag(choice ?? current) }
                    ForEach(profiles.list) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 170)
            }
        }
    }
}
