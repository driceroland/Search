import Foundation
import SwiftUI
import WebKit

/// A site the Sign-Ins page lists: its cookies across the profile's stores,
/// which store each was found in, and whether its sign-in follows every
/// space. The count is distinct cookies, not copies: a shared site's cookies
/// are in two stores, and a person reading "6 cookies" means six.
struct SharedSignInsSite: Identifiable, Equatable {
    let name: String
    let cookies: Int
    let places: Set<String>
    var shared: Bool

    var id: String {
        name
    }

    var detail: String {
        guard cookies > 0 else {
            return shared ? "Shared · no cookies yet" : "No cookies"
        }
        let count = cookies == 1 ? "1 cookie" : "\(cookies) cookies"
        let shown = places.sorted().prefix(2).joined(separator: ", ")
        let rest = places.count > 2 ? " +\(places.count - 2)" : ""
        return "\(count) · \(shown)\(rest)"
    }
}

/// The Sign-Ins page's list, apart from the stores and the drawing, so what
/// it says about a set of cookie jars can be checked without WebKit.
@MainActor
enum SharedSignInsListing {
    private struct Found {
        var keys: Set<SharedSignIns.Cookie.ID> = []
        var places: Set<String> = []
    }

    /// STORES: each store's name and cookies, as read. SHARED: the profile's
    /// shared sites, with or without cookies. Shared sites come first, then
    /// every other site, each alphabetical.
    static func rows(stores: [(label: String, cookies: [HTTPCookie])], shared: [String]) -> [SharedSignInsSite] {
        var found: [String: Found] = [:]
        for (label, cookies) in stores {
            for cookie in cookies {
                guard let held = SharedSignIns.Cookie(cookie) else {
                    continue
                }
                let site = SharedSignIns.site(ofCookieDomain: cookie.domain)
                var mine = found[site] ?? Found()
                mine.keys.insert(held.id)
                mine.places.insert(label)
                found[site] = mine
            }
        }
        let sharedSet = Set(shared)
        var rows = found.map { site, mine in
            SharedSignInsSite(
                name: site,
                cookies: mine.keys.count,
                places: mine.places,
                shared: sharedSet.contains(site)
            )
        }
        for site in sharedSet where found[site] == nil {
            rows.append(SharedSignInsSite(name: site, cookies: 0, places: [], shared: true))
        }
        return rows.sorted { ($0.shared ? 0 : 1, $0.name) < ($1.shared ? 0 : 1, $1.name) }
    }
}

/// Settings › Sign-Ins: every site with cookies, the spaces each was found
/// in, and a switch for whether its sign-in is shared by every space.
/// Shared sites are read from and written to SharedSignIns; the cookies are
/// read here, from each store of the window's profile, and only when the
/// page is opened or refreshed.
@MainActor
struct SharedSignInsSettings: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var profiles = Profiles.shared

    @State private var sites: [SharedSignInsSite] = []
    @State private var reading = false
    /// Shown only when a read takes long enough to notice: a fast one never
    /// flashes the list's border.
    @State private var showsLoading = false
    /// Bumped by Refresh; the task reads again.
    @State private var reload = 0
    /// The page's own find field, for the sites listed below it.
    @State private var query = ""
    @FocusState private var finding: Bool
    @State private var hoveringRefresh = false
    /// The site whose row is on its way between the two sections, and which
    /// way: the cards stop clipping and the one it is going to comes up over
    /// the other while it crosses.
    @State private var moving: String?
    @State private var movingTo: Bool?
    /// Guards an earlier move's completion from clearing a later one.
    @State private var moveTurn = 0
    @Namespace private var movingRow

    /// The site whose off question is being prepared or is up. Its switch
    /// can't be turned back on until the answer is in.
    @State private var asking: String?

    private var profile: Profile {
        profiles.profile(browser.profileID)
    }
    private var ownSpaces: [Space] {
        browser.spaces.filter { Spaces.ownsStore($0.id) }
    }
    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }
    private var sharedRows: [SharedSignInsSite] {
        filtered(sites.filter(\.shared))
    }
    private var unsharedRows: [SharedSignInsSite] {
        filtered(sites.filter { !$0.shared && $0.cookies > 0 })
    }

    private func filtered(_ rows: [SharedSignInsSite]) -> [SharedSignInsSite] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            return rows
        }
        return rows.filter { site in
            let text = site.name + " " + site.places.joined(separator: " ")
            return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 12) {
                Text(intro)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                if prefs.usesSpaces {
                    refreshButton
                }
            }

            if prefs.usesSpaces {
                VStack(alignment: .leading, spacing: 10) {
                    Hunt(text: $query, prompt: "Find a site", focus: $finding)
                        .accessibilityLabel("Find a site")
                        .onExitCommand { query = "" }
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.muted)
                        Text(
                            "A shared sign-in is one session, even after you stop sharing it: the spaces still hold the same cookie, so signing out in one can sign out the others. To give a space its own, sign in there again."
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !prefs.usesSpaces {
                Card {
                    Nothing(
                        "Spaces are off. Turn them on in Settings › Tabs to choose which sites share their sign-ins."
                    )
                }
            } else if reading && sites.isEmpty {
                Card {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Reading your cookies…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Palette.muted)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                }
            } else {
                if sites.isEmpty {
                    Card { Nothing("No cookies yet. Open a site and sign in, then Refresh.") }
                } else if searching && sharedRows.isEmpty && unsharedRows.isEmpty {
                    Card { Nothing("No site called “\(query.trimmingCharacters(in: .whitespaces))”.") }
                }
                if !sharedRows.isEmpty {
                    GroupBlock(title: "Shared with every space", icon: "person.2") {
                        listCard { rows(sharedRows) }
                    }
                    .zIndex(movingTo == true ? 1 : 0)
                }
                if !unsharedRows.isEmpty {
                    GroupBlock(title: "Not shared", icon: "square.stack.3d.up") {
                        listCard { rows(unsharedRows) }
                    }
                    .zIndex(movingTo == false ? 1 : 0)
                }
                if ownSpaces.isEmpty {
                    Card {
                        Nothing(
                            "Every space here already shares all its sign-ins. Make a space signed out with its own cookies to share only some sites."
                        )
                    }
                }
            }
        }
        .task(id: reload) { await read() }
        .onReceive(NotificationCenter.default.publisher(for: SharedSignIns.changed)) { note in
            guard (note.object as? UUID) == browser.profileID else {
                return
            }
            let names = Set(SharedSignIns.sites(of: browser.profileID))
            let changes = sites.indices.filter { sites[$0].shared != names.contains(sites[$0].name) }
            guard let first = changes.first else {
                return
            }
            settle(moving: sites[first].id, to: names.contains(sites[first].name)) {
                for at in sites.indices {
                    sites[at].shared = names.contains(sites[at].name)
                }
            }
        }
    }

    /// The list's cards: a 1 px darker edge while a read is taking long
    /// enough to see. It is an overlay, so the list never moves. Their
    /// content isn't clipped, so a row can cross from one card to the other
    /// (settle); the rows themselves never come near the corners.
    private func listCard<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        Card(clips: false) { content() }
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(showsLoading ? 0.16 : 0), lineWidth: 1)
            )
            .animation(Motion.quick, value: showsLoading)
    }

    /// Refresh, one fixed width. The reading shows on the list's edge, not in
    /// the button: it only dims while there is nothing to press.
    private var refreshButton: some View {
        Button { reload += 1 } label: {
            Text("Refresh")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.ink)
                .frame(width: 92, height: 26)
                .background(hoveringRefresh ? Palette.hover : Palette.ground, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(reading)
        .opacity(reading ? 0.55 : 1)
        .animation(Motion.quick, value: reading)
        .onHover { hoveringRefresh = $0 }
        .animation(Motion.quick, value: hoveringRefresh)
        .help("Read the sites with cookies again")
        .accessibilityLabel("Refresh sites")
    }

    private var intro: String {
        let scope = profiles.several ? "every space in the \(profile.name) profile" : "every space"
        return "Choose which sites' sign-ins follow \(scope). A shared site signs you in once, and its cookies follow the rest; everything else stays in the space it was signed in. The sign-in in the space you're in is the one shared; if it has none, the first space that has one. Only cookies follow: a site that keeps its sign-in in storage other than cookies won't. Private tabs never share."
    }

    @ViewBuilder
    private func rows(_ rows: [SharedSignInsSite]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, site in
            if index > 0 {
                Rule()
            }
            row(site)
        }
    }

    private func row(_ site: SharedSignInsSite) -> some View {
        HStack(spacing: 12) {
            Mark(icon: icon(for: site.name), letter: letter(for: site.name), size: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(site.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(site.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Switch(on: Binding(
                get: { site.shared },
                set: { setShared($0, for: site) }
            ))
            .accessibilityLabel("Share \(site.name)'s sign-in with every space")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            if moving == site.id {
                // Lifted off the cards while it crosses: the card's own
                // ground, a hairline to keep its edge, and a shadow under it.
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Palette.ground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 7, y: 2)
            }
        }
        .matchedGeometryEffect(id: site.id, in: movingRow)
        .zIndex(moving == site.id ? 1 : 0)
        .contextMenu {
            if site.shared {
                Button("Separate Sign-In…") { askToSeparate(site) }
                Button("Stop Sharing") { stopSharing(site) }
            } else {
                Button("Share With Every Space") { share(site) }
            }
        }
    }

    private func setShared(_ shared: Bool, for site: SharedSignInsSite) {
        if shared {
            guard asking == nil else {
                return
            }
            share(site)
        } else {
            guard asking == nil else {
                return
            }
            asking = site.id
            // The row goes at once, as the switch does. The question decides
            // what happens to the cookies; put away, the row comes back.
            settleOff(site)
            SharedSignIns.askToUnshare(
                site.name,
                of: browser.profileID,
                preferring: browser.spaceID,
                cancelled: {
                    asking = nil
                    settleOn(site)
                }
            ) { separated in
                asking = nil
                if separated {
                    reloadAfterMove()
                }
            }
        }
    }

    /// The row leaves the shared section now; the dialog's answer decides
    /// what happens to the cookies behind it.
    private func settleOff(_ site: SharedSignInsSite) {
        guard let at = sites.firstIndex(where: { $0.id == site.id }), sites[at].shared else {
            return
        }
        settle(moving: site.id, to: false) { sites[at].shared = false }
    }

    /// The question was put away: the site is shared again, and its row goes
    /// back up as it was.
    private func settleOn(_ site: SharedSignInsSite) {
        guard let at = sites.firstIndex(where: { $0.id == site.id }), !sites[at].shared else {
            return
        }
        settle(moving: site.id, to: true) { sites[at].shared = true }
    }

    /// A read of the list once the row has landed. Separation clears cookies
    /// in the other stores, and reading at once would replace the list while
    /// the row is still crossing.
    private func reloadAfterMove() {
        let delay = Motion.settle == nil ? 0 : 0.55
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { reload += 1 }
    }

    private func share(_ site: SharedSignInsSite) {
        guard asking == nil,
              let at = sites.firstIndex(where: { $0.id == site.id }),
              !sites[at].shared else {
            return
        }
        settle(moving: site.id, to: true) { sites[at].shared = true }
        // The sign-in in the space the window is in is the one shared, as
        // the site card does. The profile's store may hold an older,
        // signed-out copy of the site, and it must not win over a real one.
        let source = Spaces.store(for: browser.spaceID)
        SharedSignIns.share(site.name, from: source, profile: browser.profileID)
    }

    private func stopSharing(_ site: SharedSignInsSite) {
        guard asking == nil,
              let at = sites.firstIndex(where: { $0.id == site.id }),
              sites[at].shared else {
            return
        }
        settle(moving: site.id, to: false) { sites[at].shared = false }
        SharedSignIns.unshare(site.name, profile: browser.profileID)
    }

    /// The two sections' order: shared first, each by name, as a read lists
    /// them. A row that changes section takes its place with the others
    /// sliding to make room.
    private func order() {
        sites.sort { ($0.shared ? 0 : 1, $0.name) < ($1.shared ? 0 : 1, $1.name) }
    }

    /// Moves SITE's row from one section to the other with the spring the
    /// spaces' buttons take when they change places. While it crosses, both
    /// cards let their content out of their rounded edges and the card it is
    /// going to comes up over the other; the row itself is matched from where
    /// it was to where it lands.
    private func settle(moving id: String, to shared: Bool, _ change: @escaping () -> Void) {
        guard let animation = Motion.settle else {
            change()
            order()
            return
        }
        moving = id
        movingTo = shared
        moveTurn &+= 1
        let turn = moveTurn
        withAnimation(animation) {
            change()
            order()
        } completion: {
            guard turn == moveTurn else {
                return
            }
            withAnimation(Motion.quick) {
                moving = nil
                movingTo = nil
            }
        }
    }

    private func askToSeparate(_ site: SharedSignInsSite) {
        guard asking == nil else {
            return
        }
        Task { @MainActor in
            guard let keeper = await SharedSignIns.keeperName(
                for: site.name,
                of: browser.profileID,
                preferring: browser.spaceID
            ) else {
                Ask.tell(
                    "No Sign-In to Keep",
                    detail: "No space has cookies for \(site.name). Stop sharing it instead."
                )
                return
            }
            Ask.sure(
                "Separate \(site.name)?",
                detail: "Keep this sign-in in \(keeper) and sign out the other spaces. They'll need to sign in again to have their own sessions.",
                confirm: "Separate",
                returnCancels: true
            ) {
                separate(site)
            }
        }
    }

    /// The kept space keeps its cookies; every other store is cleared. The
    /// page reads again after it, to show where the site is now.
    private func separate(_ site: SharedSignInsSite) {
        guard let at = sites.firstIndex(where: { $0.id == site.id }), sites[at].shared else {
            return
        }
        settle(moving: site.id, to: false) { sites[at].shared = false }
        Task { @MainActor in
            await SharedSignIns.separate(site.name, of: browser.profileID, preferring: browser.spaceID)
            reloadAfterMove()
        }
    }

    private func icon(for site: String) -> NSImage? {
        let host = site.contains(":") && !site.hasPrefix("[") ? "[\(site)]" : site
        return URL(string: "https://\(host)").flatMap { Favicons.shared.cached(for: $0) }
    }

    private func letter(for site: String) -> String {
        String(site.prefix(1)).uppercased()
    }

    /// Reads the profile's store and each of its signed-out spaces' stores,
    /// one after another: a few reads when the page opens, never while it is
    /// closed. A store not opened this run is made by `Spaces.store(for:)`,
    /// so its cookies are counted too.
    private func read() async {
        reading = true
        showsLoading = false
        // A read this quick should not flash anything. Only if it takes long
        // enough to notice does the list's border come up.
        let cue = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else {
                return
            }
            withAnimation(Motion.quick) { showsLoading = true }
        }
        defer {
            cue.cancel()
            withAnimation(Motion.quick) { showsLoading = false }
            reading = false
        }
        guard prefs.usesSpaces else {
            sites = []
            return
        }
        // The page is a page like any other: the stores' session cookies of
        // the last run come back, and the profile's store is read only after
        // its restore, so what it shows is the sign-in the browser has, not
        // the jar before it was filled.
        Store.network()
        let profile = browser.profileID
        let canonical = Profiles.store(profile)
        var stores: [(label: String, cookies: [HTTPCookie])] = []
        await restored(canonical)
        guard !Task.isCancelled else {
            return
        }
        let shared = await canonical.httpCookieStore.allCookies()
        guard !Task.isCancelled else {
            return
        }
        stores.append(("Signed-in spaces", shared))
        for space in browser.spaces where Spaces.ownsStore(space.id) {
            let store = Spaces.store(for: space.id)
            await restored(store)
            guard !Task.isCancelled else {
                return
            }
            let cookies = await store.httpCookieStore.allCookies()
            guard !Task.isCancelled else {
                return
            }
            stores.append((space.name, cookies))
        }
        let rows = SharedSignInsListing.rows(stores: stores, shared: SharedSignIns.sites(of: profile))
        guard !Task.isCancelled else {
            return
        }
        sites = rows
    }

    /// Waits for a store's session cookies of the last run, a second at most.
    private func restored(_ store: WKWebsiteDataStore) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            SessionCookies.beforeLoad(in: store) { done.resume() }
        }
    }
}
