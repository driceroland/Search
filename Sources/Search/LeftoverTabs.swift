import AppKit
import WebKit

// Close the leftover tab when a link opens an app (Settings › Tabs ›
// Closing and switching).
//
// A meeting link — Zoom's, Teams' — or an app's sign-in opens a page whose
// only job is to send you on to the app. Once the app has the link, the
// page stays on screen with nothing left to do, and is closed by hand, a
// few times a day. Zoom's can't close itself: WebKit lets a page close
// only a window a script opened, and its own #success has made the history
// two pages long by then.
//
// Which page is left over: one a link opened — from another app, in a
// small window or a tab, or from a page, in a tab, a pop-up window or a
// peek — and only once the app really has the link: after Open in the
// Open app question, or at once for a site always allowed to open it (see
// Browser.handOff). A tab you opened yourself may be the site itself, open
// to be used, and stays; so do a pin, a tab lifted into a small window,
// a coding agent's tab, and a page with something typed in it that isn't
// sent. A page can only ever close itself this way, never another tab, and
// one that goes behind the tab you are on brings nothing forward. Email,
// phone and message links do something on the page you are on rather than
// send you away from it, and leave it be.

enum LeftoverTabs {
    /// Links that act on the page you are on rather than take you elsewhere:
    /// a page of addresses or numbers is still being read after one is clicked.
    static let staying: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio"]

    /// Whether handing this kind of link to an app leaves its page over.
    static func leaves(scheme: String) -> Bool { !staying.contains(scheme.lowercased()) }

    /// Whether a tab in a window's row is one a link opened, and so may go.
    @MainActor static func closes(_ tab: Tab) -> Bool {
        (tab.forLink || tab.opener != nil) && tab.pin == nil && !tab.agent && !tab.bench
    }
}

extension Browser {
    /// The app has the link: the page that sent you there goes, for whoever
    /// turned that on. After the navigation it asked for is turned down, not
    /// from inside WebKit's decision about it.
    func closeLeftover(_ webView: WKWebView, scheme: String) {
        guard prefs.closesLeftoverTabs, LeftoverTabs.leaves(scheme: scheme) else { return }
        DispatchQueue.main.async { [weak self, weak webView] in
            guard let self, let webView else { return }
            // As a page closing itself goes (webViewDidClose): a peek's page
            // puts its peek away.
            if let page = peekPage(of: webView) {
                removePeekPage(page)
                return
            }
            guard let tab = tab(for: webView) else {
                // A small window opened for a link from another app goes; not
                // one a tab of yours was lifted into.
                if let page = littleTab(for: webView), let little = LittleWindow.holding(page.id), !little.lifted {
                    little.close()
                }
                return
            }
            guard LeftoverTabs.closes(tab) else { return }
            tab.unsaved { [weak self, weak tab] unsaved in
                guard !unsaved, let self, let tab, self.tabs.contains(where: { $0 === tab }) else { return }
                self.dropLeftover(tab)
            }
        }
    }

    private func dropLeftover(_ tab: Tab) {
        // A pop-up window is the one page it opened: it goes whole.
        if isPopup, tabs.count == 1 {
            window?.close()
            return
        }
        // Back to the page whose link it was, where you were; you stay where
        // you are if you have gone to another tab since.
        if tab.id == activeID, let opener = tab.opener, let home = tabs.first(where: { $0.id == opener }) {
            select(home)
        }
        close(tab)
    }
}
