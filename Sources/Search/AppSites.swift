import AppKit
import SwiftUI

// A site you let open an app without asking (#909, idea 567).
//
// A meeting link — Zoom's, Teams', Slack's — asks "Open zoom.us?" before
// it hands the meeting to the app, as Safari asks. For a link followed
// several times a day, that is one click too many every time. The question
// now has a box, Always allow zoom.us to open zoom.us, as Chrome's and
// Dia's have: ticked, that site opens that app from then on without a word.
//
// What is kept is a pair, and nothing wider: the site (its registrable
// domain, as Always Allow Pop-ups keeps it) and the app (its bundle id, not
// its name, so another app that takes over the same kind of link is asked
// about afresh). Any other site, or the same site opening another app,
// still asks. Settings › Privacy lists each pair with Remove. A private
// tab's choice is the tab's own, for as long as it is open, and written
// nowhere, as its Always Allow Pop-ups. Who may ask at all — the page, a
// frame of its own site, or a click — is decided before this (see
// Browser.handOff), and is not changed by it.

enum AppSites {
    /// The site a question is kept for, or nil for none (always asked, no
    /// box): the page on https, and the frame asking from that same site
    /// on https too — the page itself or a frame of its own. A frame from
    /// another site (an advertisement clicked in), an opaque frame, a page
    /// on plain http, or a frame whose site isn't the address shown (a page
    /// still asking while the tab goes elsewhere) never rides the page's
    /// allowance, nor gets one of its own.
    static func site(top: URL?, frameScheme: String?, frameHost: String?) -> String? {
        guard let top,
              secure(top.scheme, top.host()),
              let frameScheme,
              secure(frameScheme, frameHost),
              let site = BlockedPopups.site(of: top),
              let asker = BlockedPopups.site(scheme: frameScheme, host: frameHost ?? ""),
              asker == site else {
            return nil
        }
        return site
    }

    /// https, or this Mac itself (a page served here is as trustworthy to
    /// the web as https).
    private static func secure(_ scheme: String?, _ host: String?) -> Bool {
        switch scheme?.lowercased() {
        case "https":
            return true
        case "http":
            let host = (host ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            return ["localhost", "127.0.0.1", "::1"].contains(host)
        default:
            return false
        }
    }

    /// Whether `site` may open the app `app` without the question.
    static func allows(_ kept: [String: Set<String>], site: String?, app: String?) -> Bool {
        guard let site, let app else {
            return false
        }
        return kept[site]?.contains(app) ?? false
    }

    /// The two lists a tab's page answers to: the saved one and, in a
    /// private tab, the tab's own.
    static func merged(_ saved: [String: Set<String>], _ own: [String: Set<String>]) -> [String: Set<String>] {
        saved.merging(own) { $0.union($1) }
    }

    /// The app's id, for the list: nil for an app without one, which is
    /// then always asked about and never offered the box.
    static func id(of app: URL) -> String? {
        Bundle(url: app)?.bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The app's name as Finder shows it, for Settings: the id when the app
    /// isn't on this Mac any more.
    static func name(of id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return id
        }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// The box's words: for good, or, in a private tab, for the tab.
    static func offer(site: String, app: String, shy: Bool) -> String {
        shy ? "Allow \(site) to open \(app) in this tab" : "Always allow \(site) to open \(app)"
    }

    static func adding(_ app: String, for site: String, to kept: [String: Set<String>]) -> [String: Set<String>] {
        var kept = kept
        kept[site, default: []].insert(app)
        return kept
    }

    static func removing(_ app: String, for site: String, from kept: [String: Set<String>]) -> [String: Set<String>] {
        var kept = kept
        kept[site]?.remove(app)
        if kept[site]?.isEmpty ?? false {
            kept[site] = nil
        }
        return kept
    }
}

// MARK: - the tab and the browser

extension Browser {
    /// Whether this tab's page may open the app without the question.
    func appAllowed(_ app: String?, site: String?, in tab: Tab?) -> Bool {
        AppSites.allows(AppSites.merged(prefs.appSites, tab?.appSites ?? [:]), site: site, app: app)
    }

    /// The box ticked: kept in Settings › Privacy; from a private tab, only
    /// for that tab, until it closes, and written nowhere.
    func allowApp(_ app: String, site: String, in tab: Tab?, shy: Bool) {
        if shy {
            guard let tab else {
                return
            }
            tab.appSites = AppSites.adding(app, for: site, to: tab.appSites)
        } else {
            prefs.appSites = AppSites.adding(app, for: site, to: prefs.appSites)
        }
    }
}

// MARK: - Settings

/// Settings › Privacy: the sites allowed to open an app without asking,
/// each with a way to take it back. Nothing shows while there are none.
struct AppSiteList: View {
    @ObservedObject var prefs: Preferences

    private struct Pair: Identifiable {
        let site: String
        let app: String
        var id: String {
            site + "\n" + app
        }
    }

    private var pairs: [Pair] {
        prefs.appSites.keys.sorted().flatMap { site in
            (prefs.appSites[site] ?? []).sorted().map { Pair(site: site, app: $0) }
        }
    }

    var body: some View {
        ForEach(pairs) { pair in
            Rule()
            Line(pair.site, "Opens \(AppSites.name(of: pair.app)) without asking") {
                Pill("Remove") { prefs.appSites = AppSites.removing(pair.app, for: pair.site, from: prefs.appSites) }
            }
        }
    }
}
